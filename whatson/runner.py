"""The core loop: fetch each source -> diff against the store -> alert -> save."""

from __future__ import annotations

import json
import logging
import os
from datetime import datetime
from pathlib import Path

from . import showtimes as times
from .http import Blocked, unreachable
from .models import Item, now_sgt
from .notify import Notifier, Sale
from .sources import Source, SourceError

log = logging.getLogger(__name__)

# Consecutive failed/empty fetches before a warning push. A few sites refuse the Amazon machines that
# GitHub runs some checks on (Dec 2026: AFA and Objectifs, 6 of 6 such runs), so a bot check or no
# answer only counts after about two days of runs; the app and site show it under the cinema meanwhile.
BROKEN_AFTER = 2
WARN_AFTER = {"blocked": 6, "unreachable": 6}

# What a failed check says in data/status.json (the app and site show it under the cinema) and in
# the warning push. A bot check or a site that doesn't answer isn't a broken scraper: say which.
SAYS = {
    "blocked": "the site showed a bot check (captcha) instead of its listings",
    "unreachable": "the site didn't answer",
}
WARNINGS = {
    "blocked": ("cinema: the {name} site is blocking the check",
                "It showed a bot check (captcha) instead of its listings on {n} runs in a row. "
                "Its last listings stay up meanwhile."),
    "unreachable": ("cinema: the {name} site isn't answering",
                    "No answer on {n} runs in a row. Its last listings stay up meanwhile."),
    "broken": ("cinema: {name} scraper may be broken", "{error}. No good check on {n} runs in a row."),
}


def site_url() -> str:
    if url := os.environ.get("SITE_URL"):
        return url
    owner, _, repo = os.environ.get("GITHUB_REPOSITORY", "maxyongg/hobbies").partition("/")
    return f"https://{owner}.github.io/{repo}/"


def run_url() -> str | None:
    env = os.environ
    if "GITHUB_RUN_ID" in env:
        return f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{env['GITHUB_RUN_ID']}"
    return None


