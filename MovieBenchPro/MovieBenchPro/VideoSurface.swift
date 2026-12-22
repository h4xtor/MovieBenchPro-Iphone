import AVFoundation
import AVKit
import SwiftUI
import UIKit

// UIView whose backing layer is the player layer, so the same layer can be
// used for inline playback, fullscreen and picture-in-picture.
final class PlayerUIView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer? {
        layer as? AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
    }
}

// Wraps the one shared PlayerUIView. The same view is reused when the
// player switches between inline and fullscreen layouts, so dismantling
// must not tear it down.
struct VideoSurface: UIViewRepresentable {
    let playerView: PlayerUIView
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        playerView.playerLayer?.player = player
        playerView.playerLayer?.videoGravity = .resizeAspect
        playerView.backgroundColor = .black
        return playerView
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer?.player = player
        uiView.playerLayer?.videoGravity = .resizeAspect
    }

    static func dismantleUIView(_ uiView: PlayerUIView, coordinator: Coordinator) {
        // Keep the shared view alive; it moves between layouts.
    }
}

// AirPlay route picker button. Set inside makeUIView as well as through the
// SwiftUI accessibility modifier so the button keeps its identifier.
struct RoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        picker.accessibilityIdentifier = "spiller.airplay"
        picker.tintColor = UIColor(red: 123.0 / 255.0, green: 92.0 / 255.0, blue: 1.0, alpha: 1.0)
        picker.activeTintColor = UIColor(red: 123.0 / 255.0, green: 92.0 / 255.0, blue: 1.0, alpha: 1.0)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.accessibilityIdentifier = "spiller.airplay"
    }
}

// Picture-in-picture backed by the shared player layer. Requires the
// audio background mode, which is set in Info.plist.
@MainActor
final class PictureInPictureManager: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    @Published private(set) var isActive = false

    private var controller: AVPictureInPictureController?

    var isSupported: Bool {
        controller != nil
    }

    init(playerLayer: AVPlayerLayer?) {
        super.init()
        if let playerLayer, AVPictureInPictureController.isPictureInPictureSupported() {
            if let created = AVPictureInPictureController(playerLayer: playerLayer) {
                created.delegate = self
                controller = created
            }
        }
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.isActive = true
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.isActive = false
        }
    }
}
