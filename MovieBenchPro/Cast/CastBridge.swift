// CastBridge.swift
// Thin, unguarded bridge between the player/UI (Builder 1) and the real
// Chromecast implementation. This file is included in BOTH build targets
// (iOS 16 with Google Cast linked, iOS 15 legacy without it), so it must
// compile with and without the GoogleCast module. The real implementation
// lives behind #if canImport(GoogleCast) in LocalMediaServer.swift and
// CastController.swift.

import Foundation
import Combine

/// A Chromecast receiver discovered on the local network.
public struct CastDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

/// Playback states shared with the player state machine (ARKITEKTUR afsnit 2).
public enum CastState: Equatable, Sendable {
    case idle, connecting, loading, playing, paused, seeking, reconnecting, stopped
    case error(String)
}

/// The stable surface Builder 1 codes against. Identical in both targets;
/// in the legacy target there is simply no implementation behind it.
@MainActor
public protocol CastingControlling: AnyObject, ObservableObject {
    var devices: [CastDevice] { get }
    var state: CastState { get }
    var isSubtitleActive: Bool { get }
    var hasStartedOnTV: Bool { get }
    func startDiscovery()
    func stopDiscovery()
    func connect(to device: CastDevice)
    func load(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int)
    func play()
    func pause()
    func seek(toMs: Int)
    func setSubtitleEnabled(_ on: Bool)
    func stop()
}

/// Optional extra surface for captured remote streams (HLS/MP4/MOV/WEBM/MKV
/// picked up by WebPlayerView). Kept OUT of CastingControlling so the 4c
/// contract stays unchanged; callers that need it use
/// CastAvailability.makeStreamCapable(). The concrete CastController conforms
/// to both protocols. In the iOS 15 target makeStreamCapable() is nil.
@MainActor
public protocol CastingStreamControlling: AnyObject {
    func loadStream(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int, contentTypeOverride: String?)
}

enum CastAvailability {
#if canImport(GoogleCast)
    static var isSupported: Bool { true }
    /// Creates the real Cast controller. The first call also configures the
    /// shared GCKCastContext with the Default Media Receiver application ID,
    /// so callers must not touch GCKCastContext.sharedInstance() before this.
    @MainActor static func make() -> (any CastingControlling)? { CastController() }
    /// Creates the stream-capable controller (CastController conforms to both
    /// protocols, so this is the same concrete type as make()).
    @MainActor static func makeStreamCapable() -> (any CastingStreamControlling)? { CastController() }
#else
    static var isSupported: Bool { false }
    @MainActor static func make() -> (any CastingControlling)? { nil }
    @MainActor static func makeStreamCapable() -> (any CastingStreamControlling)? { nil }
#endif
}
