#if canImport(GoogleCast)
// CastController.swift
// Real Chromecast implementation of CastingControlling, using Google's
// Default Media Receiver (CC1AD845) - no custom receiver registration.
// Hard rules implemented here (ARKITEKTUR afsnit 2, 4c, 5 and 9):
//  - hasStartedOnTV only turns true after the TV stream position has moved
//    forward at least twice; never on session connect or media load.
//  - isSubtitleActive only turns true when the TV reports our text track ID
//    in GCKMediaStatus.activeTrackIDs; never when we merely request it.
//  - At most three reconnection attempts, counted in .reconnecting; the
//    third failure ends in .error with the shared Danish castFailed text.
//  - No auto-restart: after a reconnect the media reloads with autoplay
//    only when playback was running when the connection dropped.
//  - Seeks show the requested position immediately (.seeking + pendingSeek
//    with a 5 s expiry) and fall back to the TV's actual time on timeout.
//  - Every load gets a new generation ID; statuses belonging to an older
//    load/session are dropped and never touch the UI state.

import Foundation
import Combine
import GoogleCast

@MainActor
public final class CastController: NSObject, CastingControlling, CastingStreamControlling {

    // MARK: - Published state (CastingControlling)

    @Published public private(set) var devices: [CastDevice] = []
    @Published public private(set) var state: CastState = .idle
    @Published public private(set) var isSubtitleActive: Bool = false
    @Published public private(set) var hasStartedOnTV: Bool = false

    /// Extra readouts for the player UI (not part of the bridge protocol):
    /// the best known TV position in milliseconds. Optimistic while a seek
    /// is pending, corrected to the TV's actual time on confirm/timeout.
    @Published public private(set) var currentPositionMs: Int = 0
    @Published public private(set) var durationMs: Int = 0

    // MARK: - Constants

    private static let textTrackID: Int = 1
    private static let defaultReceiverAppID = "CC1AD845"
    private static let maxReconnectAttempts = 3
    private static let reconnectDelaySeconds: UInt64 = 1_500_000_000 // 1.5 s between attempts
    private static let seekConfirmToleranceMs = 3_000
    private static let seekExpirySeconds: UInt64 = 5_000_000_000 // 5 s pending-seek expiry
    private static let loadTimeoutSeconds: UInt64 = 15_000_000_000 // 15 s without the TV clock moving
    private static let maxTrackActivationAttempts = 5
    private static let trackActivationDelaySeconds: UInt64 = 1_500_000_000 // 1.5 s between requests

    // MARK: - Private bookkeeping

    private struct PendingLoad {
        let url: URL
        let title: String
        let startMs: Int
        let cues: [SubtitleCue]
        let shiftMs: Int
    }

    private struct CurrentMedia {
        let contentID: String
        let contentType: String
        let title: String
        let subtitleURL: URL?
        /// True when the video itself is a remote http(s) stream handed
        /// straight to the TV receiver; the local server then only carries
        /// the generated WebVTT track and never proxies the video.
        let isRemoteStream: Bool
    }

    private struct PendingSeek {
        let targetMs: Int
        let generation: UInt64
        let showsSeeking: Bool
        let expiresAt: Date
    }

    private var gckDevices: [GCKDevice] = []
    private var targetDevice: GCKDevice?
    private var activeMediaClient: GCKRemoteMediaClient?
    private var server: LocalMediaServer?

    private var loadGeneration: UInt64 = 0
    private var seekGeneration: UInt64 = 0
    private var pendingLoad: PendingLoad?
    private var currentMedia: CurrentMedia?
    private var activeContentID: String?
    private var activeMediaSessionID: Int?

    private var lastStreamPositionSeconds: Double?
    private var positivePositionMoves = 0
    private var lastConfirmedPositionMs: Int = 0
    private var lastPlayerState: GCKMediaPlayerState = .unknown

    private var subtitleRequested = false
    /// Intent for the subtitle shift of the NEXT load (see setSubtitleShiftMs).
    private var pendingSubtitleShiftMs: Int?
    private var didRequestInitialSubtitleTracks = false
    private var trackActivationAttempts = 0
    private var trackActivationTask: Task<Void, Never>?
    private var pendingInitialSeekMs: Int?

