import SwiftUI
import WebKit
import UIKit

struct WebPlayerRequest: Identifiable {
    let id = UUID()
    var siteName: String
    var url: String
}

// Native web browser, mirroring the Android WebPlayerActivity + FrameAgent:
// a WKUserScript runs in every frame at document start, hooks fetch/XHR
// for media URLs and monitors <video> elements. Captured streams appear
// in a discreet Danish bar: play in the native player, cast, or search
// Danish subtitles. Query tokens are never shown (StreamFilter.safe).
//
// The view is used as the first tab (Cinejoy) and can also be presented in a
// sheet. Navigation lives in-app: back/forward, reload/stop, home (Cinejoy),
// an editable address field, and the site picker. Links that ask for a new
// window are loaded in the same web view instead of popping up.
struct WebPlayerView: View {
    let request: WebPlayerRequest
    let library: LibraryStore?
    let defaultSubtitleSizeStep: Int
    var onPlayInApp: (PlayerRequest) -> Void
    var onClose: (() -> Void)?

    @StateObject private var model: WebPlayerModel
    @State private var showingCastPicker = false
    @State private var showingSites = false
    @State private var didLoadInitial = false
    @State private var addressText = ""
    @State private var editingAddress = false
    @State private var suppressNextEditingReset = false

    init(
        request: WebPlayerRequest,
        library: LibraryStore?,
        defaultSubtitleSizeStep: Int,
        onPlayInApp: @escaping (PlayerRequest) -> Void,
        onClose: (() -> Void)? = nil
    ) {
        self.request = request
        self.library = library
        self.defaultSubtitleSizeStep = defaultSubtitleSizeStep
        self.onPlayInApp = onPlayInApp
        self.onClose = onClose
        let session: CastSessionModel?
        if CastAvailability.isSupported, let cast = CastAvailability.make() {
            session = CastSessionModel(controller: cast)
        } else {
            session = nil
        }
        _model = StateObject(wrappedValue: WebPlayerModel(library: library, castSession: session))
        _addressText = State(initialValue: request.url)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            addressBar

            ZStack(alignment: .top) {
                WebViewContainer(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColors.background)

                if model.isLoading {
                    ProgressView(value: min(max(model.progress, 0), 1))
                        .progressViewStyle(LinearProgressViewStyle(tint: AppColors.accent))
                        .frame(height: 2)
                }

                if let error = model.pageError, !model.isLoading {
                    errorOverlay(error)
                }
            }

            if let stream = model.capturedStream {
                controlBar(stream: stream)
            }

            bottomBar
        }
        .background(AppColors.background.ignoresSafeArea())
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
        .sheet(isPresented: $showingSites) {
            sitePicker
        }
        .onChange(of: showingCastPicker) { presented in
            if !presented {
                model.finishPendingCast()
            }
        }
        .onChange(of: request.url) { _ in
            open(url: request.url, editAddress: true)
        }
        .onChange(of: model.currentURL) { _ in
            if !editingAddress {
                addressText = displayAddress
            }
        }
        .onAppear {
            if !didLoadInitial {
                didLoadInitial = true
                open(url: request.url, editAddress: true)
            }
        }
    }

    // MARK: - Header and address

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            if onClose != nil {
                Button {
                    onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 34, height: 34)
                        .background(AppColors.surfaceAlt)
                        .clipShape(Circle())
                }
                .foregroundColor(AppColors.text)
                .accessibilityLabel("Luk")
                .accessibilityIdentifier("browser.luk")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppColors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityIdentifier("browser.titel")
                Text(displayHost)
                    .font(.system(size: 12))
                    .foregroundColor(AppColors.textDim)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 14)
        .padding(.top, onClose != nil ? 8 : 12)
        .padding(.bottom, 8)
        .background(AppColors.background)
    }

    private var addressBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppColors.textDim)

            TextField(
                "Søg eller skriv adresse",
                text: $addressText,
                onEditingChanged: { editing in
                    editingAddress = editing
                    if !editing {
                        if suppressNextEditingReset {
                            suppressNextEditingReset = false
                        } else {
                            addressText = displayAddress
                        }
                    }
                },
                onCommit: {
                    suppressNextEditingReset = true
                    commitAddress()
                }
            )
            .accessibilityIdentifier("browser.adresse")
            .keyboardType(.webSearch)
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .textFieldStyle(PlainTextFieldStyle())
            .foregroundColor(AppColors.text)
            .font(.system(size: 15))
            .frame(height: 38)

            if editingAddress && !addressText.isEmpty {
                Button {
                    addressText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(AppColors.textDim)
                }
                .accessibilityLabel("Ryd adresse")
            }
        }
        .padding(.horizontal, 12)
        .background(AppColors.surface)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(AppColors.surfaceAlt, lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .background(AppColors.background)
    }

    // MARK: - Bottom navigation

    private var bottomBar: some View {
        HStack(spacing: 0) {
            navButton(
                model.canGoBack ? "chevron.left" : "chevron.left",
                label: "Tilbage",
                identifier: "browser.tilbage",
                enabled: model.canGoBack
            ) {
                model.goBack()
            }

            navButton(
                "chevron.right",
                label: "Frem",
                identifier: "browser.frem",
                enabled: model.canGoForward
            ) {
                model.goForward()
            }

            navButton(
                model.isLoading ? "xmark" : "arrow.clockwise",
                label: model.isLoading ? "Stop" : "Genindlæs",
                identifier: "browser.genindlaes",
                enabled: true
            ) {
                if model.isLoading {
                    model.stopLoading()
                } else {
                    model.reload()
                }
            }

            navButton(
                "house.fill",
                label: "Cinejoy",
                identifier: "browser.start",
                enabled: true
            ) {
                open(url: Catalog.defaultURL, editAddress: true)
            }

            navButton(
                "square.grid.2x2.fill",
                label: "Sider",
                identifier: "browser.sider",
                enabled: true
            ) {
                showingSites = true
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
        .padding(.horizontal, 4)
        .background(AppColors.background)
        .overlay(
            Rectangle()
                .fill(AppColors.surfaceAlt)
                .frame(height: 1),
            alignment: .top
        )
    }

    private func navButton(
        _ icon: String,
        label: String,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 24)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .foregroundColor(enabled ? AppColors.text : AppColors.textDim.opacity(0.35))
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Error overlay

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundColor(AppColors.textDim)
            Text("Siden kunne ikke indlæses")
                .font(.headline)
                .foregroundColor(AppColors.text)
            Text(message)
                .font(.subheadline)
                .foregroundColor(AppColors.textDim)
                .multilineTextAlignment(.center)
            Button("Prøv igen") {
                model.reload()
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(AppColors.accentGradient)
            .foregroundColor(AppColors.text)
            .cornerRadius(12)
            .accessibilityIdentifier("browser.proevigen")
        }
        .padding(28)
        .frame(maxWidth: 380)
        .background(AppColors.surface)
        .cornerRadius(18)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.background.opacity(0.94))
    }

    // MARK: - Site picker

    private var sitePicker: some View {
        CatalogView(
            library: library ?? LibraryStore(),
            onOpenSite: { _, url in
                showingSites = false
                open(url: url, editAddress: true)
            }
        )
        .preferredColorScheme(.dark)
    }

    // MARK: - Display values

    private var displayTitle: String {
        let title = model.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        if !request.siteName.isEmpty { return request.siteName }
        return "Cinejoy"
    }

    private var displayAddress: String {
        if !model.currentURL.isEmpty { return model.currentURL }
        return request.url
    }

    private var displayHost: String {
        if !model.currentHost.isEmpty { return model.currentHost }
        if let url = WebPlayerModel.normalizedURL(request.url), let host = url.host {
            return host
        }
        return request.url
    }

    // MARK: - Navigation actions

    private func open(url: String, editAddress: Bool) {
        if editAddress {
            editingAddress = false
            addressText = url
            suppressNextEditingReset = false
        }
        model.load(urlString: url)
    }

    private func commitAddress() {
        editingAddress = false
        let raw = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            addressText = displayAddress
            return
        }
        if let url = WebPlayerModel.normalizedURL(raw) {
            model.load(urlString: url.absoluteString)
        } else {
            let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
            model.load(urlString: "https://www.google.com/search?q=\(encoded)")
        }
    }

    // MARK: - Captured stream controls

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
    let model: WebPlayerModel

    func makeUIView(context: Context) -> WKWebView {
        let view = model.webView
        view.isOpaque = false
        view.backgroundColor = UIColor(red: 8.0 / 255.0, green: 9.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.scrollView.backgroundColor = UIColor(red: 8.0 / 255.0, green: 9.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.allowsBackForwardNavigationGestures = true
        if #available(iOS 16.4, *) {
            view.isInspectable = false
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Navigation is driven by the model.
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        // The shared web view must survive layout changes; nothing to tear down.
    }
}
