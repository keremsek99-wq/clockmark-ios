import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

enum TrendSpan: Int, CaseIterable {
    case four = 4, eight = 8, twelve = 12
}

/// Week boundaries, stored rates, line rounding and overtime come from the same
/// computation used by the weekly report. Never reprice a filtered job.
struct PayTrends {
    let reports: [TimesheetReport]
    let jobs: [String]
    let job: String?

    init(card: Timecard, anchor: Date, span: TrendSpan, job: String? = nil) {
        let last = Civil.start(anchor, sunday: card.rules.sunday)
        let weeks = (0..<span.rawValue).reversed().map { offset in
            card.week(at: Civil.day(last, plus: -7 * offset))
        }
        var seen = Set<String>()
        var choices = weeks.flatMap(\.jobs).filter { seen.insert(Job.key($0)).inserted }
        // Retain a user-selected filter when switching to a shorter period
        // without shifts for that job. Do not silently widen the export.
        if let job {
            if let i = choices.firstIndex(where: { Job.key($0) == Job.key(job) }) {
                choices[i] = job
            } else {
                choices.append(job)
            }
        }
        jobs = choices
        self.job = job
        reports = weeks.map { TimesheetReport(week: $0, job: job, card: card) }
    }

    var active: [TimesheetReport] { reports.filter { !$0.week.rows.isEmpty } }
    var paid: Int { active.reduce(0) { $0 + $1.week.paid } }
    var overtime: Int { active.reduce(0) { $0 + $1.week.overtime } }
    var cents: Int { active.reduce(0) { $0 + $1.week.cents } }
    var shifts: Int { active.reduce(0) { $0 + $1.week.rows.count } }
    var checked: [Int] { active.compactMap(\.delta) }
    var netDifference: Int? { checked.isEmpty ? nil : checked.reduce(0, +) }

