import Foundation
import Observation
import UIKit

/// A film on the Want to See list (the same fields as the web app's backup).
struct WantFilm: Codable, Hashable {
    var title: String
    var poster: String?
    var url: String?
    var added: String?
}

struct Ticket: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    /// "2026-11-22T19:30", Singapore time
    var start: String
    var cinema: String?
    var seats: String?
    var ref: String?
    var link: String?
    var poster: String?
    var url: String?
    /// A screenshot of the e-ticket is saved with it.
    var image: Bool?
    var added: String?

    var day: String { String(start.prefix(10)) }
}

/// Want to See and Tickets: kept on this iPhone only (Storage.personal), never on the
/// public site. Back up / restore uses the web app's backup format, so lists move both ways.
/// Exhibitions on Want to See (the art beta, 2.0) have a file of their own, art-want.json, so
/// going back to 1.5.1 leaves the film lists as they were.
@MainActor @Observable
final class Personal {
    /// By film key, so a film lights up at whichever cinemas list it.
    private(set) var want: [String: WantFilm] = [:]
    private(set) var tickets: [Ticket] = []
    /// Exhibitions, by show id (ArtCatalog finds them by any of their sites' keys too).
    private(set) var artWant: [String: WantShow] = [:]
    var saveError: String?

    /// A ticket counts as upcoming until 3 hours after the screening starts.
    static let late: TimeInterval = 3 * 3600

    private let folder: URL
    private var file: URL { folder.appending(path: "lists.json") }
    private var artFile: URL { folder.appending(path: "art-want.json") }

    init(folder: URL? = nil) {
        self.folder = folder ?? Storage.personal
        try? FileManager.default.createDirectory(at: self.folder.appending(path: "tickets", directoryHint: .isDirectory),
                                                 withIntermediateDirectories: true)
        load()
        loadArt()
    }

    private struct Lists: Codable {
        var want: [String: WantFilm]
        var tickets: [Ticket]
    }

    private func load() {
        guard let data = try? Data(contentsOf: file), let lists = try? JSONDecoder().decode(Lists.self, from: data) else { return }
        want = Dictionary(lists.want.values.map { (FilmKey.key($0.title), $0) }, uniquingKeysWith: { first, _ in first })
        tickets = lists.tickets.filter(Self.isValid)
    }

    private func loadArt() {
        guard let data = try? Data(contentsOf: artFile),
              let saved = try? JSONDecoder().decode([String: Failable<WantShow>].self, from: data) else { return }
        artWant = saved.compactMapValues(\.value)
    }

    private func persistArt() {
        do {
            let data = try JSONEncoder().encode(artWant)
            try data.write(to: artFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            saveError = "Couldn't save your exhibitions on this iPhone (\(error.localizedDescription))."
        }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(Lists(want: want, tickets: tickets))
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            saveError = "Couldn't save your lists on this iPhone (\(error.localizedDescription))."
        }
    }

    static func isValid(_ ticket: Ticket) -> Bool {
        ticket.start.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d$"#, options: .regularExpression) != nil && !ticket.id.isEmpty
    }

    // MARK: Want to See

    func wants(_ key: String) -> Bool { want[key] != nil }

    func toggleWant(_ key: String, _ snapshot: WantFilm) {
        if want[key] != nil {
            want[key] = nil
        } else {
            var film = snapshot
            film.added = ISO.now()
            want[key] = film
        }
        persist()
    }

    func removeWant(_ key: String) {
        want[key] = nil
        persist()
    }

    // MARK: Want to See: exhibitions

    /// The id a show is on the list under: its own, or one saved when another site's listing
    /// came first.
    func wantedID(_ show: Show) -> String? {
        if artWant[show.id] != nil { return show.id }
        let keys = Set(show.allKeys)
        return artWant.first { id, saved in keys.contains(id) || !keys.isDisjoint(with: saved.keys ?? []) }?.key
    }

    func wants(_ show: Show) -> Bool { wantedID(show) != nil }

    func toggleWant(_ show: Show) {
        if let id = wantedID(show) {
            artWant[id] = nil
        } else {
            var saved = show.snapshot
            saved.added = ISO.now()
            artWant[show.id] = saved
        }
        persistArt()
    }

    func removeWantedShow(_ id: String) {
        artWant[id] = nil
        persistArt()
    }

    // MARK: Tickets

    func upcoming(now: Date = Date()) -> [Ticket] {
        let cutoff = SGT.stamp(now.addingTimeInterval(-Self.late))
        return tickets.filter { $0.start >= cutoff }.sorted { $0.start < $1.start }
    }

