import Foundation
import Observation

enum API {
    /// The cinema web app on GitHub Pages; the scheduled run publishes data/ there.
    static let site = URL(string: "https://maxyongg.github.io/hobbies/")!
    static let files = ["live.json", "status.json", "showtimes.json", "lido.json"]
}

/// What's showing: data/live.json, status.json, showtimes.json and lido.json from the site, kept on the
/// phone so the app opens instantly (and offline) with the last listings, then refreshed.
@MainActor @Observable
final class Catalog {
    private(set) var items: [Item] = []
    /// Listed films at every cinema, merged by title.
    private(set) var films: [Film] = []
    private(set) var byKey: [String: Film] = [:]
    private(set) var status: RunStatus?
    private(set) var newDays = 30
    /// Has listings to show (from the phone's copy or the site).
    private(set) var loaded = false
    private(set) var refreshing = false
    private(set) var error: String?
    private(set) var lastRefresh: Date?

    private var ratings: RatingsData?
    private var showtimes: [String: [Screening]] = [:]
    /// Lido's times by film key, for the film page only: too many a day for the cards, "Next
    /// Screening" or Want to See notifications, so they're kept out of `Film.sessions`.
    private var lido: [String: [Screening]] = [:]
    /// When the scheduled run last read them.
    private(set) var lidoChecked: Date?
    // filmKey and cleanTitle use several regular expressions: work them out once per title.
    private var keys: [String: String] = [:]
    private var cleans: [String: String] = [:]

    private let cacheFolder: URL

    init(cacheFolder: URL? = nil) {
        self.cacheFolder = cacheFolder ?? Storage.listings
        try? FileManager.default.createDirectory(at: self.cacheFolder, withIntermediateDirectories: true)
    }

    // MARK: Cinemas

    /// Every cinema the run checks, in registry order.
    var sourceKeys: [String] {
        let known = Set(status?.sources?.keys.map { $0 } ?? []).union(items.map(\.source))
        return Cinemas.order.filter(known.contains) + known.subtracting(Cinemas.order).sorted()
    }

    func name(_ source: String) -> String { status?.sources?[source]?.name ?? Cinemas.names[source] ?? source }
    func shortName(_ source: String) -> String { Cinemas.shortNames[source] ?? name(source) }

    /// Why the cinema's last check failed, if it did.
    func problem(_ source: String) -> String? {
        guard let s = status?.sources?[source], s.ok == false else { return nil }
        return s.error ?? "Last check failed"
    }

    var checked: Date? { status?.checked.flatMap(SGT.date(fromISO:)) }

    // MARK: Films

    func filmKey(_ title: String) -> String { keys[title] ?? FilmKey.key(title) }
    func film(forTitle title: String) -> Film? { byKey[filmKey(title)] }

    /// Listed films at the cinemas not hidden.
    func visibleFilms(hiding hidden: Set<String>) -> [Film] {
        hidden.isEmpty ? films : group(items.filter { $0.isListed && !hidden.contains($0.source) })
    }

    /// New listings (not a cinema's first, silent run), newest first.
    func newItems(hiding hidden: Set<String>) -> [Item] {
        items.filter { $0.isNew && !hidden.contains($0.source) }
            .sorted { ($0.firstSeen ?? "") != ($1.firstSeen ?? "") ? ($0.firstSeen ?? "") > ($1.firstSeen ?? "") : $0.title < $1.title }
    }

    /// Films whose title matches what was typed in the search field.
    func search(_ films: [Film], _ query: String) -> [Film] {
        let q = FilmKey.key(query), raw = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !raw.isEmpty else { return films }
        return films.filter { f in f.key.contains(q) || f.items.contains { $0.title.lowercased().contains(raw) } }
    }

    func matches(_ title: String, _ query: String) -> Bool {
        let raw = query.trimmingCharacters(in: .whitespaces).lowercased()
        return raw.isEmpty || filmKey(title).contains(FilmKey.key(query)) || title.lowercased().contains(raw)
    }

    func group(_ list: [Item]) -> [Film] {
        var order: [String] = []
        var groups: [String: Film] = [:]
        for item in list {
            let key = filmKey(item.title)
            let clean = cleans[item.title] ?? FilmKey.clean(item.title)
            if var film = groups[key] {
                film.items.append(item)
                if clean.count < film.title.count { film.title = clean }
                if let seen = item.firstSeen, seen < film.firstSeen { film.firstSeen = seen }
                groups[key] = film
            } else {
                order.append(key)
                groups[key] = Film(key: key, title: clean, items: [item], firstSeen: item.firstSeen ?? "")
            }
        }
        let now = SGT.stamp()
        return order.compactMap { key in
            guard var film = groups[key] else { return nil }
            film.showing = film.items.contains(where: \.isShowingNow) ? .now : .soon
            film.sources = unique(film.items.map(\.source))
            film.onSale = film.showing == .soon ? unique(film.items.filter { $0.onSale == true }.map(\.source)) : []
            film.posters = posters(for: film.items)
            film.rating = rating(for: film.items)
            film.sessions = sessions(for: film.items, after: now)
            return film
        }
    }

