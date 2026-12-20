import Observation
import SafariServices
import UIKit

/// Opening the ticket page from anywhere (a film, a context menu, the Tickets tab), and
/// links into the app (the widget's).
@MainActor @Observable
final class Router {
    var editor: TicketDraft?
    /// A link to open: the tab is switched to, and its SplitTab takes the pick.
    var request: OpenRequest?
    /// Tickets to show the saved e-ticket of, once their page is open.
    var eticket: String?
    /// A tapped notification's link, for RootView to open (AppModel.open).
    var link: URL?
}

/// cinema://open?tab=new&film=<key>, …?tab=tickets&ticket=<id>&eticket=1, …?tab=want&show=<id>
/// (see DeepLink).
struct OpenRequest: Equatable {
    let id = UUID()
    let tab: AppTab
    let pick: Pick?
    let eticket: Bool

    init?(url: URL) {
        guard let query = DeepLink.query(url), let tab = AppTab(rawValue: query["tab"] ?? "") else { return nil }
        self.tab = tab
        if let key = query["film"], !key.isEmpty {
            pick = .film(key)
        } else if let id = query["ticket"], !id.isEmpty {
            pick = .ticket(id)
        } else if let id = query["show"], !id.isEmpty {
            pick = .show(id)
        } else {
            pick = nil
        }
        eticket = query["eticket"] == "1"
    }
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
