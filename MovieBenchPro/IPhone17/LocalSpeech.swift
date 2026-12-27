import AVFoundation
import Speech

/// Turns a film's sound into words on the phone itself. The sound never leaves it.
enum LocalSpeech {

    /// Finished words in film order. Stopping the loop stops the recogniser.
    static func words(in film: AVAsset, locale: Locale) -> AsyncThrowingStream<[SpokenWord], Error> {
        AsyncThrowingStream { output in
            let work = Task {
                do {
                    try await listen(to: film, locale: locale) { output.yield($0) }
                    output.finish()
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in work.cancel() }
        }
    }

    private static func listen(
        to film: AVAsset,
        locale: Locale,
        report: @escaping @Sendable ([SpokenWord]) -> Void
    ) async throws {
        guard let track = try await film.mainSound() else { throw AppPlaybackError.speechNotFound }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange]
        )
        try await install(transcriber, for: locale)
        let sound = try await AssetInputSequenceProvider.provider(
            from: film, track: track, compatibleWith: [transcriber], priority: nil
        )
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let reading: Void = read(transcriber, report: report)
        do {
            let last = try await analyzer.analyzeSequence(sound.analyzerInputs)
            try Task.checkCancellation()
            if let last {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            // Ends the results too, so the reading below never waits forever.
            await analyzer.cancelAndFinishNow()
            throw error
        }
        try await reading
    }

    /// Downloads the language the first time. It stays on the phone afterwards.
    private static func install(_ transcriber: SpeechTranscriber, for locale: Locale) async throws {
        // iOS keeps only a few languages per app, so the unused ones make room.
        if await AssetInventory.reservedLocales.count >= AssetInventory.maximumReservedLocales {
            for old in await AssetInventory.reservedLocales where old.identifier != locale.identifier {
                _ = await AssetInventory.release(reservedLocale: old)
            }
        }
        try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
    }

    private static func read(
        _ transcriber: SpeechTranscriber,
        report: @Sendable ([SpokenWord]) -> Void
    ) async throws {
        for try await result in transcriber.results {
            report(words(in: result.text))
        }
    }

    /// Text without a time of its own (spaces, punctuation) belongs to the word before it.
    static func words(in text: AttributedString) -> [SpokenWord] {
        let words = text.runs.reduce(into: [SpokenWord]()) { words, run in
            let raw = String(text[run.range].characters)
            if let time = run.audioTimeRange {
                words.append(SpokenWord(text: raw, startMs: time.start.wholeMs, endMs: time.end.wholeMs))
            } else if let last = words.popLast() {
                words.append(SpokenWord(text: last.text + raw, startMs: last.startMs, endMs: last.endMs))
            }
        }
        // Two results in a row must not grow together into one word.
        guard let first = words.first else { return [] }
        return [SpokenWord(text: " " + first.text, startMs: first.startMs, endMs: first.endMs)] + words.dropFirst()
    }
}

extension CMTime {
    /// Whole milliseconds, or 0 when the time is unknown.
    var wholeMs: Int { isNumeric ? Int((seconds * 1_000).rounded()) : 0 }
}

extension AVAsset {
    /// The sound track a player would choose: the first one that is switched on.
    func mainSound() async throws -> AVAssetTrack? {
        let tracks = try await loadTracks(withMediaType: .audio)
        for track in tracks {
            if try await track.load(.isEnabled) { return track }
        }
        return tracks.first
    }
}
