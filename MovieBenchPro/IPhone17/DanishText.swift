import AVFoundation
import Speech
import SwiftUI
import Translation

/// Makes Danish subtitles on the phone itself and readies the film for AirPlay.
@MainActor
final class DanishText: ObservableObject {
    enum Phase: Equatable {
        case idle
        case busy(String, Double?)
        case ready(String)
        case failed(String)
    }

    /// A film on the phone made from another one, kept until the player closes.
    private struct Copy {
        let original: URL
        let file: URL
    }

    @Published private(set) var phase = Phase.idle
    /// Spoken languages the phone can both recognise and turn into Danish. Nil until iOS has answered.
    @Published private(set) var languages: [Locale]?
    /// Set while iOS checks, and maybe downloads, the two languages.
    @Published private(set) var languageRequest: TranslationSession.Configuration?

    private static let danish = Locale.Language(identifier: "da")
    /// Long enough for the translator to work fast, short enough to show text early.
    private static let sentencesPerBatch = 8

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tv", isDirectory: true)
    private var job: Task<Void, Never>?
    private var afterLanguages: (() -> Void)?
    private var download: Copy?
    private var converted: Copy?
    private var tvCopy: URL?
    private var tvText: SubtitleTimeline?
    private var server: LocalMediaServer?

    init() {
        // A film-sized copy may be left over if the app was closed during AirPlay.
        try? FileManager.default.removeItem(at: folder)
        // Without this the app is paused when the phone locks, and the TV loses the film.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var isBusy: Bool {
        if case .busy = phase { return true }
        return false
    }

    var canTranslate: Bool {
        languages?.contains { !Self.isDanish($0) } ?? true
    }

    /// True when the text was changed after it was put inside the film on the TV.
    func isOutdated(_ timeline: SubtitleTimeline) -> Bool {
        guard let tvText else { return false }
        return tvText.cues != timeline.cues || tvText.shiftMs != timeline.shiftMs
    }

    // MARK: - Languages

    func loadLanguages() async {
        guard languages == nil else { return }
        let translator = LanguageAvailability()
        var usable: [Locale] = []
        for locale in await SpeechTranscriber.supportedLocales {
            let status = await translator.status(from: locale.language, to: Self.danish)
            if Self.isDanish(locale) || status != .unsupported { usable.append(locale) }
        }
        languages = usable.sorted { Self.name(of: $0) < Self.name(of: $1) }
    }