def run(sources: list[Source], store, notifier: Notifier, http, status_path: Path | None = None,
        dry_run: bool = False, showtimes_path: Path | None = None, enrich=None,
        lido_path: Path | None = None) -> dict:
    """`enrich(store)` runs after every source is merged and before alerts (ratings: runtimes)."""
    now = now_sgt()
    status = {"checked": now, "sources": {}}
    showtimes: dict[str, list[dict]] = {}
    names = {s.key: s.name for s in sources}

    for src in sources:
        health = store.health(src.key)
        kind = "broken"
        try:
            items = dedupe(src.fetch(http))
            error = None if items or getattr(src, "may_be_empty", False) else "returned 0 items"
        except Exception as e:  # noqa: BLE001 - one broken source must not stop the others
            kind = failure_kind(e)
            detail = str(e) if isinstance(e, SourceError) else f"{type(e).__name__}: {e}"
            if kind == "broken" and not isinstance(e, SourceError):
                log.exception("%s failed", src.key)
            elif kind != "broken":
                log.warning("%s: %s", src.key, detail)
            items, error = [], SAYS.get(kind, detail)
        status["sources"][src.key] = {"name": src.name, "url": src.url, "alerts": src.alerts,
                                      "ok": not error, "count": len(items), "error": error}
        if found := times.collect(items, now):
            showtimes.update(found)
            sessions = [s for ss in found.values() for s in ss]
            log.info("%s: %d upcoming screenings for %d films, %s to %s", src.key, len(sessions), len(found),
                     min(s["start"] for s in sessions), max(s["start"] for s in sessions))

        if error:
            health["consecutive_failures"] += 1
            health["last_error"] = error
            log.warning("%s: %s (failure %d)", src.key, error, health["consecutive_failures"])
            failures = health["consecutive_failures"]
            if failures >= WARN_AFTER.get(kind, BROKEN_AFTER) and not health.get("warned") and not dry_run:
                title, message = WARNINGS[kind]
                notifier.problem(title.format(name=src.name), message.format(error=error, n=failures), run_url())
                health["warned"] = True  # once per streak
            continue

        if health["consecutive_failures"]:
            log.info("%s recovered after %d failures", src.key, health["consecutive_failures"])
        health["consecutive_failures"] = 0
        health["last_error"] = None
        health.pop("warned", None)

        # The first good run records what's listed without alerting. A source that listed nothing
        # then (may_be_empty) has started all the same: its first listing later is news.
        seed = not store.has_source(src.key) and not health.get("started")
        if seed and not items:
            health["started"] = True
        new = store.merge(src.key, items, now, alert="seed" if seed else "pending" if src.alerts else "quiet")
        if seed:
            log.info("%s: seeded %d items (no alerts on first run)", src.key, len(new))
        else:
            showing = {s: sum(1 for i in items if (i.showing or "now") == s) for s in ("now", "soon")}
            posters = sum(1 for i in items if i.poster)
            on_sale = sum(1 for i in items if i.showing == "soon" and i.on_sale)
            log.info("%s: %d listed (%d now, %d soon of which %d on sale, %d with posters), %d new",
                     src.key, len(items), showing["now"], showing["soon"], on_sale, posters, len(new))
        for i in new:
            log.info("  + %s | %s | %s%s", i.id, i.title, i.url, " (repeat: no alert)" if i.alert == "repeat" else "")

    if enrich:
        enrich(store)
    if not dry_run:
        send_pending(store, notifier, names)
        send_sales(store, notifier, names, showtimes)
        store.save()
        if status_path:
            status_path.parent.mkdir(parents=True, exist_ok=True)
            status_path.write_text(json.dumps(status, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        if showtimes_path:
            times.write(showtimes_path, showtimes)
        if lido_path and (lido := next((s.lido for s in sources if getattr(s, "lido", None)), None)):
            times.write(lido_path, times.upcoming(lido, now))
    return status


def send_pending(store, notifier: Notifier, names: dict[str, str]) -> None:
    """Alert on every pending item. Items stay pending if the send fails, so the next run retries."""
    by_source: dict[str, list[Item]] = {}
    for item in store.pending():
        by_source.setdefault(item.source, []).append(item)
    for source, items in by_source.items():
        try:
            notifier.new_items(names.get(source, source), items, site_url())
        except Exception:  # noqa: BLE001
            log.exception("alerting for %s failed; will retry next run", source)
            continue
        for i in items:
            i.alert = "sent"


def send_sales(store, notifier: Notifier, names: dict[str, str], showtimes: dict[str, list[dict]]) -> None:
    """One push per run for coming-soon films whose tickets went on sale; retried if the send fails."""
    items = sorted(store.pending_sales(), key=lambda i: (i.title.lower(), i.source))
    if not items:
        return
    sales = [Sale(i, names.get(i.source, i.source), when(i, showtimes.get(f"{i.source}:{i.id}"))) for i in items]
    for s in sales:
        log.info("tickets on sale: %s | %s | %s", s.cinema, s.item.title, s.when)
    try:
        notifier.on_sale(sales, site_url())
    except Exception:  # noqa: BLE001
        log.exception("tickets-on-sale alert failed; will retry next run")
        return
    for i in items:
        i.sale_alert = "sent"


def when(item: Item, sessions: list[dict] | None) -> str:
    """"First screening Sat 6 Dec, 7:30 pm" / "Opens Thu 4 Dec" / "Now showing", when known."""
    if item.showing == "now":
        return "Now showing"
    if sessions:
        d = datetime.strptime(sessions[0]["start"], "%Y-%m-%dT%H:%M")
        return f"First screening {d:%a} {d.day} {d:%b}, {d.hour % 12 or 12}:{d:%M} {'am' if d.hour < 12 else 'pm'}"
    if item.release_date:
        try:
            d = datetime.strptime(item.release_date[:10], "%Y-%m-%d")
        except ValueError:
            return ""
        return f"Opens {d:%a} {d.day} {d:%b}"
    return ""


def failure_kind(e: Exception) -> str:
    """"blocked" (a bot check), "unreachable" (no answer) or "broken" (anything else)."""
    if isinstance(e, Blocked):
        return "blocked"
    if unreachable(e):
        return "unreachable"
    return getattr(e, "kind", "broken") if isinstance(e, SourceError) else "broken"


def dedupe(items: list[Item]) -> list[Item]:
    seen = {}
    for i in items:
        seen.setdefault(i.key, i)
    return list(seen.values())
