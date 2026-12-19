import CryptoKit
import ImageIO
import UIKit
import WidgetKit

/// What the widget shows at one moment.
struct CinemaEntry: TimelineEntry {
    let date: Date
    /// New at the cinemas that send alerts (Filmhouse, Shaw, AFA), newest first.
    var new: [WidgetFilm] = []
    var today = 0
    var week = 0
    /// The next upcoming tickets.
    var ticket: WidgetTicket?
    /// Films on Want to See that are showing now, soonest screening first.
    var wanted: [WidgetFilm] = []
    /// Has listings (from the site or the app's last copy).
    var loaded = true
}

struct WidgetFilm: Identifiable {
    let id: String
    let title: String
    /// The cinema it's new at (or its first cinema).
    let cinema: String
    /// "Shaw · GV"
    let cinemas: String
    /// "Showing now", "Tickets on sale", "Coming soon"
    let status: String
    let onSale: Bool
    /// "1h 52m · IMDb 7.8 · LB 3.9"
    let line: String?
    /// The next screening, at the independent cinemas: "Sat 20 Dec 19:30"
    let next: String?
    let link: URL
    let posterURLs: [URL]
    var poster: UIImage?
}

struct WidgetTicket {
    let title: String
    /// "Today", "Sat 20 Dec"
    let day: String
    /// "2026-12-20", for the day block.
    let dayKey: String
    let time: String
    let cinema: String?
    let eticket: Bool
    let link: URL
    let posterURLs: [URL]
    var poster: UIImage?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> CinemaEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (CinemaEntry) -> Void) {
        Task { @MainActor in
            // The widget gallery: what the app last downloaded, without waiting for the network.
            let entry = await Loader.entry(refresh: false)
            completion(entry.new.isEmpty && entry.ticket == nil ? .sample : entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CinemaEntry>) -> Void) {
        Task { @MainActor in
            let entry = await Loader.entry(refresh: true)
            // The site changes about twice a day; tickets drop off 3 hours after they start.
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
        }
    }
}

@MainActor
enum Loader {
    /// The cinemas that send alerts: the widget's "new" is theirs, as the pushes are.
    static let alerting = ["filmhouse", "shaw", "afa"]

    static func entry(refresh: Bool) async -> CinemaEntry {
        let catalog = Catalog()
        catalog.loadCache()
        if refresh || !catalog.loaded { await catalog.refresh() }
        var entry = build(catalog, Personal())
        await attachPosters(&entry)
        return entry
    }

    static func build(_ catalog: Catalog, _ personal: Personal, now: Date = Date()) -> CinemaEntry {
        var entry = CinemaEntry(date: now)
        entry.loaded = catalog.loaded

        let fresh = catalog.items
            .filter { alerting.contains($0.source) && ($0.alert == "sent" || $0.alert == "pending") && $0.isListed }
            .sorted { ($0.firstSeen ?? "") > ($1.firstSeen ?? "") }
        let today = SGT.day(now)
        let weekAgo = SGT.day(now.addingTimeInterval(-6 * 86400))
        var seen = Set<String>()
        for item in fresh {
            let key = catalog.filmKey(item.title)
            guard seen.insert(key).inserted, let film = catalog.byKey[key] else { continue }
            let day = item.firstSeen.flatMap(SGT.date(fromISO:)).map { SGT.day($0) } ?? String((item.firstSeen ?? "").prefix(10))
            if day == today { entry.today += 1 }
            if day >= weekAgo { entry.week += 1 }
            if entry.new.count < 10 { entry.new.append(widgetFilm(film, catalog, cinema: item.source, tab: "new")) }
        }

        if let ticket = personal.upcoming(now: now).first {
            entry.ticket = WidgetTicket(
                title: ticket.title, day: SGT.shortDay(ticket.day, now: now), dayKey: ticket.day, time: SGT.time(ticket.start),
                cinema: ticket.cinema, eticket: ticket.image == true,
                link: DeepLink.ticket(ticket.id, eticket: true),
                posterURLs: [ticket.poster].compactMap { $0 }.compactMap { URL(string: $0) }
                    + (catalog.film(forTitle: ticket.title)?.posters ?? []))
        }

        let stamp = SGT.stamp(now)
        entry.wanted = personal.want.keys.compactMap { catalog.byKey[$0] }
            .filter { $0.showing == .now }
            .sorted { a, b in
                let x = a.nextSession(after: stamp)?.start ?? "~", y = b.nextSession(after: stamp)?.start ?? "~"
                return x != y ? x < y : a.title < b.title
            }
            .prefix(4)
            .map { widgetFilm($0, catalog, cinema: $0.sources.first ?? "", tab: "want", now: now) }
        return entry
    }

