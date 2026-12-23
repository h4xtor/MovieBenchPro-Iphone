import XCTest
@testable import MovieBenchPro

final class ContainerGateTests: XCTestCase {

    private func verdict(_ ext: String) -> ContainerGate.Verdict {
        ContainerGate.verdict(forPathExtension: ext)
    }

    // MARK: - Playable

    func test_afspillelige_containere() {
        for ext in ["mp4", "m4v", "mov", "m4a", "mp3", "aac"] {
            XCTAssertEqual(verdict(ext), .playable, ext)
            XCTAssertTrue(ContainerGate.isKnownExtension(ext), ext)
        }
    }

    func test_afspillelig_sti_og_url() {
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/Film.MP4")), .playable)
        XCTAssertEqual(ContainerGate.verdict(for: URL(string: "https://cdn.example/a/b/movie.m4v?token=1")!), .playable)
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/sang.mp3")), .playable)
    }

    // MARK: - Remux

    func test_remux_containere() {
        for ext in ["mkv", "webm", "ts", "m2ts", "mts", "m2t"] {
            XCTAssertEqual(verdict(ext), .needsRemux, ext)
            XCTAssertTrue(ContainerGate.isKnownExtension(ext), ext)
        }
    }

    func test_remux_paa_url() {
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/serie.mkv")), .needsRemux)
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/optagelse.ts")), .needsRemux)
    }

    // MARK: - Transcode

    func test_omkodningscontainere() {
        for ext in ["avi", "flv", "wmv", "divx", "vob", "asf", "mpg", "mpeg", "rm", "rmvb", "ogv"] {
            XCTAssertEqual(verdict(ext), .needsTranscode, ext)
            XCTAssertTrue(ContainerGate.isKnownExtension(ext), ext)
        }
    }

    func test_omkodning_paa_url() {
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/gammel.avi")), .needsTranscode)
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/klipp.flv")), .needsTranscode)
    }

    // MARK: - Store og små bogstaver

    func test_store_og_smaa_bogstaver() {
        XCTAssertEqual(verdict("MKV"), .needsRemux)
        XCTAssertEqual(verdict("Mkv"), .needsRemux)
        XCTAssertEqual(verdict("MP4"), .playable)
        XCTAssertEqual(verdict("aVi"), .needsTranscode)
        XCTAssertEqual(verdict("WebM"), .needsRemux)
    }

    // MARK: - Filnavne med query og fragment

    func test_filnavn_med_foerspoergsel_og_anker() {
        XCTAssertEqual(verdict("movie.mkv?s=token"), .needsRemux)
        XCTAssertEqual(verdict("movie.mkv#t=10"), .needsRemux)
        XCTAssertEqual(verdict("movie.mkv?s=token#frag"), .needsRemux)
        XCTAssertEqual(verdict("film.MP4?x=1"), .playable)
        XCTAssertEqual(verdict("gammel.avi?download=1"), .needsTranscode)
        XCTAssertEqual(verdict("https://cdn.example/a/b/clip.webm?token=abc"), .needsRemux)
    }

    func test_filnavn_med_mapper() {
        XCTAssertEqual(verdict("/tmp/film/serie.mkv"), .needsRemux)
        XCTAssertEqual(verdict("C:\\Film\\gammel.avi"), .needsTranscode)
        XCTAssertEqual(verdict("a/b/c/movie.mp4"), .playable)
    }

    func test_punktum_foran_extension() {
        XCTAssertEqual(verdict(".mkv"), .needsRemux)
        XCTAssertEqual(verdict(".mp4"), .playable)
        XCTAssertEqual(verdict(".avi"), .needsTranscode)
    }

    func test_navn_med_flere_punkter() {
        XCTAssertEqual(verdict("Show.S01E02.720p.mkv"), .needsRemux)
        XCTAssertEqual(verdict("The.Matrix.1999.1080p.mp4"), .playable)
        XCTAssertEqual(verdict("backup.avi.bak"), .unsupported)
    }

    // MARK: - Ukendt, tom og nil

    func test_ukendte_extensions_er_unsupported() {
        for ext in ["txt", "jpg", "avif", "m3u8", "vtt", "srt", "mp4x", "m4s", "html", "exe"] {
            XCTAssertEqual(verdict(ext), .unsupported, ext)
            XCTAssertFalse(ContainerGate.isKnownExtension(ext), ext)
        }
    }

    func test_tom_streng_og_mellemrum_er_unsupported() {
        XCTAssertEqual(verdict(""), .unsupported)
        XCTAssertEqual(verdict("   "), .unsupported)
        XCTAssertEqual(verdict("\n"), .unsupported)
        XCTAssertFalse(ContainerGate.isKnownExtension(""))
    }

    func test_url_uden_extension_er_unsupported() {
        XCTAssertEqual(ContainerGate.verdict(for: URL(fileURLWithPath: "/tmp/film")), .unsupported)
        XCTAssertEqual(ContainerGate.verdict(for: URL(string: "https://cdn.example/live/master")!), .unsupported)
    }

    // MARK: - Header-sniffing (byte-reglerne fra Java)

    func test_header_mp4_er_afspillelig() {
        var bytes = Array("....ftypisom".utf8)
        bytes += Array(repeating: 0, count: 32)
        XCTAssertEqual(ContainerGate.verdict(forHeader: bytes), .playable)
    }

    func test_header_mp4_med_ac3_skal_omkodes() {
        var bytes = Array("....ftypisom".utf8)
        bytes += Array(repeating: 0, count: 16)
        bytes += Array("ac-3".utf8)
        XCTAssertEqual(ContainerGate.verdict(forHeader: bytes), .needsTranscode)
    }

    func test_header_mp4_med_av1_skal_omkodes() {
        var bytes = Array("....ftypisom".utf8)
        bytes += Array(repeating: 0, count: 16)
        bytes += Array("av01".utf8)
        XCTAssertEqual(ContainerGate.verdict(forHeader: bytes), .needsTranscode)
    }

    func test_header_avi_flv_og_mkv() {
        var avi = Array("RIFF".utf8)
        avi += [0, 0, 0, 0]
        avi += Array("AVI ".utf8)
        XCTAssertEqual(ContainerGate.verdict(forHeader: avi), .needsTranscode)

        XCTAssertEqual(ContainerGate.verdict(forHeader: Array("FLV".utf8) + [0x01]), .needsTranscode)
        XCTAssertEqual(ContainerGate.verdict(forHeader: [0x1A, 0x45, 0xDF, 0xA3, 0x00]), .needsRemux)
    }

    func test_header_transportstroem_er_remux() {
        var bytes = [UInt8](repeating: 0, count: ContainerGate.tsPacket * 3)
        bytes[0] = 0x47
        bytes[ContainerGate.tsPacket] = 0x47
        bytes[2 * ContainerGate.tsPacket] = 0x47
        XCTAssertEqual(ContainerGate.verdict(forHeader: bytes), .needsRemux)
    }

    func test_header_uden_sync_giver_nil() {
        XCTAssertNil(ContainerGate.verdict(forHeader: []))
        XCTAssertNil(ContainerGate.verdict(forHeader: [0x00, 0x01, 0x02, 0x03]))
        XCTAssertNil(ContainerGate.verdict(forHeader: Array("hello world".utf8)))
    }
}
