from datetime import date, datetime, timedelta, timezone

import pytest
import requests

from conftest import FakeResponse
from whatson.http import Blocked, Http, bot_check
from whatson.models import SGT, Item
from whatson.sources import SourceError, afa, filmhouse
from whatson.sources.afa import AsianFilmArchive, film_id
from whatson.sources.filmhouse import Filmhouse
from whatson.sources.gv import GoldenVillage
from whatson.sources.html import get_pages, harvest_links
from whatson.sources.sfs import items_from_events
from whatson.sources.shaw import Shaw, hall, lido_day, lido_times, movie_id

def test_afa_film_id_strips_repeat_suffix_but_keeps_year():
    assert film_id("hush-2016") == "hush-2016"
    assert film_id("hush-2016-1") == "hush-2016"
    assert film_id("hush-2016-1-2") == "hush-2016"
    assert film_id("hush-2016-reciprocal") == "hush-2016-reciprocal"
    assert film_id("2046-2004") == "2046-2004"


def test_afa_rest_merges_repeat_screenings(http):
    # Field names as returned by /wp-json/wp/v2/mep_events?_fields=...
    base = "https://asianfilmarchive.org"
    http.routes[f"{base}/wp-json/wp/v2/mep_events"] = [
        {"slug": "hush-2016-1", "title": {"rendered": "[SOLD OUT] Hush &#8211; Encore"},
         "link": f"{base}/event-calendar/hush-2016-1/",
         "class_list": ["post-1", "mep_events", "tag-singapore-international-film-festival", "mep_cat-screening"],
         "yoast_head_json": {"og_image": [{"url": "https://x/p.jpg"}]}},
        {"slug": "hush-2016", "title": {"rendered": "Hush"}, "link": f"{base}/event-calendar/hush-2016/"},
        {"slug": "mother-2009", "title": {"rendered": "<em>Mother</em>"}, "link": f"{base}/event-calendar/mother-2009/"},
    ]
    items = AsianFilmArchive().fetch(http)
    assert [(i.id, i.title) for i in items] == [("hush-2016", "Hush – Encore"), ("mother-2009", "Mother")]
    assert items[0].tags == ["Screening", "Singapore international film festival"]
    assert "event_informations.event_start_datetime" in afa.FIELDS
    assert items[0].poster == "https://x/p.jpg"
    assert all(i.on_sale for i in items)  # AFA sells tickets on the event page from the start


def test_afa_leaves_out_talks_and_programme_pages(http):
    base = "https://asianfilmarchive.org"

    def post(slug, title, *cats):
        return {"slug": slug, "title": {"rendered": title}, "link": f"{base}/event-calendar/{slug}/",
                "class_list": ["mep_events", *(f"mep_cat-{c}" for c in cats)]}

    http.routes[f"{base}/wp-json/wp/v2/mep_events"] = [
        post("talk-amoy", "[TALK] Amoy-dialect Cinema", "talks"),
        post("past-time", "Past Time", "programme"),
        post("sgiff-landmark", "Singapore International Film Festival 2026 – Landmark", "partner-programme"),
        post("hush-2016", "Hush", "screening", "talks"),  # a screening with a talk after it
        post("mother-2009", "Mother"),  # no category: kept
    ]
    assert [i.id for i in AsianFilmArchive().fetch(http)] == ["hush-2016", "mother-2009"]


def test_afa_falls_back_to_listing_pages(http):
    base = "https://asianfilmarchive.org"
    http.routes[f"{base}/whatson/"] = """
      <a href="/event-calendar/hush-2016/"><img src="/p.jpg" alt="Hush"></a>
      <a href="/event-calendar/hush-2016/">Buy Tickets</a>
      <a href="/event-calendar/talk-amoy/">[TALK] Amoy-dialect Cinema</a>
      <a href="https://asianfilmarchive.org/event-calendar/hush-2016-2/">Hush</a>
      <a href="/about/">About</a>"""
    items = AsianFilmArchive().fetch(http)
    assert [(i.id, i.title, i.poster) for i in items] == [("hush-2016", "Hush", f"{base}/p.jpg")]