    private static func widgetFilm(_ film: Film, _ catalog: Catalog, cinema: String, tab: String, now: Date = Date()) -> WidgetFilm {
        let status = film.showing == .now ? "Showing now" : film.onSale.isEmpty ? "Coming soon" : "Tickets on sale"
        let next = film.nextSession(after: SGT.stamp(now)).map { "\(SGT.shortDay(String($0.start.prefix(10)), now: now)) \(SGT.time($0.start))" }
        return WidgetFilm(
            id: film.key, title: film.title, cinema: cinema,
            cinemas: film.sources.map(catalog.shortName).joined(separator: " · "),
            status: status, onSale: !film.onSale.isEmpty, line: Fmt.line(film.rating), next: next,
            link: DeepLink.film(film.key, tab: tab), posterURLs: film.posters)
    }

    // MARK: Posters

    /// Downloads (or reuses) small posters for what the largest size can show.
    static func attachPosters(_ entry: inout CinemaEntry) async {
        var jobs: [(String, [URL])] = entry.new.prefix(8).map { ("n\($0.id)", $0.posterURLs) }
        jobs += entry.wanted.map { ("w\($0.id)", $0.posterURLs) }
        if let ticket = entry.ticket { jobs.append(("t", ticket.posterURLs)) }
        let images = await withTaskGroup(of: (String, UIImage?).self) { group in
            for (id, urls) in jobs { group.addTask { (id, await poster(urls)) } }
            var found: [String: UIImage] = [:]
            for await (id, image) in group { if let image { found[id] = image } }
            return found
        }
        for i in entry.new.indices { entry.new[i].poster = images["n\(entry.new[i].id)"] }
        for i in entry.wanted.indices { entry.wanted[i].poster = images["w\(entry.wanted[i].id)"] }
        entry.ticket?.poster = images["t"]
        prune()
    }

    private nonisolated static func poster(_ urls: [URL]) async -> UIImage? {
        for url in urls.prefix(3) {
            if let image = await thumbnail(url) { return image }
        }
        return nil
    }

    private nonisolated static func thumbnail(_ url: URL) async -> UIImage? {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = Storage.posters.appending(path: "\(name).jpg")
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = downsample(data, to: 240), image.size.width > 10 // Shaw answers some with a 1x1
        else { return nil }
        try? FileManager.default.createDirectory(at: Storage.posters, withIntermediateDirectories: true)
        try? image.jpegData(compressionQuality: 0.8)?.write(to: file, options: .atomic)
        return image
    }

    /// A poster at most `pixels` tall or wide, decoded small (a widget has little memory).
    private nonisolated static func downsample(_ data: Data, to pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Posters not used for a month go.
    private static func prune() {
        let fm = FileManager.default
        let old = Date().addingTimeInterval(-30 * 86400)
        guard let files = try? fm.contentsOfDirectory(at: Storage.posters, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for file in files {
            if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < old {
                try? fm.removeItem(at: file)
            }
        }
    }
}

extension CinemaEntry {
    /// The widget gallery's preview before the app has downloaded anything.
    static var sample: CinemaEntry {
        let film = { (title: String, cinema: String, status: String, line: String?) in
            WidgetFilm(id: title, title: title, cinema: cinema, cinemas: Cinemas.shortNames[cinema] ?? cinema,
                       status: status, onSale: status == "Tickets on sale", line: line, next: nil,
                       link: DeepLink.tab("new"), posterURLs: [])
        }
        var entry = CinemaEntry(date: Date())
        entry.new = [
            film("Blade Runner", "filmhouse", "Showing now", "1h 58m · IMDb 8.1 · LB 4.2"),
            film("In the Mood for Love", "afa", "Showing now", "1h 38m · IMDb 8.1 · LB 4.4"),
            film("Avengers: Doomsday", "shaw", "Tickets on sale", nil),
            film("Perfect Days", "filmhouse", "Coming soon", "2h 4m · IMDb 7.9 · LB 4.2"),
        ]
        entry.today = 2
        entry.week = 4
        return entry
    }
}
