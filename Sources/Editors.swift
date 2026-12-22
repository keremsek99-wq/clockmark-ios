import SwiftUI

struct ClockPicker: View {
    var card: Timecard
    var start: (Job?) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    choice(nil)
                    ForEach(card.jobs) { job in choice(job) }
                } footer: {
                    Text("Tap a job to start its timer. Set rates and add job profiles in Pay rules.")
                }
            }
            .navigationTitle("Clock in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
    private func choice(_ job: Job?) -> some View {
        Button { start(job) } label: {
            HStack {
                Image(systemName: "play.circle.fill").font(.title2)
                Text(job?.name ?? "Default job").bold()
                Spacer()
                Text(Civil.money(job?.rate ?? card.rules.rate) + "/h").foregroundStyle(.secondary)
            }.padding(.vertical, 6)
        }
    }
}

struct ShiftEditor: View {
    let card: Timecard
    let review: TimerReview?
    private var fromTimer: Bool { review != nil }
    let save: (Timecard) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var entry: Shift
    @State private var price: String
    @State private var rest: String
    @State private var deleting = false
    @State private var confirming = false
    @State private var error = false
    @FocusState private var typing: Bool

    init(card: Timecard, shift: Shift, review: TimerReview?, save: @escaping (Timecard) -> Bool) {
        self.card = card
        self.review = review
        self.save = save
        _entry = State(initialValue: shift)
        _price = State(initialValue: shift.rate > 0 ? Civil.decimal(shift.rate) : "")
        _rest = State(initialValue: String(shift.pause))
    }
    private var isEdit: Bool { card.shifts.contains { $0.id == entry.id } }
    private var firstEntry: Bool { card.needsFirstShift && !isEdit && !fromTimer }
    private var candidate: Shift {
        var value = entry
        value.day = Civil.day(entry.day)
        value.pause = Int(rest).flatMap { (0...1439).contains($0) ? $0 : nil } ?? -1
        value.rate = Civil.rate(price) ?? 0
        value.job = entry.job.trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }
    private var problem: String? {
        if !isEdit && !fromTimer && candidate.start == candidate.end {
            return "Set the start and finish times to see your gross pay."
        }
        if let review, review.requiresCorrection, candidate.span == review.shift.span {
            return "Change the start or finish time to correct the duration before saving."
        }
        if let error = candidate.problem(in: card.shifts) { return error }
        if !fromTimer, let timer = card.timer {
            let occupied = ShiftBatch.occupied(by: timer, at: Date(), zone: .current)
            if candidate.startDate < occupied.upperBound && candidate.endDate > occupied.lowerBound {
                return "This overlaps your running timer. Review the timer first."
            }
        }
        return nil
    }
    private func time(_ key: WritableKeyPath<Shift, Int>) -> Binding<Date> {
        Binding(get: { Civil.day(entry.day).addingTimeInterval(Double(entry[keyPath: key] * 60)) },
                set: { date in
            let hour = Civil.calendar.component(.hour, from: date)
            entry[keyPath: key] = hour * 60 + Civil.calendar.component(.minute, from: date)
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                if firstEntry { rateSection }
                Section {
                    DatePicker("Work date", selection: $entry.day, displayedComponents: .date)
                    DatePicker("Clock in", selection: time(\.start), displayedComponents: .hourAndMinute)
                    DatePicker(entry.overnight ? "Out · Next day" : "Clock out", selection: time(\.end),
                               displayedComponents: .hourAndMinute)
                    LabeledContent("Unpaid break (min)") {
                        TextField("0", text: $rest).keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).focused($typing)
                    }
                    if let minutes = card.rules.suggestedBreak(review: review, timer: card.timer),
                       candidate.pause == 0, candidate.span == review?.shift.span {
                        Button("Apply \(minutes) min unpaid break") { rest = String(minutes) }
                    }
                    if let problem {
                        Text(problem).font(.callout)
                            .foregroundStyle(!isEdit && !fromTimer && entry.start == entry.end ? Color.secondary : Color.red)
                    } else {
                        LabeledContent("Paid time", value: Civil.duration(candidate.paid))
                            .font(.headline).foregroundStyle(Color.evergreen)
                        if let amount = card.estimate(candidate) {
                            LabeledContent("Estimated gross", value: Civil.money(amount.cents))
                                .font(.headline.monospacedDigit()).foregroundStyle(Color.evergreen)
                            if amount.overtime > 0 {
                                LabeledContent("Includes overtime", value: Civil.duration(amount.overtime))
                                    .foregroundStyle(.brown)
                                if amount.double > 0 {
                                    LabeledContent("At double time", value: Civil.duration(amount.double))
                                        .foregroundStyle(.brown)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Shift details")
                } footer: {
                    if let review, review.requiresCorrection {
                        Text("Clock change or extended shift. Timer duration before breaks was \(Civil.duration(max(0, Int(review.elapsed / 60)))). Enter one corrected shift under 24 hours. Add any remaining shifts manually.").foregroundStyle(.red)
                    } else if fromTimer {
                        Text("Review whole minutes before saving. Cancel keeps your timer paused.")
                    } else {
                        Text("An earlier finish means the next day. Time is assigned to the starting day using the clock times shown.")
                    }
                }
                if !firstEntry { rateSection }
                if isEdit {
                    Button("Delete shift", role: .destructive) { deleting = true }
                }
            }
            .environment(\.calendar, Civil.calendar)
            .environment(\.timeZone, Civil.calendar.timeZone)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEdit ? "Edit shift" : (fromTimer ? "Review shift" : "Add shift"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if review?.requiresCorrection == true { confirming = true }
                        else { commit(remove: false) }
                    }.disabled(problem != nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { typing = false }
                }
            }
            .confirmationDialog("Delete this shift?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete shift", role: .destructive) { commit(remove: true) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Replace timer with corrected hours?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Confirm manual correction") { commit(remove: false, confirmed: true) }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("\(Civil.label(candidate.day)) · \(candidate.timeLabel) · \(Civil.duration(candidate.paid)) paid. This clears the timer. Log any remaining hours separately.")
            }
            .alert("Could not save", isPresented: $error) { Button("OK") {} }
        }
    }
    private var rateSection: some View {
        Section {
            LabeledContent("Hourly rate (USD)") {
                TextField("0.00", text: $price).keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing).focused($typing)
                    .accessibilityLabel("Hourly rate in US dollars")
            }
            if !card.jobs.isEmpty {
                Menu("Apply a job profile") {
                    ForEach(card.jobs) { job in
                        Button(job.name + " · " + Civil.money(job.rate)) {
                            entry.job = job.name
                            price = Civil.decimal(job.rate)
                        }
                    }
                }
            }
            TextField("Job or site (optional)", text: $entry.job).focused($typing)
                .onChange(of: entry.job) { _, name in
                    if name.count > 48 { entry.job = String(name.prefix(48)) }
                }
        } header: {
            Text("Job and rate")
        } footer: {
            if firstEntry && card.jobs.isEmpty {
                Text("Saving this shift also sets your default hourly rate.")
            }
        }
    }

    private func commit(remove: Bool, confirmed: Bool = false) {
        if let review {
            guard !remove, card.timer?.id == review.shift.id,
                  review.accepts(candidate, confirmed: confirmed) else { return }
        }
        var changed = card
        changed.shifts.removeAll { $0.id == entry.id }
        if !remove {
            guard problem == nil else { return }
            changed.shifts.append(candidate)
            if firstEntry && card.jobs.isEmpty { changed.rules.rate = candidate.rate }
        }
        if fromTimer { changed.timer = nil }
        if save(changed) { dismiss() } else { error = true }
    }
}

struct Preferences: View {
    let save: (Timecard) -> Bool
    private let anchor: Date
    private let initialWeek: Week
    private let saved: Timecard
    @Environment(\.dismiss) private var dismiss
    @State private var card: Timecard
    @State private var price: String
    @State private var jobTitle = ""
    @State private var jobPrice = ""
    @State private var advanced: Bool
    @State private var error = false
    @FocusState private var typing: Bool

