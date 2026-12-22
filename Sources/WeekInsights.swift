import SwiftUI

extension Rules {
    /// A suggestion is surfaced during timer review and never silently deducted.
    func suggestedBreak(review: TimerReview?, timer: Running?) -> Int? {
        guard let review, let timer, timer.id == review.shift.id,
              let hours = breakAfterHours, (1...23).contains(hours),
              let minutes = suggestedMinutes, (1...120).contains(minutes),
              !review.requiresCorrection, review.shift.pause == 0,
              timer.rest == 0, review.shift.span >= hours * 60,
              review.shift.span > minutes else { return nil }
        return minutes
    }
}

extension Timecard {
    func estimate(_ shift: Shift) -> Earning? {
        guard shift.problem(in: shifts) == nil else { return nil }
        var edited = self
        edited.shifts.removeAll { $0.id == shift.id }
        edited.shifts.append(shift)
        return edited.week(at: shift.day).rows.first { $0.id == shift.id }
    }

    func liveEstimate(at now: Date, zone: TimeZone = .current) -> Earning? {
        guard let timer else { return nil }
        let review = timer.draft(at: now, zone: zone)
        guard !review.requiresCorrection, timer.elapsed(at: now) >= 60 else { return nil }
        return estimate(review.shift)
    }
}

struct PayRulePreview: View {
    let initial: Week
    let projected: Week
    var body: some View {
        if !projected.rows.isEmpty || !initial.rows.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(projected.title).font(.caption).foregroundStyle(.secondary)
                LabeledContent("Weekly gross", value: Civil.money(projected.cents))
                    .font(.subheadline.bold())
                if initial.first == projected.first && initial.cents != projected.cents {
                    let change = projected.cents - initial.cents
                    Text((change < 0 ? "Decrease of " : "Increase of ") + Civil.money(abs(change)))
                        .font(.caption.weight(.medium)).foregroundStyle(Color.evergreen)
                }
            }
        }
    }
}

struct GrossCheckLine: View {
    let card: Timecard
    let week: Week

    private var status: (String, String, Color) {
        guard let receipt = card.receipt(week: week, job: nil) else {
            return ("Compare your payslip", week.weeks == 2 ? "Enter gross for \(week.title)." : "Enter gross pay for this week or a single job.", .evergreen)
        }
        if receipt.isStale(week: week, job: nil) {
            return ("Review your payslip", "The week changed since your last check.", .brown)
        }
        let delta = receipt.cents - week.cents
        let title = delta == 0 ? "Gross pay matches" : Civil.money(abs(delta)) + (delta < 0 ? " below estimate" : " above estimate")
        return (title, Civil.money(receipt.cents) + " entered · " + (delta == 0 ? "All jobs" : "See possible reasons"), delta == 0 ? .evergreen : .brown)
    }

    var body: some View {
        let item = status
        HStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.title3.bold()).foregroundStyle(item.2)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.0).font(.subheadline.bold()).foregroundStyle(item.2)
                Text(item.1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.multilineTextAlignment(.leading).padding(15)
        .background(.white, in: RoundedRectangle(cornerRadius: 17))
    }
}

struct DayColumn: View {
    let date: Date
    let rows: [Earning]
    let onDay: (Date) -> Void
    var body: some View {
        let minutes = rows.reduce(0) { $0 + $1.shift.paid }
        let ot = rows.reduce(0) { $0 + $1.overtime }
        let height = min(54, max(3, CGFloat(minutes) / 720 * 54))
        let overtime = min(height, max(ot > 0 ? 2 : 0, height * CGFloat(ot) / CGFloat(max(minutes, 1))))
        Button { onDay(date) } label: {
            VStack(spacing: 5) {
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    if ot > 0 { Color.orange.frame(height: overtime) }
                    if ot < minutes || minutes == 0 {
                        (minutes > 0 ? Color.grass : Color.white.opacity(0.25)).frame(height: height - overtime)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 4))
                Text(Civil.label(date, "EEE")).font(.caption2)
                Text(Civil.label(date, "d")).font(.caption.bold())
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityLabel("\(Civil.label(date, "EEEE MMM d")), \(Civil.duration(minutes)), \(Civil.duration(ot)) overtime")
        .accessibilityHint("Add a shift on this date.")
    }
}
