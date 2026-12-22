import SwiftUI

enum ProCatalog {
    static let app = "ClockMark"
    static let id = "com.keremsekerci.clockmark.pro"
    static let symbol = "doc.text.magnifyingglass"
    static let title = "Payslip check"
    static let headline = "Find out why your pay is off."
    static let lead = "ClockMark compares your payslip with your own hours and looks for the cause."
    static let points = ["See possible reasons for a gap in your pay.", "Share signed PDF and CSV timesheets.", "Compare 4, 8 or 12 weeks by job."]
    static let nextStep = "Open a report and enter the gross amount from your payslip."
    static let free = "Shift tracking, overtime rules, payslip comparison, report previews and backups."
    static let data = "Shifts, pay settings and saved payslips are stored locally. A backup file leaves your phone only when you save or share it. Reports may contain pay details. A signature is used only for the requested PDF. Review each export before sharing."
    static let spanishPoints = points
    static let spanishTitle = title
    static let spanishHeadline = headline
    static let spanishLead = lead
    static let spanishNextStep = nextStep
    static let spanishFree = free
    static let spanishData = data
    static let privacyURL = "https://keremsek99-wq.github.io/privacy/clockmark.html"
    static let ink = Color.deck

    static let firstShift = ProPitch(headline: "Ready for payday.",
                                     lead: "Your first shift is saved. When your payslip arrives, Pro helps you find out why the amount is off.")
    static let sharing = ProPitch(headline: "Send this timesheet.",
                                  lead: "Pro shares your report as a PDF or CSV, with your signature if you add one.")
    static let trends = ProPitch(headline: "Compare your weeks.",
                                 lead: "Pro shows hours and pay across 4, 8 or 12 weeks, for every job.")
    static func gap(_ count: Int) -> ProPitch {
        ProPitch(headline: "See why your pay is off.",
                 lead: count == 1 ? "Your hours point to 1 possible reason. Pro shows it with the amount." :
                    "Your hours point to \(count) possible reasons. Pro shows each one with the amount.")
    }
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
    @State private var math = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ExampleLabel(caption: "Sample · 45 hours at $28")
            LabeledContent("Your hours", value: "$1,330")
            LabeledContent("Payslip", value: "$1,260")
            LabeledContent("Difference", value: "−$70").font(.title3.bold())
            Divider().overlay(Color.white.opacity(0.35))
            Label("Overtime paid at the regular rate", systemImage: "lightbulb.fill")
                .font(.subheadline.bold()).foregroundStyle(ProCatalog.accent)
            if math {
                Text("5 overtime hours × $14 extra = $70").font(.footnote)
            }
            ExampleToggle(label: math ? "Hide the math" : "Show the math") { math.toggle() }
        }.monospacedDigit()
    }
}
