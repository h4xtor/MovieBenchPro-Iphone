import Foundation
import WebKit

// MARK: - Model

final class WebPlayerModel: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    @Published var capturedStream: CapturedStream?
    @Published var pageTitle = ""
    @Published var controlMessage: String?
    @Published var isSearchingSubtitles = false
    @Published var foundSubtitle: String?

    let webView: WKWebView
    let library: LibraryStore?
    let castSession: CastSessionModel?
    let playerController: PlayerController
    var pendingCastStream: CapturedStream?
    var pendingCastTitle: String?
    private var searchTask: Task<Void, Never>?

    init(library: LibraryStore?, castSession: CastSessionModel?) {
        self.library = library
        self.castSession = castSession
        self.playerController = PlayerController(
            library: library,
            defaultSubtitleSizeStep: 1,
            castSession: castSession
        )
        let configuration = WKWebViewConfiguration()
        let userContentController = WKUserContentController()
        userContentController.addUserScript(
            WKUserScript(
                source: WebPlayerModel.agentScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        configuration.userContentController = userContentController
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        userContentController.add(self, name: "moviebench")
    }

    deinit {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "moviebench")
    }

    func load(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        webView.load(URLRequest(url: url))
    }

    func stopCapturedPlayback() {
        webView.evaluateJavaScript(
            "if(window.__mbAgentStop)window.__mbAgentStop();",
            completionHandler: nil
        )
    }

    // Casts a captured remote stream to the TV through the shared
    // CastSessionModel (the same connection the TV picker established).
    // Only when a receiver connection is active; the subtitle cues parsed
    // from the captured .vtt/.srt are sent along so Danish text can be
    // shown on the TV. The "Sender til TV…" message is set only after the
    // connection check passes.
    func castStream(_ stream: CapturedStream, title: String) {
        guard let url = URL(string: stream.url) else { return }
        stopCapturedPlayback()
        guard canCast(url) else {
            controlMessage = "Formatet kan ikke castes. Prøv en MP4-, MOV- eller HLS-strøm."
            return
        }
        guard let session = castSession, session.isConnectedOrConnecting else {
            // Not connected: the view opens the TV picker; the stream is
            // sent from finishPendingCast() once a connection is active.
            return
        }
        let contentType: String?
        if stream.url.lowercased().contains(".m3u8") {
            contentType = "application/vnd.apple.mpegurl"
        } else if stream.url.lowercased().contains(".mpd") {
            contentType = "application/dash+xml"
        } else {
            contentType = nil
        }
        controlMessage = "Sender til TV…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cues = await self.loadSubtitleCues(for: stream)
            guard self.castSession?.isConnectedOrConnecting == true else { return }
            session.loadStream(
                url: url,
                title: title,
                startMs: 0,
                cues: cues,
                shiftMs: 0,
                contentTypeOverride: contentType
            )
        }
    }

    // Called when the TV picker closes: sends a queued stream only when a
    // receiver connection is active (the user pressed "Forbind"). A
    // cancelled picker discards the queued stream.
    func finishPendingCast() {
        let stream = pendingCastStream
        let title = pendingCastTitle
        pendingCastStream = nil
        pendingCastTitle = nil
        guard let stream, let title, castSession?.isConnectedOrConnecting == true else { return }
        castStream(stream, title: title)
    }

    // Fetches the captured subtitle file (.vtt/.srt) and parses it with the
    // shared SubtitleParser, so the TV gets Danish cues and "Dansk aktiv"
    // can become true. An absent or unreadable file simply yields no cues;
    // the cast still proceeds.
    private func loadSubtitleCues(for stream: CapturedStream) async -> [SubtitleCue] {
        guard let value = stream.subtitleURL, let subtitleURL = URL(string: value) else { return [] }
        do {
            let (data, response) = try await URLSession.shared.data(from: subtitleURL)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return []
            }
            return (try? SubtitleParser.parse(data: data)) ?? []
        } catch {
            return []
        }
    }

    // Shared format checks from AppError so "Afspil i app" and "Cast" are
    // only offered for formats the destination accepts: the local AVPlayer
    // (PlayerController.load) versus the Cast receiver
    // (CastController.loadStream). URL-less or manifest streams (HLS/DASH
    // decided by Content-Type) are allowed through by both.
    func canPlayLocally(_ url: URL) -> Bool {
        AppPlaybackError.isLocallyPlayable(url)
    }

    func canCast(_ url: URL) -> Bool {
        AppPlaybackError.isCastable(url)
    }

    // Danish subtitle search via the shared OpenSubtitles client, using
    // the page title parsed by TitleParser (Builder 4's Sub/ port:
    // parse(raw:fallback:) -> ParsedTitle).
    func searchDanishSubtitles() {
        let parsed = TitleParser.parse(
            raw: pageTitle,
            fallback: webView.url?.absoluteString ?? ""
        )
        let query = parsed.label
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            controlMessage = "Kunne ikke finde en titel at søge efter."
            return
        }
        guard OpenSubtitlesClient.hasApiKey else {
            controlMessage = OpenSubtitlesClient.SubtitleSearchError.missingKey.message
            return
        }
        isSearchingSubtitles = true
        controlMessage = nil
        foundSubtitle = nil
        searchTask?.cancel()
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let results = try await OpenSubtitlesClient.searchDanishSubtitles(query: query)
                guard !Task.isCancelled else { return }
                self.isSearchingSubtitles = false
                if let first = results.first {
                    self.foundSubtitle = first.fileName.isEmpty ? first.release : first.fileName
                } else {
                    self.controlMessage = AppPlaybackError.subtitleSearchFailed.message
                }
            } catch let error as OpenSubtitlesClient.SubtitleSearchError {
                guard !Task.isCancelled else { return }
                self.isSearchingSubtitles = false
                self.controlMessage = error.message
            } catch {
                guard !Task.isCancelled else { return }
                self.isSearchingSubtitles = false
                self.controlMessage = AppPlaybackError.subtitleSearchFailed.message
            }
        }
    }

    // MARK: WKScriptMessageHandler

    nonisolated func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else { return }
        Task { @MainActor [weak self] in
            self?.applyMessage(body)
        }
    }

    private func applyMessage(_ body: [String: Any]) {
        if let url = body["url"] as? String,
           let kind = body["kind"] as? String {
            if StreamFilter.isAd(url) { return }
            switch kind {
            case "stream":
                if StreamFilter.isCaptured(url) {
                    var next = capturedStream ?? CapturedStream(url: url, subtitleURL: nil)
                    next.url = url
                    capturedStream = next
                }
            case "subtitle":
                if StreamFilter.isCaptured(url) {
                    var next = capturedStream ?? CapturedStream(url: "", subtitleURL: url)
                    next.subtitleURL = url
                    if !next.url.isEmpty {
                        capturedStream = next
                    }
                }
            case "typed":
                let contentType = body["contentType"] as? String
                StreamFilter.typed(url, contentType: contentType)
                if StreamFilter.isStream(url) {
                    var next = capturedStream ?? CapturedStream(url: url, subtitleURL: nil)
                    next.url = url
                    capturedStream = next
                }
            default:
                break
            }
        }
        if let video = body["video"] as? [String: Any],
           let state = video["state"] as? [String: Any] {
            _ = state // playback state (t/p/r/d) is kept for sync; no UI change here
        }
        if let title = body["title"] as? String, !title.isEmpty {
            pageTitle = title
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        pageTitle = webView.title ?? ""
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation?,
        withError error: Error
    ) {
        controlMessage = AppPlaybackError.httpError.message
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation?,
        withError error: Error
    ) {
        controlMessage = AppPlaybackError.httpError.message
    }

    // MARK: WKUIDelegate (block popups)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Popups are blocked: never create a new web view for window.open().
        return nil
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url,
           StreamFilter.isAd(url.absoluteString) {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: - Injected agent (mirror of FrameAgent.java)

    static let agentScript = """
    (function(){
      if(window.__mbAgent) return; window.__mbAgent=1;
      var top = window.top===window;
      function send(m){ try{ window.webkit.messageHandlers.moviebench.postMessage(m); }catch(e){} }
      function kids(m){ var fs=document.getElementsByTagName('iframe'); for(var i=0;i<fs.length;i++){ try{ fs[i].contentWindow.postMessage(m,'*'); }catch(e){} } }
      function video(){ var v=null,b=-1; document.querySelectorAll('video').forEach(function(x){ if(x.readyState<1) return; var r=x.getBoundingClientRect(), s=r.width*r.height+(x.paused?0:1e9); if(s>b){ b=s; v=x; } }); return v; }
      function mediaKind(u){
        var s=String(u||'').toLowerCase();
        if(s.indexOf('.vtt')>=0||s.indexOf('.srt')>=0) return 'subtitle';
        if(s.indexOf('.m3u8')>=0||s.indexOf('.mpd')>=0||s.indexOf('.mp4')>=0||s.indexOf('.mkv')>=0||s.indexOf('.webm')>=0||s.indexOf('.mov')>=0) return 'stream';
        return null;
      }
      // Hook fetch
      var _fetch = window.fetch;
      if(_fetch){ window.fetch = function(input, init){
        var url = typeof input==='string' ? input : (input&&input.url) || '';
        var p = _fetch.apply(this, arguments);
        p.then(function(res){
          try{
            var ct = (res.headers && res.headers.get && res.headers.get('content-type')) || '';
            var kind = mediaKind(url);
            if(kind) send({kind:kind, url:String(url), via:'fetch'});
            if(ct.toLowerCase().indexOf('mpegurl')>=0 || ct.toLowerCase().indexOf('dash+xml')>=0){
              send({kind:'typed', url:String(url), contentType:ct, via:'fetch'});
            }
          }catch(e){}
        }).catch(function(){});
        return p;
      }; }
      // Hook XMLHttpRequest
      var _open = XMLHttpRequest.prototype.open;
      var _send = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(m, u){ this.__mbUrl = u; return _open.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(){
        var xhr = this;
        xhr.addEventListener('load', function(){
          try{
            var url = xhr.__mbUrl || '';
            var ct = '';
            try{ ct = xhr.getResponseHeader('content-type') || ''; }catch(e){}
            var kind = mediaKind(url);
            if(kind) send({kind:kind, url:String(url), via:'xhr'});
            if(ct.toLowerCase().indexOf('mpegurl')>=0 || ct.toLowerCase().indexOf('dash+xml')>=0){
              send({kind:'typed', url:String(url), contentType:ct, via:'xhr'});
            }
          }catch(e){}
        });
        return _send.apply(this, arguments);
      };
      // Resource timing sweep: catches media loaded before the hooks or
      // through paths the hooks cannot see (e.g. native <video src>).
      var __mbSeen = {};
      function sweepResources(){
        try{
          var entries = performance.getEntriesByType('resource') || [];
          for(var i=0;i<entries.length;i++){
            var e = entries[i], u = e.name || '';
            if(__mbSeen[u]) continue;
            __mbSeen[u]=1;
            var kind = mediaKind(u);
            if(kind) send({kind:kind, url:String(u), via:'resource'});
          }
        }catch(err){}
      }
      if(window.PerformanceObserver){
        try{ new PerformanceObserver(function(list){ sweepResources(); }).observe({entryTypes:['resource'], buffered:true}); }catch(e){}
      }
      setInterval(sweepResources, 1500);
      // Report the page title to the top frame / native side
      send({kind:'title', title: document.title || ''});
      // Video state reporting (t/p/r/d), mirrored from FrameAgent
      function relayState(s){ try{ send({kind:'video', video:{state:s}}); }catch(e){} }
      window.__mbSend = function(m){ m.__mb=1; kids(m); };
      if(top){
        window.addEventListener('message', function(e){
          var m=e.data; if(!m||m.__mb!==1||e.source===window) return;
          if(m.cmd==='state'){ relayState(m.s); return; }
        });
        return;
      }
      setInterval(function(){
        var v=video(); if(!v) return;
        var d=v.duration; d=isFinite(d)?d:(d===Infinity?1e9:0);
        try{ window.top.postMessage({__mb:1,cmd:'state',s:{t:Math.round(v.currentTime*1000),p:v.paused||v.ended,r:v.playbackRate||1,d:d}},'*'); }catch(e){}
      },250);
      window.__mbAgentStop = function(){
        try{ var v=video(); if(v){ v.pause(); } }catch(e){}
      };
    })();
    """
}

