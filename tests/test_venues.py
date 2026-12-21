"""Pictures and descriptions from venues' own sites (whatson/venues.py)."""

from pathlib import Path

from whatson import art, venues
from whatson.art import Exhibition
from whatson.store import Store

NOW = "2026-12-21T09:00:00+08:00"


class Response:
    def __init__(self, url, body=b"", status=200, ctype="text/html"):
        self.url, self.status_code = url, status
        self.content = body if isinstance(body, bytes) else body.encode()
        self.text = self.content.decode("utf-8", "replace")
        self.headers = {"content-type": ctype}
        self.ok = status < 400

    def raise_for_status(self):
        if not self.ok:
            raise RuntimeError(f"HTTP {self.status_code} for {self.url}")

    def close(self):
        pass


class FakeHttp:
    """Pages by address; a redirect is ("redirect", to)."""

    def __init__(self, pages):
        self.pages, self.asked = pages, []

    def get(self, url, **kw):
        self.asked.append(url)
        page = self.pages.get(url)
        if page is None:
            return Response(url, "not found", 404)
        if isinstance(page, tuple) and page[0] == "redirect":
            return Response(page[1], self.pages[page[1]])
        if isinstance(page, Response):
            return page
        return Response(url, page)


DIRECTORY = """<a href="https://sagg.info/venue/37">NUS Museum, NUS Centre For the Arts (CFA)</a>
<a href="https://sagg.info/venue/386">NUS - Lee Kong Chian Natural History Museum</a>
<a href="https://sagg.info/venue/262">Gallery.sg</a>
<a href="https://sagg.info/venues/page/2/">2</a>"""
DIRECTORY_2 = """<a href="https://sagg.info/venue/88">Esplanade</a><a href="https://sagg.info/venue/36">Singapore Art Museum (SAM)</a>"""
VENUE_SAM = "<p><strong>Internet:</strong><br>http://www.singaporeartmuseum.sg/</p>"
SAM_HOME = '<meta property="og:description" content="Singapore Art Museum is a contemporary art museum in Singapore.">'
ROBOTS = "User-agent: *\nDisallow: /private/\nSitemap: https://www.singaporeartmuseum.sg/en/sitemap.xml\n"
SITEMAP_INDEX = """<?xml version="1.0"?><sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
<sitemap><loc>https://www.singaporeartmuseum.sg/en/sitemap-pages.xml</loc></sitemap></sitemapindex>"""
SITEMAP = """<?xml version="1.0"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
<url><loc>https://www.singaporeartmuseum.sg/Art-Events/Events/Present-Tense</loc></url>
<url><loc>https://www.singaporeartmuseum.sg/art-events/exhibitions/lost-found-sea-chanty-project</loc></url>
<url><loc>https://www.singaporeartmuseum.sg/about/media/lost-found-sea-chanty-project-press-release</loc></url>
<url><loc>https://www.singaporeartmuseum.sg/private/learning-gallery</loc></url>
<url><loc>https://elsewhere.example/learning-gallery</loc></url>
</urlset>"""
SHOW_PAGE = """<html><head><title>Lost &amp; Found: Sea Chanty Project | SAM</title>
<meta property="og:title" content="Lost &amp; Found: Sea Chanty Project | Singapore Art Museum">
<meta property="og:image" content="/-/media/SAM/WebSCP640x531.jpg">
<meta property="og:description" content="Lost &amp; Found: Sea Chanty Project is the first pillar of Lost &amp; Found, a curatorial project by the Singapore Art Museum.">
</head><body>15 Jun – 31 Dec 2026</body></html>"""
CONTEST_PAGE = """<html><head><title>Present Tense | SAM</title><meta property="og:title" content="Present Tense">
<meta property="og:image" content="/-/media/SAM/LRD.jpg"><meta property="og:description" content="Illustrate your vision and stand a chance to win a gift voucher!">
</head><body>Little Red Dot 2024</body></html>"""


