import AVFoundation
import Combine
import Foundation

// Playback states from section 2 of docs/ARKITEKTUR.md, with Danish labels.
enum PlaybackState: Equatable {
    case idle
    case connecting
    case loading
    case playing
    case paused
    case seeking
    case reconnecting
    case stopped
    case error(String)

    var danishText: String {
        switch self {
        case .idle:
            return "Klar"
        case .connecting:
            return "Forbinder…"
        case .loading:
            return "Indlæser…"
        case .playing:
            return "Afspiller"
        case .paused:
            return "Pause"
        case .seeking:
            return "Spoler"
        case .reconnecting:
            return "Genforbinder…"
        case .stopped:
            return "Stoppet"
        case .error:
            return "Fejl"
        }
    }
}

// Holds security-scoped access for a file URL for as long as it is loaded.
final class SecurityScopedResource {
    let url: URL
    private let accessed: Bool

    init(url: URL) {
        self.url = url
        self.accessed = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if accessed {
            url.stopAccessingSecurityScopedResource()
        }
    }
}

// Playback engine for the local player plus the optional Cast session.
// Every load and every seek increments loadSession (section 3); asynchronous
// callbacks capture the ID they started with and discard stale answers.
@MainActor
final class PlayerController: ObservableObject {
    @Published private(set) var state: PlaybackState = .idle
    @Published private(set) var errorMessage: String?
    @Published private(set) var currentTimeMs: Int = 0
    @Published private(set) var durationMs: Int = 0
    @Published private(set) var subtitleErrorMessage: String?
    /// Shown in the TV picker while Danish cues are being looked up/translated.
    @Published private(set) var subtitlePreparationMessage: String?
    @Published private(set) var activeSubtitleText: String?
    @Published var subtitleTimeline: SubtitleTimeline

    let player = AVPlayer()
    let playerView = PlayerUIView()
    let library: LibraryStore?
    let castModel: CastSessionModel?

    private(set) var loadSession: UInt64 = 0

    private var entryID: UUID?
    private var currentURL: URL?
    private var currentTitle = ""
    private var item: AVPlayerItem?
    private var statusObservation: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []
    private var scopedResource: SecurityScopedResource?

    private var pendingStartMs = 0
    private var pendingAutoplay = true
    private var wasPlayingBeforeSeek = true
    private var wasPlayingBeforeDisconnect = false
    private var reconnectAttempts = 0
    private var lastSavedPositionMs = -1
    private var lastTimeMsPublish = Date.distantPast
    private let timePublishInterval: TimeInterval = 0.5
    private var playbackStopped = false
    private var castSessionActive = false
    private var castCancellable: AnyCancellable?
    /// Bumps on every new cast preparation and on cancel/stop so a late
    /// subtitle resolution can never connect a cast the user walked away from.
    private var castPrepGeneration: UInt64 = 0

    var isPlaying: Bool {
        state == .playing
    }

    var subtitleShiftText: String {
        DanishFormatting.shift(ms: subtitleTimeline.shiftMs)
    }

    var isCastingActive: Bool {
        guard castSessionActive, let model = castModel else { return false }
        switch model.state {
        case .idle, .stopped, .error:
            return false
        default:
            return true
        }
    }

    init(library: LibraryStore?, defaultSubtitleSizeStep: Int, castSession: CastSessionModel? = nil) {
        self.library = library
        var timeline = SubtitleTimeline(cues: [])
        timeline.isEnabled = true
        timeline.sizeStep = max(0, min(3, defaultSubtitleSizeStep))
        timeline.shiftMs = 0
        self.subtitleTimeline = timeline

        if let castSession {
            self.castModel = castSession
        } else if CastAvailability.isSupported, let cast = CastAvailability.make() {
            self.castModel = CastSessionModel(controller: cast)
        } else {
            self.castModel = nil
        }

        playerView.playerLayer?.player = player
        playerView.playerLayer?.videoGravity = .resizeAspect

        if let castModel {
            castCancellable = castModel.$state
                .receive(on: DispatchQueue.main)
                .sink { [weak self] castState in
                    Task { @MainActor [weak self] in
                        self?.applyCastState(castState)
                    }
                }
        }
    }

