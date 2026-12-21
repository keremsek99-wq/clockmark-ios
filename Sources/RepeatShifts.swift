import SwiftUI

struct RepeatShifts: View {
    let card: Timecard
    let first: Date
    let save: (Timecard) -> Bool
    private let source: Week
    private let sourceDays: Set<Int>
    @Environment(\.dismiss) private var dismiss
    @State private var copyWeek = false
    @State private var template: Shift
    @State private var price: String
    @State private var rest: String
    @State private var templateDays: Set<Int>
    @State private var copyDays: Set<Int>
    @State private var checkedAt = Date()
    @State private var failure: String?
    @FocusState private var typing: Bool

    init(card: Timecard, anchor: Date, save: @escaping (Timecard) -> Bool) {
        self.card = card
        self.save = save
        let start = Civil.start(anchor, sunday: card.rules.sunday)
        first = start
        let previous = card.week(at: Civil.day(start, plus: -7))
        source = previous
        let available = Set((0..<7).filter { index in
            let day = Civil.day(previous.first, plus: index)
            return previous.rows.contains { Civil.day($0.shift.day) == day }
        })
        sourceDays = available
        _copyDays = State(initialValue: available)
        _templateDays = State(initialValue: ShiftBatch.weekdays(from: start))
        let last = card.shifts.last ?? Shift(day: start, rate: card.rules.rate)
        _template = State(initialValue: last)
        _price = State(initialValue: Civil.decimal(last.rate))
        _rest = State(initialValue: String(last.pause))
    }

    private var entry: Shift {
        var item = template
        item.rate = Civil.rate(price) ?? 0
        item.pause = Int(rest).flatMap { (0..<1440).contains($0) ? $0 : nil } ?? -1
        return item
    }

    private func plan(at time: Date) -> ShiftBatch {
        ShiftBatch(card: card, anchor: first, template: copyWeek ? nil : entry,
                   days: copyWeek ? copyDays : templateDays, now: time)
    }

