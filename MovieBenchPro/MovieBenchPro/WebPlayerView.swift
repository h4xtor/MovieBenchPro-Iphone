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
    @StateObject private var model: WebPlayerModel
    @State private var showingCastPicker = false

    init(
        request: WebPlayerRequest,
        library: LibraryStore?,
        defaultSubtitleSizeStep: Int,
        onPlayInApp: @escaping (PlayerRequest) -> Void
    ) {
        self.request = request
        self.library = library
        self.defaultSubtitleSizeStep = defaultSubtitleSizeStep
        self.onPlayInApp = onPlayInApp
        let session: CastSessionModel?
        if CastAvailability.isSupported, let cast = CastAvailability.make() {
            session = CastSessionModel(controller: cast)
        } else {
            session = nil
        }
        _model = StateObject(wrappedValue: WebPlayerModel(library: library, castSession: session))
    }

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
        .sheet(isPresented: $showingCastPicker) {
            if let session = model.castSession {
                CastView(
                    playerController: model.playerController,
                    castModel: session,
                    onConnected: { showingCastPicker = false }
                )
            }
        }
        .onChange(of: showingCastPicker) { presented in
            if !presented {
                model.finishPendingCast()
            }
        }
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
                        castStream(stream: stream)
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

    private func castStream(stream: CapturedStream) {
        guard let session = model.castSession else { return }
        let title = model.pageTitle.isEmpty ? request.siteName : model.pageTitle
        // Already connected (connecting/loading/playing/paused/...): send now.
        if session.isConnectedOrConnecting {
            model.castStream(stream, title: title)
            return
        }
        // Not connected yet: open the TV picker first. The stream is queued
        // and sent from finishPendingCast() only if the picker closes with
        // an active connection; a cancelled picker discards it.
        model.pendingCastStream = stream
        model.pendingCastTitle = title
        showingCastPicker = true
    }

    private func playInApp(stream: CapturedStream) {
        guard let url = URL(string: stream.url) else { return }
        guard model.canPlayLocally(url) else {
            model.controlMessage = "Formatet kan ikke afspilles direkte. Prøv en MP4-, MOV- eller HLS-strøm."
            return
        }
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

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        // The shared web view must survive layout changes; nothing to tear down.
    }
}

