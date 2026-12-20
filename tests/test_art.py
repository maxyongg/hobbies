"""The art beta: sagg.info and ArtRabbit scrapers, the art pass and art-live.json.

Fixture HTML is hand-written in the shape of the real pages (checked 2026-12-20), not captured."""

import json
from datetime import date

from conftest import FakeHttp

from whatson import __main__ as cli
from whatson import art
from whatson.art import Exhibition
from whatson.sources import artrabbit, sagg
from whatson.store import Store

TODAY = date(2026, 12, 20)
NOW = "2026-12-20T20:00:00+08:00"


def test_date_ranges_in_every_form_the_sites_use():
    assert art.date_range("16 Oct 2026 - 31 Jan 2027") == ("2026-10-16", "2027-01-31")
    assert art.date_range("24 Oct - 29 Dec 2026, Whitestone") == ("2026-10-24", "2026-12-29")
    assert art.date_range("1 - 31 Dec 2026") == ("2026-12-01", "2026-12-31")
    assert art.date_range("20 Dec - 5 Jan 2027") == ("2026-12-20", "2027-01-05")
    assert art.date_range("05 Sep 2026 – 10 Jan 2027") == ("2026-09-05", "2027-01-10")
    assert art.date_range("21 Jan 2027") == ("2027-01-21", "2027-01-21")
    assert art.date_range("Ongoing") is None


def test_museums_by_name_but_not_by_a_shared_word():
    m = art.MUSEUMS
    assert art.is_museum("Esplanade - Theatres on the Bay", m)
    assert art.is_museum("NUS Museum", m)
    assert art.is_museum("ArtScience Museum", m)
    assert art.is_museum("Asian Civilisations Museum", m)
    assert art.is_museum("Lee Kong Chian Natural History Museum NUS", m)
    assert art.is_museum("Singapore Chinese Cultural Centre (SCCC)", m)
    assert not art.is_museum("New Art Museum Singapore", m)
    assert not art.is_museum("Whitestone Gallery - New Art Museum", m)
    assert not art.is_museum("Marina Bay Sands", m)
    assert not art.is_museum("Yeo Workshop", m)
    assert not art.is_museum(None, m)


def sagg_card(slug, title, line, img="https://sagg.info/wp-content/uploads/2026/12/pic-300x212.jpg"):
    return f"""
    <div class="st-category-wrapper post-627 page" id="post-1">
      <div class="post-thumbnail hover-thumb"><span class="had-thumb">
        <a href="https://sagg.info/event/{slug}/" rel="bookmark"><img src="{img}" width="300" height="212"></a></span></div>
      <div class="post-content">
        <h2 class="post-title"><a href="https://sagg.info/event/{slug}/">{title}</a></h2>
        <div class="post-excerpt"><p>{line}</p></div>
      </div>
    </div>"""


SAGG_LIST = "<div class='post-entry'><div class='row'>" + "".join([
    sagg_card("bao-vuong", "Bao Vuong: Different Crossings, Same Horizon", "16 Jan - 27 Feb 2027, Richard Koh Fine Art"),
    sagg_card("accumulations", "Accumulations", "1 - 31 Dec 2026, n/a"),
    sagg_card("deep-cuts", "DEEP CUTS", "17 Jan 2025 - 31 Dec 2026, NUS Museum, NUS Centre For the Arts (CFA)"),
    sagg_card("gardens-online", "Gardens by The Heart 2 - Online Exhibition", "10 Dec 2026 - 10 Jan 2027, One East Asia"),
    sagg_card("over", "Already Over", "1 - 19 Dec 2026, Some Gallery"),
]) + "</div></div>"


def test_sagg_listing():
    items = {i.id: i for i in sagg.parse_list(SAGG_LIST, TODAY)}
    assert sorted(items) == ["accumulations", "bao-vuong", "deep-cuts"]  # online and closed shows left out
    bao = items["bao-vuong"]
    assert (bao.title, bao.opens, bao.closes, bao.showing) == (
        "Bao Vuong: Different Crossings, Same Horizon", "2027-01-16", "2027-02-27", "soon")
    assert bao.organiser == "Richard Koh Fine Art"
    assert bao.url == "https://sagg.info/event/bao-vuong/"
    assert bao.thumb.endswith("/pic-300x212.jpg") and bao.poster.endswith("/pic.jpg")
    assert items["accumulations"].organiser is None  # "n/a"
    assert items["deep-cuts"].organiser == "NUS Museum, NUS Centre For the Arts (CFA)"
    assert items["deep-cuts"].showing == "now"


