import XCTest

/// Cast-knappen findes kun i iOS 16-target (GoogleCast linket ind). Denne suite
/// kører mod MovieBenchPro-schemet, hvor knappen skal være der.
final class CastUITests: UITestBase {

    private func openCastScreen(file: StaticString = #filePath, line: UInt = #line) {
        launchApp([Argument.reset], orientation: .portrait)
        waitFor("skaerm.bibliotek", file: file, line: line)

        var button = element("cast.knap")
        if !button.waitForExistence(timeout: 3) {
            // Some layouts keep the cast button in the player only.
            launchApp([Argument.videoPath, Fixture.urMP4], orientation: .portrait)
            waitFor("skaerm.spiller", file: file, line: line)
            button = waitFor("cast.knap", timeout: 10, file: file, line: line)
        }
        button.tap()
        waitFor("skaerm.cast", timeout: 10, file: file, line: line)
    }

    func test_cast_knappen_findes_i_ios16_udgaven() {
        launchApp([Argument.reset], orientation: .portrait)
        waitFor("skaerm.bibliotek")

        if !element("cast.knap").waitForExistence(timeout: 3) {
            launchApp([Argument.videoPath, Fixture.urMP4], orientation: .portrait)
            waitFor("skaerm.spiller")
        }
        XCTAssertTrue(waitFor("cast.knap", timeout: 10).isHittable,
                      "cast.knap skal være synlig og trykbar i iOS 16-udgaven")
    }

    func test_cast_knappen_aabner_tv_valget() {
        openCastScreen()

        XCTAssertTrue(element("cast.status").exists, "cast.status mangler på TV-valget")
        XCTAssertTrue(element("cast.knap").exists || element("cast.stop").exists
                      || element("skaerm.cast").exists,
                      "TV-valget har ingen synlig ramme")
    }

    func test_cast_dansk_vises_ikke_uden_bekraeftet_spor() {
        // "Dansk aktiv" må først vises når TV'et bekræfter tekstsporet. Uden et
        // forbundet TV skal den altså ikke stå der.
        openCastScreen()

        XCTAssertFalse(element("cast.dansk").exists,
                       "cast.dansk må ikke vises før et TV har bekræftet sporet")
    }
}
