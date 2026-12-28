import XCTest
@testable import Cinema

private func fixture(_ name: String) throws -> Data {
    let bundle = Bundle(for: FilmKeyTests.self)
    let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "\(name).json is missing from the test bundle")
    return try Data(contentsOf: url)
}

private func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// The app merges films across cinemas exactly as the web app does.
final class FilmKeyTests: XCTestCase {
    private struct Case: Decodable {
        let title: String
        let clean: String
        let key: String
        let variants: [String]
    }

    /// title-keys.json: real titles run through site/app.js (cleanTitle, filmKey, variants).
    func testMatchesTheWebApp() throws {
        let cases = try JSONDecoder().decode([Case].self, from: fixture("title-keys"))
        XCTAssertGreaterThan(cases.count, 100)
        for c in cases {
            XCTAssertEqual(FilmKey.clean(c.title), c.clean, "cleanTitle(\(c.title))")
            XCTAssertEqual(FilmKey.key(c.title), c.key, "filmKey(\(c.title))")
            XCTAssertEqual(FilmKey.variants(c.title), c.variants, "variants(\(c.title))")
        }
    }
}

@MainActor
final class CatalogTests: XCTestCase {
    private func catalog() throws -> Catalog {
        let catalog = Catalog(cacheFolder: try tempFolder())
        XCTAssertTrue(catalog.ingest("live.json", try fixture("live-sample")))
        XCTAssertTrue(catalog.ingest("showtimes.json", try fixture("showtimes-sample")))
        catalog.rebuild()
        return catalog
    }

    func testMergesAFilmAcrossCinemas() throws {
        let film = try XCTUnwrap(try catalog().byKey["avengers doomsday"])
        XCTAssertEqual(film.title, "Marvel Studios’ Avengers: Doomsday")
        XCTAssertEqual(film.sources, ["gv", "shaw"])
        XCTAssertEqual(film.items.count, 6)
        XCTAssertEqual(film.showing, .now)
        XCTAssertEqual(film.onSale, [], "only coming-soon films are marked on sale")
        XCTAssertFalse(film.posters.isEmpty)
    }

    func testComingSoonOnSale() throws {
        let film = try XCTUnwrap(try catalog().byKey["the fellow who rejected college"])
        XCTAssertEqual(film.showing, .soon)
        XCTAssertEqual(film.onSale, ["sfs"])
    }

    func testFutureScreeningsSoonestFirst() throws {
        let film = try XCTUnwrap(try catalog().byKey["the matrix"])
        XCTAssertEqual(film.sessions.map(\.start), ["2099-01-02T13:30", "2099-01-02T21:15"])
        XCTAssertEqual(film.sessions.first?.venue, "Hall 1")
        XCTAssertEqual(film.sessions.last?.soldOut, true)
        XCTAssertEqual(film.sessions.first?.source, "filmhouse")
    }

    /// Lido's times (data/lido.json) are for the film page only, by night and kind of hall.
    func testLidoTimes() throws {
        let catalog = try catalog()
        XCTAssertTrue(catalog.lidoSessions(for: "avengers doomsday").isEmpty)
        let lido = """
        {"updated": "2026-12-28T14:32:05+08:00", "items": {"avengers doomsday": [
          {"start": "2001-01-01T10:00", "url": "https://shaw.sg/old"},
          {"start": "2099-01-02T12:30", "url": "https://shaw.sg/a", "venue": "Premiere", "note": "Sold out"},
          {"start": "2099-01-02T12:30", "url": "https://shaw.sg/a"},
          {"start": "2099-01-02T20:00", "url": "https://shaw.sg/a", "title": "Avengers: Doomsday (2D | INFINITY VISION)"},
          {"start": "2099-01-02T19:40", "url": "https://shaw.sg/a", "venue": "IMAX"},
          {"start": "2099-01-03T00:45", "url": "https://shaw.sg/a", "venue": "IMAX", "night": "2099-01-02"},
          {"start": "2099-01-03T10:00", "url": "https://shaw.sg/b", "venue": "Dreamers"}]}}
        """
        XCTAssertTrue(catalog.ingest("lido.json", Data(lido.utf8)))
        catalog.rebuild()
        let sessions = catalog.lidoSessions(for: "avengers doomsday")
        XCTAssertEqual(sessions.count, 6, "past ones dropped")
        XCTAssertEqual(Set(sessions.map(\.id)).count, 6, "two halls can start it at the same minute")
        XCTAssertEqual(unique(sessions.map(\.day)), ["2099-01-02", "2099-01-03"])
        let halls = HallTimes.groups(sessions.filter { $0.day == "2099-01-02" })
        XCTAssertEqual(halls.map(\.label), ["IMAX", "Halls", "Halls · 2D | INFINITY VISION", "Premiere"])
        XCTAssertEqual(halls[0].sessions.map(\.start), ["2099-01-02T19:40", "2099-01-03T00:45"])
        XCTAssertTrue(halls[3].sessions[0].soldOut)
        XCTAssertEqual(catalog.lidoChecked.map(SGT.stamp), "2026-12-28T14:32")
        // Not on the cards, Next Screening or Want to See notifications.
        XCTAssertEqual(catalog.byKey["avengers doomsday"]?.sessions, [])
    }