    /// One line per calendar week. A missing log has no dollar value. Names,
    /// individual shift times and signatures never enter this export.
    func csv(includeChecks: Bool = false) -> String {
        guard !reports.contains(where: { $0.week.isSample }) else { return "" }
        var header = ["Source", "Scope", "Week starting", "Shifts", "Paid min", "OT min", "Est gross USD", "Overtime rule"]
        if includeChecks { header += ["Confirmed gross USD", "Entered minus estimate USD"] }
        var lines = [header.joined(separator: ",")]
        for report in reports {
            let week = report.week
            let logged = !week.rows.isEmpty
            var fields = ["My hours", job == nil ? "All jobs" : "Single job",
                          Civil.label(week.first, "yyyy-MM-dd"), String(week.rows.count)]
            fields += [logged ? String(week.paid) : "", logged ? String(week.overtime) : "",
                       logged ? Civil.decimal(week.cents) : "", TimesheetExport.cell(week.rules.description)]
            if includeChecks {
                fields += [logged ? report.actual.map(Civil.decimal) ?? "" : "",
                           logged ? report.delta.map(Civil.decimal) ?? "" : ""]
            }
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

private struct TrendsFile: Transferable {
    let csv: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { (file: TrendsFile) in
            Data(file.csv.utf8)
        }
        .suggestedFileName("ClockMark-Pay-Trends.csv")
    }
}

struct PayTrendsSheet: View {
    let card: Timecard
    let anchor: Date
    let exitSample: () -> Void
    let openWeek: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var span: TrendSpan
    @State private var job: String?
    @State private var includeChecks = false

    init(card: Timecard, anchor: Date, exitSample: @escaping () -> Void, openWeek: @escaping (Date) -> Void) {
        self.card = card
        self.anchor = anchor
        self.exitSample = exitSample
        self.openWeek = openWeek
        let count = card.loggedWeeks(endingAt: anchor, count: 12)
        let span = TrendSpan.allCases.first { card.loggedWeeks(endingAt: anchor, count: $0.rawValue) == count }
        _span = State(initialValue: span ?? .twelve)
    }

    var body: some View {
        let trend = PayTrends(card: card, anchor: anchor, span: span, job: job)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Period", selection: $span) {
                        ForEach(TrendSpan.allCases, id: \.rawValue) { option in
                            Text("\(option.rawValue) weeks").tag(option)
                        }
                    }.pickerStyle(.segmented)
                    Picker("Scope", selection: $job) {
                        Text("All jobs").tag(nil as String?)
                        ForEach(trend.jobs, id: \.self) { name in
                            Text(name.isEmpty ? "Unassigned shifts" : "Job · \(name)").tag(Optional(name))
                        }
                    }.pickerStyle(.menu)
                    totals(trend)
                    if trend.active.isEmpty {
                        Text("No logged shifts in this period. Choose a longer period or open a week to add hours.")
                            .foregroundStyle(.secondary)
                    }
                    weeklyBars(trend)
                    Text(card.rules.description + " · Current rules applied to saved shifts at their recorded rates. Live timers are excluded. Overnight shifts belong to their start date.")
                        .font(.caption).foregroundStyle(.secondary)
                    if card.isSample {
                        Text("You can share a CSV after logging your own hours.").font(.subheadline)
                        Button("Exit sample and log my hours", action: exitSample)
                            .buttonStyle(.borderedProminent)
                    } else if !trend.active.isEmpty {
                        sharing(trend)
                    }
                }
                .padding(18)
            }
            .background(Color.mist.ignoresSafeArea())
            .navigationTitle(card.isSample ? "Sample pay trends" : "Pay trends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: span) { _, _ in includeChecks = false }
            .onChange(of: job) { _, _ in includeChecks = false }
        }
    }

    private func totals(_ trend: PayTrends) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let start = trend.reports.first?.week.first, let end = trend.reports.last?.week.first {
                Text(Civil.label(start, "MMM d, yyyy") + " – " + Civil.label(Civil.day(end, plus: 6), "MMM d, yyyy"))
                    .font(.caption.bold())
            }
            Text(trend.active.isEmpty ? "—" : Civil.money(trend.cents))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(Color.grass).minimumScaleFactor(0.6).lineLimit(1)
            Text("Estimated gross · \(trend.active.count) of \(trend.reports.count) weeks logged")
                .font(.subheadline)
            Divider().overlay(Color.white.opacity(0.4))
            LabeledContent("Shifts", value: String(trend.shifts))
            LabeledContent("Paid time", value: Civil.duration(trend.paid))
            LabeledContent("Overtime", value: Civil.duration(trend.overtime))
            if let difference = trend.netDifference {
                Divider().overlay(Color.white.opacity(0.4))
                LabeledContent("Payslips minus estimates", value: TimesheetReport.signed(difference))
                Text("Weeks compared · \(trend.checked.count) / \(trend.active.count) logged. Open a week to check or update its payslip.")
                    .font(.caption)
            }
        }
        .font(.subheadline.monospacedDigit()).padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white).background(Color.deck, in: RoundedRectangle(cornerRadius: 20))
    }

    private func weeklyBars(_ trend: PayTrends) -> some View {
        let maximum = trend.reports.map(\.week.cents).max() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text("Gross by week").font(.headline)
            Text("Tap a week to open its full log. A dash means no shifts were logged.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(trend.reports.reversed(), id: \.week.first) { report in
                let week = report.week
                Button { openWeek(week.first) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(Civil.label(week.first, "MMM d, yyyy"))
                            Spacer()
                            Text(week.rows.isEmpty ? "—" : Civil.money(week.cents))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.62)
                            Image(systemName: "chevron.right").font(.caption2)
                        }.font(.subheadline.bold())
                        if !week.rows.isEmpty {
                            ProgressView(value: Double(week.cents), total: Double(max(1, maximum)))
                                .tint(Color.evergreen).accessibilityHidden(true)
                            Text(Civil.duration(week.paid) + " paid · " + Civil.duration(week.overtime) + " OT")
                                .font(.caption).foregroundStyle(.secondary)
                            if let delta = report.delta {
                                Text("Payslip difference " + TimesheetReport.signed(delta))
                                    .font(.caption.bold()).foregroundStyle(delta < 0 ? Color.brown : Color.evergreen)
                            } else if report.check == .stale {
                                Text("Recheck payslip").font(.caption.bold()).foregroundStyle(Color.brown)
                            }
                        }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if week.first != trend.reports.first?.week.first { Divider() }
            }
        }
        .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 18))
    }

    private func sharing(_ trend: PayTrends) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if trend.netDifference != nil {
                Toggle("Include confirmed payslips", isOn: $includeChecks)
                    .font(.subheadline)
            }
            Text("The CSV includes weekly hours and estimated pay. Worker names, job names and shift times stay private.")
                .font(.caption).foregroundStyle(.secondary)
            ShareLink(item: TrendsFile(csv: trend.csv(includeChecks: includeChecks)),
                      preview: SharePreview("ClockMark pay trends")) {
                Label("Share weekly totals · CSV", systemImage: "square.and.arrow.up")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }.buttonStyle(.borderedProminent)
        }
    }
}
