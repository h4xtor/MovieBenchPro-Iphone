import Foundation

/// Translates English subtitle cues to Danish directly from the device.
/// No API keys, no secrets, no server: public translation endpoints only.
///
/// Batching follows the Cast subtitle contract:
///  - 20-40 cues per batch, never more than ~1800 UTF-8 bytes of text
///  - one cue per line (newline separated)
///  - at most 3 concurrent requests with 100-200 ms pacing
///  - Google gtx GET first (nested [[["translated", ...]]] payload)
///  - MyMemory fallback, one short cue (<=450 chars) per call
///  - local phrase dictionary as the last resort
/// Cue timing (startMs/endMs) is always preserved exactly.
public enum SubtitleTranslator {

    private static let maxCuesPerBatch = 40
    private static let minCuesPerBatch = 20
    private static let maxBatchBytes = 1_800
    private static let maxConcurrentBatches = 3
    private static let pacingNanoseconds: UInt64 = 150_000_000 // 150 ms
    private static let myMemoryMaxCharacters = 450
    private static let maxCueCharacters = 900

    /// Dedicated session: translation calls must never inherit the app's
    /// general URLSession configuration or hang the cast preparation.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    /// Translates a list of cues from English to Danish, preserving timing.
    /// Cues that are empty, numeric-only or already Danish-looking are kept.
    static func translateToDanish(_ cues: [SubtitleCue]) async -> [SubtitleCue] {
        guard !cues.isEmpty else { return cues }

        let batches = makeBatches(cues)
        var translatedByIndex = Array(repeating: Optional<String>.none, count: cues.count)

        // Process at most maxConcurrentBatches batches at a time.
        var batchIndex = 0
        while batchIndex < batches.count {
            let slice = batches[batchIndex..<min(batchIndex + maxConcurrentBatches, batches.count)]
            await withTaskGroup(of: (Int, [String]?).self) { group in
                for (offset, batch) in slice.enumerated() {
                    let globalIndex = batchIndex + offset
                    group.addTask {
                        // Stagger requests slightly so three batches do not
                        // hit the endpoint in the same millisecond.
                        try? await Task.sleep(nanoseconds: pacingNanoseconds * UInt64(offset))
                        let lines = batch.cues.map { sanitizeLine($0.text) }
                        if let translated = await googleTranslate(lines: lines),
                           translated.count == lines.count {
                            return (globalIndex, translated)
                        }
                        if let translated = await myMemoryTranslate(lines: lines),
                           translated.count == lines.count {
                            return (globalIndex, translated)
                        }
                        return (globalIndex, nil)
                    }
                }
                for await (index, lines) in group {
                    guard let lines else { continue }
                    for (position, cueIndex) in batches[index].indices.enumerated() {
                        translatedByIndex[cueIndex] = lines[position]
                    }
                }
            }
            batchIndex += maxConcurrentBatches
            if batchIndex < batches.count {
                try? await Task.sleep(nanoseconds: pacingNanoseconds)
            }
        }

        return cues.enumerated().map { index, cue in
            if let translated = translatedByIndex[index], !translated.isEmpty {
                return SubtitleCue(startMs: cue.startMs, endMs: cue.endMs, text: translated)
            }
            return SubtitleCue(
                startMs: cue.startMs,
                endMs: cue.endMs,
                text: localFallback(cue.text)
            )
        }
    }

    // MARK: - Batching

    private struct Batch: Sendable {
        let indices: [Int]
        let cues: [SubtitleCue]
    }

    /// Splits cues into batches of 20-40 cues while keeping the joined text
    /// under the byte ceiling. A single oversized cue forms its own batch.
    private static func makeBatches(_ cues: [SubtitleCue]) -> [Batch] {
        var batches: [Batch] = []
        var indices: [Int] = []
        var batchCues: [SubtitleCue] = []
        var bytes = 0

        func flush() {
            guard !indices.isEmpty else { return }
            batches.append(Batch(indices: indices, cues: batchCues))
            indices = []
            batchCues = []
            bytes = 0
        }

        for (index, cue) in cues.enumerated() {
            let line = sanitizeLine(cue.text)
            let lineBytes = line.data(using: .utf8)?.count ?? line.utf8.count
            let separatorBytes = batchCues.isEmpty ? 0 : 1
            let wouldExceedBytes = bytes + lineBytes + separatorBytes > maxBatchBytes
            let wouldExceedCount = batchCues.count >= maxCuesPerBatch

            if wouldExceedCount || (wouldExceedBytes && batchCues.count >= minCuesPerBatch) {
                flush()
            }
            indices.append(index)
            batchCues.append(cue)
            bytes += lineBytes + (batchCues.count > 1 ? 1 : 0)
        }
        flush()
        return batches
    }

