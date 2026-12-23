import XCTest
@testable import MovieBenchPro

/// Section 4 of the architecture document: the decoding order and the Danish
/// letters. Every step of the chain gets its own test.
final class SubtitleDecodingTests: XCTestCase {

    // MARK: - 1. Byte-order marks

    func test_utf8_uden_bom() {
        let text = SubtitleParser.decode(data: TestData.text(TestData.dansk, as: .utf8),
                                         declaredCharset: nil)
        XCTAssertEqual(text, TestData.dansk)
    }

    func test_utf8_med_bom() {
        let text = SubtitleParser.decode(data: TestData.utf8WithBOM(TestData.dansk),
                                         declaredCharset: nil)
        XCTAssertEqual(text, TestData.dansk)
        XCTAssertFalse(text.hasPrefix("\u{FEFF}"), "BOM må ikke blive en del af teksten")
    }

    func test_utf16le_med_bom() {
        let data = TestData.utf16(TestData.dansk, littleEndian: true, withBOM: true)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: nil), TestData.dansk)
    }

    func test_utf16be_med_bom() {
        let data = TestData.utf16(TestData.dansk, littleEndian: false, withBOM: true)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: nil), TestData.dansk)
    }

    func test_utf16_uden_bom_gaettes_som_little_endian() {
        let data = TestData.utf16WithoutBOM(TestData.dansk, littleEndian: true)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: nil), TestData.dansk)
    }

    func test_utf16_uden_bom_gaettes_som_big_endian() {
        let data = TestData.utf16WithoutBOM(TestData.dansk, littleEndian: false)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: nil), TestData.dansk)
    }

    // MARK: - 2. Declared charset

    func test_erklæret_charset_vinder_over_heuristik() {
        let data = TestData.text(TestData.dansk, as: .windowsCP1252)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: "windows-1252"),
                       TestData.dansk)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: "CP1252"),
                       TestData.dansk)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: "\"windows-1252\""),
                       TestData.dansk)
    }

    func test_ukendt_erklæret_charset_falder_tilbage() {
        let data = TestData.text(TestData.dansk, as: .utf8)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: "x-ukendt"),
                       TestData.dansk)
    }

    func test_erklæret_utf16_gættes() {
        let data = TestData.utf16WithoutBOM(TestData.dansk, littleEndian: true)
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: "utf-16"),
                       TestData.dansk)
    }

    // MARK: - 5. Windows-1252

    func test_windows1252_danske_bogstaver() {
        let text = "æøåÆØÅ"
        let data = TestData.text(text, as: .windowsCP1252)
        // Guard the fixture itself: the bytes must be the single-byte forms.
        XCTAssertEqual([UInt8](data), [0xE6, 0xF8, 0xE5, 0xC6, 0xD8, 0xC5])
        XCTAssertEqual(SubtitleParser.decode(data: data, declaredCharset: nil), text)
    }

    func test_windows1252_i_en_hel_srt() throws {
        let body = """
        1
        00:00:01,000 --> 00:00:02,000
        Rød grød med fløde og æbler

        """
        let data = TestData.text(body, as: .windowsCP1252)
        let cues = try SubtitleParser.parse(data: data)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues.first?.text, "Rød grød med fløde og æbler")
    }

    // MARK: - Garbage

    func test_ugyldige_bytes_giver_erstatningstegn() {
        // 0x81, 0x8D and 0x8F are undefined in Windows-1252 and invalid UTF-8.
        let data = Data([0x81, 0x8D, 0x8F, 0x81])
        let text = SubtitleParser.decode(data: data, declaredCharset: nil)
        XCTAssertTrue(text.contains("\u{FFFD}"))
    }
}
