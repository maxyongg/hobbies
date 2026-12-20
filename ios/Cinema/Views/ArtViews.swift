import SwiftUI

/// Art on Now and Soon (the art beta, 2.0).
/// - On Now: Closing Soon and Opened This Week, then every show by closing date, with the
///   long-running ones (opened over a year ago) folded away at the end.
/// - Opening Soon: by the week each show opens, with opening nights.
/// Landscape cards (the pictures are wide): one column on a phone, two on the open iPhone Duo.
struct ArtListingView: View {
    let showing: Showing
    @Environment(ArtCatalog.self) private var art
    @State private var kind: ArtKind = .all
    @State private var query = ""
    @State private var width: CGFloat = 390
    @State private var showLong = false

    var body: some View {
        SplitTab(tab: showing == .now ? .now : .soon, placeholder: .show) {
            let today = SGT.day()
            let all = showing == .now ? art.onNow(today: today) : art.opening(today: today)
            let shows = ArtCatalog.search(all.filter(kind.includes), query)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ModeSwitch().padding(.horizontal).padding(.top, 4)
                    if art.loaded, !all.isEmpty {
                        KindChips(kind: $kind).padding(.top, 12)
                    }
                    if shows.isEmpty {
                        // In the scroll view, not over it (see ListingView).
                        ArtEmptyState(query: query, title: "Nothing Here",
                                      text: showing == .now ? "No exhibitions on for this choice." : "Nothing announced yet for this choice.")
                            .frame(maxWidth: .infinity).padding(.top, 48)
                    } else if showing == .now {
                        nowSections(shows, today: today)
                    } else {
                        soonSections(shows, today: today)
                    }
                    if art.loaded { ArtStatusFooter() }
                }
            }
            .groundBackground()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
            .navigationTitle(showing == .now ? "On Now" : "Opening Soon")
            .searchable(text: $query, prompt: "Search exhibitions")
            .refreshable { await art.refresh() }
        }
    }

    /// One column on a phone, two on a wide screen (the open Duo), three wider.
    private var columns: [GridItem] {
        let count = width < 560 ? 1 : width < 1024 ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: count)
    }

    @ViewBuilder
    private func nowSections(_ shows: [Show], today: String) -> some View {
        if query.isEmpty {
            shelf("Closing Soon", shows.filter { $0.closingSoon(today) }, today: today)
            let weekAgo = ArtDay.add(-6, to: today)
            shelf("Opened This Week", shows.filter { $0.opens >= weekAgo }.sorted { $0.opens > $1.opens }, today: today)
        }
        let long = shows.filter { $0.longRunning(today) }
        grid(query.isEmpty ? "All Exhibitions" : nil, shows.filter { !$0.longRunning(today) }, today: today)
        if !long.isEmpty {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showLong.toggle() }
            } label: {
                HStack {
                    SectionTitle("Long-running")
                    Text("\(long.count)").font(.subheadline).foregroundStyle(Theme.secondary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(showLong ? 0 : -90))
                }
                .padding(.horizontal)
                .padding(.top, 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showLong ? "Hides the shows that opened over a year ago" : "Shows the shows that opened over a year ago")
            if showLong {
                grid(nil, long, today: today)
            }
        }
    }

    @ViewBuilder
    private func soonSections(_ shows: [Show], today: String) -> some View {
        ForEach(groupByDay(shows) { ArtDay.weekStart($0.opens) }) { week in
            grid(weekTitle(week.day, today: today), week.entries, today: today)
        }
    }

    /// "This Week", "Next Week", else "Week of Mon 19 Jan".
    private func weekTitle(_ start: String, today: String) -> String {
        let this = ArtDay.weekStart(today)
        if start == this { return "This Week" }
        if start == ArtDay.add(7, to: this) { return "Next Week" }
        return "Week of \(ArtDay.short(start))"
    }

    @ViewBuilder
    private func shelf(_ title: String, _ shows: [Show], today: String) -> some View {
        if !shows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(shows) { ShowCard(show: $0, today: today, width: 250) }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.top, 26)
        }
    }

    @ViewBuilder
    private func grid(_ title: String?, _ shows: [Show], today: String) -> some View {
        if !shows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let title { SectionTitle(title) }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                    ForEach(shows) { ShowCard(show: $0, today: today) }
                }
            }
            .padding(.horizontal)
            .padding(.top, title == nil ? 14 : 26)
            .padding(.bottom, 8)
        }
    }
}

/// New exhibitions by the day they were first listed (the last 30 days).
struct ArtNewView: View {
    @Environment(ArtCatalog.self) private var art
    @State private var query = ""

    var body: some View {
        SplitTab(tab: .new, placeholder: .show) {
            let today = SGT.day()
            let shows = ArtCatalog.search(art.newShows(today: today), query)
            List {
                Section {
                    ModeSwitch()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                ForEach(groupByDay(shows) { String(($0.firstSeen ?? "").prefix(10)) }) { day in
                    Section(SGT.pastDay(day.day)) {
                        ForEach(day.entries) { show in
                            PickLink(pick: .show(show.id)) { ShowRow(show: show, today: today) }
                                .contextMenu { ShowActions(show: show) }
                        }
                    }
                }
                if shows.isEmpty {
                    // A row under the switch, not laid over the list: there it overlapped the
                    // switch and the footer whenever the list moved (Max's recording, 2.0).
                    Section {
                        ArtEmptyState(query: query, title: "Nothing New Yet",
                                      text: "Exhibitions show here when they're first listed, about 7–10 a week. "
                                          + "The art listings began in December 2026, so this fills up over the coming weeks.")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if art.loaded {
                    Section {
                    } footer: {
                        Text("Exhibitions first listed on sagg.info or ArtRabbit in the last \(art.newDays) days. "
                             + "They don't send notifications during the beta.")
                    }
                }
            }
            .groundBackground()
            .navigationTitle("New")
            .searchable(text: $query, prompt: "Search exhibitions")
            .refreshable { await art.refresh() }
        }
    }
}