# SiteGround's stand-in page, shaped like the one AFA served GitHub's servers on 2026-12-20.
SG_CAPTCHA = ('<html><head><link rel="icon" href="data:;"><meta http-equiv="refresh" '
              'content="0;/.well-known/sgcaptcha/?r=%2Fwp-json%2Fwp%2Fv2%2Fmep_events"></head></html>')


def test_afa_stops_at_a_bot_check_instead_of_trying_its_other_pages(http):
    base = "https://asianfilmarchive.org"
    http.routes[f"{base}/wp-json/wp/v2/mep_events"] = FakeResponse(SG_CAPTCHA, url=f"{base}/wp-json/wp/v2/mep_events")
    http.routes[f"{base}/whatson/"] = '<a href="/event-calendar/hush-2016/">Hush</a>'
    with pytest.raises(SourceError) as e:
        AsianFilmArchive().fetch(http)
    assert e.value.kind == "blocked" and "bot check (SiteGround)" in str(e.value)
    assert http.gets == [f"{base}/wp-json/wp/v2/mep_events"]  # the listing pages weren't asked


def test_listing_pages_that_dont_answer_are_unreachable_not_broken(http):
    def down(params):
        raise requests.ConnectTimeout("timed out")

    urls = ["https://a.example/1", "https://a.example/2"]
    http.routes.update({u: down for u in urls})
    with pytest.raises(requests.ConnectTimeout):
        get_pages(http, urls)
    http.routes[urls[1]] = "<p>fine</p>"
    assert get_pages(http, urls) == [(urls[1], "<p>fine</p>")]


def test_bot_checks_are_recognised():
    class R:
        def __init__(self, text="", url="https://x.example/", headers=None):
            self.text, self.url, self.headers = text, url, headers or {}

    assert bot_check(R(SG_CAPTCHA)) == "SiteGround"
    assert bot_check(R(url="https://x.example/.well-known/sgcaptcha/?r=%2F")) == "SiteGround"
    assert bot_check(R("<script src='/_Incapsula_Resource?x=1'></script>")) == "Incapsula"
    assert bot_check(R(headers={"cf-mitigated": "challenge"})) == "Cloudflare"
    assert bot_check(R("<html><body>Films</body></html>")) is None
    with pytest.raises(Blocked):
        Http.json(R(SG_CAPTCHA))


def test_filmhouse_reads_film_cards_and_tags_coming_soon(http):
    # Shaped like the live listing: bare poster links to http://filmhouse.sg/film/<id>/<slug>,
    # title in the card next to it, plus per-showtime "Book" links.
    def card(fid, slug, title):
        return f"""<div class="film"><a href="http://filmhouse.sg/film/{fid}/{slug}"><img src="https://cdn/{fid}.jpg"></a>
                   <div class="info"><h2>{title}</h2><a href="/filmhouse-singapore/booknow/1{fid}">Book 4:10 pm</a></div></div>"""

    base = "https://filmhouse.sg"
    http.routes[f"{base}/films/"] = "<nav><a href='/films'>All Films</a></nav>" + card(220, "fjord", "Fjord") + \
        card(232, "amlie-25th-anniversary", "Amélie (25th Anniversary)")
    http.routes[f"{base}/films/coming-soon/"] = card(232, "amlie-25th-anniversary", "Amélie (25th Anniversary)")
    items = {i.id: i for i in Filmhouse().fetch(http)}
    assert {k: (v.title, v.tags) for k, v in items.items()} == {
        "220": ("Fjord", []),
        "232": ("Amélie (25th Anniversary)", ["Coming soon"]),
    }
    assert items["220"].url == f"{base}/film/220/fjord"
    assert items["220"].poster == "https://cdn/220.jpg"
    assert items["232"].on_sale is False  # coming soon, no screenings listed yet


