import Foundation

/// Dates are civil day labels. A UTC calendar keeps entered wall-clock minutes
/// stable if the user travels or a device changes daylight-saving offsets.
enum Civil {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()
    static var today: Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        let now = Date()
        return calendar.date(from: local.dateComponents([.year, .month, .day], from: now))
            ?? calendar.startOfDay(for: now)
    }
    static func day(_ date: Date, plus days: Int = 0) -> Date {
        calendar.startOfDay(for: date).addingTimeInterval(Double(days) * 86_400)
    }
    static func start(_ date: Date, sunday: Bool) -> Date {
        let offset = (calendar.component(.weekday, from: date) + (sunday ? 6 : 5)) % 7
        return day(date, plus: -offset)
    }
    static func label(_ date: Date, _ format: String = "MMM d") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = format
        return f.string(from: date)
    }
    static func weekLabel(_ day: Date, weeks: Int = 1) -> String {
        let last = Civil.day(day, plus: 7 * weeks - 1)
        let format = calendar.isDate(day, equalTo: last, toGranularity: .year) ? "MMM d" : "MMM d, yyyy"
        return label(day, format) + " – " + label(last, "MMM d, yyyy")
    }
    static func time(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
    /// Clock times as read in the United States. The CSV keeps `time`, which sorts.
    static func clock(_ minutes: Int) -> String {
        let hour = minutes / 60 % 24
        return String(format: "%d:%02d %@", hour % 12 == 0 ? 12 : hour % 12, minutes % 60, hour < 12 ? "AM" : "PM")
    }
    static func duration(_ minutes: Int) -> String {
        String(format: "%dh %02dm", minutes / 60, minutes % 60)
    }
    static func decimal(_ cents: Int) -> String {
        let fraction = cents.magnitude % 100
        let sign = cents < 0 ? "-" : ""
        return "\(sign)\(cents.magnitude / 100)." + (fraction < 10 ? "0" : "") + String(fraction)
    }
    static func money(_ cents: Int) -> String {
        let whole = String(cents.magnitude / 100)
        var grouped = ""
        for (index, digit) in whole.enumerated() {
            if index > 0 && (whole.count - index) % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return "$" + (cents < 0 ? "-" : "") + grouped + String(decimal(cents).suffix(3))
    }
    static func rate(_ input: String) -> Int? {
        guard let value = amount(input, digits: 4), value > 0 else { return nil }
        return value
    }
    static func gross(_ input: String) -> Int? {
        amount(input, digits: 9)
    }
    private static func amount(_ input: String, digits: Int) -> Int? {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parts = clean.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= digits,
              parts.allSatisfy({ $0.allSatisfy({ $0.isASCII && $0.isNumber }) }),
              let dollars = Int(parts[0]) else { return nil }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard fraction.count <= 2, let cents = Int((fraction + "00").prefix(2)) else { return nil }
        return dollars * 100 + cents
    }
}

enum Overtime: String, CaseIterable, Codable {
    case weekly = "Weekly"
    case daily = "Daily"
    case california = "CA"
    case none = "Off"
}

struct Rules: Codable, Equatable {
    var worker = ""
    var rate = 2500
    var sunday = false
    var basis: Overtime = .weekly
    var perWeek = 40
    var perDay = 8
    var doubleTime = false
    var separateJobs: Bool? = nil
    // Off uses the weekly weighted average when shifts have different rates.
    var shiftRateOvertime: Bool? = nil
    // Payslips cover one week unless this is 2. Overtime always stays weekly.
    var payWeeks: Int? = nil
    var periodStart: Date? = nil
    var breakAfterHours: Int? = nil
    var suggestedMinutes: Int? = nil
    var clockOutAfter: Int? = nil

    var threshold: Int {
        switch basis {
        case .weekly: return perWeek * 60
        case .daily: return perDay * 60
        case .california: return 480
        case .none: return Int.max
        }
    }
    var description: String {
        if basis == .none { return "No overtime" }
        let period = basis == .weekly ? "week" : "day"
        let scope = separateJobs == true ? "per job" : "combined"
        if basis == .california { return "California daily + weekly · " + scope }
        return (doubleTime ? "2×" : "1.5×") + " after \(threshold / 60) h / \(period) · \(scope)"
    }
}

struct Shift: Identifiable, Codable, Equatable {
    var id = UUID()
    var day: Date
    var start = 8 * 60
    var end = 17 * 60
    var pause = 30
    var rate: Int
    var job = ""
    var overnight: Bool { end < start }
    var span: Int { end - start + (overnight ? 1440 : 0) }
    var paid: Int { span - pause }
    var startDate: Date { Civil.day(day).addingTimeInterval(Double(start * 60)) }
    var endDate: Date { startDate.addingTimeInterval(Double(span * 60)) }
    var timeLabel: String {
        Civil.clock(start) + " – " + Civil.clock(end) + (overnight ? " +1" : "")
    }
    func problem(in others: [Shift]) -> String? {
        guard (0..<1440).contains(start), (0..<1440).contains(end), span > 0 else {
            return "Choose two different times for a shift under 24 hours."
        }
        guard pause >= 0 && pause < span else {
            return "The unpaid break must be shorter than the shift."
        }
        guard (1...999_999).contains(rate) else {
            return "Use an hourly rate between $0.01 and $9,999.99."
        }
        if let conflict = others.first(where: {
            $0.id != id && $0.startDate < endDate && startDate < $0.endDate
        }) {
            return "Overlaps \(Civil.label(conflict.day)), \(conflict.timeLabel)."
        }
        return nil
    }
}

struct Job: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var rate: Int
}

