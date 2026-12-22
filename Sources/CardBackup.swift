import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

/// A plain copy of the saved timecard. It leaves the device only when shared.
struct CardBackup: Transferable {
    let card: Timecard

    /// A running timer would keep counting inside the file, so it stays out.
    var contents: Timecard {
        var copy = card
        copy.timer = nil
        return copy
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (backup: CardBackup) in
            try JSONEncoder().encode(backup.contents)
        }
        .suggestedFileName("ClockMark-Backup.json")
    }
}

struct BackupSection: View {
    let saved: Timecard
    let restore: (Timecard) -> Bool
    @State private var choosing = false
    @State private var pending: Timecard?
    @State private var trouble: String?

    private func count(_ shifts: Int) -> String { shifts == 1 ? "1 shift" : "\(shifts) shifts" }

    var body: some View {
        Section {
            ShareLink(item: CardBackup(card: saved), preview: SharePreview("ClockMark-Backup.json")) {
                Label("Save a backup file", systemImage: "square.and.arrow.up")
            }.disabled(saved.shifts.isEmpty && saved.jobs.isEmpty)
            Button {
                trouble = nil
                pending = nil
                choosing = true
            } label: {
                Label("Restore from a backup", systemImage: "arrow.counterclockwise")
            }
            .disabled(saved.timer != nil)
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    pending = try LocalCard.decode(Data(contentsOf: url))
                } catch { trouble = "This file is not a ClockMark backup. Your hours have not changed." }
            }
            // Confirm in place. A dialog opened from the file picker can block the picker from closing.
            if let pending {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Replace the hours on this phone?").font(.headline)
                    Text("This phone has \(count(saved.shifts.count)). Save a backup first if you need them.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Replace with \(count(pending.shifts.count))", role: .destructive) {
                    if !restore(pending) { trouble = "Could not save the backup. Your hours have not changed." }
                }
                Button("Keep my hours") { self.pending = nil }
            }
            if let trouble { Text(trouble).font(.callout).foregroundStyle(.red) }
        } header: { Text("Backup") } footer: {
            Text(saved.timer == nil ? "The file holds your shifts, rates and payslip amounts. Save it to Files or iCloud Drive before you change phones." : "Clock out before you restore a backup. A running timer is not part of the file.")
        }
    }
}
