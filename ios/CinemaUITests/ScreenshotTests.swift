import XCTest

/// Screenshots of Now Showing, a film page and Tickets, in light and in dark, kept in the test
/// results. Cloud sessions have no Mac, so this is how they see a design change: put
/// `take-screenshots.txt` in this folder, run the ios workflow on the branch without uploading,
/// and read the screenshots from the `tests.xcresult` artifact. The test then fails on purpose,
/// because the workflow keeps the results only when a step fails. Without the file it's skipped.
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testScreens() throws {
        let wanted = Bundle(for: Self.self).url(forResource: "take-screenshots", withExtension: "txt") != nil
        try XCTSkipUnless(wanted, "Screenshots are taken only for a check build.")
        let app = XCUIApplication()
        app.launchArguments += ["-screenshots"]
        for (appearance, name) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            app.launch()
            tab(app, "Now")
            _ = app.buttons["film-card"].firstMatch.waitForExistence(timeout: 60)
            sleep(4) // posters
            keep(app, "\(name)-1-now")
            app.swipeUp()
            sleep(2)
            keep(app, "\(name)-2-now-scrolled")
            app.swipeDown()
            app.swipeDown()
            let card = app.buttons["next-showing"].firstMatch
            (card.exists ? card : app.buttons["film-card"].firstMatch).tap()
            sleep(3)
            keep(app, "\(name)-3-film")
            app.swipeUp()
            sleep(1)
            keep(app, "\(name)-4-film-scrolled")
            tab(app, "Tickets")
            sleep(3)
            keep(app, "\(name)-5-tickets")
            tab(app, "Now")
            app.terminate()
        }
        XCTFail("Screenshots taken. Failing on purpose so the workflow keeps the test results.")
    }

    @MainActor
    private func tab(_ app: XCUIApplication, _ label: String) {
        let inBar = app.tabBars.buttons[label].firstMatch
        (inBar.exists ? inBar : app.buttons[label].firstMatch).tap()
    }

    @MainActor
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
