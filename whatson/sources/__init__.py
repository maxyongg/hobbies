"""Source registry. To add a source: write a module with a Source subclass, list it here.

Sources with alerts = False appear in the web app but never push.
"""

from .afa import AsianFilmArchive
from .base import Source, SourceError
from .filmhouse import Filmhouse
from .gv import GoldenVillage
from .objectifs import Objectifs
from .sfs import SingaporeFilmSociety
from .shaw import Shaw

SOURCES: list[Source] = [
    Filmhouse(), Shaw(), AsianFilmArchive(),  # alert on new films
    GoldenVillage(), SingaporeFilmSociety(), Objectifs(),  # web app only
]

__all__ = ["SOURCES", "Source", "SourceError"]
