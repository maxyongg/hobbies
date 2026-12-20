import json
from pathlib import Path

from whatson.titles import clean_title, film_key

# Real titles run through the web app's own cleanTitle/filmKey (ios/scripts/title-keys.js).
CASES = json.loads((Path(__file__).parent.parent / "ios/CinemaTests/title-keys.json").read_text(encoding="utf-8"))


def test_film_key_matches_the_web_app():
    assert len(CASES) > 200
    wrong = [(c["title"], c["key"], film_key(c["title"])) for c in CASES if film_key(c["title"]) != c["key"]]
    assert wrong == []


def test_clean_title_matches_the_web_app():
    wrong = [(c["title"], c["clean"], clean_title(c["title"])) for c in CASES if clean_title(c["title"]) != c["clean"]]
    assert wrong == []


def test_formats_and_languages_are_one_film():
    assert film_key("V [CANTO]") == film_key("V [M]") == "v"
    assert film_key("Marvel Studios' Avengers: Doomsday (2D | INFINITY VISION)") == "avengers doomsday"
    assert film_key("BTS WORLD TOUR 'ARIRANG' IN KAOHSIUNG: LIVE VIEWING (ENCORE)(KOR)") == \
        film_key("BTS WORLD TOUR 'ARIRANG' IN KAOHSIUNG: LIVE VIEWING (KOR)")
