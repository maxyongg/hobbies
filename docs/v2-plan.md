# v2 plan: the art beta (museums and galleries)

Drafted 2026-12-20, with Max's answers the same day (below). **Max then chose ArtRabbit ("use artrabbit"), run alongside sagg as recommended, and asked for the build to start. Phase 1 (server) and phase 2 (app 2.0) were merged to `main` in PR #30 on 2026-12-20 and are live; 2.0 is on TestFlight. Phase 3 (the web app) waits for Max's verdict on the beta** (see CLAUDE.md: Status, "Art beta"; Next steps, "The art beta's verdict").

**Goal:** do for art what the app does for films: what's on now at Singapore's museums and galleries, what opens soon, and what's new, in the Cinema app. It's a beta: if it feels clunky, roll back to v1 (CLAUDE.md, Releases).

## Max's answers (2026-12-20)

1. **Where:** a Films | Art switch.
2. **What:** everything on sagg.info, and "look into a sagg alternative in the event sagg one day blocks fetches or stops updating" (see **Backup source**).
3. **Closing reminder:** yes. The phone reminds you a week before a show on your Want to See list closes.
4. **App first.** The web app comes after the app beta.
5. **Look:** "follow the style first": the Marquee look. UI changes can be explored later.

## Ground rules (so the rollback stays clean)

- **Leave every file v1 reads unchanged:** `items.json`, `ratings.json`, `live.json`, `status.json`, `showtimes.json`. Art sources must stay out of `status.json` in particular, because the web app and the 1.5.1 app make their cinema chips from its sources.
- **Art gets its own files:** `data/art.json` (every exhibition seen, per source, plus source health; committed, like `items.json`) and `data/art-live.json` (what the app reads; published, not committed, like `live.json`).
- **No art pushes during the beta** (no ntfy, no Firebase topic). An art source that breaks or goes stale shows up as a line in the Art view. The closing reminder is a local notification on the phone, not a push.
- **No workflow changes.** `python -m whatson run` does the films exactly as now, then the art in its own `try` block, so art can't fail the run or change its exit code. The workflow already commits `data/` with `git add -A` and publishes `data/*.json`, so Max has nothing to paste. The `ci.yml` live dry run covers art for free.
- **Art lists on the phone go in their own file**, so the 1.5.1 app never sees them after a rollback.

## Main source: sagg.info (checked 2026-12-20)

Singapore Art & Gallery Guide. WordPress; robots.txt allows crawling; no REST route for its events, so we parse the HTML (small, stable markup).

- **Current:** `/events/?event_type=exhibition`, 75 shows on one page (no paging). **Upcoming:** `/events/?event_range=upcoming`, 23.
- **Each card** (`div.st-category-wrapper`): title link to `/event/<slug>/` (slug = our id); a 300×212 **landscape** thumbnail (drop the `-300x212` suffix for full size; loads fine from another site); one line `16 Jan - 27 Feb 2027, Richard Koh Fine Art`, i.e. dates then the organiser (not always the venue). Date forms: `1 - 31 Dec 2026`, `24 Oct - 29 Dec 2026`, `16 Oct 2026 - 31 Jan 2027`.
- **Event page** (fetched once, only for new shows, ~7–10 a week): the description, `Venue:` (full address), `When:` (dates, sometimes opening hours, e.g. "11am - 7pm Tuesday to Saturday"), `By:`.
- **Museums vs galleries:** `/venues/?venue_type=Museum` lists 20 museums (SAM, National Gallery, ACM, Peranakan, National Museum, ArtScience, NUS Museum, …), and their names match the cards' organisers exactly: 29 of the 75 current shows are at a museum. Esplanade, Indian Heritage Centre, SCCC and NHB aren't filed as museums; a short hand list groups them with the museums. Everything else counts as a gallery (sagg also has "Alternative Art Space", "Auction House", …; the beta lumps them in with galleries).
- **Things to leave out or tuck away:** 3 online exhibitions ("… - Online Exhibition": leave out); 13 long-running shows that started before 2026 (Future World since 2016, Laws of Our Land until 2030: a folded "Long-running" group at the end, never in the shelves); organiser "n/a" (2); a "Christmas Sale".
- **Out of scope for now:** sagg's other event types (talks, workshops, tours, festivals, performances, open calls). Its Film list might feed the cinema side later.
- **Timing:** Singapore Art Week runs 18–31 Jan 2027 (ART SG 22–24 Jan), and most of the 23 upcoming shows open that week. **A beta on Max's phone by ~15 Jan would catch it.**

## Backup source: ArtRabbit (checked 2026-12-20)

www.artrabbit.com, an international, open-submission listings site (galleries and venues add their own shows).

