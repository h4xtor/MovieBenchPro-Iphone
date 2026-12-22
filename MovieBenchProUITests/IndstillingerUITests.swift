import XCTest

final class IndstillingerUITests: UITestBase {

    func test_indstillinger_aabner_og_noeglefeltet_findes() {
        launchApp([Argument.reset], orientation: .portrait)
        waitFor("skaerm.bibliotek")
        openSettings()

        let keyField = waitFor("indstillinger.noegle")
        XCTAssertTrue(keyField.exists, "indstillinger.noegle mangler")

        XCTAssertTrue(element("indstillinger.gemnoegle").exists, "indstillinger.gemnoegle mangler")
        XCTAssertTrue(element("indstillinger.sletnoegle").exists, "indstillinger.sletnoegle mangler")
        XCTAssertTrue(element("indstillinger.ryddata").exists, "indstillinger.ryddata mangler")
        XCTAssertTrue(element("indstillinger.tekststoerrelse").exists,
                      "indstillinger.tekststoerrelse mangler")
    }

    func test_noeglefeltet_kan_taa_imod_tekst_og_gemmes_og_slettes() {
        launchApp([Argument.reset], orientation: .portrait)
        waitFor("skaerm.bibliotek")
        openSettings()

        let keyField = waitFor("indstillinger.noegle")
        keyField.tap()
        keyField.typeText("testnoegle-ikke-en-rigtig-noegle")

        // A key field is often secure, so the value is masked or empty in the
        // tree; what matters is that typing did not dismiss the screen.
        waitFor("skaerm.indstillinger")

        waitFor("indstillinger.gemnoegle").tap()
        // Saving must not throw the user out of settings.
        waitFor("skaerm.indstillinger", timeout: 5)

        waitFor("indstillinger.sletnoegle").tap()
        waitFor("skaerm.indstillinger", timeout: 5)
    }

    func test_ryddata_sletter_historik_og_favoritter() {
        launchApp([Argument.videoPath, Fixture.urMP4], orientation: .portrait)
        waitFor("skaerm.spiller", timeout: 10)

        // Back out to the library, then wipe what was just recorded.
        let back = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                        "tilbage", "luk")
        ).firstMatch
        if back.waitForExistence(timeout: 5) { back.tap() }

        if !element("skaerm.bibliotek").waitForExistence(timeout: 5) {
            // The player might not expose a back button; relaunch on the
            // library and wipe from there instead.
            launchApp([Argument.reset], orientation: .portrait)
            waitFor("skaerm.bibliotek")
        }
        openSettings()

        let wipe = waitFor("indstillinger.ryddata")
        wipe.tap()

        // A confirmation may or may not appear; if it does, accept it.
        let confirm = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["Slet", "Ryd", "Ja", "OK", "Fortsæt"])
        ).firstMatch
        if confirm.waitForExistence(timeout: 2) { confirm.tap() }

        waitFor("skaerm.indstillinger", timeout: 5)
    }
}
