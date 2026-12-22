import StoreKitTest
import XCTest

/// One person's first day on a clean simulator: clock in, see the single offer,
/// keep going free, move hours through a backup file, then buy Pro.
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
        if let run = testRun, !run.hasSucceeded {
            capture("failure")
            try? app.debugDescription.write(to: Self.output.appendingPathComponent("failure.txt"),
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
        let save = wait(app.buttons["Save"], "shift review")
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

        // Save a backup to Files, delete the shift, then restore it.
        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Save a backup file"], "backup").tap()
        let files = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch
        wait(files, "Save to Files", 20).tap()
        let confirm = app.navigationBars.buttons["Save"].firstMatch
        wait(confirm, "Files save button", 20)
        capture("saving")
        confirm.tap()
        Thread.sleep(forTimeInterval: 3)
        wait(app.navigationBars["Pay rules and jobs"], "rules after saving")
        app.navigationBars["Pay rules and jobs"].buttons["Cancel"].tap()

        scroll(to: savedShift, "saved shift").tap()
        scroll(to: app.buttons["Delete shift"].firstMatch, "delete").tap()
        let sure = app.sheets.buttons["Delete shift"].firstMatch
        if sure.waitForExistence(timeout: 4) { sure.tap() } else {
            app.buttons.matching(identifier: "Delete shift").allElementsBoundByIndex.last?.tap()
        }
        wait(app.buttons["Clock in now"], "empty log")

        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Restore from a backup"], "restore").tap()
        let file = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'ClockMark-Backup'")).firstMatch
        // Files opens on Recents. A new file sits under Browse, On My iPhone.
        for place in ["Browse", "On My iPhone"] where !file.waitForExistence(timeout: 4) {
            let step = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@ AND elementType IN %@", place,
                                      [XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.cell.rawValue,
                                       XCUIElement.ElementType.staticText.rawValue])).firstMatch
            if step.waitForExistence(timeout: 6) { step.tap() }
        }
        wait(file, "backup in Files", 20)
        capture("files")
        file.tap()
        wait(app.buttons["Replace with 1 shift"].firstMatch, "restore confirmation").tap()
        wait(savedShift, "restored shift")
        XCTAssertFalse(offer.waitForExistence(timeout: 4))

        // Pro through the local StoreKit catalog. No App Store account is used.
        app.buttons["Privacy and purchases"].firstMatch.tap()
        wait(app.buttons["See what Pro includes"], "Pro entry", 20).tap()
        wait(app.buttons["pro.buy"], "price", 20).tap()
        wait(app.staticTexts["Pro unlocked"], "unlocked Pro", 30)
        capture("unlocked")
    }
}
