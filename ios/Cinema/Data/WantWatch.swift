import Foundation

/// Want to See notifications, worked out on the phone, because the list never leaves it.
///
/// After each refresh (the silent push after a scheduled run, iOS's background refresh, or the
/// app opening), one notification per film on the list that, since it was last looked at, is
/// now showing or came to another cinema, went on sale, or got new screenings. What has been
/// seen is kept and only added to, so a cinema left out of one run (its showtimes go missing
/// when its check fails) doesn't come back as news. A film no cinema lists any more starts
/// afresh, so its return is news. Films you have tickets for stay quiet.
enum WantWatch {
    /// What has been seen of a film: the cinemas listing it, showing it now and selling
    /// tickets, and its screenings ("<source>|<start>", dropped once past).
    struct Seen: Codable, Equatable {
        var cinemas: Set<String> = []
        var now: Set<String> = []
        var onSale: Set<String> = []
        var screenings: Set<String> = []
    }

    struct Alert: Equatable {
        var key: String
        var title: String
        var body: String
        var poster: URL?
    }

    static var file: URL { Storage.personal.appending(path: "want-watch.json") }

    /// What the listings say about a film now (nil: no cinema lists it).
    static func seen(_ film: Film?) -> Seen {
        guard let film else { return Seen() }
        return Seen(cinemas: Set(film.sources),
                    now: Set(film.items.filter(\.isShowingNow).map(\.source)),
                    onSale: Set(film.onSale),
                    screenings: Set(film.sessions.map { "\($0.source)|\($0.start)" }))
    }

    /// The lines of a film's notification: what `new` has that `old` hadn't. None: no news.
    static func lines(old: Seen, new: Seen, names: [String: String], now: String) -> [String] {
        func list(_ sources: Set<String>) -> String {
            ListFormatter.localizedString(byJoining: sources.map { names[$0] ?? $0 }.sorted())
        }
        var lines: [String] = []
        let showing = new.now.subtracting(old.now)
        if !showing.isEmpty { lines.append("Now showing at \(list(showing))") }
        let coming = new.cinemas.subtracting(old.cinemas).subtracting(new.now)
        if !coming.isEmpty { lines.append("Coming soon to \(list(coming))") }
        let sale = new.onSale.subtracting(old.onSale)
        if !sale.isEmpty { lines.append("Tickets on sale at \(list(sale))") }
        let added = new.screenings.subtracting(old.screenings).map(start).filter { $0 > now }.sorted()
        if !added.isEmpty {
            let times = added.prefix(3).map { "\(SGT.shortDay(String($0.prefix(10)))) \(SGT.time($0))" }
            lines.append((added.count == 1 ? "New screening: " : "\(added.count) new screenings: ")
                         + times.joined(separator: ", ") + (added.count > 3 ? " and \(added.count - 3) more" : ""))
        }
        return lines
    }

    /// What's kept after a look: everything seen so far, past screenings dropped; a film no
    /// cinema lists any more starts afresh.
    static func merge(_ old: Seen, _ new: Seen, now: String) -> Seen {
        let screenings = old.screenings.union(new.screenings).filter { start($0) > now }
        guard !new.cinemas.isEmpty else { return Seen(screenings: screenings) }
        return Seen(cinemas: old.cinemas.union(new.cinemas), now: old.now.union(new.now),
                    onSale: old.onSale.union(new.onSale), screenings: screenings)
    }

    /// Compares the listings with what was seen, saves what's seen now, and returns the
    /// notifications to post. A film seen for the first time (just added to the list, or the
    /// first look after installing) is only recorded.
    @MainActor
    static func check(catalog: Catalog, personal: Personal, file: URL = WantWatch.file,
                      now: String = SGT.stamp()) -> [Alert] {
        let saved = load(file)
        let names = Dictionary(catalog.sourceKeys.map { ($0, catalog.shortName($0)) }, uniquingKeysWith: { a, _ in a })
        var alerts: [Alert] = []
        var next: [String: Seen] = [:]
        for (key, want) in personal.want {
            let film = catalog.byKey[key]
            let current = seen(film)
            guard let old = saved[key] else {
                next[key] = merge(Seen(), current, now: now)
                continue
            }
            let news = lines(old: old, new: current, names: names, now: now)
            if !news.isEmpty, personal.upcoming(for: key).isEmpty {
                alerts.append(Alert(key: key, title: film?.title ?? want.title, body: news.joined(separator: "\n"),
                                    poster: film?.posters.first ?? want.poster.flatMap { URL(string: $0) }))
            }
            next[key] = merge(old, current, now: now)
        }
        save(next, to: file)  // films taken off the list are forgotten
        return alerts.sorted { $0.title < $1.title }
    }

    private static func start(_ screening: String) -> String {
        String(screening.split(separator: "|", maxSplits: 1).last ?? "")
    }

    static func load(_ file: URL) -> [String: Seen] {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode([String: Seen].self, from: data) else { return [:] }
        return saved
    }

    private static func save(_ seen: [String: Seen], to file: URL) {
        guard let data = try? JSONEncoder().encode(seen) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
