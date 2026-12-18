"""Alert channels: ntfy.sh push (https://docs.ntfy.sh/publish/) and the Cinema iPhone app (APNs)."""

from __future__ import annotations

import logging
import os
import re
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


APNS_TOPIC = "io.github.maxyongg.cinema"  # the app's bundle ID


class ApnsError(Exception):
    pass


class Apns(Notifier):
    """Notifications in the Cinema iPhone app, through Apple's push service (token auth: a .p8 key).

    New films and broken-source warnings are notifications; `wake`, sent once the site is
    published, is a silent push that lets the app check your Want to See films itself (your
    lists never leave the phone). Tickets on sale stay out of the app (Max, 2026-12-18).
    The device tokens come from the app (... → Notifications) into the APNS_TOKENS secret.
    """

    configured = True

    def __init__(self, key: str, key_id: str, team_id: str, tokens: list[str], topic: str = APNS_TOPIC,
                 host: str = "api.push.apple.com", client=None):
        import httpx  # only runs that push need httpx (HTTP/2, which APNs requires) and PyJWT

        self.key = key.replace("\\n", "\n").strip()
        self.key_id = key_id.strip()
        self.team_id = team_id.strip()
        self.tokens = [t for t in tokens if t]
        self.topic = topic
        self.host = host
        self.client = client or httpx.Client(http2=True, timeout=20)
        self._jwt: str | None = None
        self._jwt_at = 0.0

    def _auth(self) -> str:
        # Apple wants a new token at most once every 20 minutes and refuses one over an hour old.
        if not self._jwt or time.time() - self._jwt_at > 40 * 60:
            import jwt

            self._jwt_at = time.time()
            self._jwt = jwt.encode({"iss": self.team_id, "iat": int(self._jwt_at)}, self.key,
                                   algorithm="ES256", headers={"kid": self.key_id})
        return self._jwt

    def _send(self, payload: dict, push_type: str = "alert", priority: int = 10) -> None:
        """To every device; raises (so the run tries again next time) only if none took it."""
        delivered, failures = 0, []
        for device in self.tokens:
            try:
                r = self.client.post(f"https://{self.host}/3/device/{device}", json=payload, headers={
                    "authorization": f"bearer {self._auth()}", "apns-topic": self.topic,
                    "apns-push-type": push_type, "apns-priority": str(priority)})
            except Exception as e:  # noqa: BLE001 - network trouble: next device, then raise
                failures.append(f"device {device[:8]}…: {type(e).__name__}")
                continue
            if r.status_code == 200:
                delivered += 1
                continue
            try:
                reason = r.json().get("reason", "")
            except ValueError:
                reason = r.text[:100]
            # Unregistered/BadDeviceToken: the app was deleted or reinstalled; copy its new
            # token from ... → Notifications into the APNS_TOKENS secret.
            failures.append(f"device {device[:8]}…: HTTP {r.status_code} {reason}".strip())
        for failure in failures:
            log.warning("apns: %s", failure)
        if not delivered:
            raise ApnsError("; ".join(failures) or "no device tokens")

    @staticmethod
    def _alert(title: str, body: str, thread: str, **extra) -> dict:
        return {"aps": {"alert": {"title": title, "body": body}, "sound": "default", "thread-id": thread,
                        "mutable-content": 1}, **{k: v for k, v in extra.items() if v}}

    def new_items(self, source_name: str, items: list[Item], site_url: str) -> None:
        if len(items) > SUMMARY_OVER:
            self._send(self._alert(f"{len(items)} new at {source_name}", "\n".join(f"• {film(i)}" for i in items),
                                   "new", tab="new"))
            return
        for i in items:
            # The app opens the film's page (by its title); its service extension shows the poster.
            self._send(self._alert(
                f"New at {source_name}" + (" · tickets on sale" if i.on_sale and i.showing == "soon" else ""),
                film(i) + (f"\n{', '.join(i.tags)}" if i.tags else ""),
                "new", tab="new", film=i.title, image=i.poster, url=i.url))

    def problem(self, title: str, message: str, click: str | None = None) -> None:
        self._send(self._alert(title, message, "problems", url=click))

    def wake(self) -> None:
        self._send({"aps": {"content-available": 1}}, push_type="background", priority=5)

    def hello(self) -> None:
        self._send(self._alert("Cinema", "Notifications from the cinema check reach this iPhone.", "hello",
                               tab="new"))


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
    """ntfy when NTFY_TOPIC is set, the app when the APNS_* secrets are; both while switching over."""
    channels: list[Notifier] = []
    if topic := os.environ.get("NTFY_TOPIC"):
        channels.append(Ntfy(http, topic, server=os.environ.get("NTFY_SERVER") or "https://ntfy.sh",
                             token=os.environ.get("NTFY_TOKEN") or None))
    apns = {k: os.environ.get(f"APNS_{k}", "").strip() for k in ("KEY", "KEY_ID", "TEAM_ID", "TOKENS")}
    if all(apns.values()):
        channels.append(Apns(apns["KEY"], apns["KEY_ID"], apns["TEAM_ID"], re.split(r"[\s,]+", apns["TOKENS"])))
    if not channels:
        return Notifier()
    return channels[0] if len(channels) == 1 else Multi(channels)