    private var pendingSeek: PendingSeek?
    private var seekTimeoutTask: Task<Void, Never>?
    private var loadingTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempts = 0
    private var wasPlayingBeforeDisconnect = false
    private var didCaptureWasPlaying = false
    private var isRestoringAfterReconnect = false
    private var isStopping = false

    private var isSessionListenerRegistered = false
    private var isDiscoveryListenerRegistered = false

    private static var didConfigureCastContext = false

    // MARK: - Lifecycle

    public override init() {
        super.init()
        Self.configureCastContextIfNeeded()
        registerSessionListener()
    }

    /// Configures the shared cast context with the Default Media Receiver
    /// application ID (CC1AD845). Must happen before the first access to
    /// GCKCastContext.sharedInstance(); guarded so double setup is harmless.
    private static func configureCastContextIfNeeded() {
        guard !didConfigureCastContext else { return }
        let criteria = GCKDiscoveryCriteria(applicationID: defaultReceiverAppID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        GCKCastContext.setSharedInstanceWith(options)
        didConfigureCastContext = true
    }

    private var castContext: GCKCastContext { GCKCastContext.sharedInstance() }
    private var discoveryManager: GCKDiscoveryManager { castContext.discoveryManager }
    private var sessionManager: GCKSessionManager { castContext.sessionManager }

    private func registerSessionListener() {
        guard !isSessionListenerRegistered else { return }
        sessionManager.add(self)
        isSessionListenerRegistered = true
    }

    private func unregisterSessionListener() {
        guard isSessionListenerRegistered else { return }
        sessionManager.remove(self)
        isSessionListenerRegistered = false
    }

    // MARK: - Discovery

    public func startDiscovery() {
        Self.configureCastContextIfNeeded()
        isStopping = false
        registerSessionListener()
        let manager = discoveryManager
        if !isDiscoveryListenerRegistered {
            manager.add(self)
            isDiscoveryListenerRegistered = true
        }
        // Seed from devices the SDK already knows about.
        gckDevices = (0..<manager.deviceCount).map { manager.device(at: $0) }
        rebuildDeviceList()
        // SDK 4.5+ turned automatic scanning off; discovery must be started
        // explicitly using the criteria configured on GCKCastOptions.
        manager.startDiscovery()
    }

    public func stopDiscovery() {
        discoveryManager.stopDiscovery()
    }

    private func rebuildDeviceList() {
        devices = gckDevices.map {
            CastDevice(id: $0.deviceID, name: $0.friendlyName ?? $0.deviceID)
        }
    }

    // MARK: - Connect

    public func connect(to device: CastDevice) {
        guard let gckDevice = gckDevices.first(where: { $0.deviceID == device.id }) else {
            state = .error("Der blev ikke fundet nogen TV på netværket.")
            return
        }
        isStopping = false
        reconnectAttempts = 0
        cancelReconnect()
        targetDevice = gckDevice
        registerSessionListener()
        state = .connecting
        sessionManager.startSession(with: gckDevice)
    }

    // MARK: - Load

    /// Changes the subtitle shift for the next load. The WebVTT served to the
    /// TV is generated once per load (SubtitleParser.toWebVTT), so changing
    /// the shift mid-cast does NOT live-update the track the TV is showing;
    /// callers must reload (load(...)) to apply a new shift. This setter only
    /// documents/keeps the intent for the next load and never touches
    /// isSubtitleActive, so it can never produce a false "Dansk aktiv".
    public func setSubtitleShiftMs(_ shiftMs: Int) {
        pendingSubtitleShiftMs = shiftMs
    }

    /// Loads a remote stream URL captured by the web player (e.g. an `.m3u8`
    /// HLS playlist or a direct `.mp4`/`.mov`/`.webm`/`.mkv` file). The stream
    /// URL is handed straight to the receiver; LocalMediaServer only serves
    /// the locally generated `/<uuid>/subs.vtt` track for it. Extra entry
    /// point on the concrete controller — intentionally NOT part of
    /// CastingControlling (ARKITEKTUR 4c) — so the bridge protocol stays
    /// unchanged. The full URL (with any query tokens) is sent to the TV but
    /// never logged; use safeURLString for anything log-shaped.
    public func loadStream(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int, contentTypeOverride: String? = nil) {
        loadInternal(url: url, title: title, startMs: startMs, cues: cues, shiftMs: shiftMs, contentTypeOverride: contentTypeOverride)
    }

    public func load(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int) {
        loadInternal(url: url, title: title, startMs: startMs, cues: cues, shiftMs: shiftMs, contentTypeOverride: nil)
    }

    private func loadInternal(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int, contentTypeOverride: String?) {
        isStopping = false
        loadGeneration += 1
        let generation = loadGeneration

        // A new load invalidates everything about the previous one.
        cancelPendingSeek()
        activeContentID = nil
        activeMediaSessionID = nil
        resetTVStartTracking()
        pendingInitialSeekMs = startMs > 0 ? startMs : nil
        subtitleRequested = !cues.isEmpty
        didRequestInitialSubtitleTracks = false
        cancelTrackActivation()
        trackActivationAttempts = 0
        isSubtitleActive = false
        currentPositionMs = 0
        durationMs = 0

        let request = PendingLoad(url: url, title: title, startMs: startMs, cues: cues, shiftMs: shiftMs)
        pendingLoad = request
        currentMedia = nil

        server?.stop()
        server = nil

        let effectiveShiftMs = pendingSubtitleShiftMs ?? shiftMs
        pendingSubtitleShiftMs = nil
        let vttText = cues.isEmpty ? nil : SubtitleParser.toWebVTT(cues, shiftMs: effectiveShiftMs)
        // The local server exists for (a) local files it must serve itself and
        // (b) the generated WebVTT track. A remote http(s) video is handed to
        // the receiver directly and is never proxied through the server.
        let needsServer = url.isFileURL || vttText != nil

        if needsServer {
            state = .loading
            let newServer = LocalMediaServer(
                fileURL: url.isFileURL ? url : nil,
                subtitleData: vttText.map { Data($0.utf8) }
            )
            server = newServer
            newServer.start { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self, generation == self.loadGeneration else { return }
                    switch result {
                    case .success:
                        guard newServer.mediaURL != nil || !url.isFileURL else {
                            state = .error("Kunne ikke dele filen med TV'et.")
                            return
                        }
                        self.currentMedia = self.makeCurrentMedia(
                            request: request,
                            mediaURLString: newServer.mediaURL?.absoluteString ?? url.absoluteString,
                            subtitleURL: newServer.subtitleURL,
                            contentTypeOverride: contentTypeOverride
                        )
                        self.queueLoadIfPossible()
                    case .failure:
                        state = .error("Kunne ikke dele filen med TV'et.")
                    }
                }
            }
        } else {
            currentMedia = makeCurrentMedia(
                request: request,
                mediaURLString: url.absoluteString,
                subtitleURL: nil,
                contentTypeOverride: contentTypeOverride
            )
            state = .loading
            queueLoadIfPossible()
        }
    }

