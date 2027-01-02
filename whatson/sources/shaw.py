"""Shaw Theatres — a Next.js site; /movie is filled by JavaScript.

The page loads each tab from shaw.sg/internal/get_{now_showing,advance_sale,top,
coming_soon}_movies, but those return 404 to plain requests (verified 2026-10-29),
so render /movie in headless Chromium (Playwright), click each tab, and read the
/movie-details/<id> cards from the DOM (title from the card's <h3>).

Lido's screening times (for the iPhone app's film page) come from the /showtimes page, a day at a
time: see lido_times.
"""

from __future__ import annotations

import base64
import logging
import re
from datetime import date, datetime, timedelta
from urllib.parse import urlparse

from ..http import USER_AGENT
from ..models import SGT, Item, screening
from ..titles import film_key
from .base import Source, SourceError
from .html import harvest_links, slug_id

log = logging.getLogger(__name__)

BASE = "https://shaw.sg"
TABS = ["Now Showing", "Ending Soon", "Advance Sales", "Top Movies", "Coming Soon"]
SOON_TABS = {"Advance Sales", "Coming Soon"}
MOVIE_PATH = r"^/movie-details/\d+"
# Posters come through Shaw's gumlet image proxy, which answers 403 to pages on other sites;
# the Azure CDN behind it serves the same image to anyone.
GUMLET = re.compile(r"^https://[^/]+\.gumlet\.io/fetch/(https?://[^?]+)")
LIDO = 1  # Shaw's locationId
LIDO_DAYS = 8  # today and the week ahead
SHOW_TIMES = re.compile(r"/internal/get_show_times\?date=(\d{4}-\d\d-\d\d)")
PIXEL = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")


def movie_id(url: str) -> str:
    """Prefer a numeric path segment (stable if the title slug is edited), else the path."""
    segments = [s for s in urlparse(url).path.split("/") if s]
    for s in segments[1:]:
        if s.isdigit():
            return s
    return slug_id("/".join(segments[1:]))


class Shaw(Source):
    key = "shaw"
    name = "Shaw Theatres"
    url = BASE + "/movie"
    # Lido's screenings by film key, from this run's fetch. None: not read (see lido_times).
    lido: dict[str, list[dict]] | None = None

    def fetch(self, http) -> list[Item]:
        self.lido = None
        return self.first_working(http, self.from_browser)

    def items_from_html(self, page_html: str, found: dict[str, Item], tag: str | None = None) -> None:
        for link in harvest_links(page_html, self.url, MOVIE_PATH):
            if not link["title"]:
                continue
            mid = movie_id(link["url"])
            poster = link["poster"]
            if poster and (m := GUMLET.match(poster)):
                poster = m.group(1)
            item = found.setdefault(mid, Item(source=self.key, id=mid, title=link["title"],
                                              url=link["url"], poster=poster))
            if tag and tag not in item.tags:
                item.tags.append(tag)
            if tag:  # a film on any now-showing tab is "now", even if also in Advance Sales
                item.showing = "now" if tag not in SOON_TABS or item.showing == "now" else "soon"
                # Tickets: anything showing, or in Advance Sales; only Coming Soon isn't bookable yet.
                item.on_sale = item.showing == "now" or "Advance Sales" in item.tags

    def from_browser(self, http) -> list[Item]:
        try:
            from playwright.sync_api import sync_playwright
        except ImportError as e:
            raise SourceError("playwright not installed (pip install playwright; playwright install chromium)") from e

        found: dict[str, Item] = {}
        with sync_playwright() as p:
            browser = p.chromium.launch()
            try:
                page = browser.new_page(user_agent=USER_AGENT)
                # Posters aren't needed to read the DOM, but a failed image makes Shaw swap in its
                # "no image" placeholder, so answer image requests with a 1x1 PNG instead.
                page.route("**/*", lambda route: route.fulfill(status=200, content_type="image/png", body=PIXEL)
                           if route.request.resource_type == "image" else route.abort()
                           if route.request.resource_type in ("media", "font") else route.continue_())
                page.goto(self.url, wait_until="load", timeout=60_000)
                settle(page)
                self.items_from_html(page.content(), found)
                for tab in TABS:
                    try:
                        page.get_by_text(tab, exact=True).first.click(timeout=5_000)
                    except Exception:  # noqa: BLE001 - tab not on the page
                        continue
                    settle(page)
                    self.items_from_html(page.content(), found, tag=tab)
                if found:
                    self.lido = lido_times(page, found)
            finally:
                browser.close()
        return list(found.values())


