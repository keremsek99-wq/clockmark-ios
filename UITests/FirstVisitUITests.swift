import StoreKitTest
import XCTest

/// One person's first day on a clean simulator: clock in, see the single offer,
/// keep going free, open the backup routes, then buy Pro.
final class FirstVisitUITests: XCTestCase {
    private static let output = URL(fileURLWithPath: "/tmp/clockmark-ui", isDirectory: true)
    private var app: XCUIApplication!
    private var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        store = try SKTestSession(contentsOf: root.appendingPathComponent("Pro.storekit"))
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
    }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            capture("failure")
            // Named elements only, so the log keeps the front screen too.
            let named = app.debugDescription.split(separator: "\n")
                .filter { $0.contains("label:") || $0.contains("identifier:") }
                .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            try? named.write(to: Self.output.appendingPathComponent("failure.txt"),
                                            atomically: true, encoding: .utf8)
        }
        super.tearDown()
    }

    private func capture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.output.appendingPathComponent(name + ".png"))
    }

    @discardableResult
    private func wait(_ element: XCUIElement, _ note: String, _ seconds: TimeInterval = 10) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: seconds), "Missing: " + note)
        return element
    }

    private func scroll(to element: XCUIElement, _ note: String) -> XCUIElement {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "Not reachable: " + note)
        return element
    }

    private var offer: XCUIElement { app.buttons["pro.continueFree"] }
    private var savedShift: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS '0m break'")).firstMatch
    }

    @MainActor func testFirstDay() throws {
        app.launch()

        // The start button leads to the missing rate instead of doing nothing.
        let start = wait(app.buttons["Clock in now"], "first visit", 20)
        start.tap()
        let rate = wait(app.textFields["Hourly rate in US dollars"], "hourly rate")
        wait(app.keyboards.firstMatch, "keyboard after tapping start")
        rate.typeText("28")
        wait(app.buttons["Done"].firstMatch, "keyboard Done").tap()
        let california = wait(app.switches.firstMatch, "California switch")
        california.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(california.value as? String, "1")
        start.tap()

        // Clock-out reminder, with the system permission.
        wait(app.buttons["Remind me to clock out"], "reminder").tap()
        wait(app.buttons["4 hours after clock-in"], "reminder choices").tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        wait(board.alerts.buttons["Allow"], "notification permission").tap()
        wait(app.buttons["Reminder 4 h after clock-in"], "saved reminder")
        capture("timer")

        // One paid minute, then the first saved shift.
        Thread.sleep(forTimeInterval: 64)
        app.buttons["Stop & review"].tap()
        let save = app.buttons["Save"]
        if !save.waitForExistence(timeout: 10) {
            // Slow simulators sometimes drop a tap. Say so in the log instead of hiding it.
            print("UINOTE: Stop & review needed a second tap")
            app.buttons["Stop & review"].tap()
        }
        wait(save, "shift review")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        wait(offer, "offer after the first shift", 20)
        XCTAssertTrue(app.staticTexts["Ready for payday."].exists)
        XCTAssertTrue(app.buttons["pro.buy"].exists)
        capture("offer")
        offer.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5))
        wait(savedShift, "saved shift")

        // The offer does not come back on its own.
        app.terminate()
        app.launch()
        wait(savedShift, "shift after relaunch", 20)
        XCTAssertFalse(offer.waitForExistence(timeout: 6))

        // Both backup routes open. Choosing a place in Apple's Files screen is
        // unreliable on simulators, so the file itself is covered by unit tests
        // and the full round trip by the device check.
        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Save a backup file"], "backup").tap()
        wait(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch, "Save to Files", 20)
        app.terminate()
        app.launch()
        wait(savedShift, "shift after sharing", 20)
        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Restore from a backup"], "restore").tap()
        wait(app.tabBars.buttons["Browse"].firstMatch, "Files tabs", 25)
        app.terminate()
        app.launch()
        wait(savedShift, "shift after closing Files", 20)

        // Pro through the local StoreKit catalog. No App Store account is used.
        app.buttons["Privacy and purchases"].firstMatch.tap()
        wait(app.buttons["See what Pro includes"], "Pro entry", 20).tap()
        wait(app.buttons["pro.buy"], "price", 20).tap()
        wait(app.staticTexts["Pro unlocked"], "unlocked Pro", 30)
        capture("unlocked")
    }
}
