"""ArtRabbit: Singapore's current and upcoming exhibitions. Art beta, run alongside sagg.info.

An international, open-submission listings site (galleries add their own shows). Max chose it on
2026-12-20 as the backup for sagg (docs/v2-plan.md): about half its shows are on sagg too, the rest
mostly ones sagg misses (NUS Museum, ArtScience Museum, Objectifs, more galleries). Its terms ask for
personal, non-commercial use; its robots.txt allows these listing pages for ordinary bots (it turns
away AI crawlers by name; this run is the app's own bot). Only facts are kept (title, dates, place,
link, image), not its descriptions, since art-live.json is public.

Listing pages are server-rendered, 20 shows a page sorted by closing date: /all-shows/singapore/current
and /upcoming, with "?page=N" links to the next page. Each show is an article.m_listing-item: a link
/events/<slug>, a type (p.b_categorical-heading: "Exhibition", "Art Fair"; talks and the like are left
out), the title (.mod--primary), "05 Sep 2026 – 10 Jan 2027" (.mod--colour), sometimes "Opening: 22 Jan
2027, 19:00" (.b_highlight), then the place ("Visual Arts Centre Singapore | Dhoby Ghaut") and the city.
"""

from __future__ import annotations

import re
from datetime import datetime
from urllib.parse import urljoin

from bs4 import BeautifulSoup

from ..art import Exhibition, date_range, month, showing
from ..models import SGT
from .base import Source, SourceError
from .html import clean

BASE = "https://www.artrabbit.com"
LISTS = ["/all-shows/singapore/current", "/all-shows/singapore/upcoming"]
MAX_PAGES = 10  # per list; Singapore had 4 current pages and 2 upcoming in Dec 2026
TYPES = {"exhibition", "art fair"}
OPENING = re.compile(r"(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4}),?\s+(\d{1,2}):(\d{2})")
POSTER_WIDTH = 680  # the srcset width used for the large image (the card image is ~350 px)


def image_urls(card) -> tuple[str | None, str | None]:
    """(thumb, poster): the card's own image and a larger one from its JPEG srcset."""
    img = card.select_one("img[src]")
    thumb = urljoin("https:", img["src"]) if img else None
    poster = thumb
    for source in card.select("source[srcset]"):
        if "webp" in (source.get("type") or ""):
            continue
        sizes = []
        for part in source["srcset"].split(","):
            bits = part.split()
            if len(bits) == 2 and bits[1].endswith("w") and bits[1][:-1].isdigit():
                sizes.append((int(bits[1][:-1]), urljoin("https:", bits[0])))
        if sizes:
            big = [s for s in sorted(sizes) if s[0] >= POSTER_WIDTH]
            poster = (big[0] if big else max(sizes))[1]
            break
    return thumb, poster


def opening_night(text: str) -> str | None:
    """"Opening: 22 Jan 2027, 19:00" -> "2027-01-22T19:00"."""
    m = OPENING.search(text)
    if not m or not month(m[2]):
        return None
    try:
        return datetime(int(m[3]), month(m[2]), int(m[1]), int(m[4]), int(m[5])).strftime("%Y-%m-%dT%H:%M")
    except ValueError:
        return None


def parse_list(page: str, today) -> list[Exhibition]:
    soup = BeautifulSoup(page, "lxml")
    items = []
    for card in soup.select("article.m_listing-item"):
        link = card.select_one("a.m_listing-link[href^='/events/']")
        kind = card.select_one(".b_categorical-heading")
        title = card.select_one(".b_small-heading.mod--primary")
        dates = card.select_one(".b_small-heading.mod--colour")
        if not (link and kind and title and dates) or clean(kind.get_text(" ")).lower() not in TYPES:
            continue
        slug = link["href"].split("/events/", 1)[1].split("?")[0].split("#")[0].strip("/")
        span = date_range(clean(dates.get_text(" ")))
        if not slug or not span or span[1] < today.isoformat():
            continue
        lines = [clean(p.get_text(" ")) for p in card.select(".b_instructional-text")]
        if lines and len(lines) > 1 and "singapore" not in lines[-1].lower():
            continue  # listed under Singapore but somewhere else (or online)
        venue = lines[0].split(" | ")[0].strip() if lines else None
        highlight = card.select_one(".b_highlight")
        thumb, poster = image_urls(card)
        items.append(Exhibition(
            source="artrabbit", id=slug, title=clean(title.get_text(" ")), url=f"{BASE}/events/{slug}",
            opens=span[0], closes=span[1], showing=showing(span[0], today), venue=venue or None,
            opening=opening_night(clean(highlight.get_text(" "))) if highlight else None,
            thumb=thumb, poster=poster, tags=[clean(kind.get_text(" "))],
        ))
    return items


def has_page(page: str, n: int) -> bool:
    return bool(re.search(rf"""href=["'][^"']*[?&]page={n}\b""", page))


class ArtRabbit(Source):
    key = "artrabbit"
    name = "ArtRabbit"
    url = BASE + LISTS[0]
    alerts = False

    def fetch(self, http) -> list[Exhibition]:
        today = datetime.now(SGT).date()
        items: dict[str, Exhibition] = {}
        for path in LISTS:
            for n in range(1, MAX_PAGES + 1):
                page = http.get_text(BASE + path + (f"?page={n}" if n > 1 else ""))
                for item in parse_list(page, today):
                    items.setdefault(item.id, item)
                if not has_page(page, n + 1):
                    break
        if not items:
            raise SourceError("no exhibitions on ArtRabbit's Singapore pages (markup changed?)")
        return list(items.values())
