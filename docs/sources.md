# Sources — how each site lists films

Surveyed and verified 2026-10-29 through the CI `live` job (Claude cloud sessions can't reach these sites). The job prints what every scraper finds on non-`main` pushes; `scripts/probe.py <name>` shows what a site exposes. Showing status: "now" or "soon" per item (see each source).

**On sale** (`on_sale`, 2026-11-21) — whether tickets can be bought yet: Filmhouse and SFS: the film lists at least one screening; Shaw: on the Advance Sales tab or a now-showing tab (Coming Soon alone: not yet); AFA: always (tickets are sold on the event page from the start); GV: on the `advancesales` or `nowshowing` list (`comingsoon` alone: not yet).

## Filmhouse — https://filmhouse.sg

- Indie cinema at Golden Mile Tower, Beach Road (former Projector space), three halls.
- **Platform:** WordPress + Elementor. Site and ticketing by JACRO (taposapp.com). Gift cards via cineticketing.com.au (`FILSIN`).
- **Listing pages:**
  - All films: `/films`
  - Coming soon: `/films/coming-soon/`
  - Leaving soon: `/seasons-events/ls/`
  - Seasons/festivals: `/seasons-events/<slug>/` (e.g. `fhh`, `wuxia`, `fff26`, `mif`)
  - Events: `/events/`, community events: `/other-events/`
- Film detail URL pattern: not yet confirmed.
- **Try first:** `/wp-json/` (look for a films post type) and `/feed/`. Fall back to parsing `/films` + `/films/coming-soon/`.
- General-release showtimes update weekly on Tuesdays.
- **Implemented (verified live 2026-10-29, 34 films; alerts):** `whatson/sources/filmhouse.py`. Showing: coming-soon page → soon, else now. No film post type over REST and `/feed/` is empty. Listings are rendered server-side by the JACRO plugin: each film is a `div.jacro-event` card with a poster link and an `a.liveeventtitle` title link to `http://filmhouse.sg/film/<id>/<slug>` (JACRO's numeric id = our id), plus `/filmhouse-singapore/booknow/<n>` showtime links. Reads `/films/` and `/films/coming-soon/` (tagged "Coming soon"). Posters on `cdn.taposapp.com`.
- **Screening times (2026-10-30):** inside each card, `div.performance-list-items-outer` holds `ul.performance-list-items`, each with a `div.heading` day ("Friday 30th October", no year) and `li` > `a.film_book_button` (href `/filmhouse-singapore/booknow/<n>`, `span.time` "4:10 pm"), `div.movietag` with `span.tag` labels ("4K", "LastChance", "With Intro", "Live Q&A"; kept as the note, "Last Chance · 4K"). Sold-out screenings are `a.soldfilm_book_button` with no href ("Sold Out"): kept, noted "Sold out", linked to the film page. Year inferred: the nearest date from a week ago on. Verified live 2026-10-30: 74 screenings for 36 films over ~7 weeks.

## Shaw Theatres — https://shaw.sg

- Mainstream multiplex chain, several locations.
- **Listing page:** `/movie`, with tabs "New Now Showing", "Ending Soon", "Advance Sales", "Top Movies", "Coming Soon".
- **Movie data is not in the HTML** — it's loaded by JavaScript. Find the JSON endpoint the page calls (browser devtools → Network on `/movie`) and poll that directly. Playwright is the fallback.
- Location pages: `/theatre/location/<id or slug>`.
- **Implemented (verified live 2026-10-29, 64 films; alerts):** `whatson/sources/shaw.py`. Showing: Coming Soon / Advance Sales tabs → soon (unless also on a now-showing tab). Next.js site on `shaw.sg` (www redirects). Tabs load JSON from `shaw.sg/internal/get_now_showing_movies`, `get_advance_sale_movies`, `get_top_movies`, `get_coming_soon_movies`, but these return a 404 page to plain `requests` (even with Referer), so the scraper renders `/movie` in Chromium, clicks each tab, and reads `/movie-details/<id>` cards (title in the card's `<h3>`, tag = tab name). Language/format variants are separate ids (e.g. `V [CANTO]`, `V [M]`). Posters: card `<img>` src is `shawsgqk.gumlet.io/fetch/<azure url>?w=…`; gumlet 403s a foreign Referer, so we store the `snow-shaw-cdn.azureedge.net/...-Poster-<n>` URL (WebP, any Referer). Image requests are fulfilled with a 1x1 PNG during scraping — aborting them made Shaw swap in `/assets/images/noimage.png`.

## Asian Film Archive — https://asianfilmarchive.org

- Screenings mostly at Oldham Theatre.
- **Platform:** WordPress + Elementor + an events plugin (taxonomy `mep_cat`, which suggests the "Event Manager for WooCommerce" plugin — post type likely `mep_events`). Tickets sold on the event page itself (WooCommerce cart).
- **Listing pages:** `/whatson/`, `/events-calendar/`, programmes under `/event-archive/programmes/` and `/mep_cat/programme/`.
- **Event detail URL pattern:** `/event-calendar/<title-slug>-<year>/`, e.g. `/event-calendar/hush-2016/`. Repeat screenings get suffixes (`-1`, `-2`); some add a programme tag (`-reciprocal`). → Normalise the id by stripping repeat suffixes so one film = one alert.
- **Try first:** `/wp-json/wp/v2/mep_events?per_page=100&orderby=date` and `/feed/?post_type=mep_events`.
- **Implemented (verified live 2026-10-29; alerts):** `whatson/sources/afa.py` — showing from the plugin's `event_informations` meta (`event_upcoming_datetime`/`event_start_datetime`, `event_expire_datetime`): ended screenings dropped, start within 7 days → now, later → soon; `mep_events` over WP REST (1,770 posts in total), latest 50 with `_fields=id,slug,link,title,date,class_list,yoast_head_json` (~270 KB; with `_embed` it was ~1 MB). Poster = Yoast `og_image`; tags from `class_list` (`mep_cat-*`, `tag-*`). HTML fallback reads `/event-calendar/<slug>/` links on `/whatson/` and `/events-calendar/`. id = slug with repeat suffixes (`-1`, `-2`) stripped; 4-digit years and programme tags are kept. Talks and programme pages are left out (2026-12-20, Max asked): posts titled "[TALK] …", or with event categories (`mep_cat`) but not "Screening" (e.g. "Past Time", "Singapore Shorts 2026", partner programmes); posts with no category are kept. Shorts programmes that are screenings stay. "[SOLD OUT]" is stripped from titles. One run (of four, minutes apart) got a non-JSON reply and empty pages — probably bot protection; the next run was fine.
- **Bot check:** SiteGround answers with a captcha page (`/.well-known/sgcaptcha/`, HTTP 200, a meta refresh) instead of the REST JSON after bursts of runs from GitHub: 2026-10-30 (the 4th push in 6 min), and from 2026-12-20 18:12 UTC, after about ten live CI runs in five hours (four in one minute). Not worked around: the source stops at the captcha without trying the listing pages (`http.Blocked`), the warning push says the site is blocking the check, and its last listings stay up (without screening times) until it answers again.
- **Screening times (2026-10-30):** one post = one screening (no multi-date meta seen): start from `event_upcoming_datetime`/`event_start_datetime`, link = the post; "[SOLD OUT]" in the title → note "Sold out". Start at exactly midnight = a date-only listing (e.g. "Off the Catalogue"), no time shown. `location_name` is read but was empty on every post (2026-10-30), so AFA times have no venue.

## Golden Village — https://www.gv.com.sg (web app only, no alerts)

- Biggest chain. AngularJS site behind Cloudflare: headless Chromium gets a bot challenge, but plain `requests` POSTs (JSON body `{}`, Origin/Referer set) to `/.gv-api/nowshowing`, `/.gv-api/advancesales`, `/.gv-api/comingsoon` return JSON (`filmCd`, `filmTitle`, `imageLink`, `language`, `rating`, `type` Single/Group, `specialEvent`). Don't try to get past the challenge if plain requests start failing.
- **Implemented (verified live 2026-10-29):** `whatson/sources/gv.py`. Titles lose the trailing `*`, "(Hindi) X" → "X (Hindi)", ALL-CAPS → capitalised. Detail URL `GVMovieDetails#/movie/<filmCd>` (Group → `GVGroupSynopsis#/group/`, events → `GVEventDetails#/event/`).

## Singapore Film Society — https://www.singaporefilmsociety.com (web app only)

- SFS Somerset (GV Cineleisure Hall 6) plus SFS Spotlight/Showcase screenings at other halls. Site on Duda; tickets via Eventive (bucket `6a277454f068b0ba9c60baae`, frontend `events.singaporefilmsociety.com`). `api.eventive.org` refuses requests without the client header the page sends, so the scraper loads the SFS homepage in Chromium and reads `/event_buckets/<id>/events?upcoming_only=true` as the page fetches it. One item per film (`films[].id`), URL `events.singaporefilmsociety.com/films/<id>`, poster `films[].poster_image`, tag = series ("SFS Somerset", "SFS Spotlight"). Showing: a session within 7 days → now. Events that started over 3 h ago are skipped: on 2026-11-27 the page loaded past events as well (42 films, only 13 with a screening left), which listed 22 old films as new for one run.
- **Screening times (2026-10-30):** one event = one screening: `start_time` (UTC), venue `venue.short_name` (e.g. "GV Cineleisure", else `venue.name`/`location`), note = what the event name adds after the film title ("Members-Only", "with Post-Screening Q&A …"). Links go to the film's Eventive page (lists its screenings with ticket buttons); event-page URLs weren't verified. Verified live 2026-10-30: 17 screenings for 11 films.

## Looked at, not included (2026-10-29)

- **Closed:** Cathay Cineplexes (ceased 2025), WE Cinemas, Filmgarde, The Projector.
- **Carnival Cinemas** (`carnivalcinemas.sg`, Indian-language films at Golden Mile Tower): scraped 2026-10-29 to 2026-11-23 from `service.carnivalcinemas.sg/api/QuickSearch/GetNowPlayingMovies` / `GetCommingSoonMovies` (sic, `location=Mumbai`). Removed at Max's request on 2026-11-23, after the API timed out from GitHub's runners on 17 runs in a row. The scraper is in git history (`whatson/sources/carnival.py`) if it's wanted back.
- **Alliance Française** (`alliancefrancaise.org.sg`): TLS certificate failed verification from GitHub's runners; not worked around.
- **SGIFF** (`sgiff.com`): festival 21 Oct–1 Nov 2026; its screenings are at the cinemas above (AFA lists them). WP REST is 403.

## Future sources (not v1)

- Gallery openings / things to do — social media (Instagram etc.). Scraping Instagram directly is fragile and against its terms; look at official APIs, venue newsletters/RSS, or aggregators first.
- Video games — high scores (e.g. OpenCritic/Metacritic). Max already has a Claude routine for this; decide whether to fold it in.

## Objectifs — https://objectifs.com.sg (added 2026-12-20, web app only)

- **Not answering GitHub's servers since 2026-12-20 18:12 UTC** (connect timeouts, while it answers a Claude session in ~2 s with the same User-Agent; Apache, not SiteGround). It started together with AFA's captcha, after a burst of test runs, so probably its host's firewall against GitHub's addresses. If it doesn't come back, drop it like Carnival (it's web-app only and lists no films now).

- **Platform:** WordPress (Astra + Elementor; WooCommerce shop). Mostly exhibitions, workshops and a shop; film screenings are occasional (the monthly-ish "Now Showing" outdoor programme, FreshTake!, the Objectifs Short Film Festival), usually programmes of short films, free or by donation.
- **Implemented:** `whatson/sources/objectifs.py`. Posts tagged "Film Screening" (tag looked up by slug `film-screening`, id 19 in Dec 2026) changed in the last 240 days, over WP REST with `_fields` incl. `content` (post bodies are ~35 KB each). Dates are only in the post text, in many forms ("14/08/2026, 7.30pm to 9pm", "Thu 22 Oct 2026, 7.30pm – 9pm", "Wed 16 Jul, 7.30pm" without a year, "16 JUL 2025, 7.30 to 9PM", "16/07/2025 – 19/07/2025"); a yearless date takes the nearest written year. Lines mentioning Zoom/online are skipped. A post is listed while any of its dates is today or later (old posts stay in "Now Showing" without "Past Events"); showing "now" within 7 days. Sessions → showtimes. Title drops the "Now Showing:" prefix. Poster = Yoast og_image (a wide banner, so it's last in the poster order). `may_be_empty = True`: months without a screening are normal, not a broken scraper. Not matched to TMDb (`ratings.UNMATCHED`: short-film programme titles would match unrelated features). Checked against all 21 tagged posts (2021–2026), each as of its posting day.


# Art (the v2 beta) — exhibitions, not films

Separate from the film sources (not in `whatson/sources/__init__.py`'s registry): `whatson/art.py` lists them, stores them in `data/art.json` and publishes `data/art-live.json`, so the v1 rollback stays clean (CLAUDE.md, Releases). Never alert. Both run every time and are merged into one show per exhibition (`art.same_show`: closing within a day and one title inside the other; or opening and closing within a day and the same first part of the title, "Singular Season by …"; or the same title at the same place whatever the dates, since the sites disagree on long-running shows' dates). Plan and the sources looked at and not used: `docs/v2-plan.md`. Checked from a Claude session (environment "hobbies") on 2026-12-20: a live run found sagg 99, ArtRabbit 91, merged into 156 shows (34 listed by both; 74 at museums).

## sagg.info — https://sagg.info (Singapore Art & Gallery Guide)

- **Platform:** WordPress; `event` posts have no REST route, so the HTML is read. robots.txt allows crawling.
- **Implemented:** `whatson/sources/sagg.py`. `/events/?event_type=exhibition` (current, ~75, one page) and `/events/?event_range=upcoming` (~23, one page). Card `div.st-category-wrapper`: title link `/event/<slug>/` (slug = id), thumbnail `…-300x212.jpg` (`thumb`; without the size suffix = `poster`), one line "16 Jan - 27 Feb 2027, Richard Koh Fine Art": dates (no comma inside) then the organiser ("By"; "n/a" → none). Online-only shows ("… - Online Exhibition") left out. Showing: `now` once opened.
- **Exhibition page** (read for listed shows not read yet, 25 a run, newest first; failures retried next run): in `div.page-content`, `<p><strong>Venue:</strong> …` (→ `address`), `When:` (dates, then sometimes hours: "…, 11am - 7pm Tuesday to Saturday" → `hours`), `By:`; the paragraphs before them (minus `p.event-img-caption`) → `summary`, cut to ~500 characters at a sentence.
- **Museums:** `/venues/?venue_type=Museum` (20 names, e.g. "Singapore Art Museum (SAM)"), read each run and added to `art.MUSEUMS` (which also lists Esplanade, Indian Heritage Centre, SCCC, NHB, National Library). `art.is_museum` matches organisers and ArtRabbit's places against them by words.

## ArtRabbit — https://www.artrabbit.com (Max chose it as sagg's backup, 2026-12-20)

- International, open-submission listings. Terms: personal, non-commercial use; nothing on automated access. robots.txt allows these pages for ordinary bots and turns away AI crawlers by name (GPTBot, ClaudeBot); the run uses its own User-Agent. Only facts are kept (no descriptions), since `art-live.json` is public.
- **Implemented:** `whatson/sources/artrabbit.py`. `/all-shows/singapore/current` and `/upcoming`, 20 a page; follows `?page=N` links (4 current pages and 2 upcoming in Dec 2026; at most 10 a list). Card `article.m_listing-item`: link `a.m_listing-link` `/events/<slug>` (slug = id), type `p.b_categorical-heading` (only "Exhibition" and "Art Fair" kept), title `.b_small-heading.mod--primary`, dates `.mod--colour` ("05 Sep 2026 – 10 Jan 2027"), opening night `.b_highlight` ("Opening: 22 Jan 2027, 19:00" → `opening`), then `.b_instructional-text`: the place ("Visual Arts Centre Singapore | Dhoby Ghaut" → `venue` before " | ") and the city (must say Singapore). **No pictures:** the cards' images are on `img.artrabbit.com`, which answers 403 to everything but ArtRabbit's own pages (any User-Agent, with or without its Referer, even `/robots.txt`; seen 2026-12-20, when the app's exhibition pages showed empty boxes). That's hotlink protection, so don't get round it: the scraper keeps no image, and `art.py` (`NO_PICTURES`) publishes none from ArtRabbit, including those stored before. A show on both sites has sagg's picture; ArtRabbit-only shows get the app's placeholder.
- Covers what sagg misses: NUS Museum, ArtScience Museum, Objectifs' exhibitions, more galleries.
- Its show pages are behind a bot check too (`/events/<slug>` → `?__cc=1` → 403), so nothing is read from them.

## Venues' own sites — pictures and descriptions (2026-12-20, Max asked: museums and galleries)

- **Implemented:** `whatson/venues.py`, run by `art.run` after the listings, for shows with no picture or description from sagg (shows whose sagg page isn't read yet wait for it). Results in `data/art-venues.json` (committed): per show key, the page, picture and description found, or only when it was looked up (asked again after a week). At most 15 shows and 180 s a run; a site that fails is skipped for a week.
- **The venue's website:** sagg.info's venue directory (`/venues/`, `/venues/page/N/`, 377 venues in 13 pages, read monthly) matched to the show's place by name (`match_venue`: one name's words inside the other's, the closest by the words that say which place it is: "NUS Museum" is "NUS Museum, NUS Centre For the Arts (CFA)"), then that venue's sagg page, line "Internet:" (kept 90 days). `venues.SITES` adds places sagg lacks (National Library). Gillman Barracks' sagg page has no website.
- **The show's page:** the site's sitemap (robots.txt `Sitemap:`, else `/sitemap.xml`; up to 8 files), the addresses holding the title's words (three in four, or all for a one- or two-word title), exhibition pages first, press and news pages last, never tours, workshops, talks, shop or artwork pages (`NOT_SHOW`). The site's robots rules are kept. A page counts only if its title has the show's title words and it mentions a year the show is on (SAM's "Present Tense" contest page of 2024 isn't the 2027 show). Kept: `og:image` if it answers 200 with an image, and `og:description` (not the site's generic one), cut to 500 characters.
- **Trial from a Claude session, 2026-12-20, 53 shows without a picture:** 12 found, all with a picture, 11 with a description: SAM 3 (+ Learning Gallery), Esplanade 3, National Gallery 3 ("Singapore Stories" from its press release: no description), ACM 2 (no sitemap: found by the home page's links), Yeo Workshop 1. Not found: **NUS Museum** (7 shows; `museum.nus.edu.sg` → `nus.edu.sg/museum` answers with a bot check, Incapsula: don't get round it), **ArtScience Museum** (4; marinabaysands.com never answers, so it's skipped a week at a time), Alliance Française (its certificate chain is incomplete, so TLS fails; don't turn checking off), Art Week events at The Padang, Marina Bay Sands and Tanjong Pagar Distripark (no venue site), and galleries with no page yet for an upcoming show (asked again weekly). From GitHub (`ci` #103), the first 15 shows by closing date found 1, as here.
