import XCTest

/// The whole way through the app: open a film with text, put the text inside
/// it, and keep watching the copy the TV will fetch.
final class AirPlayUITests: UITestBase {

    func test_filmen_goeres_klar_til_airplay_og_koerer_videre() {
        launchApp([Argument.videoPath, Fixture.urMP4])
        waitUntil("filmen spiller", timeout: 30) { label("spiller.status") == "Afspiller" }
        attachScreenshot("iphone17.spiller")

        let button = waitFor("tekst.airplay")
        for _ in 0..<3 where !button.isHittable { app.swipeUp() }
        button.tap()
        waitUntil("filmen er klar til AirPlay", timeout: 60) { label("tekst.danskstatus").hasPrefix("Klar.") }
        attachScreenshot("iphone17.klar")

        for _ in 0..<3 where !element("spiller.afspil").isHittable { app.swipeDown() }
        waitUntil("filmen spiller videre") { label("spiller.status") == "Afspiller" }
        XCTAssertFalse(element("spiller.fejl").exists)
        XCTAssertFalse(element("spiller.tekst").exists, "Teksten ligger i filmen og må ikke tegnes to gange")
        attachScreenshot("iphone17.tekst-i-filmen")
    }
}
