# v2 plan: the art beta (museums and galleries)

Draft, 2026-12-20. Nothing built yet. Waiting on Max's picks (see **Questions** at the end); phase 1 can start without them.

**Goal:** do for art what the app does for films: what's on now at Singapore's museums and galleries, what opens soon, and what's new, in the Cinema app. It's a beta: if it feels clunky, roll back to v1 (CLAUDE.md, Releases).

## Ground rules (so the rollback stays clean)

- **Leave every file v1 reads unchanged:** `items.json`, `ratings.json`, `live.json`, `status.json`, `showtimes.json`. Art sources must stay out of `status.json` in particular, because the web app and the 1.5.1 app make their cinema chips from its sources.
- **Art gets its own files:** `data/art.json` (every exhibition seen plus source health; committed, like `items.json`) and `data/art-live.json` (what the app reads; published, not committed, like `live.json`).
- **No art pushes during the beta** (no ntfy, no Firebase topic). An art scraper that breaks shows up in the app ("last check failed"), not as a push.
- **No workflow changes.** `python -m whatson run` does the films exactly as now, then the art in its own `try` block, so art can't fail the run or change its exit code. The workflow already commits `data/` with `git add -A` and publishes `data/*.json`, so Max has nothing to paste. The `ci.yml` live dry run covers art for free.
- **Art lists on the phone go in their own file**, so the 1.5.1 app never sees them after a rollback.

## Source: sagg.info (checked from this session, 2026-12-20)

Singapore Art & Gallery Guide. WordPress; robots.txt allows crawling; no REST route for its events, so we parse the HTML (small, stable markup).

- **Current:** `/events/?event_type=exhibition`, 75 shows on one page (no paging). **Upcoming:** `/events/?event_range=upcoming`, 23.
- **Each card** (`div.st-category-wrapper`): title link to `/event/<slug>/` (slug = our id); a 300×212 **landscape** thumbnail (drop the `-300x212` suffix for full size; loads fine from another site); one line `16 Jan - 27 Feb 2027, Richard Koh Fine Art`, i.e. dates then the organiser (not always the venue). Date forms: `1 - 31 Dec 2026`, `24 Oct - 29 Dec 2026`, `16 Oct 2026 - 31 Jan 2027`.
- **Event page** (fetched once, only for new shows, ~7–10 a week): the description, `Venue:` (full address), `When:` (dates, sometimes opening hours, e.g. "11am - 7pm Tuesday to Saturday"), `By:`.
- **Museums vs galleries:** `/venues/?venue_type=Museum` lists 20 museums (SAM, National Gallery, ACM, Peranakan, National Museum, ArtScience, NUS Museum, …), and their names match the cards' organisers exactly: 29 of the 75 current shows are at a museum. Esplanade, Indian Heritage Centre, SCCC and NHB aren't filed as museums; a short hand list groups them with the museums. Everything else counts as a gallery (sagg also has "Alternative Art Space", "Auction House", …; the beta lumps them in with galleries).
- **Things to leave out or tuck away:** 3 online exhibitions ("… - Online Exhibition": leave out); 13 long-running shows that started before 2026 (Future World since 2016, Laws of Our Land until 2030: a folded "Long-running" group at the end, never in the shelves); organiser "n/a" (2); a "Christmas Sale".
- **Out of scope for now:** sagg's other event types (talks, workshops, tours, festivals, performances, open calls). Its Film list might feed the cinema side later.
- **Not on sagg:** Objectifs. Its exhibitions are WordPress category 38 (78 posts), with dates written in the text like its screenings, so `objectifs.dates_in` can be reused. That's phase 1b.
- **Museum websites:** skip them (JavaScript-rendered or moved; sagg already covers them).
- **Timing:** Singapore Art Week runs 18–31 Jan 2027 (ART SG 22–24 Jan), and most of the 23 upcoming shows open that week. **A beta on Max's phone by ~15 Jan would catch it.**

## Data

An exhibition is an `Item` subclass (`type: "exhibition"`). It adds `opens` and `closes` (`YYYY-MM-DD`), `organiser`, `venue` (the address), `kind` (`museum` / `gallery`), `hours` and `summary` (the first ~500 characters of the description). `poster` is the full-size image.

