import XCTest

/// Undertekstknapperne i afspilleren. Testene starter med `ur.mp4` gennem
/// `-uiTestVideoSti`; appen indlæser den tilhørende `tekst.srt` fra samme mappe,
/// så der er en cue pr. sekund at slå til og fra.
final class UndertekstUITests: UITestBase {

    private func openPlayerWithSubtitles() {
        launchApp([Argument.videoPath, Fixture.urMP4], orientation: .portrait)
        waitFor("skaerm.spiller")
        waitFor("spiller.status")
        waitFor("tekst.til")
    }

    private func subtitleText() -> String {
        let layer = element("spiller.tekst")
        guard layer.exists else { return "" }
        return layer.label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func test_undertekstknapperne_findes() {
        openPlayerWithSubtitles()

        for identifier in ["tekst.til", "tekst.stoerre", "tekst.mindre",
                           "tekst.frem", "tekst.tilbage", "tekst.forskydning"] {
            XCTAssertTrue(element(identifier).exists, "\(identifier) mangler i afspilleren")
        }
    }

    func test_undertekster_kan_slaas_til_og_fra() {
        openPlayerWithSubtitles()
        waitFor("spiller.tekst")

        waitUntil("en undertekst bliver synlig i laget") {
            !self.subtitleText().isEmpty
        }

        let toggle = waitFor("tekst.til")
        toggle.tap()
        waitUntil("underteksterne forsvinder når de slås fra") {
            self.subtitleText().isEmpty
        }

        toggle.tap()
        waitUntil("underteksterne kommer igen når de slås til") {
            !self.subtitleText().isEmpty
        }
    }

    func test_teksten_kan_blive_stoerre_og_mindre() {
        openPlayerWithSubtitles()
        waitFor("spiller.tekst")

        waitUntil("en undertekst er synlig før størrelsesændring") {
            !self.subtitleText().isEmpty
        }

        // Frame height tracks the font size; text on one line cannot be taller
        // without the font growing or wrapping, and both mean "bigger".
        let startHeight = element("spiller.tekst").frame.height
        XCTAssertGreaterThan(startHeight, 0, "undertekstlaget har ingen højde")

        let bigger = waitFor("tekst.stoerre")
        bigger.tap()
        bigger.tap()
        waitUntil("teksten bliver større") {
            self.element("spiller.tekst").frame.height > startHeight + 2
        }
        let grownHeight = element("spiller.tekst").frame.height

        let smaller = waitFor("tekst.mindre")
        smaller.tap()
        smaller.tap()
        smaller.tap()
        waitUntil("teksten bliver mindre igen") {
            self.element("spiller.tekst").frame.height < grownHeight - 2
        }
    }

    func test_forskydningen_viser_plus_og_minus_0_1_s() {
        openPlayerWithSubtitles()

        let shift = waitFor("tekst.forskydning")
        XCTAssertEqual(shift.label.trimmingCharacters(in: .whitespaces), "+0,0 s",
                       "forskydningen skal starte på +0,0 s")

        let forward = waitFor("tekst.frem")
        let backward = waitFor("tekst.tilbage")

        forward.tap()
        waitUntil("forskydningen bliver +0,1 s (er \"\(label("tekst.forskydning"))\")") {
            self.label("tekst.forskydning") == "+0,1 s"
        }

        forward.tap()
        forward.tap()
        waitUntil("forskydningen bliver +0,3 s") {
            self.label("tekst.forskydning") == "+0,3 s"
        }

        backward.tap()
        waitUntil("forskydningen bliver +0,2 s") {
            self.label("tekst.forskydning") == "+0,2 s"
        }

        // Tre trin tilbage: +0,2 -> +0,1 -> +0,0 -> -0,1
        backward.tap()
        backward.tap()
        waitUntil("forskydningen bliver 0,0 s igen") {
            self.label("tekst.forskydning") == "+0,0 s"
        }
        backward.tap()
        waitUntil("forskydningen bliver -0,1 s") {
            self.label("tekst.forskydning") == "-0,1 s"
        }
    }
}
