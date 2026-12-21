"""Polite HTTP: one session, descriptive User-Agent, timeouts, light retries."""

from __future__ import annotations

import time
from urllib.parse import urlparse

import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

USER_AGENT = "cinema/0.1 (+https://github.com/maxyongg/hobbies; personal new-film alerts)"
TIMEOUT = 30
MIN_INTERVAL = 1.0  # seconds between requests to the same host
HOST_INTERVAL = {"api.themoviedb.org": 0.1}  # APIs that allow more (TMDb: ~40 requests/s)


# Pages that stand in for the one asked for while a site checks for bots. Seen: SiteGround's
# captcha on the Asian Film Archive (2026-10-30, 2026-12-20), Incapsula on NUS Museum.
BOT_CHECKS = {
    "/.well-known/sgcaptcha/": "SiteGround",
    "_Incapsula_Resource": "Incapsula",
    "Incapsula incident ID": "Incapsula",
}


class Blocked(Exception):
    """The site answered with a bot check instead of the page. Not worked around: the source
    stops asking that site for the rest of the run, and it is tried again on the next run."""


def bot_check(r) -> str | None:
    """Whose bot check the response is, if it is one."""
    if (getattr(r, "headers", None) or {}).get("cf-mitigated") == "challenge":
        return "Cloudflare"
    head = f"{r.url or ''} {r.text[:4000] if isinstance(r.text, str) else ''}"
    return next((who for mark, who in BOT_CHECKS.items() if mark in head), None)


def unreachable(e: BaseException) -> bool:
    """The site didn't answer (as opposed to answering wrongly). A bad certificate is wrong, not absent."""
    return (isinstance(e, (requests.ConnectionError, requests.Timeout))
            and not isinstance(e, requests.exceptions.SSLError))


class Http:
    def __init__(self):
        self.session = requests.Session()
        self.session.headers["User-Agent"] = USER_AGENT
        retry = Retry(total=2, backoff_factor=2, status_forcelist=(429, 500, 502, 503, 504))
        self.session.mount("https://", HTTPAdapter(max_retries=retry))
        self.session.mount("http://", HTTPAdapter(max_retries=retry))
        self._last: dict[str, float] = {}

    def request(self, method: str, url: str, **kw) -> requests.Response:
        host = urlparse(url).netloc
        wait = self._last.get(host, 0) + HOST_INTERVAL.get(host, MIN_INTERVAL) - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        try:
            return self.session.request(method, url, timeout=kw.pop("timeout", TIMEOUT), **kw)
        finally:
            self._last[host] = time.monotonic()

    def get(self, url: str, **kw) -> requests.Response:
        return self.request("GET", url, **kw)

    def get_text(self, url: str, **kw) -> str:
        r = self.get(url, **kw)
        self.check(r)
        r.raise_for_status()
        return r.text

    def get_json(self, url: str, **kw):
        return self.json(self.get(url, **kw))

    def post_json(self, url: str, **kw):
        return self.json(self.request("POST", url, **kw))

    @staticmethod
    def check(r: requests.Response) -> None:
        if who := bot_check(r):
            raise Blocked(f"{urlparse(r.url or '').hostname} answered with a bot check ({who})")

    @classmethod
    def json(cls, r: requests.Response):
        cls.check(r)
        r.raise_for_status()
        try:
            return r.json()
        except ValueError:
            # Usually a bot-protection or error page served with 200; say what it was.
            snippet = " ".join(r.text[:200].split())
            raise ValueError(f"expected JSON from {r.url}, got {r.headers.get('content-type')}: {snippet!r}") from None

    def post(self, url: str, **kw) -> requests.Response:
        return self.session.post(url, timeout=TIMEOUT, **kw)