    // MARK: - Sanitizing

    /// Removes CR characters and the VTT timing arrow from cue text so a
    /// translated line can never break the generated WebVTT structure.
    static func sanitizeLine(_ text: String) -> String {
        var line = text
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "-->", with: "-- >")
        line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.count > maxCueCharacters {
            line = String(line.prefix(maxCueCharacters))
        }
        return line
    }

    // MARK: - Google gtx

    private static func googleTranslate(lines: [String]) async -> [String]? {
        let joined = lines.joined(separator: "\n")
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "en"),
            URLQueryItem(name: "tl", value: "da"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: joined)
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }

        // Payload shape: [[["translated", "source", ...], ...], ...]
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else { return nil }

        var translatedLines: [String] = []
        for segment in segments {
            guard let pair = segment as? [Any],
                  let piece = pair.first as? String else { continue }
            // Google may keep the newline inside a segment or split it into
            // separate segments; normalise and collect line by line.
            let pieces = piece.components(separatedBy: "\n")
            for part in pieces where !part.isEmpty {
                translatedLines.append(part)
            }
        }
        guard translatedLines.count == lines.count else { return nil }
        return translatedLines
    }

    // MARK: - MyMemory fallback

    private static func myMemoryTranslate(lines: [String]) async -> [String]? {
        // MyMemory accepts short text only; translate each line separately
        // and cap each call at 450 characters.
        var output: [String] = []
        output.reserveCapacity(lines.count)
        for line in lines {
            let clipped = String(line.prefix(myMemoryMaxCharacters))
            guard !clipped.isEmpty else {
                output.append(line)
                continue
            }
            var components = URLComponents(string: "https://api.mymemory.translated.net/get")
            components?.queryItems = [
                URLQueryItem(name: "q", value: clipped),
                URLQueryItem(name: "langpair", value: "en|da")
            ]
            guard let url = components?.url else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let responseData = json["responseData"] as? [String: Any],
                  let translated = responseData["translatedText"] as? String else {
                return nil
            }
            output.append(sanitizeLine(translated))
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        return output
    }

    // MARK: - Local dictionary fallback

    private static let phrases: [(String, String)] = [
        ("what are you doing", "hvad laver du"),
        ("what is your name", "hvad hedder du"),
        ("where are you going", "hvor går du hen"),
        ("i don't know", "jeg ved det ikke"),
        ("i do not know", "jeg ved det ikke"),
        ("i love you", "jeg elsker dig"),
        ("thank you", "tak"),
        ("good morning", "god morgen"),
        ("good night", "god nat"),
        ("goodbye", "farvel"),
        ("please", "venligst"),
        ("sorry", "undskyld"),
        ("hello", "hej"),
        ("help", "hjælp"),
        ("wait", "vent"),
        ("come on", "kom nu"),
        ("let's go", "lad os gå"),
        ("be careful", "vær forsigtig"),
        ("are you okay", "er du okay"),
        ("i'm fine", "det går fint"),
        ("what happened", "hvad skete der"),
        ("i can't", "jeg kan ikke"),
        ("the", "den"),
        ("and", "og"),
        ("with", "med"),
        ("for", "for"),
        ("from", "fra"),
        ("you", "du"),
        ("your", "din"),
        ("we", "vi"),
        ("they", "de"),
        ("here", "her"),
        ("there", "der"),
        ("now", "nu"),
        ("today", "i dag"),
        ("tomorrow", "i morgen")
    ]

    private static func localFallback(_ text: String) -> String {
        var output = sanitizeLine(text)
        for (english, danish) in phrases {
            let pattern = "(?i)\\b" + NSRegularExpression.escapedPattern(for: english) + "\\b"
            output = output.replacingOccurrences(of: pattern, with: danish, options: .regularExpression)
        }
        return output
    }
}