def sam_http(**extra):
    pages = {
        "https://sagg.info/venues/": DIRECTORY,
        "https://sagg.info/venues/page/2/": DIRECTORY_2,
        "https://sagg.info/venue/36": VENUE_SAM,
        "https://www.singaporeartmuseum.sg/": SAM_HOME,
        "https://www.singaporeartmuseum.sg/robots.txt": ROBOTS,
        "https://www.singaporeartmuseum.sg/en/sitemap.xml": SITEMAP_INDEX,
        "https://www.singaporeartmuseum.sg/en/sitemap-pages.xml": SITEMAP,
        "https://www.singaporeartmuseum.sg/art-events/exhibitions/lost-found-sea-chanty-project": SHOW_PAGE,
        "https://www.singaporeartmuseum.sg/Art-Events/Events/Present-Tense": CONTEST_PAGE,
        "https://www.singaporeartmuseum.sg/-/media/SAM/WebSCP640x531.jpg":
            Response("https://www.singaporeartmuseum.sg/-/media/SAM/WebSCP640x531.jpg", b"\xff\xd8", ctype="image/jpeg"),
    }
    pages.update(extra)
    return FakeHttp(pages)


def show(key, title, venue, opens="2026-06-15", closes="2026-12-31", **kw):
    return {"id": key, "keys": [key], "title": title, "venue": venue, "opens": opens, "closes": closes} | kw


def test_directory_and_venue_pages():
    names, last = venues.parse_directory(DIRECTORY)
    assert names["Gallery.sg"] == "https://sagg.info/venue/262" and last == 2
    assert venues.parse_venue(VENUE_SAM) == "https://www.singaporeartmuseum.sg/"
    assert venues.parse_venue("<p>Internet:<br>Opening</p>") is None  # Gillman Barracks' page


def test_venue_names_match_by_their_own_words():
    names = ["NUS - Lee Kong Chian Natural History Museum", "NUS Museum, NUS Centre For the Arts (CFA)",
             "Gallery.sg", "Esplanade", "ART SG", "Baroque House Art Gallery", "Singapore Art Museum (SAM)"]
    assert venues.match_venue("NUS Museum", names) == "NUS Museum, NUS Centre For the Arts (CFA)"
    assert venues.match_venue("Esplanade - Theatres on the Bay", names) == "Esplanade"
    assert venues.match_venue("Baroque House Art Gallery", names) == "Baroque House Art Gallery"
    assert venues.match_venue("Singapore Art Museum (SAM)", names) == "Singapore Art Museum (SAM)"
    assert venues.match_venue("CDL Green Gallery", names) is None  # only "gallery" in common
    assert venues.match_venue("", names) is None
    # A name of only generic words matches the one name that has them all; "SG" is "Singapore".
    more = names + ["The Arts House at the Old Parliament", "Sundaram Tagore Gallery Singapore", "Art Space Asia"]
    assert venues.match_venue("The Arts House", more) == "The Arts House at the Old Parliament"
    assert venues.match_venue("Sundaram Tagore Gallery SG", more) == "Sundaram Tagore Gallery Singapore"
    assert venues.match_venue("Art Gallery", more) is None and venues.match_venue("The Gallery", more) is None


def test_pages_found_by_the_titles_words():
    urls = ["https://www.esplanade.com/whats-on/festivals-and-series/visual-arts/2027/sun-xun-all-or-nothing",
            "https://www.esplanade.com/about/media/sun-xun-all-or-nothing-press",
            "https://www.esplanade.com/whats-on/music/nothing-else"]
    assert venues.candidates("Sun Xun: All or Nothing", urls)[0] == urls[0]
    assert venues.candidates("Between the Lines", urls) == []
    tour = "https://www.nationalgallery.sg/sg/en/guided-tours/Curator-Tour-of-Singapore-Stories--Pathways-and-Detours-in-Art.html"
    assert venues.candidates("Singapore Stories: Pathways and Detours in Art", [tour]) == []
    sam = ["https://www.singaporeartmuseum.sg/about/media/lost-found-sea-chanty-project-press-release",
           "https://www.singaporeartmuseum.sg/art-events/exhibitions/lost-found-sea-chanty-project"]
    assert venues.candidates("Lost & Found: Sea Chanty Project", sam)[0] == sam[1]  # the exhibition page first


