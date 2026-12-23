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
    @EnvironmentObject private var store: ProAccess
    @State private var card = Timecard()
    @State private var firstPrice = ""
    @State private var sample: Timecard?
    @State private var returningToMyHours = false
    @State private var anchor = Civil.today
    @State private var panel: Panel?
    @State private var loaded = false
    @State private var failed = false
    @State private var savingError = false
    @State private var discard = false
    @State private var overlap = false
    @State private var reminderDenied = false
    // The first saved shift or a checked sample payslip earns one offer.
    @State private var earnedOffer = false
    @State private var offerReady = false
    @State private var checkedSample = false

    private var book: Timecard { sample ?? card }
    private var week: Week { book.week(at: anchor) }
    private var firstRun: Bool { sample == nil && card.needsFirstShift }

    #if DEBUG && targetEnvironment(simulator)
    private var previewReturn: Bool { ProcessInfo.processInfo.arguments.contains { $0 == "--preview-return" || $0 == "--preview-limit" } }
    private var previewDay: Date {
        Civil.calendar.date(from: DateComponents(year: 2026, month: 12, day: 17))!
    }
    #endif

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
            .sheet(item: $panel, onDismiss: {
                if returningToMyHours { exitSample() }
                if earnedOffer {
                    earnedOffer = false
                    offerReady = true
                }
            }) { active in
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
                    Preferences(card: book, anchor: anchor, initialRate: firstRun ? firstPrice : nil, save: commit)
                case .report:
                    ReportSheet(card: book, week: week, exitSample: leaveSampleSheet, save: commit)
                case .trends:
                    ProGate(pitch: ProCatalog.trends) {
                        PayTrendsSheet(card: book, anchor: anchor, exitSample: leaveSampleSheet) { date in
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
                    ClockPicker(card: book) { job in
                        panel = nil
                        begin(rate: job?.rate ?? card.rules.rate, job: job?.name ?? "")
                    }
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
            VStack(spacing: 16) {
                HStack(spacing: 4) {
                    Image(systemName: "clock.badge.checkmark.fill")
                        .font(.title2).foregroundStyle(Color.evergreen).accessibilityHidden(true)
                    Text("ClockMark").font(.title2.bold()).foregroundStyle(Color.deck)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    ProInfoButton(compact: true)
                    Button { panel = .rules } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                    }.accessibilityLabel("Pay rules and jobs")
                }
                if firstRun {
                    FirstShift(price: $firstPrice, california: Binding(
                        get: { card.rules.basis == .california },
                        set: { card.rules.basis = $0 ? .california : .weekly }
                    ), start: { begin(rate: $0) }, log: {
                        let draft = card.manualEntry(on: Civil.today, rate: Civil.rate(firstPrice) ?? 0)
                        panel = .shift(draft, review: nil)
                    }, explore: {
                        anchor = Civil.today
                        sample = Timecard.example(at: anchor)
                    })
                    if !card.jobs.isEmpty {
                        Button("Clock in with a saved job") { panel = .clock }
                            .frame(minHeight: 44)
                    }
                } else {
                    weeklyDesk
                }
            }.padding(.horizontal, 18).padding(.bottom, 30)
        }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .proFirstOffer(ready: $offerReady, pitch: checkedSample ? nil : ProCatalog.firstShift)
    }

    @ViewBuilder private var weeklyDesk: some View {
        if sample == nil { tracker }
        weekDetails
        shiftLog
        if sample == nil && !card.shifts.isEmpty {
            let count = card.loggedWeeks(endingAt: anchor, count: 12)
            if store.rights.unlocked || count >= 2 {
                trendsLink(weeks: count)
            }
        }
        Text("\(week.rules.description)  ·  Estimated in USD before deductions")
            .multilineTextAlignment(.center).font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var weekDetails: some View {
        if sample != nil {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Sample week").font(.subheadline.bold())
                    Spacer()
                    Button("Exit sample", action: exitSample).bold()
                }
                if week.cents == 133_000, week.overtime == 300, book.receipts?.isEmpty != false {
                    Text("Tap “Compare your payslip” below. Enter $1,260 gross to see what went wrong.")
                        .font(.caption)
                }
            }.padding(12).background(Color.grass, in: RoundedRectangle(cornerRadius: 12))
        }
        weekPicker
        if !week.rows.isEmpty {
            WeeklyPanel(week: week) { day in
                panel = .shift(book.manualEntry(on: day, rate: book.rules.rate), review: nil)
            }
            if card.timer != nil {
                Text("Weekly totals include saved shifts only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button { panel = .report } label: {
                GrossCheckLine(card: book, week: book.payPeriod(at: anchor))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var shiftLog: some View {
        HStack {
            Text("Shift log").font(.title3.bold())
            Spacer()
            Button {
                let day = book.entryDay(inWeekOf: anchor, today: Civil.today)
                panel = .shift(book.manualEntry(on: day, rate: book.rules.rate), review: nil)
            } label: {
                Label("Add shift", systemImage: "plus").font(.subheadline.bold())
                    .padding(.horizontal, 12).frame(minHeight: 44)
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
                Label(book.isSample ? "View sample report" : (book.rules.payWeeks == 2 ? "Sign and share this pay period" : "Sign and share this week"),
                      systemImage: book.isSample ? "doc.text" : "signature")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
            }.buttonStyle(.bordered)
            Button("Repeat shifts or copy last week") { panel = .repeatShift }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 40)
        }
    }

    private func trendsLink(weeks: Int) -> some View {
        Button { panel = .trends } label: {
            HStack(spacing: 12) {
                Image(systemName: "chart.bar.fill").foregroundStyle(Color.evergreen)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pay trends").font(.subheadline.bold())
                    Text(weeks > 1 ? "Compare hours and gross across \(weeks) logged weeks." : "View up to 12 weeks of hours and pay.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if store.rights.unlocked {
                    Image(systemName: "chevron.right").font(.caption.bold())
                } else {
                    Text("Pro").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.grass, in: Capsule())
                }
            }
            .multilineTextAlignment(.leading).foregroundStyle(Color.deck)
            .padding(15).background(.white, in: RoundedRectangle(cornerRadius: 17))
        }.buttonStyle(.plain)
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
            Text("No saved shifts this week").font(.headline)
            if card.timer != nil {
                Text("Review and save your timer to add it to the week it started.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if !book.shifts.isEmpty {
                Button("Repeat shifts or copy last week") { panel = .repeatShift }
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
            if week.first != Civil.start(Civil.today, sunday: book.rules.sunday) {
                Button("Return to this week") { anchor = Civil.today }
            }
        }.frame(maxWidth: .infinity).padding(20)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var tracker: some View {
        if let timer = card.timer {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: timer.pausedAt == nil ? "record.circle" : "pause.circle")
                        .accessibilityHidden(true)
                    Text(timer.pausedAt == nil ? "ON SHIFT" : "UNPAID BREAK")
                        .tracking(1).font(.caption.bold())
                    Spacer()
                    Menu {
                        Button(role: .destructive) { discard = true } label: {
                            Label("Discard timer", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("Timer options")
                }.foregroundStyle(Color.grass)
                TimerReadout(card: card, timer: timer)
                reminderMenu(timer)
                HStack(spacing: 10) {
                    Button {
                        var updated = card
                        updated.timer?.toggle(at: Date())
                        if !commit(updated) { savingError = true }
                    } label: {
                        Text(timer.pausedAt == nil ? "Break" : "Resume")
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button { reviewTimer(timer) } label: {
                        Text("Stop & review").foregroundStyle(Color.deck)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.grass, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .font(.subheadline.bold()).buttonStyle(.plain)
            }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18)
                .foregroundStyle(.white).background(Color.deck, in: RoundedRectangle(cornerRadius: 22))
        } else {
            TimelineView(.everyMinute) { context in
                idleActions(shortcuts(at: context.date))
            }
        }
    }

    private func reminderMenu(_ timer: Running) -> some View {
        let hours = card.rules.clockOutAfter
        return Menu {
            ForEach(ClockOutReminder.choices, id: \.self) { choice in
                Button("\(choice) hours after clock-in") { remind(after: choice) }
                    .disabled(timer.started.addingTimeInterval(Double(choice) * 3600) <= Date())
            }
            if hours != nil { Button("No reminder") { setReminder(nil) } }
        } label: {
            Label(hours.map { "Reminder \($0) h after clock-in" } ?? "Remind me to clock out",
                  systemImage: hours == nil ? "bell" : "bell.fill")
                .font(.footnote.bold()).frame(minHeight: 44)
        }
        .foregroundStyle(Color.grass)
        .alert("Notifications are off", isPresented: $reminderDenied) { Button("OK") {} } message: {
            Text("Allow notifications for ClockMark in the Settings app, then set the reminder again.")
        }
    }

    private func remind(after hours: Int) {
        Task { @MainActor in
            if await ClockOutReminder.allowed() { setReminder(hours) } else { reminderDenied = true }
        }
    }

    private func setReminder(_ hours: Int?) {
        var updated = card
        updated.rules.clockOutAfter = hours
        if !commit(updated) { savingError = true }
    }

    private func shortcuts(at now: Date) -> ShiftShortcuts {
        #if DEBUG && targetEnvironment(simulator)
        if previewReturn {
            return card.shortcuts(at: previewDay.addingTimeInterval(18 * 3600), zone: Civil.calendar.timeZone)
        }
        #endif
        return card.shortcuts(at: now)
    }

    private func idleActions(_ options: ShiftShortcuts) -> some View {
        VStack(spacing: 0) {
            if let job = options.profile {
                HStack(spacing: 10) {
                    Button { begin(rate: job.rate, job: job.name) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill").accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Clock in · \(Civil.money(job.rate))/h").font(.headline)
                                Text(job.name).font(.subheadline).lineLimit(2)
                            }
                        }.multilineTextAlignment(.leading)
                            .padding(12).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .background(Color.grass, in: RoundedRectangle(cornerRadius: 15))
                            .foregroundStyle(Color.deck)
                    }
                    Button { panel = .clock } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.left.arrow.right").accessibilityHidden(true)
                            Text("Jobs").font(.caption.bold())
                        }.frame(minWidth: 56, minHeight: 56)
                    }.foregroundStyle(Color.evergreen).accessibilityLabel("Choose a different job")
                }.padding(8)
            } else {
                Button {
                    if card.jobs.isEmpty { begin(rate: card.rules.rate) }
                    else { panel = .clock }
                } label: {
                    Label(card.jobs.isEmpty ? "Clock in now · \(Civil.money(card.rules.rate))/h" : "Choose a job to clock in",
                          systemImage: "play.fill").font(.headline)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.grass, in: RoundedRectangle(cornerRadius: 17))
                        .foregroundStyle(Color.deck)
                }
            }
            if let draft = options.draft {
                Button {
                    ReviewMilestone.cancel.send(())
                    panel = .shift(draft, review: nil)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.title3).foregroundStyle(Color.evergreen).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Copy hours to \(Civil.label(draft.day))")
                                .font(.subheadline.bold())
                            Text("\(draft.timeLabel) · \(draft.pause) min break")
                                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            Text((draft.job.isEmpty ? "" : "\(draft.job) · ") + Civil.money(draft.rate) + "/h")
                                .font(.caption).foregroundStyle(Color.evergreen)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.leading).padding(14).contentShape(Rectangle())
                }
                .accessibilityHint("Opens an editable shift. No hours are added until you save.")
            }
        }.buttonStyle(.plain).foregroundStyle(Color.deck)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
    }

    private func reviewTimer(_ timer: Running) {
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
    }

    private func leaveSampleSheet() {
        guard sample != nil else { return }
        returningToMyHours = true
        panel = nil
    }

    private func exitSample() {
        returningToMyHours = false
        if sample?.receipts?.isEmpty == false {
            checkedSample = true
            offerReady = true
        }
        sample = nil
        anchor = Civil.today
    }

    private func load() {
        #if DEBUG && targetEnvironment(simulator)
        if previewReturn {
            let warehouse = Job(name: "Warehouse A", rate: 2800)
            let shop = Job(name: "Shop floor", rate: 2400)
            anchor = previewDay
            card = Timecard(shifts: [
                Shift(day: Civil.day(anchor, plus: -3), start: 480, end: 990, pause: 30, rate: shop.rate, job: shop.name),
                Shift(day: Civil.day(anchor, plus: -2), start: 510, end: 960, pause: 30, rate: warehouse.rate, job: warehouse.name),
                Shift(day: Civil.day(anchor, plus: -1), start: 480, end: 990, pause: 30, rate: warehouse.rate, job: warehouse.name)
            ], jobs: [warehouse, shop])
            if ProcessInfo.processInfo.arguments.contains("--preview-limit") {
                // A two-week payslip that left out the overtime premium.
                card = Timecard.example(at: Civil.day(anchor, plus: -7)).ownCopy()
                card.shifts += Timecard.example(at: anchor).shifts
                card.rules.payWeeks = 2
                card.rules.periodStart = Civil.day(anchor, plus: -7)
                card.recordGross(252_000, week: card.payPeriod(at: anchor), job: nil)
                panel = .report
            }
            loaded = true
            return
        }
        #endif
        do {
            card = try LocalCard.read()
            if FileManager.default.fileExists(atPath: try LocalCard.file().path) {
                firstPrice = Civil.decimal(card.rules.rate)
            }
            failed = false
            loaded = true
        } catch { failed = true }
    }
    private func commit(_ next: Timecard) -> Bool {
        if sample != nil { sample = next; return true }
        let first = card.shifts.isEmpty
        #if DEBUG && targetEnvironment(simulator)
        if previewReturn { card = next; return true }
        #endif
        do {
            try LocalCard.save(next)
            let addedWork = next.addsWork(to: card)
            card = next
            firstPrice = Civil.decimal(next.rules.rate)
            ClockOutReminder.sync(next)
            if addedWork {
                ReviewMilestone.record()
                if first && next.shifts.count == 1 {
                    checkedSample = false
                    earnedOffer = true
                }
            }
            return true
        } catch { return false }
    }
    private func begin(rate: Int, job: String = "") {
        guard card.timer == nil else { return }
        guard let next = card.clockingIn(rate: rate, job: job) else {
            overlap = true
            return
        }
        if commit(next) {
            ReviewMilestone.cancel.send(())
            anchor = Civil.today
        } else { savingError = true }
    }
}

