import Foundation

enum Showing: String { case now, soon }

/// One film, merged across cinemas by `FilmKey` (as the web app's cards are).
struct Film: Identifiable, Hashable {
    let key: String
    var title: String
    var items: [Item]
    var firstSeen: String
    var showing: Showing = .now
    /// Cinemas listing it, in listing order.
    var sources: [String] = []
    /// Cinemas already selling tickets for a coming-soon film.
    var onSale: [String] = []
    var posters: [URL] = []
    var rating: Rating?
    /// Upcoming screenings (Filmhouse, AFA, SFS), soonest first.
    var sessions: [Session] = []

    var id: String { key }

    /// What Want to See keeps about it, for when no cinema lists it any more.
    var snapshot: WantFilm {
        WantFilm(title: title, poster: posters.first?.absoluteString, url: items.first?.url)
    }

    /// Whether Letterboxd's box has something to show: people have seen the film. Before it opens
    /// anywhere the box is only a logo.
    var hasRatings: Bool {
        guard let film = rating?.film else { return false }
        return showing == .now || film.imdb != nil || film.letterboxd != nil
    }

    func items(at source: String) -> [Item] { items.filter { $0.source == source } }

    func nextSession(after now: String = SGT.stamp()) -> Session? { sessions.first { $0.start > now } }
}

enum FilmSort: String, CaseIterable, Identifiable {
    case az, newest, most, rated, next

    var id: String { rawValue }

    var label: String {
        switch self {
        case .az: "A–Z"
        case .newest: "Newest"
        case .most: "Most Cinemas"
        case .rated: "Top Rated"
        case .next: "Next Screening"
        }
    }

    func apply(_ films: [Film]) -> [Film] {
        let byTitle: (Film, Film) -> Bool = {
            $0.title.compare($1.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending
        }
        switch self {
        case .az:
            return films.sorted(by: byTitle)
        case .newest:
            return films.sorted { $0.firstSeen != $1.firstSeen ? $0.firstSeen > $1.firstSeen : byTitle($0, $1) }
        case .most:
            return films.sorted { $0.sources.count != $1.sources.count ? $0.sources.count > $1.sources.count : byTitle($0, $1) }
        case .rated:
            let score = { (f: Film) in f.rating?.score ?? -1 }
            return films.sorted { score($0) != score($1) ? score($0) > score($1) : byTitle($0, $1) }
        case .next: // films with times first, soonest screening first
            let next = { (f: Film) in f.sessions.first?.start ?? "9999" }
            return films.sorted { next($0) != next($1) ? next($0) < next($1) : byTitle($0, $1) }
        }
    }
}

/// The list without repeats, in order.
func unique<T: Hashable>(_ list: [T]) -> [T] {
    var seen = Set<T>()
    return list.filter { seen.insert($0).inserted }
}

/// A list grouped by day ("YYYY-MM-DD"), in the order the days first appear.
struct DayGroup<T>: Identifiable {
    let day: String
    var entries: [T]
    var id: String { day }
}

func groupByDay<T>(_ list: [T], day: (T) -> String) -> [DayGroup<T>] {
    var order: [String] = []
    var byDay: [String: [T]] = [:]
    for entry in list {
        let d = day(entry)
        if byDay[d] == nil { order.append(d) }
        byDay[d, default: []].append(entry)
    }
    return order.map { DayGroup(day: $0, entries: byDay[$0] ?? []) }
}
