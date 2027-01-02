import Foundation

/// One recognised word with its place in the film. `text` keeps its own spaces.
struct SpokenWord: Equatable, Sendable {
    let text: String
    let startMs: Int
    let endMs: Int
}

/// One sentence with its time. Each is translated on its own, so a translation
/// can never slide over to another sentence's time.
struct SpokenSentence: Equatable, Sendable {
    let text: String
    let startMs: Int
    let endMs: Int
}

/// Turns recognised words into subtitle lines. Pure, so it is tested without a phone.
enum SubtitleBuilder {
    private static let lineLength = 42
    private static let pauseMs = 1_000
    private static let longestSentence = 200
    private static let readingMsPerCharacter = 60
    private static let titles: Set<String> = ["mr.", "mrs.", "ms.", "dr.", "st."]

    /// Splits at sentence ends and pauses. `rest` is the tail still being spoken.
    static func split(_ words: [SpokenWord]) -> (sentences: [SpokenSentence], rest: [SpokenWord]) {
        var sentences: [SpokenSentence] = []
        var open: [SpokenWord] = []
        for word in words {
            if let last = open.last, word.startMs - last.endMs >= pauseMs {
                sentences += sentence(open)
                open = []
            }
            open.append(word)
            if endsSentence(open) {
                sentences += sentence(open)
                open = []
            }
        }
        return (sentences, open)
    }

    /// The words as one sentence, or nothing when they hold no letters or digits.
    static func sentence(_ words: [SpokenWord]) -> [SpokenSentence] {
        let text = words.map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = words.first, let last = words.last,
              text.contains(where: { $0.isLetter || $0.isNumber }) else { return [] }
        return [SpokenSentence(text: text, startMs: first.startMs, endMs: max(last.endMs, first.startMs + 1))]
    }

    /// Readable cues: at most two lines, on screen long enough to read, never overlapping.
    static func cues(from sentences: [SpokenSentence]) -> [SubtitleCue] {
        let parts = sentences.flatMap(shortParts)
        return parts.indices.compactMap { index in
            let part = parts[index]
            let readable = part.startMs + max(1_000, part.text.count * readingMsPerCharacter)
            let next = index + 1 < parts.count ? parts[index + 1].startMs : .max
            let end = min(max(part.endMs, readable), next)
            guard end > part.startMs else { return nil }
            return SubtitleCue(startMs: part.startMs, endMs: end, text: twoLines(part.text))
        }
    }

    private static func endsSentence(_ words: [SpokenWord]) -> Bool {
        let last = (words.last?.text ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let bare = last.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)"))
        let closes = bare.last.map { ".?!…。？！".contains($0) } ?? false
        return (closes && !titles.contains(bare))
            || words.reduce(0) { $0 + $1.text.count } >= longestSentence
    }

    /// A long sentence becomes several cues that share its time by length.
    private static func shortParts(_ sentence: SpokenSentence) -> [SpokenSentence] {
        let pieces = chunks(sentence.text, limit: lineLength * 2)
        let total = max(1, pieces.reduce(0) { $0 + $1.count })
        let length = sentence.endMs - sentence.startMs
        var used = 0
        return pieces.map { piece in
            let start = sentence.startMs + length * used / total
            used += piece.count
            return SpokenSentence(text: piece, startMs: start, endMs: sentence.startMs + length * used / total)
        }
    }

    private static func twoLines(_ text: String) -> String {
        let pieces = chunks(text, limit: lineLength)
        guard pieces.count > 1 else { return text }
        return pieces[0] + "\n" + pieces.dropFirst().joined(separator: " ")
    }

    /// Splits between words into pieces of about the same length.
    private static func chunks(_ text: String, limit: Int) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let length = words.joined(separator: " ").count
        let count = (length + limit - 1) / limit
        guard count > 1 else { return [words.joined(separator: " ")] }
        let target = length / count
        var pieces: [String] = []
        var piece = ""
        for word in words {
            if !piece.isEmpty, piece.count >= target || piece.count + 1 + word.count > limit {
                pieces.append(piece)
                piece = ""
            }
            piece += piece.isEmpty ? word : " " + word
        }
        return pieces + [piece]
    }
}
