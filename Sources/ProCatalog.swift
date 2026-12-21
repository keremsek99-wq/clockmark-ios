import SwiftUI

enum ProCatalog {
    static let app = "ClockMark"
    static let id = "com.keremsekerci.clockmark.pro"
    static let symbol = "chart.bar.fill"
    static let title = "Pay trends"
    static let headline = "See where pay changed."
    static let lead = "Compare hours and estimated gross pay before checking a payslip."
    static let points = ["Switch between 4, 8 and 12 weeks.","Check overtime and payslips by job.","Export weekly totals as a CSV."]
    static let nextStep = "Save a shift, then open Pay trends below the weekly log."
    static let free = "Shift tracking, overtime rules, payslip checks and weekly reports."
    static let data = "Shifts, pay settings and saved payslips are stored locally. Reports may contain pay details. A signature is used only for the requested PDF. Review each export before sharing."
    static let spanishPoints = ["Compare 4, 8 or 12 weeks.", "Check overtime and matching payslips by job.", "Export a weekly CSV summary without employee names."]
    static let ink = Color.deck
    static let accent = Color.grass
}

private struct ExampleLabel: View {
    let caption: String
    var body: some View {
        Text(caption.uppercased()).font(.caption.bold()).tracking(0.6)
            .foregroundStyle(.white.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ExampleToggle: View {
    let label: String
    let change: () -> Void
    var body: some View {
        Button(action: change) {
            Label(label, systemImage: "arrow.left.arrow.right")
                .font(.subheadline.bold()).padding(.horizontal, 13).frame(minHeight: 44)
                .foregroundStyle(ProCatalog.ink).background(Color.white, in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct ProExample: View {
    let es: Bool
    @State private var gross = true
    private let hours = [30, 35, 32, 40]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ExampleLabel(caption: "Sample · 4 weeks at $20/hr")
            Text(gross ? "$800 estimated gross" : "40 hours this week")
                .font(.title3.bold()).monospacedDigit()
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(hours.indices, id: \.self) { index in
                    let h = hours[index]
                    VStack(spacing: 5) {
                        Text(gross ? "$\(h * 20)" : "\(h)h")
                            .font(.caption.bold()).monospacedDigit()
                        RoundedRectangle(cornerRadius: 5)
                            .fill(index == 3 ? ProCatalog.accent : Color.white.opacity(0.45))
                            .frame(height: CGFloat(h))
                            .accessibilityHidden(true)
                    }.accessibilityElement(children: .combine)
                     .accessibilityLabel("Week \(index + 1), \(h) hours, \(h * 20) dollars")
                }
            }
            ExampleToggle(label: gross ? "Show hours" : "Show estimated pay") { gross.toggle() }
        }
    }
}