def test_status_label_in_the_title_spot_is_not_the_title(http):
    http.routes["https://filmhouse.sg/films/"] = """<div class="jacro-event">
      <a href="/film/270/i-play-rocky"><img src="/p.jpg"></a><div class="info"><h2>Coming Soon</h2></div></div>"""
    items = Filmhouse().fetch(http)
    assert [i.title for i in items] == ["I Play Rocky"]


def test_filmhouse_falls_back_to_slug_title(http):
    http.routes["https://filmhouse.sg/films/"] = '<a href="/film/245/godzilla-minus-zero"><img src="/p.jpg"></a>'
    [item] = Filmhouse().fetch(http)
    assert (item.id, item.title) == ("245", "Godzilla Minus Zero")


def test_shaw_movie_id_prefers_numeric_segment():
    assert movie_id("https://www.shaw.sg/movie-details/12345/some-title") == "12345"


def test_shaw_reads_movie_links_and_skips_tabs():
    html = """
      <a href="/movie/coming-soon">Coming Soon</a>
      <div><div><a href="/movie-details/12345"><span>NEW RELEASE</span><picture>
             <img data-src="/img/w.jpg" alt="Wicked"></picture></a></div>
           <div><div><h3>Wicked</h3></div><a href="/movie-details/12345"><button>BUY</button></a>
           <span>A witch's story.</span><a href="/movie-details/12345">(Details)</a></div></div>
      <div><a href="/movie-details/678"><span>ADVANCE SALES</span><img alt="Dune: Part Two"></a>
           <h3>Dune: Part Two</h3></div>"""
    found = {}
    Shaw().items_from_html(html, found, tag="Advance Sales")
    assert {k: (v.title, v.tags, v.on_sale) for k, v in found.items()} == {
        "12345": ("Wicked", ["Advance Sales"], True),
        "678": ("Dune: Part Two", ["Advance Sales"], True),
    }
    soon = '<div><a href="/movie-details/900"><img alt="Later"></a><h3>Later</h3></div>'
    Shaw().items_from_html(soon, found, tag="Coming Soon")
    Shaw().items_from_html(soon, found)  # the untagged first page doesn't change it
    assert (found["900"].showing, found["900"].on_sale) == ("soon", False)
    assert found["12345"].poster == "https://shaw.sg/img/w.jpg"


def test_shaw_unwraps_gumlet_posters():
    html = """<div><a href="/movie-details/1377"><img alt="X"
        src="https://shawsgqk.gumlet.io/fetch/https://snow-shaw-cdn.azureedge.net/prd/content/images/movie/default/en-sg/1377-Poster-1784273656234?w=145&amp;dpr=1.3"></a>
        <h3>X</h3></div>"""
    found = {}
    Shaw().items_from_html(html, found)
    assert found["1377"].poster == ("https://snow-shaw-cdn.azureedge.net/prd/content/images/movie/default/en-sg/"
                                    "1377-Poster-1784273656234")


def test_harvest_ignores_other_hosts_and_button_text():
    html = '<a href="https://other.example/films/x/">X</a><a href="/films/y/">Book now</a>'
    assert harvest_links(html, "https://filmhouse.sg/films/", r"^/films/") == [
        {"url": "https://filmhouse.sg/films/y/", "title": "", "poster": None}]


def test_harvest_prefers_heading_over_whole_card_text():
    html = """<a href="/films/x/"><img src="/x.jpg" alt="Poster for X"><h3>X</h3>
              <p>A long synopsis about the film that goes on.</p></a>"""
    [link] = harvest_links(html, "https://filmhouse.sg/films/", r"^/films/")
    assert (link["title"], link["poster"]) == ("X", "https://filmhouse.sg/x.jpg")


