@preconcurrency import UserNotifications

/// Adds the film's poster to a new-film notification from the scheduled run: the push carries
/// its address ("image"; whatson/notify.py `Apns`) and "mutable-content", which brings it here.
/// Its state is only touched on the main actor, hence `@unchecked Sendable`.
final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private var content: UNMutableNotificationContent?
    private var deliver: ((UNNotificationContent) -> Void)?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        self.content = content
        deliver = contentHandler
        guard let link = request.content.userInfo["image"] as? String, let url = URL(string: link) else {
            DispatchQueue.main.async { self.finish() }
            return
        }
        Task { @MainActor in
            let attachment = await PosterAttachment.make(from: url, timeout: 20)
            if let attachment { self.content?.attachments = [attachment] }
            self.finish()
        }
    }

    /// Out of time (about 30 seconds): show it without the poster.
    override func serviceExtensionTimeWillExpire() {
        DispatchQueue.main.async { self.finish() }
    }

    /// Exactly once, on the main queue.
    private func finish() {
        guard let deliver, let content else { return }
        self.deliver = nil
        deliver(content)
    }
}
