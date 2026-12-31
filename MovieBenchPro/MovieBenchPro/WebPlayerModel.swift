import Foundation
import WebKit

// MARK: - Model

/// Breaks the retain cycle from WKUserContentController -> handler -> model.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class WebPlayerModel: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    @Published var capturedStream: CapturedStream?
    @Published var pageTitle = ""
    @Published var controlMessage: String?
    @Published var isSearchingSubtitles = false
    @Published var foundSubtitle: String?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var currentHost = ""
    @Published var currentURL = ""
    @Published var pageError: String?

    let webView: WKWebView
    let library: LibraryStore?
    let castSession: CastSessionModel?
    let playerController: PlayerController
    var pendingCastStream: CapturedStream?
    var pendingCastTitle: String?
    private var searchTask: Task<Void, Never>?
    private var observations: [NSKeyValueObservation] = []
    private var messageProxy: WeakScriptMessageHandler?
    private var lastRequestedURL: URL?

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
        // Persistent store keeps login cookies and the Cloudflare clearance
        // across launches. The old non-persistent store forced every site
        // through the challenge again on each cold start.
        configuration.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        // The user content controller retains the handler; a weak proxy lets
        // the model deallocate when the browser tab goes away.
        let proxy = WeakScriptMessageHandler(target: self)
        messageProxy = proxy
        userContentController.add(proxy, name: "moviebench")
        bindNavigationState()
    }

    deinit {
        observations.forEach { $0.invalidate() }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "moviebench")
    }

    // MARK: - Browser state

    private func bindNavigationState() {
        observations = [
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                self?.updateOnMain { $0.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                self?.updateOnMain { $0.canGoForward = view.canGoForward }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
                self?.updateOnMain { $0.isLoading = view.isLoading }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                self?.updateOnMain { $0.progress = view.estimatedProgress }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
                self?.updateOnMain {
                    $0.currentHost = view.url?.host ?? ""
                    $0.currentURL = view.url?.absoluteString ?? ""
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                self?.updateOnMain { model in
                    let title = (view.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty { model.pageTitle = title }
                }
            }
        ]
    }

    private func updateOnMain(_ update: @escaping (WebPlayerModel) -> Void) {
        let apply = { [weak self] in
            guard let self = self else { return }
            update(self)
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    /// Adds https:// when the address has no scheme; rejects non-web schemes.
    static func normalizedURL(_ urlString: String) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return url
        }
        if trimmed.contains("://") { return nil }
        if let url = URL(string: "https://" + trimmed), url.host != nil {
            return url
        }
        return nil
    }

    func load(urlString: String) {
        guard let url = Self.normalizedURL(urlString) else {
            pageError = "Adressen er ikke gyldig."
            return
        }
        lastRequestedURL = url
        pageError = nil
        capturedStream = nil
        controlMessage = nil
        foundSubtitle = nil
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    func reload() {
        pageError = nil
        if webView.url != nil {
            webView.reload()
        } else if let url = lastRequestedURL {
            webView.load(URLRequest(url: url))
        }
    }

    func stopLoading() {
        webView.stopLoading()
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

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        pageError = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        pageTitle = webView.title ?? ""
        pageError = nil
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation?,
        withError error: Error
    ) {
        handleNavigationFailure(error)
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation?,
        withError error: Error
    ) {
        handleNavigationFailure(error)
    }

    private func handleNavigationFailure(_ error: Error) {
        let ns = error as NSError
        // Cancelled loads and policy-interrupted navigations are normal while
        // browsing: redirects, downloads and switching pages mid-load.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && (ns.code == 102 || ns.code == 204) { return }
        let host = webView.url?.host ?? lastRequestedURL?.host ?? "siden"
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorNotConnectedToInternet {
            pageError = "Ingen internetforbindelse. Tjek Wi-Fi og prøv igen."
        } else {
            pageError = "Kunne ikke åbne \(host). Tjek forbindelsen, og prøv igen."
        }
    }

    // MARK: WKUIDelegate

    // window.open() and target="_blank" links are pulled into the same web
    // view instead of opening as popups or being silently dropped.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil,
              let url = navigationAction.request.url else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return nil }
        guard !StreamFilter.isAd(url.absoluteString) else { return nil }
        webView.load(navigationAction.request)
        return nil
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        // Only web pages load in the browser; app-store, mail, tel and custom
        // schemes are left alone instead of surfacing an error page.
        if scheme != "http" && scheme != "https" && scheme != "about" {
            decisionHandler(.cancel)
            return
        }
        if StreamFilter.isAd(url.absoluteString) {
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

