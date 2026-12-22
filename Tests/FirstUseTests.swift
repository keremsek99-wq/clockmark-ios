import XCTest
@testable import ClockMark

final class FirstUseTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    @MainActor func testFirstOfferNeedsAPriceAndShowsOnce() {
        func allowed(seen: Bool = false, checked: Bool = true, unlocked: Bool = false,
                     waiting: Bool = false, priced: Bool = true) -> Bool {
            ProFirstOffer.allowed(seen: seen, checked: checked, unlocked: unlocked, waiting: waiting, priced: priced)
        }
        XCTAssertTrue(allowed())
        XCTAssertFalse(allowed(seen: true))
        XCTAssertFalse(allowed(checked: false))
        XCTAssertFalse(allowed(unlocked: true))
        XCTAssertFalse(allowed(waiting: true))
        XCTAssertFalse(allowed(priced: false))
    }

    func testReminderFollowsTheRunningTimer() {
        var card = Timecard()
        XCTAssertNil(ClockOutReminder.date(for: card, now: monday))
        card.timer = Running(started: monday, job: "", rate: 2800)
        XCTAssertNil(ClockOutReminder.date(for: card, now: monday))
        card.rules.clockOutAfter = 8
        XCTAssertEqual(ClockOutReminder.date(for: card, now: monday), monday.addingTimeInterval(8 * 3600))
        XCTAssertNil(ClockOutReminder.date(for: card, now: monday.addingTimeInterval(9 * 3600)))
        card.timer = nil
        XCTAssertNil(ClockOutReminder.date(for: card, now: monday))
    }

    func testCaliforniaChoiceIsSavedWithTheFirstTimer() throws {
        var card = Timecard()
        card.rules.basis = .california
        let running = try XCTUnwrap(card.clockingIn(rate: 2800, now: monday))
        XCTAssertEqual(running.rules.basis, .california)
        XCTAssertEqual(running.rules.rate, 2800)
    }
}
