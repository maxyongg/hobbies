import json
from datetime import datetime

import pytest
import requests

from whatson import runner
from whatson.models import Item, screening
from whatson.notify import Ntfy, Notifier
from whatson.sources import SourceError
from whatson.store import Store


class FakeSource:
    def __init__(self, key, batches, alerts=True):
        self.key, self.name, self.url = key, key.title(), f"https://{key}.example/"
        self.batches = list(batches)
        self.alerts = alerts

    def fetch(self, http):
        batch = self.batches.pop(0)
        if isinstance(batch, Exception):
            raise batch
        return [Item(source=self.key, id=i, title=i.upper(), url=f"{self.url}{i}") for i in batch]


def run_once(tmp_path, src, notifier, http, **kw):
    store = Store(tmp_path / "items.json")
    status = runner.run([src], store, notifier, http, status_path=tmp_path / "status.json", **kw)
    return Store(tmp_path / "items.json"), status


def test_first_run_seeds_without_alerting_then_alerts_only_new(tmp_path, http):
    src = FakeSource("fh", [["a", "b"], ["a", "b", "c"]])
    ntfy = Ntfy(http, "topic")

    store, _ = run_once(tmp_path, src, ntfy, http)
    assert http.posts == []
    assert {i.alert for i in store.items.values()} == {"seed"}

    store, _ = run_once(tmp_path, src, ntfy, http)
    assert len(http.posts) == 1
    payload = http.posts[0][1]["json"]
    assert payload["topic"] == "topic" and payload["message"].startswith("C")
    assert store.items[("fh", "c")].alert == "sent"
    assert store.items[("fh", "a")].alert == "seed"


def test_items_that_disappear_are_kept_but_unlisted(tmp_path, http):
    src = FakeSource("fh", [["a", "b"], ["b"]])
    run_once(tmp_path, src, Notifier(), http)
    store, _ = run_once(tmp_path, src, Notifier(), http)
    assert store.items[("fh", "a")].listed is False
    assert store.items[("fh", "b")].listed is True


def test_relisted_item_is_not_new(tmp_path, http):
    src = FakeSource("fh", [["a"], [], ["a"], ["a", "b"]])
    ntfy = Ntfy(http, "t")
    for _ in range(4):
        run_once(tmp_path, src, ntfy, http)
    titles = [p[1]["json"].get("message") for p in http.posts if "warning" not in p[1]["json"]["tags"]]
    assert titles == ["B"]


def test_failed_send_stays_pending_and_retries(tmp_path, http):
    src = FakeSource("fh", [["a"], ["a", "b"], ["a", "b"]])
    ntfy = Ntfy(http, "t")
    run_once(tmp_path, src, ntfy, http)
    http.fail_posts = True
    store, _ = run_once(tmp_path, src, ntfy, http)
    assert store.items[("fh", "b")].alert == "pending"
    http.fail_posts = False
    store, _ = run_once(tmp_path, src, ntfy, http)
    assert store.items[("fh", "b")].alert == "sent"
    assert len(http.posts) == 1


def test_broken_source_alerts_once_after_threshold(tmp_path, http):
    src = FakeSource("fh", [["a"], SourceError("boom"), [], SourceError("boom"), ["a"]])
    ntfy = Ntfy(http, "t")
    statuses = [run_once(tmp_path, src, ntfy, http)[1] for _ in range(5)]
    warnings = [p for p in http.posts if p[1]["json"]["tags"] == ["warning"]]
    assert len(warnings) == 1
    assert statuses[1]["sources"]["fh"]["ok"] is False
    assert statuses[2]["sources"]["fh"]["error"] == "returned 0 items"
    store = Store(tmp_path / "items.json")
    assert store.sources["fh"] == {"consecutive_failures": 0, "last_error": None}


def warnings(http):
    return [p[1]["json"] for p in http.posts if p[1]["json"]["tags"] == ["warning"]]


BLOCKED = SourceError("from_rest: asianfilmarchive.org answered with a bot check (SiteGround)", kind="blocked")
SILENT = requests.ConnectTimeout("Connection to fh.example timed out")