    func past(now: Date = Date()) -> [Ticket] {
        let cutoff = SGT.stamp(now.addingTimeInterval(-Self.late))
        return tickets.filter { $0.start < cutoff }.sorted { $0.start > $1.start }
    }

    func isPast(_ ticket: Ticket, now: Date = Date()) -> Bool {
        ticket.start < SGT.stamp(now.addingTimeInterval(-Self.late))
    }

    func upcoming(for key: String) -> [Ticket] { upcoming().filter { FilmKey.key($0.title) == key } }

    /// Saves a new or edited ticket. Booking a film moves it from Want to See to Tickets.
    func save(_ ticket: Ticket, image: Data?, removeImage: Bool, isNew: Bool) {
        var t = ticket
        if let image {
            do {
                try image.write(to: imageFile(t.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                t.image = true
            } catch {
                saveError = "Couldn't save the screenshot (\(error.localizedDescription)). The rest is saved."
            }
        } else if removeImage {
            try? FileManager.default.removeItem(at: imageFile(t.id))
            t.image = false
        }
        tickets.removeAll { $0.id == t.id }
        tickets.append(t)
        if isNew { want[FilmKey.key(t.title)] = nil }
        persist()
    }

    func delete(_ ticket: Ticket) {
        tickets.removeAll { $0.id == ticket.id }
        try? FileManager.default.removeItem(at: imageFile(ticket.id))
        persist()
    }

    private func imageFile(_ id: String) -> URL {
        folder.appending(path: "tickets/\(id.replacingOccurrences(of: "/", with: "_")).jpg")
    }

    func image(for ticket: Ticket) -> UIImage? {
        guard ticket.image == true else { return nil }
        return UIImage(contentsOfFile: imageFile(ticket.id).path(percentEncoded: false))
    }

    // MARK: Back up and restore (the web app's format)

    struct Backup: Codable {
        var app: String
        var version: Int?
        var saved: String?
        var want: [String: Failable<WantFilm>]?
        var tickets: [Failable<Ticket>]?
        var images: [String: String]?
        /// Exhibitions (2.0). The web app and 1.5.1 skip it when they restore.
        var art: [String: Failable<WantShow>]?
    }

    enum RestoreError: LocalizedError {
        case notABackup
        var errorDescription: String? { "That file isn't a Cinema backup." }
    }

    func backup() -> Data {
        var images: [String: String] = [:]
        for t in tickets where t.image == true {
            if let data = try? Data(contentsOf: imageFile(t.id)) {
                images[t.id] = "data:image/jpeg;base64," + data.base64EncodedString()
            }
        }
        let backup = Backup(app: "cinema", version: 1, saved: ISO.now(), want: want.mapValues { Failable(value: $0) },
                            tickets: tickets.map { Failable(value: $0) }, images: images,
                            art: artWant.isEmpty ? nil : artWant.mapValues { Failable(value: $0) })
        return (try? JSONEncoder().encode(backup)) ?? Data()
    }

    /// Adds what the backup has and this iPhone doesn't; never deletes anything.
    func restore(_ data: Data) throws -> (films: Int, tickets: Int, shows: Int) {
        guard let backup = try? JSONDecoder().decode(Backup.self, from: data), backup.app == "cinema" else {
            throw RestoreError.notABackup
        }
        var films = 0, added = 0
        for film in (backup.want ?? [:]).values.compactMap(\.value) {
            let key = FilmKey.key(film.title)
            if want[key] == nil {
                want[key] = film
                films += 1
            }
        }
        let have = Set(tickets.map(\.id))
        for var ticket in (backup.tickets ?? []).compactMap(\.value) where Self.isValid(ticket) && !have.contains(ticket.id) {
            ticket.image = false
            if let url = backup.images?[ticket.id], url.hasPrefix("data:image/"),
               let comma = url.firstIndex(of: ","), let image = Data(base64Encoded: String(url[url.index(after: comma)...])),
               (try? image.write(to: imageFile(ticket.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
                ticket.image = true
            }
            tickets.append(ticket)
            added += 1
        }
        var shows = 0
        for (id, show) in (backup.art ?? [:]).compactMapValues(\.value) where !id.isEmpty && artWant[id] == nil {
            artWant[id] = show
            shows += 1
        }
        persist()
        if shows > 0 { persistArt() }
        return (films, added, shows)
    }
}

/// Decodes to nil instead of failing the whole file, so one odd entry in a backup is skipped.
struct Failable<T: Codable>: Codable {
    var value: T?

    init(value: T?) { self.value = value }

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}
