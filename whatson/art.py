"""The art beta (v2): exhibitions at Singapore's museums and galleries.

Kept apart from the films so that v1 can be rolled back cleanly (CLAUDE.md, Releases): its own
sources (SOURCES below, not the film registry), its own store (data/art.json, committed) and its
own published file (data/art-live.json), none of which v1's site or app reads. It runs after the
films in `python -m whatson run` and can't fail that run. No pushes during the beta: a source that
breaks ("down") or stops adding shows ("stale") is flagged in art-live.json for the app to show.

Two sources list much the same shows, so art-live.json merges them: one show per exhibition,
with a link to each source that lists it (see same_show). Plan: docs/v2-plan.md.
"""

from __future__ import annotations

import json
import logging
import re
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from pathlib import Path
from typing import ClassVar

from .models import Item, now_sgt
from .store import MUTABLE_FIELDS, Store
from .titles import film_key

log = logging.getLogger(__name__)

NEW_DAYS = 30  # art-live.json keeps shows first seen this many days ago as new
DOWN_AFTER = 2  # failed or empty fetches in a row before a source counts as down
STALE_DAYS = 21  # no new show for this long: the source may have stopped updating (sagg adds ~7-10 a week)
DETAILS_PER_RUN = 25  # exhibition pages read per run (the first run lists ~100 shows; the rest follow)


@dataclass
class Exhibition(Item):
    type: str = "exhibition"
    opens: str | None = None  # YYYY-MM-DD
    closes: str | None = None
    venue: str | None = None  # the place (ArtRabbit); sagg names the organiser instead
    organiser: str | None = None  # sagg's "By"
    address: str | None = None  # sagg's exhibition page
    hours: str | None = None  # sagg's exhibition page, e.g. "11am - 7pm Tuesday to Saturday"
    opening: str | None = None  # opening night, YYYY-MM-DDTHH:MM (ArtRabbit)
    summary: str | None = None  # the start of sagg's description
    thumb: str | None = None  # a small image for cards; `poster` is the large one
    kind: str | None = None  # "museum" | "gallery"
    details: bool = False  # the exhibition page has been read (sources with details() only)

    # What a later listing may change. Page details (address, hours, summary) stay as read.
    MUTABLE: ClassVar[tuple[str, ...]] = MUTABLE_FIELDS + (
        "opens", "closes", "venue", "organiser", "opening", "thumb", "kind")

    def repeat_key(self) -> str:
        """The same show relisted under another id: same title at the same place."""
        return f"{film_key(self.title)}|{film_key(self.venue or self.organiser or '')}"


# --- Dates ---------------------------------------------------------------------------------