def test_a_page_counts_only_if_it_is_the_shows():
    sea = show("artrabbit:sea", "Lost & Found: Sea Chanty Project", "Singapore Art Museum (SAM)")
    url = "https://www.singaporeartmuseum.sg/art-events/exhibitions/lost-found-sea-chanty-project"
    got = venues.read_page(SHOW_PAGE, url, sea, set())
    assert got["image"] == "https://www.singaporeartmuseum.sg/-/media/SAM/WebSCP640x531.jpg"
    assert got["summary"].startswith("Lost & Found: Sea Chanty Project is the first pillar")
    tense = show("artrabbit:present-tense", "Present Tense", "Singapore Art Museum (SAM)", opens="2027-01-14", closes="2027-07-14")
    assert venues.read_page(CONTEST_PAGE, "https://x.example/Present-Tense", tense, set()) is None  # 2024, not 2027
    other = show("artrabbit:other", "Learning Gallery", "Singapore Art Museum (SAM)")
    assert venues.read_page(SHOW_PAGE, url, other, set()) is None  # another show's page
    generic = {"Lost & Found: Sea Chanty Project is the first pillar of Lost & Found, a curatorial project by the Singapore Art Museum."}
    assert venues.read_page(SHOW_PAGE, url, sea, generic)["summary"] is None  # the site's description for every page


# Shaped like artshousegroup.sg/verse-2027 (2026-12-21): the preview is another page's.
LEFTOVER_PREVIEW = """<html><head><title>VERSE 2027</title><meta property="og:title" content="GAC Artventure">
<meta name="description" content="Arts House Group (AHG) is a not-for-profit organisation committed to enriching lives through the arts.">
</head><body><img src="/images/tah-microsite-logo.png"><img src="/images/events/2027/verse/verse-desktop.png">
<img src="/images/events/2027/verse/Portals-of-Patterns.png"><h1>Programmes</h1>
<p>Join us 15 Jan 2027 – 30 Jan 2027 VERSE 2027 transforms The Arts House at the Old Parliament into a vibrant
literary playground where Singapore literature comes alive beyond the page.</p>
<p>The Portal of Patterns first came to life during the Light to Night Festival 2018, with 63 local volunteer crocheters.</p>
</body></html>"""


def test_a_preview_left_over_from_another_page_is_not_used():
    verse = show("artrabbit:verse-2027", "Verse 2027", "The Arts House", opens="2027-01-15", closes="2027-01-30")
    url = "https://artshousegroup.sg/verse-2027"
    got = venues.read_page(LEFTOVER_PREVIEW, url, verse, set(), link="VERSE 2027")
    assert got["image"] == "https://artshousegroup.sg/images/events/2027/verse/verse-desktop.png"  # named after the show
    assert got["summary"].startswith("Join us 15 Jan 2027 – 30 Jan 2027 VERSE 2027 transforms")  # not the group's blurb


def test_a_page_without_a_preview_title_gives_its_text_not_the_sites_blurb():
    # Shaped like sundaramtagore.com/exhibitions/what-lingers (2026-12-21).
    page = """<html><head><title>What Lingers | Sundaram Tagore Gallery</title>
    <meta name="description" content="Established in 2000 in New York, Sundaram Tagore Gallery represents established and emerging artists.">
    </head><body><h1>What Lingers</h1><p>12 December 2026 – 31 January 2027</p>
    <p>What Lingers brings together four artists who work with memory, residue and the traces that objects leave behind.</p></body></html>"""
    lingers = show("artrabbit:what-lingers", "What Lingers", "Sundaram Tagore Gallery SG", opens="2026-12-12", closes="2027-01-31")
    got = venues.read_page(page, "https://www.sundaramtagore.com/exhibitions/what-lingers", lingers, set())
    assert got["summary"].startswith("What Lingers brings together") and got["image"] is None