    private func makeCurrentMedia(request: PendingLoad, mediaURLString: String, subtitleURL: URL?, contentTypeOverride: String? = nil) -> CurrentMedia {
        CurrentMedia(
            contentID: mediaURLString,
            contentType: contentTypeOverride ?? Self.mediaContentType(for: request.url),
            title: request.title,
            subtitleURL: subtitleURL,
            isRemoteStream: Self.isRemoteStreamURL(request.url)
        )
    }

    /// True for http(s) URLs handed straight to the receiver (no local file,
    /// no proxying through LocalMediaServer).
    static func isRemoteStreamURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// Cast content type for a stream URL: HLS playlists (`.m3u8` path or
    /// `?format=m3u8`), MP4/MOV/WEBM/MKV by extension, MP4 as fallback.
    static func mediaContentType(for url: URL) -> String {
        let path = url.path.lowercased()
        if path.hasSuffix(".m3u8") { return "application/vnd.apple.mpegurl" }
        if let query = url.query?.lowercased(), query.contains("format=m3u8") {
            return "application/vnd.apple.mpegurl"
        }
        switch url.pathExtension.lowercased() {
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "mp4", "m4v": return "video/mp4"
        default: return "video/mp4"
        }
    }

    /// URL string safe for logging: scheme/host/path only, query and fragment
    /// stripped so stream tokens never reach logs. Local stand-in for
    /// StreamFilter.safe so the Cast module compiles without that dependency.
    static func safeURLString(_ url: URL) -> String {
        var components = URLComponents()
        components.scheme = url.scheme
        components.host = url.host
        components.port = url.port
        components.path = url.path
        return components.string ?? url.path
    }

