import XCTest
@testable import ClockMark

final class PayTrendsTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    func testCalendarWindowsIncludeSelectedWeekAndKeepEmptyGaps() {
        var card = Timecard.example(at: monday)
        for offset in [-84, -77, -49, -21, 7] {
            card.shifts.append(Shift(day: Civil.day(monday, plus: offset), rate: 1800))
        }
        let anchor = Civil.day(monday, plus: 6)
        for span in TrendSpan.allCases {
            let trends = PayTrends(card: card, anchor: anchor, span: span)
            XCTAssertEqual(trends.reports.count, span.rawValue)
            XCTAssertEqual(trends.reports.last?.week.first, monday)
            XCTAssertEqual(trends.reports.first?.week.first, Civil.day(monday, plus: 7 - 7 * span.rawValue))
            XCTAssertEqual(trends.shifts, 5 + span.rawValue / 4)
            XCTAssertEqual(trends.active.count, 1 + span.rawValue / 4)
            XCTAssertTrue(trends.reports[span.rawValue - 2].week.rows.isEmpty)
        }
    }

    func testTwoWeeksUseIndependentThresholdsAndPreserveJobOvertime() {
        var card = Timecard.example(at: monday)
        card.shifts += Timecard.example(at: Civil.day(monday, plus: -7)).shifts
        let total = PayTrends(card: card, anchor: monday, span: .four)
        let inventory = PayTrends(card: card, anchor: monday, span: .four, job: " inventory ")
        let warehouse = PayTrends(card: card, anchor: monday, span: .four, job: "Warehouse A")
        XCTAssertEqual(total.shifts, 10)
        XCTAssertEqual(total.paid, 5400)
        XCTAssertEqual(total.overtime, 600)
        XCTAssertEqual(total.cents, 266_000)
        XCTAssertEqual(inventory.cents, 64_400)
        XCTAssertEqual(warehouse.overtime, 0)
        XCTAssertEqual(inventory.overtime, total.overtime)
        XCTAssertEqual(warehouse.cents + inventory.cents, total.cents)
    }

    func testSundayBoundaryKeepsOvernightWithStartEvenAcrossYear() {
        let sunday = Civil.day(monday, plus: 13)
        var card = Timecard()
        card.rules.sunday = true
        card.shifts = [
            Shift(day: Civil.day(sunday, plus: -1), start: 1380, end: 60, pause: 0, rate: 2000),
            Shift(day: sunday, start: 60, end: 120, pause: 0, rate: 3000)
        ]
        let trend = PayTrends(card: card, anchor: sunday, span: .four)
        XCTAssertEqual(trend.reports.last?.week.first, sunday)
        XCTAssertEqual(trend.active.map(\.week.cents), [4000, 3000])
        XCTAssertEqual(trend.paid, 180)
    }

    func testZeroReceiptsAreIncludedButStaleAndUnrelatedChecksAreExcluded() {
        var card = Timecard.exportFixture(at: monday)
        let previous = Civil.day(monday, plus: -7)
        card.shifts += Timecard.example(at: previous).shifts
        let current = card.week(at: monday)
        let earlier = card.week(at: previous)
        card.recordGross(0, week: current, job: nil)
        card.recordGross(77777, week: current, job: "Inventory")
        card.recordGross(99999, week: earlier, job: nil)
        card.shifts.removeLast()
        let full = PayTrends(card: card, anchor: monday, span: .four)
        XCTAssertEqual(full.checked, [-133_000])
        XCTAssertEqual(full.netDifference, -133_000)
        XCTAssertEqual(full.reports[2].check, .stale)
        let job = PayTrends(card: card, anchor: monday, span: .four, job: "Inventory")
        XCTAssertEqual(job.checked, [77777 - 32200])
        let csv = full.csv(includeChecks: true)
        XCTAssertFalse(csv.contains("999.99"))
        XCTAssertFalse(csv.contains("777.77"))
        XCTAssertTrue(csv.contains(",0.00,-1330.00\r\n"))
    }

    func testSampleTrendsKeepVisibleTotalsWithoutExportingAnyCSV() {
        var card = Timecard.example(at: monday)
        card.recordGross(31_415, week: card.week(at: monday), job: "Inventory")
        for span in TrendSpan.allCases {
            let trend = PayTrends(card: card, anchor: monday, span: span, job: "Inventory")
            XCTAssertEqual(trend.cents, 32_200)
            XCTAssertEqual(trend.netDifference, -785)
            XCTAssertTrue(trend.csv().isEmpty)
            XCTAssertTrue(trend.csv(includeChecks: true).isEmpty)
        }
    }

    func testCSVIsSummaryOnlyAndConfirmationIsOptIn() {
        var card = Timecard.exportFixture(at: monday)
        let week = card.week(at: monday)
        card.recordGross(31415, week: week, job: "inventory")
        let trend = PayTrends(card: card, anchor: monday, span: .four, job: "Inventory")
        let csv = trend.csv()
        XCTAssertFalse(csv.contains(card.rules.worker))
        XCTAssertFalse(csv.contains("Inventory"))
        XCTAssertFalse(csv.contains("Warehouse"))
        XCTAssertFalse(csv.contains("314.15"))
        XCTAssertFalse(csv.contains("16:00"))
        XCTAssertTrue(csv.contains("My hours,Single job,2026-12-21,1,540,300,322.00,"))
        XCTAssertTrue(csv.contains("2026-12-14,0,,,,"))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count, 5)
        XCTAssertTrue(trend.csv(includeChecks: true).contains(",314.15,-7.85\r\n"))
    }

    func testAbsentJobRetainsScopeAcrossChangesAndEmptyWeeksHaveNoCheck() {
        var card = Timecard.exportFixture(at: monday)
        card.shifts.append(Shift(day: Civil.day(monday, plus: -49), rate: 1600, job: "Old job"))
        let narrow = PayTrends(card: card, anchor: monday, span: .four, job: "Old job")
        XCTAssertTrue(narrow.jobs.contains("Old job"))
        XCTAssertNil(narrow.netDifference)
        XCTAssertEqual(narrow.shifts, 0)
        XCTAssertFalse(narrow.csv().contains("1330.00"))
        let wide = PayTrends(card: card, anchor: monday, span: .eight, job: "Old job")
        XCTAssertEqual(wide.shifts, 1)
        XCTAssertEqual(wide.cents, 13_600)
    }

    func testRunningTimerIsNeverIncludedAndBlankJobDiffersFromAllJobs() {
        var card = Timecard.example(at: monday)
        card.timer = Running(started: monday, job: "", rate: 1000)
        card.shifts[0].job = " "
        let selected = PayTrends(card: card, anchor: monday, span: .four, job: "")
        let all = PayTrends(card: card, anchor: monday, span: .four)
        XCTAssertEqual(selected.shifts, 1)
        XCTAssertEqual(selected.cents, 25_200)
        XCTAssertEqual(all.shifts, 5)
        XCTAssertEqual(all.cents, 133_000)
    }
}
