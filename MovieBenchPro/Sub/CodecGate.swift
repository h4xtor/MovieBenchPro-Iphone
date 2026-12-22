import Foundation

/// Codec verdicts for iOS playback, ported from the Android app's `CodecGate`.
/// The phone has no ffmpeg: H.264 and HEVC are decoded by AVFoundation, Dolby
/// and DTS are not, so those must be re-encoded rather than passed through.
public enum CodecGate {

    public enum CodecVerdict: Equatable {
        case supported
        case needsTranscode
        case unsupported
    }

    public struct Inspection: Equatable {
        public let video: CodecVerdict
        public let audio: CodecVerdict
        public let hasSubtitles: Bool

        public init(video: CodecVerdict, audio: CodecVerdict, hasSubtitles: Bool = false) {
            self.video = video
            self.audio = audio
            self.hasSubtitles = hasSubtitles
        }

        /// True when at least one track has to be re-encoded.
        public var needsTranscode: Bool {
            video == .needsTranscode || audio == .needsTranscode
        }

        /// True when neither track can be played at all.
        public var isUnsupported: Bool {
            video == .unsupported || audio == .unsupported
        }
    }

    // MARK: - Tables

    private static let supportedVideo: Set<String> = ["h264", "avc", "avc1", "hevc", "h265", "hvc1", "hev1"]
    private static let transcodeVideo: Set<String> = [
        "vp8", "vp9", "av1", "av01", "mpeg2", "mpeg-2", "m2v", "mpeg4", "mpeg-4", "mp4v", "divx", "xvid"
    ]

    private static let supportedAudio: Set<String> = ["aac", "mp4a", "mp3", "flac", "opus", "pcm", "lpcm", "sowt", "twos"]
    private static let transcodeAudio: Set<String> = [
        "ac3", "ac-3", "eac3", "e-ac-3", "ec-3", "dts", "dtsc", "dtse", "dtsh", "dtsl", "mlpa",
        "vorbis", "ac4", "ac-4"
    ]

    // MARK: - Public API

    /// Classifies a pair of codec names. A missing name means "nothing of that
    /// kind in the file", which is fine; an unknown name is `unsupported`.
    public static func verdict(videoCodec: String?,
                              audioCodec: String?,
                              hasSubtitles: Bool = false) -> Inspection {
        Inspection(
            video: verdict(videoCodec: videoCodec),
            audio: verdict(audioCodec: audioCodec),
            hasSubtitles: hasSubtitles
        )
    }

    public static func verdict(videoCodec: String?) -> CodecVerdict {
        guard let name = normalize(videoCodec) else { return .supported }
        if supportedVideo.contains(name) { return .supported }
        if transcodeVideo.contains(name) { return .needsTranscode }
        return .unsupported
    }

    public static func verdict(audioCodec: String?) -> CodecVerdict {
        guard let name = normalize(audioCodec) else { return .supported }
        if supportedAudio.contains(name) { return .supported }
        if transcodeAudio.contains(name) { return .needsTranscode }
        return .unsupported
    }

    /// Dolby Digital, Dolby Digital Plus and the whole DTS family. The phone
    /// cannot decode them without a re-encode.
    public static func isDTS(_ audio: String?) -> Bool {
        guard let name = normalize(audio) else { return false }
        return name == "dts" || name == "dtsc" || name == "dtse"
            || name == "dtsh" || name == "dtsl" || name == "mlpa"
    }

    /// True for Dolby Digital / Digital Plus as well.
    public static func isDolby(_ audio: String?) -> Bool {
        guard let name = normalize(audio) else { return false }
        return name == "ac3" || name == "ac-3" || name == "eac3" || name == "e-ac-3" || name == "ec-3"
    }

    // MARK: - Normalisation

    /// Lowercases and maps the common RFC 6381 names onto the short ones:
    /// `avc1.640028` -> `avc1`, `hvc1` -> `hevc`, `mp4a.40.2` -> `aac`.
    static func normalize(_ codec: String?) -> String? {
        guard var value = codec?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !value.isEmpty else { return nil }

        if let dot = value.firstIndex(of: ".") {
            let head = String(value[..<dot])
            let tail = String(value[value.index(after: dot)...])
            switch head {
            case "avc1", "avc3": value = "avc1"
            case "hvc1", "hev1": value = "hevc"
            case "mp4a":
                // 40.x is AAC, 6B is MPEG audio, A5 is AC-3, A6 is E-AC-3.
                if tail.hasPrefix("40") || tail.hasPrefix("66") || tail.hasPrefix("67") || tail.hasPrefix("68") {
                    value = "aac"
                } else if tail.hasPrefix("6b") {
                    value = "mp3"
                } else if tail.hasPrefix("a5") {
                    value = "ac3"
                } else if tail.hasPrefix("a6") {
                    value = "eac3"
                } else {
                    value = "mp4a"
                }
            default:
                value = head
            }
        }
        return value
    }
}
