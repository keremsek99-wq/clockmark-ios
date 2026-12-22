import XCTest
@testable import ClockMark

final class PayAuditTests: XCTestCase {
    private let monday = Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!

    func testSamplePreservesOvertimeWhenFiltered() {
        let week = Timecard.example(at: monday).week(at: monday)
        let stock = week.filtered(job: " inventory ")
        let depot = week.filtered(job: "Warehouse A")
        XCTAssertEqual(week.jobs, ["Warehouse A", "Inventory"])
        XCTAssertEqual(stock.rows.count, 1)
        XCTAssertEqual(stock.regular, 240)
        XCTAssertEqual(stock.overtime, 300)
        XCTAssertEqual(stock.cents, 32_200)
        XCTAssertEqual(depot.cents, 100_800)
        XCTAssertEqual(stock.cents + depot.cents, week.cents)
        XCTAssertEqual(stock.unpaid + depot.unpaid, week.unpaid)
        XCTAssertEqual(week.filtered(job: nil).rows.map(\.id), week.rows.map(\.id))
        XCTAssertEqual(week.filtered(job: "Missing").cents, 0)
    }

    func testSeparateJobsResetWeeklyThresholdPerJob() {
        var card = Timecard.example(at: monday)
        card.rules.separateJobs = true
        let week = card.week(at: monday)
        XCTAssertEqual(week.overtime, 0)
        XCTAssertEqual(week.paid, 2700)
        XCTAssertEqual(week.cents, 126_000)
        XCTAssertEqual(week.filtered(job: "Inventory").cents, 25_200)
        XCTAssertTrue(week.rules.description.contains("per job"))
        card.rules.basis = .none
        XCTAssertEqual(card.rules.description, "No overtime")
    }

    func testInterleavedJobsCarryMinutesUntilNextDay() {
        var card = Timecard()
        card.rules.basis = .daily
        card.rules.separateJobs = true
        card.rules.doubleTime = true
        card.shifts = [
            Shift(day: monday, start: 810, end: 990, pause: 0, rate: 3000, job: "  SHOP\t  A "),
            Shift(day: monday, start: 0, end: 360, pause: 0, rate: 1200, job: " Shop A "),
            Shift(day: monday, start: 360, end: 810, pause: 0, rate: 1000, job: "B"),
            Shift(day: Civil.day(monday, plus: 1), start: 0, end: 120, pause: 0, rate: 1000, job: "B"),
            Shift(day: Civil.day(monday, plus: 1), start: 120, end: 240, pause: 0, rate: 1000, job: "Shop A")
        ]
        let week = card.week(at: monday)
        XCTAssertEqual(week.jobs, ["Shop A", "B"])
        XCTAssertEqual(week.rows.map(\.overtime), [0, 0, 60, 0, 0])
        XCTAssertEqual(week.rows[2].cents, 10_655) // $90 plus one hour at the job's $16.55 average
        XCTAssertEqual(week.filtered(job: " sHop   a").paid, 660)
        XCTAssertEqual(week.filtered(job: "B").overtime, 0)
    }

    func testBlankGroupSeparateFromAllAndNamedDefault() {
        var card = Timecard.example(at: monday)
        card.shifts[0].job = "   "
        card.shifts[1].job = ""
        card.shifts[2].job = "Default job"
        let week = card.week(at: monday)
        XCTAssertEqual(week.jobs, ["", "Default job", "Warehouse A", "Inventory"])
        XCTAssertEqual(week.filtered(job: "").rows.count, 2)
        XCTAssertEqual(week.filtered(job: nil).rows.count, 5)
        card.recordGross(120_000, week: week, job: nil)
        card.recordGross(0, week: week, job: " ")
        card.recordGross(1000, week: week, job: "Default job")
        XCTAssertEqual(card.receipt(week: week, job: nil)?.cents, 120_000)
        XCTAssertEqual(card.receipt(week: week, job: "")?.cents, 0)
        XCTAssertEqual(card.receipt(week: week, job: "default job")?.cents, 1000)
    }

    func testReconfirmingReplacesOnlyTheSelectedWeekAndJob() throws {
        var card = Timecard.example(at: monday)
        let first = card.week(at: monday)
        let next = card.week(at: Civil.day(monday, plus: 7))
        card.recordGross(29_000, week: first, job: "Inventory")
        card.recordGross(20_000, week: next, job: "Inventory")
        card.recordGross(133_000, week: first, job: nil)
        card.rules.separateJobs = true
        let changed = card.week(at: monday)
        let old = try XCTUnwrap(card.receipt(week: changed, job: "inventory"))
        XCTAssertEqual(old.expectedCents, 32_200)
        XCTAssertTrue(old.isStale(week: changed, job: "Inventory"))
        card.recordGross(29_000, week: changed, job: "INVENTORY ")
        let updated = try XCTUnwrap(card.receipt(week: changed, job: "Inventory"))
        XCTAssertEqual(card.receipts?.count, 3)
        XCTAssertEqual(updated.expectedCents, 25_200)
        XCTAssertFalse(updated.isStale(week: changed, job: " INVENTORY"))
        card.recordGross(nil, week: changed, job: "Inventory")
        XCTAssertNil(card.receipt(week: first, job: "Inventory"))
        XCTAssertEqual(card.receipt(week: next, job: "Inventory")?.cents, 20_000)
        XCTAssertEqual(card.receipt(week: first, job: nil)?.cents, 133_000)
    }