    /// Hands the prepared media to the receiver when a media client exists.
    /// When the session is not up yet, the load stays pending and is queued
    /// from the session-started callback instead.
    private func queueLoadIfPossible(autoplay: Bool = true) {
        guard let media = currentMedia, let client = activeMediaClient else { return }
        let information = buildMediaInformation(media: media)
        let options = GCKMediaLoadOptions()
        options.autoplay = autoplay
        activeContentID = media.contentID
        state = .loading
        startLoadingTimeout()
        client.loadMedia(information, with: options)
    }

    /// Starts the ceiling on how long the cast may sit in .loading without
    /// the TV clock moving. If the receiver never reports two forward
    /// streamPosition steps (e.g. it says "playing" but stays at 0 s), the
    /// user gets a Danish error instead of an endless "Indlæser…".
    private func startLoadingTimeout() {
        loadingTimeoutTask?.cancel()
        loadingTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.loadTimeoutSeconds)
            guard let self, !Task.isCancelled, !self.isStopping,
                  self.state == .loading, !self.hasStartedOnTV else { return }
            self.loadingTimeoutTask = nil
            self.cancelReconnect()
            self.cancelPendingSeek()
            self.server?.stop()
            self.server = nil
            self.isRestoringAfterReconnect = false
            self.state = .error("Kunne ikke forbinde til TV'et efter tre forsøg.")
        }
    }

    private func cancelLoadingTimeout() {
        loadingTimeoutTask?.cancel()
        loadingTimeoutTask = nil
    }

    private func buildMediaInformation(media: CurrentMedia) -> GCKMediaInformation {
        let builder = GCKMediaInformationBuilder(contentID: media.contentID)
        builder.streamType = .buffered
        builder.contentType = media.contentType

        let metadata = GCKMediaMetadata(metadataType: .movie)
        metadata.setString(media.title, forKey: kGCKMetadataKeyTitle)
        builder.metadata = metadata

        if let subtitleURL = media.subtitleURL,
           let track = GCKMediaTrack(
               identifier: Self.textTrackID,
               contentIdentifier: subtitleURL.absoluteString,
               contentType: "text/vtt",
               type: .text,
               textSubtype: .subtitles,
               name: "Dansk",
               languageCode: "da",
               customData: nil
           ) {
            builder.mediaTracks = [track]
        }
        return builder.build()
    }

    // MARK: - Transport controls

    public func play() {
        activeMediaClient?.play()
    }

    public func pause() {
        activeMediaClient?.pause()
    }

    public func seek(toMs: Int) {
        performSeek(toMs: toMs, showsSeeking: true)
    }

    private func performSeek(toMs: Int, showsSeeking: Bool) {
        // Seeks during a reconnect or before anything has been handed to the
        // TV are dropped: there is no live receiver to seek on, and wiping the
        // .reconnecting state would corrupt the retry counter's restore flow.
        // The initial-position seek after a load is also routed through here
        // while state is .loading, so .loading must stay allowed.
        guard let client = activeMediaClient, currentMedia != nil,
              state != .reconnecting, state != .stopped else { return }
        if case .error = state { return }
        let targetMs = max(0, toMs)
        let wasPaused = state == .paused || lastPlayerState == .paused

        seekGeneration += 1
        let generation = seekGeneration
        pendingSeek = PendingSeek(
            targetMs: targetMs,
            generation: generation,
            showsSeeking: showsSeeking,
            expiresAt: Date().addingTimeInterval(5)
        )
        // Show the requested position immediately (requirement: optimistic UI).
        currentPositionMs = targetMs
        if showsSeeking {
            state = .seeking
        }

        let options = GCKMediaSeekOptions()
        options.interval = TimeInterval(targetMs) / 1000.0
        options.resumeState = wasPaused ? .pause : .play
        client.seek(with: options)

        seekTimeoutTask?.cancel()
        seekTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.seekExpirySeconds)
            guard let self, !Task.isCancelled,
                  let pending = self.pendingSeek,
                  pending.generation == generation,
                  Date() >= pending.expiresAt else { return }
            // The TV never landed near the target: fall back to its actual time.
            self.pendingSeek = nil
            self.currentPositionMs = self.lastConfirmedPositionMs
            if self.lastPlayerState == .playing {
                self.state = self.hasStartedOnTV ? .playing : .loading
            } else {
                self.state = .paused
            }
        }
    }

    private func cancelPendingSeek() {
        seekTimeoutTask?.cancel()
        seekTimeoutTask = nil
        pendingSeek = nil
    }

    // MARK: - Subtitles

    /// Requests the text track on the receiver. The flag isSubtitleActive is
    /// NEVER set here — it only turns true when a later GCKMediaStatus reports
    /// the track ID in activeTrackIDs. Up to `maxTrackActivationAttempts`
    /// spaced requests handle the common case where the receiver silently
    /// ignores the first setActiveTrackIDs call right after loadMedia.
    private func requestTrackActivation() {
        // Idempotent: only while the user wants subtitles and the TV has not
        // yet confirmed the track. The flag itself is set solely from status.
        guard subtitleRequested, !isSubtitleActive,
              currentMedia?.subtitleURL != nil,
              let client = activeMediaClient else { return }
        guard trackActivationAttempts < Self.maxTrackActivationAttempts else { return }
        trackActivationAttempts += 1
        client.setActiveTrackIDs([NSNumber(value: Self.textTrackID)])
        if trackActivationAttempts < Self.maxTrackActivationAttempts && !isSubtitleActive {
            cancelTrackActivation()
            trackActivationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: Self.trackActivationDelaySeconds)
                guard let self, !Task.isCancelled, !self.isStopping,
                      self.subtitleRequested, !self.isSubtitleActive,
                      self.currentMedia?.subtitleURL != nil else { return }
                self.trackActivationTask = nil
                self.requestTrackActivation()
            }
        }
    }

    private func cancelTrackActivation() {
        trackActivationTask?.cancel()
        trackActivationTask = nil
    }

    public func setSubtitleEnabled(_ on: Bool) {
        subtitleRequested = on
        cancelTrackActivation()
        guard let client = activeMediaClient, currentMedia?.subtitleURL != nil else { return }
        if on {
            trackActivationAttempts = 0
            requestTrackActivation()
        } else {
            // Turning subtitles off is local intent: the TV stops rendering
            // the track once it applies the empty set. Clear the flag at once
            // so the UI never claims "Dansk aktiv" while the user asked for
            // subtitles off; the next TV status keeps it false until the
            // track is requested again and confirmed.
            isSubtitleActive = false
            client.setActiveTrackIDs([])
        }
    }

    /// Adds or replaces subtitle cues after the first load (the web player
    /// may resolve a captured/translated track late). Regenerates the VTT on
    /// the local server and reloads the current media with the text track,
    /// preserving the TV position. No-op when there is no active media.
    public func updateSubtitleCues(_ cues: [SubtitleCue], shiftMs: Int) {
        guard !cues.isEmpty, currentMedia != nil else { return }
        subtitleRequested = true
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: shiftMs)
        let data = Data(vtt.utf8)

        if let server {
            server.updateSubtitleData(data)
            if currentMedia?.subtitleURL == nil, let url = server.subtitleURL {
                replaceCurrentMediaSubtitleURL(url)
            }
            reloadMediaWithUpdatedTrack()
        } else {
            // Remote stream started without subtitles: create a subtitle-only
            // server (it never proxies the video) and reload with the track.
            let newServer = LocalMediaServer(fileURL: nil, subtitleData: data)
            server = newServer
            newServer.start { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self, !self.isStopping, self.server === newServer else { return }
                    guard case .success = result, let url = newServer.subtitleURL else { return }
                    self.replaceCurrentMediaSubtitleURL(url)
                    self.reloadMediaWithUpdatedTrack()
                }
            }
        }
    }

    private func replaceCurrentMediaSubtitleURL(_ url: URL) {
        guard let media = currentMedia else { return }
        currentMedia = CurrentMedia(
            contentID: media.contentID,
            contentType: media.contentType,
            title: media.title,
            subtitleURL: url,
            isRemoteStream: media.isRemoteStream
        )
    }

    private func reloadMediaWithUpdatedTrack() {
        guard currentMedia != nil else { return }
        cancelTrackActivation()
        trackActivationAttempts = 0
        didRequestInitialSubtitleTracks = false
        // The reload creates a new media session ID; forget the old one or
        // every post-reload status would be dropped by the session guard.
        activeMediaSessionID = nil
        // Seek back to the last confirmed TV position after the reload so the
        // late track does not restart the film at zero.
        if lastConfirmedPositionMs > 1_000 {
            pendingInitialSeekMs = lastConfirmedPositionMs
        }
        let wasPlaying = state == .playing || lastPlayerState == .playing
        queueLoadIfPossible(autoplay: wasPlaying)
    }

    // MARK: - Stop / cleanup

    public func stop() {
        isStopping = true
        loadGeneration += 1 // invalidate any in-flight server start completion
        cancelReconnect()
        cancelPendingSeek()
        if let client = activeMediaClient {
            client.remove(self)
            activeMediaClient = nil
        }
        sessionManager.endSessionAndStopCasting(true)
        unregisterSessionListener()
        if isDiscoveryListenerRegistered {
            discoveryManager.remove(self)
            isDiscoveryListenerRegistered = false
        }
        discoveryManager.stopDiscovery()
        resetCastState()
        state = .stopped
        // isStopping stays true until the next connect()/load() so a late
        // session-ended callback cannot resurrect a stopped cast.
    }

    /// Clears every trace of the current cast: server, timers, media identity
    /// and TV tracking. Shared by stop() and handleCancelled() so a cancelled
    /// stream can never be auto-loaded again by the next connect()/didStart.
    private func resetCastState() {
        cancelReconnect()
        cancelPendingSeek()
        cancelLoadingTimeout()
        cancelTrackActivation()
        trackActivationAttempts = 0
        server?.stop()
        server = nil

        pendingLoad = nil
        currentMedia = nil
        activeContentID = nil
        activeMediaSessionID = nil
        targetDevice = nil
        pendingInitialSeekMs = nil
        reconnectAttempts = 0
        wasPlayingBeforeDisconnect = false
        didCaptureWasPlaying = false
        isRestoringAfterReconnect = false
        isSubtitleActive = false
        currentPositionMs = 0
        durationMs = 0
        resetTVStartTracking()
    }

    // MARK: - Reconnection

    private func cancelReconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
    }

    private func captureWasPlayingBeforeDisconnect() {
        guard !didCaptureWasPlaying else { return }
        didCaptureWasPlaying = true
        wasPlayingBeforeDisconnect = state == .playing || lastPlayerState == .playing
    }

    /// True for the Cast SDK's cancelled error (e.g. the user rejected the
    /// Cast terms of service, or the session was cancelled by the platform).
    /// Google's 4.8.4 release notes: the app must NOT automatically retry
    /// when a cast fails or disconnects with GCKErrorCodeCancelled.
    static func isCancelledError(_ error: Error?) -> Bool {
        guard let error else { return false }
        // The SDK may surface the error as a GCKError or as a bridged
        // NSError in kGCKErrorDomain; accept both shapes.
        if let gckError = error as? GCKError {
            return gckError.code == GCKErrorCode.cancelled.rawValue
        }
        let nsError = error as NSError
        return nsError.domain == kGCKErrorDomain
            && nsError.code == GCKErrorCode.cancelled.rawValue
    }

    /// Ends a cancelled cast without any reconnect attempt: clears ALL state
    /// like stop() does (minus the session teardown, which already happened)
    /// so the cancelled stream can never be auto-loaded by a later didStart.
    private func handleCancelled() {
        resetCastState()
        state = .stopped
    }

    /// Schedules the next reconnection attempt, or fails permanently after
    /// the third attempt with the shared Danish castFailed message.
    private func attemptReconnection() {
        guard !isStopping else { return }
        captureWasPlayingBeforeDisconnect()

        guard reconnectAttempts < Self.maxReconnectAttempts, let device = targetDevice else {
            failAfterReconnectExhausted()
            return
        }
        reconnectAttempts += 1
        state = .reconnecting
        isRestoringAfterReconnect = true

        cancelReconnect()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.reconnectDelaySeconds)
            guard let self, !Task.isCancelled, !self.isStopping, self.state == .reconnecting else { return }
            self.sessionManager.startSession(with: device)
        }
    }

    private func failAfterReconnectExhausted() {
        cancelReconnect()
        cancelPendingSeek()
        cancelLoadingTimeout()
        server?.stop()
        server = nil
        isRestoringAfterReconnect = false
        state = .error("Kunne ikke forbinde til TV'et efter tre forsøg.")
    }

    // MARK: - TV start tracking (hasStartedOnTV)

    private func resetTVStartTracking() {
        cancelLoadingTimeout()
        hasStartedOnTV = false
        positivePositionMoves = 0
        lastStreamPositionSeconds = nil
        lastConfirmedPositionMs = 0
        lastPlayerState = .unknown
    }

    /// Cast only counts as started once the TV's own playback clock has moved
    /// forward with a positive difference at least twice.
    private func trackTVPosition(seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        if let last = lastStreamPositionSeconds, seconds > last + 0.001 {
            positivePositionMoves += 1
            if positivePositionMoves >= 2 && !hasStartedOnTV {
                hasStartedOnTV = true
                cancelLoadingTimeout()
                // Playback is genuinely running on the TV; a future drop is a
                // new incident and gets a fresh set of three attempts.
                reconnectAttempts = 0
            }
        }
        lastStreamPositionSeconds = seconds
        lastConfirmedPositionMs = Int((seconds * 1000).rounded())
    }

    // MARK: - Session / media-client wiring

    private func registerMediaClient(for session: AnyObject) {
        let castSession = (session as? GCKCastSession) ?? sessionManager.currentCastSession
        guard let client = castSession?.remoteMediaClient else { return }
        if let previous = activeMediaClient, previous !== client {
            previous.remove(self)
        }
        activeMediaClient = client
        client.add(self)

        if isRestoringAfterReconnect {
            // Reload the same media at the TV's last confirmed position.
            // Autoplay only when it was playing before the drop (no auto-restart).
            if currentMedia != nil {
                pendingInitialSeekMs = lastConfirmedPositionMs > 0 ? lastConfirmedPositionMs : pendingInitialSeekMs
                didRequestInitialSubtitleTracks = false
                cancelTrackActivation()
                trackActivationAttempts = 0
                queueLoadIfPossible(autoplay: wasPlayingBeforeDisconnect)
            }
            isRestoringAfterReconnect = false
            didCaptureWasPlaying = false
        } else {
            queueLoadIfPossible()
        }
    }

    private func unregisterMediaClient() {
        activeMediaClient?.remove(self)
        activeMediaClient = nil
    }
}

