import SwiftUI

/// A single payroll difference that would produce the amount on the payslip.
/// It is a lead to check with payroll, never a finding about the employer.
struct PayReason: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let cents: Int
}

enum PayExplainer {
    // Payroll systems round lines in different ways. Anything further apart is not a match.
    static let tolerance = 100

    static func reasons(card: Timecard, period: Week, job: String?, actual: Int) -> [PayReason] {
        let selection = period.filtered(job: job)
        let expected = selection.cents
        guard !selection.rows.isEmpty, abs(actual - expected) > 0 else { return [] }
        var found: [PayReason] = []

        func gross(_ change: (inout Timecard) -> Void) -> Int {
            var copy = card
            change(&copy)
            let other = period.weeks == 2 ? copy.payPeriod(at: period.first) : copy.week(at: period.first)
            return other.filtered(job: job).cents
        }
        func consider(_ id: String, _ title: String, _ detail: String, _ cents: Int) {
            guard cents != expected, abs(cents - actual) <= tolerance else { return }
            found.append(PayReason(id: id, title: title, detail: detail, cents: cents))
        }

        if selection.overtime > 0 {
            consider("premium", "Overtime paid at the regular rate",
                     "\(Civil.duration(selection.overtime)) of overtime has no extra pay in this amount.",
                     gross { $0.rules.basis = .none })
        }
        if period.mixedRates {
            let shiftRate = card.rules.shiftRateOvertime == true
            consider("rate", shiftRate ? "Overtime at your average rate" : "Overtime at the rate of the shift",
                     "You worked at more than one rate. Payroll may use the other method.",
                     gross { $0.rules.shiftRateOvertime = shiftRate ? nil : true })
        }
        if card.rules.basis == .california {
            consider("weekly", "Only weekly overtime counted",
                     "The amount matches overtime after 40 hours a week, without the daily rule.",
                     gross { $0.rules.basis = .weekly; $0.rules.perWeek = 40; $0.rules.doubleTime = false })
        } else if card.rules.basis == .weekly {
            consider("daily", "Daily overtime counted",
                     "The amount matches the California rule: daily and weekly overtime together.",
                     gross { $0.rules.basis = .california })
        }
        if period.weeks == 2, card.rules.basis == .weekly, card.rules.separateJobs != true, job == nil {
            // Straight time plus a premium only above twice the weekly limit.
            let extra = max(0, period.paid - 2 * card.rules.threshold)
            let straight = period.rows.reduce(0) { $0 + $1.shift.rate * $1.shift.paid }
            let half = card.rules.doubleTime ? 2 : 1
            let pooled = period.paid == 0 ? 0 : straight / 60 + straight * extra * half / (120 * period.paid)
            consider("pooled", "Hours averaged over two weeks",
                     "The amount matches overtime after \(2 * card.rules.perWeek) hours in two weeks, instead of week by week.", pooled)
        }
        if selection.rows.count > 1 {
            for row in selection.rows {
                let shift = row.shift
                consider("shift-" + shift.id.uuidString, "\(Civil.label(shift.day, "EEE, MMM d")) may be missing",
                         "The amount matches your hours without \(shift.timeLabel).",
                         gross { $0.shifts.removeAll { $0.id == shift.id } })
            }
        }
        let ids = Set(selection.rows.map(\.id))
        if selection.rows.contains(where: { $0.shift.pause == 0 && $0.shift.span > 30 }) {
            consider("break", "A 30-minute break was deducted",
                     "The amount matches a break taken off each shift you logged without one.",
                     gross { card in
                         for i in card.shifts.indices where ids.contains(card.shifts[i].id)
                            && card.shifts[i].pause == 0 && card.shifts[i].span > 30 { card.shifts[i].pause = 30 }
                     })
        }
        if selection.unpaid > 0 {
            consider("paidbreak", "Your breaks were paid",
                     "The amount matches your hours with \(Civil.duration(selection.unpaid)) of breaks included.",
                     gross { card in
                         for i in card.shifts.indices where ids.contains(card.shifts[i].id) { card.shifts[i].pause = 0 }
                     })
        }
        return Array(found.sorted { abs($0.cents - actual) < abs($1.cents - actual) }.prefix(3))
    }
}

/// The count is free and real. Pro opens the explanations.
struct PayReasonList: View {
    let reasons: [PayReason]
    let isSample: Bool
    @EnvironmentObject private var store: ProAccess
    @State private var paywall = false

    var body: some View {
        if reasons.isEmpty {
            Text("No single cause explains this difference. Compare each date and rate with your payslip.")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if isSample || store.rights.unlocked {
            ForEach(reasons) { reason in
                VStack(alignment: .leading, spacing: 4) {
                    Label(reason.title, systemImage: "lightbulb.fill")
                        .font(.subheadline.bold()).foregroundStyle(Color.evergreen)
                    Text(reason.detail).font(.footnote)
                    Text("Would pay \(Civil.money(reason.cents))")
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }.padding(.vertical, 2).accessibilityElement(children: .combine)
            }
            Text("Possible causes from your own log. Ask payroll which rule they used.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Button { paywall = true } label: {
                Label(reasons.count == 1 ? "1 possible reason found · Pro" : "\(reasons.count) possible reasons found · Pro",
                      systemImage: "lightbulb.fill").font(.subheadline.bold())
            }.sheet(isPresented: $paywall) { ProPaywall(pitch: ProCatalog.gap(reasons.count)) }
        }
    }
}
