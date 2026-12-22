import XCTest

/// One screenshot per screen, attached with `.keepAlways` and named
/// `skaerm.<skærm>-<orientation>`. CI runs the suite with SHOT_ORIENTATION set
/// to portrait and to landscape; on a run without the variable both
/// orientations are covered here, so every screen gets both shots anyway.
final class SkaermbillederUITests: UITestBase {

    private func orientationsToCapture() -> [Orientation] {
        if let fromEnvironment = environmentOrientation() { return [fromEnvironment] }
        return [.portrait, .landscape]
    }

    /// Small settle so rotation animations and layout have finished before the
    /// frame is grabbed.
    private func settle() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    }

    func test_skarmbillede_bibliotek() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.reset], orientation: orientation)
            waitFor("skaerm.bibliotek")
            waitFor("bibliotek.importvideo")
            settle()
            attachScreenshot("skaerm.bibliotek", orientation: orientation)
        }
    }

    func test_skarmbillede_spiller() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.videoPath, Fixture.urMP4], orientation: orientation)
            waitFor("skaerm.spiller")
            waitFor("spiller.status")
            waitUntil("afspilleren kører", timeout: 15) {
                self.label("spiller.status") == "Afspiller"
            }
            // Let a subtitle cue land so the text layer is part of the shot.
            waitUntil("en undertekst er synlig", timeout: 5) {
                self.element("spiller.tekst").exists
                    && !self.label("spiller.tekst").isEmpty
            }
            settle()
            attachScreenshot("skaerm.spiller", orientation: orientation)
        }
    }

    func test_skarmbillede_indstillinger() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.reset], orientation: orientation)
            waitFor("skaerm.bibliotek")
            openSettings()
            settle()
            attachScreenshot("skaerm.indstillinger", orientation: orientation)
        }
    }

    func test_skarmbillede_import() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.reset], orientation: orientation)
            waitFor("skaerm.bibliotek")
            waitFor("bibliotek.importlink").tap()
            waitFor("skaerm.import", timeout: 10)
            settle()
            attachScreenshot("skaerm.import", orientation: orientation)
        }
    }

    func test_skarmbillede_cast() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.videoPath, Fixture.urMP4], orientation: orientation)
            waitFor("skaerm.spiller")
            let castButton = waitFor("cast.knap", timeout: 10)
            castButton.tap()
            waitFor("skaerm.cast", timeout: 10)
            settle()
            attachScreenshot("skaerm.cast", orientation: orientation)
        }
    }

    func test_skarmbillede_spiller_fejl() {
        for orientation in orientationsToCapture() {
            launchApp([Argument.forceError], orientation: orientation)
            waitFor("spiller.fejl")
            settle()
            attachScreenshot("skaerm.spiller-fejl", orientation: orientation)
        }
    }
}