def test_afa_drops_past_screenings_and_sets_showing(http, monkeypatch):
    monkeypatch.setattr(afa, "now", lambda: datetime(2026, 10, 29, 12, 0))
    base = "https://asianfilmarchive.org"

    def ev(slug, start, end):
        return {"slug": slug, "title": {"rendered": slug}, "link": f"{base}/event-calendar/{slug}/",
                "event_informations": {"event_start_datetime": [start], "event_expire_datetime": [end]}}

    http.routes[f"{base}/wp-json/wp/v2/mep_events"] = [
        ev("past-2001", "2026-10-25 13:30:00", "2026-10-25 15:00:00"),
        ev("tonight-2002", "2026-10-29 19:00:00", "2026-10-29 21:00:00"),
        ev("later-2003", "2026-11-20 19:00:00", "2026-11-20 21:00:00"),
        ev("repeat-2004-1", "2026-11-25 19:00:00", "2026-11-25 21:00:00"),
        ev("repeat-2004", "2026-10-30 19:00:00", "2026-10-30 21:00:00"),
        {"slug": "undated-2005", "title": {"rendered": "Undated"}, "link": f"{base}/event-calendar/undated-2005/"},
    ]
    items = {i.id: i.showing for i in AsianFilmArchive().fetch(http)}
    assert items == {"tonight-2002": "now", "later-2003": "soon", "repeat-2004": "now", "undated-2005": None}


def test_gv_lists_and_titles(http):
    # Field names as returned by POST www.gv.com.sg/.gv-api/{nowshowing,advancesales,comingsoon}.
    gv_base = "https://www.gv.com.sg/.gv-api"
    http.routes[f"{gv_base}/nowshowing"] = {"success": True, "data": [
        {"filmCd": "7509", "filmTitle": "LOOK BACK *", "imageLink": "https://media/img7509.jpg",
         "language": "Japanese", "rating": "PG", "type": "Single"},
        {"filmCd": "4510", "filmTitle": "Godzilla Minus Zero *", "language": "Japanese", "rating": "PG13", "type": "Single"},
    ]}
    http.routes[f"{gv_base}/advancesales"] = {"success": True, "data": [
        {"filmCd": "4510", "filmTitle": "Godzilla Minus Zero *", "type": "Single"},
    ]}
    http.routes[f"{gv_base}/comingsoon"] = {"success": True, "data": [
        {"filmCd": "4512", "filmTitle": "(Hindi) Ramayana: Rise Of A Legend *", "language": "Hindi",
         "rating": "Rating to be Advised", "type": "Group"},
    ]}
    items = {i.id: i for i in GoldenVillage().fetch(http)}
    assert {k: (v.title, v.showing, v.tags) for k, v in items.items()} == {
        "7509": ("Look Back", "now", ["Japanese", "PG"]),
        "4510": ("Godzilla Minus Zero", "now", ["Japanese", "PG13"]),
        "4512": ("Ramayana: Rise Of A Legend (Hindi)", "soon", ["Hindi"]),
    }
    assert {k: v.on_sale for k, v in items.items()} == {"7509": True, "4510": True, "4512": False}
    assert items["7509"].url == "https://www.gv.com.sg/GVMovieDetails#/movie/7509"
    assert items["4512"].url == "https://www.gv.com.sg/GVGroupSynopsis#/group/4512"
    assert GoldenVillage.alerts is False



def test_sfs_events_to_films():
    # Shaped like api.eventive.org/event_buckets/<id>/events?upcoming_only=true
    def ev(start, name, film_id, film_name):
        return {"start_time": start, "name": name,
                "films": [{"id": film_id, "name": film_name, "poster_image": f"https://static/{film_id}.jpg"}]}

    events = [
        ev("2026-10-30T11:30:00.000Z", "SFS Somerset: The Old Man and His Car", "f1", "The Old Man and His Car"),
        ev("2026-11-21T11:30:00.000Z", "SFS Somerset: A Wicked Tale (with Q&A)", "f2", "A Wicked Tale"),
        ev("2026-11-07T08:00:00.000Z", "SFS Spotlight: Roman Holiday (Members-Only)", "f3", "Roman Holiday"),
        ev("2026-11-08T11:30:00.000Z", "SFS Somerset: The Old Man and His Car", "f1", "The Old Man and His Car"),
    ]
    items = {i.id: i for i in items_from_events(events, datetime(2026, 10, 29, 12, tzinfo=timezone.utc))}
    assert {k: (v.title, v.showing, v.tags) for k, v in items.items()} == {
        "f1": ("The Old Man and His Car", "now", ["SFS Somerset"]),
        "f2": ("A Wicked Tale", "soon", ["SFS Somerset"]),
        "f3": ("Roman Holiday", "soon", ["SFS Spotlight"]),
    }
    assert items["f1"].url == "https://events.singaporefilmsociety.com/films/f1"
    assert all(i.on_sale for i in items.values())


