import SwiftUI

/// Films and exhibitions you want to see: films by whether a cinema lists them now, exhibitions
/// by whether they're on, opening or gone. Art comes first while the switch is on Art.
struct WantView: View {
    @Environment(Catalog.self) private var catalog
    @Environment(ArtCatalog.self) private var art
    @Environment(Personal.self) private var personal
    @Environment(Notifications.self) private var notifications
    @AppStorage("sort") private var sort: FilmSort = .az
    @AppStorage("mode") private var mode: BrowseMode = .films
    @State private var query = ""

    private struct Unlisted: Identifiable {
        let key: String
        let film: WantFilm
        var id: String { key }
    }

    /// An exhibition on the list, as a site lists it now (else as it was saved).
    private struct Wanted: Identifiable {
        let id: String
        let show: Show
        let listed: Bool
    }

    var body: some View {
        SplitTab(tab: .want, placeholder: mode == .art ? SplitPlaceholder.show : SplitPlaceholder.film) {
            let today = SGT.day()
            let keys = personal.want.filter { catalog.matches($0.value.title, query) }
            let listed = sort.apply(keys.keys.compactMap { catalog.byKey[$0] })
            let unlisted = keys.filter { catalog.byKey[$0.key] == nil }
                .map { Unlisted(key: $0.key, film: $0.value) }
                .sorted { ($0.film.added ?? "") > ($1.film.added ?? "") }
            let shows = wantedShows()
            List {
                if mode == .art {
                    artSections(shows, today: today)
                    filmSections(listed, unlisted)
                } else {
                    filmSections(listed, unlisted)
                    artSections(shows, today: today)
                }
                if !personal.want.isEmpty || !personal.artWant.isEmpty {
                    Section { } footer: { PrivacyNote() }
                }
            }
            .overlay {
                if personal.want.isEmpty, personal.artWant.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing Here Yet", systemImage: "star")
                    } description: {
                        Text("Tap Want to See on a film or an exhibition to keep it here, with where and when it's on.")
                    } actions: {
                        Text("Your lists are kept on this iPhone only.").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if keys.isEmpty, shows.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .groundBackground()
            .navigationTitle("Want to See")
            .searchable(text: $query, prompt: "Search your list")
            .backupToolbar()
        }
    }

    @ViewBuilder
    private func filmSections(_ listed: [Film], _ unlisted: [Unlisted]) -> some View {
        section("Showing Now", listed.filter { $0.showing == .now })
        section("Coming Soon", listed.filter { $0.showing == .soon })
        if !unlisted.isEmpty {
            Section {
                ForEach(unlisted) { entry in
                    PickLink(pick: .film(entry.key)) {
                        HStack(spacing: 12) {
                            PosterImage(urls: [entry.film.poster].compactMap { $0 }.compactMap { URL(string: $0) }, cornerRadius: 6)
                                .frame(width: 52)
                            Text(entry.film.title).font(.headline).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { remove(entry.key) }
                }
            } header: {
                Text("Not Listed Right Now")
            } footer: {
                Text("A film moves up when a cinema lists it.")
            }
        }
    }

    // MARK: Exhibitions

    private func wantedShows() -> [Wanted] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return personal.artWant.compactMap { entry -> Wanted? in
            let found = art.show(entry.key, entry.value)
            let show = found ?? entry.value.show(id: entry.key)
            if !q.isEmpty, ArtCatalog.search([show], q).isEmpty { return nil }
            return Wanted(id: entry.key, show: show, listed: found != nil)
        }
    }

    @ViewBuilder
    private func artSections(_ shows: [Wanted], today: String) -> some View {
        let on = shows.filter { $0.listed && $0.show.isOn(today) }.sorted { $0.show.closes < $1.show.closes }
        let soon = shows.filter { $0.listed && $0.show.isSoon(today) }.sorted { $0.show.opens < $1.show.opens }
        let gone = shows.filter { !$0.listed || $0.show.isClosed(today) }.sorted { $0.show.closes > $1.show.closes }
        artSection("Exhibitions On Now", on, today: today,
                   footer: notifications.want ? "A reminder comes a week before each one closes." : nil)
        artSection("Exhibitions Opening Soon", soon, today: today, footer: nil)
        artSection("Exhibitions Closed", gone, today: today, footer: "Swipe to take them off your list.")
    }

    @ViewBuilder
    private func artSection(_ title: String, _ shows: [Wanted], today: String, footer: String?) -> some View {
        if !shows.isEmpty {
            Section {
                ForEach(shows) { entry in
                    PickLink(pick: .show(entry.id)) { ShowRow(show: entry.show, today: today) }
                        .swipeActions {
                            Button(role: .destructive) {
                                personal.removeWantedShow(entry.id)
                            } label: {
                                Label("Remove", systemImage: "star.slash")
                            }
                        }
                        .contextMenu { ShowActions(show: entry.show) }
                }
            } header: {
                Text(title)
            } footer: {
                if let footer { Text(footer) }
            }
        }
    }

    // MARK: Films

    @ViewBuilder
    private func section(_ title: String, _ films: [Film]) -> some View {
        if !films.isEmpty {
            Section(title) {
                ForEach(films) { film in
                    PickLink(pick: .film(film.key)) { FilmRow(film: film) }
                        .swipeActions { remove(film.key) }
                        .contextMenu { FilmActions(film: film) }
                }
            }
        }
    }

    private func remove(_ key: String) -> some View {
        Button(role: .destructive) {
            personal.removeWant(key)
        } label: {
            Label("Remove", systemImage: "star.slash")
        }
    }
}

/// A listed film as a row: poster, title, ratings, cinemas, what's next.
struct FilmRow: View {
    let film: Film

    var body: some View {
        HStack(spacing: 12) {
            PosterImage(urls: film.posters, cornerRadius: 6)
                .frame(width: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(film.title).font(.headline).lineLimit(2)
                if let line = Fmt.line(film.rating) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                CinemaTags(sources: film.sources)
                if !film.onSale.isEmpty { OnSaleLabel() }
                NextUp(film: film)
            }
        }
    }
}
