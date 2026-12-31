import SwiftUI
import UniformTypeIdentifiers

struct PlayerRequest: Identifiable {
    let id = UUID()
    var entryID: UUID?
    var url: URL
    var title: String
    var startMs: Int
    var subtitleShiftMs: Int
    var subtitleURL: URL?
}

// Player screen: local playback with timeline, subtitle controls,
// AirPlay, picture-in-picture and optional Cast. Fullscreen is a custom
// SwiftUI layout, not a system player controller view.
struct PlayerView: View {
    let request: PlayerRequest
    @StateObject private var controller: PlayerController
    @StateObject private var pipManager: PictureInPictureManager

    @Environment(\.dismiss) private var dismiss
    @State private var isFullscreen = false
    @State private var controlsVisible = true
    @State private var lastControlTouch = Date()
    @State private var showCast = false
    @State private var showingSubtitlePicker = false
    @State private var showingSubtitleSearch = false
    @State private var didLoad = false
    @State private var scrubSeconds: Double?
    // True only while the finger drags the timeline. VoiceOver/XCUITest
    // accessibility adjustments never fire onEditingChanged, so they must
    // seek immediately instead of waiting for editing to end.
    @State private var isDraggingSlider = false

    init(request: PlayerRequest, library: LibraryStore?, defaultSubtitleSizeStep: Int) {
        self.request = request
        let created = PlayerController(
            library: library,
            defaultSubtitleSizeStep: defaultSubtitleSizeStep
        )
        _controller = StateObject(wrappedValue: created)
        _pipManager = StateObject(
            wrappedValue: PictureInPictureManager(playerLayer: created.playerView.playerLayer)
        )
    }