def test_poster_skips_placeholder_and_uses_picture_source():
    # Shaw swaps a failed poster for /assets/images/noimage.png; the real one stays in <source srcset>.
    html = """<div><a href="/movie-details/1"><picture>
        <source media="(max-width: 480px)" srcset="https://cdn/1-Poster?w=100&amp;dpr=1.3" type="png">
        <img src="/assets/images/noimage.png" alt="X"></picture></a><h3>X</h3></div>
      <div><a href="/movie-details/2"><img src="/assets/images/noimage.png" alt="Y"></a><h3>Y</h3></div>"""
    links = {l["url"]: l["poster"] for l in harvest_links(html, "https://shaw.sg/movie", r"^/movie-details/\d+")}
    assert links == {"https://shaw.sg/movie-details/1": "https://cdn/1-Poster?w=100&dpr=1.3",
                     "https://shaw.sg/movie-details/2": None}


def test_filmhouse_reads_screenings_from_cards(http, monkeypatch):
    # Shaped like the live JACRO card (probe, 2026-10-29): a day heading, then Book links with span.time.
    monkeypatch.setattr(filmhouse, "today", lambda: date(2026, 12, 30))
    base = "https://filmhouse.sg"
    http.routes[f"{base}/films/"] = """
      <div class="jacro-event movie-tabs row 4k"><div class="film_list-outer">
        <div class="film_img"><a href="http://filmhouse.sg/film/220/fjord"><img src="https://cdn/220.jpg"></a></div>
        <div class="jacrofilm-list-content"><a class="liveeventtitle" href="http://filmhouse.sg/film/220/fjord">Fjord</a></div>
        <!--- show time --->
        <div class="performance-list-items-outer">
          <ul class="performance-list-items"><div class="heading">Wednesday 30th December</div>
            <li class=""><a class="film_book_button" href="https://filmhouse.sg/filmhouse-singapore/booknow/1958">
              <span class="hover">Book</span><span class="time">4:10 pm</span></a></li>
            <li class="4k"><a class="film_book_button" href="https://filmhouse.sg/filmhouse-singapore/booknow/1959">
              <span class="hover">Book</span><span class="time">12:05 am</span></a>
              <div class="movietag"><span class="tag lastchance">LastChance</span> <span class="tag 4k">4K</span> </div></li>
            <li class=""><a class="soldfilm_book_button"><span class="hover">Sold Out</span><span class="time">7:45 pm</span></a>
              <div class="movietag"> </div></li>
          </ul>
          <ul class="performance-list-items"><div class="heading">Saturday 2nd January</div>
            <li><a class="film_book_button" href="/filmhouse-singapore/booknow/1960"><span class="time">11:00 am</span></a></li>
          </ul>
        </div>
      </div></div>"""
    [item] = Filmhouse().fetch(http)
    assert item.sessions == [
        {"start": "2026-12-30T16:10", "url": f"{base}/filmhouse-singapore/booknow/1958"},
        {"start": "2026-12-30T00:05", "url": f"{base}/filmhouse-singapore/booknow/1959", "note": "Last Chance · 4K"},
        {"start": "2026-12-30T19:45", "url": f"{base}/film/220/fjord", "note": "Sold out"},
        {"start": "2027-01-02T11:00", "url": f"{base}/filmhouse-singapore/booknow/1960"},
    ]
    assert item.on_sale is True