- **Listing:** `/all-shows/singapore/current` (61 shows, 20 a page sorted by closing date, `?page=2…4`) and `/all-shows/singapore/upcoming` (2 pages). The HTML is rendered on the server. Each card has the type ("Exhibition", "Art Fair"), the title, `05 Nov 2026 – 20 Dec 2026`, the venue (the actual place, e.g. "NUS Museum", "Yeo Workshop"), an image on `img.artrabbit.com`, the event link `/events/<slug>` and sometimes an opening night ("Opening: 22 Jan 2027, 19:00").
- **Coverage vs sagg:** about half of ArtRabbit's shows are on sagg too. The rest are mostly what sagg misses: NUS Museum (8 shows), ArtScience Museum (4), the Natural History Museum, the National Library, Objectifs (so Objectifs needs no module of its own), and galleries such as Yeo Workshop, JW Projects, Gajah, Ames Yavuz and Queensway Television. If sagg went away, ArtRabbit alone would still show ~80 shows, with fewer of the small galleries.
- **Terms:** ArtRabbit's terms ask for personal, non-commercial use and say nothing about automated access. **Its robots.txt allows the listing pages for ordinary bots but turns away AI crawlers by name (GPTBot, ClaudeBot).** The scheduled run is the app's own bot with its own User-Agent, not an AI crawler, but that's Max's call (see **Open question**). Either way, take only facts from ArtRabbit (title, dates, venue, link; image URLs were dropped in 2.0.1, since `img.artrabbit.com` refuses other sites), not its descriptions, since `art-live.json` is public like the film data.
- **Politeness:** ~6 pages a run, ≥2 s apart; no event pages needed.

### How the two work together (recommended)

- **Both sources run every time and are merged into one list.** A spare that only runs when sagg fails would be untested when it's needed, and running both also gets the shows sagg misses. A show counts as the same show when the closing dates match (±1 day) and the normalised titles match, or one contains the other (sagg's "Ai and Aiko: Love Can Happen Anywhere" is ArtRabbit's "Love Can Happen Anywhere"). The server does the merge, so the app (and later the web app) gets one list, with a link per source.
- **Detecting trouble:** a source that fails twice in a row (HTTP 403/429, a captcha page, 0 shows) is flagged as down. A source that loads but adds no new show for 21 days is flagged as stale (sagg normally adds 7–10 a week). Both flags go in `art-live.json`, and the Art view shows one line ("sagg.info hasn't updated in 3 weeks; showing ArtRabbit's listings"). After the beta, those flags could go to the Problems notifications.

### Looked at, not used

