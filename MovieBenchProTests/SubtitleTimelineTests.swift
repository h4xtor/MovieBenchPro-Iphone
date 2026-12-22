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
}
