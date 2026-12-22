import XCTest

/// One screenshot per screen and orientation, attached with `.keepAlways` and
/// named `skaerm.<skærm>-portrait` / `skaerm.<skærm>-landscape`. CI runs the UI
/// suite once per device (iPhone and iPad), so every test rotates the
/// simulator itself and takes both shots in the same run.
final class SkaermbillederUITests: UITestBase {

    /// Small settle so rotation animations and layout have finished before the
    /// frame is grabbed.
    private func settle() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    }

    /// Opens the app, lets `prepare` navigate to the screen, then rotates to
    /// portrait and landscape and attaches one screenshot for each.
    /// `prepare` runs after every rotation so the shot shows the screen as it
    /// lays out in that orientation.
    private func captureBothOrientations(_ screen: String,
                                         arguments: [String],
                                         prepare: () -> Void) {
        for orientation in Self.allOrientations {
            launchApp(arguments)
            prepare()

            // Explicit device rotation from inside the test; CI cannot pass
            // environment variables into the simulator. `rotate` retries and
            // waits up to 10 s per attempt, so a slow simulator does not fail
            // the screenshot run.
            XCTAssertTrue(rotate(to: orientation),
                          "skærmen ville ikke rotere til \(orientation.rawValue)")
            // Rotation can briefly swap accessibility frames; wait for the
            // screen element to be laid out in the new orientation.
            waitUntil("skærmen er på plads efter rotation", timeout: 5) {
                let frame = self.app.windows.firstMatch.frame
                return (orientation == .portrait) == (frame.height >= frame.width)
            }
            settle()
            attachScreenshot(screen, orientation: orientation)
        }
    }

    func test_skarmbillede_bibliotek() {
        captureBothOrientations("skaerm.bibliotek", arguments: [Argument.reset]) {
            self.waitFor("skaerm.bibliotek")
            self.waitFor("bibliotek.importvideo")
        }
    }

    func test_skarmbillede_spiller() {
        captureBothOrientations("skaerm.spiller",
                                arguments: [Argument.videoPath, Fixture.urMP4]) {
            self.waitFor("skaerm.spiller")
            self.waitFor("spiller.status")
            self.waitUntil("afspilleren kører", timeout: 15) {
                self.label("spiller.status") == "Afspiller"
            }
        }
    }

    func test_skarmbillede_indstillinger() {
        captureBothOrientations("skaerm.indstillinger", arguments: [Argument.reset]) {
            self.waitFor("skaerm.bibliotek")
            self.openSettings()
        }
    }

    func test_skarmbillede_import() {
        captureBothOrientations("skaerm.import", arguments: [Argument.reset]) {
            self.waitFor("skaerm.bibliotek")
            self.waitFor("bibliotek.importlink").tap()
            self.waitFor("skaerm.import", timeout: 10)
        }
    }

    func test_skarmbillede_cast() {
        captureBothOrientations("skaerm.cast",
                                arguments: [Argument.videoPath, Fixture.urMP4]) {
            self.waitFor("skaerm.spiller")
            self.waitFor("cast.knap", timeout: 10).tap()
            self.waitFor("skaerm.cast", timeout: 10)
        }
    }

    func test_skarmbillede_spiller_fejl() {
        captureBothOrientations("skaerm.spiller-fejl",
                                arguments: [Argument.forceError]) {
            self.waitFor("spiller.fejl")
        }
    }
}
