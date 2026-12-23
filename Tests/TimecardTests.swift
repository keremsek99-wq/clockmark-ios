import XCTest
import UIKit
@testable import ClockMark

final class TimecardTests: XCTestCase {
    let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    func testWeekStarts() {
        let sunday = Civil.day(monday, plus: 6)
        XCTAssertEqual(Civil.start(sunday, sunday: false), monday)
        XCTAssertEqual(Civil.start(sunday, sunday: true), sunday)
        XCTAssertEqual(Civil.start(monday, sunday: true), Civil.day(monday, plus: -1))
    }

    func testWeekWithOvertime() {
        var card = Timecard.example(at: monday)
        let week = card.week(at: monday)
        XCTAssertEqual(week.regular, 40 * 60)
        XCTAssertEqual(week.overtime, 300)
        XCTAssertEqual(week.paid, 2700)
        XCTAssertEqual(week.cents, 133000)
        card.rules.doubleTime = true
        XCTAssertEqual(card.week(at: monday).cents, 140000)
        card.rules.basis = .none
        XCTAssertEqual(card.week(at: monday).cents, 126000)
    }

    func testDailyThresholdSplitsTheLaterShift() {
        var card = Timecard()
        card.rules.basis = .daily
        let early = Shift(day: monday, start: 420, end: 780, pause: 0, rate: 1000)
        let late = Shift(day: monday, start: 840, end: 1080, pause: 0, rate: 2400)
        let nextDay = Shift(day: Civil.day(monday, plus: 1), start: 540, end: 660, pause: 0, rate: 1800)
        card.shifts = [late, nextDay, early]
        let week = card.week(at: monday)
        XCTAssertEqual(week.rows.map(\.overtime), [0, 120, 0])
        // $192 straight time over 12 hours is a $16 regular rate. Two hours add $8 each.
        XCTAssertEqual(week.cents, 20800)
        card.rules.shiftRateOvertime = true
        XCTAssertEqual(card.week(at: monday).cents, 21600)
    }

    private func days(_ hours: [Int], rate: Int = 2500) -> [Shift] {
        hours.enumerated().map { index, value in
            Shift(day: Civil.day(monday, plus: index), start: 360, end: 360 + value * 60, pause: 0, rate: rate)
        }
    }

    func testWeightedAverageDoesNotDependOnShiftOrder() {
        let long = days([10, 10, 10, 10], rate: 2000)
        var last = days([10], rate: 3000)[0]
        last.day = Civil.day(monday, plus: 4)
        var card = Timecard(shifts: long + [last])
        // $1,100 straight time / 50 h = $22. Ten overtime hours add $11 each.
        XCTAssertEqual(card.week(at: monday).cents, 121_000)
        XCTAssertTrue(card.week(at: monday).mixedRates)
        card.rules.shiftRateOvertime = true
        XCTAssertEqual(card.week(at: monday).cents, 125_000)
        card.rules.shiftRateOvertime = nil
        var first = last
        first.day = Civil.day(monday, plus: -1)
        card.shifts = long + [first]
        card.rules.sunday = true
        XCTAssertEqual(card.week(at: monday).cents, 121_000)
    }

    func testCaliforniaCombinesDailyAndWeeklyWithoutCountingHoursTwice() {
        var card = Timecard(shifts: days([9, 9, 9, 9, 9, 9]))
        card.rules.basis = .california
        var week = card.week(at: monday)
        XCTAssertEqual(week.regular, 40 * 60)
        XCTAssertEqual(week.overtime, 14 * 60)
        XCTAssertEqual(week.double, 0)
        XCTAssertEqual(week.cents, 152_500)
        card.rules.basis = .daily
        XCTAssertEqual(card.week(at: monday).cents, 142_500)
        card.rules.basis = .california
        card.shifts = days([10, 10, 10, 10])
        XCTAssertEqual(card.week(at: monday).overtime, 8 * 60)
        card.shifts = days([13])
        week = card.week(at: monday)
        XCTAssertEqual(week.overtime, 5 * 60)
        XCTAssertEqual(week.double, 60)
        XCTAssertEqual(week.cents, 40_000)
        XCTAssertFalse(week.rules.description.isEmpty)
    }

