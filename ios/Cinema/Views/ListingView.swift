import SwiftUI

/// Now Showing / Coming Soon: one poster per film, merged across cinemas. Now Showing opens
/// with the next screening and two shelves (top rated, new this week) above all the films.
struct ListingView: View {
    let showing: Showing
    @Environment(Catalog.self) private var catalog
    @AppStorage("sort") private var sort: FilmSort = .az
    @AppStorage("hidden") private var hiddenRaw = ""
    /// One cinema picked with the chips; "" for all.
    @State private var only = ""
    @State private var query = ""
    @State private var width: CGFloat = 390

    var body: some View {
        SplitTab(tab: showing == .now ? .now : .soon, placeholder: .film) {
            let listed = catalog.visibleFilms(hiding: Hidden.decode(hiddenRaw)).filter { $0.showing == showing }
            let sources = catalog.sourceKeys.filter { source in listed.contains { $0.sources.contains(source) } }
            let cinema = sources.contains(only) ? only : ""
            let films = sort.apply(catalog.search(cinema.isEmpty ? listed : listed.filter { $0.sources.contains(cinema) }, query))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ModeSwitch().padding(.horizontal).padding(.top, 4)
                    if sources.count > 1 {
                        CinemaChips(only: $only, sources: sources).padding(.top, 12)
                    }
                    if films.isEmpty {
                        // In the scroll view, not over it: laid over, it slid across the switch
                        // and the chips when the list moved (2.0).
                        empty(films).frame(maxWidth: .infinity).padding(.top, 48)
                    } else {
                        if showing == .now, query.isEmpty {
                            highlights(films)
                        }
                        if showing == .soon, films.contains(where: { !$0.onSale.isEmpty }) {
                            grid("Tickets on Sale", films.filter { !$0.onSale.isEmpty })
                            grid("Not on Sale Yet", films.filter { $0.onSale.isEmpty })
                        } else {
                            grid(showing == .now && query.isEmpty ? "All Films" : nil, films)
                        }
                    }
                    if catalog.loaded { StatusFooter() }
                }
            }
            .groundBackground()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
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

    /// The next screening, then the best rated and the newest, each a row to swipe.
    @ViewBuilder
    private func highlights(_ films: [Film]) -> some View {
        if let next = NextShowing(films) {
            NextShowingCard(next: next)
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal)
                .padding(.top, 14)
        }
        shelf("Top Rated", Array(films.filter { ($0.rating?.score ?? -1) > 0 }
            .sorted { ($0.rating?.score ?? 0) > ($1.rating?.score ?? 0) }
            .prefix(10)))
        let weekAgo = SGT.day(Date().addingTimeInterval(-7 * 86_400))
        shelf("New This Week", films.filter { String($0.firstSeen.prefix(10)) >= weekAgo }
            .sorted { $0.firstSeen > $1.firstSeen })
    }

    @ViewBuilder
    private func shelf(_ title: String, _ films: [Film]) -> some View {
        if films.count >= 3 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(films) { ShelfCard(film: $0) }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.top, 26)
        }
    }

    @ViewBuilder
    private func grid(_ title: String?, _ films: [Film]) -> some View {
        if !films.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let title {
                    SectionTitle(title)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(films) { FilmCard(film: $0) }
                }
            }
            .padding(.horizontal)
            .padding(.top, title == nil ? 14 : 26)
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

/// The soonest screening still to come (not sold out), with that day's other times at the same cinema.
struct NextShowing {
    let film: Film
    let sessions: [Session]

    init?(_ films: [Film], now: String = SGT.stamp()) {
        let next = films.compactMap { film in
            film.sessions.first { $0.start > now && !$0.soldOut }.map { (film, $0) }
        }.min { $0.1.start < $1.1.start }
        guard let pick = next else { return nil }
        let first = pick.1
        film = pick.0
        sessions = pick.0.sessions.filter { $0.day == first.day && $0.start >= first.start && $0.source == first.source }
    }

    var source: String { sessions[0].source }

    /// "Tonight", "Today", "Tomorrow", else "Sun 21 Dec".
    var when: String {
        let first = sessions[0]
        if first.day == SGT.day() {
            return (Int(first.start.dropFirst(11).prefix(2)) ?? 0) >= 17 ? "Tonight" : "Today"
        }
        return SGT.shortDay(first.day)
    }
}

/// The big card at the top of Now Showing: the next screening, its times to book.
struct NextShowingCard: View {
    let next: NextShowing
    @Environment(Catalog.self) private var catalog

    var body: some View {
        PickLink(pick: .film(next.film.key), row: false) {
            HStack(alignment: .top, spacing: 14) {
                PosterImage(urls: next.film.posters, cornerRadius: 10)
                    .frame(width: 104)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(next.when) · \(catalog.shortName(next.source))").eyebrow(Theme.amberText)
                    Text(next.film.title)
                        .font(.display(24, relativeTo: .title2))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if let line = Fmt.line(next.film.rating) {
                        Text(line).font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(next.sessions.prefix(4)) { TimeChip(session: $0) }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu { FilmActions(film: next.film) }
    }
}

/// A poster in a shelf, with its title and rating.
struct ShelfCard: View {
    let film: Film

    var body: some View {
        PickLink(pick: .film(film.key), row: false) {
            VStack(alignment: .leading, spacing: 3) {
                PosterImage(urls: film.posters)
                    .frame(width: 120)
                    .padding(.bottom, 5)
                Text(film.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let line = shortLine {
                    Text(line).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            .frame(width: 120, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { FilmActions(film: film) }
    }

    /// "IMDb 8.4", else the runtime.
    private var shortLine: String? {
        if let imdb = film.rating?.film.imdb { return "IMDb \(Fmt.one(imdb))" }
        if let lb = film.rating?.film.letterboxd { return "Letterboxd \(Fmt.one(lb))" }
        return film.rating?.runtime.map(Fmt.duration)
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
                            RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.amber, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if personal.wants(film.key) {
                            Image(systemName: "star.fill")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.amber)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(6)
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    .padding(.bottom, 4)
                Text(film.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let line = Fmt.line(film.rating) {
                    Text(line).font(.caption).foregroundStyle(Theme.secondary)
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
