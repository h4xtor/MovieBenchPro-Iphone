import XCTest

/// `-uiTestFremtvingFejl` indlæser en bevidst ugyldig kilde. Appen skal vise
/// en dansk besked fra fejltabellen i afsnit 5 i `spiller.fejl` — aldrig en sort
/// skærm uden tekst.
final class FejlUITests: UITestBase {

    /// Every user-facing message from the error table in section 5.
    static let fejlbeskeder: Set<String> = [
        "Formatet kan ikke afspilles. Prøv en MP4-, MOV- eller HLS-fil.",
        "Filen kunne ikke åbnes. Kontrollér, at den stadig findes.",
        "Kunne ikke hente videoen. Kontrollér dit netværk.",
        "Serveren svarede med en fejl. Linket virker ikke.",
        "Tekstfilen kunne ikke læses. Prøv en anden fil.",
        "Der var ingen tekstlinjer i filen.",
        "Der blev ikke fundet nogen TV på netværket.",
        "Kunne ikke forbinde til TV'et efter tre forsøg.",
        "Forbindelsen til TV'et blev afbrudt.",
        "TV'et kunne ikke vise tekstsporet.",
        "Kunne ikke dele filen med TV'et.",
        "Søgningen gav intet. Kontrollér din nøgle og dit netværk."
    ]

    func test_ugyldig_kilde_giver_dansk_fejlbesked() {
        launchApp([Argument.forceError], orientation: .portrait)

        let error = waitFor("spiller.fejl")
        let message = error.label.trimmingCharacters(in: .whitespacesAndNewlines)

        XCTAssertFalse(message.isEmpty, "spiller.fejl skal indeholde en tekst")
        XCTAssertTrue(Self.fejlbeskeder.contains(message),
                      "fejlbeskeden \"\(message)\" står ikke i fejltabellen")
        XCTAssertTrue(error.isHittable, "fejlbeskeden skal være synlig på skærmen")
    }

    func test_fejlskærmen_er_ikke_sort_uden_tekst() {
        launchApp([Argument.forceError], orientation: .portrait)

        let error = waitFor("spiller.fejl")
        XCTAssertTrue(error.exists && error.isHittable)
        XCTAssertFalse(error.frame.isEmpty, "fejlbeskeden har ingen ramme på skærmen")

        // Something else from the player shell must be visible as well, so the
        // user can get back out instead of staring at a dead screen.
        let hasExit = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                        "tilbage", "luk")
        ).firstMatch.exists
        let hasPlayerChrome = element("spiller.status").exists || hasExit
        XCTAssertTrue(hasPlayerChrome, "fejlskærmen mangler synlig navigation eller status")
    }
}
