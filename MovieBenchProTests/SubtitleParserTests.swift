import XCTest
@testable import MovieBenchPro

final class SubtitleParserTests: XCTestCase {

    private func parse(_ text: String) throws -> [SubtitleCue] {
        try SubtitleParser.parse(data: Data(text.utf8))
    }

    // MARK: - SRT

    func test_srt_med_sekvensnumre_og_flere_cues() throws {
        let source = """
        1
        00:00:01,000 --> 00:00:03,500
        Første linje

        2
        00:00:04,000 --> 00:00:06,000
        Anden linje
        med to linjer

        3
        00:00:07,000 --> 00:00:08,000
        Tredje linje
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [
            SubtitleCue(startMs: 1_000, endMs: 3_500, text: "Første linje"),
            SubtitleCue(startMs: 4_000, endMs: 6_000, text: "Anden linje\nmed to linjer"),
            SubtitleCue(startMs: 7_000, endMs: 8_000, text: "Tredje linje")
        ])
    }

    func test_crlf_og_cr_linjeskift() throws {
        let source = "1\r\n00:00:01,000 --> 00:00:02,000\r\nHej\r\n\r\n2\r00:00:03,000 --> 00:00:04,000\rVerden\r\n"
        let cues = try parse(source)
        XCTAssertEqual(cues.map(\.text), ["Hej", "Verden"])
    }

    // MARK: - WebVTT

    func test_vtt_header_note_style_og_cue_indstillinger() throws {
        let source = """
        WEBVTT

        NOTE
        Dette er en kommentar
        som fylder to linjer

        STYLE
        ::cue { color: white; }

        00:00:01.000 --> 00:00:03.000 align:start position:10% line:90%
        Første linje

        00:00:04.000 --> 00:00:06.000
        Anden linje
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [
            SubtitleCue(startMs: 1_000, endMs: 3_000, text: "Første linje"),
            SubtitleCue(startMs: 4_000, endMs: 6_000, text: "Anden linje")
        ])
    }

    func test_vtt_med_identifikator_og_voice_tags() throws {
        let source = """
        WEBVTT - Dansk

        cue-1
        00:01.500 --> 00:03.000
        <v Anna>Hej med dig</v>

        2
        00:04.000 --> 00:05.000
        <c.loud>Højt</c>
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].startMs, 1_500)
        XCTAssertEqual(cues[0].text, "Hej med dig")
        XCTAssertEqual(cues[1].text, "Højt")
    }

    func test_vtt_cue_id_der_starter_med_NOTE_droppes_ikke() throws {
        let source = """
        WEBVTT

        NOTE
        en kommentar alene

        NOTE med tekst på samme linje

        NOTE\tmed tab

        NOTEBOOK
        00:00:01.000 --> 00:00:02.000
        Cue med id NOTEBOOK

        NOTE-2
        00:00:03.000 --> 00:00:04.000
        Cue med id NOTE-2
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.map(\.text), ["Cue med id NOTEBOOK", "Cue med id NOTE-2"])
    }

    func test_srt_og_vtt_med_samme_indhold_giver_samme_cues() throws {
        let srt = """
        1
        00:00:01,000 --> 00:00:03,250
        Første replik

        2
        00:00:04,000 --> 00:00:06,000
        Anden replik
        i to linjer
        """
        let vtt = """
        WEBVTT

        NOTE test

        00:00:01.000 --> 00:00:03.250
        Første replik

        00:00:04.000 --> 00:00:06.000
        Anden replik
        i to linjer
        """
        XCTAssertEqual(try parse(srt), try parse(vtt))
    }

    // MARK: - Timestamps

    func test_tidsstempler_komma_punktum_og_timer() throws {
        let source = """
        1
        00:00:01,500 --> 00:00:02.250
        Komma og punktum

        2
        01:02:03,004 --> 01:02:04,000
        Med timer

        3
        00:00:05.5 --> 00:00:06.75
        Kort brøkdel
        """
        let cues = try parse(source)
        XCTAssertEqual(cues[0].startMs, 1_500)
        XCTAssertEqual(cues[0].endMs, 2_250)
        XCTAssertEqual(cues[1].startMs, 3_723_004)
        XCTAssertEqual(cues[1].endMs, 3_724_000)
        XCTAssertEqual(cues[2].startMs, 5_500)
        XCTAssertEqual(cues[2].endMs, 6_750)
    }

    // MARK: - Markup

    func test_html_tags_fjernes() throws {
        let source = """
        1
        00:00:01,000 --> 00:00:02,000
        <i>Kursiv</i> og <b>fed</b> og <u>understreget</u>

        2
        00:00:03,000 --> 00:00:04,000
        <font color="#ffffff">Hvid tekst</font>
        """
        let cues = try parse(source)
        XCTAssertEqual(cues[0].text, "Kursiv og fed og understreget")
        XCTAssertEqual(cues[1].text, "Hvid tekst")
    }

    func test_ass_overrides_fjernes() throws {
        let source = """
        1
        00:00:01,000 --> 00:00:02,000
        {\\an8}Øverst på skærmen

        2
        00:00:03,000 --> 00:00:04,000
        {\\pos(100,200)}Placeret
        """
        let cues = try parse(source)
        XCTAssertEqual(cues[0].text, "Øverst på skærmen")
        XCTAssertEqual(cues[1].text, "Placeret")
    }

    func test_kun_tags_efterlader_ingen_cue() throws {
        let source = """
        1
        00:00:01,000 --> 00:00:02,000
        <i></i>{\\an8}
        """
        XCTAssertThrowsError(try parse(source)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .noCues)
        }
    }

    // MARK: - Invalid input

    func test_tom_fil_giver_empty() {
        XCTAssertThrowsError(try SubtitleParser.parse(data: Data())) { error in
            XCTAssertEqual(error as? SubtitleParseError, .empty)
        }
    }

    func test_fil_med_kun_whitespace_giver_empty() {
        XCTAssertThrowsError(try SubtitleParser.parse(data: Data("\n\n   \r\n\t\n".utf8))) { error in
            XCTAssertEqual(error as? SubtitleParseError, .empty)
        }
    }

    func test_fil_med_kun_affald_giver_noCues() {
        let source = """
        volapyk
        mere volapyk

        og lidt til
        """
        XCTAssertThrowsError(try parse(source)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .noCues)
        }
    }

    func test_pil_men_ulovlig_tid_giver_noCues() {
        let source = """
        1
        00:00:XX,000 --> 00:00:02,000
        Ugyldig start

        2
        --:--:--,--- --> 00:00:02,000
        Tom tid

        3
        00:00:01,000 --> 99:99:99,999
        Ugyldigt slut
        """
        XCTAssertThrowsError(try parse(source)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .noCues)
        }
    }

    func test_ugyldige_blokke_springes_over_og_gyldige_bevares() throws {
        let source = """
        dette er ikke en cue

        1
        00:00:01,000 --> 00:00:02,000
        Gyldig

        2
        00:00:05,000 --> 00:00:04,000
        Slut før start

        3
        00:00:06,000 --> 00:00:07,000

        4
        00:00:08,000 --> sådan cirka
        Ulovlig tid

        5
        00:00:09,000 --> 00:00:10,000
        Også gyldig
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.map(\.text), ["Gyldig", "Også gyldig"])
    }

    func test_ugyldige_bytes_giver_unreadable() {
        let data = Data([0x81, 0x8D, 0x8F, 0x81])
        XCTAssertThrowsError(try SubtitleParser.parse(data: data)) { error in
            XCTAssertEqual(error as? SubtitleParseError, .unreadable)
        }
    }

    func test_utf16_srt_uden_bom_parses() throws {
        let source = "1\n00:00:01,000 --> 00:00:02,000\næøå\n"
        let data = TestData.utf16WithoutBOM(source, littleEndian: true)
        let cues = try SubtitleParser.parse(data: data)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "æøå")])
    }

    // MARK: - shift

    func test_shift_plus_500_ms() {
        let cues = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: 500),
                       [SubtitleCue(startMs: 1_500, endMs: 2_500, text: "A")])
    }

    func test_shift_minus_500_ms() {
        let cues = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: -500),
                       [SubtitleCue(startMs: 500, endMs: 1_500, text: "A")])
    }

    func test_shift_dropper_cue_der_ender_foer_nul() {
        let cues = [
            SubtitleCue(startMs: 100, endMs: 400, text: "Droppes"),
            SubtitleCue(startMs: 300, endMs: 1_200, text: "Klippes"),
            SubtitleCue(startMs: 2_000, endMs: 3_000, text: "Flyttes")
        ]
        let shifted = SubtitleParser.shift(cues, byMs: -500)
        XCTAssertEqual(shifted, [
            SubtitleCue(startMs: 0, endMs: 700, text: "Klippes"),
            SubtitleCue(startMs: 1_500, endMs: 2_500, text: "Flyttes")
        ])
    }

    func test_shift_dropper_cue_der_ender_praecis_nul() {
        let cues = [SubtitleCue(startMs: 0, endMs: 500, text: "Nul")]
        XCTAssertTrue(SubtitleParser.shift(cues, byMs: -500).isEmpty)
    }

    func test_shift_nul_aendrer_ikke_cues() {
        let cues = [
            SubtitleCue(startMs: 0, endMs: 500, text: "A"),
            SubtitleCue(startMs: 500, endMs: 900, text: "B")
        ]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: 0), cues)
    }

    func test_shift_aendrer_ikke_kilden() {
        let original = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        _ = SubtitleParser.shift(original, byMs: 3_000)
        XCTAssertEqual(original, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")])
    }

    // MARK: - toWebVTT

    func test_toWebVTT_header_og_tidsformat() {
        let cues = [
            SubtitleCue(startMs: 1_500, endMs: 2_250, text: "Første"),
            SubtitleCue(startMs: 3_723_004, endMs: 3_724_000, text: "Anden")
        ]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: 0)
        XCTAssertTrue(vtt.hasPrefix("WEBVTT\n\n"))
        XCTAssertTrue(vtt.contains("00:00:01.500 --> 00:00:02.250\nFørste\n"))
        XCTAssertTrue(vtt.contains("01:02:03.004 --> 01:02:04.000\nAnden\n"))
    }

    func test_toWebVTT_laegger_forskydning_paa() {
        let cues = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: 500)
        XCTAssertTrue(vtt.contains("00:00:01.500 --> 00:00:02.500"))
    }

    func test_toWebVTT_dropper_cues_foer_nul_efter_forskydning() {
        let cues = [
            SubtitleCue(startMs: 100, endMs: 400, text: "Væk"),
            SubtitleCue(startMs: 300, endMs: 1_200, text: "Klippet")
        ]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: -500)
        XCTAssertFalse(vtt.contains("Væk"))
        XCTAssertTrue(vtt.contains("00:00:00.000 --> 00:00:00.700\nKlippet\n"))
    }

    func test_toWebVTT_uden_cues_har_kun_header() {
        XCTAssertEqual(SubtitleParser.toWebVTT([], shiftMs: 0), "WEBVTT\n\n")
    }

    func test_toWebVTT_kan_parses_tilbage_til_samme_cues() throws {
        let cues = [
            SubtitleCue(startMs: 1_000, endMs: 2_500, text: "En"),
            SubtitleCue(startMs: 3_000, endMs: 4_000, text: "To\nlinjer")
        ]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: 0)
        let reparsed = try SubtitleParser.parse(data: Data(vtt.utf8))
        XCTAssertEqual(reparsed, cues)
    }

    // MARK: - WebVTT-blokke og cue-indstillinger

    func test_style_blok_mellem_cues_droppes_og_naboen_bevares() throws {
        let source = """
        WEBVTT

        00:00:01.000 --> 00:00:02.000
        Før style

        STYLE
        ::cue {
          color: yellow;
          background-color: black;
        }

        00:00:03.000 --> 00:00:04.000
        Efter style

        STYLE
        ::cue(b) { font-weight: bold; }

        00:00:05.000 --> 00:00:06.000
        Efter anden style
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Før style"),
            SubtitleCue(startMs: 3_000, endMs: 4_000, text: "Efter style"),
            SubtitleCue(startMs: 5_000, endMs: 6_000, text: "Efter anden style")
        ])
    }

    func test_style_uden_mellemrum_efter_ordet_er_ikke_en_style_blok() throws {
        // "STYLEGUIDE" er et cue-id, ikke en STYLE-blok.
        let source = """
        WEBVTT

        STYLEGUIDE
        00:00:02.000 --> 00:00:03.000
        Cue med id STYLEGUIDE
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 2_000, endMs: 3_000, text: "Cue med id STYLEGUIDE")])
    }

    func test_region_blok_droppes() throws {
        let source = """
        WEBVTT

        REGION
        id:top
        width:40%
        lines:3

        00:00:01.000 --> 00:00:02.000
        Efter region
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Efter region")])
    }

    func test_flere_cue_indstillinger_efter_tidsstemplet() throws {
        let source = """
        WEBVTT

        00:00:01.000 --> 00:00:02.000 align:start line:90% position:10% size:80%
        Øverst til venstre

        00:00:03.000 --> 00:00:04.000 region:top vertical:rl
        Lodret tekst

        00:00:05.000 --> 00:00:06.000
        Uden indstillinger
        """
        let cues = try parse(source)
        XCTAssertEqual(cues, [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Øverst til venstre"),
            SubtitleCue(startMs: 3_000, endMs: 4_000, text: "Lodret tekst"),
            SubtitleCue(startMs: 5_000, endMs: 6_000, text: "Uden indstillinger")
        ])
    }

    func test_tabulator_som_skilletegn_i_tidslinjen() throws {
        let source = "WEBVTT\n\n00:00:01.000\t-->\t00:00:02.000\talign:start\nTabt tekst\n"
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Tabt tekst")])
    }

    func test_tab_og_linjeskift_omkring_pilen_gives_ikke_ur() throws {
        let source = "1\n00:00:01,000   -->   00:00:02,000\nTekst\n"
        let cues = try parse(source)
        XCTAssertEqual(cues.first?.startMs, 1_000)
        XCTAssertEqual(cues.first?.endMs, 2_000)
    }

    // MARK: - Linjeskift i alle varianter

    func test_kun_crlf_linjeskift_i_vtt() throws {
        let source = "WEBVTT\r\n\r\nNOTE kommentar\r\n\r\n00:00:01.000 --> 00:00:02.000\r\nLinje et\r\nlinje to\r\n"
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Linje et\nlinje to")])
    }

    func test_kun_cr_linjeskift_i_srt() throws {
        let source = "1\r00:00:01,000 --> 00:00:02,000\rLinje et\rlinje to\r\r2\r00:00:03,000 --> 00:00:04,000\rNæste\r"
        let cues = try parse(source)
        XCTAssertEqual(cues, [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Linje et\nlinje to"),
            SubtitleCue(startMs: 3_000, endMs: 4_000, text: "Næste")
        ])
    }

    func test_blandede_linjeskift_i_samme_fil() throws {
        let source = "1\r\n00:00:01,000 --> 00:00:02,000\nBlandet\r\nrækkefølge\r\r"
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Blandet\nrækkefølge")])
    }

    // MARK: - Usorterede og overlappende blokke

    func test_parseren_bevarer_filens_rækkefølge_også_når_tiderne_ikke_er_sorteret() throws {
        let source = """
        1
        00:00:05,000 --> 00:00:06,000
        Sen

        2
        00:00:01,000 --> 00:00:02,000
        Tidlig

        3
        00:00:03,000 --> 00:00:04,000
        Midt
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.map(\.text), ["Sen", "Tidlig", "Midt"])
        XCTAssertEqual(cues.map(\.startMs), [5_000, 1_000, 3_000])
    }

    func test_overlappende_cues_i_srt_parses_begge() throws {
        let source = """
        1
        00:00:01,000 --> 00:00:04,000
        Længst

        2
        00:00:02,000 --> 00:00:02,500
        Indeni
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.count, 2)
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertEqual(timeline.activeText(atMs: 2_200), "Længst")
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Længst")
    }

    func test_overlappende_cues_i_vtt_parses_begge() throws {
        let source = """
        WEBVTT

        00:00:02.000 --> 00:00:02.500
        Kort

        00:00:01.000 --> 00:00:04.000
        Lang
        """
        let cues = try parse(source)
        XCTAssertEqual(cues.map(\.text), ["Kort", "Lang"])
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertEqual(timeline.activeText(atMs: 2_200), "Lang")
        XCTAssertEqual(timeline.activeText(atMs: 2_000), "Lang")
    }

    // MARK: - Forskydning ved ekstreme værdier

    func test_shift_plus_60_sekunder_flytter_sen_cue() {
        let cues = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: 60_000),
                       [SubtitleCue(startMs: 61_000, endMs: 62_000, text: "A")])
    }

    func test_shift_minus_60_sekunder_dropper_korte_cues() {
        let cues = [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Kort"),
            SubtitleCue(startMs: 30_000, endMs: 61_000, text: "Klippes"),
            SubtitleCue(startMs: 61_000, endMs: 70_000, text: "Overlever")
        ]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: -60_000), [
            SubtitleCue(startMs: 0, endMs: 1_000, text: "Klippes"),
            SubtitleCue(startMs: 1_000, endMs: 10_000, text: "Overlever")
        ])
    }

    func test_shift_med_overflow_dropper_cuen_uden_at_trappe() {
        let cues = [SubtitleCue(startMs: 1_000, endMs: 2_000, text: "A")]
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: Int.max), [])
        XCTAssertEqual(SubtitleParser.shift(cues, byMs: Int.min), [])
    }

    func test_toWebVTT_ved_minus_60_sekunder_dropper_alt_under_minuttet() {
        let cues = [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Væk"),
            SubtitleCue(startMs: 60_000, endMs: 61_000, text: "Bliver")
        ]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: -60_000)
        XCTAssertFalse(vtt.contains("Væk"))
        XCTAssertTrue(vtt.contains("00:00:00.000 --> 00:00:01.000\nBliver\n"))
    }

    func test_ur_med_mange_timer_i_toWebVTT() {
        let cues = [SubtitleCue(startMs: 36_000_000, endMs: 36_001_000, text: "Ti timer")]
        let vtt = SubtitleParser.toWebVTT(cues, shiftMs: 0)
        XCTAssertTrue(vtt.contains("10:00:00.000 --> 10:00:01.000\nTi timer\n"))
    }

    func test_parser_kan_laese_ti_timer() throws {
        let source = "1\n10:00:00,000 --> 10:00:01,000\nTi timer\n"
        let cues = try parse(source)
        XCTAssertEqual(cues, [SubtitleCue(startMs: 36_000_000, endMs: 36_001_000, text: "Ti timer")])
    }
}