def test_filmhouse_day_and_time_parsing():
    ref = date(2026, 10, 29)
    assert filmhouse.parse_day("Friday 30th October", ref) == date(2026, 10, 30)
    assert filmhouse.parse_day("Mon 26th Oct", ref) == date(2026, 10, 26)  # a few days back: same year
    assert filmhouse.parse_day("Tuesday 5th January", ref) == date(2027, 1, 5)
    assert filmhouse.parse_day("Today", ref) == ref
    assert filmhouse.parse_day("Coming soon", ref) is None
    assert filmhouse.parse_time("4:10 pm") == (16, 10)
    assert filmhouse.parse_time("12:30 PM") == (12, 30)
    assert filmhouse.parse_time("12:05 a.m.") == (0, 5)
    assert filmhouse.parse_time("19:45") == (19, 45)
    assert filmhouse.parse_time("Book") is None


def test_afa_screenings_with_venue_and_sold_out(http, monkeypatch):
    monkeypatch.setattr(afa, "now", lambda: datetime(2026, 10, 29, 12, 0))
    base = "https://asianfilmarchive.org"

    def ev(slug, title, start, venue):
        return {"slug": slug, "title": {"rendered": title}, "link": f"{base}/event-calendar/{slug}/",
                "event_informations": {"event_start_datetime": [start], "location_name": [venue]}}

    http.routes[f"{base}/wp-json/wp/v2/mep_events"] = [
        ev("hush-2016-1", "[SOLD OUT] Hush", "2026-11-01 19:30:00", "Oldham Theatre"),
        ev("hush-2016", "Hush", "2026-10-31 11:00:00", ""),
        ev("off-the-catalogue-november-2026", "Off the Catalogue", "2026-11-04 00:00:00", ""),
    ]
    item, catalogue = AsianFilmArchive().fetch(http)
    assert catalogue.sessions == []
    assert item.sessions == [
        {"start": "2026-11-01T19:30", "url": f"{base}/event-calendar/hush-2016-1/", "venue": "Oldham Theatre",
         "note": "Sold out"},
        {"start": "2026-10-31T11:00", "url": f"{base}/event-calendar/hush-2016/"},
    ]
    assert "event_informations.location_name" in afa.FIELDS


def test_sfs_skips_past_screenings():
    # One run (2026-11-27) got past events as well: films whose screenings are over aren't listed.
    def ev(start, film_id):
        return {"start_time": start, "name": f"SFS Somerset: {film_id}", "films": [{"id": film_id, "name": film_id}]}

    events = [ev("2026-10-01T11:30:00.000Z", "past"), ev("2026-10-29T10:00:00.000Z", "started"),
              ev("2026-10-01T11:30:00.000Z", "again"), ev("2026-11-05T11:30:00.000Z", "again")]
    items = {i.id: i for i in items_from_events(events, datetime(2026, 10, 29, 12, tzinfo=timezone.utc))}
    assert set(items) == {"started", "again"}
    assert [s["start"] for s in items["again"].sessions] == ["2026-11-05T19:30"]


def test_sfs_screenings_in_singapore_time_with_venue_and_note():
    events = [
        {"start_time": "2026-11-07T08:00:00.000Z", "name": "SFS Spotlight: Roman Holiday (Members-Only)",
         "venue": {"name": "Shaw Theatres Lido", "short_name": "Shaw Lido"},
         "films": [{"id": "f3", "name": "Roman Holiday"}]},
        {"start_time": "2026-10-31T08:00:00.000Z", "name": "SFS Somerset: Itam: A Sun Bear Story",
         "location": "GV Cineleisure Hall 6 (SFS Somerset)", "films": [{"id": "f4", "name": "Itam: A Sun Bear Story"}]},
    ]
    items = {i.id: i for i in items_from_events(events, datetime(2026, 10, 29, 12, tzinfo=timezone.utc))}
    assert items["f3"].sessions == [{"start": "2026-11-07T16:00", "url": "https://events.singaporefilmsociety.com/films/f3",
                                     "venue": "Shaw Lido", "note": "Members-Only"}]
    assert items["f4"].sessions == [{"start": "2026-10-31T16:00", "url": "https://events.singaporefilmsociety.com/films/f4",
                                     "venue": "GV Cineleisure Hall 6 (SFS Somerset)"}]


