import SwiftUI

/// What a tab opens from its list or grid: a film or tickets.
enum Pick: Hashable {
    case film(String)
    case ticket(String)
}

/// Opens a film or tickets from a tab's list (see SplitTab).
struct OpenPick {
    var action: (Pick) -> Void = { _ in }
    func callAsFunction(_ pick: Pick) { action(pick) }
}

extension EnvironmentValues {
    @Entry var openPick = OpenPick()
    /// The film or tickets shown beside the list, on a wide screen only, so the list can mark it.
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
}

/// One tab: its list or grid, and the film or tickets picked from it.
/// On an iPhone, and the closed iPhone Duo, the pick opens over the list as a page of its own.
/// On a wide screen (the open iPhone Duo) it shows beside the list: the split view keeps the two
/// columns either side of the fold. Folding or unfolding keeps what was picked.
struct SplitTab<Sidebar: View>: View {
    let placeholder: SplitPlaceholder
    @ViewBuilder var sidebar: Sidebar
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var pick: Pick?
    @State private var column: NavigationSplitViewColumn = .sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            sidebar
        } detail: {
            NavigationStack {
                detail.cinemaDestinations()
            }
            .id(pick) // a new pick starts from its own page
        }
        .navigationSplitViewStyle(.balanced)
        .environment(\.openPick, OpenPick { new in
            pick = new
            column = .detail
        })
        .environment(\.shownPick, sizeClass == .regular ? pick : nil)
        .onChange(of: pickExists) { _, exists in
            // Tickets deleted, or a film no longer listed: back to the list.
            if !exists {
                pick = nil
                column = .sidebar
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch pick {
        case .film(let key):
            FilmDetailView(key: key)
        case .ticket(let id):
            TicketDetailView(id: id)
        case nil:
            ContentUnavailableView(placeholder.title, systemImage: placeholder.image,
                                   description: Text(placeholder.text))
        }
    }

    private var pickExists: Bool {
        switch pick {
        case .film(let key): catalog.byKey[key] != nil || personal.want[key] != nil
        case .ticket(let id): personal.tickets.contains { $0.id == id }
        case nil: true
        }
    }
}

/// A row or poster that opens a film or tickets (see SplitTab).
struct PickLink<Content: View>: View {
    let pick: Pick
    /// List rows get a chevron on a phone, as navigation rows do, and a highlight beside the
    /// open page on a wide screen. Posters mark themselves (FilmCard).
    var row = true
    @ViewBuilder var content: Content
    @Environment(\.openPick) private var openPick
    @Environment(\.shownPick) private var shown
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Button {
            openPick(pick)
        } label: {
            if row {
                HStack(spacing: 8) {
                    content
                    Spacer(minLength: 0)
                    if sizeClass != .regular {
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
