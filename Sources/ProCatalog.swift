import SwiftUI

enum ProCatalog {
    static let app = "ClockMark"
    static let id = "com.keremsekerci.clockmark.pro"
    static let symbol = "chart.bar.fill"
    static let title = "Reports and trends"
    static let headline = "Put your hours on paper."
    static let lead = "Send a signed weekly timesheet and see how your pay moves."
    static let points = ["Share weekly PDF and CSV timesheets.", "Add your signature to the PDF.", "Compare 4, 8 or 12 weeks by job."]
    static let nextStep = "Open a weekly report to share it, or Pay trends below the log."
    static let free = "Shift tracking, overtime rules, payslip checks and report previews."
    static let data = "Shifts, pay settings and saved payslips are stored locally. Reports may contain pay details. A signature is used only for the requested PDF. Review each export before sharing."
    static let spanishPoints = points
    static let spanishTitle = title
    static let spanishHeadline = headline
    static let spanishLead = lead
    static let spanishNextStep = nextStep
    static let spanishFree = free
    static let spanishData = data
    static let privacyURL = "https://keremsek99-wq.github.io/privacy/clockmark.html"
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