    func testUnlistedFilmsAreOnlyInNew() throws {
        let catalog = try catalog()
        XCTAssertNil(catalog.byKey["dune part two"])
        XCTAssertTrue(catalog.newItems(hiding: []).contains { $0.title == "Dune Part Two (Re-Issue)" })
        XCTAssertFalse(catalog.newItems(hiding: ["shaw"]).contains { $0.source == "shaw" })
    }

    func testHidingACinema() throws {
        let films = try catalog().visibleFilms(hiding: ["gv"])
        let film = try XCTUnwrap(films.first { $0.key == "avengers doomsday" })
        XCTAssertEqual(film.sources, ["shaw"])
    }

    func testSearch() throws {
        let catalog = try catalog()
        XCTAssertEqual(catalog.search(catalog.films, "avengers").map(\.key), ["avengers doomsday"])
        XCTAssertEqual(catalog.search(catalog.films, "").count, catalog.films.count)
    }

    func testEveryMatchedFilmLinksToLetterboxd() throws {
        let catalog = try catalog()
        let rating = { (id: String) in catalog.films.first { $0.rating?.tmdbID == id }?.rating }
        // No Letterboxd rating or page known (checked after Letterboxd blocked the run): its TMDb link.
        XCTAssertEqual(try XCTUnwrap(rating("603")).letterboxdURL?.absoluteString, "https://letterboxd.com/tmdb/603/")
        // Not rated yet, but its page is known.
        XCTAssertEqual(try XCTUnwrap(rating("1003596")).letterboxdURL?.absoluteString,
                       "https://letterboxd.com/film/avengers-doomsday/")
    }

    func testLetterboxdBox() throws {
        let films = try catalog().films
        let matrix = try XCTUnwrap(films.first { $0.rating?.tmdbID == "603" })
        XCTAssertTrue(matrix.hasRatings)
        XCTAssertEqual(try XCTUnwrap(matrix.rating).letterboxdBox(light: false)?.absoluteString,
                       "https://embed.letterboxd.com/tmdb/603/embed-histogram/?notitle=true&nobackground=true&theme=dark")
        XCTAssertEqual(try XCTUnwrap(matrix.rating).letterboxdBox(light: true)?.query()?.hasSuffix("theme=light"), true)
        XCTAssertNil(Rating(tmdbID: "603\"><b>", film: try XCTUnwrap(matrix.rating).film).letterboxdBox(light: true))

        // Not out yet and rated by nobody: no box. Showing, it has one even before IMDb has a rating.
        var unreleased = try XCTUnwrap(films.first { $0.rating?.tmdbID == "1003596" })
        XCTAssertNil(unreleased.rating?.film.imdb)
        XCTAssertTrue(unreleased.hasRatings)
        unreleased.showing = .soon
        XCTAssertFalse(unreleased.hasRatings)
        unreleased.rating = nil
        unreleased.showing = .now
        XCTAssertFalse(unreleased.hasRatings, "no TMDb match, nothing to look up")
    }

