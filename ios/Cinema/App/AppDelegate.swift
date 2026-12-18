import FirebaseMessaging
import UIKit
import UserNotifications

/// Pushes: this iPhone's address for them (to Firebase, which then takes its topics), the silent
/// push after each scheduled run, banners while the app is open, and taps on notifications.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Push.start()
        if Push.available { Messaging.messaging().delegate = self }
        // The address comes without asking; showing notifications needs your permission.
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        AppModel.shared.notifications.registrationError = nil
        if Push.available { Messaging.messaging().apnsToken = deviceToken }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AppModel.shared.notifications.registrationError = error.localizedDescription
    }

    /// Firebase has its address for this iPhone (at every launch, and when it changes).
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard fcmToken != nil else { return }
        Task { @MainActor in
            Push.ready = true
            AppModel.shared.notifications.syncTopics()
        }
    }

    /// The scheduled run has published new listings: look at them for Want to See.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await AppModel.shared.refreshInBackground() ? .newData : .failed
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let url = NotificationLink.url(response.notification.request.content.userInfo)
        Task { @MainActor in
            if let url { await AppModel.shared.open(url) }
            completionHandler()
        }
    }
}