    static func name(of locale: Locale) -> String {
        Locale(identifier: "da_DK").localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    private static func isDanish(_ locale: Locale) -> Bool {
        locale.language.languageCode == danish.languageCode
    }

    /// iOS hands over a session that may ask to download the languages.
    /// It is only valid while the view is on screen, so the work itself uses its own.
    func languagesReady(_ session: TranslationSession) async {
        var problem: Error?
        do { try await session.prepareTranslation() } catch { problem = error }
        // After Stop, a newer request may already be waiting.
        guard !Task.isCancelled, let start = afterLanguages else { return }
        afterLanguages = nil
        languageRequest = nil
        if let problem {
            phase = .failed(Self.message(for: problem))
        } else {
            start()
        }
    }

    // MARK: - Subtitles

    func makeSubtitles(for controller: PlayerController, spoken: Locale) {
        let start = { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.run { try await self.transcribe(controller, spoken: spoken) }
        }
        guard !Self.isDanish(spoken) else { return start() }
        phase = .busy("Gør oversættelsen klar…", nil)
        afterLanguages = start
        languageRequest = TranslationSession.Configuration(source: spoken.language, target: Self.danish)
    }

    private func transcribe(_ controller: PlayerController, spoken: Locale) async throws {
        let film = AVURLAsset(url: try await localFilm(for: controller))
        let filmMs = max(1, try await film.load(.duration).wholeMs)
        let translator = Self.isDanish(spoken)
            ? nil
            : TranslationSession(installedSource: spoken.language, target: Self.danish)
        // The new text fits the sound exactly, so an old shift would only move it wrong.
        // It stays in the library until the new text is saved, in case the user stops.
        controller.subtitleTimeline.shiftMs = 0
        show([], in: controller)
        let progress = report("Laver danske undertekster…")

        var finished: [SpokenSentence] = []
        var waiting: [SpokenSentence] = []
        var open: [SpokenWord] = []
        func translateWaiting() async throws {
            guard let last = waiting.last else { return }
            finished += try await Self.translate(waiting, with: translator)
            waiting = []
            show(SubtitleBuilder.cues(from: finished), in: controller)
            progress(min(1, Double(last.endMs) / Double(filmMs)))
        }

        for try await words in LocalSpeech.words(in: film, locale: spoken) {
            let found = SubtitleBuilder.split(open + words)
            open = found.rest
            waiting += found.sentences
            if waiting.count >= Self.sentencesPerBatch { try await translateWaiting() }
        }
        try Task.checkCancellation()
        waiting += SubtitleBuilder.sentence(open)
        try await translateWaiting()

        guard !finished.isEmpty else { throw AppPlaybackError.speechNotFound }
        try save(SubtitleBuilder.cues(from: finished), for: controller)
        phase = .ready("Danske undertekster er klar.")
    }

    private static func translate(
        _ sentences: [SpokenSentence],
        with translator: TranslationSession?
    ) async throws -> [SpokenSentence] {
        guard let translator else { return sentences }
        let answers = try await translator.translations(
            from: sentences.map { TranslationSession.Request(sourceText: $0.text) }
        )
        return zip(sentences, answers).map { sentence, answer in
            SpokenSentence(text: answer.targetText, startMs: sentence.startMs, endMs: sentence.endMs)
        }
    }

    private func show(_ cues: [SubtitleCue], in controller: PlayerController) {
        var timeline = controller.subtitleTimeline
        timeline.cues = cues
        timeline.isEnabled = true
        controller.subtitleTimeline = timeline
    }

    /// Kept beside the library, so the film opens with its text next time.
    private func save(_ cues: [SubtitleCue], for controller: PlayerController) throws {
        let texts = URL.applicationSupportDirectory.appendingPathComponent("MovieBenchPro/Tekster", isDirectory: true)
        try FileManager.default.createDirectory(at: texts, withIntermediateDirectories: true)
        let file = texts.appendingPathComponent((controller.entryID ?? UUID()).uuidString + ".vtt")
        try Data(SubtitleParser.toWebVTT(cues, shiftMs: 0).utf8).write(to: file, options: .atomic)
        controller.loadSubtitleFile(at: file)
        controller.shiftSubtitles(byMs: 0)
    }

    // MARK: - AirPlay

    /// Builds a copy with the text inside, shares it on the Wi-Fi and plays that copy.
    /// Whatever text is loaded is used, also a file the user opened.
    func prepareAirPlay(for controller: PlayerController) {
        run { [self] in
            let film = try await filmForTV(localFilm(for: controller))
            let text = controller.subtitleTimeline
            let copy = newFile()
            try await TVFilm.addText(
                SubtitleParser.shift(text.cues, byMs: text.shiftMs),
                to: film,
                as: copy,
                progress: report("Lægger teksten ind i filmen…")
            )
            let next = try await share(copy)
            controller.playEmbedded(url: next.address)

            server?.stop()
            if let tvCopy { try? FileManager.default.removeItem(at: tvCopy) }
            server = next.server
            tvCopy = copy
            tvText = text
            phase = .ready("Klar. Tryk på AirPlay-knappen, og vælg dit TV.")
        }
    }

    private func filmForTV(_ file: URL) async throws -> AVAsset {
        let film = AVURLAsset(url: file)
        if try await TVFilm.playsOnAppleTV3(film) { return film }
        if let converted, converted.original == file { return AVURLAsset(url: converted.file) }
        let copy = newFile()
        try await TVFilm.convert(film, to: copy, progress: report("Omkoder filmen til TV'et…"))
        converted = Copy(original: file, file: copy)
        return AVURLAsset(url: copy)
    }

    private func share(_ film: URL) async throws -> (server: LocalMediaServer, address: URL) {
        let server = LocalMediaServer(fileURL: film, subtitleData: nil)
        try await withCheckedThrowingContinuation { (started: CheckedContinuation<Void, Error>) in
            server.start { started.resume(with: $0) }
        }
        guard !Task.isCancelled, let address = server.mediaURL, address.host != "127.0.0.1" else {
            server.stop()
            try Task.checkCancellation()
            throw AppPlaybackError.noWiFi
        }
        return (server, address)
    }

    // MARK: - Shared

    /// The film as a file on the phone. A direct link is downloaded once.
    private func localFilm(for controller: PlayerController) async throws -> URL {
        guard let url = controller.currentURL else { throw AppPlaybackError.fileUnreadable }
        if url.isFileURL { return url }
        if let download, download.original == url { return download.file }
        guard url.pathExtension.lowercased() != "m3u8" else { throw AppPlaybackError.subtitlesNeedFile }

        let progress = report("Henter filmen…")
        let watcher = DownloadWatcher { part in Task { await progress(part) } }
        let (temporary, reply) = try await URLSession.shared.download(from: url, delegate: watcher)
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw AppPlaybackError.httpError }
        let file = newFile(url.pathExtension.isEmpty ? "mp4" : url.pathExtension)
        try FileManager.default.moveItem(at: temporary, to: file)
        download = Copy(original: url, file: file)
        return file
    }

    private func newFile(_ kind: String = "mp4") -> URL {
        folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(kind)
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        phase = .busy("Går i gang…", nil)
        // iOS pauses the work when the screen locks.
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await work()
            } catch {
                phase = Task.isCancelled ? .idle : .failed(Self.message(for: error))
            }
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// Shows a new step and returns what moves its bar. Reports that arrive after the step are dropped.
    private func report(_ text: String) -> TVFilm.Progress {
        phase = .busy(text, nil)
        return { [weak self] part in
            if let self, case .busy(text, _) = self.phase { self.phase = .busy(text, part) }
        }
    }

    func stop() {
        job?.cancel()
        guard afterLanguages != nil else { return }
        afterLanguages = nil
        languageRequest = nil
        phase = .idle
    }

    func close() {
        stop()
        server?.stop()
        server = nil
        download = nil
        converted = nil
        tvCopy = nil
        tvText = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private static func message(for error: Error) -> String {
        switch error {
        case let known as AppPlaybackError:
            return known.message
        case TranslationError.unsupportedLanguagePairing,
             TranslationError.unsupportedSourceLanguage,
             TranslationError.unsupportedTargetLanguage:
            return AppPlaybackError.translationUnsupported.message
        case AVError.diskFull, CocoaError.fileWriteOutOfSpace:
            return AppPlaybackError.diskFull.message
        case is URLError:
            return AppPlaybackError.networkFailed.message
        default:
            let details = error as NSError
            return "\(AppPlaybackError.subtitleMakingFailed.message) (\(details.domain) \(details.code))"
        }
    }
}

/// Reports how much of a download is done, from 0 to 1.
private final class DownloadWatcher: NSObject, URLSessionTaskDelegate {
    private let report: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(report: @escaping @Sendable (Double) -> Void) {
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [report] progress, _ in
            report(progress.fractionCompleted)
        }
    }
}
