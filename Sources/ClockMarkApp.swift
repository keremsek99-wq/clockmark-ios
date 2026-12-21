import SwiftUI

@main
@MainActor
struct ClockMarkApp: App {
    var body: some Scene {
        WindowGroup {
            ProHost {
                TimeDesk()
            }
        }
    }
}

extension Color {
    static let deck = Color(red: 0.063, green: 0.169, blue: 0.212)
    static let grass = Color(red: 0.79, green: 0.98, blue: 0.44)
    static let evergreen = Color(red: 0.08, green: 0.40, blue: 0.30)
    static let mist = Color(red: 0.945, green: 0.957, blue: 0.948)
}

private enum Panel: Identifiable {
    case shift(Shift, review: TimerReview?)
    case rules, report, calendar, repeatShift, trends
    case clock
    var id: String {
        switch self {
        case .shift(let s, _): return s.id.uuidString
        case .rules: return "rules"
        case .report: return "report"
        case .trends: return "trends"
        case .calendar: return "calendar"
        case .clock: return "clock"
        case .repeatShift: return "repeatShift"
        }
    }
}

struct TimeDesk: View {
    @State private var card = Timecard()
    @State private var sample: Timecard?
    @State private var anchor = Civil.today
    @State private var panel: Panel?
    @State private var loaded = false
    @State private var failed = false
    @State private var savingError = false
    @State private var discard = false
    @State private var overlap = false

