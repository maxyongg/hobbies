import SwiftUI

@main
struct CinemaApp: App {
    @State private var catalog = Catalog()
    @State private var personal = Personal()
    @State private var router = Router()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Room for posters, so scrolling back doesn't fetch them again.
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 256 << 20)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(catalog)
                .environment(personal)
                .environment(router)
                .task {
                    catalog.loadCache()
                    await catalog.refresh()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await catalog.refreshIfStale() } }
        }
    }
}

enum AppTab: String {
    case now, soon, new, want, tickets
}

struct RootView: View {
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router
    @AppStorage("tab") private var tab: AppTab = .now

    var body: some View {
        @Bindable var router = router
        // Short labels (as in the web app) so five tabs fit without crowding; pages keep the full titles.
        TabView(selection: $tab) {
            Tab("Now", systemImage: "popcorn", value: AppTab.now) {
                ListingView(showing: .now)
            }
            Tab("Soon", systemImage: "calendar", value: AppTab.soon) {
                ListingView(showing: .soon)
            }
            Tab("New", systemImage: "sparkles", value: AppTab.new) {
                NewView()
            }
            Tab("Want to See", systemImage: "star", value: AppTab.want) {
                WantView()
            }
            .badge(personal.want.count)
            Tab("Tickets", systemImage: "ticket", value: AppTab.tickets) {
                TicketsView()
            }
            .badge(personal.upcoming().count)
        }
        .minimizingTabBar()
        .sheet(item: $router.editor) { draft in
            TicketEditor(draft: draft)
        }
        .alert("Couldn't Save", isPresented: Binding(get: { personal.saveError != nil }, set: { if !$0 { personal.saveError = nil } })) {
            Button("OK") {}
        } message: {
            Text(personal.saveError ?? "")
        }
    }
}

extension View {
    /// iOS 26: the tab bar shrinks while scrolling down the listings.
    @ViewBuilder func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Pages any tab can open: a film, a ticket.
    func cinemaDestinations() -> some View {
        navigationDestination(for: FilmRoute.self) { FilmDetailView(key: $0.key) }
            .navigationDestination(for: TicketRoute.self) { TicketDetailView(id: $0.id) }
    }
}