private struct TimerReadout: View {
    let card: Timecard
    let timer: Running

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let seconds = timer.elapsed(at: now)
            VStack(alignment: .leading, spacing: 8) {
                Text(String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .accessibilityLabel("\(seconds / 3600) hours, \((seconds / 60) % 60) minutes, \(seconds % 60) seconds paid")
                    .accessibilityAddTraits(.updatesFrequently)
                if !timer.job.isEmpty { Text(timer.job).font(.subheadline.bold()) }
                Text("\(Civil.money(timer.rate))/h · Started \(timer.started.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(.white.opacity(0.85))
                Divider().overlay(.white.opacity(0.2))
                if timer.draft(at: now).requiresCorrection {
                    Text("Review this timer to correct its hours. Each shift must be under 24 hours.")
                        .font(.footnote)
                } else if let estimate = card.liveEstimate(at: now) {
                    LabeledContent("Est. gross", value: Civil.money(estimate.cents))
                        .font(.headline.monospacedDigit()).foregroundStyle(Color.grass)
                    if estimate.overtime > 0 {
                        Text("\(Civil.duration(estimate.overtime)) of overtime included").font(.footnote)
                    }
                } else {
                    Text(seconds < 60 ? "Gross pay appears after one paid minute." : "Review your hours to resolve a time conflict.")
                        .font(.footnote)
                }
            }
        }
    }
}

