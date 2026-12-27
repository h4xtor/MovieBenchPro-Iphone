import AVFoundation
import Speech
import XCTest
@testable import MovieBenchPro17

/// Builds real films on the simulator from the clips in `fixtures/`.
final class TVFilmTests: XCTestCase {

    /// The simulator shares the Mac's file system, so the checkout is readable.
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("fixtures")

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func clip(_ name: String) -> AVURLAsset {
        AVURLAsset(url: Self.fixtures.appendingPathComponent(name))
    }

    // MARK: - The text track

    func test_tekstsporet_har_ingen_huller() {
        let samples = TVFilm.samples(
            from: [
                SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Et"),
                SubtitleCue(startMs: 1_500, endMs: 2_500, text: "To"),
                SubtitleCue(startMs: 4_000, endMs: 9_000, text: "Tre")
            ],
            filmMs: 5_000
        )
        XCTAssertEqual(samples.map(\.text), ["", "Et", "To", "", "Tre"])
        XCTAssertEqual(samples.map(\.startMs), [0, 1_000, 1_500, 2_500, 4_000])
        XCTAssertEqual(samples.map(\.durationMs), [1_000, 500, 1_000, 1_500, 1_000])
    }

    // MARK: - Text inside the film

    @MainActor
    func test_dansk_tekst_ligger_i_filmen_og_vises_paa_det_rigtige_sekund() async throws {
        let film = clip("ur.mp4")
        let cues = try SubtitleParser.parse(data: Data(contentsOf: Self.fixtures.appendingPathComponent("tekst.srt")))
        let file = folder.appendingPathComponent("tv-film.mp4")
        try await TVFilm.addText(cues, to: film, as: file) { _ in }

        let attachment = XCTAttachment(contentsOfFile: file)
        attachment.name = "tv-film"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Picture and sound are the same, and the index comes before them.
        let copy = AVURLAsset(url: file)
        for kind in [AVMediaType.video, .audio] {
            let before = try await codecs(in: film, kind)
            let after = try await codecs(in: copy, kind)
            XCTAssertEqual(before, after)
        }
        let length = try await copy.load(.duration).wholeMs
        XCTAssertEqual(length, 60_000, accuracy: 200)
        XCTAssertEqual(Array(try boxes(in: file).prefix(2)), ["ftyp", "moov"])

        // iOS lists one text track twice: all of it, and only its forced lines.
        let texts = try await copy.loadMediaSelectionGroup(for: .legible)?.options ?? []
        let full = AVMediaSelectionGroup.mediaSelectionOptions(
            from: texts, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles]
        )
        XCTAssertEqual(full.map(\.extendedLanguageTag), ["da"], texts.map {
            "\($0.displayName) \($0.mediaType.rawValue) kun tvungne: \($0.hasMediaCharacteristic(.containsOnlyForcedSubtitles))"
        }.joined(separator: ", "))

        // Played the way the app plays it: from the phone's own server.
        let server = LocalMediaServer(fileURL: file, subtitleData: nil)
        try await withCheckedThrowingContinuation { (started: CheckedContinuation<Void, Error>) in
            server.start { started.resume(with: $0) }
        }
        defer { server.stop() }
        let controller = PlayerController(library: nil, defaultSubtitleSizeStep: 1)
        controller.load(url: film.url, entryID: nil, title: "Ur", startMs: 3_000, subtitleShiftMs: 0, subtitleURL: nil)
        try await wait("filmen spiller") { controller.state == .playing && controller.player.currentTime().wholeMs > 3_000 }
        controller.tick()
        controller.playEmbedded(url: try XCTUnwrap(server.mediaURL))