- **Showing:** `now` from `opens` to `closes`, `soon` before that. An exhibition is unlisted once it closes or drops off sagg.
- **New** works as it does for films: first seen. The first run seeds silently, so the New list starts empty and fills at ~7–10 shows a week. Repeats are matched on title *and* organiser, so two galleries' "Untitled" aren't treated as one show.
- **The app works out "Closing soon" (14 days or less) and "Long-running" (opened over a year ago) from the dates**, so they never go stale between runs.
- **`art-live.json`:** `{checked, sources: {sagg: {ok, count, error}}, new_days, items}`, with listed shows plus those new in the last 30 days. About 100 items, ~10 KB gzipped.
- `art.json` grows by ~500 shows a year (~300 KB with summaries). That's fine, and it only changes when listings do.

## Phase 1: server (one session; invisible to v1, so it can merge to `main` early)

- `whatson/art.py`: `ART_SOURCES`, `Exhibition`, and the art pass (`Store("data/art.json")` → merge → fetch pages of new shows → write `art-live.json`). `__main__.py` calls it after the film run; with `--dry-run` it only logs.
- `whatson/sources/sagg.py` (and later Objectifs' exhibitions).
- `store.py`: `Store` takes the item class (default `Item`). That's the only change to shared code; a test checks that `items.json` comes out byte-for-byte the same.
- Tests, built from trimmed copies of today's pages: card and date parsing, museum vs gallery, online shows left out, the `art-live.json` build, and isolation (an art crash leaves the films' files and the exit code alone).
- Check it from the branch's `ci.yml` live job, since sagg is unverified from GitHub's runners. Once merged, the next `update` run seeds `art.json` silently and publishes `art-live.json`.

## Phase 2: app 2.0 (branch only; TestFlight betas)

- **A Films | Art switch at the top of Now, Soon and New** (a segmented control under the title; the app remembers it). The tab bar stays at five tabs; a sixth would hide behind "More" on an iPhone.
- **Art Now:** chips All / Museums / Galleries; Closing Soon and Opened This Week shelves; then every show by closing date, with Long-running folded at the end. Cards are **landscape** (sagg's images are wide, not posters): one column on a phone, two on the open Duo.
- **Art Soon:** grouped by opening week (Singapore Art Week will be one big group). **Art New:** grouped by the day first seen.
- **Exhibition page:** image, title, organiser, "Until Sat 31 Jan" / "Opens Fri 16 Jan" / "Closing soon", hours, address (tap for Maps), the summary ("From sagg.info"), Open on sagg.info, ☆ Want to See.
- **Want to See** gets an Art section (On Now / Opening Soon / Closed). Optional: an on-phone reminder a week before a wanted show closes (a local notification, not a push).
- **Code:** `ArtCatalog` downloads and caches `art-live.json` on its own (the film `Catalog` is untouched). The art Want to See goes in `art-want.json` in the App Group. Backups gain an `art` key; 1.5.1 and the web app ignore unknown keys on restore (the web app's `restore` reads only `want`/`tickets`, and Swift's `Codable` skips extra keys).
- **Unchanged:** the widget, notifications, film screens, Tickets.
- **Version 2.0.** Builds come from the branch (`-f 'inputs[ref]=<branch>' -F 'inputs[upload]=true'`). `main`'s `ios/` stays 1.5.1 until Max keeps v2, because every `ios/` change on `main` uploads a build.

## Phase 3: web app (only if Max wants it; after the app beta)

The same switch in the header, an art feed, an art Want to See in localStorage `cinema.art`, and an `art` key in backups. Site changes go live for everyone at merge, which is why this waits.

## After the beta

- **Keep v2:** merge app 2.0 to `main`, and Max tags `v2.0.0`. Then decide: art alerts (none / a weekly digest of new museum shows / every new museum show), art in the widget, Objectifs' exhibitions if not yet in, sagg's talks and tours, and games later.
- **Roll back:** TestFlight → the 1.5.1 build (until ~2027-03-20; after that, rebuild from the tag). Server: `git checkout v1.5.1 -- whatson site tests ios` on a branch, merge. `data/art.json` can stay (v1 never reads it).

## Questions for Max (defaults in bold)

1. **Where does art go?** **A Films | Art switch on Now / Soon / New** · or Art replaces the New tab · or something else.
2. **What's in?** **Everything on sagg, with a Museums / Galleries filter** (75 now) · museums only (~29) · museums plus galleries he picks.
3. **A reminder a week before a wanted show closes?** **Yes, on the phone** · no.
4. **Web app in the beta?** **No, app first** · both.
5. **Look:** **build straight into the Marquee look** · see a design canvas first (as for 1.4).