@pytest.mark.parametrize("failure, says, title, after", [
    (BLOCKED, "the site showed a bot check (captcha) instead of its listings",
     "cinema: the Fh site is blocking the check", 6),
    (SILENT, "the site didn't answer", "cinema: the Fh site isn't answering", 6),
    (SourceError("from_api: 0 items"), "from_api: 0 items", "cinema: Fh scraper may be broken", 2),
])
def test_warnings_say_whether_the_site_blocked_or_didnt_answer_or_the_scraper_broke(
        tmp_path, http, failure, says, title, after):
    src = FakeSource("fh", [["a"]] + [failure] * (after + 2))
    ntfy = Ntfy(http, "t")
    for _ in range(after):  # the good run, then one failure short of a warning
        status = run_once(tmp_path, src, ntfy, http)[1]
    assert status["sources"]["fh"]["error"] == says  # the app and site show this under the cinema
    assert not warnings(http)
    for _ in range(3):  # the warning, once
        run_once(tmp_path, src, ntfy, http)
    [warning] = warnings(http)
    assert warning["title"] == title and f"{after} runs in a row" in warning["message"]
    assert Store(tmp_path / "items.json").items[("fh", "a")].listed  # its last listings stay up


def test_scraper_that_breaks_during_a_run_of_no_answers_still_warns(tmp_path, http):
    src = FakeSource("fh", [["a"], SILENT, SILENT, SILENT, [], ["a"], SILENT, SILENT])
    ntfy = Ntfy(http, "t")
    for _ in range(4):
        run_once(tmp_path, src, ntfy, http)
    assert not warnings(http)
    for _ in range(4):  # empty listings: broken, not silent; then a good run starts the count again
        run_once(tmp_path, src, ntfy, http)
    [warning] = warnings(http)
    assert warning["title"] == "cinema: Fh scraper may be broken" and "4 runs in a row" in warning["message"]
    assert Store(tmp_path / "items.json").sources["fh"]["consecutive_failures"] == 2


def test_failing_source_does_not_seed_or_block_others(tmp_path, http):
    bad = FakeSource("bad", [RuntimeError("down")])
    good = FakeSource("good", [["x"]])
    store = Store(tmp_path / "items.json")
    status = runner.run([bad, good], store, Notifier(), http, status_path=tmp_path / "s.json")
    assert status["sources"]["good"]["ok"] and not status["sources"]["bad"]["ok"]
    assert not store.has_source("bad") and store.has_source("good")


def test_many_new_items_send_one_summary(tmp_path, http):
    src = FakeSource("fh", [["a"], ["a", "b", "c", "d", "e", "f", "g"]])
    ntfy = Ntfy(http, "t")
    run_once(tmp_path, src, ntfy, http)
    run_once(tmp_path, src, ntfy, http)
    assert len(http.posts) == 1
    assert http.posts[0][1]["json"]["title"] == "6 new at Fh"


def test_new_film_push_has_its_runtime_and_the_store_does_not(tmp_path, http):
    src = FakeSource("fh", [["a"], ["a", "b"]])
    ntfy = Ntfy(http, "t")

    def enrich(store):  # what ratings.update does: runtimes from ratings.json, before alerts
        for i in store.items.values():
            i.runtime = 112 if i.id == "b" else None

    run_once(tmp_path, src, ntfy, http, enrich=enrich)
    run_once(tmp_path, src, ntfy, http, enrich=enrich)
    assert http.posts[0][1]["json"]["message"] == "B · 1h 52m"
    assert "runtime" not in (tmp_path / "items.json").read_text()


def test_dry_run_writes_nothing(tmp_path, http):
    src = FakeSource("fh", [["a"]])
    run_once(tmp_path, src, Ntfy(http, "t"), http, dry_run=True)
    assert not (tmp_path / "items.json").exists()
    assert not (tmp_path / "status.json").exists()
    assert http.posts == []


def test_saved_file_is_stable_and_unicode(tmp_path, http):
    src = FakeSource("fh", [["a"]])
    store, _ = run_once(tmp_path, src, Notifier(), http)
    store.items[("fh", "a")].title = "花樣年華"
    store.save()
    text = (tmp_path / "items.json").read_text(encoding="utf-8")
    assert "花樣年華" in text
    store.save()
    assert (tmp_path / "items.json").read_text(encoding="utf-8") == text
    assert "checked" not in json.loads(text)


def test_quiet_source_records_new_items_without_alerting(tmp_path, http):
    src = FakeSource("gv", [["a"], ["a", "b"]], alerts=False)
    ntfy = Ntfy(http, "t")
    run_once(tmp_path, src, ntfy, http)
    store, status = run_once(tmp_path, src, ntfy, http)
    assert http.posts == []
    assert store.items[("gv", "b")].alert == "quiet"
    assert status["sources"]["gv"]["alerts"] is False


