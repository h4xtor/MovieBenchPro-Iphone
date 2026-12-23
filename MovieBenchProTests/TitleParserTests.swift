import XCTest
@testable import MovieBenchPro

final class TitleParserTests: XCTestCase {

    // MARK: - Film og år

    func test_film_med_aarstal_i_parentes() {
        let parsed = TitleParser.parse(raw: "The Matrix (1999)", fallback: "https://example.com/movies/the-matrix")
        XCTAssertEqual(parsed.title, "The Matrix")
        XCTAssertEqual(parsed.year, "1999")
        XCTAssertEqual(parsed.season, 0)
        XCTAssertEqual(parsed.episode, 0)
        XCTAssertFalse(parsed.isSeries)
        XCTAssertEqual(parsed.label, "The Matrix (1999)")
    }

    func test_film_uden_aarstal() {
        let parsed = TitleParser.parse(raw: "Inception", fallback: "https://example.com/movies/inception")
        XCTAssertEqual(parsed, ParsedTitle(title: "Inception"))
        XCTAssertFalse(parsed.isSeries)
        XCTAssertEqual(parsed.label, "Inception")
    }

    func test_aarstal_grænserne_for_1950_og_2049() {
        XCTAssertEqual(TitleParser.parse(raw: "Old Film 1949", fallback: "").year, "")
        XCTAssertEqual(TitleParser.parse(raw: "Film (1950)", fallback: "").year, "1950")
        XCTAssertEqual(TitleParser.parse(raw: "Film (2049)", fallback: "").year, "2049")
        XCTAssertEqual(TitleParser.parse(raw: "Film (2050)", fallback: "").year, "")
    }

    func test_aarstal_fra_url_naar_titlen_ikke_har_et() {
        let parsed = TitleParser.parse(raw: "Inception", fallback: "https://example.com/movies/inception-2010")
        XCTAssertEqual(parsed.year, "2010")
        XCTAssertEqual(parsed.title, "Inception")
    }

    // MARK: - Sæson og afsnit

    func test_s01e02_med_skilletegn() {
        for raw in ["FROM S01:E02", "FROM S01E02", "FROM S01.E02", "FROM S01 E02", "FROM S01_E02",
                    "FROM s1e2", "FROM S01 - E02"] {
            let parsed = TitleParser.parse(raw: raw, fallback: "")
            XCTAssertEqual(parsed.season, 1, raw)
            XCTAssertEqual(parsed.episode, 2, raw)
            XCTAssertTrue(parsed.isSeries, raw)
        }
    }

