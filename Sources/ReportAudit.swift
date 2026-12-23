import SwiftUI
import PDFKit

struct ReportSheet: View {
    let week: Week
    let exitSample: () -> Void
    let save: (Timecard) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var card: Timecard
    @State private var job: String?
    @State private var editingGross = false
    @State private var includeGross = true
    @State private var strokes: [[CGPoint]] = []
    @State private var export: PreparedTimesheet?
    @State private var error = false

    init(card: Timecard, week: Week, exitSample: @escaping () -> Void, save: @escaping (Timecard) -> Bool) {
        _card = State(initialValue: card)
        self.week = card.payPeriod(at: week.first)
        self.exitSample = exitSample
        self.save = save
    }

    private var report: TimesheetReport {
        TimesheetReport(week: week, job: job, card: card)
    }

    var body: some View {
        let current = report
        NavigationStack {
            Form {
                Section {
                    Picker("Include", selection: $job) {
                        Text("All jobs").tag(nil as String?)
                        ForEach(week.jobs, id: \.self) { name in
                            Text(name.isEmpty ? "Unassigned shifts" : "Job · \(name)").tag(Optional(name))
                        }
                    }
                    .pickerStyle(.menu)
                    ReportTotals(week: current.week)
                } header: {
                    Text(week.title)
                } footer: {
                    Text(week.rules.description + (week.mixedRates && week.overtime > 0 && week.rules.shiftRateOvertime != true ?
                                                   " · Overtime uses the weighted average of your rates" : "") + (job == nil ? "" : " · Assigned overtime stays with each shift."))
                }
                payCheck(current)
                if week.isSample {
                    Section {
                        Text("Try a different job or compare sample gross pay. Signing and exporting are available for your own hours.")
                            .font(.subheadline)
                    }
                } else {
                    Section {
                        ReportSignature(strokes: $strokes)
                    } header: {
                        Text("Worker signature · Optional")
                    } footer: {
                        Text("Only the next PDF includes your signature. A new selection or pay change clears it.")
                    }
                }
            }
            .navigationTitle(week.isSample ? "Sample report" : (week.weeks == 2 ? "Two-week report" : "Weekly report"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if week.isSample { exitSample() } else { prepare() }
                } label: {
                    Label(week.isSample ? "Exit sample and log my hours" : "Preview PDF & CSV",
                          systemImage: week.isSample ? "clock" : "doc.text.magnifyingglass")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 37)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!week.isSample && current.week.rows.isEmpty)
                .padding(.horizontal).padding(.vertical, 8).background(.bar)
            }
            .onChange(of: job) { _, _ in strokes.removeAll() }
            .onChange(of: includeGross) { _, _ in strokes.removeAll() }
            .sheet(isPresented: $editingGross) {
                GrossEntry(report: current, previous: card.receipt(week: week, job: job)?.cents, commit: commit)
            }
            .sheet(item: $export) { item in
                TimesheetPreview(item: item)
            }
            .alert("Could not prepare the report", isPresented: $error) {
                Button("OK") {}
            } message: {
                Text("Check device storage and try again.")
            }
        }
    }

    private func payCheck(_ selection: TimesheetReport) -> some View {
        Section {
            LabeledContent("Estimated gross", value: Civil.money(selection.week.cents))
                .font(.headline.monospacedDigit())
            if let cents = selection.actual, let delta = selection.delta {
                LabeledContent("Gross entered", value: Civil.money(cents)).monospacedDigit()
                LabeledContent("Difference") {
                    Text(TimesheetReport.signed(delta))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(delta < 0 ? Color.red : Color.evergreen)
                }
                if delta != 0 {
                    PayReasonList(reasons: PayExplainer.reasons(card: card, period: week, job: job, actual: cents),
                                  isSample: week.isSample)
                }
                if !week.isSample { Toggle("Include comparison in files", isOn: $includeGross) }
            } else if selection.check == .stale {
                Label("Hours or pay changed. Check your payslip again.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button(selection.check == .missing ? "Enter gross" : "Edit gross") { editingGross = true }
        } header: {
            Text("Pay check · USD")
        } footer: {
            if week.isSample && selection.delta == nil {
                Text("Try a sample amount. It clears when you exit the sample.")
            } else if let delta = selection.delta {
                Text(delta == 0 ? "Your gross matches the estimate." :
                    "The amount entered is \(Civil.money(abs(delta))) \(delta < 0 ? "below" : "above") the estimate.")
            } else {
                Text("Compare gross pay before deductions for this selection. Only confirmed payslip amounts can appear in your files.")
            }
        }
    }

    private func commit(_ cents: Int?) -> Bool {
        var next = card
        next.recordGross(cents, week: week, job: job)
        guard save(next) else { return false }
        card = next
        strokes.removeAll()
        return true
    }

    @MainActor private func prepare() {
        guard !week.isSample else { return }
        let snapshot = TimesheetReport(week: week, job: job, card: card, includeGross: report.actual == nil || includeGross)
        guard !snapshot.week.rows.isEmpty else { return }
        do {
            export = try PreparedTimesheet(report: snapshot, strokes: strokes)
            strokes.removeAll()
        } catch {
            self.error = true
        }
    }
}

private struct ReportTotals: View {
    let week: Week

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 11) {
            GridRow {
                stat("Paid", Civil.duration(week.paid))
                stat("Unpaid breaks", Civil.duration(week.unpaid))
            }
            GridRow {
                stat("Regular", Civil.duration(week.regular))
                stat("Overtime", Civil.duration(week.overtime))
            }
            if week.double > 0 {
                GridRow { stat("Double time · Included in overtime", Civil.duration(week.double)).gridCellColumns(2) }
            }
        }
    }

    private func stat(_ label: String, _ amount: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(amount).font(.subheadline.monospacedDigit().bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct GrossEntry: View {
    let report: TimesheetReport
    let previous: Int?
    let commit: (Int?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var clearing = false
    @State private var error = false
    @FocusState private var typing: Bool

    init(report: TimesheetReport, previous: Int?, commit: @escaping (Int?) -> Bool) {
        self.report = report
        self.previous = previous
        self.commit = commit
        _input = State(initialValue: previous.map { Civil.decimal($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(report.week.title) {
                    Text(report.scope).font(.headline)
                    LabeledContent("Estimated gross", value: Civil.money(report.week.cents))
                }
                Section {
                    LabeledContent("Payslip gross (USD)") {
                        TextField("0.00", text: $input).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).focused($typing)
                            .accessibilityLabel("Gross pay before deductions")
                    }
                    if let amount = Civil.gross(input) {
                        LabeledContent("Difference", value: TimesheetReport.signed(amount - report.week.cents))
                            .font(.headline.monospacedDigit())
                    } else if !input.isEmpty {
                        Text("Enter 0 to 999999999.99 without thousands separators.")
                            .font(.callout).foregroundStyle(.red)
                    }
                } footer: {
                    Text(report.week.isSample ? "Try a sample payslip amount. It clears when you exit the sample." :
                            "Use the gross amount before deductions for the selected week and jobs. Enter zero only when the gross amount is zero.")
                }
                if previous != nil {
                    Button("Clear gross", role: .destructive) { typing = false; clearing = true }
                }
            }
            .navigationTitle(report.week.isSample ? "Sample payslip" : (previous == nil ? "Enter gross" : "Edit gross"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(report.check == .stale ? "Confirm" : "Save") {
                        if let cents = Civil.gross(input) { apply(cents) }
                    }.disabled(Civil.gross(input) == nil)
                }
            }
            .onAppear { typing = true }
            .confirmationDialog("Clear this selection’s gross amount?", isPresented: $clearing, titleVisibility: .visible) {
                Button("Clear gross", role: .destructive) { apply(nil) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Could not save gross pay", isPresented: $error) { Button("OK") {} }
        }
    }

    private func apply(_ cents: Int?) {
        if commit(cents) { dismiss() } else { error = true }
    }
}

private struct ReportSignature: View {
    @Binding var strokes: [[CGPoint]]
    @State private var drawing: [CGPoint] = []

    var body: some View {
        Canvas { c, size in
            for line in strokes + [drawing] {
                var path = Path()
                for (i, p) in line.enumerated() {
                    let v = CGPoint(x: p.x * size.width, y: p.y * size.height)
                    if i == 0 { path.move(to: v) } else { path.addLine(to: v) }
                }
                c.stroke(path, with: .color(.primary), lineWidth: 2)
            }
        }
        .accessibilityHidden(true)
        .overlay {
            SignatureTouch(add: { drawing.append($0) }, finish: {
                if drawing.count > 1 { strokes.append(drawing) }
                drawing.removeAll()
            })
        }
        .aspectRatio(218.0 / 69.0, contentMode: .fit)
        Button("Clear signature") { strokes.removeAll(); drawing.removeAll() }
            .disabled(strokes.isEmpty && drawing.isEmpty)
    }
}

/// Takes the finger at touch-down, so the form behind it cannot scroll and
/// swallow part of a signature.
private struct SignatureTouch: UIViewRepresentable {
    let add: (CGPoint) -> Void
    let finish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(add: add, finish: finish) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Draw your signature"
        view.accessibilityTraits = .allowsDirectInteraction
        let touch = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.draw(_:)))
        touch.minimumPressDuration = 0
        touch.allowableMovement = .greatestFiniteMagnitude
        view.addGestureRecognizer(touch)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.add = add
        context.coordinator.finish = finish
    }

    @MainActor final class Coordinator: NSObject {
        var add: (CGPoint) -> Void
        var finish: () -> Void
        init(add: @escaping (CGPoint) -> Void, finish: @escaping () -> Void) {
            self.add = add
            self.finish = finish
        }

        @objc func draw(_ touch: UILongPressGestureRecognizer) {
            guard let view = touch.view else { return }
            switch touch.state {
            case .began, .changed:
                let point = touch.location(in: view)
                add(CGPoint(x: min(1, max(0, point.x / max(1, view.bounds.width))),
                            y: min(1, max(0, point.y / max(1, view.bounds.height)))))
            case .ended, .cancelled, .failed:
                finish()
            default:
                break
            }
        }
    }
}

private struct TimesheetPreview: View {
    let item: PreparedTimesheet
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ProAccess
    @State private var showCSV = false
    @State private var paywall = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Format", selection: $showCSV) {
                    Text("PDF").tag(false)
                    Text("CSV").tag(true)
                }
                .pickerStyle(.segmented)
                .padding()
                if showCSV {
                    ScrollView([.vertical, .horizontal]) {
                        Text(item.csvText).textSelection(.enabled).font(.system(.caption, design: .monospaced))
                            .fixedSize().padding()
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    PDFSurface(bytes: item.pdfData)
                }
                if store.rights.unlocked {
                    ShareLink(item: showCSV ? item.files[1] : item.files[0]) {
                        Label(showCSV ? "Share CSV" : "Share PDF", systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 37)
                    }
                    .buttonStyle(.borderedProminent).padding()
                } else {
                    Button { paywall = true } label: {
                        Label(showCSV ? "Share CSV · Pro" : "Share PDF · Pro", systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 37)
                    }
                    .buttonStyle(.borderedProminent).padding()
                    .sheet(isPresented: $paywall) { ProPaywall(pitch: ProCatalog.sharing) }
                }
            }
            .navigationTitle("Report preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { item.remove(); dismiss() }
                }
            }
        }
    }
}

private struct PDFSurface: UIViewRepresentable {
    let bytes: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(data: bytes)
        view.autoScales = true
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
