import Foundation

// The art beta (2.0): exhibitions from sagg.info and ArtRabbit, merged by the scheduled run
// (whatson/art.py) into data/art-live.json on the site. Films never read any of this.

/// data/art-live.json: the shows open or opening now, plus new ones from the last `newDays` days.
struct ArtLive: Codable {
    var checked: String?
    var newDays: Int?
    var sources: [String: ArtSourceStatus]?
    /// One odd show is skipped rather than failing the whole file.
    var shows: [Failable<Show>]

    enum CodingKeys: String, CodingKey { case checked, newDays = "new_days", sources, shows }
}

/// How the last check of an art source went. `down`: failed twice in a row. `stale`: nothing new
/// for three weeks (the site may have stopped updating).
struct ArtSourceStatus: Codable, Hashable {
    var name: String?
    var url: String?
    var ok: Bool?
    var count: Int?
    var error: String?
    var down: Bool?
    var stale: Bool?
    var lastNew: String?

    enum CodingKeys: String, CodingKey { case name, url, ok, count, error, down, stale, lastNew = "last_new" }
}

/// A link to the show on one of the sites that list it, or on the museum's or gallery's own site
/// (source "venue", with its name).
struct ShowLink: Codable, Hashable {
    var source: String
    var url: String
    var name: String?
}

/// One exhibition, merged across the sites that list it.
struct Show: Codable, Hashable, Identifiable {
    /// The first site's "<source>:<id>"; stays the show's id while that listing lasts.
    var id: String
    /// Every site's "<source>:<id>" for it.
    var keys: [String]?
    var title: String
    /// "2026-12-04": the day it opens and the last day it's on.
    var opens: String
    var closes: String
    var venue: String?
    var organiser: String?
    var address: String?
    var hours: String?
    /// An opening night, "2027-01-21T19:00" (ArtRabbit).
    var opening: String?
    /// "museum" or "gallery".
    var kind: String?
    var image: String?
    var thumb: String?
    /// The first ~500 characters of a description: sagg.info's, else the venue's own site's.
    var summary: String?
    /// Whose description it is ("Singapore Art Museum"); none means sagg.info.
    var summaryFrom: String?
    var firstSeen: String?
    var new: Bool?
    var links: [ShowLink]?

    enum CodingKeys: String, CodingKey {
        case id, keys, title, opens, closes, venue, organiser, address, hours, opening, kind, image, thumb, summary
        case summaryFrom = "summary_from", firstSeen = "first_seen", new, links
    }

    var allKeys: [String] { unique([id] + (keys ?? [])) }

    /// Where it is: the venue, else who's showing it (sagg lists the gallery as organiser).
    var place: String { venue ?? organiser ?? "" }
    var isMuseum: Bool { kind == "museum" }

    /// Card images, best first.
    var images: [URL] { unique([image, thumb].compactMap { $0 }).compactMap(URL.init(string:)) }

    // Worked out from the dates on the phone, so they never go stale between runs.
    func isOn(_ today: String) -> Bool { opens <= today && closes >= today }
    func isSoon(_ today: String) -> Bool { opens > today }
    func isClosed(_ today: String) -> Bool { closes < today }
    /// On now, and its last day is at most 14 days away.
    func closingSoon(_ today: String) -> Bool { isOn(today) && ArtDay.days(from: today, to: closes) <= 14 }
    /// Opened over a year ago (a museum's permanent galleries, a long residency).
    func longRunning(_ today: String) -> Bool { opens < ArtDay.add(-365, to: today) }

    /// The opening night, if it's a real date and time.
    var openingNight: String? {
        guard let opening, SGT.date(fromStamp: opening) != nil, opening.count >= 16 else { return nil }
        return opening
    }

    /// What Want to See keeps, for when no site lists it any more.
    var snapshot: WantShow {
        WantShow(title: title, keys: allKeys, place: place.isEmpty ? nil : place, image: image ?? thumb,
                 opens: opens, closes: closes, links: links)
    }
}

/// An exhibition on Want to See (art-want.json, by show id).
struct WantShow: Codable, Hashable {
    var title: String
    var keys: [String]?
    var place: String?
    var image: String?
    var opens: String?
    var closes: String?
    var links: [ShowLink]?
    var added: String?

    /// A stand-in show for its page once no site lists it.
    func show(id: String) -> Show {
        Show(id: id, keys: keys, title: title, opens: opens ?? closes ?? "", closes: closes ?? "", venue: place,
             image: image, links: links)
    }
}

/// Days as "YYYY-MM-DD", Singapore time.
enum ArtDay {
    private static func display(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.timeZone = SGT.zone
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let shortFormat = display("EEEdMMM")
    private static let longFormat = display("dMMMy")
    private static let monthFormat = display("MMMy")

    static func days(from a: String, to b: String) -> Int {
        guard let da = SGT.date(fromDay: a), let db = SGT.date(fromDay: b) else { return 0 }
        return SGT.calendar.dateComponents([.day], from: da, to: db).day ?? 0
    }

    static func add(_ days: Int, to day: String) -> String {
        guard let date = SGT.date(fromDay: day), let moved = SGT.calendar.date(byAdding: .day, value: days, to: date)
        else { return day }
        return SGT.day(moved)
    }

    /// The Monday of its week.
    static func weekStart(_ day: String) -> String {
        guard let date = SGT.date(fromDay: day) else { return day }
        let weekday = SGT.calendar.component(.weekday, from: date) // 1 = Sunday
        return add(-((weekday + 5) % 7), to: day)
    }

    /// "Sat 31 Jan"
    static func short(_ day: String) -> String { SGT.date(fromDay: day).map(shortFormat.string(from:)) ?? day }
    /// "31 Jan 2027"
    static func long(_ day: String) -> String { SGT.date(fromDay: day).map(longFormat.string(from:)) ?? day }
    /// "Jan 2027"
    static func month(_ day: String) -> String { SGT.date(fromDay: day).map(monthFormat.string(from:)) ?? day }

    /// "Sat 31 Jan" within the next ten months, else "Jan 2029" (permanent galleries).
    static func until(_ day: String, today: String) -> String {
        days(from: today, to: day) > 300 ? month(day) : short(day)
    }

    /// "16 Oct 2026 – 31 Jan 2027"
    static func range(_ opens: String, _ closes: String) -> String {
        opens == closes ? long(opens) : "\(long(opens)) – \(long(closes))"
    }
}

extension Show {
    /// "Opens Fri 16 Jan", "Last day today", "Closes tomorrow", "Until Sat 31 Jan", "Closed".
    func status(_ today: String) -> String {
        if isSoon(today) {
            return opens == ArtDay.add(1, to: today) ? "Opens tomorrow" : "Opens \(ArtDay.short(opens))"
        }
        if isClosed(today) { return "Closed" }
        if closes == today { return "Last day today" }
        if closes == ArtDay.add(1, to: today) { return "Closes tomorrow" }
        return "Until \(ArtDay.until(closes, today: today))"
    }

    /// "Opening night Fri 16 Jan, 7:00 PM"
    var openingLine: String? {
        openingNight.map { "Opening night \(ArtDay.short(String($0.prefix(10)))), \(SGT.time($0))" }
    }
}
