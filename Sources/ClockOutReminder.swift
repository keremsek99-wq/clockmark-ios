import Foundation
import UserNotifications

/// One local notification for a running timer. Nothing leaves the phone.
enum ClockOutReminder {
    static let id = "clockmark.clockout"
    static let choices = [4, 6, 8, 10, 12]

    static func date(for card: Timecard, now: Date) -> Date? {
        guard !card.isSample, let timer = card.timer, let hours = card.rules.clockOutAfter else { return nil }
        let date = timer.started.addingTimeInterval(Double(hours) * 3600)
        return date > now ? date : nil
    }

    static func allowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Called after each save, so stopping or discarding the timer also clears it.
    static func sync(_ card: Timecard, now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let date = date(for: card, now: now), let hours = card.rules.clockOutAfter else { return }
        let content = UNMutableNotificationContent()
        content.title = "Still on shift?"
        content.body = "You clocked in \(hours) hours ago. Clock out to keep your hours right."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
