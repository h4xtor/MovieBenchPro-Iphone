import XCTest
@testable import MovieBenchPro

final class StreamFilterTests: XCTestCase {

    // `typed` is shared static state; every test starts with a fresh URL so
    // the entries from one test cannot leak into another.

    // MARK: - typed / isTyped / isTypedPlaylist

    func test_typed_husker_adresse_og_content_type() {
        let url = "https://cdn.example/play/token-1"
        XCTAssertFalse(StreamFilter.isTyped(url))
        XCTAssertFalse(StreamFilter.isStream(url))

        StreamFilter.typed(url, contentType: "video/mp4")
        XCTAssertTrue(StreamFilter.isTyped(url))
        XCTAssertFalse(StreamFilter.isTypedPlaylist(url))
        XCTAssertTrue(StreamFilter.isStream(url))
    }

    func test_typed_playlist_med_mpegurl() {
        let url = "https://cdn.example/play/token-2"
        StreamFilter.typed(url, contentType: "application/vnd.apple.mpegurl")
        XCTAssertTrue(StreamFilter.isTyped(url))
        XCTAssertTrue(StreamFilter.isTypedPlaylist(url))
        XCTAssertTrue(StreamFilter.isStream(url))
    }

    func test_typed_playlist_med_dash_xml_og_store_bogstaver() {
        let url = "https://cdn.example/play/token-3"
        StreamFilter.typed(url, contentType: "APPLICATION/DASH+XML; charset=utf-8")
        XCTAssertTrue(StreamFilter.isTypedPlaylist(url))
    }

    func test_typed_playlist_vinder_over_tidligere_mp4() {
        let url = "https://cdn.example/play/token-4"
        StreamFilter.typed(url, contentType: "video/mp4")
        XCTAssertFalse(StreamFilter.isTypedPlaylist(url))

        StreamFilter.typed(url, contentType: "application/x-mpegURL")
        XCTAssertTrue(StreamFilter.isTypedPlaylist(url))
    }

    func test_typed_playlist_bliver_playlist_ved_senere_mp4() {
        let url = "https://cdn.example/play/token-5"
        StreamFilter.typed(url, contentType: "application/vnd.apple.mpegurl")
        StreamFilter.typed(url, contentType: "video/mp4")
        XCTAssertTrue(StreamFilter.isTypedPlaylist(url))
    }

    func test_typed_uden_content_type_er_ikke_playlist() {
        let url = "https://cdn.example/play/token-6"
        StreamFilter.typed(url, contentType: nil)
        XCTAssertTrue(StreamFilter.isTyped(url))
        XCTAssertFalse(StreamFilter.isTypedPlaylist(url))
    }

    func test_typed_med_nil_url_goer_intet() {
        StreamFilter.typed(nil, contentType: "application/vnd.apple.mpegurl")
        XCTAssertFalse(StreamFilter.isTyped(nil))
        XCTAssertFalse(StreamFilter.isTypedPlaylist(nil))
        XCTAssertFalse(StreamFilter.isStream(nil))
    }

    func test_isTyped_og_isTypedPlaylist_med_ukendt_og_nil() {
        XCTAssertFalse(StreamFilter.isTyped("https://unknown.example/a.mp4"))
        XCTAssertFalse(StreamFilter.isTypedPlaylist("https://unknown.example/a.mp4"))
        XCTAssertFalse(StreamFilter.isTyped(nil))
        XCTAssertFalse(StreamFilter.isTypedPlaylist(nil))
    }

    func test_typed_rydder_tabellen_naar_den_passerer_200() {
        let prefix = "https://cdn.example/bulk-\(UUID().uuidString)/"
        let urls = (0..<202).map { prefix + String($0) }
        for url in urls { StreamFilter.typed(url, contentType: "video/mp4") }

        // Da listen voksede forbi 200 blev den ryddet; den nyeste er der stadig.
        XCTAssertTrue(StreamFilter.isTyped(urls[201]))
        XCTAssertFalse(StreamFilter.isTyped(urls[0]),
                       "den aeldste post skal vaere ryddet sammen med tabellen")
    }

