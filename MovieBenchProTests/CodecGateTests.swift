import XCTest
@testable import MovieBenchPro

final class CodecGateTests: XCTestCase {

    // MARK: - Video

    func test_h264_og_hevc_understoettes() {
        for codec in ["h264", "H264", "avc", "avc1", "avc1.640028", "avc3.4D401F", "hevc", "h265", "hvc1", "hev1", "hvc1.1.6.L93"] {
            XCTAssertEqual(CodecGate.verdict(videoCodec: codec), .supported, codec)
        }
    }

    func test_vp8_vp9_og_av1_skal_omkodes() {
        for codec in ["vp8", "VP8", "vp9", "VP9", "av1", "av01", "av01.0.05M.08"] {
            XCTAssertEqual(CodecGate.verdict(videoCodec: codec), .needsTranscode, codec)
        }
    }

    func test_mpeg2_og_mpeg4_skal_omkodes() {
        for codec in ["mpeg2", "MPEG-2", "m2v", "mpeg4", "MPEG-4", "mp4v", "divx", "xvid"] {
            XCTAssertEqual(CodecGate.verdict(videoCodec: codec), .needsTranscode, codec)
        }
    }

    func test_ukendt_video_er_unsupported() {
        for codec in ["theora", "h263", "vc1", "rv40"] {
            XCTAssertEqual(CodecGate.verdict(videoCodec: codec), .unsupported, codec)
        }
    }

    func test_manglende_video_er_supported() {
        XCTAssertEqual(CodecGate.verdict(videoCodec: nil), .supported)
        XCTAssertEqual(CodecGate.verdict(videoCodec: ""), .supported)
        XCTAssertEqual(CodecGate.verdict(videoCodec: "   "), .supported)
    }

    // MARK: - Audio

    func test_aac_mp3_flac_opus_og_pcm_understoettes() {
        for codec in ["aac", "AAC", "mp4a", "mp4a.40.2", "mp4a.40.5", "mp3", "mp4a.6B", "flac", "opus", "pcm", "lpcm", "sowt", "twos"] {
            XCTAssertEqual(CodecGate.verdict(audioCodec: codec), .supported, codec)
        }
    }

    func test_ac3_og_eac3_skal_omkodes() {
        for codec in ["ac3", "AC3", "ac-3", "eac3", "EAC3", "e-ac-3", "ec-3", "mp4a.A5", "mp4a.A6"] {
            XCTAssertEqual(CodecGate.verdict(audioCodec: codec), .needsTranscode, codec)
        }
    }

    func test_dts_familien_skal_omkodes() {
        for codec in ["dts", "DTS", "dtsc", "dtse", "dtsh", "dtsl", "mlpa"] {
            XCTAssertEqual(CodecGate.verdict(audioCodec: codec), .needsTranscode, codec)
            XCTAssertTrue(CodecGate.isDTS(codec), codec)
        }
    }

    func test_vorbis_og_ac4_skal_omkodes() {
        for codec in ["vorbis", "VORBIS", "ac4", "ac-4"] {
            XCTAssertEqual(CodecGate.verdict(audioCodec: codec), .needsTranscode, codec)
        }
    }

    func test_ukendt_audio_er_unsupported() {
        for codec in ["speex", "amr", "wmav2", "ape"] {
            XCTAssertEqual(CodecGate.verdict(audioCodec: codec), .unsupported, codec)
        }
    }

    func test_manglende_audio_er_supported() {
        XCTAssertEqual(CodecGate.verdict(audioCodec: nil), .supported)
        XCTAssertEqual(CodecGate.verdict(audioCodec: ""), .supported)
        XCTAssertEqual(CodecGate.verdict(audioCodec: "  "), .supported)
    }

    // MARK: - isDTS og isDolby

    func test_isDTS_afviser_alt_andet() {
        for codec: String? in ["aac", "ac3", "eac3", "mp3", "opus", "pcm", "", nil] {
            XCTAssertFalse(CodecGate.isDTS(codec), codec ?? "nil")
        }
    }

