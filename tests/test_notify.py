from whatson import notify
from whatson.models import Item


def test_ntfy_payload_has_click_poster_and_auth(http):
    n = notify.Ntfy(http, "secret-topic", server="https://ntfy.example/", token="tk")
    item = Item(source="afa", id="hush-2016", title="Hush", url="https://afa/hush", poster="https://afa/p.jpg",
                tags=["Programme"])
    n.new_items("Asian Film Archive", [item], "https://site/")
    url, kw = http.posts[0]
    assert url == "https://ntfy.example"
    assert kw["headers"] == {"Authorization": "Bearer tk"}
    assert kw["json"] == {"topic": "secret-topic", "title": "New at Asian Film Archive",
                          "message": "Hush\nProgramme", "click": "https://afa/hush",
                          "attach": "https://afa/p.jpg", "tags": ["clapper"]}


def test_new_coming_soon_film_already_on_sale_says_so(http):
    n = notify.Ntfy(http, "t")
    item = Item(source="shaw", id="1", title="Dune: Part Three", url="https://shaw/1", showing="soon", on_sale=True)
    n.new_items("Shaw Theatres", [item], "https://site/")
    assert http.posts[0][1]["json"]["title"] == "New at Shaw Theatres · tickets on sale"


def test_on_sale_push_one_film_or_a_list(http):
    n = notify.Ntfy(http, "t")
    a = Item(source="shaw", id="1", title="You Can See Everything", url="https://shaw/1", poster="https://p/1.webp")
    b = Item(source="filmhouse", id="2", title="Fjord", url="https://fh/2")
    n.on_sale([notify.Sale(a, "Shaw Theatres", "")], "https://site/")
    assert http.posts[0][1]["json"] == {"topic": "t", "title": "Tickets on sale at Shaw Theatres",
                                        "message": "You Can See Everything", "click": "https://shaw/1",
                                        "attach": "https://p/1.webp", "tags": ["tickets"]}
    n.on_sale([notify.Sale(b, "Filmhouse", "First screening Sun 6 Dec, 7:30 pm"), notify.Sale(a, "Shaw Theatres", "")],
              "https://site/")
    assert http.posts[1][1]["json"] == {
        "topic": "t", "title": "Tickets on sale for 2 films", "click": "https://site/", "tags": ["tickets"],
        "message": "• Fjord (Filmhouse, first screening Sun 6 Dec, 7:30 pm)\n• You Can See Everything (Shaw Theatres)"}


def test_pushes_give_the_runtime_when_known(http):
    n = notify.Ntfy(http, "t")
    a = Item(source="shaw", id="1", title="Dune: Part Three", url="https://shaw/1", tags=["English", "PG13"],
             runtime=166)
    b = Item(source="filmhouse", id="2", title="Fjord", url="https://fh/2", runtime=60)
    n.new_items("Shaw Theatres", [a], "https://site/")
    assert http.posts[0][1]["json"]["message"] == "Dune: Part Three · 2h 46m\nEnglish, PG13"
    n.on_sale([notify.Sale(b, "Filmhouse", "Opens Thu 4 Dec")], "https://site/")
    assert http.posts[1][1]["json"]["message"] == "Fjord · 1h\nOpens Thu 4 Dec"
    n.on_sale([notify.Sale(b, "Filmhouse", ""), notify.Sale(a, "Shaw Theatres", "")], "https://site/")
    assert http.posts[2][1]["json"]["message"] == "• Fjord · 1h (Filmhouse)\n• Dune: Part Three · 2h 46m (Shaw Theatres)"


def test_from_env_without_topic_is_log_only(monkeypatch, http):
    monkeypatch.delenv("NTFY_TOPIC", raising=False)
    assert notify.from_env(http).configured is False
    monkeypatch.setenv("NTFY_TOPIC", "t")
    assert isinstance(notify.from_env(http), notify.Ntfy)


# --- The iPhone app (APNs) -------------------------------------------------------------

import json  # noqa: E402

import httpx  # noqa: E402
import jwt  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402

_KEY = ec.generate_private_key(ec.SECP256R1())
P8 = _KEY.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                        serialization.NoEncryption()).decode()


def apns(answers=None, tokens=("aaaa1111", "bbbb2222")):
    """An Apns channel whose requests are recorded; `answers` maps a device to (status, reason)."""
    sent = []

    def handler(request: httpx.Request) -> httpx.Response:
        sent.append(request)
        status, reason = (answers or {}).get(request.url.path.rsplit("/", 1)[-1], (200, ""))
        return httpx.Response(status, json={"reason": reason} if reason else None)

    channel = notify.Apns(P8, "KEY123", "TEAM456", list(tokens), client=httpx.Client(transport=httpx.MockTransport(handler)))
    return channel, sent


