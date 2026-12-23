import XCTest

/// Everything the click tests share: launch arguments, orientation, element
/// lookup by accessibility identifier from docs/ARKITEKTUR.md section 10b, and
/// screenshot attachments that CI pulls out with `xcresulttool`.
class UITestBase: XCTestCase {

    /// Launch arguments the app reads at start. Builder 1 implements them.
    enum Argument {
        static let videoPath = "-uiTestVideoSti"
        static let reset = "-uiTestNulstil"
        static let forceError = "-uiTestFremtvingFejl"
    }

    enum Orientation: String {
        case portrait
        case landscape
    }

    var app: XCUIApplication!

    /// Timeout for something that must show up on a healthy simulator.
    let standardTimeout: TimeInterval = 20

    // MARK: - Launch

    /// Starts the app with the reset flag plus the given arguments. Rotation is
    /// always driven from inside the test, never from the environment: CI runs
    /// the UI suite once per device and the tests rotate the simulator
    /// themselves with `XCUIDevice.shared.orientation`.
    func launchApp(_ arguments: [String] = [], orientation: Orientation? = nil) {
        app = XCUIApplication()
        app.launchArguments = [Argument.reset] + arguments
        app.launch()

        // Appen starter på Katalog-fanen. Klassens tests tager udgangspunkt i
        // Bibliotek; en launch direkte til afspilleren dækker fanebaren, så der
        // springes faneskiftet over.
        let opensPlayer = arguments.contains(Argument.videoPath)
            || arguments.contains(Argument.forceError)
        if !opensPlayer {
            selectTab("Bibliotek")
        }

        if let orientation {
            applyOrientation(orientation)
        }
    }

    /// Skifter til en fane i TabView'et. Finder knappen i tab-baren først og
    /// falder tilbage til en vilkårlig knap med samme titel (iPadOS 18 tegner
    /// fanebaren som en flydende bjælke uden for den klassiske tab bar).
    @discardableResult
    func selectTab(_ title: String, timeout: TimeInterval = 10) -> Bool {
        let tabBarButton = app.tabBars.buttons[title]
        if tabBarButton.waitForExistence(timeout: timeout), tabBarButton.isHittable {
            tabBarButton.tap()
            return true
        }
        let anyButton = app.buttons[title]
        if anyButton.waitForExistence(timeout: min(timeout, 3)), anyButton.isHittable {
            anyButton.tap()
            return true
        }
        return false
    }

    /// Both orientations, in the order every screenshot test uses.
    static let allOrientations: [Orientation] = [.portrait, .landscape]

    /// Rotates the simulator and waits until the app window has really taken
    /// the new shape. A slow simulator can miss the first request, so the
    /// rotation is re-sent up to `attempts` times before giving up.
    @discardableResult
    func rotate(to orientation: Orientation, attempts: Int = 3, timeout: TimeInterval = 10) -> Bool {
        for _ in 0..<attempts {
            // Landscape uses the left variant because the right one is not
            // available on every iPad multitasking size.
            XCUIDevice.shared.orientation = orientation == .portrait ? .portrait : .landscapeLeft
            if waitForWindowOrientation(orientation, timeout: timeout) { return true }
        }
        return false
    }

    /// Best-effort rotation during launch; screenshot tests call `rotate`
    /// and assert so a stuck simulator fails with a clear message.
    func applyOrientation(_ orientation: Orientation) {
        rotate(to: orientation)
    }

    /// Blocks until the app window is actually wider or taller than it is.
    @discardableResult
    func waitForWindowOrientation(_ orientation: Orientation, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let frame = app.windows.firstMatch.frame
            let isPortrait = frame.height >= frame.width
            if (orientation == .portrait) == isPortrait { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    // MARK: - Elements

    /// Matches by accessibility identifier no matter which element type the
    /// screen uses (other, button, staticText, slider, textField ...).
    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @discardableResult
    func waitFor(_ identifier: String,
                 timeout: TimeInterval? = nil,
                 file: StaticString = #filePath,
                 line: UInt = #line) -> XCUIElement {
        let target = element(identifier)
        let exists = target.waitForExistence(timeout: timeout ?? standardTimeout)
        XCTAssertTrue(exists, "Elementet \(identifier) dukkede ikke op", file: file, line: line)
        return target
    }

    /// Polls until `condition` holds or the timeout runs out. Returns whether
    /// it held. Used for values that change over time (playback status, cue
    /// text, slider percentage).
    @discardableResult
    func waitUntil(_ description: String,
                   timeout: TimeInterval = 10,
                   file: StaticString = #filePath,
                   line: UInt = #line,
                   _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if condition() { return true }
        XCTFail("Ventede forgæves på: \(description)", file: file, line: line)
        return false
    }

    /// Reads an element's accessibility label as trimmed text. Returns "" when
    /// the element is not in the tree: reading `.label` on a missing element
    /// fails the test with "No matches found", and during layout swaps that is
    /// a race, not a bug in the app.
    func label(_ identifier: String) -> String {
        let target = element(identifier)
        guard target.exists else { return "" }
        return target.label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Navigation shortcuts

    /// Opens Indstillinger from the library. The screen shows up straight away
    /// if the app was launched on it; otherwise the visible "Indstillinger"
    /// button on the library is tapped.
    @discardableResult
    func openSettings(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let screen = element("skaerm.indstillinger")
        if screen.waitForExistence(timeout: 2) { return screen }

        if !selectTab("Indstillinger") {
            let button = app.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Indstillinger")
            ).firstMatch
            if button.waitForExistence(timeout: 5) {
                button.tap()
            }
        }
        return waitFor("skaerm.indstillinger", file: file, line: line)
    }

    // MARK: - Fixtures

    /// `fixtures/` in the checkout the tests were built from. The simulator
    /// shares the Mac's file system, so the absolute path is readable in-app.
    enum Fixture {
        static let folder: URL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // MovieBenchProUITests
            .deletingLastPathComponent()   // repository root
            .appendingPathComponent("fixtures")

        static var urMP4: String { folder.appendingPathComponent("ur.mp4").path }
        static var urMOV: String { folder.appendingPathComponent("ur.mov").path }
        static var tekstSRT: String { folder.appendingPathComponent("tekst.srt").path }
    }

    // MARK: - Screenshots

    /// Attaches a full-screen screenshot named `<prefix>-<orientation>`, keeps
    /// it for good, and tells CI which screen and orientation it shows.
    /// `prefix` is the screen identifier, e.g. `skaerm.bibliotek`.
    @discardableResult
    func attachScreenshot(_ prefix: String,
                          orientation: Orientation? = nil) -> XCTAttachment {
        let current = orientation ?? currentOrientation()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(prefix)-\(current.rawValue)"
        attachment.lifetime = .keepAlways
        add(attachment)
        return attachment
    }

    /// Which way the app window currently is, independent of the env setting.
    func currentOrientation() -> Orientation {
        let frame = app.windows.firstMatch.frame
        return frame.height >= frame.width ? .portrait : .landscape
    }

    // MARK: - Slider helpers

    /// Reads the timeline position as a percentage 0...100 from the slider's
    /// accessibility value ("12%" or "12,5%" depending on locale).
    func sliderPercent(_ identifier: String) -> Double? {
        let raw = "\(element(identifier).value ?? "")"
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        return Double(raw)
    }
}
