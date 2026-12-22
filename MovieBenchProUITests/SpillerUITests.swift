import XCTest

final class SpillerUITests: UITestBase {

    private func openPlayer(videoPath: String = Fixture.urMP4,
                            extra: [String] = [],
                            file: StaticString = #filePath,
                            line: UInt = #line) {
        launchApp([Argument.videoPath, videoPath] + extra, orientation: .portrait)
        waitFor("skaerm.spiller", file: file, line: line)
        waitFor("spiller.status", file: file, line: line)
    }

    private func waitForStatus(_ expected: String,
                               timeout: TimeInterval = 20,
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        waitUntil("spiller.status bliver \"\(expected)\" (er nu \"\(label("spiller.status"))\")",
                  timeout: timeout, file: file, line: line) {
            self.label("spiller.status") == expected
        }
    }

    private func pausePlayback(file: StaticString = #filePath, line: UInt = #line) {
        waitForStatus("Afspiller", file: file, line: line)
        waitFor("spiller.afspil", file: file, line: line).tap()
        waitForStatus("Pause", file: file, line: line)
    }

    // MARK: - Grundlæggende afspilning

    func test_fil_fra_launch_argument_aabner_i_afspilleren() {
        openPlayer()

        XCTAssertTrue(element("spiller.afspil").exists, "spiller.afspil mangler")
        XCTAssertTrue(element("spiller.tilbage30").exists, "spiller.tilbage30 mangler")
        XCTAssertTrue(element("spiller.frem30").exists, "spiller.frem30 mangler")
        XCTAssertTrue(element("spiller.tidslinje").exists, "spiller.tidslinje mangler")
        XCTAssertTrue(element("spiller.fuldskaerm").exists, "spiller.fuldskaerm mangler")
    }

    func test_afspilleren_starter_og_status_bliver_afspiller() {
        openPlayer()
        waitForStatus("Afspiller")
    }

    func test_mov_fil_kan_afspilles() {
        openPlayer(videoPath: Fixture.urMOV)
        waitForStatus("Afspiller")
    }

    func test_pause_virker_og_status_bliver_pause() {
        openPlayer()
        waitForStatus("Afspiller")

        waitFor("spiller.afspil").tap()
        waitForStatus("Pause")
    }

    func test_afspil_efter_pause_fortsaetter() {
        openPlayer()
        waitForStatus("Afspiller")

        waitFor("spiller.afspil").tap()
        waitForStatus("Pause")
        waitFor("spiller.afspil").tap()
        waitForStatus("Afspiller")
    }

    // MARK: - Hop i tiden

    func test_frem30_og_tilbage30_aendrer_tiden() {
        openPlayer()
        pausePlayback()

        let timeline = waitFor("spiller.tidslinje")
        guard let before = sliderPercent("spiller.tidslinje") else {
            XCTFail("spiller.tidslinje skal vise en procentværdi i value, fik \"\(timeline.value ?? "")\"")
            return
        }

        waitFor("spiller.frem30").tap()
        waitUntil("tiden stiger efter +30 s") {
            guard let now = self.sliderPercent("spiller.tidslinje") else { return false }
            return now >= before + 30
        }

        waitFor("spiller.tilbage30").tap()
        waitUntil("tiden falder tilbage efter −30 s") {
            guard let now = self.sliderPercent("spiller.tidslinje") else { return false }
            return abs(now - before) <= 12
        }
    }

    func test_tidslinjen_kan_traekkes() {
        openPlayer()
        pausePlayback()

        let timeline = waitFor("spiller.tidslinje")
        guard sliderPercent("spiller.tidslinje") != nil,
              timeline.elementType == .slider else {
            XCTFail("spiller.tidslinje skal være en slider med en procentværdi")
            return
        }

        timeline.adjust(toNormalizedSliderPosition: 0.8)
        waitUntil("tidslinjen hopper frem til ca. 80 %") {
            guard let now = self.sliderPercent("spiller.tidslinje") else { return false }
            return now >= 65
        }

        timeline.adjust(toNormalizedSliderPosition: 0.2)
        waitUntil("tidslinjen hopper tilbage til ca. 20 %") {
            guard let now = self.sliderPercent("spiller.tidslinje") else { return false }
            return now <= 35
        }
    }

    // MARK: - Fuldskærm

    func test_fuldskaerm_aabner_og_lukker() {
        openPlayer()
        // Pause first so the controls stay on screen instead of auto-hiding
        // after the idle timeout, and so the status is stable while the layout
        // swaps.
        pausePlayback()

        // Inline-layoutet har "Luk" (luk afspilleren) og en fuldskærmsknap med
        // labelen "Fuldskærm". Fuldskærm skifter layout, ikke skærmretning.
        let close = app.buttons["Luk"]
        XCTAssertTrue(close.waitForExistence(timeout: 10),
                      "inline-layoutet skal have Luk-knappen")

        let fullscreen = waitFor("spiller.fuldskaerm")
        XCTAssertEqual(fullscreen.label, "Fuldskærm")

        fullscreen.tap()

        // The button keeps its identifier but changes label, and the inline
        // "Luk" disappears. Both queries need an `exists` check: reading
        // `.label` on an element that is being rebuilt mid-animation fails with
        // "No matches found".
        waitUntil("fuldskærm overtager layoutet") {
            let button = self.element("spiller.fuldskaerm")
            return !close.exists && button.exists && button.label == "Luk fuldskærm"
        }

        let exit = waitFor("spiller.fuldskaerm", timeout: 10)
        XCTAssertEqual(exit.label, "Luk fuldskærm")
        exit.tap()

        waitUntil("tilbage til inline-layoutet") {
            let button = self.element("spiller.fuldskaerm")
            return close.exists && button.exists && button.label == "Fuldskærm"
        }

        waitFor("skaerm.spiller", timeout: 10)
    }
}
