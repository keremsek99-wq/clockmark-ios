import XCTest
@testable import ClockMark

final class PayReasonsTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    private func ids(_ card: Timecard, _ actual: Int, job: String? = nil) -> [String] {
        PayExplainer.reasons(card: card, period: card.payPeriod(at: monday), job: job, actual: actual).map(\.id)
    }

    func testMissingPremiumIsFoundOnlyNearTheExactAmount() {
        let card = Timecard.example(at: monday).ownCopy()
        XCTAssertEqual(ids(card, 126_000), ["premium"])
        XCTAssertEqual(ids(card, 126_090), ["premium"])
        XCTAssertTrue(ids(card, 126_500).isEmpty)
        XCTAssertTrue(ids(card, 133_000).isEmpty)
    }

    func testMissingShiftNamesTheDate() {
        let shifts = [8, 6, 5].enumerated().map { index, hours in
            Shift(day: Civil.day(monday, plus: index), start: 480, end: 480 + hours * 60, pause: 0, rate: 2000)
        }
        let card = Timecard(shifts: shifts)
        XCTAssertEqual(ids(card, 26_000), ["shift-" + shifts[1].id.uuidString])
        // 19 hours less three half-hour breaks.
        XCTAssertEqual(ids(card, 35_000), ["break"])
    }

    func testRulesOnlyMatchInTheirOwnDirection() {
        let long = (0..<4).map { Shift(day: Civil.day(monday, plus: $0), start: 360, end: 960, pause: 0, rate: 2000) }
        var card = Timecard(shifts: long)
        XCTAssertEqual(ids(card, 88_000), ["daily"])
        card.rules.basis = .california
        XCTAssertTrue(ids(card, 80_000).contains("weekly"))
        XCTAssertTrue(ids(card, 80_000).contains("premium"))
    }

    func testTwoWeekPeriodKeepsWeeklyOvertimeAndSeparateReceipts() throws {
        let previous = Civil.day(monday, plus: -7)
        func week(_ start: Date, _ hours: Int) -> [Shift] {
            (0..<5).map { Shift(day: Civil.day(start, plus: $0), start: 360, end: 360 + hours * 60, pause: 0, rate: 2000) }
        }
        var card = Timecard(shifts: week(previous, 10) + week(monday, 6))
        card.recordGross(60_000, week: card.week(at: previous), job: nil)
        card.rules.payWeeks = 2
        card.rules.periodStart = previous
        let period = card.payPeriod(at: monday)
        XCTAssertEqual(period.first, previous)
        XCTAssertEqual(period.paid, 80 * 60)
        XCTAssertEqual(period.overtime, 10 * 60)
        XCTAssertEqual(period.cents, 170_000)
        XCTAssertEqual(card.payPeriod(at: previous).first, previous)
        XCTAssertEqual(card.payPeriod(at: Civil.day(monday, plus: 7)).first, Civil.day(monday, plus: 7))
        XCTAssertEqual(card.payPeriod(at: Civil.day(previous, plus: -1)).first, Civil.day(previous, plus: -14))
        XCTAssertNil(card.receipt(week: period, job: nil))
        XCTAssertTrue(ids(card, 160_000).contains("pooled"))
        card.recordGross(160_000, week: period, job: nil)
        let restored = try LocalCard.decode(JSONEncoder().encode(card))
        XCTAssertEqual(restored.receipt(week: restored.payPeriod(at: monday), job: nil)?.cents, 160_000)
        XCTAssertEqual(restored.receipt(week: restored.week(at: previous), job: nil)?.cents, 60_000)
        XCTAssertFalse(try XCTUnwrap(restored.receipt(week: period, job: nil)).isStale(week: period, job: nil))
        XCTAssertTrue(period.title.contains("Dec 27"))
    }

    func testBackupRejectsSamplesAndDamagedFiles() throws {
        let card = Timecard.example(at: monday)
        XCTAssertThrowsError(try LocalCard.decode(JSONEncoder().encode(card)))
        XCTAssertThrowsError(try LocalCard.decode(Data("{}".utf8)))
        let own = card.ownCopy()
        XCTAssertEqual(try LocalCard.decode(JSONEncoder().encode(own)).shifts, own.shifts)
        var running = own
        running.timer = Running(started: monday, job: "", rate: 2800)
        XCTAssertNil(CardBackup(card: running).contents.timer)
        XCTAssertEqual(CardBackup(card: running).contents.shifts, own.shifts)
        var broken = own
        broken.shifts[0].pause = 5000
        XCTAssertThrowsError(try LocalCard.decode(JSONEncoder().encode(broken)))
    }
}
