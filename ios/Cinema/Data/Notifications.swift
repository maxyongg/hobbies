import Foundation
import Observation
import UserNotifications

/// Notifications: permission, this iPhone's push address, and posting the Want to See ones.
///
/// New films come from the scheduled run as pushes (whatson/notify.py `Apns`), to the device
/// tokens in the repository's APNS_TOKENS secret; ... → Notifications shows this iPhone's.
@MainActor @Observable
final class Notifications {
    /// This iPhone's address for Apple's push service (hex).
    var token: String?
    var tokenError: String?
    private(set) var status: UNAuthorizationStatus = .notDetermined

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
        guard !alerts.isEmpty else { return }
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

/// Where a tapped notification goes: a film (Want to See's by key, a new film's by its title),
/// a tab (several new films), or a web page (a broken scraper's run on GitHub).
enum NotificationLink {
    static func url(_ info: [AnyHashable: Any]) -> URL? {
        let tab = info["tab"] as? String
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