def test_objectifs_reads_screening_dates_from_the_post_text(http, monkeypatch):
    # Shaped like /wp-json/wp/v2/posts?tags=<Film Screening>&_fields=...; text as Objectifs writes it.
    from whatson.sources import objectifs
    from whatson.sources.objectifs import Objectifs, dates_in

    base = "https://objectifs.com.sg/wp-json/wp/v2"
    http.routes[f"{base}/tags"] = [{"id": 19}]

    def post(slug, title, posted, body):
        return {"id": 1, "slug": slug, "link": f"https://www.objectifs.com.sg/{slug}/", "date": posted,
                "title": {"rendered": title}, "content": {"rendered": body},
                "yoast_head_json": {"og_image": [{"url": f"https://x/{slug}.png"}]}}

    http.routes[f"{base}/posts"] = [
        post("tomorrows-future", "Now Showing: Tomorrow&#8217;s Future", "2026-12-01T10:00:00",
             "<p>Objectifs Annexe<br>14/01/2027, 7.30pm to 9pm</p><p>Screening Rating: TBC</p>"),
        post("freshtake-2026", "Freshtake! Screening 2026", "2026-12-10T10:00:00",
             "<p>21/12/2026 – 23/12/2026</p><p>Mon 21 Dec, 7.30pm – 9pm</p>"
             "<p>BENEATH THE NOISE | 23 DEC 2026, 7.30 to 9PM</p><p>Forum: Tue 22 Dec, 8pm via Zoom</p>"),
        post("dead-funny", "Now Showing: Dead Funny", "2025-10-13T10:00:00", "<p>31/10/2025, 7.30pm to 9.30pm</p>"),
    ]
    monkeypatch.setattr(objectifs, "datetime", type("D", (datetime,), {"now": staticmethod(lambda tz=None: datetime(2026, 12, 20, 12, 0, tzinfo=tz))}))
    items = {i.id: i for i in Objectifs().fetch(http)}
    assert set(items) == {"tomorrows-future", "freshtake-2026"}  # Dead Funny is over
    tf, ft = items["tomorrows-future"], items["freshtake-2026"]
    assert (tf.title, tf.showing, tf.poster) == ("Tomorrow’s Future", "soon", "https://x/tomorrows-future.png")
    assert [s["start"] for s in tf.sessions] == ["2027-01-14T19:30"]
    assert ft.showing == "now"
    assert [s["start"] for s in ft.sessions] == ["2026-12-21T19:30", "2026-12-23T19:30"]  # not the Zoom forum
    assert Objectifs.may_be_empty and not Objectifs.alerts
    # A date without a year takes the year of the nearest one that has it.
    assert [d.year for d, _ in dates_in("14 Jul to 11 Sep 2022\nWed 20 Jul, 7.30pm", date(2025, 9, 23))] == [2022] * 3


def shaw_show(release, day, time, venue, location=1, status="AV"):
    return {"movieReleaseId": release, "displayDate": day, "displayTime": time, "locationId": location,
            "locationVenueName": venue, "seatingStatus": status}


