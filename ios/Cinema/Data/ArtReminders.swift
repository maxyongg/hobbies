import Foundation
import UserNotifications

/// A reminder a week before an exhibition on Want to See closes, at 10 am Singapore time: one
/// per show, scheduled on this iPhone (the list never leaves it), moved if the closing date
/// changes, and taken away with the show or when Want to See notifications are switched off.
/// A show added less than a week before it closes gets none (Closing Soon shows it).
enum ArtReminders {
    static let prefix = "art-close-"

    struct Reminder: Equatable {
        var id: String
        var date: Date
        var title: String
        var body: String
    }

    /// 10 am a week before `closes`; nil once that's past.
    static func date(closes: String, now: Date = Date()) -> Date? {
        guard SGT.date(fromDay: closes) != nil,
              let fire = SGT.date(fromStamp: "\(ArtDay.add(-7, to: closes))T10:00"), fire > now else { return nil }
        return fire
    }

    /// The reminders the list calls for, with each show's latest dates when a site still lists it.
    @MainActor
    static func plan(personal: Personal, art: ArtCatalog, now: Date = Date()) -> [Reminder] {
        personal.artWant.compactMap { entry -> Reminder? in
            let (id, saved) = (entry.key, entry.value)
            let show = art.show(id, saved) ?? saved.show(id: id)
            guard let fire = Self.date(closes: show.closes, now: now) else { return nil }
            let place = show.place.isEmpty ? "" : " at \(show.place)"
            return Reminder(id: prefix + id, date: fire, title: show.title,
                            body: "Closing in a week\(place): the last day is \(ArtDay.short(show.closes)).")
        }
        .sorted { $0.id < $1.id }
    }

    /// Brings the scheduled reminders in line with the list.
    @MainActor
    static func sync(personal: Personal, art: ArtCatalog, notifications: Notifications) async {
        let center = UNUserNotificationCenter.current()
        let wanted = notifications.want ? plan(personal: personal, art: art) : []
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        let keep = Set(wanted.map(\.id))
        let stale = pending.map(\.identifier).filter { !keep.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        guard !wanted.isEmpty else { return }
        await notifications.refreshStatus()
        guard notifications.allowed else { return }
        let scheduled = Dictionary(pending.map { ($0.identifier, ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()) },
                                   uniquingKeysWith: { first, _ in first })
        for reminder in wanted {
            // Already there for the same time: leave it.
            if let next = scheduled[reminder.id] ?? nil, abs(next.timeIntervalSince(reminder.date)) < 60 { continue }
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.subtitle = "Want to See"
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = "art"
            content.userInfo = ["tab": "want", "show": String(reminder.id.dropFirst(prefix.count))]
            var when = SGT.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            when.timeZone = SGT.zone
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }
}