        let listener = TextListener()
        let output = AVPlayerItemLegibleOutput()
        output.setDelegate(listener, queue: .main)
        controller.player.currentItem?.add(output)
        try await wait("tekst på sekund 6") { listener.texts["Seks sekunder. Årstiden skifter."] != nil }

        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.currentURL, film.url)
        let shownAt = try XCTUnwrap(listener.texts["Seks sekunder. Årstiden skifter."])
        XCTAssertEqual(shownAt, 6_000, accuracy: 250)
        controller.stop()
    }

    // MARK: - Films Apple TV 3 cannot play

    func test_hevc_i_4k_bliver_til_h264_i_1080p() async throws {
        let film = clip("hevc-51.mp4")
        let before = try await TVFilm.playsOnAppleTV3(film)
        XCTAssertFalse(before)

        let file = folder.appendingPathComponent("omkodet.mp4")
        try await TVFilm.convert(film, to: file) { _ in }
        let after = try await TVFilm.playsOnAppleTV3(AVURLAsset(url: file))
        XCTAssertTrue(after)
    }

    func test_h264_kopieres_uden_omkodning() async throws {
        let plays = try await TVFilm.playsOnAppleTV3(clip("ur.mp4"))
        XCTAssertTrue(plays)
    }

    // MARK: - Sound for the recogniser

    /// In a 5.1 film the speech is in the centre channel only.
    func test_tale_i_midterkanalen_naar_frem() async throws {
        let format = try XCTUnwrap(
            AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)
        )
        let film = clip("hevc-51.mp4")
        let mainSound = try await film.mainSound()
        let sound = AssetInputSequenceProvider(
            asset: film, track: try XCTUnwrap(mainSound), analyzerFormat: format, priority: nil
        )
        var frames = 0
        var loudest = 0
        for try await input in sound.analyzerInputs {
            XCTAssertEqual(input.bufferFormat, format)
            // A new copy each time, so it must live for as long as its memory is read.
            let buffer = input.buffer
            let data = try XCTUnwrap(buffer.int16ChannelData, "Lyden kom som \(buffer.format)")
            withExtendedLifetime(buffer) {
                for frame in 0..<Int(buffer.frameLength) { loudest = max(loudest, abs(Int(data[0][frame]))) }
            }
            frames += Int(buffer.frameLength)
        }
        XCTAssertEqual(Double(frames) / 16_000, 4, accuracy: 0.1)
        XCTAssertGreaterThan(loudest, 2_000)
    }

    // MARK: - Helpers

    private func codecs(in film: AVAsset, _ kind: AVMediaType) async throws -> [String] {
        var found: [String] = []
        for track in try await film.loadTracks(withMediaType: kind) {
            for format in try await track.load(.formatDescriptions) {
                let size = kind == .video ? CMVideoFormatDescriptionGetDimensions(format) : CMVideoDimensions()
                found.append("\(CMFormatDescriptionGetMediaSubType(format)) \(size.width)x\(size.height)")
            }
        }
        return found
    }

    /// Names of the top-level boxes in an MP4 file, in order.
    private func boxes(in file: URL) throws -> [String] {
        let data = try Data(contentsOf: file)
        var names: [String] = []
        var at = 0
        while at + 8 <= data.count {
            let size = data[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            names.append(String(decoding: data[at + 4..<at + 8], as: UTF8.self))
            guard size >= 8 else { break }
            at += size
        }
        return names
    }

    @MainActor
    private func wait(_ what: String, until isTrue: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(30)
        while !isTrue() {
            guard Date() < deadline else { return XCTFail("Ventede forgæves på: \(what)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// Collects the lines the player shows and when each first appeared.
private final class TextListener: NSObject, AVPlayerItemLegibleOutputPushDelegate {
    private(set) var texts: [String: Int] = [:]

    func legibleOutput(
        _ output: AVPlayerItemLegibleOutput,
        didOutputAttributedStrings strings: [NSAttributedString],
        nativeSampleBuffers nativeSamples: [Any],
        forItemTime itemTime: CMTime
    ) {
        for text in strings where texts[text.string] == nil {
            texts[text.string] = itemTime.wholeMs
        }
    }
}