def test_apns_new_film_opens_it_and_shows_its_poster():
    channel, sent = apns()
    item = Item(source="filmhouse", id="9", title="Blade Runner", url="https://fh/9", poster="https://fh/p.jpg",
                runtime=117)
    channel.new_items("The Filmhouse", [item], "https://site/")
    assert [r.url.path for r in sent] == ["/3/device/aaaa1111", "/3/device/bbbb2222"]
    request = sent[0]
    assert request.url.host == "api.push.apple.com"
    assert request.headers["apns-topic"] == "io.github.maxyongg.cinema"
    assert request.headers["apns-push-type"] == "alert"
    assert request.headers["apns-priority"] == "10"
    token = request.headers["authorization"].removeprefix("bearer ")
    assert jwt.get_unverified_header(token) == {"alg": "ES256", "kid": "KEY123", "typ": "JWT"}
    assert jwt.decode(token, _KEY.public_key(), algorithms=["ES256"])["iss"] == "TEAM456"
    assert json.loads(request.content) == {
        "aps": {"alert": {"title": "New at The Filmhouse", "body": "Blade Runner · 1h 57m"}, "sound": "default",
                "thread-id": "new", "mutable-content": 1},
        "tab": "new", "film": "Blade Runner", "image": "https://fh/p.jpg", "url": "https://fh/9"}


def test_apns_many_new_films_in_one_notification():
    channel, sent = apns(tokens=["aaaa1111"])
    items = [Item(source="shaw", id=str(n), title=f"Film {n}", url=f"https://shaw/{n}") for n in range(6)]
    channel.new_items("Shaw Theatres", items, "https://site/")
    assert len(sent) == 1
    payload = json.loads(sent[0].content)
    assert payload["aps"]["alert"]["title"] == "6 new at Shaw Theatres"
    assert payload["aps"]["alert"]["body"].startswith("• Film 0\n• Film 1")
    assert payload["tab"] == "new" and "film" not in payload


def test_apns_wake_is_silent():
    channel, sent = apns(tokens=["aaaa1111"])
    channel.wake()
    assert json.loads(sent[0].content) == {"aps": {"content-available": 1}}
    assert sent[0].headers["apns-push-type"] == "background"
    assert sent[0].headers["apns-priority"] == "5"


def test_apns_tickets_on_sale_stay_out_of_the_app():
    channel, sent = apns()
    channel.on_sale([notify.Sale(Item(source="shaw", id="1", title="X", url="u"), "Shaw Theatres", "")], "https://s/")
    assert sent == []


def test_apns_one_dead_device_is_not_a_failure_but_all_are(caplog):
    channel, _ = apns({"aaaa1111": (410, "Unregistered")})
    channel.problem("cinema: GV scraper may be broken", "returned 0 items on 2 runs in a row.")
    assert "HTTP 410 Unregistered" in caplog.text and "aaaa1111" in caplog.text
    channel, _ = apns({"aaaa1111": (410, "Unregistered"), "bbbb2222": (400, "BadDeviceToken")})
    try:
        channel.problem("t", "m")
    except notify.ApnsError as e:
        assert "BadDeviceToken" in str(e)
    else:
        raise AssertionError("no device took it: the run must keep it pending")


def test_multi_keeps_going_when_one_channel_fails(http):
    class Broken(notify.Notifier):
        def new_items(self, *a):
            raise RuntimeError("down")

    item = Item(source="afa", id="1", title="Hush", url="u")
    notify.Multi([Broken(), notify.Ntfy(http, "t")]).new_items("AFA", [item], "s")
    assert len(http.posts) == 1
    try:
        notify.Multi([Broken(), Broken()]).new_items("AFA", [item], "s")
    except RuntimeError:
        pass
    else:
        raise AssertionError("every channel failed: the run must keep it pending")


def test_from_env_picks_the_channels(monkeypatch, http):
    for k in ("NTFY_TOPIC", "APNS_KEY", "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_TOKENS"):
        monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("NTFY_TOPIC", "t")
    assert isinstance(notify.from_env(http), notify.Ntfy)
    monkeypatch.setenv("APNS_KEY", P8.replace("\n", "\\n"))  # one-line secret
    monkeypatch.setenv("APNS_KEY_ID", "K")
    monkeypatch.setenv("APNS_TEAM_ID", "T")
    monkeypatch.setenv("APNS_TOKENS", "aaaa1111, bbbb2222\n")
    both = notify.from_env(http)
    assert isinstance(both, notify.Multi)
    app = both.channels[1]
    assert app.tokens == ["aaaa1111", "bbbb2222"] and app.key.startswith("-----BEGIN PRIVATE KEY-----\n")
    monkeypatch.delenv("NTFY_TOPIC")
    assert isinstance(notify.from_env(http), notify.Apns)


def test_apns_hello_is_a_visible_test():
    channel, sent = apns(tokens=["aaaa1111"])
    channel.hello()
    payload = json.loads(sent[0].content)
    assert payload["aps"]["alert"]["title"] == "Cinema"
    assert sent[0].headers["apns-push-type"] == "alert"


def test_wake_command_never_fails_the_workflow(monkeypatch):
    from whatson import __main__ as cli

    for k in ("NTFY_TOPIC", "APNS_KEY", "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_TOKENS"):
        monkeypatch.delenv(k, raising=False)
    assert cli.main(["wake", "--hello"]) == 0