MONTHS = {m: i for i, m in enumerate(
    ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"], 1)}
_DAY = r"(\d{1,2})"
_MON = r"([A-Za-z]{3,9})\.?"
RANGE = re.compile(rf"{_DAY}(?:\s+{_MON})?(?:\s+(\d{{4}}))?\s*[-–—]\s*{_DAY}\s+{_MON}\s+(\d{{4}})")
SINGLE = re.compile(rf"{_DAY}\s+{_MON}\s+(\d{{4}})")


def month(name: str | None) -> int | None:
    return MONTHS.get((name or "")[:3].lower())


def date_range(text: str) -> tuple[str, str] | None:
    """"16 Oct 2026 - 31 Jan 2027", "24 Oct - 29 Dec 2026", "1 - 31 Dec 2026", "05 Sep 2026 – 10 Jan 2027"
    or one day "5 Jan 2027" -> ("YYYY-MM-DD", "YYYY-MM-DD"). None if there's no date."""
    try:
        if m := RANGE.search(text):
            d1, m1, y1, d2, m2, y2 = m.groups()
            end = date(int(y2), month(m2), int(d2))
            start_month = month(m1) or end.month
            start = date(int(y1) if y1 else end.year, start_month, int(d1))
            if start > end and not y1:  # "20 Dec - 5 Jan 2027"
                start = start.replace(year=end.year - 1)
            return start.isoformat(), end.isoformat()
        if m := SINGLE.search(text):
            d, mon, y = m.groups()
            day = date(int(y), month(mon), int(d)).isoformat()
            return day, day
    except (TypeError, ValueError):
        pass
    return None


def showing(opens: str, today: date) -> str:
    return "now" if date.fromisoformat(opens) <= today else "soon"


# --- Museums or galleries ------------------------------------------------------------------

# sagg's museums (/venues/?venue_type=Museum, 2026-12-20), plus public institutions it doesn't file
# as museums. The sagg source adds its live list each run; everything else counts as a gallery.
MUSEUMS = {
    "ArtScience Museum at Marina Bay Sands", "Asian Civilisations Museum (ACM)", "Malay Heritage Centre",
    "MOCA@Singapore", "National Gallery Singapore", "National Museum of Singapore",
    "NUS - Lee Kong Chian Natural History Museum", "NUS Baba House", "NUS Museum, NUS Centre For the Arts (CFA)",
    "Peranakan Museum", "Red Dot Design Museum Singapore", "SAM at 8Q", "Singapore Art Museum (SAM)",
    "Singapore Musical Box Museum", "Singapore Philatelic Museum", "Sun Yat Sen Nanyang Memorial Hall",
    "The Luxe Art Museum", "The Parkview Museum Singapore", "The Private Museum Singapore",
    # Not filed as museums on sagg:
    "Esplanade", "Indian Heritage Centre", "Singapore Chinese Cultural Centre", "National Heritage Board (NHB)",
    "National Library Singapore",
}
_LITTLE = {"the", "at", "of", "and", "for", "singapore", "sg"}


def words(name: str) -> set[str]:
    return set(film_key(name.replace("(", " ").replace(")", " ")).split())


def is_museum(place: str | None, museums: set[str]) -> bool:
    """A museum's name inside the place's ("Esplanade" in "Esplanade - Theatres on the Bay"), or the
    place's inside a museum's ("NUS Museum" in "NUS Museum, NUS Centre For the Arts (CFA)") when it
    says more than "Singapore" ("New Art Museum Singapore" is not "Singapore Art Museum (SAM)") and
    has the museum's first word ("Marina Bay Sands" is not "ArtScience Museum at Marina Bay Sands")."""
    if not place:
        return False
    own = words(place)
    for name in museums:
        theirs = words(name)
        if theirs and theirs <= own:
            return True
        first = next((w for w in film_key(name).split() if w not in _LITTLE), None)
        if len(own - _LITTLE) >= 2 and own <= theirs and first in own:
            return True
    return False


# --- The run -------------------------------------------------------------------------------

def run(sources, store: Store, http, now: str | None = None, dry_run: bool = False,
        live_path: Path | None = None, details_per_run: int = DETAILS_PER_RUN,
        venues_path: Path | None = None) -> dict:
    """Fetch each art source, record what's new (quietly: no alerts), read new shows' pages, flag
    sources that are down or stale, look shows up on their venues' sites (venues.py), then save
    data/art.json and data/art-venues.json and write art-live.json."""
    now = now or now_sgt()
    status = {"checked": now, "sources": {}}
    museums = set(MUSEUMS)
    fetched = {}
    for src in sources:
        try:
            items = src.fetch(http)
            items = list({i.key: i for i in items}.values())
            error = None if items else "returned 0 shows"
        except Exception as e:  # noqa: BLE001 - one broken source must not stop the other
            log.warning("art: %s failed: %s: %s", src.key, type(e).__name__, e)
            items, error = [], f"{type(e).__name__}: {e}"
        museums |= set(getattr(src, "museums", None) or ())
        fetched[src.key] = (src, items, error)

    for key, (src, items, error) in fetched.items():
        health = store.health(key)
        if error:
            health["consecutive_failures"] += 1
            health["last_error"] = error
            log.warning("art: %s: %s (failure %d)", key, error, health["consecutive_failures"])
        else:
            health["consecutive_failures"], health["last_error"] = 0, None
            for i in items:
                i.kind = "museum" if is_museum(i.venue, museums) or is_museum(i.organiser, museums) else "gallery"
            seed = not store.has_source(key)
            new = store.merge(key, items, now, alert="seed" if seed else "quiet")
            if new:
                health["last_new"] = now
            log.info("art: %s: %d listed (%d now, %d soon, %d museums), %d new%s", key, len(items),
                     sum(i.showing == "now" for i in items), sum(i.showing == "soon" for i in items),
                     sum(i.kind == "museum" for i in items), len(new), " (seeded)" if seed else "")
            for i in new:
                if not seed:
                    log.info("  + %s | %s | %s to %s | %s", i.id, i.title, i.opens, i.closes, i.venue or i.organiser)
            if hasattr(src, "details"):
                read_details(src, store, http, details_per_run)
        status["sources"][key] = source_status(src, health, len(items), error, now)

    found = {}
    if venues_path:
        from . import venues
        data = venues.load(venues_path)
        # sagg's own page may still describe these: read it first.
        readers = {src.key for src in sources if hasattr(src, "details")}
        wait = {f"{i.source}:{i.id}" for i in store.items.values() if i.source in readers and i.listed and not i.details}
        try:
            venues.update(shows(store, now), http, data, now, wait=wait)
        except Exception:  # noqa: BLE001 - the listings don't depend on it
            log.exception("art: venues: the lookups failed (the listings are not affected)")
        found = venues.found(data)
        if not dry_run:
            venues.save(venues_path, data)

    if not dry_run:
        store.save()
        if live_path:
            write(live_path, store, status, now, found)
    return status


def read_details(src, store: Store, http, limit: int) -> None:
    """Read the pages of listed shows not read yet (new ones first: the newest ids are last seen)."""
    todo = [i for i in store.items.values() if i.source == src.key and i.listed and not i.details]
    todo.sort(key=lambda i: i.first_seen or "", reverse=True)
    for i in todo[:limit]:
        try:
            src.details(http, i)
        except Exception as e:  # noqa: BLE001 - tried again next run
            log.info("art: %s page %s: %s: %s", src.key, i.url, type(e).__name__, e)
            continue
        i.details = True
    if len(todo) > limit:
        log.info("art: %s: %d exhibition pages left for later runs", src.key, len(todo) - limit)


def source_status(src, health: dict, count: int, error: str | None, now: str) -> dict:
    last_new = health.get("last_new")
    stale = bool(last_new) and datetime.fromisoformat(now) - datetime.fromisoformat(last_new) > timedelta(days=STALE_DAYS)
    return {"name": src.name, "url": src.url, "ok": not error, "count": count, "error": error,
            "down": health["consecutive_failures"] >= DOWN_AFTER, "stale": stale, "last_new": last_new}


def run_safely(http, data_dir: Path, dry_run: bool = False, sources=None) -> dict | None:
    """The art pass for `python -m whatson run`: whatever goes wrong here leaves the films alone."""
    try:
        store = Store(data_dir / "art.json", Exhibition)
        return run(sources if sources is not None else SOURCES, store, http, dry_run=dry_run,
                   live_path=data_dir / "art-live.json", venues_path=data_dir / "art-venues.json")
    except Exception:  # noqa: BLE001
        log.exception("art: the art check failed (the films are not affected)")
        return None


# --- art-live.json: one show per exhibition, merged across sources -------------------------

_GENERIC = {"solo", "group", "exhibition", "show", "art", "new", "works", "a", "an", "in", "by"}


def lead(title: str) -> str:
    """A title's first part: "Singular Season : A Feature of New Works by …" → "singular season"."""
    return film_key(re.split(r"\s+(?:by|[-–—])\s+|\s*:\s*", title, maxsplit=1, flags=re.I)[0])


def same_place(a: Exhibition, b: Exhibition) -> bool:
    """One place's name inside the other's ("National Gallery Singapore" in itself)."""
    pa, pb = (words(i.venue or i.organiser or "") - _LITTLE for i in (a, b))
    return bool(pa and pb) and (pa <= pb or pb <= pa)


def days_apart(a: str | None, b: str | None) -> int:
    return abs((date.fromisoformat(a) - date.fromisoformat(b)).days) if a and b else 9999


def same_show(a: Exhibition, b: Exhibition) -> bool:
    """Two sources' listings of one exhibition. Any of:
    - closing within a day of each other, and one title inside the other ("Love Can Happen
      Anywhere" in "Ai and Aiko: Love Can Happen Anywhere");
    - opening and closing within a day, and the titles' first parts the same ("Singular Season :
      A Feature of New Works by Loi Cai Xiang" and "Singular Season by Loi Cai Xiang");
    - the same longer title at the same place, whatever the dates: the sites disagree on long-running
      shows (sagg files "Listening to Architecture" at the National Gallery as 2017–2026, ArtRabbit
      as 2025–2030). Same title at another place is another show ("Present Tense", SAM and Esplanade).
    """
    if a.source == b.source or not (a.closes and b.closes):
        return False
    ta, tb = sorted((film_key(a.title), film_key(b.title)), key=len)
    if len(ta) >= 12 and ta == tb and same_place(a, b):
        return True
    if days_apart(a.closes, b.closes) > 1:
        return False
    if ta == tb or (len(ta) >= 8 and f" {ta} " in f" {tb} "):
        return True
    la, lb = lead(a.title), lead(b.title)
    return (la == lb and bool(set(la.split()) - _GENERIC - _LITTLE) and len(la) >= 8
            and days_apart(a.opens, b.opens) <= 1)


ORDER = ["sagg", "artrabbit"]  # whose title, organiser and description a merged show takes first
# Sources whose pictures can't be shown outside their own site: img.artrabbit.com answers 403 to the
# app (hotlink protection, seen 2026-12-20). Its shows stored before then still have the addresses.
NO_PICTURES = {"artrabbit"}


def shows(store: Store, now: str, found: dict[str, dict] | None = None) -> list[dict]:
    """Shows that are open or opening, plus recent new ones, merged across sources; with a picture
    and description from the venue's own site where sagg has none (`found`: venues.found)."""
    today = datetime.fromisoformat(now).date()
    cutoff = datetime.fromisoformat(now) - timedelta(days=NEW_DAYS)

    def recent(i):
        return i.alert == "quiet" and i.first_seen and datetime.fromisoformat(i.first_seen) >= cutoff

    items = [i for i in store.items.values()
             if (i.listed or recent(i)) and i.closes and date.fromisoformat(i.closes) >= today]
    groups: list[list[Exhibition]] = []
    for i in sorted(items, key=lambda i: (i.first_seen or "", ORDER.index(i.source) if i.source in ORDER else 9, i.id)):
        for g in groups:
            if any(same_show(i, j) for j in g) and i.source not in {j.source for j in g}:
                g.append(i)
                break
        else:
            groups.append([i])
    return sorted((show(g, today, cutoff, found or {}) for g in groups), key=lambda s: (s["closes"], s["title"].lower()))


def show(group: list[Exhibition], today: date, cutoff: datetime, found: dict[str, dict] | None = None) -> dict:
    first = group[0]  # first seen: its key stays the show's id while that listing lasts
    ranked = sorted(group, key=lambda i: ORDER.index(i.source) if i.source in ORDER else 9)

    def pick(field):
        return next((getattr(i, field) for i in ranked if getattr(i, field)), None)

    opens = min(i.opens for i in group if i.opens) if any(i.opens for i in group) else first.closes
    d = {
        "id": f"{first.source}:{first.id}",
        "keys": [f"{i.source}:{i.id}" for i in ranked],
        "title": ranked[0].title,
        "opens": opens,
        "closes": max(i.closes for i in group),
        "showing": showing(opens, today),
        "venue": pick("venue"),
        "organiser": pick("organiser"),
        "address": pick("address"),
        "hours": pick("hours"),
        "opening": pick("opening"),
        "kind": "museum" if any(i.kind == "museum" for i in group) else "gallery",
        "image": next((i.poster for i in ranked if i.poster and i.source not in NO_PICTURES), None),
        "thumb": next((i.thumb for i in ranked if i.thumb and i.source not in NO_PICTURES), None),
        "summary": pick("summary"),
        "first_seen": first.first_seen,
        "new": first.alert == "quiet" and bool(first.first_seen) and datetime.fromisoformat(first.first_seen) >= cutoff,
        "links": [{"source": i.source, "url": i.url} for i in ranked],
    }
    if hit := next((found[k] for k in d["keys"] if k in found), None) if found else None:
        if hit.get("image") and not d["image"]:
            d["image"], d["thumb"] = hit["image"], d["thumb"] or hit["image"]
        if hit.get("summary") and not d["summary"]:
            d["summary"], d["summary_from"] = hit["summary"], hit["name"]
        d["links"].append({"source": "venue", "url": hit["url"], "name": hit["name"]})
    return {k: v for k, v in d.items() if v not in (None, "")}


def build(store: Store, status: dict, now: str, found: dict[str, dict] | None = None) -> dict:
    return {"checked": now, "new_days": NEW_DAYS, "sources": status.get("sources", {}),
            "shows": shows(store, now, found)}


def write(path: Path, store: Store, status: dict, now: str, found: dict[str, dict] | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(build(store, status, now, found), ensure_ascii=False, separators=(",", ":")) + "\n",
                    encoding="utf-8")


def _sources():
    from .sources.artrabbit import ArtRabbit
    from .sources.sagg import Sagg
    return [Sagg(), ArtRabbit()]


SOURCES = _sources()  # last: the source modules import Exhibition and date_range from here
