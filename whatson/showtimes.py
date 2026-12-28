"""Upcoming screenings for the web app, from the sources that list them.

Written to data/showtimes.json on every run (published, not committed: screenings pass
every day, and items.json should only change when listings do):

    updated: when this run finished
    items:   "<source>:<id>" -> [{start: "2026-10-30T16:10" (Singapore time), url, venue?, note?}]

A source that fails a run has no times until its next good run; its cards still link out.

Lido's times go to a file of their own, data/lido.json (published, not committed), which only the
iPhone app's film page reads: a film can show a dozen times a day there, too many for the web app's
cards, "next screening" or Want to See notifications. The same shape, but keyed by film
(titles.film_key), with `night` on shows after midnight (the day they're listed under) and `title`
when it names a version. A run that can't read them writes no file, and the app keeps its last copy.
"""

from __future__ import annotations

import json
from pathlib import Path

from .models import Item, now_sgt


def collect(items: list[Item], now: str) -> dict[str, list[dict]]:
    """Future screenings per item, earliest first, without duplicates."""
    return upcoming({f"{i.source}:{i.id}": i.sessions for i in items}, now)


def upcoming(by_key: dict[str, list[dict]], now: str) -> dict[str, list[dict]]:
    out = {}
    for key, sessions in by_key.items():
        # Two halls can start a film at the same minute: `venue` keeps both.
        unique = {(s["start"], s["url"], s.get("venue", "")): s for s in sessions if s["start"] >= now[:16]}
        if unique:
            out[key] = [unique[k] for k in sorted(unique)]
    return out


def write(path: Path, by_item: dict[str, list[dict]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = {"updated": now_sgt(), "items": dict(sorted(by_item.items()))}
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
