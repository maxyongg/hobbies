import json

from whatson import live
from whatson.models import Item
from whatson.store import Store

NOW = "2026-12-16T20:00:00+08:00"


def item(id, listed=True, alert="sent", first_seen="2026-12-10T08:00:00+08:00"):
    return Item(source="shaw", id=id, title=id.title(), url=f"https://shaw.example/{id}",
                listed=listed, alert=alert, first_seen=first_seen)


def test_keeps_listed_films_and_recent_new_ones_with_their_ratings(tmp_path):
    store = Store(tmp_path / "items.json")
    for i in [item("listed-seed", alert="seed", first_seen="2026-10-29T13:51:00+08:00"),
              item("gone-recent", listed=False),
              item("gone-old", listed=False, first_seen="2026-11-01T08:00:00+08:00"),
              item("gone-seed", listed=False, alert="seed", first_seen="2026-12-15T08:00:00+08:00")]:
        store.items[i.key] = i
    (tmp_path / "ratings.json").write_text(json.dumps({
        "items": {"shaw:listed-seed": "1", "shaw:gone-old": "2"},
        "films": {"1": {"title": "Listed", "imdb": 7.1}, "2": {"title": "Old", "imdb": 6.0}},
        "matches": {"listed seed": {"tmdb": 1}}}))

    live.write(tmp_path / "live.json", store, tmp_path / "ratings.json", NOW)
    data = json.loads((tmp_path / "live.json").read_text())

    assert [i["id"] for i in data["items"]] == ["gone-recent", "listed-seed"]
    assert data["ratings"] == {"items": {"shaw:listed-seed": "1"}, "films": {"1": {"title": "Listed", "imdb": 7.1}}}
    assert data["new_days"] == live.NEW_DAYS


def test_missing_ratings_file_still_writes_items(tmp_path):
    store = Store(tmp_path / "items.json")
    store.items[("shaw", "a")] = item("a")
    live.write(tmp_path / "live.json", store, tmp_path / "ratings.json", NOW)
    data = json.loads((tmp_path / "live.json").read_text())
    assert [i["id"] for i in data["items"]] == ["a"]
    assert data["ratings"] == {"items": {}, "films": {}}
