import SwiftUI

/// New listings by the day they were first seen (the last 30 days).
struct NewView: View {
    @Environment(Catalog.self) private var catalog
    @AppStorage("sort") private var sort: FilmSort = .az
    @AppStorage("hidden") private var hiddenRaw = ""
    @State private var query = ""

    var body: some View {
        SplitTab(tab: .new, placeholder: .film) {
            let items = catalog.newItems(hiding: Hidden.decode(hiddenRaw)).filter { catalog.matches($0.title, query) }
            List {
                Section {
                    ModeSwitch()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                ForEach(groupByDay(items) { String(($0.firstSeen ?? "").prefix(10)) }) { day in
                    Section(SGT.pastDay(day.day)) {
                        ForEach(day.entries, id: \.key) { NewRow(item: $0) }
                    }
                }
                if items.isEmpty, catalog.loaded {
                    // A row under the switch, not laid over the list (see ArtNewView).
                    Section {
                        Group {
                            if query.isEmpty {
                                ContentUnavailableView("Nothing New", systemImage: "sparkles",
                                                       description: Text("Nothing new in the last \(catalog.newDays) days."))
                            } else {
                                ContentUnavailableView.search(text: query)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if catalog.loaded {
                    Section {
                    } footer: {
                        Text("Films first listed in the last \(catalog.newDays) days. Filmhouse, Shaw and AFA also send an alert.")
                    }
                }
            }
            .groundBackground()
            .navigationTitle("New")
            .searchable(text: $query, prompt: "Search films")
            .refreshable { await catalog.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    FilterMenu(sort: $sort, hiddenRaw: $hiddenRaw, showSort: false)
                }
            }
        }
    }
}

private struct NewRow: View {
    let item: Item
    @Environment(Catalog.self) private var catalog

    var body: some View {
        if item.isListed, let film = catalog.film(forTitle: item.title) {
            PickLink(pick: .film(film.key)) { content }
        } else {
            Button { Browser.open(item.url) } label: { content }
                .foregroundStyle(.primary)
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            PosterImage(urls: catalog.posters(for: [item]), cornerRadius: 6)
                .frame(width: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(catalog.name(item.source))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Cinemas.color(item.source))
                Text(item.title).font(.headline).lineLimit(2)
                if let line = Fmt.line(catalog.rating(for: [item])) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                if !item.isListed {
                    Text("No longer listed").font(.caption).foregroundStyle(.secondary)
                } else if item.showing == "soon" {
                    if item.onSale == true { OnSaleLabel() } else { Text("Coming soon").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .opacity(item.isListed ? 1 : 0.55)
    }
}
