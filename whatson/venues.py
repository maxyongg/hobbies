"""Pictures and descriptions from museums' and galleries' own sites (art beta, 2.0.1).

For shows that sagg.info gives no picture or description: ArtRabbit's pictures refuse to load
outside its site (see sources/artrabbit.py), and sagg describes only some shows. Max asked for
these on 2026-12-20, museums and galleries alike.

1. The venue's website: sagg.info's venue directory (/venues/, read once a month) matched to the
   show's place by name, then that venue's page ("Internet: http://…"), kept for 90 days. A few
   places by hand (SITES).
2. The show's page: the site's sitemap (robots.txt "Sitemap:" lines, else /sitemap.xml), plus the
   links on its home page and up to three exhibition pages it links to (ACM has no sitemap): the
   address or link text that holds the title's words (exhibition pages first). The site's robots
   rules are kept.
3. Checked before it's used: the page's title has the show's title words, and the page mentions a
   year the show is on (SAM's "Present Tense" of 2027 is not its 2024 drawing contest "Present Tense").
4. Kept: the page's link preview (og:image, og:description), which a site publishes for others to
   show; the picture only if it answers 200 with an image. The app credits and links the page.

Results live in data/art-venues.json (committed; public facts like the rest of data/): per show
key, found or not. Not found is asked again after a week. At most LOOKUPS_PER_RUN shows and
TIME_BUDGET seconds a run; a site that fails is skipped for the rest of the run. Never fails the run.
"""

from __future__ import annotations

import gzip
import json
import logging
import re
import time
import urllib.robotparser
from datetime import datetime, timedelta
from pathlib import Path
from urllib.parse import urljoin, urlparse

from bs4 import BeautifulSoup

from .http import USER_AGENT, Http
from .titles import film_key

log = logging.getLogger(__name__)

SAGG = "https://sagg.info"
DIRECTORY_PAGES = 30  # at most (13 in Dec 2026)
LOOKUPS_PER_RUN = 15
TIME_BUDGET = 180  # seconds a run
TIMEOUT = 15  # seconds a request (some sites never answer bots: Marina Bay Sands)
SITEMAP_FILES = 8  # sitemap files read per site
LISTING_PAGES = 3  # a site's exhibition pages read for links
LISTING = re.compile(r"exhibition|what.?s.?on|current|upcoming|now.?showing", re.I)
CANDIDATES = 3  # pages checked per show
SUMMARY = 500
DIRECTORY_EVERY = timedelta(days=30)
SITE_EVERY = timedelta(days=90)
RETRY_AFTER = timedelta(days=7)

# Places sagg.info has no page for, or names otherwise: words of the place → website.
SITES = {
    "national library": "https://www.nlb.gov.sg/",
}
# Words that say what a place is, not which: "CDL Green Gallery" is not "Gallery.sg".
GENERIC = {"gallery", "galleries", "art", "arts", "museum", "space", "centre", "center", "house", "studio",
           "the", "at", "of", "and", "for", "on", "singapore", "sg", "contemporary", "fine", "projects"}
CONNECTIVES = {"the", "at", "of", "and", "for", "on"}
PLACE = {"singapore", "sg"}  # "Sundaram Tagore Gallery SG" is sagg's "Sundaram Tagore Gallery Singapore"
# Title words too common to find a page by.
LITTLE = {"the", "a", "an", "of", "and", "at", "in", "by", "for", "to", "on", "with", "from", "singapore",
          "exhibition", "solo", "group", "show", "art", "new", "works"}
# Pages about a show that aren't its page: ranked last.
SIDE = {"press", "media", "news", "blog", "programmes"}
# Pages that are something else with the show's name: never used ("Curator Tour of Singapore Stories").
NOT_SHOW = {"tour", "tours", "guided", "workshop", "workshops", "talk", "talks", "shop", "store", "product",
            "products", "artworks", "artwork", "careers", "tickets", "ticket", "education", "hire"}


def words(text: str | None, drop: set[str]) -> set[str]:
    return set(film_key((text or "").replace("(", " ").replace(")", " ")).split()) - drop