// MARK: - GCKDiscoveryManagerListener

extension CastController: GCKDiscoveryManagerListener {
    public func discoveryManager(_ manager: GCKDiscoveryManager, didInsert device: GCKDevice, at index: UInt) {
        let clamped = min(Int(index), gckDevices.count)
        if let existing = gckDevices.firstIndex(where: { $0.deviceID == device.deviceID }) {
            gckDevices[existing] = device
        } else {
            gckDevices.insert(device, at: clamped)
        }
        rebuildDeviceList()
    }

    public func discoveryManager(_ manager: GCKDiscoveryManager, didUpdate device: GCKDevice, at index: UInt) {
        if let existing = gckDevices.firstIndex(where: { $0.deviceID == device.deviceID }) {
            gckDevices[existing] = device
        } else {
            gckDevices.insert(device, at: min(Int(index), gckDevices.count))
        }
        rebuildDeviceList()
    }

    public func discoveryManager(_ manager: GCKDiscoveryManager, didRemove device: GCKDevice, at index: UInt) {
        gckDevices.removeAll { $0.deviceID == device.deviceID }
        rebuildDeviceList()
    }
}

// MARK: - GCKSessionManagerListener

extension CastController: GCKSessionManagerListener {
    public func sessionManager(_ manager: GCKSessionManager, didStart session: GCKSession) {
        if case .connecting = state {
            state = .loading
        }
        registerMediaClient(for: session)
        if activeMediaClient == nil {
            // Session is up but no media client yet; the load stays pending.
            state = currentMedia == nil ? .connecting : .loading
        }
    }

