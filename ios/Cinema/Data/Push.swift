import FirebaseCore
import FirebaseMessaging
import Foundation
import os

/// Firebase Cloud Messaging, which brings the cinema check's notifications (whatson/notify.py
/// `Fcm`) to every copy of the app: each one subscribes itself to the topics its owner has on.
///
/// Firebase needs the app's GoogleService-Info.plist, which ci/ios.yml writes from the
/// FIREBASE_PLIST secret; a build without it (or a test run) leaves Firebase off.
@MainActor
enum Push {
    /// Topics, as whatson/notify.py `Fcm` sends them.
    enum Topic {
        static let films = "films"        // new films at the alert cinemas
        static let problems = "problems"  // broken-source warnings and the test notification
        static let wake = "wake"          // silent: the site has new listings (Want to See)
    }

    nonisolated private static let log = Logger(subsystem: "io.github.maxyongg.cinema", category: "push")

    static func start() {
        guard Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
    }

    /// Whether this build talks to Firebase at all.
    static var available: Bool { FirebaseApp.app() != nil }

    /// Whether Firebase has its own address for this iPhone, which comes after Apple's
    /// (AppDelegate); topics can only be changed from then on.
    static var ready: Bool { available && Messaging.messaging().fcmToken != nil }

    static func set(_ topic: String, on: Bool) {
        guard ready else { return }
        let messaging = Messaging.messaging()
        let done: @Sendable (Error?) -> Void = { error in
            if let error {
                log.error("\(on ? "subscribe" : "unsubscribe", privacy: .public) \(topic, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        if on {
            messaging.subscribe(toTopic: topic, completion: done)
        } else {
            messaging.unsubscribe(fromTopic: topic, completion: done)
        }
    }
}
