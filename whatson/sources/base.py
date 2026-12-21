from __future__ import annotations

import logging

from ..http import Blocked, unreachable
from ..models import Item

log = logging.getLogger(__name__)


class SourceError(Exception):
    def __init__(self, message: str, kind: str = "broken"):
        super().__init__(message)
        self.kind = kind  # "broken", "blocked" (a bot check) or "unreachable" (no answer); see runner.WARNINGS


class Source:
    key: str  # short, stable; used in item keys and data files
    name: str  # shown in alerts and the web app
    url: str  # human-facing listing page
    alerts: bool = True  # False: new items are shown in the web app but never pushed
    # True: nothing listed is normal (a venue with occasional screenings), not a sign of a broken scraper.
    may_be_empty: bool = False

    def fetch(self, http) -> list[Item]:
        """Return everything currently listed. Raise or return [] on failure."""
        raise NotImplementedError

    def first_working(self, http, *strategies) -> list[Item]:
        """Try strategies in order (cheapest first); return the first non-empty result."""
        errors, kinds = [], set()
        for strategy in strategies:
            try:
                items = strategy(http)
            except Blocked as e:  # the site's other pages are behind the same check: stop asking
                log.info("%s.%s failed: %s", self.key, strategy.__name__, e)
                raise SourceError("; ".join([*errors, f"{strategy.__name__}: {e}"]), kind="blocked") from e
            except Exception as e:  # noqa: BLE001
                errors.append(f"{strategy.__name__}: {type(e).__name__}: {e}")
                kinds.add("unreachable" if unreachable(e) else "broken")
                log.info("%s.%s failed: %s", self.key, strategy.__name__, e)
                continue
            if items:
                log.info("%s: %d items via %s", self.key, len(items), strategy.__name__)
                return items
            errors.append(f"{strategy.__name__}: 0 items")
            kinds.add("broken")
        raise SourceError("; ".join(errors), kind="unreachable" if kinds == {"unreachable"} else "broken")
