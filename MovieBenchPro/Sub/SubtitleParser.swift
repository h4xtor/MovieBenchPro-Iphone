import Foundation

/// Reads SRT and WebVTT with the same code path, because the two formats only
/// differ in what may sit around the timing line.
public enum SubtitleParser {

    /// Decodes the bytes per section 4 and parses the result.
    /// Throws `SubtitleParseError` for a file that yields nothing usable.
    public static func parse(data: Data) throws -> [SubtitleCue] {
        guard !data.isEmpty else { throw SubtitleParseError.empty }

        let text = decode(data: data, declaredCharset: nil)

        // The last-resort decoder marks bytes it could not map with U+FFFD.
        if text.contains("\u{FFFD}") { throw SubtitleParseError.unreadable }

        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw SubtitleParseError.empty
        }

        let cues = parseBlocks(normalized)
        guard !cues.isEmpty else { throw SubtitleParseError.noCues }
        return cues
    }

    /// Decoding only, exposed for tests.
    public static func decode(data: Data, declaredCharset: String?) -> String {
        SubtitleTextDecoder.decode(data: data, declaredCharset: declaredCharset)
    }

    /// Cues with the shift applied, rendered as WebVTT for the TV.
    public static func toWebVTT(_ cues: [SubtitleCue], shiftMs: Int) -> String {
        var output = "WEBVTT\n\n"
        for cue in shift(cues, byMs: shiftMs) {
            output += timestamp(cue.startMs)
            output += " --> "
            output += timestamp(cue.endMs)
            output += "\n"
            output += cue.text
            output += "\n\n"
        }
        return output
    }

    /// The shift as a new list. A cue that would end at or before zero after
    /// the shift is dropped; one that straddles zero is clipped to the start.
    /// Arithmetic is overflow-safe: a shift that would push a cue past Int
    /// bounds simply drops it.
    public static func shift(_ cues: [SubtitleCue], byMs: Int) -> [SubtitleCue] {
        guard byMs != 0 else { return cues }
        var shifted: [SubtitleCue] = []
        shifted.reserveCapacity(cues.count)
        for cue in cues {
            let (start, startOverflow) = cue.startMs.addingReportingOverflow(byMs)
            let (end, endOverflow) = cue.endMs.addingReportingOverflow(byMs)
            guard !startOverflow, !endOverflow else { continue }
            guard end > 0 else { continue }
            shifted.append(
                SubtitleCue(startMs: max(0, start), endMs: end, text: cue.text)
            )
        }
        return shifted
    }

    // MARK: - Blocks

    private static func parseBlocks(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for block in splitIntoBlocks(text) {
            if let cue = parseBlock(block) { cues.append(cue) }
        }
        return cues
    }

    /// A block is separated by at least one blank line. Files in the wild end
    /// with or without the trailing blank line, so the split is lenient.
    private static func splitIntoBlocks(_ text: String) -> [[String]] {
        var blocks: [[String]] = []
        var current: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !current.isEmpty {
                    blocks.append(current)
                    current = []
                }
            } else {
                current.append(trimmed)
            }
        }
        if !current.isEmpty { blocks.append(current) }
        return blocks
    }

    /// True for `KEYWORD`, `KEYWORD …` and `KEYWORD\t…` (the block form),
    /// false for anything glued on like `NOTEBOOK`.
    private static func isStructuralLine(_ upper: String, _ keyword: String) -> Bool {
        if upper == keyword { return true }
        guard upper.hasPrefix(keyword) else { return false }
        let next = upper[upper.index(upper.startIndex, offsetBy: keyword.count)]
        return next == " " || next == "\t"
    }

    private static func parseBlock(_ lines: [String]) -> SubtitleCue? {
        guard let first = lines.first else { return nil }
        let upper = first.uppercased()

        // WebVTT structural blocks carry no cue text. The keyword only counts
        // when it stands alone or is followed by whitespace, so a cue id like
        // NOTEBOOK, STYLEGUIDE or REGIONS falls through and is parsed.
        if isStructuralLine(upper, "WEBVTT") { return nil }
        if isStructuralLine(upper, "NOTE") { return nil }
        if isStructuralLine(upper, "STYLE") { return nil }
        if isStructuralLine(upper, "REGION") { return nil }

        guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else {
            return nil // an SRT sequence number alone, or plain junk
        }

        guard let (startMs, endMs) = parseTiming(lines[timingIndex]) else { return nil }
        // A cue that ends before or at its start can never be shown.
        guard endMs > startMs else { return nil }

        let body = lines[(timingIndex + 1)...]
        let cleaned = cleanText(body)
        guard !cleaned.isEmpty else { return nil }

        return SubtitleCue(startMs: startMs, endMs: endMs, text: cleaned)
    }

    // MARK: - Timing

    /// Accepts `HH:MM:SS,mmm`, `HH:MM:SS.mmm` and the VTT short forms
    /// `MM:SS.mmm`. Anything after the second timestamp (VTT cue settings such
    /// as `align:start position:10%`) is ignored.
    private static func parseTiming(_ line: String) -> (Int, Int)? {
        let halves = line.components(separatedBy: "-->")
        guard halves.count == 2 else { return nil }

        // Any whitespace (space or tab) separates the timestamps from each
        // other and from VTT cue settings; leading/trailing spaces are fine.
        guard let leftToken = halves[0].split(whereSeparator: { $0.isWhitespace }).first,
              let rightToken = halves[1].split(whereSeparator: { $0.isWhitespace }).first,
              let start = parseTimestamp(String(leftToken)),
              let end = parseTimestamp(String(rightToken))
        else { return nil }

        return (start, end)
    }

    private static func parseTimestamp(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Split off the fraction first so both separators behave the same.
        let fraction: String
        let clock: String
        if let comma = trimmed.lastIndex(of: ",") {
            fraction = String(trimmed[trimmed.index(after: comma)...])
            clock = String(trimmed[..<comma])
        } else if let dot = trimmed.lastIndex(of: ".") {
            fraction = String(trimmed[trimmed.index(after: dot)...])
            clock = String(trimmed[..<dot])
        } else {
            return nil
        }

        guard !fraction.isEmpty, fraction.count <= 3,
              fraction.allSatisfy({ $0.isNumber }) else { return nil }

        let parts = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }

        var hours = 0
        var minutes = 0
        var seconds = 0
        if parts.count == 3 {
            guard let value = parseComponent(parts[0], max: 999) else { return nil }
            hours = value
            guard let value = parseComponent(parts[1], max: 59) else { return nil }
            minutes = value
            guard let value = parseComponent(parts[2], max: 59) else { return nil }
            seconds = value
        } else {
            guard let value = parseComponent(parts[0], max: 999) else { return nil }
            minutes = value
            guard let value = parseComponent(parts[1], max: 59) else { return nil }
            seconds = value
        }

        let milliseconds = Int(fraction.padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
        let total = ((hours * 3600) + (minutes * 60) + seconds) * 1000 + milliseconds
        guard total >= 0 else { return nil }
        return total
    }

    private static func parseComponent(_ raw: Substring, max: Int) -> Int? {
        guard !raw.isEmpty, raw.allSatisfy({ $0.isNumber }),
              let value = Int(raw), value <= max else { return nil }
        return value
    }

    private static func timestamp(_ ms: Int) -> String {
        let clamped = max(0, ms)
        let hours = clamped / 3_600_000
        let minutes = (clamped / 60_000) % 60
        let seconds = (clamped / 1_000) % 60
        let millis = clamped % 1_000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, millis)
    }

    // MARK: - Text

    /// Strips the markup that would otherwise show up as literal characters:
    /// `<i>`, `<b>`, `<u>`, `<font color="…">`, VTT `<v Anna>` / `<c.loud>` /
    /// inline timestamps, and ASS overrides such as `{\an8}`.
    private static func cleanText(_ lines: ArraySlice<String>) -> String {
        var kept: [String] = []
        for line in lines {
            var value = line
            value = value.replacingOccurrences(
                of: "<[^>]*>", with: "", options: .regularExpression
            )
            value = value.replacingOccurrences(
                of: "\\{[^}]*\\}", with: "", options: .regularExpression
            )
            value = decodeEntities(value)
            value = value.trimmingCharacters(in: .whitespaces)
            if !value.isEmpty { kept.append(value) }
        }
        return kept.joined(separator: "\n")
    }

    private static func decodeEntities(_ text: String) -> String {
        var value = text
        let table = [
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&apos;": "'",
            "&#39;": "'",
            "&nbsp;": " "
        ]
        for (entity, replacement) in table {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        return value
    }
}