def test_sagg_exhibition_page():
    page = """<div class="page-content content">
      <div><img src="https://sagg.info/wp-content/uploads/2026/12/Bao-Vuong.jpg">
        <p class="event-img-caption">BAO VUONG, Where The Ashes Go To Rest III, 2026.</p></div>
      <p><em>Different Crossings, Same Horizon</em> is an exhibition by Bao Vuong.</p>
      <p>It runs from 16 January to 27 February 2027.</p>
      <p><strong>Venue:</strong> Richard Koh Fine Art, Blk 47 Malan Road #01-26 Gillman Barracks Singapore 109444</p>
      <p><strong>When:</strong> 16 Jan - 27 Feb 2027, 11am - 7pm Tuesday to Saturday</p>
      <p><strong>By:</strong> <a href="https://sagg.info/venue/162">Richard Koh Fine Art</a></p>
    </div>"""
    assert sagg.parse_details(page) == {
        "address": "Richard Koh Fine Art, Blk 47 Malan Road #01-26 Gillman Barracks Singapore 109444",
        "hours": "11am - 7pm Tuesday to Saturday",
        "summary": "Different Crossings, Same Horizon is an exhibition by Bao Vuong. It runs from 16 January to 27 February 2027.",
    }
    # Dates only: no hours.
    assert "hours" not in sagg.parse_details("<div class='page-content'><p><strong>When:</strong> 15 Jan - 23 May 2027,</p></div>")
    long = "One sentence here. " * 40
    assert sagg.shorten(long).endswith("here.") and len(sagg.shorten(long)) <= sagg.SUMMARY


def test_sagg_museum_list():
    page = """<table><tr><td><strong><a href="https://sagg.info/venue/36">Singapore Art Museum (SAM)</a></strong></td>
      <td><strong><a href="https://sagg.info/venue/9">Peranakan Museum</a></strong></td></tr></table>"""
    assert sagg.museum_names(page) == {"Singapore Art Museum (SAM)", "Peranakan Museum"}


def ar_card(slug, title, dates, place, kind="Exhibition", city="Singapore, Singapore", extra=""):
    return f"""
    <article class="m_listing-item m_col-item" data-ident="1">
      <a class="m_listing-link" href="/events/{slug}">
        <div class="m_listing-image"><picture>
          <source type="image/webp" srcset="//img.artrabbit.com/events/{slug}/images/a/350x294/image-1.webp 350w, //img.artrabbit.com/events/{slug}/images/b/680x571/image-1.webp 680w">
          <source srcset="//img.artrabbit.com/events/{slug}/images/a/350x294/image-1.jpg 350w, //img.artrabbit.com/events/{slug}/images/c/420x353/image-1.jpg 420w,//img.artrabbit.com/events/{slug}/images/d/680x571/image-1.jpg 680w,//img.artrabbit.com/events/{slug}/images/e/994x836/image-1.jpg 994w">
          <img alt="{title}" src="//img.artrabbit.com/events/{slug}/images/a/350x294/image-1.jpg"></picture></div>
        <div class="m_listing-text">
          <p class="b_categorical-heading">{kind}</p>
          {extra}
          <p class="b_small-heading mod--primary">{title}</p>
          <p class="b_small-heading mod--colour">{dates}</p>
          <p class="b_instructional-text mod--large">{place}</p>
          <p class="b_instructional-text mod--large">{city}</p>
        </div>
      </a>
    </article>"""


def test_artrabbit_listing():
    page = "".join([
        ar_card("love-can-happen-anywhere", "Love Can Happen Anywhere", "24 Oct 2026 – 29 Dec 2026", "Whitestone Gallery Singapore",
                extra='<p class="b_ending-alert mod--last-chance">last chance</p>'),
        ar_card("francis-poon", "Francis Poon Solo Exhibition", "21 Jan 2027 – 02 Oct 2027", "Baroque House Art Gallery",
                extra=""),
        ar_card("vac-show", "Transport Culture", "18 Dec 2026 – 31 Dec 2026", "Visual Arts Centre Singapore | Dhoby Ghaut"),
        ar_card("a-talk", "Artist Talk", "22 Dec 2026 – 22 Dec 2026", "NUS Museum", kind="Talk"),
        ar_card("elsewhere", "Elsewhere", "01 Dec 2026 – 31 Jan 2027", "A Gallery", city="Kuala Lumpur, Malaysia"),
        ar_card("closed", "Closed", "01 Nov 2026 – 19 Dec 2026", "A Gallery"),
    ]).replace('<p class="b_small-heading mod--colour">21 Jan 2027 – 02 Oct 2027</p>',
               '<p class="b_small-heading mod--colour">21 Jan 2027 – 02 Oct 2027</p>'
               '<p class="b_small-heading b_highlight">Opening: 22 Jan 2027, 19:00</p>')
    items = {i.id: i for i in artrabbit.parse_list(page, TODAY)}
    assert sorted(items) == ["francis-poon", "love-can-happen-anywhere", "vac-show"]
    love = items["love-can-happen-anywhere"]
    assert (love.title, love.opens, love.closes, love.showing, love.venue) == (
        "Love Can Happen Anywhere", "2026-10-24", "2026-12-29", "now", "Whitestone Gallery Singapore")
    assert love.url == "https://www.artrabbit.com/events/love-can-happen-anywhere"
    assert love.thumb is None and love.poster is None  # img.artrabbit.com refuses other sites (403)
    assert items["francis-poon"].opening == "2027-01-22T19:00"
    assert items["francis-poon"].showing == "soon"
    assert items["vac-show"].venue == "Visual Arts Centre Singapore"