def settle(page) -> None:
    try:
        page.wait_for_load_state("networkidle", timeout=20_000)
    except Exception:  # noqa: BLE001 - analytics can keep the network busy
        pass
    page.wait_for_timeout(1_500)


def lido_times(page, found: dict[str, Item]) -> dict[str, list[dict]] | None:
    """Lido's screenings for the coming days, by film key. The /showtimes page is opened for each
    day and the reply it loads for itself is read (~2 s a day). None if any day couldn't be read, so
    the app keeps its last copy rather than showing a gap; the film listings don't depend on it."""
    day = datetime.now(SGT).date()
    last = day + timedelta(days=LIDO_DAYS - 1)
    films: dict[str, list[dict]] = {}
    days = 0
    try:
        while day <= last:
            shown, reply = showtimes_page(page, day)
            if not day <= shown <= last:
                break  # nothing more posted for these days
            for key, sessions in lido_day(reply, shown, found).items():
                films.setdefault(key, []).extend(sessions)
            days += 1
            day = shown + timedelta(days=1)
            page.wait_for_timeout(1_000)
    except Exception as e:  # noqa: BLE001
        log.warning("shaw: Lido times not read: %s on %s: %s", type(e).__name__, day, str(e).splitlines()[0][:200])
        return None
    log.info("shaw: Lido: %d screenings of %d films over %d days", sum(map(len, films.values())), len(films), days)
    return films


def showtimes_page(page, day: date) -> tuple[date, list[dict]]:
    """What /showtimes loads when opened for a day: the day it shows, and that day's films, each
    with its screenings at every Shaw cinema. For a day with nothing posted yet it shows the next
    day that has something, or else the last."""
    for attempt in (1, 2):
        try:
            with page.expect_response(lambda r: SHOW_TIMES.search(r.url), timeout=20_000) as reply:
                page.goto(f"{BASE}/showtimes?date={day}&movie=&location=", wait_until="commit", timeout=30_000)
            shown = date.fromisoformat(SHOW_TIMES.search(reply.value.url).group(1))
            return shown, reply.value.json()
        except Exception:  # noqa: BLE001 - slow once in a while: one more try
            if attempt == 2:
                raise
            page.wait_for_timeout(2_000)


def lido_day(reply: list[dict], day: date, found: dict[str, Item]) -> dict[str, list[dict]]:
    """A day's Lido screenings by film key, each a screening() with its hall ("IMAX", "Premiere"; none
    for the ordinary halls), linked to Shaw's page of that film's times at Lido that day. Shows after
    midnight carry the next day's date and get `night`, the day they're listed under. A film's times
    can be under another release id than its listing, hence film keys; `title` is kept when it says
    which version it is ("V [CANTO]")."""
    out: dict[str, list[dict]] = {}
    for film in reply:
        for s in film.get("showTimes") or []:
            if s.get("locationId") != LIDO:
                continue
            listed = found.get(str(s.get("movieReleaseId")))
            title = " ".join((listed.title if listed else film.get("primaryTitle") or "").split())
            start = datetime.strptime(f"{s['displayDate']} {s['displayTime']}", "%Y-%m-%d %I:%M %p")
            d = screening(start, f"{BASE}/showtimes?date={day}&movie={film['movieId']}&location={LIDO}",
                          hall(s.get("locationVenueName") or ""), "Sold out" if s.get("seatingStatus") == "SO" else None)
            if start.date() != day:
                d["night"] = day.isoformat()
            if re.search(r"[\[(]", title):
                d["title"] = title
            out.setdefault(film_key(title), []).append(d)
    return out


def hall(venue: str) -> str | None:
    """"Lido IMAX" -> "IMAX", "Lido premiere 2" -> "Premiere", "Lido Hall 5" -> None."""
    name = re.sub(r"^Lido\s+|\s+\d+$", "", venue.strip(), flags=re.I).strip()
    if not name or name.lower() in ("hall", "lido"):
        return None
    return name[0].upper() + name[1:]