    // MARK: - Loading

    func load(
        url: URL,
        entryID: UUID?,
        title: String,
        startMs: Int,
        subtitleShiftMs: Int,
        subtitleURL: URL?
    ) {
        loadInternal(
            url: url,
            entryID: entryID,
            title: title,
            startMs: startMs,
            subtitleShiftMs: subtitleShiftMs,
            subtitleURL: subtitleURL,
            autoplay: true,
            preserveReconnectAttempts: false
        )
    }

    private func loadInternal(
        url: URL,
        entryID: UUID?,
        title: String,
        startMs: Int,
        subtitleShiftMs: Int,
        subtitleURL: URL?,
        autoplay: Bool,
        preserveReconnectAttempts: Bool
    ) {
        loadSession &+= 1
        let mine = loadSession

        self.entryID = entryID
        self.currentURL = url
        self.currentTitle = title
        self.pendingStartMs = max(0, startMs)
        self.pendingAutoplay = autoplay
        if !preserveReconnectAttempts {
            reconnectAttempts = 0
        }
        lastSavedPositionMs = -1
        playbackStopped = false
        errorMessage = nil
        subtitleErrorMessage = nil
        activeSubtitleText = nil
        currentTimeMs = 0
        durationMs = 0

        var timeline = subtitleTimeline
        if !preserveReconnectAttempts {
            timeline.cues = []
            timeline.isEnabled = true
        }
        timeline.shiftMs = max(-60_000, min(60_000, subtitleShiftMs))
        subtitleTimeline = timeline

        scopedResource = nil
        if url.isFileURL {
            scopedResource = SecurityScopedResource(url: url)
        }

        removeItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        item = nil

        if AppPlaybackError.hasUnsupportedExtension(url) {
            fail(with: .unsupportedFormat)
            return
        }
        if url.isFileURL && !FileManager.default.fileExists(atPath: url.path) {
            fail(with: .fileUnreadable)
            return
        }

        // During a reconnect attempt the state must stay .reconnecting
        // ("Genforbinder…") until the item is ready; a fresh load shows
        // "Indlæser…" instead.
        state = preserveReconnectAttempts ? .reconnecting : .loading
        let newItem = AVPlayerItem(asset: AVURLAsset(url: url))
        item = newItem
        player.replaceCurrentItem(with: newItem)
        playerView.playerLayer?.player = player
        observeItem(newItem, session: mine)

        if let subtitleURL {
            loadSubtitleFile(at: subtitleURL, session: mine)
        }
    }

    private func observeItem(_ observedItem: AVPlayerItem, session mine: UInt64) {
        statusObservation = observedItem.observe(
            \.status,
            options: [.new]
        ) { [weak self] changedItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard mine == self.loadSession, self.item === changedItem else { return }
                self.handleItemStatus(changedItem)
            }
        }