def test_artrabbit_follows_page_links(monkeypatch):
    base = artrabbit.BASE
    show = ar_card("{}", "Show {}", "01 Jan 2099 – 31 Dec 2099", "A Gallery")
    http = FakeHttp({
        f"{base}/all-shows/singapore/current": show.replace("{}", "a") + '<a href="?page=2">2</a>',
        f"{base}/all-shows/singapore/current?page=2": show.replace("{}", "b") + '<a href="?page=1">1</a>',
        f"{base}/all-shows/singapore/upcoming": show.replace("{}", "c"),
    })
    assert sorted(i.id for i in artrabbit.ArtRabbit().fetch(http)) == ["a", "b", "c"]
    assert f"{base}/all-shows/singapore/upcoming?page=2" not in http.gets


def test_sagg_fetch_reads_both_lists_and_the_museums(http):
    later = SAGG_LIST.replace("2026", "2098").replace("2027", "2099")
    http.routes = {
        "https://sagg.info/events/?event_type=exhibition": later,
        "https://sagg.info/events/?event_range=upcoming": sagg_card("new-one", "New One", "1 - 31 Jan 2099, Peranakan Museum"),
        "https://sagg.info/venues/?venue_type=Museum": '<strong><a href="https://sagg.info/venue/9">Peranakan Museum</a></strong>',
    }
    src = sagg.Sagg()
    assert sorted(i.id for i in src.fetch(http)) == ["accumulations", "bao-vuong", "deep-cuts", "new-one", "over"]
    assert src.museums == {"Peranakan Museum"}


# --- The art pass ----------------------------------------------------------------------------

def ex(source, id, title, closes="2099-01-31", opens="2026-12-01", **kw):
    return Exhibition(source=source, id=id, title=title, url=f"https://{source}.example/{id}",
                      opens=opens, closes=closes, showing="now", **kw)


class FakeArtSource:
    alerts = False

    def __init__(self, key, batches, pages=None):
        self.key, self.name, self.url = key, key.title(), f"https://{key}.example/"
        self.batches = list(batches)
        self.pages = pages
        self.read = []

    def fetch(self, http):
        batch = self.batches.pop(0)
        if isinstance(batch, Exception):
            raise batch
        return [ex(self.key, *b) if isinstance(b, tuple) else ex(self.key, b, b.title()) for b in batch]


class WithPages(FakeArtSource):
    def details(self, http, item):
        if item.id == "broken":
            raise RuntimeError("HTTP 500")
        self.read.append(item.id)
        item.summary = f"About {item.title}."


def art_run(tmp_path, sources, now=NOW, **kw):
    store = Store(tmp_path / "art.json", Exhibition)
    status = art.run(sources, store, FakeHttp(), now=now, live_path=tmp_path / "art-live.json", **kw)
    return Store(tmp_path / "art.json", Exhibition), status


def test_first_run_seeds_then_new_shows_are_quiet_and_never_alert(tmp_path):
    src = FakeArtSource("sagg", [["a"], ["a", "b"]])
    store, _ = art_run(tmp_path, [src])
    assert store.items[("sagg", "a")].alert == "seed"
    store, _ = art_run(tmp_path, [src], now="2026-12-21T08:00:00+08:00")
    assert store.items[("sagg", "b")].alert == "quiet"
    assert not store.pending()
    live = json.loads((tmp_path / "art-live.json").read_text())
    assert [(s["id"], s.get("new", False)) for s in live["shows"]] == [("sagg:a", False), ("sagg:b", True)]