def path_words(url: str) -> list[str]:
    return [w for w in re.split(r"[^a-z0-9]+", urlparse(url).path.lower()) if w]


def host(url: str) -> str:
    return (urlparse(url).hostname or "").removeprefix("www.")


def page_links(page: str, base: str) -> dict[str, str]:
    """{address: link text} for a page's links to its own site, without #fragments."""
    links = {}
    for a in BeautifulSoup(page, "lxml").select("a[href]"):
        url = urljoin(base, a["href"]).split("#")[0]
        if url.startswith("http") and host(url) == host(base):
            text = " ".join(a.get_text(" ").split())
            links[url] = links.get(url) or text
    return links


# --- The venue's website -------------------------------------------------------------------

def parse_directory(page: str) -> tuple[dict[str, str], int]:
    """sagg.info's /venues/ page: {venue name: its sagg page}, and the last page number."""
    soup = BeautifulSoup(page, "lxml")
    venues = {}
    for a in soup.select("a[href*='/venue/']"):
        name = " ".join(a.get_text(" ").split())
        if name:
            venues[name] = urljoin(SAGG, a["href"])
    pages = [int(m.group(1)) for a in soup.select("a[href*='/venues/page/']")
             if (m := re.search(r"/venues/page/(\d+)", a["href"]))]
    return venues, max(pages, default=1)


def parse_venue(page: str) -> str | None:
    """A sagg.info venue page's website ("Internet:" then the address)."""
    text = BeautifulSoup(page, "lxml").get_text("\n", strip=True)
    m = re.search(r"Internet:\s*\n\s*(\S+)", text)
    if not m or not re.match(r"(https?://)?[\w-]+(\.[\w-]+)+", m.group(1)):
        return None
    site = m.group(1)
    site = site if site.startswith("http") else "https://" + site
    return re.sub(r"^http://", "https://", site)  # the cloud sessions' proxy only passes https


def in_order(name: str) -> list[str]:
    return [w for w in film_key(name.replace("(", " ").replace(")", " ")).split() if w not in CONNECTIVES | PLACE]


def match_venue(place: str, names: list[str]) -> str | None:
    """The directory's name for a place: one's words inside the other's, sharing a word that says
    which place it is; the closest by those words if several ("NUS Museum" is "NUS Museum, NUS
    Centre For the Arts (CFA)", not "NUS - Lee Kong Chian Natural History Museum")."""
    own = words(place, PLACE)
    if own and not own - GENERIC:
        # A name of only such words ("The Arts House"): the one directory name that starts with
        # them ("The Arts House at the Old Parliament", not "Baroque House Art Gallery" for "Art
        # Gallery"), if there's just one, and never a bare "Gallery".
        start = in_order(place)
        hits = [name for name in names if in_order(name)[:len(start)] == start]
        return hits[0] if len(start) >= 2 and len(hits) == 1 else None
    best, score = None, 0.0
    for name in names:
        theirs = words(name, PLACE)
        if not own or not theirs or not (own <= theirs or theirs <= own):
            continue
        mine, its = own - GENERIC, theirs - GENERIC
        if not mine & its:
            continue
        s = len(mine & its) / len(mine | its)
        if s > score:
            best, score = name, s
    return best


# --- The show's page -----------------------------------------------------------------------

def sitemap_links(xml: bytes) -> tuple[list[str], list[str]]:
    """(child sitemaps, page addresses) in a sitemap or sitemap index."""
    if xml[:2] == b"\x1f\x8b":
        xml = gzip.decompress(xml)
    soup = BeautifulSoup(xml, "xml")
    return ([loc.get_text(strip=True) for loc in soup.select("sitemap > loc")],
            [loc.get_text(strip=True) for loc in soup.select("url > loc")])


