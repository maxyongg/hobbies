"""data/live.json: what the web app and the widget need, in one small file.

items.json keeps every film ever seen, so it only grows (60% of it was no longer listed by
Dec 2026). live.json holds the films listed now, plus new listings from the last NEW_DAYS
days for the New tab, with their ratings. Written on every run; published, not committed.
"""

from __future__ import annotations

import json
from datetime import datetime, timedelta
from pathlib import Path

NEW_DAYS = 30


def build(store, ratings: dict | None, now: str) -> dict:
    cutoff = datetime.fromisoformat(now) - timedelta(days=NEW_DAYS)
    items = [i for i in store.items.values()
             if i.listed or (i.alert not in ("seed", "repeat") and i.first_seen and datetime.fromisoformat(i.first_seen) >= cutoff)]
    items.sort(key=lambda i: (i.source, i.id))
    by_item, films = {}, {}
    for i in items:
        film_id = (ratings or {}).get("items", {}).get(f"{i.source}:{i.id}")
        film = film_id and (ratings or {}).get("films", {}).get(film_id)
        if film:
            by_item[f"{i.source}:{i.id}"] = film_id
            films[film_id] = film
    return {"new_days": NEW_DAYS, "items": [i.to_dict() for i in items],
            "ratings": {"items": by_item, "films": films}}


def write(path: Path, store, ratings_path: Path, now: str) -> None:
    try:
        ratings = json.loads(ratings_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        ratings = None
    data = build(store, ratings, now)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
