"""Seen-store: every item ever seen, plus per-source health, in one JSON file.

The file is committed by the scheduled workflow and published as the web app's data,
so it holds nothing that changes on every run (run timestamps go to status.json).
"""

from __future__ import annotations

import json
from datetime import datetime, timedelta
from pathlib import Path

from .models import Item
from .titles import film_key

MUTABLE_FIELDS = ("title", "url", "poster", "release_date", "tags", "type", "showing")
# A film the same cinema listed within this many days (or still lists) is a repeat, not news:
# Shaw relists films under new ids and adds formats/languages ("Dune (Re-issue)" was pushed
# three times in Nov-Dec 2026; "V [CANTO]" next to "V [M]").
REPEAT_DAYS = 120


class Store:
    """`item_class`: what the file holds (Item for films; art.Exhibition for data/art.json). A class can
    widen what a listing may update (`MUTABLE`) and say when two listings are one (`repeat_key()`)."""

    def __init__(self, path: Path, item_class: type[Item] = Item):
        self.path = Path(path)
        self.item_class = item_class
        self.mutable = getattr(item_class, "MUTABLE", MUTABLE_FIELDS)
        self.items: dict[tuple[str, str], Item] = {}
        self.sources: dict[str, dict] = {}
        if self.path.exists():
            data = json.loads(self.path.read_text(encoding="utf-8"))
            self.sources = data.get("sources", {})
            for d in data.get("items", []):
                item = item_class.from_dict(d)
                self.items[item.key] = item

    def has_source(self, source: str) -> bool:
        return any(k[0] == source for k in self.items)

    def merge(self, source: str, fetched: list[Item], now: str, alert: str = "pending") -> list[Item]:
        """Record a successful fetch; new items get `alert`. Returns the items not seen before.

        A new item that is a film this cinema already lists, or listed lately, gets "repeat"
        instead of "pending": no push, and not shown as new.
        """
        new = []
        fetched_keys = set()
        known = self.recent_films(source, now)
        for item in fetched:
            fetched_keys.add(item.key)
            old = self.items.get(item.key)
            if old is None:
                item.first_seen = now
                item.listed = True
                key = self.repeat_key(item)
                item.alert = "repeat" if alert == "pending" and key in known else alert
                known.add(key)
                item.sale_alert = "skip" if item.on_sale else None
                self.items[item.key] = item
                new.append(item)
            else:
                was_soon = old.showing == "soon"
                for f in self.mutable:
                    value = getattr(item, f)
                    if value:
                        setattr(old, f, value)
                old.listed = True
                self.update_sale(old, item.on_sale, was_soon, alert)
        for key, item in self.items.items():
            if key[0] == source and key not in fetched_keys:
                item.listed = False
        return new

    def recent_films(self, source: str, now: str) -> set[str]:
        """Film keys of the source's items that are listed or were first seen in the last REPEAT_DAYS."""
        since = datetime.fromisoformat(now) - timedelta(days=REPEAT_DAYS)
        return {self.repeat_key(i) for k, i in self.items.items()
                if k[0] == source and (i.listed or (i.first_seen and datetime.fromisoformat(i.first_seen) >= since))}

    @staticmethod
    def repeat_key(item: Item) -> str:
        own = getattr(item, "repeat_key", None)
        return own() if own else film_key(item.title)

    @staticmethod
    def update_sale(old: Item, on_sale: bool | None, was_soon: bool, alert: str) -> None:
        """Mark a coming-soon film for a "tickets on sale" alert the first time its tickets go on sale.

        Only a change we saw counts: not on sale (False) on the last run, on sale now. Unknown before
        (None, e.g. the first run after this was added) is recorded without an alert.
        """
        if on_sale is None:
            return
        if on_sale and not old.on_sale and old.sale_alert is None:
            old.sale_alert = "pending" if old.on_sale is False and was_soon and alert == "pending" else "skip"
        old.on_sale = on_sale

    def pending(self) -> list[Item]:
        return [i for i in self.items.values() if i.alert == "pending"]

    def pending_sales(self) -> list[Item]:
        return [i for i in self.items.values() if i.sale_alert == "pending"]

    def health(self, source: str) -> dict:
        return self.sources.setdefault(source, {"consecutive_failures": 0, "last_error": None})

    def to_dict(self) -> dict:
        items = sorted(self.items.values(), key=lambda i: (i.source, i.id))
        items.sort(key=lambda i: i.first_seen or "", reverse=True)
        return {
            "sources": dict(sorted(self.sources.items())),
            "items": [i.to_dict() for i in items],
        }

    def save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        text = json.dumps(self.to_dict(), ensure_ascii=False, indent=1) + "\n"
        self.path.write_text(text, encoding="utf-8")