    var body: some View {
        Group {
            if isFullscreen {
                fullscreenContent
            } else {
                inlineContent
            }
        }
        .background(AppBackground())
        .statusBar(hidden: isFullscreen)
        .onAppear {
            if !didLoad {
                didLoad = true
                controller.load(
                    url: request.url,
                    entryID: request.entryID,
                    title: request.title,
                    startMs: request.startMs,
                    subtitleShiftMs: request.subtitleShiftMs,
                    subtitleURL: request.subtitleURL
                )
            }
        }
        .onDisappear {
            if !controller.isCastingActive {
                controller.stop()
            }
        }
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            handleTick()
        }
        .sheet(isPresented: $showCast) {
            if let model = controller.castModel {
                CastView(playerController: controller, castModel: model)
            }
        }
        .sheet(isPresented: $showingSubtitleSearch) {
            SubtitleSearchView(
                controller: controller,
                initialQuery: request.title
            )
        }
        .fileImporter(
            isPresented: $showingSubtitlePicker,
            allowedContentTypes: Self.subtitleContentTypes
        ) { result in
            if case .success(let url) = result {
                controller.loadSubtitleFile(at: url)
            }
        }
    }

    private static var subtitleContentTypes: [UTType] {
        [
            UTType(filenameExtension: "srt") ?? .plainText,
            UTType(filenameExtension: "vtt") ?? .plainText,
            .plainText
        ]
    }

    // MARK: - Inline layout

    private var inlineContent: some View {
        ScrollView {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    if !controller.isCastingActive {
                        controller.stop()
                    }
                    dismiss()
                } label: {
                    Label("Luk", systemImage: "chevron.left")
                        .font(AppFonts.caption(13))
                        .lineLimit(1)
                        .frame(minHeight: 40)
                        .padding(.horizontal, 12)
                }
                .accessibilityLabel("Luk")
                .foregroundColor(AppColors.text)
                .glassChip(radius: 20)

                Text(request.title)
                    .font(AppFonts.heading(18))
                    .foregroundColor(AppColors.text)
                    .lineLimit(1)

                Spacer()
            }

            videoSurface
                .overlay(alignment: .bottom) {
                    GeometryReader { geo in
                        subtitleOverlay(width: geo.size.width, bottomPadding: 12)
                    }
                }
                .overlay {
                    errorOverlay
                }

            statusRow

            playerPanel {
                timelineControls
                transportControls
            }

            subtitleControls
            Spacer()
        }
        .padding(16)
        }
        .accessibilityIdentifier("skaerm.spiller")
    }

    /// Status line under the video plus a subtitle badge, kept in one row so
    /// "Afspiller" and the subtitle state can be read at a glance.
    private var statusRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .shadow(color: statusColor.opacity(0.7), radius: 4, x: 0, y: 0)
            Text(controller.state.danishText)
                .font(AppFonts.body(14))
                .foregroundColor(AppColors.textDim)
                .accessibilityIdentifier("spiller.status")
            Spacer(minLength: 4)
            PillBadge(
                text: controller.subtitleTimeline.isEnabled ? "Tekst til" : "Tekst fra",
                systemImage: "captions.bubble",
                tint: controller.subtitleTimeline.isEnabled ? AppColors.mint : AppColors.textFaint
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusColor: Color {
        if controller.errorMessage != nil { return AppColors.danger }
        if controller.isCastingActive { return AppColors.accentAlt }
        return controller.isPlaying ? AppColors.mint : AppColors.gold
    }

    /// Dark rounded panel that groups the timeline and transport controls.
    private func playerPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 12) {
            content()
        }
        .padding(12)
        .appCard(radius: 20)
    }

    private var videoSurface: some View {
        VideoSurface(playerView: controller.playerView, player: controller.player)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .background(Color.black)
            .cornerRadius(18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 16, x: 0, y: 8)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Fullscreen layout

    private var fullscreenContent: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            VideoSurface(playerView: controller.playerView, player: controller.player)
                .ignoresSafeArea()
                .overlay(alignment: .bottom) {
                    GeometryReader { geo in
                        subtitleOverlay(
                            width: geo.size.width,
                            bottomPadding: controlsVisible ? 240 : 28
                        )
                    }
                }
                .overlay {
                    errorOverlay
                }

            if controlsVisible {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button {
                            toggleFullscreen()
                        } label: {
                            Label("Luk fuldskærm", systemImage: "arrow.down.right.arrow.up.left")
                                .font(AppFonts.caption(13))
                                .frame(minWidth: 44, minHeight: 44)
                                .padding(.horizontal, 12)
                        }
                        .accessibilityIdentifier("spiller.fuldskaerm")
                        .foregroundColor(AppColors.text)
                        .glassChip(radius: 22)

                        Text(request.title)
                            .font(AppFonts.heading(18))
                            .foregroundColor(AppColors.text)
                            .lineLimit(1)

                        Spacer()

                        Text(controller.state.danishText)
                            .font(AppFonts.caption(13))
                            .foregroundColor(AppColors.textDim)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .glassChip(radius: 14)
                            .accessibilityIdentifier("spiller.status")
                    }

                    Spacer()

                    VStack(spacing: 12) {
                        timelineControls
                        transportControls
                        subtitleControls
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(AppColors.backgroundHigh.opacity(0.86))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(AppColors.hairlineStrong, lineWidth: 1)
                    )
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .accessibilityIdentifier("skaerm.spiller")
        .contentShape(Rectangle())
        .onTapGesture {
            if controlsVisible {
                controlsVisible = false
            } else {
                controlsVisible = true
                lastControlTouch = Date()
            }
        }
    }

    // MARK: - Shared controls

    @ViewBuilder
    private var errorOverlay: some View {
        if let message = controller.errorMessage {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(AppColors.danger.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(AppColors.danger)
                }
                Text(message)
                    .font(AppFonts.body(14))
                    .foregroundColor(AppColors.text)
                    .accessibilityIdentifier("spiller.fejl")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: 320)
            .appCard(radius: 18, fill: AppColors.surface.opacity(0.96))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AppColors.danger.opacity(0.35), lineWidth: 1)
            )
            .padding(16)
        }
    }

    @ViewBuilder
    private func subtitleOverlay(width: CGFloat, bottomPadding: CGFloat) -> some View {
        if let text = controller.activeSubtitleText {
            VStack {
                Spacer()
                Text(text)
                    .font(.system(size: subtitleFontSize(width: width), weight: .semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AppColors.subtitleBackground)
                    .cornerRadius(8)
                    .accessibilityIdentifier("spiller.tekst")
                    .padding(.horizontal, 16)
                    .padding(.bottom, bottomPadding)
            }
        }
    }

    private func subtitleFontSize(width: CGFloat) -> CGFloat {
        let bases: [CGFloat] = [15, 19, 25, 33]
        let step = max(0, min(3, controller.subtitleTimeline.sizeStep))
        let scale = min(max(width / 390.0, 0.85), 1.7)
        return bases[step] * scale
    }

    private var timelineControls: some View {
        let durationSeconds = Double(controller.durationMs) / 1000.0
        let shownSeconds = scrubSeconds ?? Double(controller.currentTimeMs) / 1000.0
        return HStack(spacing: 10) {
            Text(DanishFormatting.time(ms: Int(shownSeconds * 1000)))
                .font(AppFonts.mono(12))
                .foregroundColor(AppColors.text)
                .frame(minWidth: 52, alignment: .leading)

            Slider(
                value: Binding(
                    get: { scrubSeconds ?? Double(controller.currentTimeMs) / 1000.0 },
                    set: { newValue in
                        if isDraggingSlider {
                            scrubSeconds = newValue
                        } else {
                            controller.seek(toMs: Int(newValue * 1000))
                            lastControlTouch = Date()
                        }
                    }
                ),
                in: 0...max(durationSeconds, 0.01)
            ) { editing in
                isDraggingSlider = editing
                if !editing, let target = scrubSeconds {
                    controller.seek(toMs: Int(target * 1000))
                    scrubSeconds = nil
                    lastControlTouch = Date()
                }
            }
            .disabled(durationSeconds <= 0)
            .tint(AppColors.accent)
            .accessibilityIdentifier("spiller.tidslinje")
            .accessibilityLabel("Tidslinje")

            Text(DanishFormatting.time(ms: controller.durationMs))
                .font(AppFonts.mono(12))
                .foregroundColor(AppColors.textDim)
                .frame(minWidth: 52, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var transportControls: some View {
        VStack(spacing: 10) {
        HStack(spacing: 12) {
            Button {
                controller.skip(bySeconds: -30)
                lastControlTouch = Date()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "gobackward.30")
                    Text("-30").font(.caption2)
                }
                .frame(width: 52, height: 44)
            }
            .accessibilityIdentifier("spiller.tilbage30")
            .accessibilityLabel("30 sekunder tilbage")
            .controlChip()

            Button {
                togglePlay()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    Text(controller.isPlaying ? "Pause" : "Afspil")
                        .font(AppFonts.heading(15))
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .accessibilityIdentifier("spiller.afspil")
            .accessibilityLabel(controller.isPlaying ? "Pause" : "Afspil")
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(AppColors.accentGradient)
            )
            .foregroundColor(AppColors.text)
            .shadow(color: AppColors.accent.opacity(0.45), radius: 10, x: 0, y: 4)

            Button {
                controller.skip(bySeconds: 30)
                lastControlTouch = Date()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "goforward.30")
                    Text("+30").font(.caption2)
                }
                .frame(width: 52, height: 44)
            }
            .accessibilityIdentifier("spiller.frem30")
            .accessibilityLabel("30 sekunder frem")
            .controlChip()
        }

        // Secondary controls sit in their own row so the seven buttons fit
        // on a narrow iPhone without truncating.
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            if !isFullscreen {
                Button {
                    toggleFullscreen()
                } label: {
                    Image(systemName: "arrow.up.left.arrow.down.right")
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("spiller.fuldskaerm")
                .accessibilityLabel("Fuldskærm")
                .controlChip()
            }

            RoutePickerView()
                .frame(width: 44, height: 44)
                .accessibilityLabel("Vælg AirPlay-enhed")
                .controlChipBackground()

            if pipManager.isSupported {
                Button {
                    pipManager.toggle()
                    lastControlTouch = Date()
                } label: {
                    Image(systemName: "pip.enter")
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("spiller.pip")
                .accessibilityLabel("Billede-i-billede")
                .controlChip()
            }

            if CastAvailability.isSupported {
                Button {
                    showCast = true
                } label: {
                    Image(systemName: "tv")
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("cast.knap")
                .accessibilityLabel("Vælg TV")
                .controlChip()
            }

            Spacer(minLength: 0)
        }
        }
    }

    @ViewBuilder
    private var subtitleControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "captions.bubble.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColors.accentAlt)
                Text("UNDERTEKSTER")
                    .font(AppFonts.caption(11))
                    .tracking(1.3)
                    .foregroundColor(AppColors.textFaint)
                Spacer(minLength: 0)
                Text(controller.subtitleTimeline.isEnabled ? "Til" : "Fra")
                    .font(AppFonts.caption(11))
                    .foregroundColor(controller.subtitleTimeline.isEnabled ? AppColors.mint : AppColors.textFaint)
            }

            HStack(spacing: 8) {
                Button {
                    controller.toggleSubtitles()
                    lastControlTouch = Date()
                } label: {
                    Text(controller.subtitleTimeline.isEnabled ? "Slå tekst fra" : "Slå tekst til")
                        .font(AppFonts.caption(13))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("tekst.til")
                .controlChip()

                Button {
                    controller.decreaseSubtitleSize()
                    lastControlTouch = Date()
                } label: {
                    Text("Mindre tekst")
                        .font(AppFonts.caption(13))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("tekst.mindre")
                .controlChip()

                Button {
                    controller.increaseSubtitleSize()
                    lastControlTouch = Date()
                } label: {
                    Text("Større tekst")
                        .font(AppFonts.caption(13))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("tekst.stoerre")
                .controlChip()
            }

            HStack(spacing: 8) {
                Button {
                    controller.shiftSubtitles(byMs: -100)
                    lastControlTouch = Date()
                } label: {
                    Text("-0,1 s")
                        .frame(minWidth: 64, minHeight: 44)
                }
                .accessibilityIdentifier("tekst.tilbage")
                .accessibilityLabel("Skub teksten tilbage")
                .controlChip()

                Text(controller.subtitleShiftText)
                    .font(AppFonts.mono(14))
                    .foregroundColor(AppColors.text)
                    .frame(minWidth: 70)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(AppColors.surfaceAlt))
                    .overlay(Capsule().strokeBorder(AppColors.hairline, lineWidth: 1))
                    .accessibilityIdentifier("tekst.forskydning")

                Button {
                    controller.shiftSubtitles(byMs: 100)
                    lastControlTouch = Date()
                } label: {
                    Text("+0,1 s")
                        .frame(minWidth: 64, minHeight: 44)
                }
                .accessibilityIdentifier("tekst.frem")
                .accessibilityLabel("Skub teksten frem")
                .controlChip()

                Button {
                    showingSubtitlePicker = true
                } label: {
                    Label("Tekstfil", systemImage: "textformat")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("spiller.tekstfil")
                .accessibilityLabel("Åbn undertekstfil")
                .controlChip()
            }

            if let message = controller.subtitleErrorMessage {
                Text(message)
                    .foregroundColor(AppColors.danger)
                    .accessibilityIdentifier("spiller.tekstfejl")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                showingSubtitleSearch = true
                lastControlTouch = Date()
            } label: {
                Label("Søg danske undertekster", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("spiller.soegtekst")
            .accessibilityLabel("Søg danske undertekster")
            .controlChip()
        }
        .padding(12)
        .appCard(radius: 20, fill: AppColors.surface.opacity(0.92))
    }

    // MARK: - Actions

    private func togglePlay() {
        if controller.isPlaying {
            controller.pause()
        } else {
            controller.play()
        }
        lastControlTouch = Date()
        if isFullscreen {
            controlsVisible = true
        }
    }

    private func toggleFullscreen() {
        isFullscreen.toggle()
        if isFullscreen {
            controlsVisible = true
            lastControlTouch = Date()
        }
    }

    private func handleTick() {
        controller.tick()
        if isFullscreen && controlsVisible && controller.isPlaying {
            if Date().timeIntervalSince(lastControlTouch) >= 5 {
                controlsVisible = false
            }
        }
    }
}

private extension View {
    func controlChip() -> some View {
        foregroundColor(AppColors.text)
            .glassChip(radius: 14)
    }

    func controlChipBackground() -> some View {
        glassChip(radius: 14)
    }
}

// Search sheet for Danish subtitles via the official OpenSubtitles
// REST API v1. Every search and download captures the controller's
// loadSession; a stale answer (new search, new video) is discarded.
struct SubtitleSearchView: View {
    let controller: PlayerController
    var initialQuery: String

    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var results: [SubtitleSearchResult] = []
    @State private var isSearching = false
    @State private var isDownloading = false
    @State private var message: String?
    @State private var didSearch = false
    // Separate from the player's loadSession: searches invalidate only
    // earlier searches, never pending AVPlayer/seek callbacks.
    @State private var subtitleSearchSession: UInt64 = 0

    init(controller: PlayerController, initialQuery: String) {
        self.controller = controller
        self.initialQuery = initialQuery
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Filmens titel", text: $query)
                    .accessibilityIdentifier("soeg.tekst")
                    .keyboardType(.default)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(AppFonts.body(15))
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppColors.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AppColors.hairlineStrong, lineWidth: 1)
                    )
                    .foregroundColor(AppColors.text)

                Button {
                    runSearch()
                } label: {
                    HStack(spacing: 8) {
                        if isSearching {
                            ProgressView()
                        }
                        Text(isSearching ? "Søger…" : "Søg")
                            .font(AppFonts.heading(16))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .accessibilityIdentifier("soeg.knap")
                .disabled(isSearching || isDownloading || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(AppColors.accentGradient)
                )
                .foregroundColor(AppColors.text)
                .shadow(color: AppColors.accent.opacity(0.4), radius: 10, x: 0, y: 4)

                if let message {
                    Text(message)
                        .foregroundColor(AppColors.danger)
                        .accessibilityIdentifier("soeg.fejl")
                }

                if didSearch && !isSearching && results.isEmpty && message == nil {
                    Text("Søgningen gav intet. Prøv en anden titel.")
                        .foregroundColor(AppColors.textDim)
                        .accessibilityIdentifier("soeg.tom")
                }

                if isDownloading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Henter underteksten…")
                            .foregroundColor(AppColors.textDim)
                    }
                    .accessibilityIdentifier("soeg.henter")
                }

                List {
                    ForEach(results) { result in
                        Button {
                            choose(result)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(displayName(for: result))
                                    .foregroundColor(AppColors.text)
                                    .lineLimit(1)
                                Text(subtitleLine(for: result))
                                    .font(.caption)
                                    .foregroundColor(AppColors.textDim)
                                    .lineLimit(1)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("soeg.resultat")
                        .listRowBackground(AppColors.surface)
                    }
                }
                .listStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(
                AppBackground()
                    .ignoresSafeArea()
            )
            .navigationTitle("Danske undertekster")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Luk") {
                        subtitleSearchSession &+= 1
                        dismiss()
                    }
                    .foregroundColor(AppColors.text)
                }
            }
        }
        .onAppear {
            if !didSearch {
                runSearch()
            }
        }
    }

    private func displayName(for result: SubtitleSearchResult) -> String {
        let name = result.fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            return name
        }
        if !result.release.isEmpty {
            return result.release
        }
        return "Dansk undertekst"
    }

    private func subtitleLine(for result: SubtitleSearchResult) -> String {
        var parts: [String] = []
        if !result.language.isEmpty {
            parts.append(result.language)
        }
        if !result.format.isEmpty {
            parts.append(result.format)
        }
        if result.downloadCount > 0 {
            parts.append("\(result.downloadCount) downloads")
        }
        return parts.joined(separator: " · ")
    }

    private func runSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard OpenSubtitlesClient.hasApiKey else {
            message = OpenSubtitlesClient.SubtitleSearchError.missingKey.message
            didSearch = true
            return
        }

        subtitleSearchSession &+= 1
        let mine = subtitleSearchSession
        isSearching = true
        message = nil

        Task { @MainActor in
            do {
                let found = try await OpenSubtitlesClient.searchDanishSubtitles(query: trimmed)
                guard mine == subtitleSearchSession else { return }
                results = found
                isSearching = false
                didSearch = true
            } catch let error as OpenSubtitlesClient.SubtitleSearchError {
                guard mine == subtitleSearchSession else { return }
                isSearching = false
                didSearch = true
                results = []
                message = error.message
            } catch {
                guard mine == subtitleSearchSession else { return }
                isSearching = false
                didSearch = true
                results = []
                message = AppPlaybackError.subtitleSearchFailed.message
            }
        }
    }

    private func choose(_ result: SubtitleSearchResult) {
        guard !isDownloading else { return }
        isDownloading = true
        message = nil
        subtitleSearchSession &+= 1
        let mine = subtitleSearchSession

        Task { @MainActor in
            do {
                let cues = try await OpenSubtitlesClient.downloadAndParse(result: result)
                guard mine == subtitleSearchSession else { return }
                if cues.isEmpty {
                    message = AppPlaybackError.subtitleEmpty.message
                    isDownloading = false
                    return
                }
                var timeline = controller.subtitleTimeline
                timeline.cues = cues
                timeline.isEnabled = true
                controller.subtitleTimeline = timeline
                isDownloading = false
                dismiss()
            } catch let error as OpenSubtitlesClient.SubtitleSearchError {
                guard mine == subtitleSearchSession else { return }
                isDownloading = false
                message = error.message
            } catch {
                guard mine == subtitleSearchSession else { return }
                isDownloading = false
                message = AppPlaybackError.subtitleSearchFailed.message
            }
        }
    }
}
