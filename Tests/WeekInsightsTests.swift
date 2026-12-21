import XCTest
@testable import ClockMark

final class WeekInsightsTests: XCTestCase {
    let utc = Civil.calendar.timeZone
    let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    func testBreakIsOnlyOfferedAtThreshold() {
        let timer = Running(started: monday, job: "", rate: 1000)
        var rules = Rules()
        let exact = timer.draft(at: monday.addingTimeInterval(21600), zone: utc)
        let early = timer.draft(at: monday.addingTimeInterval(21540), zone: utc)
        XCTAssertNil(rules.suggestedBreak(review: exact, timer: timer))
        rules.breakAfterHours = 6
        rules.suggestedMinutes = 30
        XCTAssertNil(rules.suggestedBreak(review: early, timer: timer))
        XCTAssertEqual(rules.suggestedBreak(review: exact, timer: timer), 30)
        XCTAssertEqual(exact.shift.paid, 360)
        XCTAssertNil(rules.suggestedBreak(review: nil, timer: timer))
    }

    func testBreakSuggestionDoesNotStackOrOverrideCorrections() {
        var timer = Running(started: monday, job: "", rate: 1000)
        let rules = Rules(breakAfterHours: 6, suggestedMinutes: 30)
        let stale = timer.draft(at: monday.addingTimeInterval(32 * 3600), zone: utc)
        XCTAssertNil(rules.suggestedBreak(review: stale, timer: timer))
        timer.toggle(at: monday.addingTimeInterval(3600))
        timer.toggle(at: monday.addingTimeInterval(3605))
        let review = timer.draft(at: monday.addingTimeInterval(8 * 3600), zone: utc)
        XCTAssertNil(rules.suggestedBreak(review: review, timer: timer))
    }

    func testRecreatedShiftDoesNotReuseOldApproval() throws {
        var card = Timecard.example(at: monday)
        let old = card.week(at: monday)
        card.recordGross(32_200, week: old, job: "Inventory")
        let saved = try XCTUnwrap(card.receipt(week: old, job: "Inventory"))
        card.shifts[4].id = UUID()
        XCTAssertTrue(saved.isStale(week: card.week(at: monday), job: "Inventory"))
    }

    func testPaidMinutesDoNotDriftOnBreak() {
        var timer = Running(started: monday, job: "", rate: 2800)
        timer.toggle(at: monday.addingTimeInterval(3630))
        for time in [3630, 3659, 3660, 3690, 3700, 3720] {
            let review = timer.draft(at: monday.addingTimeInterval(Double(time)), zone: utc)
            XCTAssertEqual(review.shift.paid, 60)
        }
    }

    func testLiveEstimateWithOvertimeAndPause() {
        var card = Timecard()
        card.rules.basis = .daily
        card.timer = Running(started: monday, job: "", rate: 2000)
        card.timer?.toggle(at: monday.addingTimeInterval(9 * 3600))
        let item = card.liveEstimate(at: monday.addingTimeInterval(10 * 3600), zone: utc)
        XCTAssertEqual(item?.cents, 19000)
        XCTAssertEqual(item?.overtime, 60)
        XCTAssertEqual(card.shifts.count, 0)
    }

    func testPreviewReplacesExistingShiftAndRejectsOverlap() {
        let card = Timecard.example(at: monday)
        var last = card.shifts[4]
        last.rate = 4000
        XCTAssertEqual(card.estimate(last)?.cents, 46000)
        last.id = UUID()
        XCTAssertNil(card.estimate(last))
        XCTAssertEqual(card.week(at: monday).cents, 133000)
    }
}
