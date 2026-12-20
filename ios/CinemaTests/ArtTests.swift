import XCTest
@testable import Cinema

// The art beta (2.0): art-sample.json is a few real shows from art-live.json (20 Dec 2026),
// plus one without a title or closing date.

private func artSample() throws -> Data {
    let bundle = Bundle(for: ArtTests.self)
    let url = try XCTUnwrap(bundle.url(forResource: "art-sample", withExtension: "json"), "art-sample.json is missing")
    return try Data(contentsOf: url)
}

private func emptyFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
final class ArtTests: XCTestCase {
    /// A Sunday.
    private let today = "2026-12-20"
    private let merged = "sagg:old-gods-new-city"
    private let longRunning = "sagg:deep-cuts-2"
    private let lastDay = "sagg:christmas-sale-3"
    private let openingNight = "artrabbit:sea-focus-2027-explores-the-theme-better-worlds-for-its-ninth-edition"
    private let nextWeek = "sagg:the-enduring-vision-of-l-s-james-a-commemorative-exhibition-of-life-and-faith"
    private let new = "artrabbit:masterpiece-collectibles-show-2026-singapore-transport-culture"

    private func catalog() throws -> ArtCatalog {
        let art = ArtCatalog(cacheFolder: try emptyFolder())
        XCTAssertTrue(art.ingest(try artSample()))
        return art
    }

    func testReadsArtLive() throws {
        let art = try catalog()
        XCTAssertTrue(art.loaded)
        XCTAssertEqual(art.shows.count, 7, "the show without a title is skipped, not the file")
        XCTAssertEqual(art.sourceName("sagg"), "sagg.info")
        XCTAssertEqual(art.sourceName("artrabbit"), "ArtRabbit")
        XCTAssertNotNil(art.checked)
        XCTAssertEqual(art.problems, [])
        let show = try XCTUnwrap(art.show(merged))
        XCTAssertEqual(show.links?.map(\.source), ["sagg", "artrabbit"])
        XCTAssertEqual(art.show("artrabbit:old-gods-new-city")?.id, merged, "found by either site's key")
        XCTAssertEqual(show.place, "Ames Yavuz")
        XCTAssertEqual(try XCTUnwrap(art.show(longRunning)).place, "Singapore Art Museum (SAM)", "sagg's organiser when there's no venue")
        let museum = try XCTUnwrap(art.show("artrabbit:david-attenboroughs-first-life"))
        XCTAssertEqual(museum.summaryFrom, "ArtScience Museum", "a description from the museum's own site")
        XCTAssertEqual(museum.links?.map { art.linkName($0) }, ["ArtRabbit", "ArtScience Museum"])
        XCTAssertNil(show.summaryFrom, "sagg's description")
        XCTAssertFalse(art.ingest(Data("<html>".utf8)))
        XCTAssertEqual(art.shows.count, 7, "a bad download keeps the last listings")
    }

    func testOnNowOpeningSoonAndNew() throws {
        let art = try catalog()
        XCTAssertEqual(Set(art.onNow(today: today).map(\.id)),
                       [merged, longRunning, "artrabbit:david-attenboroughs-first-life", lastDay, new])
        XCTAssertEqual(art.opening(today: today).map(\.id), [nextWeek, openingNight], "soonest first")
        XCTAssertEqual(art.newShows(today: today).map(\.id), [new])
        XCTAssertEqual(art.newShows(today: "2026-12-21"), [], "a closed show leaves New")
        XCTAssertEqual(ArtCatalog.search(art.shows, "attenborough").count, 1)
        XCTAssertEqual(ArtCatalog.search(art.shows, "ames yavuz").map(\.id), [merged], "the venue counts")
        XCTAssertEqual(ArtCatalog.search(art.shows, "").count, 7)
        XCTAssertEqual(art.shows.filter(ArtKind.museum.includes).count, 2)
    }

    func testDatesAreWorkedOutOnThePhone() throws {
        let art = try catalog()
        let show = try XCTUnwrap(art.show(merged)) // 21 Nov – 23 Dec 2026
        XCTAssertTrue(show.closingSoon(today))
        XCTAssertFalse(show.longRunning(today))
        XCTAssertEqual(show.status(today), "Until \(ArtDay.short("2026-12-23"))")
        XCTAssertEqual(show.status("2026-12-22"), "Closes tomorrow")
        XCTAssertEqual(show.status("2026-12-24"), "Closed")
        XCTAssertFalse(show.closingSoon("2026-12-01"))
        XCTAssertTrue(try XCTUnwrap(art.show(longRunning)).longRunning(today))
        XCTAssertEqual(try XCTUnwrap(art.show(lastDay)).status(today), "Last day today")
        let soon = try XCTUnwrap(art.show(nextWeek))
        XCTAssertEqual(soon.status(today), "Opens \(ArtDay.short("2026-12-24"))")
        XCTAssertEqual(soon.status("2026-12-23"), "Opens tomorrow")
        let fair = try XCTUnwrap(art.show(openingNight))
        XCTAssertEqual(fair.openingNight, "2027-01-21T19:00")
        XCTAssertTrue(fair.openingLine?.hasPrefix("Opening night ") == true)
        XCTAssertNil(soon.openingLine)
    }

