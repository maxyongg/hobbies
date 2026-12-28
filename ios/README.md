# Cinema for iPhone

A native SwiftUI app with the same five tabs as the web app (Now Showing, Coming Soon, New,
Want to See, Tickets). It reads the same data the web app does (`data/live.json`,
`status.json` and `showtimes.json` from https://maxyongg.github.io/hobbies/), keeps the last
copy on the phone so it opens instantly and offline, and refreshes on launch and on pull-down.
Want to See and Tickets stay on the iPhone (never in the public repo), like the web app's.

It's built on GitHub's Macs (`ci/ios.yml`) and uploaded to TestFlight, so no Mac is needed.

## One-time setup

1. **Workflow.** On github.com, in this repo on `main`: Add file → Create new file, name it
   `.github/workflows/ios.yml`, paste in [`ci/ios.yml`](ci/ios.yml), commit. (Claude can't
   write workflow files.)
2. **App ID.** [developer.apple.com/account](https://developer.apple.com/account) →
   Certificates, IDs & Profiles → Identifiers → **+** → App IDs → App. Description `Cinema`,
   Bundle ID (explicit) `io.github.maxyongg.cinema`. No capabilities needed.
3. **App record.** [App Store Connect](https://appstoreconnect.apple.com) → Apps → **+** →
   New App: iOS, a name (it must be unique on the App Store, e.g. "Cinema SG (Max)"; the Home
   Screen still says "Cinema"), the bundle ID from step 2, SKU `cinema`. It never has to be
   published.
4. **API key.** App Store Connect → Users and Access → Integrations → App Store Connect API →
   Team Keys → **+**. Name `GitHub`, access **Admin** (Xcode's cloud signing needs it).
   Download the `.p8` file (you can only download it once). Note the **Key ID**, and the
   **Issuer ID** shown above the list.
5. **Team ID.** developer.apple.com/account → Membership details → Team ID.
6. **Secrets.** This repo → Settings → Secrets and variables → Actions → New repository secret:

   | Name | Value |
   |---|---|
   | `ASC_KEY_ID` | the Key ID |
   | `ASC_ISSUER_ID` | the Issuer ID |
   | `ASC_KEY_P8` | the whole `.p8` file, opened in a text editor, including the BEGIN/END lines |
   | `APPLE_TEAM_ID` | the Team ID |

7. **TestFlight.** App Store Connect → the app → TestFlight → Internal Testing → **+**: a group
   with yourself in it, automatic distribution on. Install TestFlight from the App Store on
   the iPhone.
8. **Build.** Actions → ios → Run workflow. About 15 minutes to build, then 10–30 minutes
   while Apple processes it; TestFlight then offers the app. Tap Install.

After that, every change to `ios/` on `main` uploads a new build, and TestFlight updates the
app (turn on Automatic Updates in TestFlight). A monthly run keeps a fresh build, because a
TestFlight build stops opening after 90 days.

## Moving your lists from Safari

In the web app: Want to See → Back up (saves a file to Files). In the app: Want to See → ⋯ →
Restore from a Backup… and pick that file. Backups also go the other way.

## Working on it

- The Xcode project is generated from [`project.yml`](project.yml) by
  [XcodeGen](https://github.com/yonaskolb/XcodeGen): on a Mac, `brew install xcodegen`, then
  `cd ios && xcodegen generate && open Cinema.xcodeproj`.
- Claude's cloud sessions have no Swift compiler: they check a change by running the workflow
  on their branch (Run workflow, branch to build = the branch, upload unticked) and reading
  the log.
- The look (1.4, "Marquee"): colours, fonts and day blocks in `Model/Palette.swift` (`Theme`,
  shared with the widget, which has the same look since 1.5), app-only pieces in
  `Views/Theme.swift`. Space Grotesk Bold/SemiBold (`Fonts/`, SIL Open Font License, bundled
  in the app and the widget) for titles, amber for anything you can book (`Theme.amber`
  with dark text for buttons and chips; `Theme.amberText`, deeper on light, for text and
  outlines, also the tint), and a ground and cards that follow the iPhone's Light/Dark setting.
- Wide screens: every tab is a `SplitTab` (`Views/SplitTab.swift`). In landscape on a wide
  screen (the open iPhone Duo) it's a split view, the list on one side and the film or tickets
  on the other, either side of the fold; otherwise (phones, the closed Duo, the open Duo in
  portrait) the list fills the screen and opens pages over it. Rows open things with
  `PickLink`, not `NavigationLink`. Built with Xcode 27.1 (GitHub's `xcode-27` Mac): apps
  built with older Xcodes run at iPhone size on the open Duo.
- The widget (`Widgets/`, target `CinemaWidgets`): medium, and extra large on iOS 27. It
  downloads the site's files itself (`Catalog`, shared with the app) and reads your lists and
  the app's last copy from the App Group `group.io.github.maxyongg.cinema` (`Storage`). Taps
  open `cinema://open?tab=…&film=…|ticket=…` links (`DeepLink`, handled by `OpenRequest`).
- Descriptions (1.5): the film page shows TMDb's description (`overview` in the site's
  ratings, from the scheduled run's TMDb match; `Synopsis` in `FilmDetailView.swift`), four
  lines with More, credited to TMDB as its terms ask. A wrong description means a wrong
  match: fix it in `data/rating-overrides.json`.
- Letterboxd: since 15 Dec 2026 Letterboxd answers the scheduled run with HTTP 403 (its terms
  forbid scraping), so films matched since have no Letterboxd rating. The film page always has
  a Letterboxd button (`RatingButtons`): the rating when there is one, else ↗, opening the film
  in the Letterboxd app or Safari. Under it (2.0.3, `LetterboxdBox`) is Letterboxd's own ratings
  box, its official embed (https://embed.letterboxd.com/about/embed-our-ratings/) in a web view,
  for films that are showing or have a rating; the button then drops its number, which may be old.
  If the box doesn't load, it goes and the number is back. Never read the rating out of the box:
  Letterboxd's terms forbid it, so it can't feed the cards, the widget or sorting.
- Lido's times (2.1): when a film is at Lido, the film page has a card per cinema under the day
  chips (`screeningsByCinema`, `TimesCard`), Lido's times grouped by kind of hall (`HallTimes`).
  They come from the site's `lido.json` (the scheduled run, about twice a day; the footnote says
  when), kept apart from `Film.sessions` so they aren't on the cards, in Next Screening or in Want
  to See notifications. Films not at Lido keep the simpler `screenings`. A show after midnight is
  under the evening before, marked with its own weekday. GV has no times here: see
  `docs/sources.md`.
- Notifications (1.3, through Firebase since 1.3.1): the scheduled run (`whatson/notify.py`
  `Fcm`) sends to Firebase Cloud Messaging topics, and every copy of the app subscribes itself
  (`Data/Push.swift`) to the ones switched on in ... → Notifications: `films` (new films, on),
  `problems` (broken-source warnings and the test from a run started by hand; off), and the
  silent `wake`, always on. So anyone with the app from TestFlight gets them, with no list of
  devices anywhere. `NotificationService/` adds the poster. Want to See updates are worked out on
  the phone (`Data/WantWatch.swift`) after each refresh: the silent push the run sends once the
  site is published, iOS's background refresh, or opening the app. `App/AppModel.swift` holds
  the app's state outside the views, so a background launch can use it; `App/AppDelegate.swift`
  hands Apple's push address to Firebase, and gets silent pushes and taps. Firebase needs the
  app's `GoogleService-Info.plist`, which `ci/ios.yml` writes from the `FIREBASE_PLIST` secret
  (not in the repo); without it the app builds without pushes from the run.
- Art (2.0, the v2 beta; plan in `docs/v2-plan.md`): a Films | Art switch (`ModeSwitch`,
  `@AppStorage("mode")`) at the top of Now, Soon and New swaps each tab's list (`ModeTab`).
  `Data/ArtCatalog.swift` downloads and caches `data/art-live.json` (the scheduled run's
  `whatson/art.py`; the film `Catalog` never reads it); `Model/Art.swift` has its shapes and
  works out on, opening, closing soon (14 days) and long-running (opened over a year ago) from
  the dates. Lists in `Views/ArtViews.swift` (landscape cards, `ShowCard`), the page in
  `Views/ExhibitionView.swift`. Many shows have no picture (ArtRabbit's refuse other sites, so
  the server publishes none of them): cards and rows show `ArtPlaceholder` (columns for a
  museum, a frame for a gallery), and the page leaves the picture out (2.0.1). Want to See keeps exhibitions in `art-want.json` next to
  `lists.json` (which 1.5.1 reads, untouched), by show id, matched by any site's key; backups
  gain an `art` key that the web app and 1.5.1 skip. `Data/ArtReminders.swift` schedules a
  local notification at 10 am a week before a wanted show closes (Want to See switch).
- Films are merged across cinemas by `FilmKey`, a port of `filmKey` in `site/app.js`. If that
  changes, port it and regenerate the test cases: `node ios/scripts/title-keys.js`.

```
Cinema/App      app entry, tabs, AppModel (state), AppDelegate (pushes)
Cinema/Model    the site's JSON (Listing, Art), Film + sorting, FilmKey, Singapore time, cinema colours, Palette
Cinema/Data     Catalog (download, cache, merge), Personal (Want to See, Tickets, backup), Router,
                Storage (App Group folders, widget links), Notifications, Push (Firebase), WantWatch,
                PosterAttachment, ArtCatalog + ArtReminders (2.0)
Cinema/Views    the tabs (SplitTab), film page, ticket page and editor, shared pieces; art lists and page
Widgets         the Home Screen widget
NotificationService  adds the poster to new-film pushes
CinemaTests     merging, screenings, restore of a web-app backup, widget links, Letterboxd links, tags, Want to See notifications, notification taps and switches; ArtTests (art-sample.json)
```