    func test_typed_er_traadsikker() {
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "streamfilter.test", attributes: .concurrent)
        for index in 0..<50 {
            queue.async(group: group) {
                let url = "https://cdn.example/thread-\(index)"
                StreamFilter.typed(url, contentType: index % 2 == 0 ? "video/mp4" : "application/vnd.apple.mpegurl")
                _ = StreamFilter.isStream(url)
                _ = StreamFilter.isTypedPlaylist(url)
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
    }

    // MARK: - isStream

    func test_isStream_kender_playlister_og_filer() {
        let streams = [
            "https://cdn.example/live/master.m3u8",
            "https://cdn.example/live/master.m3u8?token=abc",
            "https://cdn.example/manifest.mpd",
            "https://cdn.example/movie.mp4",
            "https://cdn.example/MOVIE.MP4",
            "https://cdn.example/video.mkv",
            "https://cdn.example/clip.webm",
            "https://cdn.example/live?format=m3u8&id=1",
            "https://cdn.example/api/manifest?id=7",
            "https://cdn.example/video.avi",
            "https://cdn.example/video.mov",
            "https://cdn.example/video.m4v",
            "https://cdn.example/video.flv"
        ]
        for url in streams {
            XCTAssertTrue(StreamFilter.isStream(url), url)
        }
    }

    func test_isStream_afviser_ikke_medier_og_pseudoprotokoller() {
        for url: String? in [
            "blob:https://cdn.example/1234-5678",
            "blob:https://cdn.example/1234.mp4",
            "data:video/mp4;base64,AAAA",
            "about:blank",
            "https://cdn.example/index.html",
            "https://cdn.example/api/status",
            "https://cdn.example/poster.avif",
            "https://cdn.example/subs/da.vtt",
            "https://cdn.example/subs/da.srt",
            nil
        ] {
            XCTAssertFalse(StreamFilter.isStream(url), url ?? "nil")
        }
    }

    // MARK: - isOldFile

    func test_isOldFile_kender_avi_flv_mov_m4v() {
        for url in [
            "https://cdn.example/old.avi",
            "https://cdn.example/old.flv",
            "https://cdn.example/old.mov",
            "https://cdn.example/old.m4v",
            "https://cdn.example/old.avi?s=token",
            "https://cdn.example/OLD.AVI",
            "https://cdn.example/OLD.MOV?x=1#t=10"
        ] {
            XCTAssertTrue(StreamFilter.isOldFile(url), url)
        }
    }

    func test_isOldFile_afviser_moderne_formater_og_avif_billeder() {
        for url in [
            "https://cdn.example/new.mp4",
            "https://cdn.example/live.m3u8",
            "https://cdn.example/poster.avif",
            "https://cdn.example/poster.AVIF",
            "https://cdn.example/subs.da.vtt",
            "https://cdn.example/subs.da.srt",
            "https://cdn.example/old.mov.html",
            "https://cdn.example/old.avi/",
            "https://cdn.example/movie",
            "https://cdn.example/mavif"
        ] {
            XCTAssertFalse(StreamFilter.isOldFile(url), url)
        }
        XCTAssertFalse(StreamFilter.isOldFile(nil))
    }

    // MARK: - isInitSegment og siblingPlaylists

    func test_isInitSegment_kender_init_segmenter() {
        for url in [
            "https://cdn.example/hls/init-stream0.m4s",
            "https://cdn.example/hls/init-v1.mp4",
            "https://cdn.example/hls/init.mp4",
            "https://cdn.example/hls/init.mp4?s=token",
            "https://cdn.example/hls/INIT-STREAM1.M4S",
            "init-v1.mp4"
        ] {
            XCTAssertTrue(StreamFilter.isInitSegment(url), url)
        }
    }

    func test_isInitSegment_afviser_alt_andet() {
        for url: String? in [
            "https://cdn.example/hls/segment0.m4s",
            "https://cdn.example/hls/init.m3u8",
            "https://cdn.example/hls/myinit.mp4",
            "https://cdn.example/hls/init",
            "https://cdn.example/init/segment.mp4",
            "https://cdn.example/hls/initial.webm",
            "",
            nil
        ] {
            XCTAssertFalse(StreamFilter.isInitSegment(url), url ?? "nil")
        }
    }

    func test_siblingPlaylists_erstatter_den_sidste_del_og_smidder_forespoergslen_vaek() {
        XCTAssertEqual(
            StreamFilter.siblingPlaylists("https://cdn.example/hls/abc123/init-v1.mp4?s=token#frag"),
            [
                "https://cdn.example/hls/abc123/master.m3u8",
                "https://cdn.example/hls/abc123/index.m3u8",
                "https://cdn.example/hls/abc123/playlist.m3u8"
            ]
        )
    }

    func test_siblingPlaylists_uden_mappe_giver_relative_navne() {
        XCTAssertEqual(
            StreamFilter.siblingPlaylists("init-v1.mp4"),
            ["master.m3u8", "index.m3u8", "playlist.m3u8"]
        )
    }

    func test_siblingPlaylists_med_rod_sti() {
        XCTAssertEqual(
            StreamFilter.siblingPlaylists("https://cdn.example/init.mp4"),
            [
                "https://cdn.example/master.m3u8",
                "https://cdn.example/index.m3u8",
                "https://cdn.example/playlist.m3u8"
            ]
        )
    }

    // MARK: - isCaptured

    func test_isCaptured_tager_streams_og_undertekstfiler() {
        for url in [
            "https://cdn.example/live.m3u8",
            "https://cdn.example/movie.mp4",
            "https://cdn.example/subs/da.vtt",
            "https://cdn.example/subs/da.srt?token=abc",
            "https://cdn.example/SUBS/DA.VTT",
            "https://cdn.example/video.mov"
        ] {
            XCTAssertTrue(StreamFilter.isCaptured(url), url)
        }
    }

    func test_isCaptured_afviser_pseudoprotokoller_og_almindelige_sider() {
        for url: String? in [
            "blob:https://cdn.example/da.vtt",
            "data:text/vtt;base64,AAAA",
            "about:blank",
            "https://cdn.example/index.html",
            "https://cdn.example/api/status",
            nil
        ] {
            XCTAssertFalse(StreamFilter.isCaptured(url), url ?? "nil")
        }
    }

    func test_isCaptured_husker_typed_adresse() {
        let url = "https://cdn.example/capture/\(UUID().uuidString)"
        StreamFilter.typed(url, contentType: "video/mp4")
        XCTAssertTrue(StreamFilter.isCaptured(url))
    }

    // MARK: - isAd

    func test_isAd_kender_annoncevaerter() {
        for url in [
            "https://doubleclick.net/pagead/id",
            "https://securepubads.g.doubleclick.net/tag/js/gpt.js",
            "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
            "https://www.googleadservices.com/pagead/conversion.js",
            "https://adsystem.com/ad.js",
            "https://s.amazon-adsystem.com/aax2/assoc.js",
            "https://cdn.popads.net/pop.js",
            "https://static.popcash.net/pop.js",
            "https://cdn.propellerads.com/z.js",
            "https://exoclick.com/ads.js",
            "https://exosrv.com/script.js",
            "https://juicyads.com/jads.js",
            "https://trafficjunky.net/tj.js",
            "https://a.trafficfactory.biz/script.js",
            "https://hilltopads.net/x.js",
            "https://adsterra.com/x.js",
            "https://clickadu.com/x.js",
            "https://mgid.com/x.js",
            "https://revcontent.com/x.js",
            "https://zergnet.com/x.js",
            "https://adnxs.com/x.js",
            "https://openx.net/x.js",
            "https://pubmatic.com/x.js",
            "https://criteo.com/x.js",
            "https://cdn.taboola.com/libtrc/x.js",
            "https://outbrain.com/x.js",
            "https://adcash.com/x.js",
            "https://tsyndicate.com/x.js",
            "https://adform.net/x.js",
            "https://teads.tv/x.js",
            "https://trafficstars.com/x.js",
            "https://zaparena.site/x.js",
            "https://ZONATRAFEGO.example/x.js"
        ] {
            XCTAssertTrue(StreamFilter.isAd(url), url)
        }
    }

    func test_isAd_kender_stier() {
        for url in [
            "https://cdn.example/ads/banner.js",
            "https://cdn.example/adserver/script.js",
            "https://cdn.example/popunder-loader.js",
            "https://cdn.example/ADS/banner.js"
        ] {
            XCTAssertTrue(StreamFilter.isAd(url), url)
        }
    }

    func test_isAd_afviser_almindelige_sider_og_nil() {
        for url: String? in [
            "https://cdn.example/live/master.m3u8",
            "https://cdn.example/movie.mp4",
            "https://cdn.example/readme.txt",
            "https://cdn.example/download/page",
            nil
        ] {
            XCTAssertFalse(StreamFilter.isAd(url), url ?? "nil")
        }
    }

    // MARK: - safe

    func test_safe_stripper_foerspoergsler_og_anker() {
        XCTAssertEqual(StreamFilter.safe("https://cdn.example/movie.mp4?s=hemmeligtokken"), "https://cdn.example/movie.mp4")
        XCTAssertEqual(StreamFilter.safe("https://cdn.example/movie.mp4#t=10"), "https://cdn.example/movie.mp4")
        XCTAssertEqual(StreamFilter.safe("https://cdn.example/movie.mp4?s=token#frag"), "https://cdn.example/movie.mp4")
        XCTAssertEqual(StreamFilter.safe("https://cdn.example/movie.mp4#frag?s=token"), "https://cdn.example/movie.mp4")
    }

    func test_safe_uden_foerspoergsel_og_med_nil() {
        XCTAssertEqual(StreamFilter.safe("https://cdn.example/live/master.m3u8"), "https://cdn.example/live/master.m3u8")
        XCTAssertEqual(StreamFilter.safe(""), "")
        XCTAssertEqual(StreamFilter.safe(nil), "")
        XCTAssertEqual(StreamFilter.safe("?s=abc"), "")
        XCTAssertEqual(StreamFilter.safe("#abc"), "")
    }
}