    init(card: Timecard, anchor: Date, initialRate: String? = nil, save: @escaping (Timecard) -> Bool) {
        self.save = save
        self.anchor = anchor
        initialWeek = card.week(at: anchor)
        saved = card
        _card = State(initialValue: card)
        // Open the extra options only when one of them is in use.
        _advanced = State(initialValue: card.rules.doubleTime || card.rules.shiftRateOvertime == true
                          || card.rules.separateJobs == true)
        _price = State(initialValue: initialRate ?? Civil.decimal(card.rules.rate))
    }
    private var cleanName: String { jobTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        card.jobs.contains { Job.key($0.name) == Job.key(cleanName) }
    }
    private var validJob: Bool {
        !cleanName.isEmpty && cleanName.count <= 48 && !duplicate && Civil.rate(jobPrice) != nil
    }
    private var pending: Bool { !cleanName.isEmpty || !jobPrice.isEmpty }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Worker name (optional)", text: $card.rules.worker).focused($typing)
                        .onChange(of: card.rules.worker) { _, name in
                            if name.count > 50 { card.rules.worker = String(name.prefix(50)) }
                        }
                    LabeledContent("Default USD/h") {
                        TextField("0.00", text: $price).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).focused($typing)
                    }
                    if !price.isEmpty && Civil.rate(price) == nil {
                        Text("Set a rate from $0.01 to $9,999.99.").foregroundStyle(.red)
                    }
                } header: { Text("Timesheet") } footer: {
                    Text("Rate changes apply to new shifts. Edit a saved shift to change its rate.")
                }
                Section {
                    Picker("Week begins", selection: $card.rules.sunday) {
                        Text("Monday").tag(false)
                        Text("Sunday").tag(true)
                    }
                    Picker("Payslip covers", selection: Binding(
                        get: { card.rules.payWeeks == 2 },
                        set: { twoWeeks in
                            card.rules.payWeeks = twoWeeks ? 2 : nil
                            card.rules.periodStart = twoWeeks ? Civil.start(anchor, sunday: card.rules.sunday) : nil
                        })) {
                        Text("1 week").tag(false)
                        Text("2 weeks").tag(true)
                    }
                    if card.rules.payWeeks == 2 {
                        let current = card.payPeriod(at: anchor)
                        LabeledContent("Pay period", value: current.title).font(.subheadline)
                        Button("Shift by one week") {
                            card.rules.periodStart = Civil.day(current.first, plus: 7)
                        }
                    }
                    Picker("Overtime", selection: $card.rules.basis) {
                        ForEach(Overtime.allCases, id: \.self) { basis in Text(basis.rawValue).tag(basis) }
                    }.pickerStyle(.segmented)
                    if card.rules.basis == .weekly {
                        Stepper("After \(card.rules.perWeek) h per week", value: $card.rules.perWeek, in: 1...168)
                    } else if card.rules.basis == .daily {
                        Stepper("After \(card.rules.perDay) h per day", value: $card.rules.perDay, in: 1...24)
                    }
                    if card.rules.basis == .california {
                        Text("1.5× after 8 h a day or 40 h a week. 2× after 12 h a day. The 7th day worked in a week pays 1.5×, then 2× after 8 h.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if card.rules.basis != .none {
                        DisclosureGroup("More overtime options", isExpanded: $advanced) {
                            if card.rules.basis != .california {
                                Picker("Multiplier", selection: $card.rules.doubleTime) {
                                    Text("1.5×").tag(false)
                                    Text("2×").tag(true)
                                }
                            }
                            Picker("Shifts at different rates", selection: Binding(
                                get: { card.rules.shiftRateOvertime == true },
                                set: { card.rules.shiftRateOvertime = $0 ? true : nil })) {
                                Text("Weighted average").tag(false)
                                Text("Rate of that shift").tag(true)
                            }
                            Toggle("Separate threshold per job", isOn: Binding(
                                get: { card.rules.separateJobs == true }, set: { card.rules.separateJobs = $0 }))
                            Text("The weighted average is the usual US method for overtime at two or more rates. Pick the shift rate only if you agreed to it with your employer.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    PayRulePreview(initial: initialWeek, projected: card.week(at: anchor))
                } header: { Text("Pay period and overtime") } footer: {
                    Text("Changes recalculate all weeks. CA is the standard California rule for hourly workers. Industry and union schedules can differ. Overnight hours count on the start date.")
                }
                Section {
                    Toggle("Suggest a break at clock-out", isOn: Binding(
                        get: { card.rules.breakAfterHours != nil },
                        set: { enabled in
                            card.rules.breakAfterHours = enabled ? 6 : nil
                            if enabled && card.rules.suggestedMinutes == nil { card.rules.suggestedMinutes = 30 }
                        }))
                    if let hours = card.rules.breakAfterHours {
                        Stepper("At least \(hours) hours", value: Binding(
                            get: { card.rules.breakAfterHours ?? 6 },
                            set: { card.rules.breakAfterHours = $0 }), in: 1...23)
                        Stepper("\(card.rules.suggestedMinutes ?? 30) minutes", value: Binding(
                            get: { card.rules.suggestedMinutes ?? 30 },
                            set: { card.rules.suggestedMinutes = $0 }), in: 5...120, step: 5)
                    }
                } header: { Text("Break reminder") } footer: {
                    Text("Only suggested when no break was logged. Tap to apply before saving.")
                }
                Section {
                    ForEach(card.jobs) { job in
                        LabeledContent(job.name, value: Civil.money(job.rate) + "/h")
                    }.onDelete { offsets in card.jobs.remove(atOffsets: offsets) }
                    TextField("New job name", text: $jobTitle).focused($typing)
                    TextField("Hourly rate in USD", text: $jobPrice).keyboardType(.decimalPad).focused($typing)
                    if pending && !validJob {
                        Text(duplicate ? "That job already exists." : "Enter a name up to 48 characters and a rate from $0.01 to $9,999.99.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Add job", action: addJob).disabled(!validJob)
                } header: { Text("Job profiles") } footer: {
                    Text("Swipe a job to remove it. Existing shifts keep their job and rate.")
                }
                if !saved.isSample {
                    BackupSection(saved: saved) { restored in
                        guard save(restored) else { return false }
                        dismiss()
                        return true
                    }
                }
            }
            .navigationTitle("Pay rules and jobs").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let rate = Civil.rate(price) else { return }
                        card.rules.rate = rate
                        if validJob { addJob() }
                        if save(card) { dismiss() } else { error = true }
                    }.disabled(Civil.rate(price) == nil || (pending && !validJob))
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { typing = false }
                }
            }
            .alert("Could not save changes", isPresented: $error) { Button("OK") {} }
        }
    }

    private func addJob() {
        guard validJob, let rate = Civil.rate(jobPrice) else { return }
        card.jobs.append(Job(name: cleanName, rate: rate))
        jobTitle = ""
        jobPrice = ""
    }
}