    public func sessionManager(_ manager: GCKSessionManager, didResume session: GCKSession) {
        registerMediaClient(for: session)
        if state == .reconnecting {
            state = .loading
        }
    }

    public func sessionManager(_ manager: GCKSessionManager, willEnd session: GCKSession) {
        // Cleanup happens in didEnd / stop(); willEnd only marks intent.
    }

    public func sessionManager(_ manager: GCKSessionManager, didEnd session: GCKSession, withError error: Error?) {
        unregisterMediaClient()
        guard !isStopping else { return }
        if Self.isCancelledError(error) {
            // User or platform cancelled the cast (e.g. declined Cast terms):
            // never auto-retry.
            handleCancelled()
        } else if error != nil {
            attemptReconnection()
        } else {
            // Ended cleanly (stopped from the TV or another sender).
            cancelReconnect()
            server?.stop()
            server = nil
            isSubtitleActive = false
            state = .stopped
        }
    }

    public func sessionManager(_ manager: GCKSessionManager, didFailToStart session: GCKSession, withError error: Error) {
        unregisterMediaClient()
        guard !isStopping else { return }
        if Self.isCancelledError(error) {
            handleCancelled()
        } else {
            attemptReconnection()
        }
    }

    public func sessionManager(_ manager: GCKSessionManager, didSuspend session: GCKSession, with reason: GCKConnectionSuspendReason) {
        guard !isStopping, reason == .networkError || reason == .networkNotReachable else { return }
        if case .error = state { return }
        captureWasPlayingBeforeDisconnect()
        state = .reconnecting
        isRestoringAfterReconnect = true
    }
}

