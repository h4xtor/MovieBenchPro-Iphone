import XCTest
@testable import MovieBenchPro17

final class SubtitleBuilderTests: XCTestCase {

    /// One word every 300 ms, each lasting 250 ms.
    private func words(_ text: String, from startMs: Int = 0) -> [SpokenWord] {
        text.split(separator: " ").enumerated().map { index, word in
            let start = startMs + index * 300
            return SpokenWord(text: " " + word, startMs: start, endMs: start + 250)
        }
    }

    func test_saetninger_deles_ved_tegn_og_resten_venter() {
        let found = SubtitleBuilder.split(words("Hello there. How are you? I am"))
        XCTAssertEqual(found.sentences.map(\.text), ["Hello there.", "How are you?"])
        XCTAssertEqual(found.sentences.map(\.startMs), [0, 600])
        XCTAssertEqual(found.sentences.map(\.endMs), [550, 1_450])
        XCTAssertEqual(found.rest.map(\.text), [" I", " am"])
    }

    func test_en_titel_slutter_ikke_en_saetning() {
        let found = SubtitleBuilder.split(words("Good evening Mr. Smith."))
        XCTAssertEqual(found.sentences.map(\.text), ["Good evening Mr. Smith."])
    }

    func test_en_pause_slutter_en_saetning() {
        let found = SubtitleBuilder.split(words("wait here") + words("run now", from: 5_000))
        XCTAssertEqual(found.sentences.map(\.text), ["wait here"])
        XCTAssertEqual(found.rest.map(\.text), [" run", " now"])
    }

    func test_tale_uden_tegn_bliver_ikke_til_en_endeloes_saetning() {
        let found = SubtitleBuilder.split(words(String(repeating: "again ", count: 200)))
        XCTAssertGreaterThan(found.sentences.count, 1)
        XCTAssertTrue(found.sentences.allSatisfy { $0.text.count <= 210 })
    }

    func test_stoej_uden_ord_giver_ingen_tekst() {
        XCTAssertEqual(SubtitleBuilder.sentence(words("... - !")), [])
        XCTAssertEqual(SubtitleBuilder.sentence([]), [])
    }

    func test_kort_tekst_staar_mindst_et_sekund() {
        let cues = SubtitleBuilder.cues(from: [SpokenSentence(text: "Ja.", startMs: 500, endMs: 700)])
        XCTAssertEqual(cues, [SubtitleCue(startMs: 500, endMs: 1_500, text: "Ja.")])
    }

    func test_tekst_viger_naar_den_naeste_begynder() {
        let cues = SubtitleBuilder.cues(from: [
            SpokenSentence(text: "Ja.", startMs: 0, endMs: 200),
            SpokenSentence(text: "Nej.", startMs: 400, endMs: 600)
        ])
        XCTAssertEqual(cues.map(\.endMs), [400, 1_400])
    }

    func test_lang_saetning_bliver_til_flere_tekster_uden_at_miste_ord() {
        let text = "Det her er en meget lang sætning, som skuespilleren siger i ét åndedrag, "
            + "og derfor skal den deles op i flere tekster, så man kan nå at læse det hele på TV'et."
        let cues = SubtitleBuilder.cues(from: [SpokenSentence(text: text, startMs: 1_000, endMs: 11_000)])
        XCTAssertGreaterThan(cues.count, 1)
        XCTAssertEqual(cues.map { $0.text.replacingOccurrences(of: "\n", with: " ") }.joined(separator: " "), text)
        for cue in cues {
            XCTAssertLessThanOrEqual(cue.text.components(separatedBy: "\n").count, 2)
            XCTAssertLessThan(cue.startMs, cue.endMs)
        }
        for (cue, next) in zip(cues, cues.dropFirst()) {
            XCTAssertLessThanOrEqual(cue.endMs, next.startMs)
        }
    }
}
