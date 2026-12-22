import XCTest
@testable import MovieBenchPro

/// End-to-end tests on complete files that are embedded as base64 in this
/// file. Nothing is read from disk, so the suite runs without the generated
/// fixtures being present.
///
/// All three samples hold the same three Danish cues, one per second, and the
/// same text has been encoded three ways: UTF-8 SRT, UTF-16LE WebVTT with BOM
/// and Windows-1252 SRT. The Windows-1252 sample contains æ ø å Æ Ø Å.
final class SubtitleEmbeddedFixtureTests: XCTestCase {

    // 1
    // 00:00:01,000 --> 00:00:02,000
    // Rød grød med fløde
    //
    // 2
    // 00:00:02,000 --> 00:00:03,500
    // Æbler og pærer
    // på Ørsted
    //
    // 3
    // 00:00:04,000 --> 00:00:05,000
    // Åen løber stille
    private static let srtUTF8 = """
        MQowMDowMDowMSwwMDAgLS0+IDAwOjAwOjAyLDAwMApSw7hkIGdyw7hkIG1lZCBmbMO4ZGUKCjIK
        MDA6MDA6MDIsMDAwIC0tPiAwMDowMDowMyw1MDAKw4ZibGVyIG9nIHDDpnJlcgpww6Ugw5hyc3Rl
        ZAoKMwowMDowMDowNCwwMDAgLS0+IDAwOjAwOjA1LDAwMArDhWVuIGzDuGJlciBzdGlsbGUK
        """

    // The same cues as WebVTT, encoded UTF-16LE with the FF FE byte-order mark.
    private static let vttUTF16LEWithBOM = """
        //5XAEUAQgBWAFQAVAAKAAoAMAAwADoAMAAwADoAMAAxAC4AMAAwADAAIAAtAC0APgAgADAA
        MAA6ADAAMAA6ADAAMgAuADAAMAAwAAoAUgD4AGQAIABnAHIA+ABkACAAbQBlAGQAIABmAGwA
        +ABkAGUACgAKADAAMAA6ADAAMAA6ADAAMgAuADAAMAAwACAALQAtAD4AIAAwADAAOgAwADAA
        OgAwADMALgA1ADAAMAAKAMYAYgBsAGUAcgAgAG8AZwAgAHAA5gByAGUAcgAKAHAA5QAgANgA
        cgBzAHQAZQBkAAoACgAwADAAOgAwADAAOgAwADQALgAwADAAMAAgAC0ALQA+ACAAMAAwADoA
        MAAwADoAMAA1AC4AMAAwADAACgDFAGUAbgAgAGwA+ABiAGUAcgAgAHMAdABpAGwAbABlAAoA
        """

    // The same SRT again, encoded Windows-1252: æ=E6 ø=F8 å=E5 Æ=C6 Ø=D8 Å=C5.
    private static let srtWindows1252 = """
        MQowMDowMDowMSwwMDAgLS0+IDAwOjAwOjAyLDAwMApS+GQgZ3L4ZCBtZWQgZmz4ZGUKCjIK
        MDA6MDA6MDIsMDAwIC0tPiAwMDowMDowMyw1MDAKxmJsZXIgb2cgcOZyZXIKcOUg2HJzdGVk
        CgozCjAwOjAwOjA0LDAwMCAtLT4gMDA6MDA6MDUsMDAwCsVlbiBs+GJlciBzdGlsbGUK
        """

    private static let expectedCues = [
        SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Rød grød med fløde"),
        SubtitleCue(startMs: 2_000, endMs: 3_500, text: "Æbler og pærer\npå Ørsted"),
        SubtitleCue(startMs: 4_000, endMs: 5_000, text: "Åen løber stille")
    ]

    func test_indlejret_utf8_srt_giver_de_forventede_cues() throws {
        let data = TestData.base64(Self.srtUTF8)
        XCTAssertEqual(Array(data.prefix(3)), [0x31, 0x0A, 0x30], "skal være UTF-8 uden BOM")
        XCTAssertEqual(try SubtitleParser.parse(data: data), Self.expectedCues)
    }

    func test_indlejret_utf16le_vtt_giver_samme_cues_som_srt() throws {
        let data = TestData.base64(Self.vttUTF16LEWithBOM)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xFE], "skal starte med UTF-16LE BOM")
        XCTAssertEqual(try SubtitleParser.parse(data: data), Self.expectedCues)
    }

    func test_indlejret_windows1252_srt_giver_samme_cues_som_utf8() throws {
        let data = TestData.base64(Self.srtWindows1252)
        for byte: UInt8 in [0xE6, 0xF8, 0xE5, 0xC6, 0xD8, 0xC5] {
            XCTAssertTrue(data.contains(byte), String(format: "mangler byte %02X", byte))
        }
        XCTAssertEqual(try SubtitleParser.parse(data: data), Self.expectedCues)
    }

    func test_alle_seks_danske_bogstaver_kommer_rigtigt_ud() throws {
        let joined = try SubtitleParser.parse(
            data: TestData.base64(Self.srtWindows1252)
        ).map(\.text).joined(separator: " ")
        for letter in ["æ", "ø", "å", "Æ", "Ø", "Å"] {
            XCTAssertTrue(joined.contains(letter), "mangler \(letter)")
        }
    }

    func test_webvtt_afsender_kan_parses_tilbage_til_samme_cues() throws {
        let vtt = SubtitleParser.toWebVTT(Self.expectedCues, shiftMs: 0)
        XCTAssertTrue(vtt.hasPrefix("WEBVTT\n\n"))
        XCTAssertEqual(try SubtitleParser.parse(data: Data(vtt.utf8)), Self.expectedCues)
    }

    func test_tom_fil_giver_empty() {
        XCTAssertThrowsError(try SubtitleParser.parse(data: Data())) { error in
            XCTAssertEqual(error as? SubtitleParseError, .empty)
        }
    }

    func test_affaldsfil_giver_noCues() {
        let junk = "volapyk uden tidsstempler\nden har ingen gyldige cues\n\nbare mere tekst\n"
        XCTAssertThrowsError(try SubtitleParser.parse(data: Data(junk.utf8))) { error in
            XCTAssertEqual(error as? SubtitleParseError, .noCues)
        }
    }

    func test_forskydning_mod_uret_paa_de_indlejrede_cues() {
        var timeline = SubtitleTimeline(cues: Self.expectedCues)
        timeline.shiftMs = 500
        XCTAssertEqual(timeline.activeText(atMs: 2_750), "Æbler og pærer\npå Ørsted")
        XCTAssertEqual(timeline.activeText(atMs: 2_250), "Rød grød med fløde")
    }
}
