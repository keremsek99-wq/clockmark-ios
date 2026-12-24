import StoreKitTest
import XCTest

/// Shared setup: the local StoreKit catalog, screenshots and waiting.
class JourneyCase: XCTestCase {
    static let output = URL(fileURLWithPath: "/tmp/clockmark-ui", isDirectory: true)
    var app: XCUIApplication!
    var store: SKTestSession!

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

    func capture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.output.appendingPathComponent(name + ".png"))
    }

    @discardableResult
    func wait(_ element: XCUIElement, _ note: String, _ seconds: TimeInterval = 10) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: seconds), "Missing: " + note)
        return element
    }

    func scroll(to element: XCUIElement, _ note: String) -> XCUIElement {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "Not reachable: " + note)
        return element
    }

    var offer: XCUIElement { app.buttons["pro.continueFree"] }
    var savedShift: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS '0m break'")).firstMatch
    }
}

/// One person's first day on a clean simulator: clock in, see the single offer,
/// keep going free, open the backup routes, then buy Pro.
final class FirstVisitUITests: JourneyCase {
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

/// Slower checks for a release. The device-checks workflow prepares the saved
/// timecard that each test needs, then runs it alone.
final class ReleaseCheckUITests: JourneyCase {
    /// The timer started almost four hours ago, so the real notification is due soon.
    @MainActor func testClockOutReminderArrives() throws {
        app.launch()
        wait(app.buttons["Remind me to clock out"], "running timer", 20).tap()
        let four = wait(app.buttons["4 hours after clock-in"], "reminder choices")
        XCTAssertTrue(four.isEnabled, "The four-hour mark has already passed")
        four.tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        wait(board.alerts.buttons["Allow"], "notification permission").tap()
        wait(app.buttons["Reminder 4 h after clock-in"], "saved reminder")
        XCUIDevice.shared.press(.home)
        let title = board.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Still on shift?'")).firstMatch
        wait(title, "clock-out notification", 540)
        capture("notification")
        print("UINOTE: reminder arrived: " + title.label)
    }

    /// Save to Files, delete the shift, choose the file again and get the shift back.
    @MainActor func testBackupRoundTrip() throws {
        app.launch()
        wait(savedShift, "prepared shift", 20)
        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Save a backup file"], "backup").tap()
        wait(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch, "Save to Files", 20).tap()
        // The rules sheet below has its own Save button, so look only at the Files bar.
        let confirm = app.navigationBars.matching(NSPredicate(format: "identifier != 'Pay rules and jobs'"))
            .buttons["Save"].firstMatch
        if !confirm.waitForExistence(timeout: 20) || !confirm.isEnabled { openPhoneFolder() }
        wait(confirm, "Files save button", 20)
        capture("saving")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 20), "File was not saved")
        wait(app.navigationBars["Pay rules and jobs"].buttons["Cancel"], "rules after saving").tap()

        scroll(to: savedShift, "saved shift").tap()
        scroll(to: app.buttons["Delete shift"].firstMatch, "delete").tap()
        let sure = app.sheets.buttons["Delete shift"].firstMatch
        if sure.waitForExistence(timeout: 4) { sure.tap() } else {
            app.buttons.matching(identifier: "Delete shift").allElementsBoundByIndex.last?.tap()
        }
        wait(app.buttons["Clock in now"], "empty log")
        // Start clean, as a person would after moving to another phone.
        app.terminate()
        app.launch()
        wait(app.buttons["Clock in now"], "empty log after relaunch", 20)