def test_lookups_find_store_and_publish(tmp_path):
    http = sam_http()
    data = {}
    shows = [show("artrabbit:sea", "Lost & Found: Sea Chanty Project", "Singapore Art Museum (SAM)"),
             show("artrabbit:tense", "Present Tense", "Singapore Art Museum (SAM)", opens="2027-01-14", closes="2027-07-14"),
             show("artrabbit:learning", "Learning Gallery", "Singapore Art Museum (SAM)"),
             show("sagg:done", "Has Everything", "Somewhere", image="a.jpg", summary="Described."),
             show("sagg:waiting", "Page Not Read", "Singapore Art Museum (SAM)")]
    venues.update(shows, http, data, NOW, wait={"sagg:waiting"})
    sea = data["shows"]["artrabbit:sea"]
    assert sea["url"].endswith("/exhibitions/lost-found-sea-chanty-project") and sea["name"] == "Singapore Art Museum (SAM)"
    assert sea["image"].endswith("WebSCP640x531.jpg") and sea["summary"]
    assert data["shows"]["artrabbit:tense"] == {"checked": NOW}  # only the 2024 contest page
    assert data["shows"]["artrabbit:learning"] == {"checked": NOW}  # robots.txt says no; other sites' pages aren't the venue's
    assert "sagg:done" not in data["shows"] and "sagg:waiting" not in data["shows"]
    assert "https://www.singaporeartmuseum.sg/private/learning-gallery" not in http.asked
    assert data["venues"]["Singapore Art Museum (SAM)"]["site"] == "https://www.singaporeartmuseum.sg/"
    assert http.asked.count("https://www.singaporeartmuseum.sg/robots.txt") == 1  # one site, read once a run

    # Not found: asked again after a week, not before. Found: not asked again.
    http2 = sam_http()
    venues.update(shows, http2, data, "2026-12-25T09:00:00+08:00", wait={"sagg:waiting"})
    assert http2.asked == []
    venues.update(shows, http2, data, "2026-12-29T09:00:00+08:00", wait={"sagg:waiting"})
    assert not any("sea-chanty" in u for u in http2.asked) and any("Present-Tense" in u for u in http2.asked)
    assert "https://sagg.info/venues/" not in http2.asked  # the directory is read once a month

    # A show no longer listed is forgotten.
    venues.update(shows[:1], sam_http(), data, NOW)
    assert list(data["shows"]) == ["artrabbit:sea"]

    path = tmp_path / "art-venues.json"
    venues.save(path, data)
    assert venues.load(path) == data
    assert venues.load(tmp_path / "missing.json") == {}


def test_a_picture_that_doesnt_load_is_left_out():
    url = "https://www.singaporeartmuseum.sg/-/media/SAM/WebSCP640x531.jpg"
    http = sam_http(**{url: Response(url, "Forbidden", 403)})
    data = {}
    venues.update([show("artrabbit:sea", "Lost & Found: Sea Chanty Project", "Singapore Art Museum (SAM)")], http, data, NOW)
    got = data["shows"]["artrabbit:sea"]
    assert "image" not in got and got["summary"]  # the description still counts


def test_a_failing_site_is_left_for_a_week():
    http = sam_http(**{"https://www.singaporeartmuseum.sg/": Response("https://www.singaporeartmuseum.sg/", "down", 503)})
    data = {}
    shows = [show("artrabbit:sea", "Lost & Found: Sea Chanty Project", "Singapore Art Museum (SAM)"),
             show("artrabbit:learning", "Learning Gallery", "Singapore Art Museum (SAM)")]
    venues.update(shows, http, data, NOW)
    assert data["shows"]["artrabbit:sea"] == data["shows"]["artrabbit:learning"] == {"checked": NOW}
    assert http.asked.count("https://www.singaporeartmuseum.sg/") == 1  # not again for its other show
    assert data["venues"]["Singapore Art Museum (SAM)"]["failed"] == NOW
    later = sam_http()
    venues.update(shows, later, data, "2026-12-29T09:00:00+08:00")
    assert data["shows"]["artrabbit:sea"]["url"]  # a week later it answers


def ex(source, id, title, closes="2099-01-31", opens="2026-12-01", **kw):
    return Exhibition(source=source, id=id, title=title, url=f"https://{source}.example/{id}",
                      opens=opens, closes=closes, showing="now", **kw)


