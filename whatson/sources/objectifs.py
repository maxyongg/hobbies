"""Objectifs (Centre for Photography and Film, 155 Middle Road): its occasional film screenings.

WordPress. Screenings are posts tagged "Film Screening" (the monthly "Now Showing" programme,
FreshTake!, the Objectifs Short Film Festival); the rest of the site is exhibitions, workshops
and a shop. Dates are only in the post's text, written many ways: "14/08/2026, 7.30pm to 9pm",
"Thu 22 Oct 2026, 7.30pm – 9pm", "Wed 16 Jul, 7.30pm" (no year), "16/07/2025 – 19/07/2025".
Old posts stay in "Now Showing" without moving to "Past Events", so the dates decide what is
still to come. One item per post (often a programme of short films). Web app only (alerts = False).
"""

from __future__ import annotations

import re
from datetime import date, datetime, timedelta

from ..models import SGT, Item, screening
from . import wordpress as wp
from .base import Source, SourceError
from .html import clean

BASE = "https://objectifs.com.sg"
TAG = "film-screening"
NOW_DAYS = 7
STARTED = timedelta(hours=3)  # a screening that started longer ago than this is over
# Only posts changed lately: screenings are posted a month or two ahead. Keeps each run small
# (post bodies are ~35 KB each; all 21 tagged posts are ~700 KB).
RECENT = timedelta(days=240)
FIELDS = "id,slug,link,date,title,content,yoast_head_json.og_image"
PREFIX = re.compile(r"^.*?\bNow Showing:\s*", re.I)  # "Saturdate x Now Showing: Music in June"

MONTHS = {m: i for i, m in enumerate(
    ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"], 1)}
_MONTH = r"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"
NUMERIC = re.compile(r"\b(\d{1,2})/(\d{1,2})/(\d{4})\b")
WRITTEN = re.compile(rf"\b(\d{{1,2}})\s+{_MONTH}(?:,?\s+(\d{{4}}))?\b", re.I)
_CLOCK = r"(\d{1,2})(?:[.:](\d{2}))?"
# "7.30pm – 9pm", "7.30 to 9PM" (the start takes the end's pm), or one time "5pm".
RANGE = re.compile(rf"{_CLOCK}\s*(?:([ap])\.?m\b)?\s*(?:to|–|-)\s*\d{{1,2}}(?:[.:]\d{{2}})?\s*([ap])\.?m\b", re.I)
TIME = re.compile(rf"{_CLOCK}\s*([ap])\.?m\b", re.I)
ONLINE = re.compile(r"\bzoom\b|\bonline\b", re.I)


def time_after(rest: str) -> tuple[int, int] | None:
    """The start time written right after a date ("…, 7.30pm – 9pm"), before any other date."""
    rest = rest[:40]
    if re.search(r"\d{1,2}/\d|\b\d{1,2}\s+[a-z]{3}", rest, re.I):
        rest = rest[:re.search(r"\d{1,2}/\d|\b\d{1,2}\s+[a-z]{3}", rest, re.I).start()]
    m = RANGE.search(rest)
    hour, minute, meridiem = (int(m[1]), int(m[2] or 0), m[3] or m[4]) if m else (None, None, None)
    if not m:
        t = TIME.search(rest)
        if not t:
            return None
        hour, minute, meridiem = int(t[1]), int(t[2] or 0), t[3]
    hour = hour % 12 + (12 if meridiem.lower() == "p" else 0)
    return (hour, minute) if hour < 24 and minute < 60 else None


def dates_in(text: str, posted: date) -> list[tuple[date, tuple[int, int] | None]]:
    """Every date in the text, each with the time written right after it, if any. Sessions on
    Zoom are left out. A date without a year takes the year of the nearest date that has one
    ("16/07/2025 – 19/07/2025" above "Wed 16 Jul, 7.30pm"), else the year it was posted (or the
    next, if that puts it long before the post)."""
    raw = []  # (day, month, year or None, time)
    for line in text.splitlines():
        if ONLINE.search(line):
            continue
        for m in sorted([*NUMERIC.finditer(line), *WRITTEN.finditer(line)], key=lambda m: m.start()):
            if m.re is NUMERIC:
                day, month, year = int(m[1]), int(m[2]), int(m[3])
            else:
                day, month, year = int(m[1]), MONTHS[m[2].lower()[:3]], int(m[3]) if m[3] else None
            raw.append((day, month, year, time_after(line[m.end():])))
    found = []
    for n, (day, month, year, at) in enumerate(raw):
        if year is None:
            dated = [(abs(k - n), y) for k, (_, _, y, _) in enumerate(raw) if y]
            year = min(dated)[1] if dated else posted.year
        try:
            d = date(year, month, day)
        except ValueError:
            continue
        if not any(y for _, _, y, _ in raw) and d < posted - timedelta(days=60):
            d = d.replace(year=year + 1)
        found.append((d, at))
    return found


def text_of(post: dict) -> str:
    """The post's text, one line per block, without tags."""
    body = (post.get("content") or {}).get("rendered") or ""
    body = re.sub(r"<(br|/p|/div|/h\d|/li|/td|/tr)\b[^>]*>", "\n", body, flags=re.I)
    return "\n".join(clean(line) for line in re.sub(r"<[^>]+>", " ", body).splitlines() if clean(line))


def item_from_post(post: dict, now: datetime) -> Item | None:
    """The post as a film listing, or None if its dates are all past (or it has none)."""
    posted = datetime.fromisoformat(post["date"]).date() if post.get("date") else now.date()
    found = dates_in(text_of(post), posted)
    upcoming = sorted({d for d, _ in found if d >= now.date()})
    if not upcoming:
        return None
    sessions = sorted({datetime.combine(d, datetime.min.time()).replace(hour=t[0], minute=t[1])
                       for d, t in found if t})
    sessions = [s for s in sessions if s >= now - STARTED]
    title = PREFIX.sub("", wp.title(post)) or wp.title(post)
    return Item(
        source="objectifs", id=post["slug"], title=title, url=post["link"], poster=wp.featured_image(post),
        tags=["Film screening"],
        showing="now" if upcoming[0] <= now.date() + timedelta(days=NOW_DAYS) else "soon",
        sessions=[screening(s, post["link"], "Objectifs") for s in sessions],
    )


class Objectifs(Source):
    key = "objectifs"
    name = "Objectifs"
    url = BASE + "/category/now-showing/"
    alerts = False
    may_be_empty = True  # months go by without a screening

    def fetch(self, http) -> list[Item]:
        tags = http.get_json(f"{BASE}/wp-json/wp/v2/tags", params={"slug": TAG, "_fields": "id"})
        if not tags:
            raise SourceError(f'no "{TAG}" tag on objectifs.com.sg')
        now = datetime.now(SGT).replace(tzinfo=None)
        since = (now - RECENT).strftime("%Y-%m-%dT%H:%M:%S")
        posts = http.get_json(f"{BASE}/wp-json/wp/v2/posts", params={
            "tags": tags[0]["id"], "modified_after": since, "per_page": 20, "_fields": FIELDS})
        items = [item_from_post(p, now) for p in posts if p.get("slug") and wp.title(p)]
        return [i for i in items if i]
