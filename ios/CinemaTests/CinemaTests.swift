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

/// Letterboxd refuses GitHub's servers, so the phone looks up the ratings the data lacks.
@MainActor
final class LetterboxdTests: XCTestCase {
    func testReadsTheRatingOnAFilmPage() {
        XCTAssertEqual(Letterboxd.parse(#"<meta name="twitter:data2" content="3.84 out of 5" />"#), 3.8)
        XCTAssertEqual(Letterboxd.parse(#"{"aggregateRating":{"bestRating":5,"ratingValue":4.27,"#), 4.3)
        XCTAssertNil(Letterboxd.parse("<html>Not enough ratings yet</html>"))
    }

    func testWhatAnAnswerMeans() {
        let page = URL(string: "https://letterboxd.com/film/the-matrix/")!
        let html = #"<meta name="twitter:data2" content="4.21 out of 5" />"#
        XCTAssertEqual(Letterboxd.outcome(status: 200, finalURL: page, html: html),
                       .page(rating: 4.2, url: page.absoluteString))
        XCTAssertEqual(Letterboxd.outcome(status: 200, finalURL: URL(string: "https://letterboxd.com/tmdb/603/"), html: ""),
                       .page(rating: nil, url: nil))
        XCTAssertEqual(Letterboxd.outcome(status: 404, finalURL: nil, html: ""), .missing)
        XCTAssertEqual(Letterboxd.outcome(status: 403, finalURL: nil, html: ""), .refused)
        XCTAssertEqual(Letterboxd.outcome(status: 429, finalURL: nil, html: ""), .refused)
        XCTAssertEqual(Letterboxd.outcome(status: 200, finalURL: page, html: "<title>Just a moment...</title>"), .refused)
        XCTAssertEqual(Letterboxd.outcome(status: 503, finalURL: nil, html: ""), .failed)
    }

    func testAsksAgainOnlyAfterAWhile() {
        let now = Date()
        let daysAgo = { (n: Double) in now.addingTimeInterval(-n * 24 * 3600) }
        var saved = Letterboxd.Saved()
        saved.films["1"] = .init(rating: 4.0, url: "u", checked: daysAgo(2))  // rated: weekly
        saved.films["2"] = .init(rating: 3.0, url: "u", checked: daysAgo(8))
        saved.films["3"] = .init(rating: nil, url: "u", checked: daysAgo(1))  // no rating yet: every 3 days
        saved.films["4"] = .init(rating: nil, url: "u", checked: daysAgo(4))
        saved.films["5"] = .init(rating: nil, url: nil, checked: daysAgo(4))  // not on Letterboxd: fortnightly
        XCTAssertEqual(Letterboxd.due(["1", "2", "3", "4", "5", "6"], saved: saved, now: now), ["2", "4", "6"])
        saved.pausedUntil = now.addingTimeInterval(3600)
        XCTAssertEqual(Letterboxd.due(["6"], saved: saved, now: now), [], "Letterboxd said no: wait")
    }

    func testThePhonesRatingFillsOnlyAGap() throws {
        let folder = try tempFolder()
        var saved = Letterboxd.Saved()
        saved.films["603"] = .init(rating: 4.3, url: "https://letterboxd.com/film/the-matrix/", checked: Date())
        saved.films["693134"] = .init(rating: 1.0, url: nil, checked: Date())
        Letterboxd.save(saved, to: folder.appending(path: Letterboxd.fileName))
        let catalog = Catalog(cacheFolder: folder)
        XCTAssertTrue(catalog.ingest("live.json", try fixture("live-sample")))
        catalog.rebuild()

        let matrix = try XCTUnwrap(catalog.films.first { $0.rating?.tmdbID == "603" }?.rating)
        XCTAssertEqual(matrix.film.letterboxd, 4.3)
        XCTAssertEqual(matrix.letterboxdURL?.absoluteString, "https://letterboxd.com/film/the-matrix/")
        XCTAssertEqual(matrix.film.imdb, 8.7)

        let dune = try XCTUnwrap(catalog.items.first { $0.key == "shaw:2111" })
        XCTAssertEqual(catalog.rating(for: [dune])?.film.letterboxd, 4.4, "the data's own rating wins")

        let missing = catalog.missingLetterboxd
        XCTAssertTrue(missing.contains("603"))
        XCTAssertTrue(missing.contains("1003596"))
        XCTAssertFalse(missing.contains("693134"))
        XCTAssertEqual(Set(missing).count, missing.count, "each film once, though it is at several cinemas")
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
