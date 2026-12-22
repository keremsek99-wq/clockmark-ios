import Foundation

extension Job {
    // Shift labels survive profile edits and deletion, so grouping uses the saved name.
    static func key(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }
}

extension Week {
    var jobs: [String] {
        var seen = Set<String>()
        return rows.compactMap { row in
            let name = row.shift.job.trimmingCharacters(in: .whitespacesAndNewlines)
            return seen.insert(Job.key(name)).inserted ? name : nil
        }
    }

    /// Filter the priced rows. Repricing the selected job would change its share
    /// of overtime when the threshold is shared across the week.
    func filtered(job: String?) -> Week {
        guard let job else { return self }
        let key = Job.key(job)
        return Week(first: first, rules: rules, rows: rows.filter { Job.key($0.shift.job) == key },
                    isSample: isSample, weeks: weeks)
    }
}

struct PayReceipt: Codable, Equatable {
    static let range = 0...99_999_999_999
    let first: Date
    let job: String? // nil is all jobs. An empty string is the unassigned group.
    let cents: Int
    let expectedCents: Int
    let expectedMinutes: Int
    let expectedOvertime: Int
    let expectedBreaks: Int
    private let shiftIDs: [UUID]?
    private let weeks: Int? // nil for the one-week payslips saved before 0.8

    fileprivate init(cents: Int, week: Week, job: String?) {
        let billed = week.filtered(job: job)
        self.first = Civil.day(week.first)
        self.job = job.map(Job.key)
        self.cents = cents
        expectedCents = billed.cents
        expectedMinutes = billed.paid
        expectedOvertime = billed.overtime
        expectedBreaks = billed.unpaid
        shiftIDs = billed.rows.map { $0.id }
        weeks = week.weeks == 1 ? nil : week.weeks
    }

    fileprivate func matches(first: Date, job: String?, weeks: Int) -> Bool {
        self.first == first && self.job == job && (self.weeks ?? 1) == weeks
    }

    func isStale(week: Week, job: String?) -> Bool {
        self != PayReceipt(cents: cents, week: week, job: job)
    }
}

extension Timecard {
    func receipt(week: Week, job: String?) -> PayReceipt? {
        let first = Civil.day(week.first)
        let key = job.map(Job.key)
        return receipts?.first { $0.matches(first: first, job: key, weeks: week.weeks) }
    }

    /// Re-entering a gross amount explicitly confirms the current estimate.
    /// Only nil clears a receipt. A payslip showing zero is still a valid record.
    mutating func recordGross(_ cents: Int?, week: Week, job: String?) {
        if let cents, !PayReceipt.range.contains(cents) { return }
        let first = Civil.day(week.first)
        let key = job.map(Job.key)
        var list = receipts ?? []
        list.removeAll { $0.matches(first: first, job: key, weeks: week.weeks) }
        if let cents { list.append(PayReceipt(cents: cents, week: week, job: job)) }
        receipts = list.isEmpty ? nil : list
    }
}
