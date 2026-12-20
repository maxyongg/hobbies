"""sagg.info (Singapore Art & Gallery Guide): exhibitions at Singapore's museums and galleries. Art beta.

WordPress, but its `event` posts have no REST route, so we read two listing pages (one request each,
no paging): current exhibitions and upcoming ones. Each card (div.st-category-wrapper) has the title
link /event/<slug>/, a 300x212 thumbnail and one line "16 Jan - 27 Feb 2027, Richard Koh Fine Art"
(dates, then the organiser: sagg's "By", not always the place). An exhibition's own page (read once,
for new shows) adds the address ("Venue:"), opening hours ("When:", after the dates) and a
description. /venues/?venue_type=Museum lists the venues sagg files as museums; their names match
the organisers. Online-only shows ("... - Online Exhibition") are left out. Not an alert source.
"""

from __future__ import annotations

import re
from datetime import datetime
from urllib.parse import urljoin

from bs4 import BeautifulSoup

from ..art import Exhibition, date_range, showing
from ..models import SGT
from .base import Source, SourceError
from .html import clean

BASE = "https://sagg.info"
LISTS = ["/events/?event_type=exhibition", "/events/?event_range=upcoming"]
MUSEUM_LIST = "/venues/?venue_type=Museum"
SIZE = re.compile(r"-\d+x\d+(\.\w+)$")  # WordPress thumbnail suffix: photo-300x212.jpg -> photo.jpg
ONLINE = re.compile(r"\bonline (exhibition|show)\b", re.I)
SUMMARY = 500  # characters of the description kept (to the end of a sentence)


def parse_list(page: str, today) -> list[Exhibition]:
    soup = BeautifulSoup(page, "lxml")
    items = []
    for card in soup.select("div.st-category-wrapper"):
        link = card.select_one("h2.post-title a[href], .post-title a[href]")
        line = card.select_one(".post-excerpt")
        if not link or not line:
            continue
        url = urljoin(BASE, link["href"])
        slug = re.search(r"/event/([^/?#]+)", url)
        title = clean(link.get_text(" "))
        if not slug or not title or ONLINE.search(title):
            continue
        text = clean(line.get_text(" "))
        dates = date_range(text)
        if not dates or dates[1] < today.isoformat():
            continue
        # "16 Jan - 27 Feb 2027, Richard Koh Fine Art": dates never hold a comma; organisers may.
        organiser = text.split(",", 1)[1].strip() if "," in text else None
        if organiser and organiser.lower() in ("n/a", "na", "-") or (organiser and ONLINE.search(organiser)):
            organiser = None
        img = card.select_one("img[src]")
        thumb = urljoin(BASE, img["src"]) if img else None
        items.append(Exhibition(
            source="sagg", id=slug[1], title=title, url=url, opens=dates[0], closes=dates[1],
            showing=showing(dates[0], today), organiser=organiser, thumb=thumb,
            poster=SIZE.sub(r"\1", thumb) if thumb else None, tags=["Exhibition"],
        ))
    return items


def museum_names(page: str) -> set[str]:
    soup = BeautifulSoup(page, "lxml")
    return {clean(a.get_text(" ")) for a in soup.select("strong a[href*='/venue/']") if clean(a.get_text(" "))}


def parse_details(page: str) -> dict:
    """From an exhibition's page: address, hours and a short description."""
    soup = BeautifulSoup(page, "lxml")
    body = soup.select_one("div.page-content") or soup
    found, text = {}, []
    for p in body.find_all("p"):
        if "event-img-caption" in (p.get("class") or []):
            continue
        label = p.find("strong")
        name = clean(label.get_text(" ")).rstrip(":").lower() if label else ""
        if name in ("venue", "when", "by"):
            label.extract()
            found[name] = clean(p.get_text(" ")).strip(" ,")
        elif not found:  # the description comes before Venue / When / By
            if t := clean(p.get_text(" ")):
                text.append(t)
    d = {}
    if found.get("venue"):
        d["address"] = found["venue"]
    if when := found.get("when"):
        # "16 Jan - 27 Feb 2027, 11am - 7pm Tuesday to Saturday"
        if "," in when and (hours := when.split(",", 1)[1].strip(" ,")):
            d["hours"] = hours
    if text:
        d["summary"] = shorten(" ".join(text))
    return d


def shorten(text: str, limit: int = SUMMARY) -> str:
    if len(text) <= limit:
        return text
    cut = text[:limit]
    end = max(cut.rfind(". "), cut.rfind("! "), cut.rfind("? "))
    return cut[:end + 1] if end > limit // 3 else cut.rsplit(" ", 1)[0] + "…"


class Sagg(Source):
    key = "sagg"
    name = "sagg.info"
    url = BASE + LISTS[0]
    alerts = False

    def __init__(self):
        self.museums: set[str] = set()

    def fetch(self, http) -> list[Exhibition]:
        today = datetime.now(SGT).date()
        items: dict[str, Exhibition] = {}
        for path in LISTS:
            for item in parse_list(http.get_text(BASE + path), today):
                items.setdefault(item.id, item)
        if not items:
            raise SourceError("no exhibitions on sagg.info's listing pages (markup changed?)")
        try:
            self.museums = museum_names(http.get_text(BASE + MUSEUM_LIST))
        except Exception:  # noqa: BLE001 - art.MUSEUMS covers it
            self.museums = set()
        return list(items.values())

    def details(self, http, item: Exhibition) -> None:
        for field, value in parse_details(http.get_text(item.url)).items():
            setattr(item, field, value)
