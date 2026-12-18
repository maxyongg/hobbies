import Foundation
import ImageIO
import UniformTypeIdentifiers
import UserNotifications

/// A film's poster as a notification attachment: downloaded, shrunk, and saved as JPEG
/// (notifications take JPEG, PNG and GIF; some cinemas serve WebP). Shared by the app (Want to
/// See) and its notification service extension (new films from the server).
enum PosterAttachment {
    static func make(from url: URL, timeout: TimeInterval = 8) async -> UNNotificationAttachment? {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        guard let loaded = try? await URLSession.shared.data(for: request),
              (loaded.1 as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(loaded.0 as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
        ]
        // A 1×1 image is a cinema's stand-in for a missing poster.
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), image.width > 10 else {
            return nil
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "poster-\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let quality: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(destination, image, quality as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return try? UNNotificationAttachment(identifier: "poster", url: file,
                                             options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.jpeg.identifier])
    }
}
