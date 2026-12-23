import SwiftUI
import UIKit

/// The file renderer receives only the chosen rows and a receipt checked against
/// the original whole week. It cannot accidentally include other jobs' figures.
struct TimesheetReport {
    enum Check: Equatable {
        case missing, stale, hidden, current(Int)

        var status: String {
            switch self {
            case .missing: return "No gross amount entered for this selection."
            case .stale: return "Hours or pay changed. Confirm the gross amount before comparing."
            case .hidden: return "Gross comparison omitted."
            case .current: return "Gross compared"
            }
        }
    }

    let week: Week
    let scope: String
    let check: Check

    init(week fullWeek: Week, job: String? = nil, card: Timecard? = nil, includeGross: Bool = true) {
        week = fullWeek.filtered(job: job)
        if let job {
            scope = job.isEmpty ? "Unassigned shifts" : "Job · \(week.jobs.first ?? job)"
        } else {
            scope = "All jobs"
        }
        if !includeGross {
            check = .hidden
        } else if let receipt = card?.receipt(week: fullWeek, job: job) {
            check = receipt.isStale(week: fullWeek, job: job) ? .stale : .current(receipt.cents)
        } else {
            check = .missing
        }
    }

    var actual: Int? {
        guard case let .current(cents) = check else { return nil }
        return cents
    }
    var delta: Int? { actual.map { $0 - week.cents } }
    static func signed(_ cents: Int) -> String {
        (cents < 0 ? "−" : cents > 0 ? "+" : "") + Civil.money(abs(cents))
    }
    var comparison: String {
        guard let actual, let delta else { return check.status }
        return "Gross entered   \(Civil.money(actual))      /      Entered minus estimate   \(Self.signed(delta))"
    }
}