struct Running: Codable, Identifiable, Equatable {
    var id = UUID()
    var started: Date
    var job: String
    var rate: Int
    var pausedAt: Date?
    var rest: TimeInterval = 0
    func breaks(at date: Date) -> TimeInterval {
        rest + (pausedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
    func elapsed(at date: Date) -> Int {
        max(0, Int(date.timeIntervalSince(started) - breaks(at: date)))
    }
    mutating func toggle(at date: Date) {
        if pausedAt == nil {
            pausedAt = date
        } else {
            rest = breaks(at: date)
            pausedAt = nil
        }
    }
    func draft(at date: Date, zone: TimeZone = .current) -> TimerReview {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let day = Civil.calendar.date(from: local.dateComponents([.year, .month, .day], from: started))
            ?? Civil.today
        let start = local.component(.hour, from: started) * 60 + local.component(.minute, from: started)
        let end = local.component(.hour, from: date) * 60 + local.component(.minute, from: date)
        var shift = Shift(id: id, day: day, start: start, end: end,
                          pause: Int(breaks(at: date) / 60), rate: rate, job: job)
        if let pausedAt, pausedAt >= started && pausedAt <= date {
            // Keep paid minutes frozen at the minute shown when the break began.
            let frozen = local.component(.hour, from: pausedAt) * 60 + local.component(.minute, from: pausedAt)
            let span = frozen - start + (frozen < start ? 1440 : 0)
            let paid = max(0, span - Int(rest / 60))
            shift.pause = max(0, shift.span - paid)
        }
        return TimerReview(shift: shift, elapsed: date.timeIntervalSince(started))
    }
}

/// Capture physical elapsed time at the instant the review opens. The editor
/// can stay open for any length of time without changing the comparison.
struct TimerReview {
    let shift: Shift
    let elapsed: TimeInterval
    var requiresCorrection: Bool {
        elapsed < 0 || elapsed >= 86_400 || abs(elapsed - Double(shift.span) * 60) >= 60
    }
    func accepts(_ updated: Shift, confirmed: Bool) -> Bool {
        guard updated.id == shift.id, updated.problem(in: []) == nil else { return false }
        guard requiresCorrection else { return true }
        // A rate, label or break edit cannot fix a clock discontinuity.
        return confirmed && updated.span != shift.span
    }
}

struct ShiftShortcuts {
    var profile: Job?
    var draft: Shift?
}

struct Timecard: Codable {
    var rules = Rules()
    var shifts: [Shift] = []
    var jobs: [Job] = []
    var timer: Running?
    var receipts: [PayReceipt]? = nil
    // Existing personal timecards have no marker. Keep it through edits and filtering.
    private(set) var sampleOnly: Bool? = nil
    var isSample: Bool { sampleOnly == true }

    var needsFirstShift: Bool {
        timer == nil && shifts.isEmpty && (receipts ?? []).isEmpty
    }

    // A new entry has no duration or deducted break until the worker supplies hours.
    func manualEntry(on day: Date, rate: Int, now: Date = Date(), zone: TimeZone = .current) -> Shift {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let minute = local.component(.hour, from: now) * 60 + local.component(.minute, from: now)
        return Shift(day: Civil.day(day), start: minute, end: minute, pause: 0, rate: rate)
    }

    /// Shifts can be added out of order, edited or scheduled ahead. A past shift
    /// supplies hours for review only. Timer shortcuts require an existing job.
    func shortcuts(at now: Date, zone: TimeZone = .current) -> ShiftShortcuts {
        var result = ShiftShortcuts()
        guard !isSample, timer == nil, !shifts.isEmpty else { return result }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let parts = local.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        guard let wall = Civil.calendar.date(from: parts),
              let previous = shifts.lazy.filter({ $0.endDate <= wall })
                .max(by: { $0.endDate < $1.endDate }) else { return result }
        let key = Job.key(previous.job)
        if !key.isEmpty {
            result.profile = jobs.first { Job.key($0.name) == key }
        }
        // A night shift that finished today belongs to yesterday's starting date.
        let startDay = Civil.day(wall, plus: previous.overnight ? -1 : 0)
        guard previous.day < startDay else { return result }
        let rate = result.profile?.rate ?? (key.isEmpty ? rules.rate : previous.rate)
        let draft = Shift(day: startDay, start: previous.start, end: previous.end,
                          pause: previous.pause, rate: rate, job: result.profile?.name ?? previous.job)
        guard draft.endDate <= wall, draft.problem(in: shifts) == nil else { return result }
        result.draft = draft
        return result
    }

    func entryDay(inWeekOf anchor: Date, today: Date) -> Date {
        if !isSample, Civil.start(anchor, sunday: rules.sunday) == Civil.start(today, sunday: rules.sunday) {
            return Civil.day(today)
        }
        return Civil.day(anchor)
    }

    func clockingIn(rate: Int, job: String = "", now: Date = Date(), zone: TimeZone = .current) -> Timecard? {
        guard !isSample, timer == nil, (1...999_999).contains(rate) else { return nil }
        let active = Running(started: now, job: job, rate: rate)
        let instant = active.draft(at: now, zone: zone).shift.startDate
        guard !shifts.contains(where: { $0.startDate <= instant && instant < $0.endDate }) else { return nil }
        var next = self
        if needsFirstShift && job.isEmpty { next.rules.rate = rate }
        next.timer = active
        return next
    }

    // Each successful save is a single task, even when repeating several shifts.
    func addsWork(to previous: Timecard) -> Bool {
        guard shifts.count > previous.shifts.count else { return false }
        let old = Set(previous.shifts.map(\.id))
        return shifts.contains { !old.contains($0.id) && $0.paid > 0 }
    }

    func loggedWeeks(endingAt date: Date, count: Int) -> Int {
        let end = Civil.day(Civil.start(date, sunday: rules.sunday), plus: 7)
        let start = Civil.day(end, plus: -7 * count)
        return Set(shifts.lazy.filter { $0.day >= start && $0.day < end }
            .map { Civil.start($0.day, sunday: self.rules.sunday) }).count
    }

    func week(at day: Date) -> Week {
        let start = Civil.start(day, sunday: rules.sunday)
        let next = Civil.day(start, plus: 7)
        let sorted = shifts.filter { $0.day >= start && $0.day < next }
            .sorted { $0.startDate < $1.startDate }
        let split = overtimeSplit(sorted)
        // The default regular rate is the week's straight-time pay divided by its
        // hours (29 CFR 778.115). With a single rate it equals that rate.
        var straight: [String: Int] = [:]
        var minutes: [String: Int] = [:]
        for shift in sorted {
            let key = payGroup(shift)
            straight[key, default: 0] += shift.rate * shift.paid
            minutes[key, default: 0] += shift.paid
        }
        let rows = zip(sorted, split).map { shift, part -> Earning in
            let overtime = part.half + part.double
            // Premium minutes count in half-rate units: 1 for time and a half, 2 for double time.
            let premium = rules.basis != .california && rules.doubleTime ? 2 * overtime : part.half + 2 * part.double
            let atShift = rules.shiftRateOvertime == true
            let pool = atShift ? shift.rate : straight[payGroup(shift), default: 0]
            let hours = atShift ? 1 : max(1, minutes[payGroup(shift), default: 0])
            // Exact integers until one rounding per line, to the nearest cent.
            let units = 2 * shift.rate * shift.paid * hours + pool * premium
            let cents = (units + 60 * hours) / (120 * hours)
            return Earning(shift: shift, regular: shift.paid - overtime, overtime: overtime,
                           double: part.double, cents: cents)
        }
        return Week(first: start, rules: rules, rows: rows, isSample: isSample)
    }

    /// The payslip period that contains a day. Two weekly results are joined
    /// after pricing, so hours never average across weeks.
    func payPeriod(at day: Date) -> Week {
        let start = Civil.start(day, sunday: rules.sunday)
        guard rules.payWeeks == 2 else { return week(at: start) }
        let origin = Civil.start(rules.periodStart ?? start, sunday: rules.sunday)
        let distance = Int((start.timeIntervalSince(origin) / 604_800).rounded())
        let first = distance.isMultiple(of: 2) ? start : Civil.day(start, plus: -7)
        let rows = week(at: first).rows + week(at: Civil.day(first, plus: 7)).rows
        return Week(first: first, rules: rules, rows: rows, isSample: isSample, weeks: 2)
    }

    private func payGroup(_ shift: Shift) -> String {
        rules.separateJobs == true ? Job.key(shift.job) : ""
    }

    /// Overtime minutes for each shift, in the order given. Hours belong to the
    /// day and week in which the shift starts.
    private func overtimeSplit(_ sorted: [Shift]) -> [(half: Int, double: Int)] {
        var day: [String: [Date: Int]] = [:]
        var week: [String: Int] = [:]
        var dates: [String: Set<Date>] = [:]
        for shift in sorted { dates[payGroup(shift), default: []].insert(Civil.day(shift.day)) }
        return sorted.map { shift -> (half: Int, double: Int) in
            let key = payGroup(shift)
            let label = Civil.day(shift.day)
            let before = day[key]?[label] ?? 0
            let after = before + shift.paid
            day[key, default: [:]][label] = after
            func above(_ limit: Int) -> Int { max(0, after - max(before, limit)) }
            switch rules.basis {
            case .none:
                return (0, 0)
            case .daily:
                return (above(rules.threshold), 0)
            case .weekly:
                let used = week[key, default: 0]
                week[key] = used + shift.paid
                return (max(0, used + shift.paid - max(used, rules.threshold)), 0)
            case .california:
                // Seven worked days in one workweek: the last day starts at time and a half.
                let worked = dates[key] ?? []
                let seventh = worked.count == 7 && worked.max() == label
                let double = above(seventh ? 480 : 720)
                let half = seventh ? shift.paid - double : above(480) - double
                // Only straight-time hours count toward 40, so no hour is paid a premium twice.
                let base = shift.paid - half - double
                let used = week[key, default: 0]
                week[key] = used + base
                return (half + max(0, used + base - max(used, 2400)), double)
            }
        }
    }

    #if DEBUG
    /// Example hours as a regular card, for simulator screens and tests.
    func ownCopy() -> Timecard { Timecard(rules: rules, shifts: shifts, jobs: jobs) }
    #endif

    static func example(at date: Date) -> Timecard {
        var example = Timecard()
        example.sampleOnly = true
        example.rules.worker = "Alex Morgan"
        example.rules.rate = 2800
        example.jobs = [Job(name: "Warehouse A", rate: 2800), Job(name: "Inventory", rate: 2800)]
        let first = Civil.start(date, sunday: false)
        for n in 0..<5 {
            example.shifts.append(Shift(day: Civil.day(first, plus: n),
                                        start: n == 4 ? 960 : 450,
                                        end: n == 4 ? 90 : 1020, pause: 30,
                                        rate: 2800, job: n == 4 ? "Inventory" : "Warehouse A"))
        }
        return example
    }
}

struct Earning: Identifiable {
    let shift: Shift
    let regular: Int
    let overtime: Int // Every premium minute, including double time.
    let double: Int
    let cents: Int
    var id: UUID { shift.id }
}

struct Week {
    let first: Date
    let rules: Rules
    let rows: [Earning]
    let isSample: Bool
    var weeks = 1
    var regular: Int { rows.reduce(0) { $0 + $1.regular } }
    var overtime: Int { rows.reduce(0) { $0 + $1.overtime } }
    var double: Int { rows.reduce(0) { $0 + $1.double } }
    var mixedRates: Bool { Set(rows.map(\.shift.rate)).count > 1 }
    var paid: Int { regular + overtime }
    var cents: Int { rows.reduce(0) { $0 + $1.cents } }
    var unpaid: Int { rows.reduce(0) { $0 + $1.shift.pause } }
    var title: String { Civil.weekLabel(first, weeks: weeks) }
}

enum LocalCard {
    static func file() throws -> URL {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        return folder.appendingPathComponent("clockmark-v1.json")
    }

    static func read() throws -> Timecard {
        let url = try file()
        if !FileManager.default.fileExists(atPath: url.path) { return Timecard() }
        return try decode(Data(contentsOf: url))
    }

    /// The same checks protect the saved file and a backup chosen by the person.
    static func decode(_ data: Data) throws -> Timecard {
        let card = try JSONDecoder().decode(Timecard.self, from: data)
        guard !card.isSample, (1...168).contains(card.rules.perWeek), (1...24).contains(card.rules.perDay),
              (1...999_999).contains(card.rules.rate), (1...23).contains(card.rules.clockOutAfter ?? 8),
              (card.receipts ?? []).allSatisfy({ PayReceipt.range.contains($0.cents) }),
              card.shifts.allSatisfy({ $0.problem(in: []) == nil }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return card
    }
    static func save(_ card: Timecard) throws {
        guard !card.isSample else { throw CocoaError(.fileWriteNoPermission) }
        try JSONEncoder().encode(card).write(to: file(), options: [.atomic, .completeFileProtection])
    }
}