private struct FirstShift: View {
    @Binding var price: String
    @Binding var california: Bool
    let start: (Int) -> Void
    let log: () -> Void
    let explore: () -> Void
    @FocusState private var typing: Bool
    private var rate: Int? { Civil.rate(price) }
    private var invalid: Bool { !price.isEmpty && rate == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FIRST SHIFT").font(.caption.bold()).tracking(1.4)
                            .foregroundStyle(Color.grass)
                        Text("Your hourly rate").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 0)
                    dial
                }
                HStack(spacing: 8) {
                    Text("$").foregroundStyle(Color.evergreen)
                    TextField("0.00", text: $price)
                        .keyboardType(.decimalPad).focused($typing)
                        .accessibilityLabel("Hourly rate in US dollars")
                    Text("USD / hr").font(.subheadline.bold())
                }.font(.title.monospacedDigit().bold()).foregroundStyle(Color.deck)
                    .padding(.horizontal, 16).frame(minHeight: 64)
                    .background(.white, in: RoundedRectangle(cornerRadius: 15))
                    .contentShape(Rectangle()).onTapGesture { typing = true }
                if invalid {
                    Text("Enter $0.01 to $9,999.99 with up to two decimals.")
                        .font(.callout).foregroundStyle(Color.grass)
                }
                Toggle(isOn: $california) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("I work in California").font(.subheadline.bold())
                        Text(california ? "Overtime after 8 h a day or 40 h a week. Double time after 12 h." :
                                "Overtime after 40 h a week. You can change it later.")
                            .font(.footnote).foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.tint(Color.grass).environment(\.colorScheme, .dark)
                Button {
                    guard let rate else { typing = true; return }
                    typing = false
                    start(rate)
                } label: {
                    Label("Clock in now", systemImage: "play.fill")
                        .font(.headline).foregroundStyle(Color.deck)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.grass, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
                    .accessibilityHint(rate == nil ? "Moves to the hourly rate." : "Starts the timer and saves your hourly rate.")
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white).background(Color.deck, in: RoundedRectangle(cornerRadius: 24))

            Button {
                typing = false
                log()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.plus").font(.title2).foregroundStyle(Color.evergreen)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Log a finished shift").font(.headline)
                        Text("Enter times and breaks, then review gross pay.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }.multilineTextAlignment(.leading).foregroundStyle(Color.deck)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain)

            Button {
                typing = false
                explore()
            } label: {
                Label("Find the missing $70 in a sample payslip", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            }
            Text("Sample shifts stay separate. Your hours stay on this device.")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { typing = false }
            }
        }
    }

    private var dial: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: 6)
            Circle().trim(from: 0, to: 8.0 / 12)
                .stroke(Color.grass, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ForEach(0..<12, id: \.self) { mark in
                Capsule().frame(width: 2, height: mark % 3 == 0 ? 6 : 3)
                    .offset(y: -21).rotationEffect(.degrees(Double(mark) * 30))
            }
            Capsule().frame(width: 3, height: 17).offset(y: -8)
                .rotationEffect(.degrees(240))
            Circle().fill(Color.grass).frame(width: 7, height: 7)
        }.frame(width: 62, height: 62).padding(3).accessibilityHidden(true)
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
                    .lineLimit(1).minimumScaleFactor(0.7)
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