    private var book: Timecard { sample ?? card }
    private var week: Week { book.week(at: anchor) }

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView {
                        Label("Could not open your hours", systemImage: "lock")
                    } description: {
                        Text("Your saved file is untouched. Unlock your phone and try again.")
                    } actions: {
                        Button("Try again", action: load)
                    }
                } else if !loaded {
                    ProgressView()
                } else {
                    dashboard
                }
            }
            .background(Color.mist.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .task { if !loaded { load() } }
            .sheet(item: $panel) { active in
                switch active {
                case .shift(let shift, let review):
                    ShiftEditor(card: book, shift: shift, review: review) { candidate in
                        if commit(candidate) {
                            if let saved = candidate.shifts.first(where: { $0.id == shift.id }) {
                                anchor = saved.day
                            }
                            return true
                        }
                        return false
                    }
                case .rules:
                    Preferences(card: book, anchor: anchor, save: commit)
                case .report:
                    ReportSheet(card: book, week: week, save: commit)
                case .trends:
                    ProGate {
                        PayTrendsSheet(card: book, anchor: anchor, sample: sample != nil) { date in
                            anchor = date
                            panel = nil
                        }
                    }
                case .repeatShift:
                    RepeatShifts(card: book, anchor: anchor, save: commit)
                case .calendar:
                    NavigationStack {
                        DatePicker("Choose a week", selection: $anchor, displayedComponents: .date)
                            .datePickerStyle(.graphical).padding()
                            .environment(\.calendar, Civil.calendar)
                            .environment(\.timeZone, Civil.calendar.timeZone)
                            .navigationTitle("Jump to a week").navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { panel = nil }
                            } }
                    }.presentationDetents([.medium, .large])
                case .clock:
                    ClockPicker(card: book, start: begin)
                        .presentationDetents([.medium, .large])
                }
            }
            .alert("Unable to save changes", isPresented: $savingError) { Button("OK") {} } message: {
                Text("No changes were applied. Check device storage and try again.")
            }
            .alert("This time is already logged", isPresented: $overlap) { Button("OK") {} } message: {
                Text("Check your existing shift before starting another.")
            }
            .confirmationDialog("Discard this timer?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard timer", role: .destructive) {
                    var updated = card
                    updated.timer = nil
                    if !commit(updated) { savingError = true }
                }
                Button("Keep timer", role: .cancel) {}
            }
        }
        .tint(.evergreen)
        .preferredColorScheme(.light)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 9) {
                    ProInfoButton(compact: true).tint(Color.evergreen)
                    Text("ClockMark").font(.title2.bold()).foregroundStyle(Color.deck)
                    Spacer()
                    Button { panel = .report } label: {
                        Image(systemName: "square.and.arrow.up").frame(width: 40, height: 40)
                    }.accessibilityLabel("Share timesheet").disabled(week.rows.isEmpty)
                    Button { panel = .rules } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 40, height: 40)
                    }.accessibilityLabel("Pay rules and jobs")
                }
                if sample != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Sample week").font(.subheadline.bold())
                            Spacer()
                            Button("Exit sample") { sample = nil; anchor = Civil.today }.bold()
                        }
                        if week.cents == 133_000, week.overtime == 300, book.receipts?.isEmpty != false {
                            Text("Tap “Compare your payslip” below. Enter $1,260 gross to see the difference.")
                                .font(.caption)
                        }
                    }.padding(12).background(Color.grass, in: RoundedRectangle(cornerRadius: 12))
                }
                weekPicker
                WeeklyPanel(week: week) { day in
                    anchor = day
                    panel = .shift(Shift(day: day, rate: book.rules.rate), review: nil)
                }
                if sample == nil { tracker }
                if !week.rows.isEmpty {
                    Button { panel = .report } label: {
                        GrossCheckLine(card: book, week: week)
                    }.buttonStyle(.plain)
                }
                HStack {
                    Text("Shift log").font(.title3.bold())
                    Spacer()
                    Button { panel = .repeatShift } label: {
                        Image(systemName: "square.on.square").frame(width: 42, height: 42)
                            .background(.white, in: Circle())
                    }.accessibilityLabel("Repeat shifts or copy last week")
                    Button {
                        panel = .shift(Shift(day: anchor, rate: book.rules.rate), review: nil)
                    } label: {
                        Label("Add shift", systemImage: "plus").font(.subheadline.bold())
                            .padding(.horizontal, 12).frame(minHeight: 40)
                            .background(.white, in: Capsule())
                    }
                }
                if week.rows.isEmpty {
                    blank
                } else {
                    VStack(spacing: 0) {
                        ForEach(week.rows) { row in
                            Button { panel = .shift(row.shift, review: nil) } label: {
                                ShiftLine(row: row)
                            }.buttonStyle(.plain)
                            if row.id != week.rows.last?.id { Divider().padding(.leading, 66) }
                        }
                    }.background(.white, in: RoundedRectangle(cornerRadius: 18))
                    Button { panel = .report } label: {
                        Label("Sign and share this week", systemImage: "signature")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.bordered)
                    Button("Repeat shifts or copy last week") { panel = .repeatShift }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 40)
                }
                if !book.shifts.isEmpty {
                    Button { panel = .trends } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.fill").foregroundStyle(Color.evergreen)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Pay trends").font(.subheadline.bold())
                                Text("Compare up to 12 weeks of hours and pay.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text("Pro").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color.grass, in: Capsule())
                        }
                        .multilineTextAlignment(.leading).foregroundStyle(Color.deck)
                        .padding(15).background(.white, in: RoundedRectangle(cornerRadius: 17))
                    }.buttonStyle(.plain)
                }
                Text("\(week.rules.description)  ·  Estimated in USD before deductions")
                    .multilineTextAlignment(.center).font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 18).padding(.bottom, 30)
        }.scrollIndicators(.hidden)
    }

    private var weekPicker: some View {
        HStack {
            Button { anchor = Civil.day(anchor, plus: -7) } label: {
                Image(systemName: "chevron.left").frame(width: 38, height: 42)
            }.accessibilityLabel("Previous week")
            Spacer()
            Button { panel = .calendar } label: {
                HStack(spacing: 6) {
                    Text(week.title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.72)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.frame(minHeight: 42)
            }
            Spacer()
            Button { anchor = Civil.day(anchor, plus: 7) } label: {
                Image(systemName: "chevron.right").frame(width: 38, height: 42)
            }.accessibilityLabel("Next week")
        }
        .foregroundStyle(Color.deck)
        .background(.white, in: Capsule())
    }

    private var blank: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.clock").font(.largeTitle).foregroundStyle(Color.evergreen)
            Text("No shifts this week").font(.headline)
            Text("Add a shift manually or start tracking. Your hours stay on this device.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Repeat shifts or copy last week") { panel = .repeatShift }
                .font(.subheadline.bold()).frame(minHeight: 40)
            if card.shifts.isEmpty && card.timer == nil && sample == nil {
                Button("Explore a sample week") { sample = Timecard.example(at: anchor) }
                    .font(.subheadline.bold()).frame(minHeight: 44)
                Text("Try a pay check with five sample shifts. Your own log stays separate.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else if week.first != Civil.start(Civil.today, sunday: book.rules.sunday) {
                Button("Return to this week") { anchor = Civil.today }
            }
        }.frame(maxWidth: .infinity).padding(20)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var tracker: some View {
        if let timer = card.timer {
            VStack(spacing: 12) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = timer.elapsed(at: context.date)
                    let stale = context.date.timeIntervalSince(timer.started) >= 86_400 || context.date < timer.started
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(timer.pausedAt == nil ? "ON SHIFT" : "ON BREAK")
                                .tracking(1).font(.caption.bold()).foregroundStyle(Color.evergreen)
                            Text(timer.job.isEmpty ? "Default job" : timer.job).font(.subheadline.bold())
                        }
                        Spacer()
                        Text(String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60))
                            .font(.title2.monospacedDigit().bold())
                    }
                    if stale {
                        Text("This timer needs manual correction. Enter each shift under 24 hours separately.")
                            .font(.caption).foregroundStyle(.red)
                    } else if let estimate = card.liveEstimate(at: context.date) {
                        HStack {
                            Text(Civil.duration(estimate.regular) + " regular")
                            Spacer()
                            if estimate.overtime > 0 { Text(Civil.duration(estimate.overtime) + " OT") }
                            Spacer()
                            Text("≈ " + Civil.money(estimate.cents)).bold()
                        }.font(.caption.monospacedDigit()).foregroundStyle(Color.evergreen)
                    }
                }
                HStack {
                    Button(timer.pausedAt == nil ? "Break" : "Resume") {
                        var updated = card
                        updated.timer?.toggle(at: Date())
                        if !commit(updated) { savingError = true }
                    }.buttonStyle(.bordered)
                    Button("Stop & review") {
                        let now = Date()
                        var current = timer
                        if current.pausedAt == nil {
                            current.toggle(at: now)
                            var updated = card
                            updated.timer = current
                            guard commit(updated) else { savingError = true; return }
                        }
                        let review = current.draft(at: now)
                        panel = .shift(review.shift, review: review)
                    }.buttonStyle(.borderedProminent)
                    Spacer(minLength: 0)
                    Button(role: .destructive) { discard = true } label: {
                        Image(systemName: "trash").frame(minWidth: 34, minHeight: 40)
                    }.accessibilityLabel("Discard timer")
                }
            }.padding().background(.white, in: RoundedRectangle(cornerRadius: 18))
        } else {
            Button { panel = .clock } label: {
                Label("Clock in", systemImage: "play.fill").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.grass, in: RoundedRectangle(cornerRadius: 17))
                    .foregroundStyle(Color.deck)
            }
        }
    }

    private func load() {
        do {
            card = try LocalCard.read()
            failed = false
            loaded = true
        } catch { failed = true }
    }
    private func commit(_ next: Timecard) -> Bool {
        if sample != nil { sample = next; return true }
        do {
            try LocalCard.save(next)
            card = next
            return true
        } catch { return false }
    }
    private func begin(_ job: Job?) {
        panel = nil
        let now = Date()
        let active = Running(started: now, job: job?.name ?? "", rate: job?.rate ?? card.rules.rate)
        let instant = active.draft(at: now).shift.startDate
        guard !card.shifts.contains(where: { $0.startDate <= instant && instant < $0.endDate }) else {
            overlap = true
            return
        }
        var next = card
        next.timer = active
        if commit(next) { anchor = Civil.today } else { savingError = true }
    }
}

