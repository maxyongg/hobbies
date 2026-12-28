"""CLI.

    python -m whatson run [--dry-run] [--source KEY ...]   films, then the art beta (whatson/art.py)
    python -m whatson wake [--hello]   silent push to the iPhone app, once the site is published
                                       (--hello: also a visible test, to phones with Problems on)
    python -m whatson sources
"""

from __future__ import annotations

import argparse
import logging
import sys
from pathlib import Path

from . import art, live, notify, ratings, runner
from .http import Http
from .sources import SOURCES
from .store import Store

ROOT = Path(__file__).resolve().parent.parent


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="whatson")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run", help="fetch all sources, record new items, alert")
    r.add_argument("--dry-run", action="store_true", help="fetch and report; write nothing, alert nobody")
    r.add_argument("--source", action="append", choices=[s.key for s in SOURCES + art.SOURCES],
                   help="limit to these sources (film or art)")
    r.add_argument("--data", type=Path, default=ROOT / "data" / "items.json")
    r.add_argument("--status", type=Path, default=ROOT / "data" / "status.json")
    w = sub.add_parser("wake", help="silent push so the iPhone app checks the new listings (after deploy)")
    w.add_argument("--hello", action="store_true", help="also a visible test notification")
    sub.add_parser("sources", help="list sources")
    args = ap.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")

    if args.cmd == "sources":
        for s in SOURCES + art.SOURCES:
            print(f"{s.key:10} {s.name:22} {s.url}")
        return 0

    http = Http()
    notifier = notify.from_env(http)
    if args.cmd == "wake":
        # Never fails the workflow: the app also checks whenever it's opened.
        try:
            notifier.wake()
            if args.hello:
                notifier.hello()
        except Exception as e:  # noqa: BLE001
            logging.warning("wake push failed: %s", e)
        return 0

    sources = [s for s in SOURCES if not args.source or s.key in args.source]
    arts = [s for s in art.SOURCES if not args.source or s.key in args.source]
    code = run_films(args, sources, notifier, http) if sources else 0
    if arts:
        # The art beta: its own files, no alerts, and nothing it does can fail the run.
        art.run_safely(http, args.data.parent, dry_run=args.dry_run, sources=arts)
    return code


def run_films(args, sources, notifier, http) -> int:
    if not notifier.configured:
        logging.warning("NTFY_TOPIC and FCM_SERVICE_ACCOUNT not set: new items are logged, not pushed")
    store = Store(args.data)
    # Ratings run before alerts, so a new film's push can give its runtime.
    status = runner.run(sources, store, notifier, http, status_path=args.status, dry_run=args.dry_run,
                        showtimes_path=args.data.with_name("showtimes.json"),
                        lido_path=args.data.with_name("lido.json"),
                        enrich=lambda s: ratings.update(s, http, args.data.with_name("ratings.json"),
                                                        dry_run=args.dry_run))
    if not args.dry_run:
        live.write(args.data.with_name("live.json"), store, args.data.with_name("ratings.json"), status["checked"])
    # Non-zero only if every source failed, so one flaky site doesn't fail the workflow.
    return 0 if any(s["ok"] for s in status["sources"].values()) else 1


if __name__ == "__main__":
    sys.exit(main())
