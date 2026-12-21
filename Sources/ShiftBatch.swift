import Foundation

/// A dry run against the full ledger, including shifts that cross either week boundary.
struct ShiftBatch {
    struct Line: Identifiable {
        let id: Int
        let shift: Shift
        let issue: String?
    }

    let lines: [Line]
    let result: Timecard
    let week: Week

    var ready: Int { lines.filter { $0.issue == nil }.count }
    var skipped: Int { lines.count - ready }
    var paid: Int { lines.reduce(0) { $0 + ($1.issue == nil ? $1.shift.paid : 0) } }

    static func weekdays(from first: Date) -> Set<Int> {
        Set((0..<7).filter { index in
            let day = Civil.day(first, plus: index)
            return (2...6).contains(Civil.calendar.component(.weekday, from: day))
        })
    }

    /// Passing nil as the template repeats the previous week's saved shifts.
    init(card: Timecard, anchor: Date, template: Shift?, days: Set<Int>,
         now: Date = Date(), zone: TimeZone = .current) {
        let first = Civil.start(anchor, sunday: card.rules.sunday)
        let previous = Civil.day(first, plus: -7)
        var proposed: [Shift] = []
        if let template {
            for index in 0..<7 where days.contains(index) {
                var copy = template
                copy.id = UUID()
                copy.day = Civil.day(first, plus: index)
                copy.job = copy.job.trimmingCharacters(in: .whitespacesAndNewlines)
                proposed.append(copy)
            }
        } else {
            let source = card.week(at: previous)
            let selected = Set((0..<7).filter { days.contains($0) }.map { Civil.day(previous, plus: $0) })
            for row in source.rows where selected.contains(Civil.day(row.shift.day)) {
                var copy = row.shift
                copy.id = UUID()
                copy.day = Civil.day(copy.day, plus: 7)
                proposed.append(copy)
            }
        }

        let timer = card.timer.map { Self.occupied(by: $0, at: now, zone: zone) }
        var next = card
        var preview: [Line] = []
        for (index, shift) in proposed.enumerated() {
            var issue = shift.problem(in: next.shifts)
            if issue == nil, let timer, shift.startDate < timer.upperBound, shift.endDate > timer.lowerBound {
                issue = "Overlaps the active timer."
            }
            if issue == nil { next.shifts.append(shift) }
            preview.append(Line(id: index, shift: shift, issue: issue))
        }
        lines = preview
        result = next
        // An inserted shift may push other jobs into overtime. Recalculate the entire week.
        week = next.week(at: first)
    }

    /// Count unpaid pauses as occupied time. Use civil dates across midnight, even
    /// when a timer has been left running for several days or the clock changed.
    static func occupied(by timer: Running, at now: Date, zone: TimeZone) -> Range<Date> {
        let start = timer.draft(at: now, zone: zone).shift.startDate
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let parts = local.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let wallEnd = Civil.calendar.date(from: parts) ?? start
        let elapsedEnd = start.addingTimeInterval(now.timeIntervalSince(timer.started))
        return start..<max(start.addingTimeInterval(60), wallEnd, elapsedEnd)
    }
}
