import Foundation

/// One subtitle cue. Times are whole milliseconds from the start of the file,
/// exactly as the shared model in docs/ARKITEKTUR.md section 4 defines them.
public struct SubtitleCue: Equatable, Sendable {
    public let startMs: Int
    public let endMs: Int
    public let text: String

    public init(startMs: Int, endMs: Int, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public enum SubtitleParseError: Error, Equatable {
    /// The file had no bytes at all.
    case empty
    /// The bytes could not be decoded into text by any of the fallbacks.
    case unreadable
    /// Decoded fine, but contained no valid cue.
    case noCues
}

/// Holds the cues plus the user's presentation settings. The shift is stored
/// beside the cues and never baked into them, so moving it back and forth
/// cannot corrupt the parsed file.
public struct SubtitleTimeline: Equatable {
    public var cues: [SubtitleCue]
    /// Offset in milliseconds, kept inside -60_000 ... 60_000 by the UI layer.
    public var shiftMs: Int
    public var isEnabled: Bool
    /// 0 = Lille, 1 = Normal, 2 = Stor, 3 = Ekstra stor.
    public var sizeStep: Int

    public init(cues: [SubtitleCue]) {
        self.cues = cues
        self.shiftMs = 0
        self.isEnabled = true
        self.sizeStep = 1
    }

    /// The text to show at `ms` of the media, or nil when nothing is active.
    /// A cue covers `[startMs, endMs)` after the shift is applied, so at an
    /// exact boundary the next cue wins and a gap shows nothing.
    ///
    /// The cues do not have to be sorted: every cue is checked, and when two
    /// overlap the one that started first wins (ties keep file order). That is
    /// the same cue a sorted list would return, so the result never depends on
    /// how the parser ordered the blocks.
    ///
    /// The subtraction is overflow-safe so an extreme `shiftMs` yields nil
    /// instead of trapping.
    public func activeText(atMs ms: Int) -> String? {
        guard isEnabled, !cues.isEmpty else { return nil }

        let (difference, overflow) = ms.subtractingReportingOverflow(shiftMs)
        let effective: Int
        if overflow {
            // ms - shiftMs fell below Int.min or above Int.max.
            effective = shiftMs > 0 ? Int.min : Int.max
        } else {
            effective = difference
        }

        var best: SubtitleCue?
        for cue in cues where effective >= cue.startMs && effective < cue.endMs {
            if let current = best {
                if cue.startMs < current.startMs { best = cue }
            } else {
                best = cue
            }
        }
        return best?.text
    }
}
