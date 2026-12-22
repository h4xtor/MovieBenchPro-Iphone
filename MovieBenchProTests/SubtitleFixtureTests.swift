import XCTest
@testable import MovieBenchPro

/// Runs the parser against the generated files in `fixtures/`. They all hold
/// the same 60 Danish cues, one per second, so their cue lists must match.
final class SubtitleFixtureTests: XCTestCase {

    private func cues(from fileName: String) throws -> [SubtitleCue] {
        let data = try FixtureLocator.data(fileName)
        return try SubtitleParser.parse(data: data)
    }

    func test_tekst_srt_giver_60_cues() throws {
        let parsed = try cues(from: "tekst.srt")
        XCTAssertEqual(parsed.count, 60)
        XCTAssertEqual(parsed.first, SubtitleCue(startMs: 0, endMs: 1_000,
                                                  text: "Sekund nul. Vi starter roligt."))
        XCTAssertEqual(parsed[7], SubtitleCue(startMs: 7_000, endMs: 8_000,
                                               text: "Syv sekunder. Ørnen flyver højt."))
        XCTAssertEqual(parsed.last?.startMs, 59_000)
        XCTAssertEqual(parsed.last?.endMs, 60_000)
    }

    func test_tekst_utf16_vtt_giver_samme_cues_som_srt() throws {
        let srt = try cues(from: "tekst.srt")
        let vtt = try cues(from: "tekst-utf16.vtt")
        XCTAssertEqual(vtt, srt)
    }

    func test_tekst_1252_srt_giver_samme_cues_som_srt() throws {
        let srt = try cues(from: "tekst.srt")
        let legacy = try cues(from: "tekst-1252.srt")
        XCTAssertEqual(legacy, srt)
    }

    func test_tekst_1252_indeholder_alle_seks_danske_bogstaver() throws {
        let parsed = try cues(from: "tekst-1252.srt")
        let joined = parsed.map(\.text).joined(separator: " ")
        for letter in ["æ", "ø", "å", "Æ", "Ø", "Å"] {
            XCTAssertTrue(joined.contains(letter), "mangler \(letter)")
        }
    }

    func test_alle_tre_tekstfiler_indeholder_de_seks_danske_bogstaver() throws {
        for fileName in ["tekst.srt", "tekst-utf16.vtt", "tekst-1252.srt"] {
            let joined = try cues(from: fileName).map(\.text).joined(separator: " ")
            for letter in ["æ", "ø", "å", "Æ", "Ø", "Å"] {
                XCTAssertTrue(joined.contains(letter), "\(fileName) mangler \(letter)")
            }
        }
    }

    func test_utf16_filen_har_bom() throws {
        let data = try FixtureLocator.data("tekst-utf16.vtt")
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xFE])
    }

    func test_tom_tekstfil_giver_empty() throws {
        let data = try FixtureLocator.data("tekst-tom.srt")
        XCTAssertTrue(data.isEmpty)
        XCTAssertThrowsError(try SubtitleParser.parse(data: data)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .empty)
        }
    }

    func test_affaldsfil_giver_noCues() throws {
        let data = try FixtureLocator.data("tekst-affald.srt")
        XCTAssertThrowsError(try SubtitleParser.parse(data: data)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .noCues)
        }
    }

    func test_ur_mp4_findes_og_er_lille_nok() throws {
        guard let url = FixtureLocator.url("ur.mp4") else {
            throw XCTSkip("ur.mp4 mangler i repoet")
        }
        let data = try Data(contentsOf: url)
        XCTAssertLessThan(data.count, 200_000)
        // ISO base media file format: the box type "ftyp" sits at offset 4.
        XCTAssertEqual(String(data: data[4..<8], encoding: .ascii), "ftyp")
    }

    func test_ur_mov_findes_og_er_lille_nok() throws {
        guard let url = FixtureLocator.url("ur.mov") else {
            throw XCTSkip("ur.mov mangler i repoet")
        }
        let data = try Data(contentsOf: url)
        XCTAssertLessThan(data.count, 150_000)
        XCTAssertEqual(String(data: data[4..<8], encoding: .ascii), "ftyp")
    }

    func test_forskydning_af_tekst_srt_mod_uret() throws {
        // The cue for second 7 shifted +0.5 s must be active at 7.5 s.
        let parsed = try cues(from: "tekst.srt")
        var timeline = SubtitleTimeline(cues: parsed)
        timeline.shiftMs = 500
        XCTAssertEqual(timeline.activeText(atMs: 7_750), "Syv sekunder. Ørnen flyver højt.")
        XCTAssertEqual(timeline.activeText(atMs: 7_250), "Seks sekunder. Årstiden skifter.")
    }
}