enum TimesheetExport {
    static func cell(_ text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = clean.first.map { "=+-@".contains($0) } == true ? "'" : ""
        return "\"" + prefix + clean.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func csv(_ week: Week) -> String { csv(TimesheetReport(week: week)) }

    static func csv(_ report: TimesheetReport) -> String {
        let week = report.week
        guard !week.isSample else { return "" }
        var lines = ["Worker,Job,Start date,Clock in,End date,Clock out,Unpaid min,Paid min,Regular min,OT min,Double time min,Rate USD,Est gross USD,Selection,Overtime rule,Week starting,Pay check,Gross entered USD,Entered minus estimate USD"]
        for row in week.rows {
            let s = row.shift
            let end = Civil.day(s.day, plus: s.overnight ? 1 : 0)
            let values = [cell(week.rules.worker), cell(s.job), Civil.label(s.day, "yyyy-MM-dd"),
                          Civil.time(s.start), Civil.label(end, "yyyy-MM-dd"), Civil.time(s.end),
                          String(s.pause), String(s.paid), String(row.regular), String(row.overtime), String(row.double),
                          Civil.decimal(s.rate), Civil.decimal(row.cents)]
            lines.append(values.joined(separator: ",") + ",,,,,,")
        }
        // Include pay figures once, in the total row. Zero is an entered value.
        let actual = report.actual.map { Civil.decimal($0) } ?? ""
        let delta = report.delta.map { ($0 < 0 ? "-" : "") + Civil.decimal(abs($0)) } ?? ""
        let totals = ["TOTAL", "", "", "", "", "", String(week.unpaid), String(week.paid),
                      String(week.regular), String(week.overtime), String(week.double), "", Civil.decimal(week.cents),
                      cell(report.scope), cell(week.rules.description), Civil.label(week.first, "yyyy-MM-dd"),
                      cell(report.check.status), actual, delta]
        lines.append(totals.joined(separator: ","))
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    @MainActor static func pdf(_ week: Week, strokes: [[CGPoint]]) -> Data {
        pdf(TimesheetReport(week: week), strokes: strokes)
    }

    @MainActor static func pdf(_ report: TimesheetReport, strokes: [[CGPoint]]) -> Data {
        let week = report.week
        guard !week.isSample else { return Data() }
        let paper = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ink = UIColor(red: 0.06, green: 0.17, blue: 0.21, alpha: 1)
        let muted = UIColor(white: 0.34, alpha: 1)
        let fog = UIColor(red: 0.93, green: 0.96, blue: 0.95, alpha: 1)
        let lime = UIColor(red: 0.79, green: 0.98, blue: 0.44, alpha: 1)
        let pages = max(1, (week.rows.count + 12) / 13)
        return UIGraphicsPDFRenderer(bounds: paper).pdfData { context in
            func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
                      _ bold: Bool = false, _ color: UIColor = .black, right: Bool = false) {
                let p = NSMutableParagraphStyle()
                p.lineBreakMode = .byTruncatingTail
                p.alignment = right ? .right : .left
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                    .foregroundColor: color, .paragraphStyle: p
                ]
                (value as NSString).draw(in: CGRect(x: x, y: y, width: width, height: size + 5), withAttributes: attrs)
            }
            func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor) {
                color.setFill()
                UIRectFill(CGRect(x: x, y: y, width: w, height: h))
            }
            for page in 0..<pages {
                context.beginPage()
                bar(0, 0, 612, 92, ink)
                text("CLOCKMARK    /    " + (week.weeks == 2 ? "TWO-WEEK TIMESHEET" : "WEEKLY TIMESHEET"), 34, 19, 370, 10, true, lime)
                text(week.title, 34, 43, 540, 22, true, .white)
                text("PAGE  \(page + 1) / \(pages)", 433, 19, 145, 10, true, .white, right: true)
                text(week.rules.worker.isEmpty ? "Personal record" : week.rules.worker, 34, 103, 544, 12, true)
                text(report.scope, 34, 124, 322, 10, true, ink)
                text(week.rules.description, 360, 124, 218, 9, true, muted, right: true)
                bar(34, 146, 544, 72, fog)
                let stats = [("PAID", Civil.duration(week.paid)), ("REGULAR", Civil.duration(week.regular)),
                             ("OVERTIME", Civil.duration(week.overtime)), ("EST. GROSS", Civil.money(week.cents))]
                for (i, stat) in stats.enumerated() {
                    let x = 46 + CGFloat(i) * 133
                    text(stat.0, x, 153, 132, 9, true, muted)
                    text(stat.1, x, 168, 132, 15, true)
                }
                text(report.comparison, 46, 194, 518, 10, true, ink)
                let xs: [CGFloat] = [34, 104, 208, 325, 361, 418, 465, 517]
                let widths: [CGFloat] = [68, 101, 115, 34, 54, 44, 49, 61]
                func fields(_ fields: [String], at y: CGFloat, header: Bool) {
                    for (i, item) in fields.enumerated() {
                        text(item, xs[i], y, widths[i], header ? 8 : 9, header || i == 7,
                             header ? muted : ink, right: i >= 3)
                    }
                }
                fields(["DATE", "JOB", "IN / OUT", "BREAK", "PAID", "OT", "RATE/H", "GROSS"], at: 231, header: true)
                for (i, row) in week.rows.dropFirst(page * 13).prefix(13).enumerated() {
                    let s = row.shift
                    let y = 248 + CGFloat(i) * 26
                    bar(34, y, 544, 0.6, .lightGray)
                    fields([Civil.label(s.day, "EEE MMM d"), s.job.isEmpty ? "Unassigned" : s.job, s.timeLabel,
                            "\(s.pause)m", Civil.duration(s.paid), Civil.duration(row.overtime),
                            Civil.money(s.rate), Civil.money(row.cents)], at: y + 7, header: false)
                }
                bar(34, 592, 544, 1, ink)
                text("Totals cover the selection across all pages. +1 means next day. Shifts belong to their start date.", 34, 603, 544, 10, false, muted)
                text("USD before deductions. Hours use entered clock times less unpaid breaks. Filtering retains assigned overtime.", 34, 619, 544, 10, false, muted)
                if page == pages - 1 {
                    let graph = context.cgContext
                    graph.setStrokeColor(ink.cgColor)
                    graph.setLineWidth(1.6)
                    graph.setLineCap(.round)
                    for stroke in strokes {
                        for (idx, point) in stroke.enumerated() {
                            let pos = CGPoint(x: 35 + point.x * 218, y: 644 + point.y * 69)
                            if idx == 0 { graph.move(to: pos) } else { graph.addLine(to: pos) }
                        }
                        graph.strokePath()
                    }
                    for (x, label) in [(CGFloat(34), "Worker signature"), (CGFloat(331), "Supervisor / date")] {
                        bar(x, 724, 247, 0.7, muted)
                        text(label, x, 731, 247, 10, false, muted)
                    }
                }
                text("ClockMark     ·     \(week.rows.count) shifts     ·     \(week.unpaid) min unpaid", 34, 764, 544, 9, true, muted)
            }
        }
    }
}

/// Only the temporary directory allocated for this export belongs to this instance.
final class PreparedTimesheet: Identifiable {
    let id = UUID()
    private let folder: URL
    let files: [URL]
    let pdfData: Data
    let csvText: String

    @MainActor convenience init(week: Week, strokes: [[CGPoint]]) throws {
        try self.init(report: TimesheetReport(week: week), strokes: strokes)
    }

    @MainActor init(report: TimesheetReport, strokes: [[CGPoint]]) throws {
        guard !report.week.isSample else { throw CocoaError(.fileWriteNoPermission) }
        let temp = FileManager.default.temporaryDirectory
        let directory = temp.appendingPathComponent("ClockMark-" + UUID().uuidString, isDirectory: true)
        let base = directory.appendingPathComponent("ClockMark-" + Civil.label(report.week.first, "yyyy-MM-dd"))
        let pdf = base.appendingPathExtension("pdf")
        let csv = base.appendingPathExtension("csv")
        folder = directory
        files = [pdf, csv]
        pdfData = TimesheetExport.pdf(report, strokes: strokes)
        csvText = TimesheetExport.csv(report)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        do {
            try pdfData.write(to: pdf, options: [.atomic, .completeFileProtection])
            try Data(csvText.utf8).write(to: csv, options: [.atomic, .completeFileProtection])
        } catch {
            remove()
            throw error
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    deinit { remove() }
}
