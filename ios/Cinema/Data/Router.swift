import Observation
import SafariServices
import UIKit

/// Opening the ticket page from anywhere (a film, a context menu, the Tickets tab).
@MainActor @Observable
final class Router {
    var editor: TicketDraft?
}

struct TicketDraft: Identifiable {
    let id = UUID()
    /// Editing these tickets; nil for new ones.
    var ticket: Ticket?
    /// New tickets for this film (from its page or poster).
    var snapshot: WantFilm?
}

struct FilmRoute: Hashable { let key: String }
struct TicketRoute: Hashable { let id: String }

/// Links open in the cinema's (or IMDb's, Letterboxd's) app when it's installed,
/// else in Safari inside the app.
@MainActor
enum Browser {
    static func open(_ string: String?) {
        guard let string, let url = URL(string: string) else { return }
        open(url)
    }

    static func open(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            UIApplication.shared.open(url)
            return
        }
        Task { @MainActor in
            if await UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { return }
            let safari = SFSafariViewController(url: url)
            safari.dismissButtonStyle = .close
            Present.top?.present(safari, animated: true)
        }
    }
}

@MainActor
enum Present {
    /// The view controller on top, so something can be shown over a sheet too.
    static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    static func share(_ items: [Any]) {
        top?.present(UIActivityViewController(activityItems: items, applicationActivities: nil), animated: true)
    }

    static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }
}