def test_published_shows_take_the_venues_picture_and_description(tmp_path):
    store = Store(tmp_path / "art.json", Exhibition)
    store.merge("artrabbit", [ex("artrabbit", "sea", "Sea Chanty Project", venue="Singapore Art Museum (SAM)",
                                 poster="https://img.artrabbit.com/x.jpg")], NOW, alert="seed")
    store.merge("sagg", [ex("sagg", "described", "Described Show", summary="sagg's words.", thumb="s.jpg", poster="p.jpg")],
                NOW, alert="seed")
    found = {"artrabbit:sea": {"checked": NOW, "name": "Singapore Art Museum (SAM)", "url": "https://sam.example/sea",
                               "image": "https://sam.example/sea.jpg", "summary": "From the museum."},
             "sagg:described": {"checked": NOW, "name": "A Gallery", "url": "https://gallery.example/show",
                                "image": "https://gallery.example/show.jpg", "summary": "The gallery's words."}}
    shows = {s["id"]: s for s in art.shows(store, NOW, found)}
    sea = shows["artrabbit:sea"]
    assert sea["image"] == sea["thumb"] == "https://sam.example/sea.jpg"  # not ArtRabbit's
    assert sea["summary"] == "From the museum." and sea["summary_from"] == "Singapore Art Museum (SAM)"
    assert sea["links"][-1] == {"source": "venue", "url": "https://sam.example/sea", "name": "Singapore Art Museum (SAM)"}
    described = shows["sagg:described"]
    assert described["image"] == "p.jpg" and described["summary"] == "sagg's words." and "summary_from" not in described
    assert described["links"][-1]["source"] == "venue"
    assert "image" not in {s["id"]: s for s in art.shows(store, NOW)}["artrabbit:sea"]  # no lookups: no picture


def test_sites_without_a_sitemap_are_read_by_their_links():
    # ACM: acm.org.sg answers from www.acm.nhb.gov.sg:443, has no sitemap, and links its shows from
    # the home page and its exhibitions page (one only by its link text).
    home = "https://www.acm.nhb.gov.sg:443/"
    listing = "https://www.acm.nhb.gov.sg:443/whats-on/overview?category=Exhibitions"
    me = "https://www.acm.nhb.gov.sg:443/whats-on/exhibitions/acm-and-me"
    sounds = "https://www.acm.nhb.gov.sg/whats-on/exhibitions/2031"
    http = FakeHttp({
        "https://sagg.info/venues/": '<a href="https://sagg.info/venue/38">Asian Civilisations Museum (ACM)</a>',
        "https://sagg.info/venue/38": "<p>Internet:<br>http://www.acm.org.sg</p>",
        "https://www.acm.org.sg": ("redirect", home),
        home: f'<a href="{listing}">Exhibitions</a><a href="{me}">ACM &amp; Me</a><a href="https://elsewhere.example/x">x</a>',
        listing: f'<a href="{sounds}"><h3>Elegant Sounds: Music, Craft, and the Literati</h3></a>',
        "https://www.acm.nhb.gov.sg/robots.txt": "User-agent: *\nDisallow:\n",
        me: '<title>ACM &amp; Me</title><meta property="og:title" content="ACM &amp; Me"><meta property="og:description" content="A gallery for families to explore Asian cultures together, open until 2027.">',
        sounds: '<title>Elegant Sounds | ACM</title><meta property="og:title" content="Elegant Sounds: Music, Craft, and the Literati"><meta property="og:image" content="/sounds.jpg">From 2026 to 2030',
        "https://www.acm.nhb.gov.sg/sounds.jpg": Response("https://www.acm.nhb.gov.sg/sounds.jpg", b"\x89PNG", ctype="image/png"),
    })
    data = {}
    shows = [show("artrabbit:acm-me", "ACM & Me", "Asian Civilisations Museum", opens="2025-05-23", closes="2027-06-30"),
             show("artrabbit:sounds", "Elegant Sounds: Music, Craft, and the Literati", "Asian Civilisations Museum",
                  opens="2026-05-23", closes="2030-12-31")]
    venues.update(shows, http, data, NOW)
    assert data["shows"]["artrabbit:acm-me"]["url"] == me and data["shows"]["artrabbit:acm-me"]["summary"]
    assert data["shows"]["artrabbit:sounds"]["url"] == sounds  # by its link text
    assert data["shows"]["artrabbit:sounds"]["image"] == "https://www.acm.nhb.gov.sg/sounds.jpg"
    assert "https://elsewhere.example/x" not in http.asked