        let center = NotificationCenter.default
        let failedToken = center.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: observedItem,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                self?.handleFailure(error, session: mine)
            }
        }
        let endedToken = center.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: observedItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, mine == self.loadSession else { return }
                self.currentTimeMs = self.durationMs > 0 ? self.durationMs : self.currentTimeMs
                self.savePositionNow()
                self.pendingAutoplay = false
                if !self.isCastingActive {
                    self.state = .stopped
                }
            }
        }
        notificationTokens = [failedToken, endedToken]
    }

    private func removeItemObservers() {
        statusObservation?.invalidate()
        statusObservation = nil
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens = []
    }

    private func handleItemStatus(_ changedItem: AVPlayerItem) {
        switch changedItem.status {
        case .readyToPlay:
            reconnectAttempts = 0
            if let duration = Self.milliseconds(from: changedItem.duration), duration > 0 {
                durationMs = duration
            }
            // A saved position at the very end means the video finished.
            var start = pendingStartMs
            if durationMs > 0 && start >= durationMs - 2_000 {
                start = 0
            }
            pendingStartMs = 0
            if start > 0 {
                seekInternal(toMs: start, resumePlaying: pendingAutoplay)
            } else if pendingAutoplay {
                player.play()
                state = .playing
            } else {
                state = .paused
            }
        case .failed:
            handleFailure(changedItem.error, session: loadSession)
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    private func handleFailure(_ error: Error?, session mine: UInt64) {
        guard mine == loadSession else { return }
        guard let url = currentURL else {
            fail(with: .networkFailed)
            return
        }
        let appError = Self.classifyFailure(error, url: url)
        let transient = appError == .networkFailed || appError == .httpError

        if transient && reconnectAttempts < 3 {
            reconnectAttempts += 1
            wasPlayingBeforeDisconnect = state == .playing || pendingAutoplay
            state = .reconnecting
            let resumeMs = currentTimeMs > 0 ? currentTimeMs : pendingStartMs
            loadInternal(
                url: url,
                entryID: entryID,
                title: currentTitle,
                startMs: resumeMs,
                subtitleShiftMs: subtitleTimeline.shiftMs,
                subtitleURL: nil,
                autoplay: wasPlayingBeforeDisconnect,
                preserveReconnectAttempts: true
            )
            return
        }
        fail(with: appError)
    }

    private func fail(with error: AppPlaybackError) {
        errorMessage = error.message
        state = .error(error.message)
        pendingAutoplay = false
    }

    static func classifyFailure(_ error: Error?, url: URL) -> AppPlaybackError {
        if url.isFileURL && !FileManager.default.fileExists(atPath: url.path) {
            return .fileUnreadable
        }
        if AppPlaybackError.hasUnsupportedExtension(url) {
            return .unsupportedFormat
        }
        if let nsError = error as NSError? {
            if nsError.domain == NSURLErrorDomain {
                if nsError.code == -1011 {
                    return .httpError
                }
                return .networkFailed
            }
            if nsError.domain == AVFoundationErrorDomain {
                if url.isFileURL {
                    return .fileUnreadable
                }
                return .httpError
            }
        }
        return url.isFileURL ? .fileUnreadable : .networkFailed
    }

    // MARK: - Transport

    func play() {
        if isCastingActive {
            castModel?.play()
            return
        }
        guard item != nil else { return }
        if case .error = state {
            return
        }
        pendingAutoplay = true
        if item?.status == .readyToPlay {
            player.play()
            state = .playing
            reconnectAttempts = 0
        } else {
            state = .loading
        }
    }

    func pause() {
        if isCastingActive {
            castModel?.pause()
            return
        }
        pendingAutoplay = false
        player.pause()
        if item != nil {
            state = .paused
        }
        savePositionNow()
    }

    // Advances the session counter so late asynchronous answers (for
    // example from a subtitle search) are discarded (section 3).
    func invalidatePendingWork() {
        loadSession &+= 1
    }

    func stop() {
        guard !playbackStopped else { return }
        playbackStopped = true
        invalidatePendingWork()
        if isCastingActive {
            castModel?.stop()
        }
        savePositionNow()
        pendingAutoplay = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        removeItemObservers()
        item = nil
        scopedResource = nil
        errorMessage = nil
        currentTimeMs = 0
        durationMs = 0
        activeSubtitleText = nil
        state = .stopped
    }

    func seek(toMs: Int) {
        if isCastingActive {
            // The wanted position is shown at once (section 9).
            currentTimeMs = clampedPosition(toMs)
            castModel?.seek(toMs: currentTimeMs)
            return
        }
        seekInternal(toMs: toMs, resumePlaying: state == .playing)
    }

    func skip(bySeconds seconds: Int) {
        seek(toMs: currentTimeMs + seconds * 1000)
    }

    private func seekInternal(toMs: Int, resumePlaying: Bool) {
        guard item != nil else { return }
        loadSession &+= 1
        let mine = loadSession
        wasPlayingBeforeSeek = resumePlaying
        let target = clampedPosition(toMs)
        state = .seeking
        player.seek(
            to: CMTime(seconds: Double(target) / 1000.0, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, mine == self.loadSession else { return }
                self.currentTimeMs = target
                if self.wasPlayingBeforeSeek {
                    self.player.play()
                    self.state = .playing
                } else {
                    self.state = .paused
                }
                self.updateActiveSubtitle()
                self.savePositionNow()
            }
        }
    }

    private func clampedPosition(_ ms: Int) -> Int {
        var value = max(0, ms)
        if durationMs > 0 {
            value = min(value, durationMs)
        }
        return value
    }

    // Called four times per second from the player view timer.
    func tick() {
        if isCastingActive {
            // Trust the receiver-confirmed position, not a local +250 ms
            // clock: CastSessionModel polls CastController.currentPositionMs.
            if let model = castModel {
                let confirmed = model.currentPositionMs
                // Until the TV confirms movement, the pending seek target
                // (set by seek) is shown; after that, the TV position wins.
                if model.hasStartedOnTV, confirmed != currentTimeMs {
                    currentTimeMs = confirmed
                }
                if durationMs > 0 && currentTimeMs > durationMs {
                    currentTimeMs = durationMs
                }
            } else if castModel?.state == .playing {
                currentTimeMs += 250
                if durationMs > 0 && currentTimeMs > durationMs {
                    currentTimeMs = durationMs
                }
            }
            updateActiveSubtitle()
            savePositionIfDue()
            return
        }

        guard let currentItem = item else { return }
        let now = player.currentTime()
        if let ms = Self.milliseconds(from: now),
           ms != currentTimeMs,
           Date().timeIntervalSince(lastTimeMsPublish) >= timePublishInterval {
            currentTimeMs = ms
            lastTimeMsPublish = Date()
        }
        if let duration = Self.milliseconds(from: currentItem.duration), duration > 0, duration != durationMs {
            durationMs = duration
        }
        updateActiveSubtitle()
        savePositionIfDue()
    }

    private func savePositionIfDue() {
        guard state == .playing || isCastingActive else { return }
        if abs(currentTimeMs - lastSavedPositionMs) >= 5_000 {
            savePositionNow()
        }
    }

    private func savePositionNow() {
        guard let entryID, let library else { return }
        library.recordPosition(
            entryID: entryID,
            positionMs: currentTimeMs,
            durationMs: durationMs > 0 ? durationMs : nil
        )
        lastSavedPositionMs = currentTimeMs
    }

    static func milliseconds(from time: CMTime) -> Int? {
        guard time.isValid, !time.isIndefinite, time.timescale > 0 else { return nil }
        let seconds = CMTimeGetSeconds(time)
        guard seconds.isFinite, seconds >= 0 else { return nil }
        return Int((seconds * 1000.0).rounded())
    }

    // MARK: - Subtitles

    func loadSubtitleFile(at url: URL, session mine: UInt64? = nil) {
        let session = mine ?? loadSession
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            if session == loadSession {
                subtitleErrorMessage = AppPlaybackError.subtitleUnreadable.message
            }
            return
        }
        let bookmark = try? url.bookmarkData(options: .minimalBookmark)
        loadSubtitleData(data, session: session)
        if session == loadSession, let entryID, let library {
            library.setSubtitleFile(
                entryID: entryID,
                bookmarkData: bookmark,
                fileName: url.lastPathComponent
            )
        }
    }

    func loadSubtitleData(_ data: Data, session mine: UInt64? = nil) {
        let session = mine ?? loadSession
        do {
            let cues = try SubtitleParser.parse(data: data)
            guard session == loadSession else { return }
            if cues.isEmpty {
                subtitleErrorMessage = AppPlaybackError.subtitleEmpty.message
                return
            }
            var timeline = subtitleTimeline
            timeline.cues = cues
            timeline.isEnabled = true
            subtitleTimeline = timeline
            subtitleErrorMessage = nil
            updateActiveSubtitle()
        } catch let error as SubtitleParseError {
            guard session == loadSession else { return }
            subtitleErrorMessage = AppPlaybackError.fromSubtitleParseError(error).message
        } catch {
            guard session == loadSession else { return }
            subtitleErrorMessage = AppPlaybackError.subtitleUnreadable.message
        }
    }

    func toggleSubtitles() {
        var timeline = subtitleTimeline
        timeline.isEnabled.toggle()
        subtitleTimeline = timeline
        if timeline.isEnabled {
            updateActiveSubtitle()
        } else {
            activeSubtitleText = nil
        }
    }

    func increaseSubtitleSize() {
        var timeline = subtitleTimeline
        timeline.sizeStep = min(3, timeline.sizeStep + 1)
        subtitleTimeline = timeline
    }

    func decreaseSubtitleSize() {
        var timeline = subtitleTimeline
        timeline.sizeStep = max(0, timeline.sizeStep - 1)
        subtitleTimeline = timeline
    }

    func shiftSubtitles(byMs delta: Int) {
        var timeline = subtitleTimeline
        let next = max(-60_000, min(60_000, timeline.shiftMs + delta))
        timeline.shiftMs = next
        subtitleTimeline = timeline
        if let entryID, let library {
            library.setSubtitleShift(entryID: entryID, shiftMs: next)
        }
        updateActiveSubtitle()
    }

    private func updateActiveSubtitle() {
        let next: String?
        if subtitleTimeline.isEnabled {
            next = subtitleTimeline.activeText(atMs: currentTimeMs)
        } else {
            next = nil
        }
        if next != activeSubtitleText {
            activeSubtitleText = next
        }
    }

    // MARK: - Cast (only through CastingControlling and CastAvailability)

    // Connects to the TV without a locally loaded item (used by the TV
    // picker when opened from the web player, which casts a captured
    // stream URL separately). Does not depend on currentURL.
    func connectOnly(to device: CastDevice) {
        guard let castModel else { return }
        castSessionActive = true
        castModel.connect(to: device)
        state = .connecting
    }

    // Danish text is prepared BEFORE connecting/loading: the resolver tries
    // existing cues, Danish from OpenSubtitles, then English translated on
    // the device. The picker shows "Forbereder dansk tekst…" while this runs;
    // a failed lookup never blocks the video or fabricates "Dansk aktiv".
    func startCasting(to device: CastDevice) {
        guard let castModel else { return }
        // Nothing loaded locally (web player): connect to the TV only, the
        // stream itself is sent afterwards via the shared CastSessionModel.
        guard let url = currentURL else {
            connectOnly(to: device)
            return
        }
        castPrepGeneration &+= 1
        let mine = castPrepGeneration
        subtitlePreparationMessage = "Forbereder dansk tekst…"
        state = .loading
        Task { @MainActor [weak self] in
            guard let self else { return }
            let resolution = await SubtitleResolver.resolveDanishCues(
                for: self.currentTitle,
                currentCues: self.subtitleTimeline.cues
            )
            guard mine == self.castPrepGeneration else { return }
            self.subtitlePreparationMessage = nil
            if !resolution.cues.isEmpty && resolution.origin != .existing {
                var timeline = self.subtitleTimeline
                timeline.cues = resolution.cues
                self.subtitleTimeline = timeline
                self.updateActiveSubtitle()
            }
            self.savePositionNow()
            self.player.pause()
            self.castSessionActive = true
            castModel.connect(to: device)
            castModel.load(
                url: url,
                title: self.currentTitle,
                startMs: self.currentTimeMs,
                cues: self.subtitleTimeline.cues,
                shiftMs: self.subtitleTimeline.shiftMs
            )
            self.state = .connecting
        }
    }

    /// Cancels an in-flight subtitle preparation (picker dismissed before
    /// connect). The generation bump makes the late resolver result a no-op.
    func cancelCastPreparation() {
        castPrepGeneration &+= 1
        subtitlePreparationMessage = nil
    }

    func stopCasting() {
        castPrepGeneration &+= 1
        subtitlePreparationMessage = nil
        castModel?.stop()
        castSessionActive = false
        // The phone does not resume on its own when casting stops (section 2).
        if case .error = state {
            return
        }
        state = .paused
    }

    private func applyCastState(_ castState: CastState) {
        guard castSessionActive else { return }
        switch castState {
        case .idle:
            state = .idle
        case .connecting:
            state = .connecting
        case .loading:
            state = .loading
        case .playing:
            errorMessage = nil
            state = .playing
        case .paused:
            state = .paused
        case .seeking:
            state = .seeking
        case .reconnecting:
            state = .reconnecting
        case .stopped:
            castSessionActive = false
            state = .stopped
        case .error(let message):
            castSessionActive = false
            errorMessage = message
            state = .error(message)
        }
    }
}