// MARK: - GCKRemoteMediaClientListener

extension CastController: GCKRemoteMediaClientListener {
    public func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        guard let status = mediaStatus, client === activeMediaClient else { return }

        // Drop statuses from an older load/session (stale generation guard).
        if let contentID = status.mediaInformation?.contentID,
           let active = activeContentID, contentID != active {
            return
        }
        let sessionID = status.mediaSessionID
        if sessionID != 0 {
            if let active = activeMediaSessionID, active != sessionID {
                return
            }
            if activeMediaSessionID == nil {
                activeMediaSessionID = sessionID
            }
        }

        lastPlayerState = status.playerState
        trackTVPosition(seconds: status.streamPosition)
        let streamDuration = status.mediaInformation?.streamDuration ?? 0
        if streamDuration.isFinite && streamDuration > 0 {
            durationMs = Int((streamDuration * 1000).rounded())
        }

        // Subtitle truth comes from the TV only: the track ID must be present
        // in activeTrackIDs. Requesting a track never sets this flag.
        let activeTrackIDs = Set((status.activeTrackIDs ?? []).map { $0.intValue })
        let confirmedSubtitle = activeTrackIDs.contains(Self.textTrackID)
        isSubtitleActive = currentMedia?.subtitleURL != nil && confirmedSubtitle
        if confirmedSubtitle {
            cancelTrackActivation()
        }

