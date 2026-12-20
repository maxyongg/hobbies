"""The same film under different listings: a port of cleanTitle / filmKey in site/app.js.

The web app and the iPhone app merge listings into one film by this key ("Marvel Studios'
Avengers: Doomsday (2D | INFINITY VISION)" and "Avengers: Doomsday" are one film). The run uses
it so that a cinema adding another format or language of a film it already lists ("V [CANTO]"
next to "V [M]") doesn't send a second new-film alert. Keep it in step with site/app.js;
tests/test_titles.py checks it against the web app's own output (ios/CinemaTests/title-keys.json).
"""

from __future__ import annotations

import re
import unicodedata

BRACKETS = re.compile(r"\s*[\[(][^\])]*[\])]")  # [M], (4K Restoration), (ENGLISH), [CANTO]
STUDIO = re.compile(r"^(marvel studios|disney and pixars|disney pixars|disneys|dc studios|dreamworks)\s+")
# Han, Hiragana, Katakana and Hangul, as \p{Script=...} in site/app.js.
_CJK = ("\u2e80-\u2fdf\u3005\u3007\u3021-\u3029\u3038-\u303b\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff"
        "\U00020000-\U0003134f\u3041-\u309f\u30a0-\u30ff\u31f0-\u31ff\uff66-\uff9f"
        "\u1100-\u11ff\u3130-\u318f\uac00-\ud7af")
# GV appends the Chinese title ("The Violinist 沧海琴声"); ignore a CJK tail after a Latin title.
CJK_TAIL = re.compile(rf"([a-z0-9!?.)])\s+[{_CJK}][^a-z]*$")
TRAILING = re.compile(r"[\s:–-]+$")


def clean_title(title: str) -> str:
    """The title without bracketed notes ("Ah Girl [M]" -> "Ah Girl")."""
    t = TRAILING.sub("", re.sub(r"\s+", " ", BRACKETS.sub("", title))).strip()
    return t or title


def film_key(title: str) -> str:
    """One key per film, whatever the cinema calls it."""
    t = CJK_TAIL.sub(r"\1", clean_title(title).lower(), count=1)
    t = "".join(c for c in unicodedata.normalize("NFKD", t) if not "\u0300" <= c <= "\u036f")  # Amélie -> amelie
    t = re.sub(r"[’']", "", t).replace("&", " and ")
    t = " ".join("".join(c if c.isalnum() else " " for c in t).split())
    return STUDIO.sub("", t, count=1)
