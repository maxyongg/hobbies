import Foundation
import Observation

/// The art beta's exhibitions: data/art-live.json from the site, kept on the phone like the
/// films' listings (Catalog, which this leaves alone).
@MainActor @Observable
final class ArtCatalog {
    nonisolated static let file = "art-live.json"

    /// Open or opening shows, plus new ones from the last `newDays` days, by closing date.
    private(set) var shows: [Show] = []
    private(set) var sources: [String: ArtSourceStatus] = [:]
    private(set) var checked: Date?
    private(set) var newDays = 30
    private(set) var loaded = false
    private(set) var refreshing = false
    private(set) var error: String?
    private(set) var lastRefresh: Date?

    /// By id and by every site's key, so a show on Want to See is found while any site lists it.
    private var byKey: [String: Show] = [:]
    private let cacheFolder: URL

    init(cacheFolder: URL? = nil) {
        self.cacheFolder = cacheFolder ?? Storage.listings
        try? FileManager.default.createDirectory(at: self.cacheFolder, withIntermediateDirectories: true)
    }

    // MARK: Finding shows

    func show(_ id: String) -> Show? { byKey[id] }

    /// A show on Want to See: by the id it was saved under, else any of its sites' keys.
    func show(_ id: String, _ want: WantShow?) -> Show? {
        byKey[id] ?? (want?.keys ?? []).lazy.compactMap { self.byKey[$0] }.first
    }

    /// On now, by closing date.
    func onNow(today: String = SGT.day()) -> [Show] { shows.filter { $0.isOn(today) } }

    /// Not open yet, soonest first.
    func opening(today: String = SGT.day()) -> [Show] {
        shows.filter { $0.isSoon(today) }
            .sorted { ($0.opens, $0.closes, $0.title.lowercased()) < ($1.opens, $1.closes, $1.title.lowercased()) }
    }

    /// First listed in the last `newDays` days (not a site's first, silent check), newest first.
    func newShows(today: String = SGT.day()) -> [Show] {
        shows.filter { $0.new == true && !$0.isClosed(today) }
            .sorted { ($0.firstSeen ?? "", $1.title.lowercased()) > ($1.firstSeen ?? "", $0.title.lowercased()) }
    }

    static func search(_ shows: [Show], _ query: String) -> [Show] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return shows }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return shows.filter {
            $0.title.range(of: q, options: options) != nil || $0.place.range(of: q, options: options) != nil
                || ($0.organiser?.range(of: q, options: options) != nil)
        }
    }

    // MARK: Sites

    func sourceName(_ source: String) -> String {
        sources[source]?.name ?? ["sagg": "sagg.info", "artrabbit": "ArtRabbit"][source] ?? source
    }

    /// "sagg.info", or the museum's or gallery's name for a link to its own site.
    func linkName(_ link: ShowLink) -> String {
        link.name ?? sourceName(link.source)
    }

    /// Lines for the footer: a site that couldn't be read, or has added nothing in weeks.
    var problems: [String] {
        sources.keys.sorted().compactMap { key in
            guard let s = sources[key] else { return nil }
            if s.ok == false { return "\(sourceName(key)) couldn't be checked: \(s.error ?? "unknown error")" }
            if s.stale == true { return "\(sourceName(key)) has listed nothing new for three weeks, so it may be out of date." }
            return nil
        }
    }

    // MARK: Loading

    func loadCache() {
        if let data = try? Data(contentsOf: cacheFolder.appending(path: Self.file)) { ingest(data) }
    }

    func refreshIfStale() async {
        if let last = lastRefresh, Date().timeIntervalSince(last) < 600 { return }
        await refresh()
    }

    func refresh() async {
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        let result = await Self.download()
        switch result {
        case .success(let data) where ingest(data):
            try? data.write(to: cacheFolder.appending(path: Self.file), options: .atomic)
            error = nil
        case .failure(let failure as URLError) where failure.code == .fileDoesNotExist:
            error = "The art listings aren't published yet. They start with the next check of the galleries."
        default:
            error = "Couldn't load the latest exhibitions. Pull down to try again."
        }
        lastRefresh = Date()
    }

    private nonisolated static func download() async -> Result<Data, Error> {
        var request = URLRequest(url: API.site.appending(path: "data/\(file)"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failure(URLError(http.statusCode == 404 ? .fileDoesNotExist : .badServerResponse))
            }
            return .success(data)
        } catch {
            return .failure(error)
        }
    }

    /// Reads art-live.json; false if it isn't what was expected.
    @discardableResult
    func ingest(_ data: Data) -> Bool {
        guard let live = try? JSONDecoder().decode(ArtLive.self, from: data) else { return false }
        shows = live.shows.compactMap(\.value).filter { !$0.id.isEmpty && !$0.title.isEmpty && !$0.closes.isEmpty }
        sources = live.sources ?? [:]
        checked = live.checked.flatMap(SGT.date(fromISO:))
        newDays = live.newDays ?? 30
        var keys: [String: Show] = [:]
        for show in shows {
            for key in show.allKeys where keys[key] == nil { keys[key] = show }
        }
        byKey = keys
        loaded = true
        return true
    }
}