        // First live status after a load: start the activation sequence and
        // honour an initial start position with a single seek.
        if !didRequestInitialSubtitleTracks, status.playerState != .idle, status.playerState != .unknown {
            didRequestInitialSubtitleTracks = true
            requestTrackActivation()
        } else if subtitleRequested && !isSubtitleActive && trackActivationAttempts == 0 {
            requestTrackActivation()
        }
        if let initialSeekMs = pendingInitialSeekMs {
            pendingInitialSeekMs = nil
            if initialSeekMs > 0 {
                performSeek(toMs: initialSeekMs, showsSeeking: false)
            }
        }

        // Seek confirmation: land within 3 s of the target, else keep waiting
        // for the 5 s expiry to fall back to the TV's actual time.
        var seekConfirmed = false
        if let pending = pendingSeek {
            if abs(lastConfirmedPositionMs - pending.targetMs) <= Self.seekConfirmToleranceMs {
                seekConfirmed = true
                cancelPendingSeek()
                currentPositionMs = lastConfirmedPositionMs
            }
        }
        if pendingSeek == nil && !seekConfirmed {
            currentPositionMs = lastConfirmedPositionMs
        }

        // Map the player state, except while an unconfirmed seek is showing.
        if pendingSeek == nil {
            switch status.playerState {
            case .playing:
                // ARKITEKTUR 9: a cast only counts as playing once the TV's
                // own clock has moved (hasStartedOnTV). Until then the
                // player state stays .loading even though the receiver
                // already reports playerState == .playing.
                if hasStartedOnTV {
                    state = .playing
                } else if state != .connecting {
                    state = .loading
                }
            case .paused:
                cancelLoadingTimeout()
                state = .paused
            case .buffering:
                if !hasStartedOnTV {
                    state = .loading
                }
            case .idle, .unknown:
                break
            @unknown default:
                break
            }
        }
    }

    public func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdateWithError error: Error) {
        guard client === activeMediaClient, !isStopping else { return }
        if Self.isCancelledError(error) {
            handleCancelled()
            return
        }
        switch state {
        case .playing, .paused, .seeking, .loading:
            attemptReconnection()
        default:
            break
        }
    }
}

#endif
