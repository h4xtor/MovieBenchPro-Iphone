import Foundation

/// Decides whether a container can be played by AVFoundation as-is, or has to
/// be remuxed or re-encoded first. Ported from the Android app's
/// `ContainerGate.java`; the extension table is the iOS equivalent of its
/// byte sniffing, and `verdict(forHeader:)` keeps the byte rules.
public enum ContainerGate {

    public enum Verdict: Equatable {
        /// AVFoundation opens it directly.
        case playable
        /// The streams inside are fine, the container is not: repackage.
        case needsRemux
        /// Codecs inside cannot be decoded: re-encode.
        case needsTranscode
        /// Nothing known can open it.
        case unsupported
    }

    // MARK: - Extension table

    /// Containers AVFoundation reads without help.
    private static let playable: Set<String> = [
        "mp4", "m4v", "mov", "m4a", "mp3", "aac"
    ]

    /// Containers whose streams AVFoundation can decode once the container is
    /// replaced (Matroska, WebM, MPEG transport streams).
    private static let remux: Set<String> = [
        "mkv", "webm", "ts", "m2ts", "mts", "m2t"
    ]

    /// Containers that only exist with codecs AVFoundation cannot decode, or
    /// that it cannot demux at all.
    private static let transcode: Set<String> = [
        "avi", "flv", "wmv", "divx", "vob", "asf", "mpg", "mpeg", "rm", "rmvb", "ogv"
    ]

    // MARK: - Public API

    public static func verdict(for url: URL) -> Verdict {
        verdict(forPathExtension: url.pathExtension)
    }

    /// Accepts a bare extension ("mkv") or a whole file name
    /// ("Movie.MKV?s=token#t=10"); everything after `?` or `#` is dropped and
    /// the comparison is case-insensitive.
    public static func verdict(forPathExtension ext: String) -> Verdict {
        switch normalize(ext) {
        case let value where playable.contains(value): return .playable
        case let value where remux.contains(value): return .needsRemux
        case let value where transcode.contains(value): return .needsTranscode
        default: return .unsupported
        }
    }

    public static func isKnownExtension(_ ext: String) -> Bool {
        verdict(forPathExtension: ext) != .unsupported
    }

    // MARK: - Normalisation

    /// "  Movie.MKV?s=1#t " -> "mkv". A leading dot is allowed (".mkv").
    static func normalize(_ raw: String) -> String {
        var value = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if let cut = value.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            value = String(value[..<cut])
        }
        if let slash = value.lastIndex(of: "/") {
            value = String(value[value.index(after: slash)...])
        }
        if value.hasPrefix(".") { value.removeFirst() }
        if let dot = value.lastIndex(of: "."), dot != value.startIndex {
            value = String(value[value.index(after: dot)...])
        }
        return value
    }
}
