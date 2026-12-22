import XCTest
@testable import MovieBenchPro

#if canImport(GoogleCast)
/// HTTP Range resolution in `LocalMediaServer` (docs/ARKITEKTUR.md section 9).
/// The resolver is pure, so no listener is started here.
final class LocalMediaServerRangeTests: XCTestCase {

    private typealias Range = LocalMediaServer.ResolvedRange

    private func resolve(_ header: String?, _ total: Int64) -> Range {
        LocalMediaServer.resolveRange(headerValue: header, totalSize: total)
    }

    // MARK: - No header / malformed header -> full body

    func test_ingen_header_giver_hele_filen() {
        let result = resolve(nil, 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: false, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1_000)
    }

    func test_tom_og_whitespace_header_giver_hele_filen() {
        for header in ["", "   ", "\t", "\n"] {
            let result = resolve(header, 1_000)
            XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: false, isUnsatisfiable: false),
                           "header \"\(header)\"")
        }
    }

    func test_header_der_ikke_er_bytes_giver_hele_filen() {
        for header in ["items=0-10", "0-10", "bytes", "bytes", "bytes=="] {
            let result = resolve(header, 1_000)
            XCTAssertEqual(result.start, 0, header)
            XCTAssertEqual(result.end, 999, header)
            XCTAssertFalse(result.isPartial, header)
            XCTAssertFalse(result.isUnsatisfiable, header)
        }
    }

    func test_syntaktisk_ugyldig_range_giver_hele_filen() {
        let malformed = [
            "bytes=abc-def", "bytes=0-abc", "bytes=-", "bytes=--5", "bytes=-5-10",
            "bytes=-0", "bytes=-abc", "bytes=0-1-2", "bytes="
        ]
        for header in malformed {
            let result = resolve(header, 1_000)
            XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: false, isUnsatisfiable: false),
                           "header \"\(header)\"")
        }
    }

    // MARK: - Open range

    func test_aben_range_fra_nul_til_slut() {
        let result = resolve("bytes=0-", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1_000)
    }

    func test_aben_range_fra_midt_i_filen() {
        let result = resolve("bytes=100-", 1_000)
        XCTAssertEqual(result, Range(start: 100, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 900)
    }

    func test_aben_range_ved_sidste_byte() {
        let result = resolve("bytes=999-", 1_000)
        XCTAssertEqual(result, Range(start: 999, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1)
    }

    func test_aben_range_med_start_lidt_efter_slutningen_giver_416() {
        let result = resolve("bytes=1000-", 1_000)
        XCTAssertTrue(result.isUnsatisfiable)
        XCTAssertFalse(result.isPartial)
        XCTAssertEqual(result.contentLength, 0)
    }

    // MARK: - Closed range

    func test_lukket_range() {
        let result = resolve("bytes=0-99", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 99, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_lukket_range_midt_i_filen() {
        let result = resolve("bytes=100-199", 1_000)
        XCTAssertEqual(result, Range(start: 100, end: 199, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_lukket_range_paa_et_enkelt_byte() {
        let result = resolve("bytes=5-5", 1_000)
        XCTAssertEqual(result, Range(start: 5, end: 5, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1)
    }

    func test_lukket_range_der_slutter_praecis_paa_sidste_byte() {
        let result = resolve("bytes=900-999", 1_000)
        XCTAssertEqual(result, Range(start: 900, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_lukket_range_over_slutningen_clampes() {
        let result = resolve("bytes=900-5000", 1_000)
        XCTAssertEqual(result, Range(start: 900, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_lukket_range_fra_nul_og_over_slutningen_giver_hele_filen_som_206() {
        let result = resolve("bytes=0-99999", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1_000)
    }

    func test_start_lidt_efter_slutningen_giver_416() {
        let result = resolve("bytes=1000-1005", 1_000)
        XCTAssertTrue(result.isUnsatisfiable)
        XCTAssertEqual(result.contentLength, 0)
    }

    func test_start_langt_efter_slutningen_giver_416() {
        let result = resolve("bytes=5000-6000", 1_000)
        XCTAssertTrue(result.isUnsatisfiable)
        XCTAssertEqual(result.contentLength, 0)
    }

    func test_omvendt_range_giver_416() {
        let result = resolve("bytes=500-200", 1_000)
        XCTAssertTrue(result.isUnsatisfiable)
        XCTAssertEqual(result.contentLength, 0)
    }

    func test_omvendt_range_ved_nul_giver_416() {
        let result = resolve("bytes=1-0", 1_000)
        XCTAssertTrue(result.isUnsatisfiable)
    }

    // MARK: - Suffix range

    func test_suffix_range_giver_de_sidste_bytes() {
        let result = resolve("bytes=-100", 1_000)
        XCTAssertEqual(result, Range(start: 900, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_suffix_range_stoerre_end_filen_giver_hele_filen() {
        let result = resolve("bytes=-5000", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1_000)
    }

    func test_suffix_range_paa_et_byte() {
        let result = resolve("bytes=-1", 1_000)
        XCTAssertEqual(result, Range(start: 999, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1)
    }

    func test_suffix_range_paa_hele_filen() {
        let result = resolve("bytes=-1000", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 1_000)
    }

    // MARK: - Empty and tiny files

    func test_tom_fil_paa_nul_bytes_giver_hele_filen_uden_416() {
        for header in [nil, "bytes=0-", "bytes=0-0", "bytes=-5", "bytes=5-10"] as [String?] {
            let result = resolve(header, 0)
            XCTAssertEqual(result, Range(start: 0, end: -1, isPartial: false, isUnsatisfiable: false),
                           "header \(header ?? "nil")")
            XCTAssertEqual(result.contentLength, 0, "header \(header ?? "nil")")
        }
    }

    func test_negativ_totalstørrelse_behandles_som_tom_fil() {
        let result = resolve("bytes=0-", -50)
        XCTAssertEqual(result, Range(start: 0, end: -1, isPartial: false, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 0)
    }

    func test_fil_paa_et_byte() {
        XCTAssertEqual(resolve("bytes=0-", 1),
                       Range(start: 0, end: 0, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(resolve("bytes=1-", 1).isUnsatisfiable, true)
        XCTAssertEqual(resolve("bytes=-1", 1),
                       Range(start: 0, end: 0, isPartial: true, isUnsatisfiable: false))
    }

    // MARK: - Tolerant parsing

    func test_store_og_smaa_bogstaver_og_mellemrum_i_header() {
        let expected = Range(start: 10, end: 19, isPartial: true, isUnsatisfiable: false)
        for header in ["BYTES=10-19", "Bytes=10-19", "  bytes=10-19  ", "bytes= 10-19",
                       "bytes=10-19 ", "bytes=10 - 19"] {
            XCTAssertEqual(resolve(header, 1_000), expected, "header \"\(header)\"")
        }
    }

    func test_flere_ranges_bruger_kun_den_foerste() {
        let result = resolve("bytes=0-99, 200-299", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 99, isPartial: true, isUnsatisfiable: false))
        XCTAssertEqual(result.contentLength, 100)
    }

    func test_flere_ranges_hvor_den_foerste_er_ugyldig_giver_hele_filen() {
        let result = resolve("bytes=abc, 200-299", 1_000)
        XCTAssertEqual(result, Range(start: 0, end: 999, isPartial: false, isUnsatisfiable: false))
    }

    // MARK: - contentLength

    func test_contentLength_er_altid_ikke_negativ() {
        let cases: [Range] = [
            Range(start: 0, end: -1, isPartial: false, isUnsatisfiable: false),
            Range(start: 0, end: -1, isPartial: false, isUnsatisfiable: true),
            Range(start: 5, end: 5, isPartial: true, isUnsatisfiable: false),
            Range(start: 5, end: 4, isPartial: true, isUnsatisfiable: false)
        ]
        XCTAssertEqual(cases.map(\.contentLength), [0, 0, 1, 0])
    }
}
#endif
