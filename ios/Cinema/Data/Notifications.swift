import Foundation
import Observation
import UserNotifications

/// Notifications: permission, what to send (... → Notifications), and posting the Want to See ones.
///
/// New films and the cinema check's warnings come as pushes through Firebase topics (`Push`);
/// Want to See ones are worked out on this iPhone (WantWatch) and posted here.
@MainActor @Observable
final class Notifications {
    /// What this iPhone is notified about (... → Notifications).
    enum Kind: String, CaseIterable {
        case films      // new films at the alert cinemas: topic "films"
        case want       // films on your Want to See list: worked out here, so no topic
        case problems   // the cinema check's warnings and its test notification: topic "problems"

        var topic: String? {
            switch self {
            case .films: Push.Topic.films
            case .want: nil
            case .problems: Push.Topic.problems
            }
        }

        /// Off until switched on: warnings are for whoever runs the check (Max).
        var onAtFirst: Bool { self != .problems }
    }

    private(set) var films: Bool
    private(set) var want: Bool
    private(set) var problems: Bool

    /// Why this iPhone couldn't get a push address from Apple, if it couldn't.
    var registrationError: String?
    private(set) var status: UNAuthorizationStatus = .notDetermined

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func stored(_ kind: Kind) -> Bool { defaults.object(forKey: "notify.\(kind.rawValue)") as? Bool ?? kind.onAtFirst }
        films = stored(.films)
        want = stored(.want)
        problems = stored(.problems)
    }

    func isOn(_ kind: Kind) -> Bool {
        switch kind {
        case .films: films
        case .want: want
        case .problems: problems
        }
    }

    func set(_ kind: Kind, _ on: Bool) {
        switch kind {
        case .films: films = on
        case .want: want = on
        case .problems: problems = on
        }
        defaults.set(on, forKey: "notify.\(kind.rawValue)")
        if let topic = kind.topic { Push.set(topic, on: on) }
    }

    /// Tells Firebase which topics this iPhone wants; called once Firebase has its address for
    /// this iPhone (every launch), and as switches change. The silent "wake" is always on.
    func syncTopics() {
        Push.set(Push.Topic.wake, on: true)
        for kind in Kind.allCases {
            if let topic = kind.topic { Push.set(topic, on: isOn(kind)) }
        }
    }

    var allowed: Bool { [.authorized, .provisional, .ephemeral].contains(status) }

    func refreshStatus() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asks once: the first time the app opens with notifications in it, or from ... → Notifications.
    func askIfUndecided() async {
        await refreshStatus()
        guard status == .notDetermined else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshStatus()
    }

    func post(_ alerts: [WantWatch.Alert]) async {
        guard want, !alerts.isEmpty else { return }
        await refreshStatus()
        guard allowed else { return }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.subtitle = "Want to See"
            content.body = alert.body
            content.sound = .default
            content.threadIdentifier = "want"
            content.userInfo = ["tab": "want", "key": alert.key]
            if let poster = alert.poster, let attachment = await PosterAttachment.make(from: poster) {
                content.attachments = [attachment]
            }
            // One per film: a newer one replaces it in Notification Center.
            let request = UNNotificationRequest(identifier: "want-\(alert.key)", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}

/// Where a tapped notification goes: an exhibition (a closing reminder), a film (Want to See's
/// by key, a new film's by its title),
/// a tab (several new films), or a web page (a broken scraper's run on GitHub).
enum NotificationLink {
    static func url(_ info: [AnyHashable: Any]) -> URL? {
        let tab = info["tab"] as? String
        if let show = info["show"] as? String, !show.isEmpty {
            return DeepLink.show(show, tab: tab ?? "want")
        }
        if let key = info["key"] as? String, !key.isEmpty {
            return DeepLink.film(key, tab: tab ?? "want")
        }
        if let title = info["film"] as? String, !title.isEmpty {
            return DeepLink.film(FilmKey.key(title), tab: tab ?? "new")
        }
        if let tab, !tab.isEmpty {
            return DeepLink.tab(tab)
        }
        if let link = info["url"] as? String, let url = URL(string: link), url.scheme == "https" {
            return url
        }
        return nil
    }
}
