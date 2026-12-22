import SwiftUI
import WebKit

struct WebPlayerRequest: Identifiable {
    let id = UUID()
    var siteName: String
    var url: String
}

// Native web player, mirroring the Android WebPlayerActivity + FrameAgent:
// a WKUserScript runs in every frame at document start, hooks fetch/XHR
// for media URLs and monitors <video> elements. Captured streams appear
// in a discreet Danish bar: play in the native player, cast, or search
// Danish subtitles. Query tokens are never shown (StreamFilter.safe).
struct WebPlayerView: View {
    let request: WebPlayerRequest
    let library: LibraryStore?
    let defaultSubtitleSizeStep: Int
    var onPlayInApp: (PlayerRequest) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = WebPlayerModel()

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                WebViewContainer(request: request, model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let stream = model.capturedStream {
                    controlBar(stream: stream)
                }
            }
            .background(AppColors.background)
            .navigationTitle(request.siteName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Luk") {
                        dismiss()
                    }
                    .foregroundColor(AppColors.text)
                }
            }
        }
        .accessibilityIdentifier("skaerm.webspiller")
        .onAppear {
            model.load(urlString: request.url)
        }
    }

    @ViewBuilder
    private func controlBar(stream: CapturedStream) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fundet strøm: \(StreamFilter.safe(stream.url))")
                .font(.caption)
                .foregroundColor(AppColors.textDim)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("webspiller.url")

            HStack(spacing: 8) {
                Button("Afspil i app") {
                    playInApp(stream: stream)
                }
                .accessibilityIdentifier("webspiller.afspil")
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(AppColors.accentGradient)
                .foregroundColor(AppColors.text)
                .cornerRadius(10)

                if CastAvailability.isSupported {
                    Button {
                        model.stopCapturedPlayback()
                        if let url = URL(string: stream.url) {
                            onPlayInApp(
                                PlayerRequest(
                                    entryID: nil,
                                    url: url,
                                    title: model.pageTitle.isEmpty ? request.siteName : model.pageTitle,
                                    startMs: 0,
                                    subtitleShiftMs: 0,
                                    subtitleURL: stream.subtitleURL.flatMap { URL(string: $0) }
                                )
                            )
                        }
                    } label: {
                        Label("Cast", systemImage: "tv")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("webspiller.cast")
                    .foregroundColor(AppColors.text)
                    .padding(.horizontal, 12)
                    .background(AppColors.surfaceAlt)
                    .cornerRadius(10)
                }

                Button("Danske undertekster") {
                    model.searchDanishSubtitles()
                }
                .accessibilityIdentifier("webspiller.dansk")
                .foregroundColor(AppColors.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(AppColors.surfaceAlt)
                .cornerRadius(10)
            }

            if let message = model.controlMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(AppColors.danger)
                    .accessibilityIdentifier("webspiller.besked")
            }
            if model.isSearchingSubtitles {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Søger danske undertekster…")
                        .foregroundColor(AppColors.textDim)
                }
                .accessibilityIdentifier("webspiller.henter")
            }
            if let subtitle = model.foundSubtitle {
                Text("Dansk undertekst fundet: \(subtitle)")
                    .font(.caption)
                    .foregroundColor(AppColors.accent)
                    .accessibilityIdentifier("webspiller.fundet")
            }
        }
        .padding(12)
        .background(AppColors.surface)
    }

    private func playInApp(stream: CapturedStream) {
        guard let url = URL(string: stream.url) else { return }
        model.stopCapturedPlayback()
        let title = model.pageTitle.isEmpty ? request.siteName : model.pageTitle
        var subtitleURL: URL?
        if let value = stream.subtitleURL, let parsed = URL(string: value) {
            subtitleURL = parsed
        }
        onPlayInApp(
            PlayerRequest(
                entryID: nil,
                url: url,
                title: title,
                startMs: 0,
                subtitleShiftMs: 0,
                subtitleURL: subtitleURL
            )
        )
    }
}

// MARK: - Captured stream

struct CapturedStream: Equatable {
    var url: String
    var subtitleURL: String?
}

// MARK: - Model