    func testSameGrossWithDifferentTimeRequiresReview() throws {
        var card = Timecard(shifts: [Shift(day: monday, start: 0, end: 480, pause: 0, rate: 1000)])
        let original = card.week(at: monday)
        card.recordGross(8000, week: original, job: nil)
        let receipt = try XCTUnwrap(card.receipt(week: original, job: nil))
        card.shifts[0].end = 240
        card.shifts[0].rate = 2000
        let revised = card.week(at: monday)
        XCTAssertEqual(revised.cents, original.cents)
        XCTAssertTrue(receipt.isStale(week: revised, job: nil))
    }

    func testReceiptTracksOnlyAffectedJobs() throws {
        var card = Timecard.example(at: monday)
        let original = card.week(at: monday)
        card.recordGross(100_800, week: original, job: "Warehouse A")
        card.recordGross(32_200, week: original, job: "Inventory")
        card.shifts[4].rate = 3000
        let revised = card.week(at: monday)
        let depot = try XCTUnwrap(card.receipt(week: revised, job: "Warehouse A"))
        let stock = try XCTUnwrap(card.receipt(week: revised, job: "Inventory"))
        XCTAssertFalse(depot.isStale(week: revised, job: "Warehouse A"))
        XCTAssertTrue(stock.isStale(week: revised, job: "Inventory"))
        card.rules.sunday = true
        XCTAssertNil(card.receipt(week: card.week(at: monday), job: "Inventory"))
    }

    func testLegacyCardDecodesAndAuditRoundTrips() throws {
        let old = """
        {"rules":{"worker":"Worker","rate":2400,"sunday":false,"basis":"Weekly",
        "perWeek":40,"perDay":8,"doubleTime":false},"shifts":[],"jobs":[]}
        """
        var card = try JSONDecoder().decode(Timecard.self, from: Data(old.utf8))
        XCTAssertNil(card.rules.separateJobs)
        XCTAssertNil(card.receipts)
        card.shifts = Timecard.example(at: monday).shifts
        XCTAssertEqual(card.week(at: monday).cents, 133_000)
        card.rules.separateJobs = true
        let week = card.week(at: monday)
        card.recordGross(126_000, week: week, job: nil)
        card.recordGross(25_200, week: week, job: "Inventory")
        let blob = try JSONEncoder().encode(card)
        let loaded = try JSONDecoder().decode(Timecard.self, from: blob)
        XCTAssertEqual(loaded.rules.separateJobs, true)
        XCTAssertEqual(loaded.receipts, card.receipts)
        XCTAssertEqual(loaded.receipt(week: loaded.week(at: monday), job: "Inventory")?.cents, 25_200)
    }

    func testGrossParsingAndLargeCents() {
        XCTAssertEqual(Civil.gross("0"), 0)
        XCTAssertEqual(Civil.gross(" 0,01 "), 1)
        XCTAssertEqual(Civil.gross("12345.5"), 1_234_550)
        XCTAssertEqual(Civil.gross("999999999.99"), 99_999_999_999)
        XCTAssertEqual(Civil.decimal(99_999_999_999), "999999999.99")
        XCTAssertEqual(Civil.decimal(400_000_000_001), "4000000000.01")
        XCTAssertEqual(Civil.decimal(-5), "-0.05")
        for bad in ["", "   ", "-1", "+2", ".2", "1e6", "123.456", "1,000.00", "1000000000", "2..3"] {
            XCTAssertNil(Civil.gross(bad), bad)
        }
        XCTAssertNil(Civil.rate("0"))
        XCTAssertNil(Civil.rate("10000"))
    }

    func testOutOfRangeInputCannotOverwriteReceipt() {
        var card = Timecard.example(at: monday)
        let week = card.week(at: monday)
        card.recordGross(100, week: week, job: nil)
        card.recordGross(-1, week: week, job: nil)
        card.recordGross(Int.max, week: week, job: nil)
        XCTAssertEqual(card.receipt(week: week, job: nil)?.cents, 100)
        card.recordGross(nil, week: week, job: nil)
        XCTAssertNil(card.receipts)
    }
}
