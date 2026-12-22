import XCTest
import PDFKit
@testable import ClockMark

extension Timecard {
    /// Match the arithmetic of the demo on a regular personal card.
    static func exportFixture(at date: Date) -> Timecard {
        let example = Timecard.example(at: date)
        return Timecard(rules: example.rules, shifts: example.shifts, jobs: example.jobs)
    }
}

final class ReportAuditTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    @MainActor func testSampleCanComparePayButCannotProduceSignedFiles() throws {
        var card = Timecard.example(at: monday)
        let week = card.week(at: monday)
        card.recordGross(126_000, week: week, job: nil)
        let restored = try JSONDecoder().decode(Timecard.self, from: JSONEncoder().encode(card))
        let report = TimesheetReport(week: restored.week(at: monday), card: restored)
        XCTAssertEqual(report.delta, -7_000)
        XCTAssertTrue(report.week.isSample)
        let signature = [[CGPoint.zero, CGPoint(x: 0.75, y: 0.25)]]
        XCTAssertTrue(TimesheetExport.csv(report).isEmpty)
        XCTAssertTrue(TimesheetExport.pdf(report, strokes: signature).isEmpty)
        XCTAssertThrowsError(try PreparedTimesheet(report: report, strokes: signature))
        let job = week.filtered(job: "Inventory")
        XCTAssertTrue(job.isSample)
        XCTAssertEqual(job.cents, 32_200)
        XCTAssertTrue(TimesheetExport.csv(job).isEmpty)
        XCTAssertThrowsError(try PreparedTimesheet(week: job, strokes: []))
    }

    func testOnlySelectedJobAndItsGrossReachCSV() {
        var card = Timecard.exportFixture(at: monday)
        let full = card.week(at: monday)
        card.recordGross(123456, week: full, job: nil)
        card.recordGross(99999, week: full, job: "Warehouse A")
        card.recordGross(30000, week: full, job: "Inventory")
        let report = TimesheetReport(week: full, job: "Inventory", card: card)
        XCTAssertEqual(report.week.rows.count, 1)
        XCTAssertEqual(report.week.overtime, 300)
        XCTAssertEqual(report.week.cents, 32200)
        XCTAssertEqual(report.week.unpaid, 30)
        XCTAssertEqual(report.delta, -2200)
        let csv = TimesheetExport.csv(report)
        XCTAssertTrue(csv.contains("TOTAL,,,,,,30,540,240,300,0,,322.00"))
        XCTAssertTrue(csv.hasSuffix(",300.00,-22.00\r\n"))
        XCTAssertFalse(csv.contains("Warehouse A"))
        XCTAssertFalse(csv.contains("999.99"))
        XCTAssertFalse(csv.contains("1234.56"))
    }

    func testMissingAndZeroAreDistinct() {
        var card = Timecard.exportFixture(at: monday)
        let full = card.week(at: monday)
        card.recordGross(0, week: full, job: nil)
        let all = TimesheetReport(week: full, card: card)
        XCTAssertEqual(all.actual, 0)
        XCTAssertEqual(all.delta, -133000)
        XCTAssertTrue(TimesheetExport.csv(all).hasSuffix(",0.00,-1330.00\r\n"))
        let missing = TimesheetReport(week: full, job: "Inventory", card: card)
        XCTAssertEqual(missing.check, .missing)
        XCTAssertNil(missing.delta)
        XCTAssertTrue(TimesheetExport.csv(missing).hasSuffix(",,\r\n"))
    }

    func testChangedWeekWithholdsOldAmountUntilConfirmed() {
        var card = Timecard.exportFixture(at: monday)
        let original = card.week(at: monday)
        card.recordGross(120012, week: original, job: nil)
        card.shifts[0].pause += 10
        let changed = card.week(at: monday)
        let old = TimesheetReport(week: changed, card: card)
        XCTAssertEqual(old.check, .stale)
        XCTAssertNil(old.delta)
        XCTAssertFalse(old.comparison.contains("1200.12"))
        XCTAssertFalse(TimesheetExport.csv(old).contains("1200.12"))
        card.recordGross(120012, week: changed, job: nil)
        let updated = TimesheetReport(week: changed, card: card)
        XCTAssertEqual(updated.actual, 120012)
        XCTAssertTrue(TimesheetExport.csv(updated).contains("1200.12"))
    }

    func testHiddenGrossDoesNotDeleteOrExposeComparison() {
        var card = Timecard.exportFixture(at: monday)
        let full = card.week(at: monday)
        card.recordGross(134001, week: full, job: nil)
        let hidden = TimesheetReport(week: full, card: card, includeGross: false)
        XCTAssertEqual(hidden.check, .hidden)
        XCTAssertNil(hidden.actual)
        XCTAssertFalse(TimesheetExport.csv(hidden).contains("1340.01"))
        XCTAssertFalse(hidden.comparison.contains("10.01"))
        let original = TimesheetReport(week: full, card: card)
        XCTAssertEqual(original.delta, 1001)
        XCTAssertTrue(original.comparison.contains("+$10.01"))
    }

    @MainActor func testSignedPreviewAndSharedFilesContainSameSelection() throws {
        var card = Timecard.exportFixture(at: monday)
        let full = card.week(at: monday)
        card.recordGross(30000, week: full, job: "Inventory")
        let report = TimesheetReport(week: full, job: "Inventory", card: card)
        let preview = try PreparedTimesheet(report: report, strokes: [[.zero, CGPoint(x: 0.5, y: 0.3)]])
        defer { preview.remove() }
        XCTAssertEqual(try Data(contentsOf: preview.files[0]), preview.pdfData)
        XCTAssertEqual(try String(contentsOf: preview.files[1], encoding: .utf8), preview.csvText)
        let document = try XCTUnwrap(PDFDocument(data: preview.pdfData))
        XCTAssertEqual(document.pageCount, 1)
        let text = try XCTUnwrap(document.string)
        XCTAssertTrue(text.contains("Inventory"))
        XCTAssertTrue(text.contains("300.00"))
        XCTAssertTrue(text.contains("22.00"))
        XCTAssertFalse(text.contains("Warehouse A"))
    }
}