    func testDays() {
        XCTAssertEqual(ArtDay.weekStart(today), "2026-12-14", "Sunday belongs to the week from Monday")
        XCTAssertEqual(ArtDay.weekStart("2026-12-24"), "2026-12-21")
        XCTAssertEqual(ArtDay.weekStart("2026-12-21"), "2026-12-21")
        XCTAssertEqual(ArtDay.days(from: today, to: "2027-01-03"), 14)
        XCTAssertEqual(ArtDay.add(-7, to: "2027-01-03"), "2026-12-27")
        XCTAssertEqual(ArtDay.add(1, to: "2026-12-31"), "2027-01-01")
        XCTAssertEqual(ArtDay.until("2029-06-30", today: today), ArtDay.month("2029-06-30"), "far off: just the month")
    }

    func testReminderAWeekBeforeClosing() throws {
        let now = try XCTUnwrap(SGT.date(fromStamp: "2026-12-20T12:00"))
        XCTAssertEqual(ArtReminders.date(closes: "2026-12-31", now: now).map { SGT.stamp($0) }, "2026-12-24T10:00")
        XCTAssertNil(ArtReminders.date(closes: "2026-12-23", now: now), "less than a week left: no reminder")
        XCTAssertNil(ArtReminders.date(closes: "", now: now))

        let art = try catalog()
        let personal = Personal(folder: try emptyFolder())
        personal.toggleWant(try XCTUnwrap(art.show(merged)))      // closes 23 Dec: too late
        personal.toggleWant(try XCTUnwrap(art.show(longRunning))) // closes 31 Dec
        let plan = ArtReminders.plan(personal: personal, art: art, now: now)
        XCTAssertEqual(plan.map(\.id), [ArtReminders.prefix + longRunning])
        XCTAssertEqual(plan.first.map { SGT.stamp($0.date) }, "2026-12-24T10:00")
        XCTAssertEqual(plan.first?.title, "DEEP CUTS")
        XCTAssertTrue(plan.first?.body.hasPrefix("Closing in a week at Singapore Art Museum (SAM)") == true)
    }

    func testWantToSeeExhibitions() throws {
        let folder = try emptyFolder()
        let art = try catalog()
        let personal = Personal(folder: folder)
        let show = try XCTUnwrap(art.show(merged))
        personal.toggleWant(show)
        XCTAssertTrue(personal.wants(show))
        // The same show, later listed with ArtRabbit's id first: still on the list.
        var relisted = show
        relisted.id = "artrabbit:old-gods-new-city"
        XCTAssertTrue(personal.wants(relisted))
        XCTAssertEqual(art.show("gone:1", personal.artWant[show.id]).map(\.id), merged, "found by its keys")

        let reopened = Personal(folder: folder)
        XCTAssertEqual(Array(reopened.artWant.keys), [merged])
        XCTAssertTrue(reopened.want.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "lists.json").path(percentEncoded: false)),
                       "exhibitions don't touch the film lists' file (1.5.1 reads it)")
        // Once no site lists it, its page comes from what was saved.
        let saved = try XCTUnwrap(reopened.artWant[merged]).show(id: merged)
        XCTAssertEqual(saved.title, show.title)
        XCTAssertEqual(saved.closes, show.closes)
        XCTAssertEqual(saved.links, show.links)

        reopened.toggleWant(relisted)
        XCTAssertTrue(reopened.artWant.isEmpty, "taken off by either id")
    }

    func testBackupsCarryExhibitions() throws {
        let art = try catalog()
        let personal = Personal(folder: try emptyFolder())
        XCTAssertFalse(String(decoding: personal.backup(), as: UTF8.self).contains("\"art\""),
                       "no art key without exhibitions: backups stay as 1.5.1 wrote them")
        personal.toggleWant("dune", WantFilm(title: "Dune"))
        personal.toggleWant(try XCTUnwrap(art.show(openingNight)))
        let other = Personal(folder: try emptyFolder())
        let first = try other.restore(personal.backup())
        XCTAssertEqual(first.films, 1)
        XCTAssertEqual(first.shows, 1)
        XCTAssertEqual(other.artWant[openingNight]?.title, art.show(openingNight)?.title)
        let again = try other.restore(personal.backup())
        XCTAssertEqual(again.shows, 0, "restoring twice adds nothing")
    }

    func testExhibitionLinks() throws {
        let id = "sagg:old gods, new city" // survives the URL
        let request = try XCTUnwrap(OpenRequest(url: DeepLink.show(id, tab: "want")))
        XCTAssertEqual(request.tab, .want)
        XCTAssertEqual(request.pick, .show(id))
        XCTAssertEqual(NotificationLink.url(["tab": "want", "show": merged]), DeepLink.show(merged, tab: "want"))
    }
}
