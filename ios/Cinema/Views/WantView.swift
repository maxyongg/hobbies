import SwiftUI

/// Films you want to see, by whether a cinema lists them now.
struct WantView: View {
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @AppStorage("sort") private var sort: FilmSort = .az
    @State private var query = ""

    private struct Unlisted: Identifiable {
        let key: String
        let film: WantFilm
        var id: String { key }
    }

    var body: some View {
        NavigationStack {
            let keys = personal.want.filter { catalog.matches($0.value.title, query) }
            let listed = sort.apply(keys.keys.compactMap { catalog.byKey[$0] })
            let unlisted = keys.filter { catalog.byKey[$0.key] == nil }
                .map { Unlisted(key: $0.key, film: $0.value) }
                .sorted { ($0.film.added ?? "") > ($1.film.added ?? "") }
            List {
                section("Showing Now", listed.filter { $0.showing == .now })
                section("Coming Soon", listed.filter { $0.showing == .soon })
                if !unlisted.isEmpty {
                    Section {
                        ForEach(unlisted) { entry in
                            NavigationLink(value: FilmRoute(key: entry.key)) {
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
                if !personal.want.isEmpty {
                    Section { } footer: { PrivacyNote() }
                }
            }
            .overlay {
                if personal.want.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing Here Yet", systemImage: "star")
                    } description: {
                        Text("Tap Want to See on a film to keep it here, with where and when it's showing.")
                    } actions: {
                        Text("Your lists are kept on this iPhone only.").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if keys.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Want to See")
            .searchable(text: $query, prompt: "Search your list")
            .backupToolbar()
            .cinemaDestinations()
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ films: [Film]) -> some View {
        if !films.isEmpty {
            Section(title) {
                ForEach(films) { film in
                    NavigationLink(value: FilmRoute(key: film.key)) { FilmRow(film: film) }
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
