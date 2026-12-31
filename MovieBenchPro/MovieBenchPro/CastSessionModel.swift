import Combine
import Foundation

// Thin observable wrapper around the shared CastingControlling protocol
// (section 4c). The controller is held as an existential, which cannot be
// observed directly, so this wrapper polls its published values and
// republishes changes for SwiftUI.
@MainActor
final class CastSessionModel: ObservableObject {
    @Published private(set) var state: CastState = .idle
    @Published private(set) var devices: [CastDevice] = []
    @Published private(set) var isSubtitleActive = false
    @Published private(set) var hasStartedOnTV = false
    // TV playback position as confirmed by the receiver, in milliseconds.
    @Published private(set) var currentPositionMs = 0

    private let controller: any CastingControlling
    private var timerCancellable: AnyCancellable?

    init(controller: any CastingControlling) {
        self.controller = controller
        refresh()
        timerCancellable = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh()
                }
            }
    }

    func refresh() {
        let nextState = controller.state
        if nextState != state {
            state = nextState
        }
        let nextDevices = controller.devices
        if nextDevices != devices {
            devices = nextDevices
        }
        let nextSubtitleActive = controller.isSubtitleActive
        if nextSubtitleActive != isSubtitleActive {
            isSubtitleActive = nextSubtitleActive
        }
        let nextHasStarted = controller.hasStartedOnTV
        if nextHasStarted != hasStartedOnTV {
            hasStartedOnTV = nextHasStarted
        }
        let nextPosition = currentPosition()
        if nextPosition != currentPositionMs {
            currentPositionMs = nextPosition
        }
    }

    // Reads the receiver-confirmed position from the concrete controller
    // when available (currentPositionMs is not part of the protocol).
    private func currentPosition() -> Int {
        #if canImport(GoogleCast)
        if let castController = controller as? CastController {
            return castController.currentPositionMs
        }
        #endif
        return currentPositionMs
    }

    func startDiscovery() {
        controller.startDiscovery()
        refresh()
    }

    func stopDiscovery() {
        controller.stopDiscovery()
        refresh()
    }

    func connect(to device: CastDevice) {
        controller.connect(to: device)
        refresh()
    }

    func load(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int) {
        controller.load(url: url, title: title, startMs: startMs, cues: cues, shiftMs: shiftMs)
        refresh()
    }

    // True once a receiver connection is active or being established:
    // .connecting after connect(to:) and .loading/.playing/.paused/.seeking/
    // .reconnecting once the receiver is talking. Used by the web player to
    // decide whether a captured stream can be sent to the TV now.
    var isConnectedOrConnecting: Bool {
        switch state {
        case .connecting, .loading, .playing, .paused, .seeking, .reconnecting:
            return true
        case .idle, .stopped, .error:
            return false
        }
    }

    // Loads a remote stream URL directly on the TV (HLS/DASH with the
    // right Content-Type), bypassing the local file server. CastController
    // exposes this outside the CastingControlling protocol; both targets
    // link Google Cast (4.8.6 on iOS 16, 4.8.4 on iOS 15), so the shared
    // controller handles it. If Google Cast were ever absent this is a
    // no-op and the caller must not show a Cast button at all.
    func loadStream(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int, contentTypeOverride: String? = nil) {
        #if canImport(GoogleCast)
        if let castController = controller as? CastController {
            castController.loadStream(
                url: url,
                title: title,
                startMs: startMs,
                cues: cues,
                shiftMs: shiftMs,
                contentTypeOverride: contentTypeOverride
            )
        }
        #endif
        refresh()
    }

    func play() {
        controller.play()
        refresh()
    }

    func pause() {
        controller.pause()
        refresh()
    }

    func seek(toMs: Int) {
        controller.seek(toMs: toMs)
        refresh()
    }

    func setSubtitleEnabled(_ on: Bool) {
        controller.setSubtitleEnabled(on)
        refresh()
    }

    func updateSubtitleCues(_ cues: [SubtitleCue], shiftMs: Int) {
        #if canImport(GoogleCast)
        if let castController = controller as? CastController {
            castController.updateSubtitleCues(cues, shiftMs: shiftMs)
        }
        #endif
    }

    func stop() {
        controller.stop()
        refresh()
    }
}
