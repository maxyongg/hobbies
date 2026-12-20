import SwiftUI

/// What a tab opens from its list or grid: a film, tickets or an exhibition.
enum Pick: Hashable {
    case film(String)
    case ticket(String)
    case show(String)
}

/// Opens a film or tickets from a tab's list (see SplitTab).
struct OpenPick {
    var action: (Pick) -> Void = { _ in }
    func callAsFunction(_ pick: Pick) { action(pick) }
}

extension EnvironmentValues {
    @Entry var openPick = OpenPick()
    /// The list shares the screen with what it opens (side by side), rather than opening it as a page.
    @Entry var splitPicks = false
    /// The film or tickets shown beside the list, so the list can mark it.
    @Entry var shownPick: Pick? = nil
}

/// What a wide screen shows beside the list before anything is picked.
struct SplitPlaceholder {
    let title: String
    let image: String
    let text: String

    static let film = SplitPlaceholder(title: "Choose a Film", image: "popcorn",
                                       text: "Its cinemas, screenings and your tickets show here.")
    static let ticket = SplitPlaceholder(title: "Choose Tickets", image: "ticket",
                                         text: "The time, seats and e-ticket show here.")
    static let show = SplitPlaceholder(title: "Choose an Exhibition", image: "photo.artframe",
                                       text: "Its dates, opening hours and where it is show here.")
}

/// One tab: its list or grid, and the film or tickets picked from it.
/// - Landscape on a wide screen (the open iPhone Duo, a large iPhone turned sideways): side by
///   side, the split view keeping the two columns either side of the fold.
/// - Otherwise (an iPhone, the closed Duo, the open Duo in portrait): the list fills the screen
///   and the pick opens over it as a page of its own (Max: in portrait the list is the main thing).
/// Folding, unfolding or turning keeps what was picked.
struct SplitTab<Sidebar: View>: View {
    let tab: AppTab
    let placeholder: SplitPlaceholder
    @ViewBuilder var sidebar: Sidebar
    @Environment(Catalog.self) private var catalog
    @Environment(ArtCatalog.self) private var art
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var pick: Pick?
    @State private var landscape = false

    private var split: Bool { sizeClass == .regular && landscape }

    var body: some View {
        Group {
            if split {
                NavigationSplitView {
                    sidebar
                } detail: {
                    NavigationStack {
                        detail(pick).cinemaDestinations()
                    }
                    .id(pick) // a new pick starts from its own page
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    sidebar
                        .navigationDestination(item: $pick) { detail($0) }
                        .cinemaDestinations()
                }
            }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > proxy.size.height
        } action: { wide in
            landscape = wide
        }
        .environment(\.openPick, OpenPick { pick = $0 })
        .environment(\.splitPicks, split)
        .environment(\.shownPick, split ? pick : nil)
        .onChange(of: pickExists) { _, exists in
            // Tickets deleted, or a film no longer listed: back to the list.
            if !exists { pick = nil }
        }
        .onAppear(perform: takeRequest)
        .onChange(of: router.request) { takeRequest() }
    }

    @ViewBuilder
    private func detail(_ pick: Pick?) -> some View {
        switch pick {
        case .film(let key):
            FilmDetailView(key: key)
        case .ticket(let id):
            TicketDetailView(id: id)
        case .show(let id):
            ExhibitionView(id: id)
        case nil:
            ContentUnavailableView(placeholder.title, systemImage: placeholder.image,
                                   description: Text(placeholder.text))
        }
    }

    private var pickExists: Bool {
        switch pick {
        case .film(let key): catalog.byKey[key] != nil || personal.want[key] != nil
        case .ticket(let id): personal.tickets.contains { $0.id == id }
        case .show(let id): art.show(id, personal.artWant[id]) != nil || personal.artWant[id] != nil
        case nil: true
        }
    }

    /// A link from the widget for this tab.
    private func takeRequest() {
        guard let request = router.request, request.tab == tab else { return }
        router.request = nil
        if request.eticket, case .ticket(let id) = request.pick { router.eticket = id }
        if let new = request.pick { pick = new }
    }
}

/// A row or poster that opens a film or tickets (see SplitTab).
struct PickLink<Content: View>: View {
    let pick: Pick
    /// List rows get a chevron when they open a page, as navigation rows do, and a highlight
    /// while shown beside the list. Posters mark themselves (FilmCard).
    var row = true
    @ViewBuilder var content: Content
    @Environment(\.openPick) private var openPick
    @Environment(\.splitPicks) private var split
    @Environment(\.shownPick) private var shown

    var body: some View {
        Button {
            openPick(pick)
        } label: {
            if row {
                HStack(spacing: 8) {
                    content
                    Spacer(minLength: 0)
                    if !split {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            } else {
                content
            }
        }
        .foregroundStyle(.primary)
        .listRowBackground(row && shown == pick ? Color.accentColor.opacity(0.18) : nil)
    }
}