    func test_s01e02_fra_url_sti() {
        let parsed = TitleParser.parse(raw: "FROM", fallback: "https://example.com/series/from-s01e07")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 7)
    }

    func test_s01e02_fjernes_fra_titlen() {
        let parsed = TitleParser.parse(raw: "FROM S01E02 - Cinejoy", fallback: "https://cinejoy.example/show/from")
        XCTAssertEqual(parsed.title, "FROM")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 2)
        XCTAssertEqual(parsed.year, "")
        XCTAssertEqual(parsed.label, "FROM S01E02")
    }

    func test_serie_label_med_to_cifre() {
        let parsed = TitleParser.parse(raw: "Show S2E5", fallback: "")
        XCTAssertEqual(parsed.season, 2)
        XCTAssertEqual(parsed.episode, 5)
        XCTAssertEqual(parsed.label, "Show S02E05")
    }

    func test_1x02_formen() {
        let parsed = TitleParser.parse(raw: "Show 1x02", fallback: "")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 2)
        XCTAssertEqual(parsed.title, "Show")
    }

    func test_1x102_formen_med_tre_cifre() {
        let parsed = TitleParser.parse(raw: "Anime 2x120", fallback: "")
        XCTAssertEqual(parsed.season, 2)
        XCTAssertEqual(parsed.episode, 120)
    }

    func test_season_episode_med_ord() {
        let parsed = TitleParser.parse(raw: "Dark Season 2 Episode 5", fallback: "")
        XCTAssertEqual(parsed.season, 2)
        XCTAssertEqual(parsed.episode, 5)
        XCTAssertEqual(parsed.title, "Dark")
        XCTAssertEqual(parsed.label, "Dark S02E05")
    }

    func test_season_ep_med_forkortelse() {
        let parsed = TitleParser.parse(raw: "Dark Season 2 Ep. 5", fallback: "")
        XCTAssertEqual(parsed.season, 2)
        XCTAssertEqual(parsed.episode, 5)
    }

    func test_kun_episode_nummer() {
        let parsed = TitleParser.parse(raw: "Friends Episode 12", fallback: "")
        XCTAssertEqual(parsed.season, 0)
        XCTAssertEqual(parsed.episode, 12)
        XCTAssertTrue(parsed.isSeries)
        XCTAssertEqual(parsed.label, "Friends")
    }

    func test_kun_ep_forkortelse() {
        let parsed = TitleParser.parse(raw: "Friends Ep. 7", fallback: "")
        XCTAssertEqual(parsed.season, 0)
        XCTAssertEqual(parsed.episode, 7)
    }

    func test_episode_fra_url_naar_titlen_ikke_har_s_og_e() {
        // SxxExx og NxNN og ordformerne kigges kun i titlen; kun SxxExx og
        // NxNN falder tilbage til URL'en.
        let parsed = TitleParser.parse(raw: "", fallback: "https://example.com/series/from-season-1-episode-2")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 2)
        XCTAssertEqual(parsed.title, "from")
    }

    func test_s01e02_vinder_over_1x02_og_ordformer() {
        let parsed = TitleParser.parse(raw: "Show S03E04 9x01 Episode 9", fallback: "")
        XCTAssertEqual(parsed.season, 3)
        XCTAssertEqual(parsed.episode, 4)
    }

    func test_urimelige_numre_clampes() {
        let parsed = TitleParser.parse(raw: "Show S99E500", fallback: "")
        XCTAssertEqual(parsed.season, 99)
        XCTAssertEqual(parsed.episode, 500)
    }

    // MARK: - Releases og punktummer

    func test_release_med_punktummer_og_kvalitetsmarker() {
        let parsed = TitleParser.parse(raw: "Show.Name.S02E10.720p.BluRay", fallback: "")
        XCTAssertEqual(parsed.season, 2)
        XCTAssertEqual(parsed.episode, 10)
        XCTAssertEqual(parsed.title, "Show Name BluRay")
    }

    func test_film_release_med_punktummer() {
        // Aaret uden parentes bliver i titlen (kun "(1999)" fjernes), som i Java-porten.
        let parsed = TitleParser.parse(raw: "The.Matrix.1999.1080p.BluRay", fallback: "")
        XCTAssertEqual(parsed.title, "The Matrix 1999 BluRay")
        XCTAssertEqual(parsed.year, "1999")
    }

    func test_understreger_bliver_mellemrum() {
        let parsed = TitleParser.parse(raw: "The_Office_US", fallback: "")
        XCTAssertEqual(parsed.title, "The Office US")
        XCTAssertEqual(parsed.season, 0)
        XCTAssertEqual(parsed.episode, 0)
    }

    func test_punktum_som_skilletegn_foer_sæson_og_afsnit() {
        let parsed = TitleParser.parse(raw: "The.Office.S01E01", fallback: "")
        XCTAssertEqual(parsed.title, "The Office")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 1)
    }

    func test_undertitler_og_understreger_i_film_uden_serie() {
        let parsed = TitleParser.parse(raw: "Spider-Man: No Way Home (2021)", fallback: "")
        XCTAssertEqual(parsed.title, "Spider-Man: No Way Home")
        XCTAssertEqual(parsed.year, "2021")
        XCTAssertFalse(parsed.isSeries)
    }

    // MARK: - Støjord

    func test_stoejord_fjernes_fra_titlen() {
        XCTAssertEqual(TitleParser.cleanTitle("Watch Online Free Full Movie HD"), "")
        XCTAssertEqual(TitleParser.cleanTitle("Inception Watch Online Free"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception 1080p HD"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception full movie"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Breaking Bad tv series"), "Breaking Bad")
        XCTAssertEqual(TitleParser.cleanTitle("Inception 4k"), "Inception")
    }

    func test_stoejord_fjernes_kun_som_hele_ord() {
        // "movie" og "movies" står på støjlisten og fjernes som hele ord.
        XCTAssertEqual(TitleParser.cleanTitle("Movie Night"), "Night")
        XCTAssertEqual(TitleParser.cleanTitle("Movies for the Blind"), "for the Blind")
        // Men et ord der blot indeholder bogstaverne må ikke røres.
        XCTAssertEqual(TitleParser.cleanTitle("The Moviegoer"), "The Moviegoer")
        XCTAssertEqual(TitleParser.cleanTitle("ATV"), "ATV")
    }

    func test_kun_stoejord_giver_tom_titel_og_ukendt_label() {
        let parsed = TitleParser.parse(raw: "Watch Online Free", fallback: "")
        XCTAssertEqual(parsed.title, "")
        XCTAssertEqual(parsed.label, "Ukendt titel")
    }

    // MARK: - Site-suffikser

    func test_site_suffiks_efter_roer_pipe_og_prik() {
        XCTAssertEqual(TitleParser.cleanTitle("Inception (2010) | Cinejoy"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception • Cinejoy HD"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception · Cinejoy"), "Inception")
    }

    func test_site_suffiks_efter_bindestreg_og_tankestreg() {
        XCTAssertEqual(TitleParser.cleanTitle("Inception - Cinejoy"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception – Cinejoy"), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle("Inception — Cinejoy"), "Inception")
    }

    func test_lang_bindestreg_uden_mellemrum_er_en_del_af_titlen() {
        XCTAssertEqual(TitleParser.cleanTitle("Spider-Man"), "Spider-Man")
        XCTAssertEqual(TitleParser.cleanTitle("Ant-Man and the Wasp"), "Ant-Man and the Wasp")
        // En hale efter " - " på over 28 tegn er ikke et sitenavn og bliver stående.
        XCTAssertEqual(
            TitleParser.cleanTitle("Alien - Director's Cut With Isolated Score And Commentary"),
            "Alien - Director's Cut With Isolated Score And Commentary"
        )
    }

    func test_kanttegn_og_mellemrum_trimmes() {
        XCTAssertEqual(TitleParser.cleanTitle("  :.,/ Inception & - "), "Inception")
        XCTAssertEqual(TitleParser.cleanTitle(""), "")
        XCTAssertEqual(TitleParser.cleanTitle(nil), "")
    }

    // MARK: - IMDb

    func test_imdb_id_fra_url_eller_titel() {
        let fromURL = TitleParser.parse(raw: "The Matrix", fallback: "https://example.com/title/tt0133093")
        XCTAssertEqual(fromURL.imdb, "tt0133093")

        let fromTitle = TitleParser.parse(raw: "The Matrix (tt0133093) 1999", fallback: "")
        XCTAssertEqual(fromTitle.imdb, "tt0133093")

        let none = TitleParser.parse(raw: "The Matrix", fallback: "https://example.com/title/tt12345")
        XCTAssertEqual(none.imdb, "")
    }

    // MARK: - fallback og lastPathSegment

    func test_tom_titel_bruger_sidste_sti_del_med_mellemrum() {
        let parsed = TitleParser.parse(raw: "", fallback: "https://example.com/movies/the-dark-knight?utm=1#top")
        XCTAssertEqual(parsed.title, "the dark knight")
        XCTAssertEqual(parsed.year, "")
    }

    func test_lastPathSegment_haandterer_haler_og_tomme_dele() {
        XCTAssertEqual(TitleParser.lastPathSegment("https://example.com/a/b/c-movie/?s=1"), "c movie")
        XCTAssertEqual(TitleParser.lastPathSegment("https://example.com/a/b/c-movie/#frag"), "c movie")
        XCTAssertEqual(TitleParser.lastPathSegment("simple-file"), "simple file")
        XCTAssertEqual(TitleParser.lastPathSegment("https://example.com"), "example.com")
        XCTAssertEqual(TitleParser.lastPathSegment(""), "")
        XCTAssertEqual(TitleParser.lastPathSegment(nil), "")
    }

    func test_titlen_vinder_over_url_og_efterfald_titel_vinder_over_sti() {
        let parsed = TitleParser.parse(raw: "Inception", fallback: "https://example.com/movies/interstellar")
        XCTAssertEqual(parsed.title, "Inception")
    }

    // MARK: - notSite

    func test_notSite_genkender_sidens_navn_som_hale() {
        XCTAssertEqual(TitleParser.notSite("Cinejoy", domTitle: "FROM S1:E1 - Cinejoy"), "")
        XCTAssertEqual(TitleParser.notSite("FROM S1:E1", domTitle: "FROM S1:E1 - Cinejoy"), "FROM S1:E1")
        XCTAssertEqual(TitleParser.notSite(nil, domTitle: "FROM - Cinejoy"), nil)
        XCTAssertEqual(TitleParser.notSite("  ", domTitle: "FROM - Cinejoy"), "  ")
        XCTAssertEqual(TitleParser.notSite("Cinejoy", domTitle: nil), "Cinejoy")
        // Slogan som og:title starter med sidens navn fra dom-titlen.
        XCTAssertEqual(TitleParser.notSite("7Movies • Watch Movies…", domTitle: "FROM S1:E1 - 7Movies • Watch Movies…"), "")
    }

    // MARK: - ParsedTitle

    func test_parsed_title_standardvaerdier_og_lighed() {
        let a = ParsedTitle(title: "Film")
        let b = ParsedTitle(title: "Film", year: "", season: 0, episode: 0, imdb: "")
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.label, "Film")
        XCTAssertFalse(a.isSeries)
    }

    func test_parsed_title_med_sæson_og_episode_viser_ikke_aarstal() {
        let parsed = ParsedTitle(title: "Show", year: "2020", season: 1, episode: 2)
        XCTAssertEqual(parsed.label, "Show S01E02")
    }

    func test_fortrukket_mellemrum_og_lange_titler() {
        let parsed = TitleParser.parse(raw: "   Inception   2010   ", fallback: "")
        XCTAssertEqual(parsed.title, "Inception 2010")
        XCTAssertEqual(parsed.year, "2010")
    }
}