struct WeeklyPanel: View {
    var week: Week
    var onDay: (Date) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PAID TIME").tracking(1.2).font(.caption2.bold())
                    Text(Civil.duration(week.paid)).font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.grass).lineLimit(1).minimumScaleFactor(0.56)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 8) {
                    Text("EST. GROSS").tracking(1.2).font(.caption2.bold())
                    Text(Civil.money(week.cents)).font(.title2.monospacedDigit().bold())
                        .lineLimit(1).minimumScaleFactor(0.55)
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { index in
                    let date = Civil.day(week.first, plus: index)
                    let rows = week.rows.filter { $0.shift.day == date }
                    DayColumn(date: date, rows: rows, onDay: onDay)
                }
            }.frame(height: 96, alignment: .bottom)
            Divider().overlay(.white.opacity(0.18))
            HStack {
                metric("Regular", week.regular)
                Spacer()
                metric("Overtime", week.overtime)
                Spacer()
                metric("Breaks", week.unpaid)
            }
        }.padding(20).foregroundStyle(.white)
            .background(Color.deck, in: RoundedRectangle(cornerRadius: 24))
    }

    private func metric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.7))
            Text(Civil.duration(value)).font(.subheadline.monospacedDigit().bold())
                .lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

private struct ShiftLine: View {
    let row: Earning
    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(Civil.label(row.shift.day, "EEE")).font(.caption2)
                Text(Civil.label(row.shift.day, "d")).font(.headline)
            }.frame(width: 42, height: 48).background(Color.mist, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(row.shift.timeLabel).font(.subheadline.monospacedDigit().bold())
                Text(row.shift.job.isEmpty ? "\(row.shift.pause)m break" : row.shift.job)
                    .lineLimit(1).font(.caption).foregroundStyle(.secondary)
                if row.overtime > 0 {
                    Text(Civil.duration(row.overtime) + " OT")
                        .font(.caption2.bold()).foregroundStyle(.brown)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Civil.duration(row.shift.paid)).font(.subheadline.bold())
                Text(Civil.money(row.cents)).font(.caption).foregroundStyle(Color.evergreen)
            }
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
        }.padding(13).contentShape(Rectangle())
    }
}