def test_a_failing_source_is_down_after_two_runs_and_the_other_carries_on(tmp_path):
    bad = FakeArtSource("sagg", [["a"], RuntimeError("HTTP 403"), RuntimeError("HTTP 403")])
    good = FakeArtSource("artrabbit", [["x"], ["x"], ["x"]])
    art_run(tmp_path, [bad, good])
    _, status = art_run(tmp_path, [bad, good])
    assert status["sources"]["sagg"]["ok"] is False and status["sources"]["sagg"]["down"] is False
    store, status = art_run(tmp_path, [bad, good])
    assert status["sources"]["sagg"]["down"] is True
    assert status["sources"]["sagg"]["error"] == "RuntimeError: HTTP 403"
    assert status["sources"]["artrabbit"]["ok"] is True
    assert store.items[("sagg", "a")].listed  # a failed fetch doesn't unlist anything


def test_a_source_with_no_new_show_for_three_weeks_is_stale(tmp_path):
    src = FakeArtSource("sagg", [["a"], ["a"], ["a"]])
    art_run(tmp_path, [src], now="2026-12-01T08:00:00+08:00")
    _, status = art_run(tmp_path, [src], now="2026-12-20T08:00:00+08:00")
    assert status["sources"]["sagg"]["stale"] is False
    _, status = art_run(tmp_path, [src], now="2026-12-23T08:00:00+08:00")
    assert status["sources"]["sagg"]["stale"] is True


def test_exhibition_pages_are_read_a_few_per_run_and_retried(tmp_path):
    src = WithPages("sagg", [["broken", "a", "b"], ["broken", "a", "b"]])
    store, _ = art_run(tmp_path, [src], details_per_run=2)
    done = {i.id for i in store.items.values() if i.details}
    assert len(done) == 1 and len(src.read) == 1  # two tried: one read, "broken" failed
    store, _ = art_run(tmp_path, [src], details_per_run=2)
    assert {i.id for i in store.items.values() if i.details} == {"a", "b"}
    assert store.items[("sagg", "a")].summary == "About A."
    assert not store.items[("sagg", "broken")].details


def test_a_dry_run_writes_nothing(tmp_path):
    src = FakeArtSource("sagg", [["a"]])
    art_run(tmp_path, [src], dry_run=True)
    assert not (tmp_path / "art.json").exists() and not (tmp_path / "art-live.json").exists()


def test_page_details_survive_the_next_listing(tmp_path):
    src = WithPages("sagg", [["a"], ["a"]])
    art_run(tmp_path, [src])
    store, _ = art_run(tmp_path, [src])
    assert store.items[("sagg", "a")].summary == "About A."


def test_one_show_listed_by_both_sources(tmp_path):
    store = Store(tmp_path / "art.json", Exhibition)
    store.merge("artrabbit", [ex("artrabbit", "love", "Love Can Happen Anywhere", closes="2099-12-29",
                                 venue="Whitestone Gallery Singapore", thumb="ar.jpg")], "2026-12-01T08:00:00+08:00", alert="seed")
    store.merge("sagg", [ex("sagg", "ai-and-aiko", "Ai and Aiko: Love Can Happen Anywhere", closes="2099-12-29",
                            organiser="Whitestone Gallery - New Art Museum", summary="First solo show.", thumb="sagg.jpg"),
                         ex("sagg", "lets-imagine", "Let’s Imagine the World Together", closes="2099-09-26"),
                         ex("sagg", "other", "Love", closes="2099-12-29")], "2026-12-15T08:00:00+08:00", alert="quiet")
    store.merge("artrabbit", [ex("artrabbit", "love", "Love Can Happen Anywhere", closes="2099-12-29"),
                              ex("artrabbit", "lets-imagine", "Lets Imagine the World Together", closes="2099-09-27",
                                 poster="https://img.artrabbit.com/x.jpg", thumb="https://img.artrabbit.com/x-small.jpg")],
                "2026-12-15T08:00:00+08:00", alert="quiet")
    shows = {s["id"]: s for s in art.shows(store, NOW)}
    assert sorted(shows) == ["artrabbit:love", "sagg:lets-imagine", "sagg:other"]  # "Love" alone is too short to match
    love = shows["artrabbit:love"]
    assert love["keys"] == ["sagg:ai-and-aiko", "artrabbit:love"]  # sagg first, but the first seen keeps the id
    assert love["title"] == "Ai and Aiko: Love Can Happen Anywhere"
    assert love["venue"] == "Whitestone Gallery Singapore" and love["summary"] == "First solo show."
    assert love["thumb"] == "sagg.jpg"
    assert "image" not in shows["sagg:lets-imagine"]
    assert love["new"] is False  # ArtRabbit listed it on its first run
    assert [link["source"] for link in love["links"]] == ["sagg", "artrabbit"]
    assert shows["sagg:lets-imagine"]["keys"] == ["sagg:lets-imagine", "artrabbit:lets-imagine"]
    assert shows["sagg:lets-imagine"]["new"] is True