    func testCaliforniaSeventhDayAndSplitShifts() {
        var card = Timecard(shifts: days([4, 4, 4, 4, 4, 4, 9], rate: 2000))
        card.rules.basis = .california
        var week = card.week(at: monday)
        XCTAssertEqual(week.regular, 24 * 60)
        XCTAssertEqual(week.overtime, 9 * 60)
        XCTAssertEqual(week.double, 60)
        XCTAssertEqual(week.cents, 48_000 + 24_000 + 4_000)
        card.shifts = [Shift(day: monday, start: 0, end: 420, pause: 0, rate: 2000),
                       Shift(day: monday, start: 480, end: 840, pause: 0, rate: 2000)]
        week = card.week(at: monday)
        XCTAssertEqual(week.rows.map(\.regular), [420, 60])
        XCTAssertEqual(week.rows.map(\.double), [0, 60])
        XCTAssertEqual(week.overtime, 300)
    }

    func testOvernightAndValidation() {
        let sunday = Civil.day(monday, plus: 6)
        let night = Shift(day: sunday, start: 1320, end: 360, pause: 45, rate: 2000)
        XCTAssertEqual(night.paid, 435)
        let next = Civil.day(sunday, plus: 1)
        var morning = Shift(day: next, start: 359, end: 420, pause: 0, rate: 2000)
        XCTAssertNotNil(morning.problem(in: [night]))
        morning.start = 360
        XCTAssertNil(morning.problem(in: [night]))
        XCTAssertNil(morning.problem(in: [morning]))
        morning.pause = 60
        XCTAssertNotNil(morning.problem(in: []))
        morning.end = morning.start
        XCTAssertNotNil(morning.problem(in: []))
        let card = Timecard(shifts: [night])
        XCTAssertEqual(card.week(at: monday).paid, 435)
        XCTAssertEqual(card.week(at: next).paid, 0)
    }

    func testRatesAndRounding() {
        XCTAssertEqual(Civil.rate(" 12,5 "), 1250)
        XCTAssertEqual(Civil.rate("12.05"), 1205)
        XCTAssertNil(Civil.rate("-3"))
        XCTAssertNil(Civil.rate("39.999"))
        XCTAssertNil(Civil.rate("0"))
        let shift = Shift(day: monday, start: 0, end: 1, pause: 0, rate: 33)
        XCTAssertEqual(Timecard(shifts: [shift]).week(at: monday).cents, 1)
    }

    func testFirstManualEntryHasNoImplicitHoursOrBreak() throws {
        let card = Timecard()
        let now = monday.addingTimeInterval(16 * 3600 + 35 * 60)
        var draft = card.manualEntry(on: monday, rate: 0, now: now, zone: Civil.calendar.timeZone)
        XCTAssertEqual(draft.start, 995)
        XCTAssertEqual(draft.end, draft.start)
        XCTAssertEqual(draft.pause, 0)
        XCTAssertNil(card.estimate(draft))
        draft.start = 515
        XCTAssertNil(card.estimate(draft))
        draft.rate = try XCTUnwrap(Civil.rate("18,75"))
        XCTAssertEqual(card.estimate(draft)?.cents, 15_000)
        XCTAssertTrue(card.needsFirstShift)
        XCTAssertTrue(card.shifts.isEmpty)
    }

    func testFirstClockInRequiresRateAndPersistsOnlyTheTimer() throws {
        let card = Timecard()
        XCTAssertTrue(card.needsFirstShift)
        XCTAssertNil(card.clockingIn(rate: 0))
        XCTAssertNil(card.clockingIn(rate: 1_000_000))
        let running = try XCTUnwrap(card.clockingIn(rate: 1975, now: monday, zone: Civil.calendar.timeZone))
        XCTAssertEqual(running.rules.rate, 1975)
        XCTAssertEqual(running.timer?.rate, 1975)
        XCTAssertTrue(running.shifts.isEmpty)
        XCTAssertFalse(running.needsFirstShift)
        XCTAssertFalse(running.addsWork(to: card))
        XCTAssertNil(running.clockingIn(rate: 2800))
        XCTAssertEqual(running.liveEstimate(at: monday.addingTimeInterval(3600), zone: Civil.calendar.timeZone)?.cents, 1975)
        let job = try XCTUnwrap(card.clockingIn(rate: 2700, job: "Night"))
        XCTAssertEqual(job.rules.rate, card.rules.rate)
        XCTAssertEqual(job.timer?.job, "Night")
    }

