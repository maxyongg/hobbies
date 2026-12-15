# hobbies

**cinema** — what's showing at Singapore cinemas, and a push when Filmhouse, Shaw or the Asian Film Archive list a new film.

## What it does

Every 6 hours a GitHub Actions job:

1. Checks the listings of **Filmhouse**, **Shaw Theatres**, the **Asian Film Archive**, **Golden Village** and the **Singapore Film Society** (SFS Somerset).
2. Compares them with every film it has seen before (`data/items.json`).
3. For each new film at Filmhouse, Shaw or AFA: sends a push via [ntfy](https://ntfy.sh) and shows it in the **Cinema** widget of the Claude iPhone app.
4. Looks up **IMDb** and **Letterboxd** ratings for each film (matched by title through [TMDb](https://www.themoviedb.org); refreshed daily) for the web app and widget.
5. Publishes the web app: **Now showing** and **Coming soon** across all six (one card per film, with its ratings and a link to each cinema showing it), plus **New** listings. Films at Filmhouse, AFA and SFS also show their **screening times** (each links to book); for the chains, tap the cinema.

When a coming-soon film at Filmhouse, Shaw or AFA goes on sale (advance sales open, or its first screenings are listed), you get a **tickets on sale** push; the web app marks those films "Tickets on sale" at every cinema and lists them first under Coming soon.

The web app also has two personal tabs: **Want to see** (tap ☆ on a poster; shows where and when each film is on) and **Tickets** (tap 🎟 after booking: time, cinema, seats, booking ref, e-ticket link or screenshot, add to calendar). They're saved in your browser only, never in this public repo; use Back up / Restore at the bottom of either tab to move them to another browser.

The first successful check of each cinema records what's already showing without alerting. If a cinema's scraper breaks (errors or finds nothing twice in a row), you get one warning push.

Live at **https://maxyongg.github.io/hobbies/**. Run it on demand from Actions → update → Run workflow.

## Setup (done 2026-10-29)

1. **Workflows** in `.github/workflows/`: `update.yml` (every 6 h) and `ci.yml` (tests; live dry run on non-`main` pushes).
2. **Pages:** Settings → Pages → Build and deployment → Source: **GitHub Actions**.
3. **Alerts:** repo secret `NTFY_TOPIC` = the topic subscribed to in the ntfy app (Settings → Secrets and variables → Actions). Optional: `NTFY_TOKEN` secret and `NTFY_SERVER` variable for a self-hosted or protected server.
4. **Widget (2026-12-15):** a Claude widget, "Cinema" (claude.ai artifact `a860d63b-fb97-4442-9a5e-b2c5ec62f708`). In the Claude iPhone app (iOS 26.4 or later), add Claude's "Widgets" to the Home Screen and choose Cinema. It reads `data/items.json` and `data/ratings.json` from raw.githubusercontent.com about hourly. [`widget/`](widget/) keeps a copy of its source; the artifact is the live version. It replaced the Scriptable widget.
5. **Ratings (2026-10-30):** repo secret `TMDB_API_KEY` (free TMDb API key), passed to `update.yml` and the `ci.yml` live job.

## Wrong rating?

Films are matched to IMDb/Letterboxd by title, so a few go wrong (remakes, common titles). Fix one in [`data/rating-overrides.json`](data/rating-overrides.json): `"<film title as on the site>": "<IMDb or TMDb link>"`, or `null` to show no rating. It applies on the next run.

## Run locally

```sh
pip install -r requirements.txt pytest
python -m playwright install chromium   # only needed for Shaw
python -m whatson run --dry-run         # fetch and print; writes nothing, alerts nobody
python -m whatson run --source afa      # real run for one source (NTFY_TOPIC=... to push)
python -m pytest
python scripts/probe.py shaw            # what a site exposes, when a scraper breaks
```

## Adding a source

Write `whatson/sources/<name>.py` with a `Source` subclass (`key`, `name`, `url`, `fetch(http) -> list[Item]`) and add it to `SOURCES` in `whatson/sources/__init__.py`. Use `Item.type` for non-film things (e.g. `"exhibition"`, `"game"`).

## Roadmap

- **v1** — new-film alerts for Filmhouse, Shaw, AFA.
- **Later** — gallery openings and things to do in Singapore.
- **Later** — highly rated new video games (currently a separate Claude routine).

Handover notes for Claude sessions: [`CLAUDE.md`](CLAUDE.md). How each site lists films: [`docs/sources.md`](docs/sources.md).