def test_shaw_lido_times():
    # Field names as in the reply /showtimes loads for itself.
    reply = [
        {"movieId": 1231, "movieReleaseId": 1778, "primaryTitle": "Dune: Part Three", "showTimes": [
            shaw_show(1778, "2026-12-30", "7:40 AM", "Lido IMAX"),
            shaw_show(1778, "2026-12-30", "12:30 PM", "Lido premiere 2", status="SO"),
            shaw_show(1778, "2026-12-30", "5:15 PM", "Lido Hall 5", status="SF"),
            shaw_show(1778, "2026-12-31", "12:45 AM", "Lido IMAX"),
            shaw_show(1778, "2026-12-30", "9:00 PM", "Balestier Hall 1", location=3)]},
        {"movieId": 9, "movieReleaseId": 50, "primaryTitle": "V", "showTimes": [
            shaw_show(50, "2026-12-30", "1:00 PM", "Lido Hall 2")]},
        {"movieId": 10, "movieReleaseId": 51, "primaryTitle": "Elsewhere", "showTimes": [
            shaw_show(51, "2026-12-30", "1:00 PM", "Jewel Hall 2", location=9)]},
    ]
    found = {"1835": Item(source="shaw", id="1835", title="Dune: Part Three", url="u"),
             "50": Item(source="shaw", id="50", title="V  [CANTO]", url="u")}
    url = "https://shaw.sg/showtimes?date=2026-12-30&movie=1231&location=1"
    assert lido_day(reply, date(2026, 12, 30), found) == {
        "dune part three": [  # listed under another release id
            {"start": "2026-12-30T07:40", "url": url, "venue": "IMAX"},
            {"start": "2026-12-30T12:30", "url": url, "venue": "Premiere", "note": "Sold out"},
            {"start": "2026-12-30T17:15", "url": url},
            {"start": "2026-12-31T00:45", "url": url, "venue": "IMAX", "night": "2026-12-30"}],
        "v": [{"start": "2026-12-30T13:00", "url": "https://shaw.sg/showtimes?date=2026-12-30&movie=9&location=1",
               "title": "V [CANTO]"}],
    }
    assert [hall(v) for v in ("Lido Hall 11", "Lido Lumiere Grand", "Lido Dreamers", "Lido premiere 1", "")] == [
        None, "Lumiere Grand", "Dreamers", "Premiere", None]


class ShawPage:
    """The /showtimes page: `posted` replies by day, an exception where it doesn't load. Opened for a
    day with nothing posted, it shows the next day that has something, or else the last."""

    def __init__(self, posted):
        self.posted, self.opened = posted, []

    def goto(self, url, **_):
        self.opened.append(url.split("date=")[1][:10])

    def wait_for_timeout(self, ms):
        pass

    def expect_response(self, wanted, **_):
        page = self

        class Expect:
            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

            @property
            def value(self):
                shown = next((d for d in sorted(page.posted) if d >= page.opened[-1]), max(page.posted))
                if isinstance(page.posted[shown], Exception):
                    raise page.posted[shown]
                reply = FakeResponse(page.posted[shown])
                reply.url = f"https://shaw.sg/internal/get_show_times?date={shown}&movieId=0&locationId=0"
                assert wanted(reply)
                return reply
        return Expect()


def test_shaw_lido_times_skip_days_not_posted_and_give_up_on_a_failed_one():
    today = datetime.now(SGT).date()
    days = [(today + timedelta(days=n)).isoformat() for n in range(12)]
    film = lambda key, day: [{"movieId": 1, "movieReleaseId": 1, "primaryTitle": key, "showTimes": [  # noqa: E731
        shaw_show(1, day, "11:59 PM", "Lido Hall 1")]}]
    # Nothing on the 3rd to 5th days: the page goes on to the 6th, and past that stays there.
    page = ShawPage({days[0]: film("A", days[0]), days[1]: film("A", days[1]), days[5]: film("B", days[5])})
    got = lido_times(page, {})
    assert {k: [s["start"][:10] for s in v] for k, v in got.items()} == {"a": days[:2], "b": [days[5]]}
    assert all(f"date={days[5]}" in s["url"] for s in got["b"])  # links to its own day
    assert page.opened == [days[0], days[1], days[2], days[6]]
    # The next one posted is beyond the week ahead: left out.
    page = ShawPage({days[0]: film("A", days[0]), days[9]: film("B", days[9])})
    assert list(lido_times(page, {})) == ["a"]
    page = ShawPage({days[0]: film("A", days[0]), days[1]: RuntimeError("timeout")})
    assert lido_times(page, {}) is None
    assert page.opened == [days[0], days[1], days[1]]  # the second day tried twice