    func test_isDolby_kender_ac3_og_eac3() {
        XCTAssertTrue(CodecGate.isDolby("ac3"))
        XCTAssertTrue(CodecGate.isDolby("ac-3"))
        XCTAssertTrue(CodecGate.isDolby("eac3"))
        XCTAssertTrue(CodecGate.isDolby("ec-3"))
        XCTAssertTrue(CodecGate.isDolby("mp4a.A5"))
        XCTAssertFalse(CodecGate.isDolby("aac"))
        XCTAssertFalse(CodecGate.isDolby("dts"))
        XCTAssertFalse(CodecGate.isDolby(nil))
    }

    // MARK: - Inspection og kombinationer

    func test_inspection_h264_med_aac_er_helt_fin() {
        let result = CodecGate.verdict(videoCodec: "h264", audioCodec: "aac")
        XCTAssertEqual(result.video, .supported)
        XCTAssertEqual(result.audio, .supported)
        XCTAssertFalse(result.needsTranscode)
        XCTAssertFalse(result.isUnsupported)
    }

    func test_inspection_h264_med_dts_skal_omkodes() {
        let result = CodecGate.verdict(videoCodec: "h264", audioCodec: "dts")
        XCTAssertEqual(result.video, .supported)
        XCTAssertEqual(result.audio, .needsTranscode)
        XCTAssertTrue(result.needsTranscode)
        XCTAssertFalse(result.isUnsupported)
    }

    func test_inspection_h264_med_ac3_skal_omkodes() {
        let result = CodecGate.verdict(videoCodec: "h264", audioCodec: "ac3")
        XCTAssertTrue(result.needsTranscode)
    }

    func test_inspection_vp9_med_opus_skal_omkodes() {
        let result = CodecGate.verdict(videoCodec: "vp9", audioCodec: "opus")
        XCTAssertEqual(result.video, .needsTranscode)
        XCTAssertEqual(result.audio, .supported)
        XCTAssertTrue(result.needsTranscode)
    }

    func test_inspection_ukendt_codec_er_unsupported() {
        let result = CodecGate.verdict(videoCodec: "theora", audioCodec: "aac")
        XCTAssertEqual(result.video, .unsupported)
        XCTAssertTrue(result.isUnsupported)
    }

    func test_inspection_med_nil_paa_begge_sider() {
        let result = CodecGate.verdict(videoCodec: nil, audioCodec: nil)
        XCTAssertEqual(result, CodecGate.Inspection(video: .supported, audio: .supported, hasSubtitles: false))
        XCTAssertFalse(result.needsTranscode)
        XCTAssertFalse(result.isUnsupported)
    }

    func test_hasSubtitles_saettes_korrekt() {
        XCTAssertFalse(CodecGate.verdict(videoCodec: "h264", audioCodec: "aac").hasSubtitles)
        XCTAssertTrue(CodecGate.verdict(videoCodec: "h264", audioCodec: "aac", hasSubtitles: true).hasSubtitles)
        XCTAssertTrue(CodecGate.verdict(videoCodec: nil, audioCodec: nil, hasSubtitles: true).hasSubtitles)
        // Undertekster ændrer ikke codec-vurderingen.
        let withSubs = CodecGate.verdict(videoCodec: "hevc", audioCodec: "eac3", hasSubtitles: true)
        XCTAssertEqual(withSubs.video, .supported)
        XCTAssertEqual(withSubs.audio, .needsTranscode)
    }

    func test_inspection_lige_vaerdi() {
        let a = CodecGate.Inspection(video: .supported, audio: .needsTranscode, hasSubtitles: true)
        let b = CodecGate.verdict(videoCodec: "h264", audioCodec: "dts", hasSubtitles: true)
        XCTAssertEqual(a, b)
    }
}
