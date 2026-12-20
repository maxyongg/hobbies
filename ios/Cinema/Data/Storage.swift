import Foundation

/// Where the app keeps things. Your lists and the last listings live in the App Group's
/// container, which the Home Screen widget reads too. Without the group (a signing problem)
/// the app falls back to its own folders, and only the widget goes without.
enum Storage {
    static let group = "group.io.github.maxyongg.cinema"

    static var shared: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    /// Want to See and Tickets (lists.json, tickets/<id>.jpg).
    static var personal: URL {
        (shared ?? ownSupport).appending(path: "Personal", directoryHint: .isDirectory)
    }

    /// The site's live.json, status.json and showtimes.json from the last refresh.
    static var listings: URL {
        (shared?.appending(path: "Library/Caches", directoryHint: .isDirectory) ?? ownCaches)
            .appending(path: "data", directoryHint: .isDirectory)
    }

    /// Poster thumbnails the widget has downloaded.
    static var posters: URL {
        (shared?.appending(path: "Library/Caches", directoryHint: .isDirectory) ?? ownCaches)
            .appending(path: "posters", directoryHint: .isDirectory)
    }

    private static var ownSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private static var ownCaches: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// Versions 1.0 and 1.1 kept the lists in the app's own Application Support. Move them to the
    /// group once, before anything opens them. Call from the app only (not the widget).
    static func moveOldLists() {
        let fm = FileManager.default
        let old = ownSupport.appending(path: "Personal", directoryHint: .isDirectory)
        guard shared != nil, fm.fileExists(atPath: old.appending(path: "lists.json").path(percentEncoded: false)) else { return }
        let new = personal
        guard !fm.fileExists(atPath: new.appending(path: "lists.json").path(percentEncoded: false)) else { return }
        do {
            try fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: new.path(percentEncoded: false)) { try fm.removeItem(at: new) }
            try fm.moveItem(at: old, to: new)
        } catch {
            // Leave them where they were: the app then reads them from the old place next time too.
        }
    }
}

/// Links into the app (cinema://open?…), from the widget.
enum DeepLink {
    static let scheme = "cinema"

    /// A tab, and a film to open in it.
    static func film(_ key: String, tab: String) -> URL {
        url(["tab": tab, "film": key])
    }

    /// Tickets, straight to the saved e-ticket if there is one.
    static func ticket(_ id: String, eticket: Bool) -> URL {
        url(["tab": "tickets", "ticket": id, "eticket": eticket ? "1" : nil])
    }

    /// An exhibition (the art beta), in a tab.
    static func show(_ id: String, tab: String) -> URL {
        url(["tab": tab, "show": id])
    }

    static func tab(_ tab: String) -> URL {
        url(["tab": tab])
    }

    private static func url(_ query: [String: String?]) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "open"
        parts.queryItems = query.sorted { $0.key < $1.key }.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
        return parts.url ?? URL(string: "\(scheme)://open")!
    }

    /// The query of a cinema:// link, or nil for any other link.
    static func query(_ url: URL) -> [String: String]? {
        guard url.scheme == scheme, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }
}