    func testReadsWhatItCached() throws {
        let folder = try tempFolder()
        try fixture("live-sample").write(to: folder.appending(path: "live.json"))
        let catalog = Catalog(cacheFolder: folder)
        catalog.loadCache()
        XCTAssertTrue(catalog.loaded)
        XCTAssertNotNil(catalog.byKey["avengers doomsday"])
    }

    func testRejectsSomethingElse() throws {
        let catalog = Catalog(cacheFolder: try tempFolder())
        XCTAssertFalse(catalog.ingest("live.json", Data("<html>".utf8)))
    }
}

@MainActor
final class PersonalTests: XCTestCase {
    /// A backup as the web app's "Back up" writes it.
    private let webBackup = """
    {"app":"cinema","version":1,"saved":"2026-12-01T10:00:00.000Z",
     "want":{"the cockpit":{"title":"The Cockpit (2015)","poster":null,"url":"https://example.com/c","added":"2026-11-30T01:00:00.000Z"}},
     "tickets":[
      {"id":"a1","title":"The Matrix","start":"2099-01-02T19:30","cinema":"Filmhouse · Hall 2","seats":"F7, F8","ref":"","link":"","poster":null,"url":null,"image":true,"added":"2026-11-30T01:00:00.000Z"},
      {"id":"bad","title":"No time","start":"tomorrow"}
     ],
     "images":{"a1":"data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AVN//2Q=="}}
    """

    func testRestoresAWebBackupOnce() throws {
        let personal = Personal(folder: try tempFolder())
        let first = try personal.restore(Data(webBackup.utf8))
        XCTAssertEqual(first.films, 1)
        XCTAssertEqual(first.tickets, 1, "the ticket without a valid start is skipped")
        XCTAssertTrue(personal.wants(FilmKey.key("The Cockpit")))
        let ticket = try XCTUnwrap(personal.tickets.first)
        XCTAssertEqual(ticket.image, true)
        XCTAssertNotNil(personal.image(for: ticket))
        let again = try personal.restore(Data(webBackup.utf8))
        XCTAssertEqual(again.films, 0)
        XCTAssertEqual(again.tickets, 0)
    }

    func testBackupRoundTrip() throws {
        let personal = Personal(folder: try tempFolder())
        _ = try personal.restore(Data(webBackup.utf8))
        let other = Personal(folder: try tempFolder())
        let counts = try other.restore(personal.backup())
        XCTAssertEqual(counts.films, 1)
        XCTAssertEqual(counts.tickets, 1)
        XCTAssertNotNil(other.tickets.first.flatMap(other.image(for:)))
    }

    func testListsSurviveARestart() throws {
        let folder = try tempFolder()
        let personal = Personal(folder: folder)
        personal.toggleWant("dune", WantFilm(title: "Dune"))
        let ticket = Ticket(id: "t1", title: "Dune", start: "2099-01-01T20:00")
        personal.save(ticket, image: nil, removeImage: false, isNew: true)
        XCTAssertFalse(personal.wants("dune"), "booking moves a film from Want to See to Tickets")
        let reopened = Personal(folder: folder)
        XCTAssertEqual(reopened.tickets.map(\.id), ["t1"])
        XCTAssertEqual(reopened.upcoming().count, 1)
    }