def test_showtimes_go_to_their_own_file_not_the_store(tmp_path, http):
    class WithTimes(FakeSource):
        def fetch(self, http):
            items = super().fetch(http)
            items[0].sessions = [screening(datetime(2099, 1, 2, 19, 30), "https://fh.example/book/2"),
                                 screening(datetime(2099, 1, 1, 16, 10), "https://fh.example/book/1", "Hall 1", "Q&A"),
                                 screening(datetime(2000, 1, 1, 16, 10), "https://fh.example/book/0")]  # past
            return items

    store = Store(tmp_path / "items.json")
    runner.run([WithTimes("fh", [["a", "b"]])], store, Notifier(), http, showtimes_path=tmp_path / "showtimes.json")
    data = json.loads((tmp_path / "showtimes.json").read_text(encoding="utf-8"))
    assert data["items"] == {"fh:a": [
        {"start": "2099-01-01T16:10", "url": "https://fh.example/book/1", "venue": "Hall 1", "note": "Q&A"},
        {"start": "2099-01-02T19:30", "url": "https://fh.example/book/2"},
    ]}
    assert "sessions" not in (tmp_path / "items.json").read_text(encoding="utf-8")


def test_lido_times_go_to_a_file_of_their_own(tmp_path, http):
    src = FakeSource("shaw", [["a"], ["a"]])
    path = tmp_path / "lido.json"

    def go(lido, dry_run=False):
        src.lido = lido
        store = Store(tmp_path / "items.json")
        runner.run([FakeSource("fh", [["x"]]), src], store, Notifier(), http, dry_run=dry_run,
                   showtimes_path=tmp_path / "showtimes.json", lido_path=path)

    go(None)  # not read this run: no file, and the app keeps its last copy
    assert not path.exists()
    late = screening(datetime(2099, 1, 2, 0, 45), "u", "IMAX") | {"night": "2099-01-01"}
    go({"dune": [late, screening(datetime(2099, 1, 1, 10, 0), "u"), screening(datetime(2099, 1, 1, 10, 0), "u", "IMAX")],
        "gone": [screening(datetime(2000, 1, 1, 10, 0), "u")]})
    assert json.loads(path.read_text(encoding="utf-8"))["items"] == {"dune": [
        {"start": "2099-01-01T10:00", "url": "u"}, {"start": "2099-01-01T10:00", "url": "u", "venue": "IMAX"}, late]}
    assert json.loads((tmp_path / "showtimes.json").read_text(encoding="utf-8"))["items"] == {}


class SaleSource(FakeSource):
    """Each batch: {id: (showing, on_sale)}."""

    def fetch(self, http):
        return [Item(source=self.key, id=i, title=i.upper(), url=f"{self.url}{i}", showing=showing, on_sale=on_sale)
                for i, (showing, on_sale) in self.batches.pop(0).items()]


def sale_pushes(http):
    return [p[1]["json"] for p in http.posts if p[1]["json"]["tags"] == ["tickets"]]


def test_coming_soon_film_going_on_sale_alerts_once(tmp_path, http):
    src = SaleSource("fh", [
        {"a": ("soon", False), "b": ("soon", True), "c": ("now", True)},  # seed: nothing sent
        {"a": ("soon", True), "b": ("soon", True), "c": ("now", True), "d": ("soon", False)},  # a on sale; d new
        {"a": ("soon", False), "b": ("soon", True), "c": ("now", True), "d": ("now", True)},  # d opens, bookable
        {"a": ("soon", True), "b": ("soon", True), "c": ("now", True), "d": ("now", True)},  # a again: once only
    ])
    ntfy = Ntfy(http, "t")
    store, _ = run_once(tmp_path, src, ntfy, http)
    assert http.posts == []
    assert [store.items[("fh", k)].sale_alert for k in "abc"] == [None, "skip", "skip"]

    store, _ = run_once(tmp_path, src, ntfy, http)
    assert [p[1]["json"]["title"] for p in http.posts] == ["New at Fh", "Tickets on sale at Fh"]
    assert sale_pushes(http)[0]["message"] == "A" and sale_pushes(http)[0]["click"] == "https://fh.example/a"
    assert store.items[("fh", "a")].sale_alert == "sent"

    store, _ = run_once(tmp_path, src, ntfy, http)
    assert sale_pushes(http)[1]["message"] == "D\nNow showing"
    assert store.items[("fh", "a")].on_sale is False

    run_once(tmp_path, src, ntfy, http)
    assert len(sale_pushes(http)) == 2


def test_on_sale_before_tracking_or_on_quiet_sources_is_silent(tmp_path, http):
    ntfy = Ntfy(http, "t")
    old = SaleSource("fh", [{"a": ("soon", None)}, {"a": ("soon", True)}])  # None: stored before on_sale existed
    quiet = SaleSource("gv", [{"b": ("soon", False)}, {"b": ("soon", True)}], alerts=False)
    for _ in range(2):
        store = Store(tmp_path / "items.json")
        runner.run([old, quiet], store, ntfy, http)
    assert http.posts == []
    assert store.items[("fh", "a")].sale_alert == "skip" and store.items[("gv", "b")].sale_alert == "skip"