    func testClockInRespectsOvernightShiftEnd() {
        let night = Shift(day: monday, start: 1380, end: 60, pause: 0, rate: 2000)
        let card = Timecard(shifts: [night])
        let zone = Civil.calendar.timeZone
        XCTAssertNil(card.clockingIn(rate: 2000, now: night.endDate.addingTimeInterval(-1), zone: zone))
        XCTAssertNotNil(card.clockingIn(rate: 2000, now: night.endDate, zone: zone))
    }

    func testShortcutsPreferLatestCompletedJobAndUseCurrentProfileRate() throws {
        let current = Job(name: "Main shop", rate: 2400)
        let last = Shift(day: monday, start: 480, end: 990, pause: 30, rate: 2000, job: "MAIN  shop")
        let older = Shift(day: Civil.day(monday, plus: -1), rate: 1800)
        let scheduled = Shift(day: Civil.day(monday, plus: 2), rate: 3000)
        let card = Timecard(shifts: [last, scheduled, older], jobs: [current])
        let now = Civil.day(monday, plus: 1).addingTimeInterval(17 * 3600)
        let options = card.shortcuts(at: now, zone: Civil.calendar.timeZone)
        XCTAssertEqual(options.profile, current)
        let draft = try XCTUnwrap(options.draft)
        XCTAssertNotEqual(last.id, draft.id)
        XCTAssertEqual(draft.day, Civil.day(now))
        XCTAssertEqual(draft.job, current.name)
        XCTAssertEqual(draft.rate, current.rate)
        XCTAssertEqual(draft.pause, 30)
        XCTAssertEqual(card.estimate(draft)?.cents, 19_200)
        XCTAssertEqual(card.shifts, [last, scheduled, older])
        XCTAssertNil(card.timer)
    }