    func testRejectsOtherFiles() {
        let personal = Personal(folder: try? tempFolder())
        XCTAssertThrowsError(try personal.restore(Data(#"{"app":"other"}"#.utf8)))
    }
}

final class SGTTests: XCTestCase {
    func testStampsAreSingaporeTime() throws {
        let date = try XCTUnwrap(SGT.date(fromStamp: "2026-10-30T16:10"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_793_347_800) // 08:10 UTC
        XCTAssertEqual(SGT.stamp(date), "2026-10-30T16:10")
        XCTAssertEqual(SGT.shortDay(SGT.day()), "Today")
        XCTAssertEqual(SGT.pastDay(SGT.day(Date().addingTimeInterval(-86_400))), "Yesterday")
    }

    func testDuration() {
        XCTAssertEqual(Fmt.duration(112), "1h 52m")
        XCTAssertEqual(Fmt.duration(120), "2h")
        XCTAssertEqual(Fmt.duration(45), "45m")
    }
}

/// The widget's links open the right tab and film or tickets.
@MainActor
final class DeepLinkTests: XCTestCase {
    func testFilmLink() throws {
        let key = "in the mood for love (2000)" // spaces and brackets survive the URL
        let request = try XCTUnwrap(OpenRequest(url: DeepLink.film(key, tab: "new")))
        XCTAssertEqual(request.tab, .new)
        XCTAssertEqual(request.pick, .film(key))
        XCTAssertFalse(request.eticket)
    }

    func testTicketLink() throws {
        let request = try XCTUnwrap(OpenRequest(url: DeepLink.ticket("t1", eticket: true)))
        XCTAssertEqual(request.tab, .tickets)
        XCTAssertEqual(request.pick, .ticket("t1"))
        XCTAssertTrue(request.eticket)
    }

    func testTabAndOtherLinks() throws {
        XCTAssertNil(try XCTUnwrap(OpenRequest(url: DeepLink.tab("want"))).pick)
        XCTAssertNil(OpenRequest(url: URL(string: "https://maxyongg.github.io/hobbies/")!))
        XCTAssertNil(OpenRequest(url: URL(string: "cinema://open?tab=nowhere")!))
    }
}

/// Cinema tags break lines in the same place when measured and when placed.
@MainActor
final class FlowLayoutTests: XCTestCase {
    func testWrapsOnlyWhatDoesNotFit() {
        let flow = FlowLayout(spacing: 4, lineSpacing: 4)
        let tags = [CGSize(width: 70, height: 20), CGSize(width: 40, height: 20)]
        XCTAssertEqual(flow.arrange(sizes: tags, width: 150).size, CGSize(width: 114, height: 20))
        // Its own measured width, a fraction narrower once rounded to pixels: still one line.
        XCTAssertEqual(flow.arrange(sizes: tags, width: 113.67).size.height, 20)
        XCTAssertEqual(flow.arrange(sizes: tags, width: 100).size, CGSize(width: 70, height: 44))
        XCTAssertEqual(flow.arrange(sizes: tags, width: 100).frames[1].origin, CGPoint(x: 0, y: 24))
    }
}

/// Want to See notifications: news only, once, and never for a film's first sighting.
@MainActor
final class WantWatchTests: XCTestCase {
    func testWhatCountsAsNews() {
        let names = ["filmhouse": "Filmhouse", "shaw": "Shaw"]
        var new = WantWatch.Seen(cinemas: ["shaw", "filmhouse"], now: ["shaw"], onSale: ["filmhouse"])
        new.screenings = ["filmhouse|2099-01-02T21:15", "filmhouse|2099-01-03T13:30", "filmhouse|2099-01-04T13:30",
                          "filmhouse|2099-01-05T13:30", "filmhouse|2001-01-01T10:00"]
        let lines = WantWatch.lines(old: WantWatch.Seen(), new: new, names: names, now: "2026-12-18T12:00")
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], "Now showing at Shaw")
        XCTAssertEqual(lines[1], "Coming soon to Filmhouse")
        XCTAssertEqual(lines[2], "Tickets on sale at Filmhouse")
        XCTAssertTrue(lines[3].hasPrefix("4 new screenings: "), lines[3])  // the past one doesn't count
        XCTAssertTrue(lines[3].hasSuffix(" and 1 more"), lines[3])
        XCTAssertEqual(WantWatch.lines(old: new, new: new, names: names, now: "2026-12-18T12:00"), [])
    }

    func testWhatIsKept() {
        let old = WantWatch.Seen(cinemas: ["filmhouse"], now: ["filmhouse"], onSale: [],
                                 screenings: ["filmhouse|2099-01-02T21:15", "filmhouse|2001-01-01T10:00"])
        // A run without Filmhouse's times (its check failed) forgets nothing.
        let kept = WantWatch.merge(old, WantWatch.Seen(cinemas: ["filmhouse"], now: ["filmhouse"]), now: "2026-12-18T12:00")
        XCTAssertEqual(kept.screenings, ["filmhouse|2099-01-02T21:15"])
        XCTAssertEqual(kept.now, ["filmhouse"])
        // No cinema lists it any more: its return will be news.
        XCTAssertEqual(WantWatch.merge(old, WantWatch.Seen(), now: "2026-12-18T12:00").cinemas, [])
    }

    func testNotifiesOnceAndNeverOnFirstSight() throws {
        let folder = try tempFolder()
        let file = folder.appending(path: "watch.json")
        let catalog = Catalog(cacheFolder: folder)
        XCTAssertTrue(catalog.ingest("live.json", try fixture("live-sample")))
        XCTAssertTrue(catalog.ingest("showtimes.json", try fixture("showtimes-sample")))
        catalog.rebuild()
        let matrix = try XCTUnwrap(catalog.films.first { $0.rating?.tmdbID == "603" })
        let personal = Personal(folder: folder)
        personal.toggleWant(matrix.key, matrix.snapshot)

        XCTAssertEqual(WantWatch.check(catalog: catalog, personal: personal, file: file, now: "2026-12-18T12:00"), [],
                       "first sight: only recorded")
        // As if it had been coming soon, with one screening fewer, at the last look.
        var saved = WantWatch.load(file)
        var seen = try XCTUnwrap(saved[matrix.key])
        seen.now = []
        seen.screenings.remove(try XCTUnwrap(seen.screenings.first))
        saved[matrix.key] = seen
        try JSONEncoder().encode(saved).write(to: file)

        let alerts = WantWatch.check(catalog: catalog, personal: personal, file: file, now: "2026-12-18T12:00")
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.key, matrix.key)
        XCTAssertEqual(alerts.first?.title, matrix.title)
        let body = try XCTUnwrap(alerts.first?.body)
        XCTAssertTrue(body.hasPrefix("Now showing at Filmhouse\nNew screening: "), body)
        XCTAssertEqual(WantWatch.check(catalog: catalog, personal: personal, file: file, now: "2026-12-18T12:00"), [],
                       "told once")

        personal.toggleWant(matrix.key, matrix.snapshot)
        _ = WantWatch.check(catalog: catalog, personal: personal, file: file, now: "2026-12-18T12:00")
        XCTAssertNil(WantWatch.load(file)[matrix.key], "off the list: forgotten")
    }
}

/// A tapped notification opens the film (or tab, or page) it's about.
final class NotificationLinkTests: XCTestCase {
    func testWhereATapGoes() {
        let push: [AnyHashable: Any] = ["aps": ["alert": ["title": "New at Filmhouse"]], "tab": "new",
                                        "film": "Blade Runner (4K Restoration)", "url": "https://filmhouse.sg/x"]
        XCTAssertEqual(NotificationLink.url(push), DeepLink.film(FilmKey.key("Blade Runner (4K Restoration)"), tab: "new"))
        XCTAssertEqual(NotificationLink.url(["tab": "want", "key": "blade runner"]), DeepLink.film("blade runner", tab: "want"))
        XCTAssertEqual(NotificationLink.url(["tab": "new"]), DeepLink.tab("new"))
        let run = "https://github.com/maxyongg/hobbies/actions/runs/1"
        XCTAssertEqual(NotificationLink.url(["url": run]), URL(string: run))
        XCTAssertNil(NotificationLink.url(["url": "javascript:alert(1)"]))
        XCTAssertNil(NotificationLink.url([:]))
    }
}

@MainActor
final class NotificationChoiceTests: XCTestCase {
    func testNewFilmsAndWantToSeeOnAtFirstProblemsOff() {
        let defaults = UserDefaults(suiteName: "notification-choices-\(UUID())")!
        let first = Notifications(defaults: defaults)
        XCTAssertTrue(first.isOn(.films))
        XCTAssertTrue(first.isOn(.want))
        XCTAssertFalse(first.isOn(.problems))
        XCTAssertEqual(Notifications.Kind.films.topic, "films")
        XCTAssertNil(Notifications.Kind.want.topic)

        // Kept for the next launch (Firebase is off in tests, so no topic changes).
        first.set(.problems, true)
        first.set(.want, false)
        let next = Notifications(defaults: defaults)
        XCTAssertTrue(next.isOn(.problems))
        XCTAssertFalse(next.isOn(.want))
        XCTAssertTrue(next.isOn(.films))
    }
}
