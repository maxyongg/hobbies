import SwiftUI
import WidgetKit

@main
struct CinemaApp: App {
    @State private var catalog = Catalog()
    @State private var personal: Personal
    @State private var router = Router()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Room for posters, so scrolling back doesn't fetch them again.
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 256 << 20)
        // Lists from 1.0/1.1 move to where the widget can read them, before they're opened.
        Storage.moveOldLists()
        _personal = State(initialValue: Personal())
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
                    await catalog.lookUpLetterboxd()
                }
                // The widget shows the same listings and lists: redraw it when they change.
                .onChange(of: catalog.lastRefresh) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: catalog.phoneRatingsFound) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: personal.tickets) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: personal.want) { WidgetCenter.shared.reloadAllTimelines() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await catalog.refreshIfStale()
                    await catalog.lookUpLetterboxd()
                }
            }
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
        .onOpenURL { url in
            // From the widget: switch tab; that tab's SplitTab opens the film or tickets.
            guard let request = OpenRequest(url: url) else { return }
            tab = request.tab
            router.request = request
        }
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