def test_on_sale_alerts_share_one_push_and_retry_after_a_failed_send(tmp_path, http):
    src = SaleSource("fh", [{"a": ("soon", False), "b": ("soon", False)}] + [{"a": ("soon", True), "b": ("soon", True)}] * 2)
    ntfy = Ntfy(http, "t")
    run_once(tmp_path, src, ntfy, http)
    http.fail_posts = True
    store, _ = run_once(tmp_path, src, ntfy, http)
    assert store.items[("fh", "a")].sale_alert == "pending"
    http.fail_posts = False
    store, _ = run_once(tmp_path, src, ntfy, http)
    assert sale_pushes(http) == [{"topic": "t", "title": "Tickets on sale for 2 films", "message": "• A (Fh)\n• B (Fh)",
                                  "click": runner.site_url(), "tags": ["tickets"]}]
    assert {i.sale_alert for i in store.items.values()} == {"sent"}


def test_when_text():
    item = Item(source="fh", id="a", title="A", url="u", showing="soon")
    assert runner.when(item, None) == ""
    item.release_date = "2026-12-04"
    assert runner.when(item, None) == "Opens Fri 4 Dec"
    assert runner.when(item, [{"start": "2026-12-06T19:30"}, {"start": "2026-12-07T10:00"}]) == \
        "First screening Sun 6 Dec, 7:30 pm"
    item.showing = "now"
    assert runner.when(item, None) == "Now showing"


class TitledSource(FakeSource):
    def fetch(self, http):
        return [Item(source=self.key, id=i, title=t, url=f"{self.url}{i}") for i, t in self.batches.pop(0)]


def test_a_film_the_cinema_already_lists_under_another_id_or_format_is_not_pushed(tmp_path, http):
    src = TitledSource("shaw", [
        [("1", "Dune (Re-issue)"), ("2", "V [M]")],
        [("1", "Dune (Re-issue)"), ("2", "V [M]"), ("3", "V [CANTO]"), ("4", "Dune Part Two (Re-Issue)"),
         ("5", "Wildwood"), ("6", "Wildwood (4K)")],
        [("7", "Dune (Re-issue)"), ("4", "Dune Part Two (Re-Issue)")],  # Dune relisted under a new id
    ])
    ntfy = Ntfy(http, "t")
    for _ in range(3):
        store, _ = run_once(tmp_path, src, ntfy, http)
    alerts = {i.id: i.alert for i in store.items.values()}
    assert alerts == {"1": "seed", "2": "seed", "3": "repeat", "4": "sent", "5": "sent", "6": "repeat", "7": "repeat"}
    pushed = " ".join(json.dumps(p[1]["json"]) for p in http.posts)
    assert "Dune Part Two" in pushed and "Wildwood" in pushed
    assert "CANTO" not in pushed and "4K" not in pushed


def test_a_film_last_listed_long_ago_is_news_again(tmp_path):
    store = Store(tmp_path / "items.json")
    film = lambda id: Item(source="shaw", id=id, title="Dune (Re-issue)", url="https://shaw.example/" + id)
    store.merge("shaw", [film("1")], "2026-01-01T10:00:00+08:00")
    store.merge("shaw", [], "2026-01-20T10:00:00+08:00")  # gone
    assert store.merge("shaw", [film("2")], "2026-03-01T10:00:00+08:00")[0].alert == "repeat"  # 59 days on
    assert store.merge("shaw", [film("3")], "2026-07-01T10:00:00+08:00")[0].alert == "repeat"  # 2 still listed
    store.merge("shaw", [], "2026-07-02T10:00:00+08:00")
    assert store.merge("shaw", [film("4")], "2027-01-01T10:00:00+08:00")[0].alert == "pending"  # 184 days on


def test_a_source_that_may_list_nothing_is_not_reported_broken(tmp_path, http):
    src = FakeSource("obj", [[], [], []], alerts=False)
    src.may_be_empty = True
    ntfy = Ntfy(http, "t")
    for _ in range(3):
        _, status = run_once(tmp_path, src, ntfy, http)
    assert status["sources"]["obj"]["ok"] and http.posts == []


def test_a_first_listing_after_empty_runs_is_new_not_seeded(tmp_path, http):
    src = FakeSource("obj", [[], ["a"]], alerts=False)
    src.may_be_empty = True
    run_once(tmp_path, src, Notifier(), http)
    store, _ = run_once(tmp_path, src, Notifier(), http)
    assert store.items[("obj", "a")].alert == "quiet"
