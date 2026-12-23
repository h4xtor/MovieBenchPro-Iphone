import XCTest
@testable import MovieBenchPro

final class SubtitleTimelineTests: XCTestCase {

    private let cues = [
        SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Første"),
        SubtitleCue(startMs: 3_000, endMs: 4_000, text: "Anden")
    ]

    func test_standardvaerdier() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertEqual(timeline.cues, cues)
        XCTAssertEqual(timeline.shiftMs, 0)
        XCTAssertTrue(timeline.isEnabled)
        XCTAssertEqual(timeline.sizeStep, 1)
    }

    // MARK: - Grænser

    func test_lige_foer_start_giver_nil() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertNil(timeline.activeText(atMs: 999))
    }

    func test_praecis_start_giver_tekst() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertEqual(timeline.activeText(atMs: 1_000), "Første")
    }

    func test_midt_i_giver_tekst() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Første")
        XCTAssertEqual(timeline.activeText(atMs: 3_500), "Anden")
    }

    func test_praecis_slut_giver_nil() {
        let timeline = SubtitleTimeline(cues: cues)
        // Slut er eksklusiv, så næste cue kan tage over uden overlap.
        XCTAssertNil(timeline.activeText(atMs: 2_000))
        XCTAssertNil(timeline.activeText(atMs: 4_000))
    }

    func test_lige_efter_slut_giver_nil() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertNil(timeline.activeText(atMs: 2_001))
        XCTAssertNil(timeline.activeText(atMs: 4_001))
    }

    func test_mellemrum_mellem_cues_giver_nil() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertNil(timeline.activeText(atMs: 2_500))
    }

    func test_foer_alt_og_efter_alt_giver_nil() {
        let timeline = SubtitleTimeline(cues: cues)
        XCTAssertNil(timeline.activeText(atMs: 0))
        XCTAssertNil(timeline.activeText(atMs: 60_000))
    }

    // MARK: - Forskydning

    func test_forskydning_frem_500_ms() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.shiftMs = 500
        XCTAssertNil(timeline.activeText(atMs: 1_400))
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Første")
        XCTAssertNil(timeline.activeText(atMs: 2_500))
    }

    func test_forskydning_tilbage_500_ms() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.shiftMs = -500
        XCTAssertEqual(timeline.activeText(atMs: 500), "Første")
        XCTAssertNil(timeline.activeText(atMs: 1_500))
    }

    func test_forskydning_paa_minus_60_sekunder() {
        var timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 60_000, endMs: 61_000, text: "Sen")
        ])
        timeline.shiftMs = -60_000
        XCTAssertEqual(timeline.activeText(atMs: 0), "Sen")
    }

    // MARK: - Slået fra

    func test_slaaet_fra_giver_nil() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.isEnabled = false
        XCTAssertNil(timeline.activeText(atMs: 1_500))
    }

    func test_tom_timeline_giver_nil() {
        let timeline = SubtitleTimeline(cues: [])
        XCTAssertNil(timeline.activeText(atMs: 1_500))
    }

    // MARK: - Størrelse

    func test_stoerrelse_kan_saettes() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.sizeStep = 3
        XCTAssertEqual(timeline.sizeStep, 3)
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Første")
    }

    func test_lige_vaerdi_giver_lige_objekter() {
        let a = SubtitleTimeline(cues: cues)
        var b = SubtitleTimeline(cues: cues)
        XCTAssertEqual(a, b)
        b.shiftMs = 100
        XCTAssertNotEqual(a, b)
    }

    // MARK: - Rækkefølge og overlap

    func test_usorterede_cues_findes_alligevel() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 5_000, endMs: 6_000, text: "Sen"),
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Tidlig"),
            SubtitleCue(startMs: 7_000, endMs: 8_000, text: "Sidst")
        ])
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Tidlig")
        XCTAssertEqual(timeline.activeText(atMs: 5_500), "Sen")
        XCTAssertEqual(timeline.activeText(atMs: 7_500), "Sidst")
        XCTAssertNil(timeline.activeText(atMs: 3_000))
    }

    func test_usorterede_cues_ved_grænserne() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 4_000, endMs: 5_000, text: "To"),
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Et")
        ])
        XCTAssertNil(timeline.activeText(atMs: 999))
        XCTAssertEqual(timeline.activeText(atMs: 1_000), "Et")
        XCTAssertNil(timeline.activeText(atMs: 2_000))
        XCTAssertEqual(timeline.activeText(atMs: 4_000), "To")
        XCTAssertNil(timeline.activeText(atMs: 5_000))
        XCTAssertNil(timeline.activeText(atMs: 5_001))
    }

    func test_usorterede_cues_med_forskydning() {
        var timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 4_000, endMs: 5_000, text: "To"),
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Et")
        ])
        timeline.shiftMs = -500
        XCTAssertEqual(timeline.activeText(atMs: 500), "Et")
        XCTAssertEqual(timeline.activeText(atMs: 3_500), "To")
        XCTAssertNil(timeline.activeText(atMs: 1_500))
    }

    func test_overlappende_cues_den_foerst_startede_vinder() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 1_000, endMs: 3_500, text: "Længst"),
            SubtitleCue(startMs: 2_000, endMs: 2_500, text: "Indeni")
        ])
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Længst")
        XCTAssertEqual(timeline.activeText(atMs: 2_200), "Længst")
        XCTAssertEqual(timeline.activeText(atMs: 2_800), "Længst")
        XCTAssertNil(timeline.activeText(atMs: 3_500))
    }

    func test_overlappende_cues_med_samme_start_bevarer_filrækkefølgen() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Først i filen"),
            SubtitleCue(startMs: 1_000, endMs: 1_500, text: "Bagefter i filen")
        ])
        XCTAssertEqual(timeline.activeText(atMs: 1_200), "Først i filen")
        XCTAssertEqual(timeline.activeText(atMs: 1_500), "Først i filen")
    }

    func test_overlappende_usorterede_cues_den_foerst_startede_vinder() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 2_000, endMs: 2_500, text: "Kort"),
            SubtitleCue(startMs: 1_000, endMs: 3_000, text: "Lang")
        ])
        XCTAssertEqual(timeline.activeText(atMs: 2_200), "Lang")
    }

    func test_overlappende_cues_hvor_den_sidste_tager_over() {
        let timeline = SubtitleTimeline(cues: [
            SubtitleCue(startMs: 1_000, endMs: 2_000, text: "Første"),
            SubtitleCue(startMs: 2_000, endMs: 3_000, text: "Anden")
        ])
        XCTAssertEqual(timeline.activeText(atMs: 1_999), "Første")
        XCTAssertEqual(timeline.activeText(atMs: 2_000), "Anden")
        XCTAssertEqual(timeline.activeText(atMs: 2_999), "Anden")
        XCTAssertNil(timeline.activeText(atMs: 3_000))
    }

    // MARK: - Ekstreme forskydninger

    func test_forskydning_plus_60_sekunder() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.shiftMs = 60_000
        XCTAssertNil(timeline.activeText(atMs: 60_999))
        XCTAssertEqual(timeline.activeText(atMs: 61_000), "Første")
        XCTAssertEqual(timeline.activeText(atMs: 61_999), "Første")
        XCTAssertNil(timeline.activeText(atMs: 62_000))
        XCTAssertEqual(timeline.activeText(atMs: 63_000), "Anden")
    }

    func test_forskydning_minus_60_sekunder() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.shiftMs = -60_000
        // Begge cues ligger under 60 s og er skubbet før tid 0: intet vises.
        XCTAssertNil(timeline.activeText(atMs: 0))
        XCTAssertNil(timeline.activeText(atMs: 1_500))
        XCTAssertNil(timeline.activeText(atMs: 60_000))
    }

    func test_forskydning_minus_60_sekunder_paa_sen_cue() {
        let late = [SubtitleCue(startMs: 60_000, endMs: 61_000, text: "Ved minuttet")]
        var timeline = SubtitleTimeline(cues: late)
        timeline.shiftMs = -60_000
        XCTAssertEqual(timeline.activeText(atMs: 0), "Ved minuttet")
        XCTAssertNil(timeline.activeText(atMs: 1_000))
    }

    func test_forskydning_plus_60_sekunder_paa_cue_ved_minuttet() {
        let late = [SubtitleCue(startMs: 60_000, endMs: 61_000, text: "Ved minuttet")]
        var timeline = SubtitleTimeline(cues: late)
        timeline.shiftMs = 60_000
        XCTAssertNil(timeline.activeText(atMs: 60_000))
        XCTAssertEqual(timeline.activeText(atMs: 120_000), "Ved minuttet")
        XCTAssertNil(timeline.activeText(atMs: 121_000))
    }

    func test_ekstrem_forskydning_uden_overflow() {
        var timeline = SubtitleTimeline(cues: cues)
        timeline.shiftMs = Int.max
        XCTAssertNil(timeline.activeText(atMs: 0))
        XCTAssertNil(timeline.activeText(atMs: 1_500))
        XCTAssertNil(timeline.activeText(atMs: Int.min))

        timeline.shiftMs = Int.min
        XCTAssertNil(timeline.activeText(atMs: 0))
        XCTAssertNil(timeline.activeText(atMs: 1_500))
        XCTAssertNil(timeline.activeText(atMs: Int.max))
    }

    func test_forskydning_af_sen_cue_ved_int_max_trapper_ikke() {
        let late = [SubtitleCue(startMs: Int.max - 10, endMs: Int.max, text: "Kanten")]
        var timeline = SubtitleTimeline(cues: late)
        timeline.shiftMs = 60_000
        XCTAssertNil(timeline.activeText(atMs: 0))
        XCTAssertNil(timeline.activeText(atMs: Int.max))
    }
}
