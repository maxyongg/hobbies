"""Alert channels: ntfy.sh push (https://docs.ntfy.sh/publish/) and the Cinema iPhone app (APNs)."""

from __future__ import annotations

import json
import logging
import os
import time
from typing import NamedTuple

from .models import Item, duration

log = logging.getLogger(__name__)

SUMMARY_OVER = 5  # more new items than this from one source -> one summary push


def film(i: Item) -> str:
    """"Dune: Part Three · 2h 46m": the title, with the runtime when TMDb knows it."""
    return i.title + (f" · {duration(i.runtime)}" if i.runtime else "")


class Sale(NamedTuple):
    """A coming-soon film whose tickets just went on sale."""
    item: Item
    cinema: str  # source name
    when: str  # "First screening Sat 6 Dec, 7:30 pm", "Opens Thu 4 Dec", "Now showing" or ""


class Notifier:
    """Base: logs only. Used when no channel is configured."""

    configured = False

    def new_items(self, source_name: str, items: list[Item], site_url: str) -> None:
        for i in items:
            log.info("[no notifier] new at %s: %s %s", source_name, i.title, i.url)

    def on_sale(self, sales: list[Sale], site_url: str) -> None:
        for s in sales:
            log.info("[no notifier] tickets on sale at %s: %s %s", s.cinema, s.item.title, s.item.url)

    def problem(self, title: str, message: str, click: str | None = None) -> None:
        log.warning("[no notifier] %s: %s", title, message)

    def wake(self) -> None:
        """After the site is published: tell the app there may be something new (APNs only)."""

    def hello(self) -> None:
        """A visible test notification in the app (manual runs: Actions → update → Run workflow)."""


class Ntfy(Notifier):
    configured = True

    def __init__(self, http, topic: str, server: str = "https://ntfy.sh", token: str | None = None):
        self.http = http
        self.topic = topic
        self.server = server.rstrip("/")
        self.token = token

    def _send(self, **payload) -> None:
        payload = {k: v for k, v in payload.items() if v}
        headers = {"Authorization": f"Bearer {self.token}"} if self.token else {}
        # JSON publishing keeps non-ASCII titles intact (headers can't carry them).
        r = self.http.post(self.server, json={"topic": self.topic, **payload}, headers=headers)
        r.raise_for_status()

    def new_items(self, source_name: str, items: list[Item], site_url: str) -> None:
        if len(items) > SUMMARY_OVER:
            lines = [f"• {film(i)}" for i in items]
            self._send(
                title=f"{len(items)} new at {source_name}",
                message="\n".join(lines),
                click=site_url,
                tags=["clapper"],
            )
            return
        for i in items:
            self._send(
                title=f"New at {source_name}" + (" · tickets on sale" if i.on_sale and i.showing == "soon" else ""),
                message=film(i) + (f"\n{', '.join(i.tags)}" if i.tags else ""),
                click=i.url,
                attach=i.poster,
                tags=["clapper"],
            )

    def on_sale(self, sales: list[Sale], site_url: str) -> None:
        """All of a run's films in one push; one film gets its poster and a link to its page."""
        if len(sales) == 1:
            s = sales[0]
            self._send(title=f"Tickets on sale at {s.cinema}", message="\n".join(filter(None, [film(s.item), s.when])),
                       click=s.item.url, attach=s.item.poster, tags=["tickets"])
            return
        lines = [f"• {film(s.item)} ({s.cinema}" + (f", {s.when[0].lower()}{s.when[1:]})" if s.when else ")")
                 for s in sales]
        self._send(title=f"Tickets on sale for {len(sales)} films", message="\n".join(lines),
                   click=site_url, tags=["tickets"])

    def problem(self, title: str, message: str, click: str | None = None) -> None:
        self._send(title=title, message=message, click=click, tags=["warning"], priority=4)


class FcmError(Exception):
    pass


