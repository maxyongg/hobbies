import Foundation

// The shapes of the files the scheduled run publishes on the cinema site (see whatson/).
// Explicit coding keys: JSONDecoder's snake-case strategy would also rewrite the
// "<source>:<id>" keys of the ratings and showtimes maps.

/// One listing at one cinema (whatson/models.py `Item`).
struct Item: Codable, Hashable {
    let source: String
    let sourceID: String
    let title: String
    let url: String
    var poster: String?
    var tags: [String]?
    var showing: String?
    var onSale: Bool?
    var firstSeen: String?
    var listed: Bool?
    var alert: String?

    enum CodingKeys: String, CodingKey {
        case source, sourceID = "id", title, url, poster, tags, showing
        case onSale = "on_sale", firstSeen = "first_seen", listed, alert
    }

    /// "<source>:<id>", the key of ratings and showtimes.
    var key: String { "\(source):\(sourceID)" }
    var isListed: Bool { listed ?? true }
    var isShowingNow: Bool { (showing ?? "now") == "now" }
    /// Not part of the first, silent run of its cinema.
    /// A new listing: not the first run's ("seed") or a film the cinema lists again ("repeat").
    var isNew: Bool { alert != "seed" && alert != "repeat" }
}

/// A film's TMDb match: runtime and ratings (whatson/ratings.py).
struct RatedFilm: Codable, Hashable {
    var title: String?
    var year: Int?
    var imdbID: String?
    var imdb: Double?
    var letterboxd: Double?
    var letterboxdURL: String?
    var runtime: Int?
    /// TMDb's description of the film.
    var overview: String?

    enum CodingKeys: String, CodingKey {
        case title, year, imdbID = "imdb_id", imdb, letterboxd, letterboxdURL = "letterboxd_url", runtime, overview
    }
}

struct RatingsData: Codable {
    /// "<source>:<id>" -> TMDb id
    var items: [String: String]?
    var films: [String: RatedFilm]?
}

/// data/live.json: films listed now plus new listings from the last `newDays` days.
struct LiveData: Codable {
    var newDays: Int?
    var items: [Item]
    var ratings: RatingsData?

    enum CodingKeys: String, CodingKey { case newDays = "new_days", items, ratings }
}

/// data/status.json: when the last run checked, and how each cinema went.
struct RunStatus: Codable {
    var checked: String?
    var sources: [String: SourceStatus]?
}

struct SourceStatus: Codable {
    var name: String?
    var url: String?
    var alerts: Bool?
    var ok: Bool?
    var count: Int?
    var error: String?
}

/// data/showtimes.json: upcoming screenings at Filmhouse, AFA and SFS.
struct Showtimes: Codable {
    var updated: String?
    var items: [String: [Screening]]?
}

struct Screening: Codable, Hashable {
    /// "2026-10-30T16:10", Singapore time
    var start: String
    var url: String
    var venue: String?
    var note: String?
}

/// A screening of a film, with the cinema it's at.
struct Session: Hashable, Identifiable {
    var start: String
    var url: String
    var venue: String?
    var note: String?
    var source: String

    var id: String { "\(source)|\(start)|\(url)" }
    var day: String { String(start.prefix(10)) }
    var soldOut: Bool { note?.range(of: "sold out", options: .caseInsensitive) != nil }
}

/// A film's ratings, with its TMDb id (for the Letterboxd fallback link).
struct Rating: Hashable {
    var tmdbID: String
    var film: RatedFilm

    /// TMDb reports 0 for unknown.
    var runtime: Int? { (film.runtime ?? 0) > 0 ? film.runtime : nil }
    var imdbURL: URL? { film.imdbID.flatMap { URL(string: "https://www.imdb.com/title/\($0)/") } }
    /// The film's Letterboxd page (letterboxd.com/tmdb/<id>/ redirects there), rated or not.
    var letterboxdURL: URL? { URL(string: film.letterboxdURL ?? "https://letterboxd.com/tmdb/\(tmdbID)/") }
    /// Letterboxd's own ratings box for the film (its official embed; see `LetterboxdBox`). The
    /// parameters are lowercase: `noTitle`, as its guide spells it, is ignored.
    func letterboxdBox(light: Bool) -> URL? {
        guard Int(tmdbID) != nil else { return nil }
        return URL(string: "https://embed.letterboxd.com/tmdb/\(tmdbID)/embed-histogram/"
                   + "?notitle=true&nobackground=true&theme=\(light ? "light" : "dark")")
    }
    /// For "Top rated": IMDb out of 10, else Letterboxd out of 5 scaled to 10; unrated last.
    var score: Double { film.imdb ?? film.letterboxd.map { $0 * 2 } ?? -1 }
}
