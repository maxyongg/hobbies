import SwiftUI
import WidgetKit

@main
struct CinemaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.styleBars()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model.catalog)
                .environment(model.art)
                .environment(model.personal)
                .environment(model.router)
                .environment(model.notifications)
                .task {
                    await model.refreshAll()
                    await model.notifications.askIfUndecided()
                    await model.syncReminders()
                }
                // The widget shows the same listings and lists: redraw it when they change.
                // New listings: anything new for Want to See?
                .onChange(of: model.catalog.lastRefresh) {
                    WidgetCenter.shared.reloadAllTimelines()
                    Task { await model.checkWant() }
                }
                .onChange(of: model.personal.tickets) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: model.personal.want) { WidgetCenter.shared.reloadAllTimelines() }
                // Exhibitions on Want to See: a reminder a week before each closes.
                .onChange(of: model.personal.artWant) { Task { await model.syncReminders() } }
                .onChange(of: model.art.lastRefresh) { Task { await model.syncReminders() } }
                .onChange(of: model.notifications.want) { Task { await model.syncReminders() } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    async let films: Void = model.catalog.refreshIfStale()
                    async let shows: Void = model.art.refreshIfStale()
                    _ = await (films, shows)
                }
            }
            if phase == .background { model.scheduleRefresh() }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTask)) {
            await AppModel.backgroundRefresh()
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
    /// Films or art on Now, Soon and New (the switch at the top of each).
    @AppStorage("mode") private var mode: BrowseMode = .films

    var body: some View {
        @Bindable var router = router
        // Short labels (as in the web app) so five tabs fit without crowding; pages keep the full titles.
        TabView(selection: $tab) {
            Tab("Now", systemImage: mode == .art ? "photo.artframe" : "popcorn", value: AppTab.now) {
                ModeTab { ListingView(showing: .now) } art: { ArtListingView(showing: .now) }
            }
            Tab("Soon", systemImage: "calendar", value: AppTab.soon) {
                ModeTab { ListingView(showing: .soon) } art: { ArtListingView(showing: .soon) }
            }
            Tab("New", systemImage: "sparkles", value: AppTab.new) {
                ModeTab { NewView() } art: { ArtNewView() }
            }
            Tab("Want to See", systemImage: "star", value: AppTab.want) {
                WantView()
            }
            .badge(personal.want.count + personal.artWant.count)
            Tab("Tickets", systemImage: "ticket", value: AppTab.tickets) {
                TicketsView()
            }
            .badge(personal.upcoming().count)
        }
        .minimizingTabBar()
        .onOpenURL { url in
            // From the widget: switch tab; that tab's SplitTab opens the film or tickets.
            if OpenRequest(url: url) != nil { open(url) }
        }
        // From a notification (AppModel.open): a film, a tab, or a web page.
        .onChange(of: router.link) { openLink() }
        .onAppear { openLink() }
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

extension RootView {
    private func openLink() {
        guard let url = router.link else { return }
        router.link = nil
        open(url)
    }

    private func open(_ url: URL) {
        guard let request = OpenRequest(url: url) else {
            Browser.open(url)
            return
        }
        // A film opens in the film lists, an exhibition in the art ones.
        switch request.pick {
        case .film?: mode = .films
        case .show?: mode = .art
        default: break
        }
        tab = request.tab
        router.request = request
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
