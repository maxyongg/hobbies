import Foundation

/// Letterboxd ratings that the phone looks up itself.
///
/// The scheduled run reads them from letterboxd.com/tmdb/<id>/, but since 15 Dec 2026 Letterboxd
/// answers GitHub's servers with HTTP 403, so films listed since then have none in the data. For
/// those, the app opens the same page from the phone, as Safari would: one at a time, a second
/// apart, at most `perPass` a pass, each film again only after a few days, and nothing for a day
/// once Letterboxd says no (403/429). Saved beside the listings in the App Group, so the widget
/// shows them too. A rating in the data always wins, so this goes quiet by itself if Letterboxd
/// lets the run back in.
enum Letterboxd {
    struct Entry: Codable, Hashable {
        /// Average out of 5; nil while the film has too few ratings (or no page).
        var rating: Double?
        var url: String?
        var checked: Date
    }

    struct Saved: Codable {
        var films: [String: Entry] = [:]
        /// No requests before this (Letterboxd said no).
        var pausedUntil: Date?
    }

    static let fileName = "letterboxd.json"
    static let perPass = 30
    static let gap: Duration = .seconds(1)
    static let pause: TimeInterval = 24 * 3600
    /// Ratings move slowly; films without one yet (unreleased, little seen) get one near opening.
    static let recheckRated: TimeInterval = 7 * 24 * 3600
    static let recheckUnrated: TimeInterval = 3 * 24 * 3600
    static let recheckMissing: TimeInterval = 14 * 24 * 3600

    static func load(from file: URL) -> Saved {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return Saved() }
        return saved
    }

    static func save(_ saved: Saved, to file: URL) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// The TMDb ids (in the order given) that are due a look.
    static func due(_ ids: [String], saved: Saved, now: Date = Date()) -> [String] {
        if let until = saved.pausedUntil, until > now { return [] }
        return ids.filter { id in
            guard let entry = saved.films[id] else { return true }
            let wait = entry.rating != nil ? recheckRated : entry.url != nil ? recheckUnrated : recheckMissing
            return now.timeIntervalSince(entry.checked) >= wait
        }
    }

    /// The average rating (out of 5) on a film page, as whatson/ratings.py reads it.
    static func parse(_ html: String) -> Double? {
        let patterns = [#"name="twitter:data2" content="([\d.]+) out of 5""#, #""ratingValue":\s*([\d.]+)"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html),
                  let value = Double(html[range]) else { continue }
            return (value * 10).rounded() / 10
        }
        return nil
    }

    enum Outcome: Equatable {
        /// The film's page: its rating (nil if too few) and address.
        case page(rating: Double?, url: String?)
        /// Letterboxd has no film for that TMDb id.
        case missing
        /// Letterboxd refused (403, 429 or a bot check): stop for a day.
        case refused
        /// Offline, timed out or a server error: try again next pass.
        case failed
    }

    /// What a response from letterboxd.com/tmdb/<id>/ means.
    static func outcome(status: Int, finalURL: URL?, html: String) -> Outcome {
        switch status {
        case 404:
            return .missing
        case 403, 429:
            return .refused
        case 200 where html.prefix(4000).contains("Just a moment"):
            return .refused
        case 200:
            let url = finalURL?.absoluteString
            return .page(rating: parse(html), url: url?.contains("/film/") == true ? url : nil)
        default:
            return .failed
        }
    }

    static func fetch(_ tmdbID: String) async -> Outcome {
        guard let url = URL(string: "https://letterboxd.com/tmdb/\(tmdbID)/") else { return .failed }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            return outcome(status: http.statusCode, finalURL: http.url,
                           html: String(decoding: data, as: UTF8.self))
        } catch {
            return .failed
        }
    }
}
