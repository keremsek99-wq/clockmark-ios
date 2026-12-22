import XCTest
@testable import ClockMark

final class RepeatShiftsTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))!
    private var standard: Shift { Shift(day: monday, start: 480, end: 990, pause: 30, rate: 2500) }
    private var nights: Shift { Shift(day: monday, start: 1320, end: 420, pause: 30, rate: 2200) }

    func testSelectedDatesAndNewIDsAcrossYears() {
        let template = nights
        let plan = ShiftBatch(card: Timecard(), anchor: Civil.day(monday, plus: 2),
                              template: template, days: [-1, 0, 2, 4, 7])
        let added = plan.result.shifts
        XCTAssertEqual(plan.ready, 3)
        XCTAssertEqual(plan.skipped, 0)
        XCTAssertEqual(plan.paid, 3 * 510)
        XCTAssertEqual(added.map { Civil.label($0.day, "yyyy-MM-dd") }, ["2026-12-28", "2026-12-30", "2027-01-01"])
        XCTAssertEqual(Set(added.map(\.id)).count, 3)
        XCTAssertFalse(added.map(\.id).contains(template.id))
        XCTAssertTrue(added.allSatisfy(\.overnight))
    }

    func testWeekdaysFollowSundayPreference() {
        var card = Timecard()
        card.rules.sunday = true
        let sunday = Civil.day(monday, plus: -1)
        let selection = ShiftBatch.weekdays(from: sunday)
        XCTAssertEqual(selection, Set(1...5))
        XCTAssertEqual(ShiftBatch.weekdays(from: monday), Set(0...4))
        let plan = ShiftBatch(card: card, anchor: monday, template: standard, days: selection)
        XCTAssertEqual(plan.result.shifts.first?.day, monday)
        XCTAssertEqual(plan.result.shifts.last?.day, Civil.day(monday, plus: 4))
        XCTAssertEqual(plan.week.first, sunday)
    }

    func testPreviousWeekKeepsSplitShiftsAndHistoricalRates() {
        let prior = Civil.day(monday, plus: -7)
        let early = Shift(day: prior, start: 480, end: 720, pause: 15, rate: 1800, job: "Dock")
        let late = Shift(day: prior, start: 720, end: 960, pause: 0, rate: 2300, job: "Packing")
        let other = Shift(day: Civil.day(prior, plus: 1), rate: 2000)
        let card = Timecard(shifts: [late, other, early], jobs: [Job(name: "Dock", rate: 5400)])
        let plan = ShiftBatch(card: card, anchor: monday, template: nil, days: [0])
        XCTAssertEqual(plan.ready, 2)
        XCTAssertEqual(plan.paid, 465)
        let added = Array(plan.result.shifts.suffix(2))
        XCTAssertEqual(added.map(\.job), ["Dock", "Packing"])
        XCTAssertEqual(added.map(\.day), [monday, monday])
        XCTAssertEqual(added.map(\.rate), [1800, 2300])
        XCTAssertEqual(added.map(\.pause), [15, 0])
        XCTAssertTrue(Set(card.shifts.map(\.id)).isDisjoint(with: Set(added.map(\.id))))
        XCTAssertEqual(Array(plan.result.shifts.prefix(3)), card.shifts)
    }

    func testReplayingCopySkipsEveryDuplicate() {
        let card = Timecard.example(at: monday)
        let next = Civil.day(monday, plus: 7)
        let copied = ShiftBatch(card: card, anchor: next, template: nil, days: Set(0..<7))
        let repeated = ShiftBatch(card: copied.result, anchor: next, template: nil, days: Set(0..<7))
        XCTAssertEqual(copied.ready, 5)
        XCTAssertEqual(copied.week.cents, 133000)
        XCTAssertEqual(repeated.ready, 0)
        XCTAssertEqual(repeated.skipped, 5)
        XCTAssertEqual(repeated.result.shifts, copied.result.shifts)
    }

    func testSkipsOnlyConflictingPartOfCopiedDay() {
        let prior = Civil.day(monday, plus: -7)
        let morning = Shift(day: prior, start: 360, end: 600, rate: 2000)
        let evening = Shift(day: prior, start: 1080, end: 1320, rate: 2800)
        let card = Timecard(shifts: [morning, evening, standard])
        let plan = ShiftBatch(card: card, anchor: monday, template: nil, days: [0])
        XCTAssertEqual(plan.ready, 1)
        XCTAssertEqual(plan.skipped, 1)
        XCTAssertNotNil(plan.lines.first?.issue)
        XCTAssertNil(plan.lines.last?.issue)
        XCTAssertEqual(plan.result.shifts.last?.start, evening.start)
    }

    func testOvernightBoundariesOnBothSidesOfTheWeek() {
        var previousNight = nights
        previousNight.day = Civil.day(monday, plus: -1)
        let early = Shift(day: monday, start: 419, end: 600, rate: 2000)
        let future = Shift(day: Civil.day(monday, plus: 7), start: 360, end: 600, rate: 2000)
        let card = Timecard(shifts: [previousNight, future])
        let startsEarly = ShiftBatch(card: card, anchor: monday, template: early, days: [0, 1])
        XCTAssertEqual(startsEarly.skipped, 1)
        XCTAssertEqual(startsEarly.ready, 1)
        XCTAssertEqual(startsEarly.result.shifts.last?.day, Civil.day(monday, plus: 1))
        let endsLate = ShiftBatch(card: card, anchor: monday, template: nights, days: [5, 6])
        XCTAssertEqual(endsLate.skipped, 1)
        XCTAssertEqual(endsLate.ready, 1)
        var adjacent = early
        adjacent.start = 420
        XCTAssertEqual(ShiftBatch(card: card, anchor: monday, template: adjacent, days: [0]).ready, 1)
    }

    func testActiveAndPausedTimerAcrossMidnight() {
        let start = monday.addingTimeInterval(23 * 3600)
        var timer = Running(started: start, job: "Driver", rate: 2000)
        timer.toggle(at: start.addingTimeInterval(600))
        let card = Timecard(timer: timer)
        let now = start.addingTimeInterval(11 * 3600)
        let plan = ShiftBatch(card: card, anchor: monday, template: standard, days: [0, 1, 2],
                              now: now, zone: Civil.calendar.timeZone)
        XCTAssertEqual(plan.ready, 2)
        XCTAssertEqual(plan.skipped, 1)
        XCTAssertEqual(plan.lines[1].issue, "Overlaps the active timer.")
        XCTAssertEqual(plan.result.timer, timer)
        let overnight = ShiftBatch(card: card, anchor: monday, template: nights, days: [0],
                                   now: now, zone: Civil.calendar.timeZone)
        XCTAssertEqual(overnight.ready, 0)
    }

    func testTimerOverlapRecheckedAtCommit() {
        let start = monday.addingTimeInterval(7 * 3600)
        let card = Timecard(timer: Running(started: start, job: "", rate: 1000))
        let initial = ShiftBatch(card: card, anchor: monday, template: standard, days: [0],
                                 now: start.addingTimeInterval(600), zone: Civil.calendar.timeZone)
        let fresh = ShiftBatch(card: card, anchor: monday, template: standard, days: [0],
                               now: start.addingTimeInterval(3700), zone: Civil.calendar.timeZone)
        XCTAssertEqual(initial.ready, 1)
        XCTAssertEqual(fresh.skipped, 1)
        XCTAssertTrue(fresh.result.shifts.isEmpty)
    }

    func testNoSourceOrSelectionDoesNothing() {
        let card = Timecard(shifts: [standard])
        let empty = ShiftBatch(card: card, anchor: monday, template: nil, days: Set(0..<7))
        let none = ShiftBatch(card: card, anchor: monday, template: nights, days: [])
        for batch in [empty, none] {
            XCTAssertTrue(batch.lines.isEmpty)
            XCTAssertEqual(batch.result.shifts, card.shifts)
            XCTAssertEqual(batch.week.cents, 20000)
        }
    }

    func testInvalidTemplateRejectedBeforeCalculatingEarnings() {
        var invalid = standard
        invalid.pause = invalid.span
        let plan = ShiftBatch(card: Timecard(), anchor: monday, template: invalid, days: [0, 1])
        XCTAssertEqual(plan.skipped, 2)
        XCTAssertTrue(plan.result.shifts.isEmpty)
        XCTAssertEqual(plan.paid, 0)
        invalid = standard
        invalid.rate = 0
        XCTAssertEqual(ShiftBatch(card: Timecard(), anchor: monday, template: invalid, days: [0]).ready, 0)
    }

    func testPreviewReallocatesOvertimeToLaterSavedShift() {
        let saturday = Shift(day: Civil.day(monday, plus: 5), start: 480, end: 990, pause: 30, rate: 4000)
        let card = Timecard(shifts: [saturday])
        let plan = ShiftBatch(card: card, anchor: monday, template: standard, days: Set(0...4))
        XCTAssertEqual(plan.paid, 2400)
        XCTAssertEqual(plan.week.paid, 2880)
        XCTAssertEqual(plan.week.rows.last?.overtime, 480)
        XCTAssertEqual(plan.week.cents, 143000)
        XCTAssertEqual(plan.result.week(at: monday).cents, plan.week.cents)
        XCTAssertEqual(card.shifts, [saturday])
    }
}
