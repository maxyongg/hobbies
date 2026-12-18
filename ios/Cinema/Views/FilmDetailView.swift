import SwiftUI

/// A film's page: poster, ratings, where it's showing, screening times, your tickets.
struct FilmDetailView: View {
    let key: String
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal

    var body: some View {
        if let film = catalog.byKey[key] {
            FilmDetail(film: film)
        } else if let want = personal.want[key] {
            UnlistedFilm(key: key, want: want)
        } else {
            ContentUnavailableView("Not Listed Right Now", systemImage: "film",
                                   description: Text("No cinema lists this film at the moment."))
        }
    }
}

private struct FilmDetail: View {
    let film: Film
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router

    var body: some View {
        let sessions = film.sessions.filter { $0.start > SGT.stamp() }
        let tickets = personal.upcoming(for: film.key)
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            if !tickets.isEmpty {
                Section("Your Tickets") {
                    ForEach(tickets) { ticket in
                        NavigationLink(value: TicketRoute(id: ticket.id)) { TicketRow(ticket: ticket, showDay: true) }
                    }
                }
            }

            Section("Where to Watch") {
                ForEach(film.sources, id: \.self) { source in cinemaRow(source) }
            }

            if !sessions.isEmpty {
                screenings(sessions)
            } else if film.showing == .now {
                Section {
                } footer: {
                    Text("Times and seats are on each cinema's site or app.")
                }
            }
        }
        .navigationTitle(film.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: 14) {
            PosterImage(urls: film.posters, cornerRadius: 14)
                .frame(width: 190)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
            VStack(spacing: 8) {
                Text(film.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(facts)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                RatingButtons(rating: film.rating)
                if !film.onSale.isEmpty {
                    OnSaleLabel(cinemas: film.sources.count > 1 ? film.onSale.map(catalog.shortName) : [])
                }
            }
            // Side by side while both labels fit on one line, else one above the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { wantButton; ticketsButton }
                VStack(spacing: 10) { wantButton; ticketsButton }
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
    }

    private var wantButton: some View {
        let wanted = personal.wants(film.key)
        return Button {
            personal.toggleWant(film.key, film.snapshot)
        } label: {
            Label(wanted ? "On Your List" : "Want to See", systemImage: wanted ? "star.fill" : "star")
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.bordered)
        .sensoryFeedback(.selection, trigger: wanted)
    }

    private var ticketsButton: some View {
        Button {
            router.editor = TicketDraft(snapshot: film.snapshot)
        } label: {
            // White set here: inside a List the icon otherwise took the tint, the button's own colour.
            Label("Add Tickets", systemImage: "ticket")
                .lineLimit(1)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }

    /// "1h 52m · Showing now"
    private var facts: String {
        [film.rating?.runtime.map(Fmt.duration), film.showing == .now ? "Showing now" : "Coming soon"]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func cinemaRow(_ source: String) -> some View {
        let listings = film.items(at: source)
        let labels = unique(listings.flatMap { FilmKey.variants($0.title) })
        return Button {
            Browser.open(listings.first?.url)
        } label: {
            HStack(spacing: 12) {
                Circle().fill(Cinemas.color(source)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(catalog.name(source)).foregroundStyle(.primary)
                    if !labels.isEmpty {
                        Text(labels.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if film.onSale.contains(source) {
                    Text("On sale").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                }
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func screenings(_ sessions: [Session]) -> some View {
        let multi = Set(sessions.map(\.source)).count > 1
        let venues = unique(sessions.map { $0.venue ?? "" })
        return Section {
            ForEach(groupByDay(sessions) { $0.day }) { day in
                VStack(alignment: .leading, spacing: 8) {
                    Text(SGT.shortDay(day.day)).font(.subheadline.weight(.semibold))
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(day.entries) { session in
                            Button {
                                Browser.open(session.url)
                            } label: {
                                VStack(spacing: 1) {
                                    Text(SGT.time(session.start)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    let more = [multi ? catalog.shortName(session.source) : nil,
                                                venues.count > 1 ? session.venue : nil, session.note]
                                        .compactMap { $0 }.filter { !$0.isEmpty }
                                    if !more.isEmpty {
                                        Text(more.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(Cinemas.color(session.source))
                            .opacity(session.soldOut ? 0.45 : 1)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Screenings")
        } footer: {
            if venues.count == 1, let venue = venues.first, !venue.isEmpty {
                Text("At \(venue). Tap a time to book.")
            } else {
                Text("Tap a time to book.")
            }
        }
    }
}

/// A film on Want to See that no cinema lists right now.
private struct UnlistedFilm: View {
    let key: String
    let want: WantFilm
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    PosterImage(urls: [want.poster].compactMap { $0 }.compactMap { URL(string: $0) }, cornerRadius: 14)
                        .frame(width: 160)
                    Text(want.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text("No cinema lists it right now. It moves up when one does.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                if let url = want.url {
                    Button("Open the Last Cinema Page") { Browser.open(url) }
                }
                Button("Add Tickets") { router.editor = TicketDraft(snapshot: want) }
                Button("Remove from Want to See", role: .destructive) {
                    personal.removeWant(key)
                    dismiss()
                }
            }
        }
        .navigationTitle(want.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
