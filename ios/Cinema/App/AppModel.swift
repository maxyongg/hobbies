import BackgroundTasks
import Foundation
import WidgetKit

/// The app's state, kept outside the views so a silent push or a background refresh can use it
/// when iOS starts the app without showing it.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let catalog: Catalog
    /// Exhibitions (the art beta, 2.0).
    let art: ArtCatalog
    let personal: Personal
    let router = Router()
    let notifications = Notifications()

    /// iOS's background refresh (Info.plist BGTaskSchedulerPermittedIdentifiers).
    static let refreshTask = "io.github.maxyongg.cinema.refresh"

    private init() {
        // Room for posters, so scrolling back doesn't fetch them again.
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 256 << 20)
        // Lists from 1.0/1.1 move to where the widget can read them, before they're opened.
        Storage.moveOldLists()
        catalog = Catalog()
        art = ArtCatalog()
        personal = Personal()
        catalog.loadCache()
        art.loadCache()
    }

    /// The latest listings while the app isn't on screen (a silent push after each scheduled
    /// run, or iOS's background refresh), then Want to See notifications and the widget.
    func refreshInBackground() async -> Bool {
        async let films: Void = catalog.refresh()
        async let shows: Void = art.refresh()
        _ = await (films, shows)
        await syncReminders()
        guard catalog.error == nil else { return false }
        await checkWant()
        WidgetCenter.shared.reloadAllTimelines()
        return true
    }

    /// Both lists, on opening the app or pulling down.
    func refreshAll() async {
        async let films: Void = catalog.refresh()
        async let shows: Void = art.refresh()
        _ = await (films, shows)
    }

    /// Reminders a week before exhibitions on Want to See close (ArtReminders).
    func syncReminders() async {
        await ArtReminders.sync(personal: personal, art: art, notifications: notifications)
    }

    /// Notifications for Want to See films that changed since the last look (WantWatch).
    func checkWant() async {
        guard catalog.loaded, catalog.error == nil else { return }
        await notifications.post(WantWatch.check(catalog: catalog, personal: personal))
    }

    /// A tapped notification. A new film's push can be newer than the phone's copy of the
    /// listings (it's sent before the site is published), so look again if the film isn't there.
    func open(_ url: URL) async {
        if let request = OpenRequest(url: url), case .film(let key)? = request.pick, catalog.byKey[key] == nil {
            await catalog.refresh()
        }
        router.link = url
    }

    /// Asks iOS for a background refresh in a few hours (it decides when, if at all).
    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func backgroundRefresh() async {
        shared.scheduleRefresh()
        _ = await shared.refreshInBackground()
    }
}
