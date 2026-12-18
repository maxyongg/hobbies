import SwiftUI

/// Now Showing / Coming Soon: one poster per film, merged across cinemas.
struct ListingView: View {
    let showing: Showing
    @Environment(Catalog.self) private var catalog
    @AppStorage("sort") private var sort: FilmSort = .az
    @AppStorage("hidden") private var hiddenRaw = ""
    @State private var query = ""
    @State private var width: CGFloat = 390

    var body: some View {
        SplitTab(tab: showing == .now ? .now : .soon, placeholder: .film) {
            let films = sort.apply(catalog.search(catalog.visibleFilms(hiding: Hidden.decode(hiddenRaw)).filter { $0.showing == showing }, query))
            ScrollView {
                if showing == .soon, films.contains(where: { !$0.onSale.isEmpty }) {
                    grid("Tickets on Sale", films.filter { !$0.onSale.isEmpty })
                    grid("Not on Sale Yet", films.filter { $0.onSale.isEmpty })
                } else {
                    grid(nil, films)
                }
                if catalog.loaded { StatusFooter() }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
            .overlay { empty(films) }
            .navigationTitle(showing == .now ? "Now Showing" : "Coming Soon")
            .searchable(text: $query, prompt: "Search films")
            .refreshable { await catalog.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    FilterMenu(sort: $sort, hiddenRaw: $hiddenRaw)
                }
            }
        }
    }

    /// Two columns on a phone, four on a wide screen (an unfolded iPhone, landscape), six wider.
    private var columns: [GridItem] {
        let count = width < 560 ? 2 : width < 1024 ? 4 : 6
        return Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: count)
    }

    @ViewBuilder
    private func grid(_ title: String?, _ films: [Film]) -> some View {
        if !films.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let title {
                    Text(title).font(.title3.bold()).padding(.top, 8)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(films) { FilmCard(film: $0) }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func empty(_ films: [Film]) -> some View {
        if films.isEmpty {
            if !catalog.loaded {
                if catalog.error == nil {
                    ProgressView("Loading listings…")
                } else {
                    ContentUnavailableView {
                        Label("Can't Load Listings", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(catalog.error ?? "")
                    } actions: {
                        Button("Try Again") { Task { await catalog.refresh() } }
                    }
                }
            } else if !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ContentUnavailableView("Nothing Here", systemImage: "film",
                                       description: Text("Nothing for the cinemas you've chosen."))
            }
        }
    }
}

struct FilmCard: View {
    let film: Film
    @Environment(Personal.self) private var personal
    @Environment(\.shownPick) private var shown

    var body: some View {
        PickLink(pick: .film(film.key), row: false) {
            VStack(alignment: .leading, spacing: 5) {
                PosterImage(urls: film.posters)
                    .overlay {
                        // The film open beside the grid (wide screens).
                        if shown == .film(film.key) {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if personal.wants(film.key) {
                            Image(systemName: "star.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.yellow)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(6)
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    .padding(.bottom, 4)
                Text(film.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let line = Fmt.line(film.rating) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                CinemaTags(sources: film.sources)
                if !film.onSale.isEmpty { OnSaleLabel() }
                NextUp(film: film)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { FilmActions(film: film) }
    }
}

/// Long-press on a film.
struct FilmActions: View {
    let film: Film
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router

    var body: some View {
        let wanted = personal.wants(film.key)
        Button {
            personal.toggleWant(film.key, film.snapshot)
        } label: {
            Label(wanted ? "Remove from Want to See" : "Want to See", systemImage: wanted ? "star.slash" : "star")
        }
        Button {
            router.editor = TicketDraft(snapshot: film.snapshot)
        } label: {
            Label("Add Tickets", systemImage: "ticket")
        }
        Section {
            ForEach(film.sources, id: \.self) { source in
                Button {
                    Browser.open(film.items(at: source).first?.url)
                } label: {
                    Label("Open at \(catalog.shortName(source))", systemImage: "safari")
                }
            }
        }
    }
}