        app.buttons["Pay rules and jobs"].tap()
        scroll(to: app.buttons["Restore from a backup"], "restore").tap()
        let browse = wait(app.tabBars.buttons["Browse"].firstMatch, "Files tabs", 25)
        let file = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'ClockMark-Backup'")).firstMatch
        var place = "Recents"
        if !file.waitForExistence(timeout: 8) {
            place = "On My iPhone"
            browse.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            if !file.waitForExistence(timeout: 5) { openPhoneFolder() }
        }
        wait(file, "backup in Files", 20)
        Thread.sleep(forTimeInterval: 2)
        capture("files")
        let ways: [(String, (XCUIElement) -> Void)] = [
            ("tap", { $0.tap() }),
            ("thumbnail tap", { $0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }),
            ("short press", { $0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).press(forDuration: 0.15) }),
            ("double tap", { $0.doubleTap() })
        ]
        let replace = app.buttons["Replace with 1 shift"].firstMatch
        for (name, choose) in ways where !replace.exists && file.exists {
            choose(file)
            if browse.waitForNonExistence(timeout: 12) { print("UINOTE: Files closed after " + name + " in " + place) }
        }
        XCTAssertTrue(browse.waitForNonExistence(timeout: 5), "Files stayed open in " + place)
        wait(replace, "restore confirmation on screen")
        XCTAssertTrue(replace.isHittable, "The restore button is below the visible page")
        capture("restore")
        replace.tap()
        wait(savedShift, "restored shift")
        capture("restored")
        print("UINOTE: restore worked from " + place)
    }

    /// Nothing to restore at first, then buy and keep Pro after a relaunch.
    @MainActor func testPurchaseSurvivesRelaunch() throws {
        app.launch()
        wait(app.buttons["Privacy and purchases"].firstMatch, "first visit", 20).tap()
        wait(app.buttons["See what Pro includes"], "Pro entry", 20).tap()
        wait(app.buttons["pro.buy"], "price", 20)
        scroll(to: app.buttons["pro.restore"], "restore purchases").tap()
        wait(app.staticTexts["No purchase found for this Apple Account."], "honest restore result", 30)
        scroll(to: app.buttons["pro.buy"], "buy").tap()
        wait(app.staticTexts["Pro unlocked"], "unlocked Pro", 30)
        app.terminate()
        app.launch()
        wait(app.buttons["Privacy and purchases"].firstMatch, "relaunch", 20).tap()
        wait(app.staticTexts["Pro unlocked"], "Pro after relaunch", 20)
        capture("purchase")
        print("UINOTE: purchase kept after relaunch")
    }

    private func openPhoneFolder() {
        let folder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'On My iPhone'")).firstMatch
        for _ in 0..<4 where !(folder.exists && folder.isHittable) { app.swipeDown() }
        if folder.waitForExistence(timeout: 4) { folder.tap() }
    }
}

/// Real screens for the App Store page. The store-shots workflow prepares a
/// 45-hour week with fictional names and a running timer.
final class StoreShotsUITests: JourneyCase {
    @MainActor func testStoreScreens() throws {
        app.launch()
        wait(app.buttons["Stop & review"], "running timer", 20)
        Thread.sleep(forTimeInterval: 2)
        capture("timer")

        // Pro through the local StoreKit catalog, so no lock covers the report.
        app.buttons["Privacy and purchases"].firstMatch.tap()
        wait(app.buttons["See what Pro includes"], "Pro entry", 20).tap()
        let buy = wait(app.buttons["pro.buy"], "price", 20)
        Thread.sleep(forTimeInterval: 2)
        capture("paywall")
        buy.tap()
        wait(app.staticTexts["Pro unlocked"], "unlocked Pro", 30)
        app.terminate()
        app.launch()

        wait(app.buttons["Previous week"], "week picker", 20).tap()
        wait(app.staticTexts["45h 00m"].firstMatch, "45-hour week")
        Thread.sleep(forTimeInterval: 1)
        capture("panel")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        capture("week")

        let compare = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Compare your payslip'")).firstMatch
        if !compare.isHittable { app.swipeDown() }
        wait(compare, "payslip line").tap()
        let enter = scroll(to: app.buttons["Enter gross"].firstMatch, "enter gross")
        // Keep clear of the bar at the bottom of the report.
        if enter.frame.maxY > app.frame.height * 0.8 { app.swipeUp() }
        enter.tap()
        wait(app.navigationBars["Enter gross"], "gross sheet")
        wait(app.keyboards.firstMatch, "gross keyboard")
        app.textFields.firstMatch.typeText("1260")
        app.navigationBars["Enter gross"].buttons["Save"].tap()
        wait(app.staticTexts["Overtime paid at the regular rate"].firstMatch, "pay reason")
        Thread.sleep(forTimeInterval: 1)
        capture("reason")

        // Three strokes. The page must stay still under the finger.
        let pad = scroll(to: app.descendants(matching: .any)["Draw your signature"].firstMatch, "signature")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        let top = pad.frame.minY
        func point(_ x: Double, _ y: Double) -> XCUICoordinate { pad.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        for (from, to) in [((0.12, 0.75), (0.24, 0.2)), ((0.24, 0.2), (0.36, 0.78)), ((0.16, 0.55), (0.85, 0.42))] {
            point(from.0, from.1).press(forDuration: 0.1, thenDragTo: point(to.0, to.1), withVelocity: .slow, thenHoldForDuration: 0.1)
            print("UINOTE: page moved \(pad.frame.minY - top) pt during a stroke")
        }
        capture("signature")
        XCTAssertEqual(pad.frame.minY, top, accuracy: 1, "Signing scrolled the report")
        app.buttons["Preview PDF & CSV"].tap()
        wait(app.buttons["Share PDF"], "unlocked sharing", 20)
        Thread.sleep(forTimeInterval: 3)
        capture("pdf")
        print("UINOTE: store screens saved")
    }
}
