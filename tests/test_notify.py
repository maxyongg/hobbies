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


# --- The iPhone app (Firebase Cloud Messaging topics) -----------------------------------

import json  # noqa: E402
from urllib.parse import parse_qs  # noqa: E402

import httpx  # noqa: E402
import jwt  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import rsa  # noqa: E402

_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
ACCOUNT = {
    "type": "service_account", "project_id": "cinema-1234", "client_email": "firebase-adminsdk@cinema-1234.iam.example",
    "private_key": _KEY.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                      serialization.NoEncryption()).decode(),
    "token_uri": "https://oauth2.googleapis.com/token",
}
SEND = "https://fcm.googleapis.com/v1/projects/cinema-1234/messages:send"


def fcm(status=200):
    """An Fcm channel whose requests are recorded; Firebase answers `status`."""
    sent = []

    def handler(request: httpx.Request) -> httpx.Response:
        sent.append(request)
        if request.url.host == "oauth2.googleapis.com":
            return httpx.Response(200, json={"access_token": "at-1", "expires_in": 3599, "token_type": "Bearer"})
        return httpx.Response(status, json={"name": "projects/cinema-1234/messages/1"} if status == 200
                              else {"error": {"status": "INVALID_ARGUMENT"}})

    channel = notify.Fcm(json.dumps(ACCOUNT), client=httpx.Client(transport=httpx.MockTransport(handler)))
    return channel, sent


def messages(sent):
    return [json.loads(r.content)["message"] for r in sent if str(r.url) == SEND]


def test_fcm_signs_in_once_with_the_service_account():
    channel, sent = fcm()
    channel.wake()
    channel.wake()
    sign_in = [r for r in sent if r.url.host == "oauth2.googleapis.com"]
    assert len(sign_in) == 1
    form = parse_qs(sign_in[0].content.decode())
    assert form["grant_type"] == ["urn:ietf:params:oauth:grant-type:jwt-bearer"]
    claims = jwt.decode(form["assertion"][0], _KEY.public_key(), algorithms=["RS256"],
                        audience="https://oauth2.googleapis.com/token")
    assert claims["iss"] == ACCOUNT["client_email"]
    assert claims["scope"] == "https://www.googleapis.com/auth/firebase.messaging"
    assert all(r.headers["authorization"] == "Bearer at-1" for r in sent if str(r.url) == SEND)


def test_fcm_new_film_goes_to_the_films_topic_with_its_poster():
    channel, sent = fcm()
    item = Item(source="filmhouse", id="9", title="Blade Runner", url="https://fh/9", poster="https://fh/p.jpg",
                runtime=117)
    channel.new_items("The Filmhouse", [item], "https://site/")
    assert messages(sent) == [{"topic": "films", "apns": {
        "headers": {"apns-push-type": "alert", "apns-priority": "10"},
        "payload": {"aps": {"alert": {"title": "New at The Filmhouse", "body": "Blade Runner · 1h 57m"},
                            "sound": "default", "thread-id": "new", "mutable-content": 1},
                    "tab": "new", "film": "Blade Runner", "image": "https://fh/p.jpg", "url": "https://fh/9"}}}]


def test_fcm_many_new_films_in_one_notification():
    channel, sent = fcm()
    items = [Item(source="shaw", id=str(n), title=f"Film {n}", url=f"https://shaw/{n}") for n in range(6)]
    channel.new_items("Shaw Theatres", items, "https://site/")
    [message] = messages(sent)
    payload = message["apns"]["payload"]
    assert message["topic"] == "films"
    assert payload["aps"]["alert"]["title"] == "6 new at Shaw Theatres"
    assert payload["aps"]["alert"]["body"].startswith("• Film 0\n• Film 1")
    assert payload["tab"] == "new" and "film" not in payload


def test_fcm_wake_is_silent_and_reaches_every_copy():
    channel, sent = fcm()
    channel.wake()
    assert messages(sent) == [{"topic": "wake", "apns": {
        "headers": {"apns-push-type": "background", "apns-priority": "5"},
        "payload": {"aps": {"content-available": 1}}}}]


def test_fcm_warnings_and_the_test_go_only_to_problems():
    channel, sent = fcm()
    channel.problem("cinema: GV scraper may be broken", "returned 0 items on 2 runs in a row.", "https://gh/run")
    channel.hello()
    first, second = messages(sent)
    assert first["topic"] == second["topic"] == "problems"
    assert first["apns"]["payload"]["url"] == "https://gh/run"
    assert second["apns"]["payload"]["aps"]["alert"]["title"] == "Cinema"


def test_fcm_tickets_on_sale_stay_out_of_the_app():
    channel, sent = fcm()
    channel.on_sale([notify.Sale(Item(source="shaw", id="1", title="X", url="u"), "Shaw Theatres", "")], "https://s/")
    assert sent == []


def test_fcm_refusal_keeps_it_pending():
    channel, _ = fcm(status=400)
    try:
        channel.problem("t", "m")
    except notify.FcmError as e:
        assert "HTTP 400" in str(e) and "problems" in str(e)
    else:
        raise AssertionError("Firebase refused it: the run must keep it pending")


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


def test_from_env_picks_the_channels(monkeypatch, http, caplog):
    for k in ("NTFY_TOPIC", "FCM_SERVICE_ACCOUNT"):
        monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("NTFY_TOPIC", "t")
    assert isinstance(notify.from_env(http), notify.Ntfy)
    monkeypatch.setenv("FCM_SERVICE_ACCOUNT", json.dumps(ACCOUNT, indent=2) + "\n")  # as pasted from the file
    both = notify.from_env(http)
    assert isinstance(both, notify.Multi)
    assert both.channels[1].project == "cinema-1234"
    monkeypatch.delenv("NTFY_TOPIC")
    assert isinstance(notify.from_env(http), notify.Fcm)
    monkeypatch.setenv("FCM_SERVICE_ACCOUNT", '{"private_key": "-----BEGIN PRIVATE KEY-----\\nsecret"}')
    assert notify.from_env(http).configured is False
    assert "FCM_SERVICE_ACCOUNT" in caplog.text and "secret" not in caplog.text


def test_wake_command_never_fails_the_workflow(monkeypatch):
    from whatson import __main__ as cli

    for k in ("NTFY_TOPIC", "FCM_SERVICE_ACCOUNT"):
        monkeypatch.delenv(k, raising=False)
    assert cli.main(["wake", "--hello"]) == 0
