import Foundation
import WebKit
#if canImport(GoogleCast)
import GoogleCast
#endif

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

    // Casts a captured remote stream directly to the TV (HLS/DASH
    // Content-Type when the stream's type is known). Uses the
    // stream-capable controller from CastAvailability; if the user is not
    // connected yet, the TV picker opens first and the stream is sent
    // once a connection is made (see PlayerController.castStream).
    // Only available when CastAvailability.isSupported; otherwise no-op.
    func castStream(_ stream: CapturedStream, title: String) {
        guard let url = URL(string: stream.url) else { return }
        stopCapturedPlayback()
        if !canPlayDirectly(url) {
            controlMessage = "Formatet kan ikke afspilles direkte. Prøv en MP4-, MOV- eller HLS-strøm."
            return
        }
        guard CastAvailability.isSupported,
              let streamController = CastAvailability.makeStreamCapable() else {
            controlMessage = AppPlaybackError.castNotFound.message
            return
        }
        guard let session = castSession, session.state != .idle || !session.devices.isEmpty else {
            // Not connected yet: the view opens the TV picker; the stream
            // is sent from flushPendingCast() once a connection exists.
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
        streamController.loadStream(
            url: url,
            title: title,
            startMs: 0,
            cues: [],
            shiftMs: 0,
            contentTypeOverride: contentType
        )
        controlMessage = "Sender til TV…"
    }

    // Sends a cast that was queued while the TV picker was open.
    func flushPendingCast() {
        guard let stream = pendingCastStream, let title = pendingCastTitle else { return }
        pendingCastStream = nil
        pendingCastTitle = nil
        castStream(stream, title: title)
    }

    // Container check via Builder 4's ContainerGate (Sub/): only streams
    // AVFoundation can open directly are handed to the native player or
    // TV; remux/transcode/unsupported formats get a Danish message
    // instead of a black screen. URL-less or unknown-extension streams
    // (HLS/DASH by Content-Type) are allowed through.
    func canPlayDirectly(_ url: URL) -> Bool {
        let verdict = ContainerGate.verdict(for: url)
        if verdict == .playable { return true }
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty || ext == "m3u8" || ext == "mpd" { return true }
        return !ContainerGate.isKnownExtension(ext)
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