    var body: some View {
        let preview = plan(at: checkedAt)
        NavigationStack {
            Form {
                Section {
                    Text(Civil.weekLabel(first)).font(.headline).foregroundStyle(Color.deck)
                    Picker("Repeat from", selection: $copyWeek) {
                        Text("Template").tag(false)
                        Text("Previous week").tag(true)
                    }.pickerStyle(.segmented)
                    if copyWeek {
                        Text("\(source.title) · \(source.rows.count) saved shifts")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if copyWeek && sourceDays.isEmpty {
                    ContentUnavailableView {
                        Label("No shifts to copy", systemImage: "calendar")
                    } description: {
                        Text("No saved shifts started in the previous week.")
                    } actions: {
                        Button("Use a template") { copyWeek = false }
                    }
                } else {
                    if !copyWeek { fields }
                    dayPicker
                    if !copyWeek, let message = entry.problem(in: []) {
                        Section { Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
                    } else {
                        review(preview)
                    }
                }
            }
            .environment(\.calendar, Civil.calendar)
            .environment(\.timeZone, Civil.calendar.timeZone)
            .scrollContentBackground(.hidden)
            .background(Color.mist.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Repeat shifts")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if !preview.lines.isEmpty { addButton(preview) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { typing = false }
                }
            }
            .alert("Check shifts", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK") { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private func time(_ key: WritableKeyPath<Shift, Int>) -> Binding<Date> {
        Binding(get: { first.addingTimeInterval(Double(template[keyPath: key] * 60)) },
                set: { date in
            let parts = Civil.calendar.dateComponents([.hour, .minute], from: date)
            template[keyPath: key] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }

    private var fields: some View {
        Section {
            DatePicker("Clock in", selection: time(\.start), displayedComponents: .hourAndMinute)
            DatePicker(template.overnight ? "Out · Next day" : "Clock out",
                       selection: time(\.end), displayedComponents: .hourAndMinute)
            LabeledContent("Unpaid break (min)") {
                TextField("0", text: $rest).keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing).focused($typing)
            }
            Menu {
                Button("Default job · \(Civil.money(card.rules.rate))") {
                    template.job = ""
                    price = Civil.decimal(card.rules.rate)
                }
                ForEach(card.jobs) { job in
                    Button("\(job.name) · \(Civil.money(job.rate))") {
                        template.job = job.name
                        price = Civil.decimal(job.rate)
                    }
                }
            } label: { Label("Apply job rate", systemImage: "briefcase") }
            TextField("Job or site (optional)", text: $template.job)
                .focused($typing)
                .onChange(of: template.job) { _, value in
                    if value.count > 48 { template.job = String(value.prefix(48)) }
                }
            LabeledContent("Hourly rate (USD)") {
                TextField("25.00", text: $price).keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing).focused($typing)
            }
        } header: {
            Text(card.shifts.isEmpty ? "Shift details" : "Based on your last saved shift")
        }
    }

    private var dayPicker: some View {
        let selected = copyWeek ? copyDays : templateDays
        return Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 6)], spacing: 6) {
                ForEach(0..<7, id: \.self) { index in
                    let day = Civil.day(first, plus: index)
                    let active = selected.contains(index)
                    Button {
                        var next = selected
                        if active { next.remove(index) } else { next.insert(index) }
                        if copyWeek { copyDays = next } else { templateDays = next }
                    } label: {
                        VStack(spacing: 3) {
                            Text(Civil.label(day, "EEE")).font(.caption)
                            Text(Civil.label(day, "d")).font(.headline.bold())
                        }
                        .frame(maxWidth: .infinity, minHeight: 57)
                        .foregroundStyle(active ? Color.grass : Color.deck)
                        .background(active ? Color.deck : Color.mist, in: RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Civil.label(day, "EEEE MMM d"))
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .disabled(copyWeek && !sourceDays.contains(index))
                    .opacity(copyWeek && !sourceDays.contains(index) ? 0.35 : 1)
                }
            }
            HStack {
                Button("All") {
                    if copyWeek { copyDays = sourceDays } else { templateDays = Set(0..<7) }
                }
                Spacer()
                if !copyWeek {
                    Button("Weekdays") { templateDays = ShiftBatch.weekdays(from: first) }
                    Spacer()
                }
                Button("Clear") {
                    if copyWeek { copyDays.removeAll() } else { templateDays.removeAll() }
                }
            }.buttonStyle(.borderless)
        } header: {
            Text("Start dates")
        } footer: {
            if copyWeek { Text("Each selected day keeps its original jobs, hours, breaks and rates.") }
        }
    }

    private func review(_ preview: ShiftBatch) -> some View {
        Section {
            if preview.lines.isEmpty {
                Text("Choose at least one start date.").foregroundStyle(.secondary)
            } else {
                ForEach(preview.lines) { line in
                    let shift = line.shift
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Civil.label(shift.day, "EEE d")).font(.headline)
                            Spacer()
                            Text(shift.timeLabel).monospacedDigit()
                        }
                        Text("\(shift.job.isEmpty ? "Default job" : shift.job) · \(Civil.money(shift.rate))/h · \(shift.pause)m break")
                            .font(.caption).foregroundStyle(.secondary)
                        if let issue = line.issue {
                            Label("Skipped · " + issue, systemImage: "exclamationmark.circle")
                                .font(.subheadline).foregroundStyle(.red)
                        } else {
                            Label(Civil.duration(shift.paid) + " paid", systemImage: "checkmark.circle.fill")
                                .font(.subheadline).foregroundStyle(Color.evergreen)
                        }
                    }.padding(.vertical, 3)
                }
            }
        } header: {
            Text("Preview · \(preview.ready) ready · \(preview.skipped) skipped")
        } footer: {
            if preview.skipped > 0 { Text("Overlapping shifts are skipped. Existing entries stay in place.") }
        }
    }

    private func addButton(_ preview: ShiftBatch) -> some View {
        VStack(spacing: 8) {
            if preview.ready > 0 {
                Text("Week after adding · \(Civil.money(preview.week.cents)) gross · \(Civil.duration(preview.week.overtime)) OT")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Color.deck)
            }
            Button {
                typing = false
                let now = Date()
                let fresh = plan(at: now)
                guard fresh.lines.map(\.issue) == preview.lines.map(\.issue) else {
                    checkedAt = now
                    failure = "Your timer changed the available times. Check the refreshed preview."
                    return
                }
                guard fresh.ready > 0 else { return }
                if save(fresh.result) { dismiss() }
                else { failure = "Unable to save these shifts. Check your device storage and try again." }
            } label: {
                Text(buttonTitle(preview))
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    .background(preview.ready == 0 ? Color.mist : Color.grass, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(Color.deck)
            }.disabled(preview.ready == 0)
        }
        .padding(.horizontal).padding(.vertical, 10).background(.white)
    }

    private func buttonTitle(_ preview: ShiftBatch) -> String {
        guard preview.ready > 0 else { return "No shifts to add" }
        let action = preview.ready == 1 ? "Add 1 shift" : "Add \(preview.ready) shifts"
        return action + " · " + Civil.duration(preview.paid)
    }
}