final class WebPlayerModel: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    @Published var capturedStream: CapturedStream?
    @Published var pageTitle = ""
    @Published var controlMessage: String?
    @Published var isSearchingSubtitles = false
    @Published var foundSubtitle: String?

    let webView: WKWebView
    private var searchTask: Task<Void, Never>?

    override init() {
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
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        userContentController.add(self, name: "moviebench")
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

    // Danish subtitle search via the shared OpenSubtitles client, using
    // the page title parsed by TitleParser.
    func searchDanishSubtitles() {
        let parsed = TitleParser.parse(
            domTitle: pageTitle,
            url: webView.url?.absoluteString,
            ogTitle: nil,
            h1: nil
        )
        let query = parsed.sane ? parsed.label() : (parsed.candidates().first ?? pageTitle)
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

// MARK: - Web view container

private struct WebViewContainer: UIViewRepresentable {
    let request: WebPlayerRequest
    let model: WebPlayerModel

    func makeUIView(context: Context) -> WKWebView {
        model.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Navigation is driven by the model from onAppear.
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) -> Bool {
        false
    }
}

// MARK: - StreamFilter (Swift port of StreamFilter.java)
//
// Builder 4 owns MovieBenchPro/Sub/StreamFilter.swift with the same names.
// This local fallback keeps the app compiling until that file lands, and
// is removed then. It must never be used to weaken the real filter.
enum StreamFilter {
    private static var typedStore: [String: Bool] = [:]
    private static let lock = NSLock()

    static func typed(_ url: String?, contentType: String?) {
        guard let url else { return }
        lock.lock()
        defer { lock.unlock() }
        if typedStore.count > 200 {
            typedStore.removeAll()
        }
        let lower = (contentType ?? "").lowercased()
        let playlist = lower.contains("mpegurl") || lower.contains("dash+xml")
        let existing = typedStore[url] ?? false
        typedStore[url] = existing || playlist
    }

    static func isTyped(_ url: String?) -> Bool {
        guard let url else { return false }
        lock.lock()
        defer { lock.unlock() }
        return typedStore[url] != nil
    }

    static func isTypedPlaylist(_ url: String?) -> Bool {
        guard let url else { return false }
        lock.lock()
        defer { lock.unlock() }
        return typedStore[url] == true
    }

    static func isStream(_ url: String?) -> Bool {
        guard let url else { return false }
        if isTyped(url) { return true }
        let lower = url.lowercased()
        if lower.hasPrefix("blob:") || lower.hasPrefix("data:") || lower.hasPrefix("about:") {
            return false
        }
        return lower.contains(".m3u8") || lower.contains(".mpd") || lower.contains(".mp4")
            || lower.contains(".mkv") || lower.contains(".webm")
            || lower.contains("format=m3u8") || lower.contains("/manifest")
            || isInitSegment(url) || isOldFile(url)
    }

    static func isOldFile(_ url: String?) -> Bool {
        guard let url else { return false }
        let pattern = "\\.(avi|flv|mov|m4v)($|\\?)"
        return url.range(of: pattern, options: .regularExpression) != nil
    }

    static func isInitSegment(_ url: String?) -> Bool {
        let s = safe(url).lowercased()
        guard let slash = s.lastIndex(of: "/") else { return false }
        let name = String(s[s.index(after: slash)...])
        return name.hasPrefix("init") && (name.contains(".m4s") || name.contains(".mp4"))
    }

    static func siblingPlaylists(_ url: String?) -> [String] {
        let s = safe(url)
        guard let slash = s.lastIndex(of: "/") else { return [] }
        let dir = String(s[...slash])
        return [dir + "master.m3u8", dir + "index.m3u8", dir + "playlist.m3u8"]
    }

    static func isCaptured(_ url: String?) -> Bool {
        if isStream(url) { return true }
        guard let url else { return false }
        let lower = url.lowercased()
        if lower.hasPrefix("blob:") || lower.hasPrefix("data:") || lower.hasPrefix("about:") {
            return false
        }
        return lower.contains(".vtt") || lower.contains(".srt")
    }

    static func isAd(_ url: String?) -> Bool {
        guard let url else { return false }
        let u = url.lowercased()
        let hosts = [
            "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google",
            "adsystem.com", "amazon-adsystem", "popads.net", "popcash.net", "propellerads.com",
            "exoclick.com", "exosrv.com", "juicyads.com", "trafficjunky.net", "trafficfactory",
            "hilltopads.net", "adsterra.com", "onclckds.com", "clickadu.com", "mgid.com",
            "revcontent.com", "zergnet.com", "adnxs.com", "openx.net", "pubmatic.com",
            "criteo.com", "taboola.com", "outbrain.com", "adcash.com", "tsyndicate.com",
            "pemsrv.com", "dtscout.com", "realsrv.com", "juicyads", "adnium.com",
            "adpushup.com", "adroll.com", "adsafeprotected.com", "bidswitch.net", "casalemedia.com",
            "contextweb.com", "crwdcntrl.net", "demdex.net", "dotomi.com", "emxdgt.com",
            "exelator.com", "eyeota.net", "gumgum.com", "indexww.com", "inmobi.com",
            "krxd.net", "lijit.com", "mathtag.com", "moatads.com", "nativo.com",
            "netmng.com", "3lift.com", "sharethrough.com", "smaato.net", "smartadserver.com",
            "spotxchange.com", "tapad.com", "teads.tv", "tremorhub.com", "triplelift.com",
            "turn.com", "undertone.com", "vidoomy.com", "yieldmo.com", "zemanta.com",
            "adform.net", "adition.com", "adocean.pl", "adotmob.com", "adskeeper.com",
            "betweendigital.com", "bttrack.com", "clickagy.com", "cootlogix.com", "exdynsrv.com",
            "exo2019.com", "hardsextube", "jads.co", "javbucks", "juicyads2.com",
            "linkbucks", "loomou.com", "madadsmedia.com", "nster.net", "pemsrv.net",
            "pemsrv2.com", "popmyads.com", "popwin.net", "revenuehits.com", "srv-ad.com", "syndicationex.com",
            "topadvert.ru", "traffic-media.co", "trafficstars.com", "tsyndicate.net", "unlimads.com",
            "xlivrdr.com", "zaparena.site", "zergnet", "zonatrafego",
        ]
        for host in hosts where u.contains(host) {
            return true
        }
        return u.contains("/ads/") || u.contains("/adserver/") || u.contains("/popunder")
    }

    /// Host and path only, never the query. Stream URLs carry expiring
    /// ?s= tokens, so this is the only form allowed in a log line or toast.
    static func safe(_ url: String?) -> String {
        guard var value = url else { return "" }
        if let cut = value.firstIndex(of: "?") {
            value = String(value[..<cut])
        }
        if let cut = value.firstIndex(of: "#") {
            value = String(value[..<cut])
        }
        return value
    }
}
