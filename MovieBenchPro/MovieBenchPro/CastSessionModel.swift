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

    // Loads a remote stream URL directly on the TV (HLS/DASH with the
    // right Content-Type), bypassing the local file server. CastController
    // exposes this outside the CastingControlling protocol; in targets
    // without the Google Cast module (iOS 15 legacy) this is a no-op and
    // the caller must not show a Cast button at all.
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

    func stop() {
        controller.stop()
        refresh()
    }
}
