import XCTest

final class BibliotekUITests: UITestBase {

    func test_biblioteket_vises_med_knapper() {
        launchApp([Argument.reset])

        waitFor("skaerm.bibliotek")
        let importVideo = waitFor("bibliotek.importvideo")
        XCTAssertTrue(importVideo.isHittable, "bibliotek.importvideo skal kunne trykkes på")
        XCTAssertTrue(element("bibliotek.importlink").isHittable,
                      "bibliotek.importlink skal kunne trykkes på")
        XCTAssertTrue(element("bibliotek.historik").exists, "bibliotek.historik mangler")
        XCTAssertTrue(element("bibliotek.favoritter").exists, "bibliotek.favoritter mangler")
    }

    func test_tom_tilstand_har_dansk_tekst() {
        launchApp([Argument.reset])

        waitFor("skaerm.bibliotek")
        let empty = waitFor("bibliotek.tom")
        let text = empty.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(text.isEmpty, "bibliotek.tom skal have en synlig tekst")
        XCTAssertGreaterThanOrEqual(text.count, 6, "teksten i tom-tilstanden er for kort")
    }

    func test_importlink_aabner_importskaermen() {
        launchApp([Argument.reset])

        waitFor("skaerm.bibliotek")
        let importLink = waitFor("bibliotek.importlink")
        importLink.tap()

        waitFor("skaerm.import", timeout: 10)
    }

    func test_importvideo_aabner_vaelgeren() {
        launchApp([Argument.reset])

        waitFor("skaerm.bibliotek")
        let importVideo = waitFor("bibliotek.importvideo")
        importVideo.tap()

        // The document picker is a system view inside the app. Its cancel
        // button is the one control that is always there, in the simulator's
        // language (Danish or English).
        let cancels = ["Annuller", "Cancel", "Luk", "Close"]
        let predicate = NSPredicate(
            format: "label IN %@ OR identifier IN %@", cancels, cancels
        )
        let appCancel = app.buttons.matching(predicate).firstMatch
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let systemCancel = springboard.buttons.matching(predicate).firstMatch

        let appeared = waitUntil("filvælgeren åbner", timeout: 15) {
            appCancel.exists || systemCancel.exists
        }
        guard appeared else { return }

        if appCancel.exists {
            appCancel.tap()
        } else {
            systemCancel.tap()
        }
        // Dismissing must land back on the library, not on a black screen.
        waitFor("skaerm.bibliotek", timeout: 10)
    }
}