- **Ocula** (ocula.com): its Singapore exhibitions page answers automated requests with a Cloudflare bot check. Don't try to get past it.
- **Artforum artguide** (artguide.artforum.com): it has a public JSON API with exhibitions, opening nights and venue types, but only 2 Singapore shows out of 1,717 worldwide.
- **Museum websites** (National Gallery, SAM, NHB's museums): their exhibition lists load with JavaScript, and NHB's museum pages have moved to new subdomains. Both sources above cover the museums anyway.
- **STB's Tourism Information & Services Hub API:** it needs a registered key, its FAQ says most TIH features are being discontinued, and its site didn't answer from here. Don't build on it.
- **Art Galleries Association Singapore (AGAS):** it runs Singapore Gallery Month (August) but has no ongoing listing. **Time Out / Honeycombers:** articles, not listings. **Instagram / Facebook:** their terms forbid scraping.

## Data

An exhibition is an `Item` subclass (`type: "exhibition"`), stored per source in `art.json`. It adds `opens` and `closes` (`YYYY-MM-DD`), `organiser` (sagg), `venue` (name; plus address from sagg's page), `kind` (`museum` / `gallery`), `hours` (sagg), `opening` (an opening night, ArtRabbit) and `summary` (sagg only: the first ~500 characters of the description, credited). `poster` is the full-size image.

- **Showing:** `now` from `opens` to `closes`, `soon` before that. An exhibition is unlisted once it closes or drops off its source.
- **New** works as it does for films: first seen. Each source's first run seeds silently, so the New list starts empty and fills at ~7–10 shows a week. A show already listed by one source is not new again when the other picks it up. Repeats are matched on title *and* venue, so two galleries' "Untitled" aren't one show.
- **The app works out "Closing soon" (14 days or less) and "Long-running" (opened over a year ago) from the dates**, so they never go stale between runs.
- **`art-live.json`:** `{checked, sources: {sagg: {ok, count, error, stale}, artrabbit: {…}}, new_days, shows}`. `shows` holds the merged list: listed shows plus those new in the last 30 days, each with its sources' links. About 130 shows, ~15 KB gzipped.
- `art.json` grows by ~700 shows a year (~350 KB). That's fine, and it only changes when listings do.

## Phase 1: server (one session; invisible to v1, so it can merge to `main` early)

- `whatson/art.py`: `ART_SOURCES`, `Exhibition`, and the art pass (`Store("data/art.json")` → merge each source → fetch sagg pages of new shows → merge across sources → stale/down flags → write `art-live.json`). `__main__.py` calls it after the film run; with `--dry-run` it only logs.
- `whatson/sources/sagg.py` and `whatson/sources/artrabbit.py`.
- `store.py`: `Store` takes the item class (default `Item`). That's the only change to shared code; a test checks that `items.json` comes out byte-for-byte the same.
- Tests, built from trimmed copies of the pages saved on 2026-12-20: card and date parsing for both, museum vs gallery, online shows left out, the cross-source merge (the real pairs above), stale/down flags, the `art-live.json` build, and isolation (an art crash leaves the films' files and the exit code alone).
- Check it from the branch's `ci.yml` live job, since neither site is verified from GitHub's runners yet. Once merged, the next `update` run seeds `art.json` silently and publishes `art-live.json`.
- The "hobbies" cloud environment allows `sagg.info` and `www.artrabbit.com`, so a session there can fetch both directly.

## Phase 2: app 2.0 (branch only; TestFlight betas)

- **A Films | Art switch at the top of Now, Soon and New** (a segmented control under the title; the app remembers it, the same on all three; Now's tab icon turns into a picture frame). The tab bar stays at five tabs; a sixth would hide behind "More" on an iPhone.
- **In the Marquee look** (colours, fonts, chips and cards from `Palette.swift` / `Theme.swift`). New UI ideas wait until after the beta.
- **Art Now:** chips All / Museums / Galleries; Closing Soon and Opened This Week shelves; then every show by closing date, with Long-running folded at the end. Cards are **landscape** (the images are wide, not posters): one column on a phone, two on the open Duo.
- **Art Soon:** grouped by opening week (Singapore Art Week will be one big group), with opening nights when ArtRabbit has them. **Art New:** grouped by the day first seen.
- **Exhibition page:** image, title, venue and organiser, "Until Sat 31 Jan" / "Opens Fri 16 Jan" / "Closing soon", opening night, hours, address (tap for Maps), the summary ("From sagg.info"), a button per source (Open on sagg.info / ArtRabbit), ☆ Want to See.
- **Want to See** gets an Art section (On Now / Opening Soon / Closed), and **a local reminder a week before a wanted show closes** (at 10 am; one per show; cancelled if it's taken off the list; on the phone only). It respects the Want to See switch in ... → Notifications.
- **Code:** `ArtCatalog` downloads and caches `art-live.json` on its own (the film `Catalog` is untouched). The art Want to See goes in `art-want.json` in the App Group. Backups gain an `art` key; 1.5.1 and the web app ignore unknown keys on restore (the web app's `restore` reads only `want`/`tickets`, and Swift's `Codable` skips extra keys).
- **Unchanged:** the widget, server notifications, film screens, Tickets.
- **Version 2.0.** Builds come from the branch (`-f 'inputs[ref]=<branch>' -F 'inputs[upload]=true'`). The plan was to keep `main`'s `ios/` at 1.5.1 until Max keeps v2, because every `ios/` change on `main` uploads a build. But the art list is only published once the server is on `main`, and Claude sessions can push only one branch, so PR #30 carries both: merging it puts 2.0 on `main` too (Max can roll back as below).
- **Built 2026-12-20** as planned, with these choices: tab titles On Now / Opening Soon / New in art mode; landscape 3:2 cards (pictures cropped on cards, whole on the page); a show's page from what Want to See saved once no site lists it; a show added less than a week before it closes gets no reminder (Closing Soon shows it); before the server is merged, the art tabs say the listings aren't published yet.

## Phase 3: web app (after the app beta; Max: app first)

The same switch in the header, an art feed, an art Want to See in localStorage `cinema.art`, and an `art` key in backups. Site changes go live for everyone at merge, which is why this waits.

## After the beta

- **Keep v2:** merge app 2.0 to `main`, and Max tags `v2.0.0`. Then decide: art alerts (none / a weekly digest of new museum shows / every new museum show), down/stale warnings as Problems notifications, art in the widget, UI changes, sagg's talks and tours, and games later.
- **Roll back:** TestFlight → the 1.5.1 build (until ~2027-03-20; after that, rebuild from the tag). Server: `git checkout v1.5.1 -- whatson site tests ios` on a branch, merge. `data/art.json` can stay (v1 never reads it).

## Settled

**ArtRabbit as the backup (Max, 2026-12-20: "use artrabbit"):** it runs alongside sagg every time, merged, as recommended. Its robots.txt turns away AI crawlers by name; the scheduled run is the app's own bot.
