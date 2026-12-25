#!/usr/bin/env python3
"""radio-tv-fetch against a local copy of the Famelack dataset layout."""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

FETCH = Path(__file__).resolve().parent.parent / "radio-tv-fetch"


def row(nanoid, name, country, streams, languages=("eng",)):
    return {"nanoid": nanoid, "name": name, "sources": {"streams": list(streams)},
            "languages": list(languages), "country": country, "isGeoBlocked": False}


CATALOG = [
    row("TrAAAAAAAAAAA1", "A Haber Radyo", "tr", ["https://tr.example/a.m3u8", "https://tr.example/b"], ["tur"]),
    row("TrAAAAAAAAAAA2", "News Istanbul", "tr", ["http://tr.example/news"], ["tur"]),
    row("UsAAAAAAAAAAA1", "KEXP\nSeattle", "us", ["https://us.example/kexp"]),
    row("UsAAAAAAAAAAA2", "<img src=https://example.invalid/t>", "us", ["https://us.example/x"]),
    row("BadAAAAAAAAAA1", "No stream", "us", ["ftp://bad.example/x"]),
    row("bad id!", "Bad id", "us", ["https://bad.example/x"]),
    row("NoCountryAAAA1", "No country", "", ["https://bad.example/y"]),
    row("TrAAAAAAAAAAA1", "Duplicate", "tr", ["https://tr.example/dup"]),
    {"nanoid": "YtAAAAAAAAAAA1", "name": "News YouTube", "country": "ua", "languages": ["ukr"],
     "isGeoBlocked": True, "sources": {"youtube": ["https://www.youtube-nocookie.com/embed/0jkTYCaRBKA"]}},
    {"nanoid": "YtAAAAAAAAAAA2", "name": "Bad YouTube", "country": "ua", "languages": ["ukr"],
     "isGeoBlocked": False, "sources": {"youtube": ["https://evil.example/embed/0jkTYCaRBKA"]}},
    "not an object",
]


class FamelackFetchTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        data = root / "data"
        (data / "countries").mkdir(parents=True)
        (data / "categories").mkdir()
        (data / "categories/all.json").write_text(json.dumps(CATALOG))
        (data / "categories/news.json").write_text(json.dumps([CATALOG[1]]))
        (data / "countries/tr.json").write_text(json.dumps(CATALOG[:2]))
        (data / "countries_metadata.json").write_text(json.dumps({
            "TR": {"country": "Türkiye"}, "US": {"country": "United States"}, "UA": {"country": "Ukraine"}}))
        self.data = data
        runtime = root / "run"
        runtime.mkdir(mode=0o700)
        self.env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime),
                        XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "share"),
                        FAMELACK_DATA_ROOT=f"file://{data}")

    def tearDown(self):
        self.tmp.cleanup()

    def fetch(self, *args, check=True):
        result = subprocess.run([str(FETCH), *args], env=self.env, capture_output=True, text=True, timeout=60)
        if check:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)
        return result

    def test_world_normalizes_and_filters(self):
        rows = self.fetch("world")
        self.assertEqual({r["uuid"] for r in rows},
                         {"TrAAAAAAAAAAA1", "TrAAAAAAAAAAA2", "UsAAAAAAAAAAA1", "UsAAAAAAAAAAA2", "YtAAAAAAAAAAA1"})
        youtube = next(r for r in rows if r["uuid"] == "YtAAAAAAAAAAA1")
        self.assertEqual(youtube["url"], "https://www.youtube.com/watch?v=0jkTYCaRBKA")
        self.assertEqual(youtube["codec"], "YouTube")
        self.assertEqual(youtube["tags"], "geo-blocked")
        first = next(r for r in rows if r["uuid"] == "TrAAAAAAAAAAA1")
        self.assertEqual(first["name"], "A Haber Radyo")
        self.assertEqual(first["url"], "https://tr.example/a.m3u8")
        self.assertEqual(first["country"], "Türkiye")
        self.assertEqual(first["countryCode"], "TR")
        self.assertEqual(first["language"], "tur")
        self.assertEqual(first["codec"], "Live")
        self.assertIsNone(first["latitude"])
        kexp = next(r for r in rows if r["uuid"] == "UsAAAAAAAAAAA1")
        self.assertNotIn("\n", kexp["name"])
        # Markup-shaped names pass through as data; the UI renders them as plain text.
        self.assertIn("<img", next(r for r in rows if r["uuid"] == "UsAAAAAAAAAAA2")["name"])

    def test_country_search_random_resolve(self):
        self.assertEqual([r["uuid"] for r in self.fetch("country", "tr")], ["TrAAAAAAAAAAA1", "TrAAAAAAAAAAA2"])
        self.assertEqual({r["uuid"] for r in self.fetch("search", "turkey")}, {"TrAAAAAAAAAAA1", "TrAAAAAAAAAAA2"})
        news = self.fetch("search", "news")
        self.assertEqual([r["uuid"] for r in news], ["TrAAAAAAAAAAA2", "YtAAAAAAAAAAA1"])
        self.assertEqual(self.fetch("search", "kexp")[0]["uuid"], "UsAAAAAAAAAAA1")
        self.assertEqual(self.fetch("search", "nothing matches"), [])
        random = self.fetch("random", "TrAAAAAAAAAAA1,TrAAAAAAAAAAA2,UsAAAAAAAAAAA1,YtAAAAAAAAAAA1")
        self.assertEqual([r["uuid"] for r in random], ["UsAAAAAAAAAAA2"])
        self.assertEqual([r["uuid"] for r in self.fetch("resolve", "UsAAAAAAAAAAA1,Missing0000001")], ["UsAAAAAAAAAAA1"])

    def test_search_ignores_case_in_any_script_and_matches_literally(self):
        (self.data / "categories/all.json").write_text(json.dumps([
            row("TrUnicode0001", "CNN TÜRK", "tr", ["https://tr.example/cnn"], ["tur"]),
            row("RuUnicode0001", "Первый канал", "ru", ["https://ru.example/1"], ["rus"]),
            row("UsLiteral0001", "Dot.TV", "us", ["https://us.example/dot"]),
            row("UsLiteral0002", "DotxTV", "us", ["https://us.example/dotx"]),
            row("TrUnicode0002", "Kırmızı İzmir", "tr", ["https://tr.example/k"], ["tur"]),
        ]))
        self.assertEqual([r["uuid"] for r in self.fetch("search", "cnn türk")], ["TrUnicode0001"])
        self.assertEqual([r["uuid"] for r in self.fetch("search", "ПЕРВЫЙ")], ["RuUnicode0001"])
        self.assertEqual([r["uuid"] for r in self.fetch("search", "первый")], ["RuUnicode0001"])
        # Regex metacharacters in the query are literal: "." must not match "x".
        self.assertEqual([r["uuid"] for r in self.fetch("search", "dot.tv")], ["UsLiteral0001"])
        self.assertEqual(self.fetch("search", "(.*"), [])
        # Country names resolve whatever their case.
        # Turkish dotted/dotless i fold to "i" in both directions.
        self.assertEqual([r["uuid"] for r in self.fetch("search", "kirmizi izmir")], ["TrUnicode0002"])
        self.assertEqual([r["uuid"] for r in self.fetch("search", "KIRMIZI")], ["TrUnicode0002"])
        tr = ["TrUnicode0001", "TrUnicode0002"]
        self.assertEqual([r["uuid"] for r in self.fetch("search", "  TÜRKIYE ")], tr)
        self.assertEqual([r["uuid"] for r in self.fetch("search", "TÜRKİYE")], tr)
        self.assertEqual([r["uuid"] for r in self.fetch("search", "Russia")], ["RuUnicode0001"])
        # Language codes match whole codes, in any case.
        self.assertEqual([r["uuid"] for r in self.fetch("search", "RUS")], ["RuUnicode0001"])

    def placed(self, *rows):
        (self.data / "categories/all.json").write_text(json.dumps(list(rows)))
        return {r["uuid"]: r for r in self.fetch("world")}

    def test_coordinates_pass_through(self):
        rows = self.placed(dict(row("GeoAAAAAAAAAA1", "Istanbul TV", "tr", ["https://tr.example/i"]),
                                latitude=41.01, longitude=28.97))
        self.assertEqual(rows["GeoAAAAAAAAAA1"]["latitude"], 41.01)
        self.assertEqual(rows["GeoAAAAAAAAAA1"]["longitude"], 28.97)
        self.assertNotIn("estimatedLocation", rows["GeoAAAAAAAAAA1"])

    def test_estimated_flag_only_with_coordinates(self):
        rows = self.placed(
            dict(row("GeoAAAAAAAAAA1", "Estimated", "tr", ["https://tr.example/e"]),
                 latitude=39.9, longitude=32.85, estimatedLocation=True),
            dict(row("GeoAAAAAAAAAA2", "No place", "tr", ["https://tr.example/n"]), estimatedLocation=True))
        self.assertIs(rows["GeoAAAAAAAAAA1"]["estimatedLocation"], True)
        self.assertIsNone(rows["GeoAAAAAAAAAA2"]["latitude"])
        self.assertNotIn("estimatedLocation", rows["GeoAAAAAAAAAA2"])

    def test_invalid_coordinates_become_null(self):
        bad = [{"latitude": "41.01", "longitude": "28.97"}, {"latitude": 91, "longitude": 28.97},
               {"latitude": 41.01, "longitude": -181}, {"latitude": 41.01}, {"longitude": 28.97}]
        rows = self.placed(*(dict(row(f"GeoAAAAAAAAAA{i}", "Bad", "tr", [f"https://tr.example/{i}"]),
                                  estimatedLocation=True, **coords) for i, coords in enumerate(bad)))
        self.assertEqual(len(rows), len(bad))
        for station in rows.values():
            self.assertIsNone(station["latitude"], station["uuid"])
            self.assertIsNone(station["longitude"], station["uuid"])
            self.assertNotIn("estimatedLocation", station)

    def test_rows_without_coordinates_unchanged(self):
        station = self.fetch("world")[0]
        self.assertEqual(set(station), {
            "kind", "uuid", "name", "url", "homepage", "favicon", "country", "countryCode", "state", "language",
            "tags", "codec", "bitrate", "votes", "clicks", "latitude", "longitude"})

    def test_rows_are_marked_as_tv_and_kept_apart_from_radio(self):
        self.assertEqual({r["kind"] for r in self.fetch("world")}, {"tv"})
        runtime = Path(self.env["XDG_RUNTIME_DIR"]) / "omarchy-radio-atlas"
        self.assertTrue((runtime / "tv/world.json").exists())
        self.assertFalse((runtime / "world.json").exists())
        self.assertFalse((runtime / "results.json").exists())
        cache = Path(self.env["XDG_CACHE_HOME"]) / "omarchy-radio-atlas"
        self.assertTrue((cache / "tv/catalog.json").exists())
        self.fetch("country", "tr")
        self.assertTrue((cache / "tv/countries/TR.json").exists())
        self.assertFalse((cache / "countries").exists())

    def test_random_skips_recent_tv_channels_only(self):
        state = Path(self.env["XDG_DATA_HOME"]) / "radio-atlas"
        state.mkdir(parents=True)
        recent = [dict(kind="tv", uuid=uuid) for uuid in
                  ("TrAAAAAAAAAAA1", "TrAAAAAAAAAAA2", "UsAAAAAAAAAAA1", "YtAAAAAAAAAAA1")]
        # A radio station that happens to share an id must not hide a channel.
        recent.append(dict(uuid="UsAAAAAAAAAAA2"))
        (state / "state.json").write_text(json.dumps(dict(favorites=[], recent=recent, volume=70)))
        self.assertEqual([r["uuid"] for r in self.fetch("random")], ["UsAAAAAAAAAAA2"])

    def test_united_kingdom_uses_the_globe_country_code(self):
        channels = [row("UkAAAAAAAAAAA1", "London Live", "uk", ["https://uk.example/l"]),
                    row("UkAAAAAAAAAAA2", "Channel North", "UK", ["https://uk.example/n"])]
        (self.data / "categories/all.json").write_text(json.dumps(CATALOG + channels))
        (self.data / "countries/uk.json").write_text(json.dumps(channels))
        (self.data / "countries_metadata.json").write_text(json.dumps({"UK": {"country": "United Kingdom"}}))
        world = {r["uuid"]: r for r in self.fetch("world")}
        self.assertEqual(world["UkAAAAAAAAAAA1"]["countryCode"], "GB")
        self.assertEqual(world["UkAAAAAAAAAAA1"]["country"], "United Kingdom")
        ids = ["UkAAAAAAAAAAA1", "UkAAAAAAAAAAA2"]
        # Clicking the country on the globe asks for GB.
        self.assertEqual([r["uuid"] for r in self.fetch("country", "GB")], ids)
        self.assertEqual({r["countryCode"] for r in self.fetch("country", "gb")}, {"GB"})
        self.assertEqual([r["uuid"] for r in self.fetch("search", "United Kingdom")], ids)
        # Without the country file, the catalog still answers.
        (self.data / "countries/uk.json").unlink()
        cache = Path(self.env["XDG_CACHE_HOME"]) / "omarchy-radio-atlas/tv/countries/GB.json"
        cache.unlink()
        self.assertEqual([r["uuid"] for r in self.fetch("country", "GB")], ids)

    def test_nsfw_tag(self):
        rows = self.placed(dict(row("NsfwAAAAAAAAA1", "Late", "us", ["https://us.example/l"]), isNsfw=True),
                           dict(row("NsfwAAAAAAAAA2", "Day", "us", ["https://us.example/d"]), isNsfw="yes"))
        self.assertEqual(rows["NsfwAAAAAAAAA1"]["tags"], "nsfw")
        self.assertEqual(rows["NsfwAAAAAAAAA2"]["tags"], "")
        (self.data / "categories/movies.json").write_text(json.dumps([
            dict(row("NsfwAAAAAAAAA1", "Late", "us", ["https://us.example/l"]), isNsfw=True, isGeoBlocked=True)]))
        self.assertEqual(self.fetch("search", "movies")[0]["tags"], "movies, nsfw, geo-blocked")

    def test_rejects_invalid_input(self):
        for args in (["country", "t1"], ["search", " "], ["search", "x" * 129],
                     ["random", "bad id!"], ["resolve", "a,b"], ["nope"]):
            self.assertEqual(self.fetch(*args, check=False).returncode, 2, args)

    def test_unavailable_source_fails_cleanly(self):
        self.env["FAMELACK_DATA_ROOT"] = "file:///nonexistent-famelack"
        result = self.fetch("world", check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Famelack", result.stderr)


if __name__ == "__main__":
    unittest.main()