    func testCopyWaitsForLocalFinishAndCannotDuplicateSavedHours() throws {
        let shift = Shift(day: monday, start: 480, end: 990, pause: 30, rate: 1800)
        var card = Timecard(shifts: [shift])
        card.rules.rate = 2200
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 3 * 3600))
        let finish = Civil.day(monday, plus: 1).addingTimeInterval(13 * 3600 + 1800)
        XCTAssertNil(card.shortcuts(at: finish.addingTimeInterval(-1), zone: zone).draft)
        let draft = try XCTUnwrap(card.shortcuts(at: finish, zone: zone).draft)
        XCTAssertEqual(draft.rate, 2200)
        card.shifts.append(draft)
        XCTAssertNil(card.shortcuts(at: finish, zone: zone).draft)
    }

    func testOvernightCopyUsesStartDayAndRejectsConflictingHours() throws {
        let zone = Civil.calendar.timeZone
        let shift = Shift(day: Civil.day(monday, plus: -2), start: 1320, end: 360, pause: 45, rate: 1800, job: "Old site")
        var card = Timecard(shifts: [shift])
        let now = monday.addingTimeInterval(7 * 3600)
        let options = card.shortcuts(at: now, zone: zone)
        XCTAssertNil(options.profile)
        let draft = try XCTUnwrap(options.draft)
        XCTAssertEqual(draft.day, Civil.day(monday, plus: -1))
        XCTAssertEqual(draft.endDate, monday.addingTimeInterval(6 * 3600))
        XCTAssertEqual(draft.rate, shift.rate)
        XCTAssertEqual(draft.job, shift.job)
        card.shifts.append(Shift(day: monday, start: 340, end: 540, pause: 0, rate: 2400))
        XCTAssertNil(card.shortcuts(at: now, zone: zone).draft)
    }

    func testShortcutsUnavailableInSampleAndDuringTimer() throws {
        let now = Civil.day(monday, plus: 7).addingTimeInterval(20 * 3600)
        let zone = Civil.calendar.timeZone
        let sample = Timecard.example(at: monday)
        XCTAssertNil(sample.shortcuts(at: now, zone: zone).draft)
        XCTAssertNil(sample.shortcuts(at: now, zone: zone).profile)
        XCTAssertNil(sample.clockingIn(rate: 2000, now: now, zone: zone))
        let real = Timecard(shifts: [Shift(day: monday, rate: 2000, job: "A")], jobs: [Job(name: "A", rate: 2000)])
        let active = try XCTUnwrap(real.clockingIn(rate: 2000, now: now, zone: zone))
        XCTAssertNil(active.shortcuts(at: now, zone: zone).draft)
        XCTAssertNil(active.shortcuts(at: now, zone: zone).profile)
    }

    func testAddShiftUsesTodayOnlyWithinCurrentPersonalWeek() {
        let tuesday = Civil.day(monday, plus: 1)
        let previous = Civil.day(monday, plus: -7)
        let card = Timecard()
        XCTAssertEqual(card.entryDay(inWeekOf: monday, today: tuesday), tuesday)
        XCTAssertEqual(card.entryDay(inWeekOf: previous, today: tuesday), previous)
        XCTAssertEqual(Timecard.example(at: monday).entryDay(inWeekOf: monday, today: tuesday), monday)
    }

    func testOnlyNewPaidWorkQualifiesAsACompletedTask() {
        let blank = Timecard()
        var saved = Timecard(shifts: [Shift(day: monday, rate: 1800)])
        XCTAssertTrue(saved.addsWork(to: blank))
        let prior = saved
        saved.shifts[0].rate = 2200
        XCTAssertFalse(saved.addsWork(to: prior))
        XCTAssertFalse(blank.addsWork(to: saved))
        XCTAssertFalse(saved.addsWork(to: saved))
        saved.shifts.append(Shift(day: monday, start: 60, end: 60, pause: 0, rate: 1800))
        XCTAssertFalse(saved.addsWork(to: prior))
    }

    func testTrendContextCountsDistinctWeeksInsideSelectedRange() {
        var card = Timecard.example(at: monday)
        XCTAssertEqual(card.loggedWeeks(endingAt: monday, count: 12), 1)
        for offset in [-84, -77, 7] {
            card.shifts.append(Shift(day: Civil.day(monday, plus: offset), rate: 1800))
        }
        XCTAssertEqual(card.loggedWeeks(endingAt: monday, count: 12), 2)
        XCTAssertEqual(card.loggedWeeks(endingAt: monday, count: 4), 1)
        card.rules.sunday = true
        card.shifts.append(Shift(day: Civil.day(monday, plus: 6), rate: 1800))
        XCTAssertEqual(card.loggedWeeks(endingAt: monday, count: 12), 2)
    }

    func testRunningClockPersistsBreaks() throws {
        let started = monday.addingTimeInterval(23 * 3600)
        var timer = Running(started: started, job: "Late", rate: 5000)
        timer.toggle(at: started.addingTimeInterval(1800))
        XCTAssertEqual(timer.elapsed(at: started.addingTimeInterval(2400)), 1800)
        timer.toggle(at: started.addingTimeInterval(2700))
        let card = Timecard(timer: timer)
        let saved = try JSONEncoder().encode(card)
        let copy = try JSONDecoder().decode(Timecard.self, from: saved)
        XCTAssertEqual(copy.timer, timer)
        let result = timer.draft(at: started.addingTimeInterval(7200), zone: Civil.calendar.timeZone)
        XCTAssertEqual(result.shift.paid, 105)
        XCTAssertTrue(result.shift.overnight)
        XCTAssertTrue(result.accepts(result.shift, confirmed: false))
    }

    func testTwentyFiveHoursCannotBeSavedAsOneHour() {
        let start = monday.addingTimeInterval(8 * 3600)
        let timer = Running(started: start, job: "", rate: 3000)
        let review = timer.draft(at: start.addingTimeInterval(25 * 3600), zone: Civil.calendar.timeZone)
        XCTAssertEqual(review.shift.span, 60)
        XCTAssertTrue(review.requiresCorrection)
        XCTAssertFalse(review.accepts(review.shift, confirmed: true))
        var corrected = review.shift
        corrected.pause = 5
        XCTAssertFalse(review.accepts(corrected, confirmed: true))
        corrected.end = 16 * 60
        XCTAssertFalse(review.accepts(corrected, confirmed: false))
        XCTAssertTrue(review.accepts(corrected, confirmed: true))
    }

    func testFallBackRequiresManualDurationAndConfirmation() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-01T05:45:00Z"))
        let timer = Running(started: start, job: "", rate: 3000)
        let review = timer.draft(at: start.addingTimeInterval(1800), zone: zone)
        XCTAssertEqual(review.shift.span, 1410)
        XCTAssertEqual(review.elapsed, 1800)
        XCTAssertTrue(review.requiresCorrection)
        XCTAssertFalse(review.accepts(review.shift, confirmed: true))
        var corrected = review.shift
        corrected.end = corrected.start + 30
        XCTAssertFalse(review.accepts(corrected, confirmed: false))
        XCTAssertTrue(review.accepts(corrected, confirmed: true))
    }

    func testSpringForwardAndMinuteBoundary() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-08T06:45:00Z"))
        let timer = Running(started: start, job: "", rate: 3000)
        let review = timer.draft(at: start.addingTimeInterval(1800), zone: zone)
        XCTAssertEqual(review.shift.span, 90)
        XCTAssertFalse(review.accepts(review.shift, confirmed: true))
        XCTAssertFalse(TimerReview(shift: review.shift, elapsed: 90 * 60 + 59).requiresCorrection)
        XCTAssertTrue(TimerReview(shift: review.shift, elapsed: 90 * 60 + 60).requiresCorrection)
    }

    @MainActor func testExportCleanupIsScopedAndRepeatable() throws {
        let week = Timecard.exportFixture(at: monday).week(at: monday)
        let signed = try PreparedTimesheet(week: week, strokes: [[.zero, CGPoint(x: 0.5, y: 0.5)]])
        defer { signed.remove() }
        let other = try PreparedTimesheet(week: week, strokes: [])
        defer { other.remove() }
        XCTAssertEqual(signed.files.count, 2)
        XCTAssertTrue(signed.files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        signed.remove()
        signed.remove()
        XCTAssertFalse(signed.files.contains { FileManager.default.fileExists(atPath: $0.path) })
        XCTAssertTrue(other.files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    func testCSVEscapingAndDateRollover() {
        let shift = Shift(day: monday, start: 1320, end: 360, pause: 0,
                          rate: 1250, job: "=X,\"a\"")
        let csv = TimesheetExport.csv(Timecard(shifts: [shift]).week(at: monday))
        XCTAssertTrue(csv.contains("\"'=X,\"\"a\"\"\""))
        XCTAssertTrue(csv.contains("2026-12-21,22:00,2026-12-22,06:00"))
        XCTAssertTrue(csv.contains("TOTAL,,,,,,0,480,480,0,0,,100.00"))
    }

    @MainActor func testMultiPagePDF() throws {
        var card = Timecard()
        for i in 0..<14 {
            card.shifts.append(Shift(day: monday, start: i * 60, end: i * 60 + 45, pause: 0, rate: 3000))
        }
        let data = TimesheetExport.pdf(card.week(at: monday), strokes: [[.zero, CGPoint(x: 0.5, y: 0.8)]])
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(document.numberOfPages, 2)
    }

    func testAmountsAndTimesReadAsInTheUnitedStates() {
        XCTAssertEqual(Civil.money(0), "$0.00")
        XCTAssertEqual(Civil.money(99_999), "$999.99")
        XCTAssertEqual(Civil.money(133_000), "$1,330.00")
        XCTAssertEqual(Civil.money(123_456_789), "$1,234,567.89")
        XCTAssertEqual(Civil.clock(0), "12:00 AM")
        XCTAssertEqual(Civil.clock(450), "7:30 AM")
        XCTAssertEqual(Civil.clock(720), "12:00 PM")
        XCTAssertEqual(Civil.clock(1439), "11:59 PM")
        XCTAssertEqual(Civil.time(1320), "22:00")
    }
}
