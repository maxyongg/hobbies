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
    /// The day picked above the screening times.
    @State private var day: String?
    /// Letterboxd's box didn't load: show the last rating we have instead.
    @State private var boxFailed = false

    var body: some View {
        let sessions = film.sessions.filter { $0.start > SGT.stamp() }
        let tickets = personal.upcoming(for: film.key)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PosterBackdrop(urls: film.posters)
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { ticketsButton; wantButton }
                        VStack(spacing: 10) { ticketsButton; wantButton }
                    }
                    .padding(.top, 18)
                    if let overview = film.rating?.film.overview, !overview.isEmpty {
                        Synopsis(text: overview).padding(.top, 24)
                    }
                    if !tickets.isEmpty {
                        yourTickets(tickets).padding(.top, 30)
                    }
                    if !sessions.isEmpty {
                        screenings(sessions).padding(.top, 30)
                    }
                    whereToWatch(timed: Set(sessions.map(\.source))).padding(.top, 30)
                }
                .padding(.horizontal)
                .padding(.top, -44)
                .padding(.bottom, 28)
            }
        }
        .groundBackground()
        .ignoresSafeArea(.container, edges: .top)
        .navigationTitle(film.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The title is on the page, under the poster; the bar keeps only the buttons.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(film.title)
                .font(.display(32, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(facts)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .padding(.top, 6)
            RatingButtons(rating: film.rating, showsLetterboxd: !film.hasRatings || boxFailed).padding(.top, 12)
            if !film.onSale.isEmpty {
                OnSaleLabel(cinemas: film.sources.count > 1 ? film.onSale.map(catalog.shortName) : [])
                    .padding(.top, 10)
            }
            if film.hasRatings, let rating = film.rating {
                LetterboxdBox(rating: rating, failed: $boxFailed).padding(.top, 14)
            }
        }
    }

    private var wantButton: some View {
        let wanted = personal.wants(film.key)
        return Button {
            personal.toggleWant(film.key, film.snapshot)
        } label: {
            Label(wanted ? "On Your List" : "Want to See", systemImage: wanted ? "star.fill" : "star")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(MarqueeButtonStyle(prominent: false))
        .sensoryFeedback(.selection, trigger: wanted)
    }

    private var ticketsButton: some View {
        Button {
            router.editor = TicketDraft(snapshot: film.snapshot)
        } label: {
            Label("Add Tickets", systemImage: "ticket")
        }
        .buttonStyle(MarqueeButtonStyle())
    }

    /// "1h 52m · Filmhouse, Shaw", and "Coming soon" before it opens.
    private var facts: String {
        [film.rating?.runtime.map(Fmt.duration),
         film.sources.map(catalog.shortName).joined(separator: ", "),
         film.showing == .soon ? "Coming soon" : nil]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func yourTickets(_ tickets: [Ticket]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Your Tickets")
            ForEach(tickets) { ticket in
                NavigationLink(value: TicketRoute(id: ticket.id)) {
                    HStack {
                        TicketRow(ticket: ticket, showDay: true)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Days to pick, then that day's times. One heading per film: the cinema's name when all the
    /// times are at one, else "Screenings" with the cinema under each time.
    private func screenings(_ sessions: [Session]) -> some View {
        let days = groupByDay(sessions) { $0.day }
        let shown = days.first { $0.day == day } ?? days[0]
        let cinemas = unique(sessions.map(\.source))
        let venues = unique(sessions.map { $0.venue ?? "" })
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(cinemas.count == 1 ? catalog.name(cinemas[0]) : "Screenings")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(days) { group in
                        DayChip(day: group.day, selected: group.day == shown.day) { day = group.day }
                    }
                }
            }
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: day)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(shown.entries) { session in
                    let caption = [cinemas.count > 1 ? catalog.shortName(session.source) : nil,
                                   venues.count > 1 ? session.venue : nil,
                                   session.soldOut ? nil : session.note]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    TimeChip(session: session, caption: caption)
                }
            }
            Text(footer(sessions, venues))
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
    }

    private func footer(_ sessions: [Session], _ venues: [String]) -> String {
        var parts: [String] = []
        if venues.count == 1, let venue = venues.first, !venue.isEmpty { parts.append("At \(venue).") }
        parts.append("Tap a time to book.")
        if sessions.contains(where: \.soldOut) { parts.append("Struck-through times are sold out.") }
        return parts.joined(separator: " ")
    }

    /// Each cinema listing it: opens its page there (times and seats for the chains).
    private func whereToWatch(timed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Where to Watch")
            ForEach(film.sources, id: \.self) { source in
                let listings = film.items(at: source)
                let labels = unique(listings.flatMap { FilmKey.variants($0.title) })
                Button {
                    Browser.open(listings.first?.url)
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(Cinemas.color(source)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(catalog.name(source)).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                            let note = labels.isEmpty
                                ? (timed.contains(source) ? nil : "Times and seats on \(catalog.shortName(source))'s site")
                                : labels.joined(separator: " · ")
                            if let note {
                                Text(note).font(.caption).foregroundStyle(Theme.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if film.onSale.contains(source) {
                            Text("On sale").font(.caption.weight(.semibold)).foregroundStyle(Theme.amberText)
                        }
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.amberText)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 60)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the film at \(catalog.name(source))")
            }
        }
    }
}

/// TMDb's description of the film: four lines, the rest on a tap.
private struct Synopsis: View {
    let text: String
    @State private var expanded = false

    /// Roughly what fits in four lines on a phone; shorter ones show whole, with no More.
    private var long: Bool { text.count > 200 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .lineLimit(expanded || !long ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if long {
                    Text(expanded ? "Less" : "More")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.amberText)
                    Text("·").foregroundStyle(Theme.secondary)
                }
                Text("From TMDB. Not endorsed or certified by TMDB.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard long else { return }
            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(long ? .isButton : [])
        .accessibilityHint(long ? (expanded ? "Shows less" : "Shows the whole description") : "")
    }
}

/// The poster across the top of a film's page, fading into the page; a film symbol when no
/// cinema's poster loads.
struct PosterBackdrop: View {
    let urls: [URL]
    @State private var image: UIImage?

    var body: some View {
        Theme.surface
            .frame(height: 440)
            .overlay(alignment: .top) {
                if let shown = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                    Image(uiImage: shown).resizable().scaledToFill()
                } else {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(Theme.secondary).padding(.top, 160)
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 200)
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: urls) {
                for url in urls {
                    if let loaded = await ImageCache.shared.load(url) {
                        image = loaded
                        return
                    }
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
        .groundBackground()
        .navigationTitle(want.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