class Fcm(Notifier):
    """Notifications in the Cinema iPhone app, through Firebase Cloud Messaging topics.

    Every copy of the app subscribes itself to the topics its owner has on (... → Notifications),
    so anyone with the app from TestFlight gets them without a list of devices here:
      films     new films at the alert cinemas (on by default)
      problems  broken-source warnings and the `hello` test (off by default; Max turns it on)
      wake      a silent push once the site is published, so the app checks Want to See itself
                (your lists never leave the phone); every copy is subscribed
    Tickets on sale stay out of the app (Max, 2026-12-18). Firebase hands each message to Apple's
    push service with the APNs key uploaded in the Firebase console; the payloads are APNs ones.
    """

    configured = True
    FILMS, PROBLEMS, WAKE = "films", "problems", "wake"
    SCOPE = "https://www.googleapis.com/auth/firebase.messaging"

    def __init__(self, account: str | dict, client=None):
        """`account`: the service account key (JSON) from Firebase → Project settings → Service accounts."""
        import httpx  # only runs that push need httpx and PyJWT

        info = json.loads(account) if isinstance(account, str) else account
        self.project = info["project_id"]
        self.email = info["client_email"]
        self.key = info["private_key"]
        self.token_uri = info.get("token_uri") or "https://oauth2.googleapis.com/token"
        self.client = client or httpx.Client(timeout=20)
        self._token: str | None = None
        self._expires = 0.0

    def _access(self) -> str:
        """A Google access token for the service account, good for an hour."""
        if self._token and time.time() < self._expires - 120:
            return self._token
        import jwt

        now = int(time.time())
        assertion = jwt.encode({"iss": self.email, "scope": self.SCOPE, "aud": self.token_uri,
                                "iat": now, "exp": now + 3600}, self.key, algorithm="RS256")
        r = self.client.post(self.token_uri, data={
            "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion})
        if r.status_code != 200:
            raise FcmError(f"Google sign-in for Firebase failed: HTTP {r.status_code} {r.text[:200]}")
        answer = r.json()
        self._token = answer["access_token"]
        self._expires = now + int(answer.get("expires_in", 3600))
        return self._token

    def _send(self, topic: str, payload: dict, background: bool = False) -> None:
        """One message to every phone on `topic`; raises so the run tries again next time."""
        headers = ({"apns-push-type": "background", "apns-priority": "5"} if background
                   else {"apns-push-type": "alert", "apns-priority": "10"})
        r = self.client.post(
            f"https://fcm.googleapis.com/v1/projects/{self.project}/messages:send",
            json={"message": {"topic": topic, "apns": {"headers": headers, "payload": payload}}},
            headers={"Authorization": f"Bearer {self._access()}"})
        if r.status_code != 200:
            raise FcmError(f"Firebase refused the {topic} message: HTTP {r.status_code} {r.text[:300]}")

    @staticmethod
    def _alert(title: str, body: str, thread: str, **extra) -> dict:
        return {"aps": {"alert": {"title": title, "body": body}, "sound": "default", "thread-id": thread,
                        "mutable-content": 1}, **{k: v for k, v in extra.items() if v}}

    def new_items(self, source_name: str, items: list[Item], site_url: str) -> None:
        if len(items) > SUMMARY_OVER:
            self._send(self.FILMS, self._alert(f"{len(items)} new at {source_name}",
                                               "\n".join(f"• {film(i)}" for i in items), "new", tab="new"))
            return
        for i in items:
            # The app opens the film's page (by its title); its service extension shows the poster.
            self._send(self.FILMS, self._alert(
                f"New at {source_name}" + (" · tickets on sale" if i.on_sale and i.showing == "soon" else ""),
                film(i) + (f"\n{', '.join(i.tags)}" if i.tags else ""),
                "new", tab="new", film=i.title, image=i.poster, url=i.url))

    def problem(self, title: str, message: str, click: str | None = None) -> None:
        self._send(self.PROBLEMS, self._alert(title, message, "problems", url=click))

    def wake(self) -> None:
        self._send(self.WAKE, {"aps": {"content-available": 1}}, background=True)

    def hello(self) -> None:
        self._send(self.PROBLEMS, self._alert("Cinema", "Notifications from the cinema check reach this iPhone.",
                                              "hello", tab="new"))


class Multi(Notifier):
    """Several channels at once (ntfy and the app, while switching over). A channel that fails
    doesn't stop the others; it raises only if all failed, so a retry can't repeat a push."""

    configured = True

    def __init__(self, channels: list[Notifier]):
        self.channels = channels

    def _each(self, method: str, *args) -> None:
        errors = []
        for channel in self.channels:
            try:
                getattr(channel, method)(*args)
            except Exception as e:  # noqa: BLE001
                log.warning("%s %s failed: %s", type(channel).__name__, method, e)
                errors.append(e)
        if errors and len(errors) == len(self.channels):
            raise errors[0]

    def new_items(self, source_name: str, items: list[Item], site_url: str) -> None:
        self._each("new_items", source_name, items, site_url)

    def on_sale(self, sales: list[Sale], site_url: str) -> None:
        self._each("on_sale", sales, site_url)

    def problem(self, title: str, message: str, click: str | None = None) -> None:
        self._each("problem", title, message, click)

    def wake(self) -> None:
        self._each("wake")

    def hello(self) -> None:
        self._each("hello")


def from_env(http) -> Notifier:
    """ntfy when NTFY_TOPIC is set, the app when FCM_SERVICE_ACCOUNT is; both while switching over."""
    channels: list[Notifier] = []
    if topic := os.environ.get("NTFY_TOPIC"):
        channels.append(Ntfy(http, topic, server=os.environ.get("NTFY_SERVER") or "https://ntfy.sh",
                             token=os.environ.get("NTFY_TOKEN") or None))
    if account := os.environ.get("FCM_SERVICE_ACCOUNT", "").strip():
        try:
            channels.append(Fcm(account))
        except (ValueError, KeyError, TypeError) as e:  # never print the key itself
            log.error("FCM_SERVICE_ACCOUNT isn't a Firebase service account key (%s): the app gets nothing",
                      type(e).__name__)
    if not channels:
        return Notifier()
    return channels[0] if len(channels) == 1 else Multi(channels)