def test_same_show_other_titles_and_dates():
    # Real pairs from 2026-12-20 that the first rule missed.
    assert art.same_show(ex("sagg", "s", "Singular Season by Loi Cai Xiang", opens="2026-12-11", closes="2027-01-03"),
                         ex("artrabbit", "a", "Singular Season : A Feature of New Works by Loi Cai Xiang",
                            opens="2026-12-11", closes="2027-01-03", venue="gajah gallery"))
    assert art.same_show(ex("sagg", "s", "Listening to Architecture: The Gallery’s Histories and Transformations",
                            opens="2017-06-30", closes="2026-12-31", organiser="National Gallery Singapore"),
                         ex("artrabbit", "a", "Listening to Architecture: The Gallery’s Histories and Transformations",
                            opens="2025-06-01", closes="2030-04-03", venue="National Gallery Singapore"))
    # The same title at another place, and a shared first part with other dates, are other shows.
    assert not art.same_show(ex("sagg", "s", "Present-Tense", opens="2026-08-21", closes="2027-01-03", organiser="Esplanade"),
                             ex("artrabbit", "a", "Present Tense", opens="2027-01-14", closes="2027-07-14",
                                venue="Singapore Art Museum (SAM)"))
    assert not art.same_show(ex("sagg", "s", "Lost & Found: How We Remember", opens="2026-11-27", closes="2027-04-18"),
                             ex("artrabbit", "a", "Lost & Found: Sea Chanty Project", opens="2026-06-15", closes="2026-12-31"))
    assert not art.same_show(ex("sagg", "s", "Solo Exhibition: Vulnerable", opens="2027-01-21", closes="2027-02-20"),
                             ex("artrabbit", "a", "Solo Exhibition: No Superhero", opens="2027-01-21", closes="2027-02-21"))


def test_closed_and_long_gone_shows_drop_out(tmp_path):
    store = Store(tmp_path / "art.json", Exhibition)
    store.merge("sagg", [ex("sagg", "closed", "Closed Show", closes="2026-12-19"),
                         ex("sagg", "gone-new", "Gone But New", closes="2099-01-01"),
                         ex("sagg", "gone-old", "Gone And Old", closes="2099-01-01")], "2026-11-01T08:00:00+08:00", alert="quiet")
    store.items[("sagg", "gone-new")].first_seen = "2026-12-10T08:00:00+08:00"
    store.merge("sagg", [ex("sagg", "closed", "Closed Show", closes="2026-12-19")], NOW, alert="quiet")
    assert [s["id"] for s in art.shows(store, NOW)] == ["sagg:gone-new"]


def test_the_films_store_file_is_unchanged_by_the_item_class_option(tmp_path):
    original = (cli.ROOT / "data" / "items.json").read_bytes()
    store = Store(cli.ROOT / "data" / "items.json")
    store.path = tmp_path / "items.json"
    store.save()
    assert store.path.read_bytes() == original


def test_exhibitions_round_trip_through_the_store(tmp_path):
    store = Store(tmp_path / "art.json", Exhibition)
    store.merge("artrabbit", [ex("artrabbit", "a", "A Show", opening="2027-01-22T19:00", kind="museum")], NOW, alert="seed")
    store.save()
    again = Store(tmp_path / "art.json", Exhibition).items[("artrabbit", "a")]
    assert isinstance(again, Exhibition)
    assert (again.opening, again.kind, again.type) == ("2027-01-22T19:00", "museum", "exhibition")


def test_the_art_pass_cannot_break_the_run(tmp_path, monkeypatch):
    monkeypatch.setattr(art, "run", lambda *a, **k: (_ for _ in ()).throw(RuntimeError("bug")))
    assert art.run_safely(FakeHttp(), tmp_path, sources=[]) is None


def test_the_cli_runs_art_alone_without_the_films(tmp_path, monkeypatch):
    calls = []
    monkeypatch.setattr(art, "run_safely", lambda http, data_dir, dry_run=False, sources=None: calls.append(
        (data_dir, dry_run, [s.key for s in sources])))
    monkeypatch.setattr(cli.runner, "run", lambda *a, **k: (_ for _ in ()).throw(AssertionError("films ran")))
    assert cli.main(["run", "--dry-run", "--source", "sagg", "--data", str(tmp_path / "items.json")]) == 0
    assert calls == [(tmp_path, True, ["sagg"])]