def candidates(title: str, urls: list[str], texts: dict[str, str] | None = None) -> list[str]:
    """Pages whose address or link text holds the title's words (all of them for a title of one
    or two words, else three in four), exhibition pages first, press and news pages last, then
    the shortest; never tour, workshop or shop pages."""
    want = words(title, LITTLE)
    if not want:
        return []
    need = len(want) if len(want) <= 2 else max(2, -(-3 * len(want) // 4))
    scored = []
    for url in urls:
        got = set(path_words(url))
        hit = len(want & (got | words((texts or {}).get(url), set())))
        if hit >= need and not got & NOT_SHOW:
            scored.append((-hit, "exhibition" not in " ".join(got), bool(got & SIDE), len(urlparse(url).path), url))
    return [s[-1] for s in sorted(scored)[:CANDIDATES]]


def meta(soup, *names: str) -> str | None:
    for n in names:
        tag = soup.select_one(f'meta[property="{n}"], meta[name="{n}"]')
        if tag and tag.get("content", "").strip():
            return " ".join(tag["content"].split())
    return None


def years(show: dict) -> set[str]:
    first, last = int(show["opens"][:4]), int(show["closes"][:4])
    return {str(y) for y in range(max(first, last - 5), last + 1)}  # long-running shows: the last few


def read_page(page: str, url: str, show: dict, generic: set[str], link: str | None = None) -> dict | None:
    """The show's picture and description from its page, if the page is the show's: its title (or
    the site's own link to it, `link`) has the show's title words, and it mentions a year the show is on."""
    soup = BeautifulSoup(page, "lxml")
    heading = " ".join(filter(None, [meta(soup, "og:title"), soup.title.get_text(" ") if soup.title else None,
                                     soup.h1.get_text(" ") if soup.h1 else None, link]))
    want = words(show["title"], LITTLE)
    if not names(want, words(heading, set())):
        return None
    said = " ".join([soup.get_text(" "), url] + [m.get("content", "") for m in soup.select("meta[content]")])
    if not years(show) & set(re.findall(r"\b(20\d\d)\b", said)):
        return None
    # The page's link preview, if its preview title names the show. Without one, or naming something
    # else, the preview is the site's or another page's: artshousegroup.sg/verse-2027 says "GAC
    # Artventure" and the group's blurb; sundaramtagore.com's show pages have the gallery's blurb.
    own = meta(soup, "og:title")
    trusted = bool(own) and names(want, words(own, set()))
    image = trusted and meta(soup, "og:image", "og:image:url", "twitter:image")
    summary = trusted and meta(soup, "og:description", "description", "twitter:description")
    if summary and (summary in generic or len(summary) < 40):
        summary = None
    # Else a picture whose file is named after the show ("verse-desktop.png"), and the first
    # paragraph that names it.
    named = {w for w in want if not w.isdigit()}
    if not image and named:
        image = next((img["src"] for img in soup.find_all("img", src=True)
                      if named <= set(path_words(img["src"].rsplit("/", 1)[-1]))), None)
    if not summary and named:
        summary = next((text for p in soup.find_all("p") if len(text := " ".join(p.get_text(" ").split())) >= 80
                        and named <= words(text, set())), None)
    return {"url": url, "image": urljoin(url, image) if image else None, "summary": shorten(summary) if summary else None}


def names(want: set[str], got: set[str]) -> bool:
    """Whether `got` has (nearly) all of a title's words: all of one or two, three in four of more."""
    return bool(want) and len(want & got) >= (len(want) if len(want) <= 2 else -(-3 * len(want) // 4))


def shorten(text: str, limit: int = SUMMARY) -> str:
    if len(text) <= limit:
        return text
    cut = text[:limit]
    end = max(cut.rfind(". "), cut.rfind("! "), cut.rfind("? "))
    return cut[:end + 1] if end > limit // 3 else cut.rsplit(" ", 1)[0] + "…"


# --- The run -------------------------------------------------------------------------------

class Finder:
    """One run's lookups: sites and sitemaps read once, failing sites skipped."""

    def __init__(self, http, data: dict, now: str):
        self.http, self.data, self.now = http, data, now
        self.started = time.monotonic()
        self.sites: dict[str, dict] = {}  # site → {"robots", "urls", "generic", "base"} (None: failed)

    def get(self, url: str):
        r = self.http.get(url, timeout=TIMEOUT)
        Http.check(r)  # a bot check (NUS Museum's Incapsula): say so, and leave the site for a week
        r.raise_for_status()
        return r

    def out_of_time(self) -> bool:
        return time.monotonic() - self.started > TIME_BUDGET

    def directory(self) -> dict[str, dict]:
        """sagg.info's venues: {name: {"page", "site"?, "checked"?}}, read again once a month."""
        venues = self.data.setdefault("venues", {})
        checked = self.data.get("directory_checked")
        if checked and datetime.fromisoformat(self.now) - datetime.fromisoformat(checked) < DIRECTORY_EVERY:
            return venues
        found, last, n = {}, 1, 1
        while n <= min(last, DIRECTORY_PAGES):
            page, last_here = parse_directory(self.get(f"{SAGG}/venues/" + (f"page/{n}/" if n > 1 else "")).text)
            found.update(page)
            last, n = max(last, last_here), n + 1
        for name, page in found.items():
            venues.setdefault(name, {})["page"] = page
        self.data["directory_checked"] = self.now
        log.info("art: venues: %d on sagg.info", len(found))
        return venues

    def site_for(self, place: str) -> tuple[str, str] | None:
        """(the place's name as sagg has it, its website), unless the site failed in the last week."""
        for key, site in SITES.items():
            if set(key.split()) <= words(place, set()):
                return place, site
        venues = self.directory()
        name = match_venue(place, list(venues))
        if not name:
            return None
        v = venues[name]
        if v.get("failed") and datetime.fromisoformat(self.now) - datetime.fromisoformat(v["failed"]) < RETRY_AFTER:
            return None
        checked = v.get("checked")
        if not checked or datetime.fromisoformat(self.now) - datetime.fromisoformat(checked) > SITE_EVERY:
            v["site"], v["checked"] = parse_venue(self.get(v["page"]).text), self.now
        return (name, v["site"]) if v.get("site") else None

    def site(self, url: str) -> dict | None:
        """The site's robots rules, sitemap addresses and generic descriptions, read once a run."""
        if url in self.sites:
            return self.sites[url]
        self.sites[url] = None
        home = self.get(url)  # follows redirects: acm.org.sg is www.acm.nhb.gov.sg:443
        base = home.url
        root = f"{urlparse(base).scheme}://{urlparse(base).hostname}"
        robots = urllib.robotparser.RobotFileParser()
        try:
            r = self.http.get(root + "/robots.txt", timeout=TIMEOUT)
            lines = r.text.splitlines() if r.ok else []
        except Exception:  # noqa: BLE001 - no robots.txt: nothing is disallowed
            lines = []
        robots.parse(lines)
        maps = list(dict.fromkeys(urljoin(root, m) for m in re.findall(r"(?im)^\s*sitemap:\s*(\S+)", "\n".join(lines))))
        maps = maps or [root + "/sitemap.xml"]
        # Pages under the venue's own address (nus.edu.sg/museum), not under where it redirects:
        # theartshouse.sg goes to artshousegroup.sg/tah, but its shows are at artshousegroup.sg/<show>.
        prefix = urlparse(url).path.rstrip("/")
        urls, read = [], 0
        while maps and read < SITEMAP_FILES:
            m = maps.pop(0)
            read += 1
            try:
                children, pages = sitemap_links(self.get(m).content)
            except Exception as e:  # noqa: BLE001
                log.info("art: venues: sitemap %s: %s: %s", m, type(e).__name__, e)
                continue
            maps += children
            urls += [p for p in pages if host(p) == host(base) and urlparse(p).path.startswith(prefix)]
        # The links on the home page and on the exhibition pages it links to.
        texts = page_links(home.text, base)
        listings = [u for u, t in texts.items() if LISTING.search(f"{t} {urlparse(u).path}")
                    and robots.can_fetch(USER_AGENT, u)][:LISTING_PAGES]
        for listing in listings:
            try:
                texts |= {u: t for u, t in page_links(self.get(listing).text, listing).items() if u not in texts}
            except Exception as e:  # noqa: BLE001
                log.info("art: venues: %s: %s: %s", listing, type(e).__name__, e)
        urls = list(dict.fromkeys(urls + [u for u in texts if urlparse(u).path.startswith(prefix)]))
        soup = BeautifulSoup(home.text, "lxml")
        generic = {d for d in (meta(soup, "og:description"), meta(soup, "description")) if d}
        self.sites[url] = {"robots": robots, "urls": urls, "texts": texts, "generic": generic, "base": base}
        log.info("art: venues: %s: %d pages (%d sitemaps, %d pages of links)", base, len(urls), read, 1 + len(listings))
        return self.sites[url]

    def find(self, show: dict) -> dict:
        """Look one show up: {"checked", "name"?, "url"?, "image"?, "summary"?}."""
        result = {"checked": self.now}
        place = show.get("venue") or show.get("organiser")
        if not place:
            return result
        venue = self.site_for(place)
        if not venue:
            return result
        name, url = venue
        try:
            site = self.site(url)
        except Exception:
            # Not again for a week: some sites never answer (Marina Bay Sands timed out each time).
            if name in self.data.get("venues", {}):
                self.data["venues"][name]["failed"] = self.now
            raise
        if not site:
            return result
        for page in candidates(show["title"], site["urls"], site["texts"]):
            if not site["robots"].can_fetch(USER_AGENT, page):
                continue
            found = read_page(self.get(page).text, page, show, site["generic"], site["texts"].get(page))
            if not found:
                continue
            if found["image"] and not self.picture(found["image"]):
                found["image"] = None
            if found["image"] or found["summary"]:
                # The show's own spelling of the place, unless it's all lower case ("gajah gallery").
                credit = place if place != place.lower() else name
                return result | {"name": credit} | {k: v for k, v in found.items() if v}
        return result

    def picture(self, url: str) -> bool:
        """The picture loads for anyone (unlike ArtRabbit's)."""
        try:
            r = self.http.get(url, timeout=TIMEOUT, stream=True)
            ok = r.ok and r.headers.get("content-type", "").startswith("image/")
            r.close()
            return ok
        except Exception:  # noqa: BLE001
            return False


def load(path: Path) -> dict:
    try:
        return json.loads(path.read_text())
    except (FileNotFoundError, ValueError):
        return {}


def save(path: Path, data: dict) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=1, sort_keys=True) + "\n")


def due(show: dict, data: dict, now: str) -> bool:
    """A show without a picture or a description, not looked up in the last week."""
    if show.get("image") and show.get("summary"):
        return False
    hit = next((data.get("shows", {}).get(k) for k in show["keys"] if k in data.get("shows", {})), None)
    if not hit:
        return True
    if hit.get("url"):
        return False
    return datetime.fromisoformat(now) - datetime.fromisoformat(hit["checked"]) > RETRY_AFTER


def update(shows: list[dict], http, data: dict, now: str, wait: set[str] = frozenset()) -> None:
    """Look up the shows that are due, until the run's limits; forget shows no longer listed.
    `wait`: keys whose own page (sagg's) hasn't been read yet, so may still bring a description."""
    keys = {k for s in shows for k in s["keys"]}
    data["shows"] = {k: v for k, v in data.get("shows", {}).items() if k in keys}
    todo = [s for s in shows if due(s, data, now) and not wait & set(s["keys"])]
    todo.sort(key=lambda s: (bool(s.get("image")), s["closes"]))  # no picture first, then closing soonest
    finder = Finder(http, data, now)
    looked = found = 0
    for show in todo[:LOOKUPS_PER_RUN]:
        if finder.out_of_time():
            break
        try:
            result = finder.find(show)
        except Exception as e:  # noqa: BLE001 - asked again in a week
            log.info("art: venues: %s: %s: %s", show["title"], type(e).__name__, e)
            result = {"checked": now}
        data["shows"][show["keys"][0]] = result
        looked += 1
        if result.get("url"):
            found += 1
            log.info("  ~ %s | %s | picture %s, description %s", show["title"], result["url"],
                     "yes" if result.get("image") else "no", "yes" if result.get("summary") else "no")
    log.info("art: venues: %d looked up, %d found on the venue's site, %d left for later runs",
             looked, found, max(0, len(todo) - looked))


def found(data: dict) -> dict[str, dict]:
    """Shows found on their venue's site, by show key."""
    return {k: v for k, v in data.get("shows", {}).items() if v.get("url")}