    /// Each cinema's poster for the film, most reliable host first, without placeholders.
    func posters(for items: [Item]) -> [URL] {
        let rank = { (item: Item) in Cinemas.posterOrder.firstIndex(of: item.source) ?? Cinemas.posterOrder.count }
        let ordered = items.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
        let urls = ordered.compactMap(\.poster).filter {
            $0.range(of: "noimage|no-image|placeholder", options: [.regularExpression, .caseInsensitive]) == nil
        }
        return unique(urls).compactMap { URL(string: $0) }
    }

    func rating(for items: [Item]) -> Rating? {
        for item in items {
            if let id = ratings?.items?[item.key], let film = ratings?.films?[id] {
                return Rating(tmdbID: id, film: film)
            }
        }
        return nil
    }

    func sessions(for items: [Item], after now: String = SGT.stamp()) -> [Session] {
        let all = items.flatMap { item in
            (showtimes[item.key] ?? []).map {
                Session(start: $0.start, url: $0.url, venue: $0.venue, note: $0.note, source: item.source)
            }
        }
        return unique(all.filter { $0.start > now }).sorted { $0.start != $1.start ? $0.start < $1.start : $0.source < $1.source }
    }

    /// The film's times at Lido still to come, soonest first.
    func lidoSessions(for key: String, after now: String = SGT.stamp()) -> [Session] {
        (lido[key] ?? []).filter { $0.start > now }.map {
            Session(start: $0.start, url: $0.url, venue: $0.venue, note: $0.note, source: "shaw",
                    night: $0.night, title: $0.title)
        }
        .sorted { $0.start < $1.start }
    }

    // MARK: Loading

    /// The listings saved on the phone at the last refresh.
    func loadCache() {
        for name in API.files {
            if let data = try? Data(contentsOf: cacheFolder.appending(path: name)) { ingest(name, data) }
        }
        rebuild()
    }

    func refreshIfStale() async {
        if let last = lastRefresh, Date().timeIntervalSince(last) < 600 { return }
        await refresh()
    }

    func refresh() async {
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        async let live = Self.download("live.json")
        async let runs = Self.download("status.json")
        async let times = Self.download("showtimes.json")
        // Missing after a run that couldn't read them: the last copy stays.
        async let atLido = Self.download("lido.json")
        let results = await [live, runs, times, atLido]
        var failed = false
        for (name, result) in zip(API.files, results) {
            if case .success(let data) = result, ingest(name, data) {
                try? data.write(to: cacheFolder.appending(path: name), options: .atomic)
            } else if name == "live.json" {
                failed = true
            }
        }
        rebuild()
        lastRefresh = Date()
        error = failed ? "Couldn't load the latest listings. Pull down to try again." : nil
    }

    private nonisolated static func download(_ name: String) async -> Result<Data, Error> {
        var request = URLRequest(url: API.site.appending(path: "data/\(name)"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failure(URLError(.badServerResponse))
            }
            return .success(data)
        } catch {
            return .failure(error)
        }
    }

    /// Reads one of the site's files; false if it isn't what was expected.
    @discardableResult
    func ingest(_ name: String, _ data: Data) -> Bool {
        let decoder = JSONDecoder()
        do {
            switch name {
            case "live.json":
                let live = try decoder.decode(LiveData.self, from: data)
                items = live.items
                ratings = live.ratings
                newDays = live.newDays ?? 30
            case "status.json":
                status = try decoder.decode(RunStatus.self, from: data)
            case "lido.json":
                let times = try decoder.decode(Showtimes.self, from: data)
                lido = times.items ?? [:]
                lidoChecked = times.updated.flatMap(SGT.date(fromISO:))
            default:
                showtimes = try decoder.decode(Showtimes.self, from: data).items ?? [:]
            }
            return true
        } catch {
            return false
        }
    }

    func rebuild() {
        for item in items where keys[item.title] == nil {
            keys[item.title] = FilmKey.key(item.title)
            cleans[item.title] = FilmKey.clean(item.title)
        }
        films = group(items.filter(\.isListed))
        byKey = Dictionary(films.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        loaded = loaded || !items.isEmpty
    }
}
