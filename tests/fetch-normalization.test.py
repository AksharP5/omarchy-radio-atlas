"""Normalize directory streams with isolated network and storage fixtures."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


PROJECT = Path(__file__).resolve().parents[1]


class FetchNormalizationTest(unittest.TestCase):
    def test_empty_resolved_stream_uses_original_url(self):
        cases = [
            ({"url_resolved": ""}, "https://example.com/original"),
            ({"url_resolved": "\r\n\t"}, "https://example.com/original"),
            ({"url_resolved": None}, "https://example.com/original"),
            ({}, "https://example.com/original"),
            ({"url_resolved": "https://example.com/resolved\n"}, "https://example.com/resolved"),
            ({"url_resolved": "file:///tmp/stream"}, None),
            ({"url_resolved": "", "url": "file:///tmp/stream"}, None),
            ({"url_resolved": "", "url": ""}, None),
        ]
        stations = [dict(stationuuid=f"{index:08x}-1234-1234-1234-123456789abc",
                         name=f"Station {index}", countrycode="US",
                         **{"url": "https://example.com/original", **fields})
                    for index, (fields, _) in enumerate(cases)]
        expected = [(station["stationuuid"], url)
                    for station, (_, url) in zip(stations, cases) if url is not None]
        with tempfile.TemporaryDirectory(prefix="radio-atlas-normalization-") as directory:
            root = Path(directory)
            payload = root / "stations.json"
            payload.write_text(json.dumps(stations))
            environment = dict(os.environ, XDG_RUNTIME_DIR=str(root / "runtime"),
                               XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "data"),
                               PATH=f"{PROJECT / 'tests/fixtures'}:{os.environ['PATH']}",
                               RADIO_ATLAS_TEST_CURL_PAYLOAD=str(payload))
            for arguments in [("world-more",),
                              ("resolve", ",".join(station["stationuuid"] for station in stations))]:
                with self.subTest(action=arguments[0]):
                    result = subprocess.run([str(PROJECT / "radio-fetch"), *arguments],
                                            env=environment, capture_output=True, text=True, timeout=5)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual([(row["uuid"], row["url"]) for row in json.loads(result.stdout)],
                                     expected)

    def test_known_locations_replace_directory_coordinates(self):
        known = json.loads((PROJECT / "assets/station-locations.json").read_text())
        located = next(uuid for uuid, value in known.items() if isinstance(value, list) and len(value) == 2)
        approximate = next(uuid for uuid, value in known.items() if isinstance(value, list) and len(value) == 3)
        dropped = next(uuid for uuid, value in known.items() if value == 0)
        untouched = "ffffffff-1234-1234-1234-123456789abc"
        self.assertNotIn(untouched, known)
        stations = [dict(stationuuid=uuid, name="Station", countrycode="US",
                         url="https://example.com/stream", geo_lat=1.5, geo_long=2.5)
                    for uuid in (located, approximate, dropped, untouched)]
        with tempfile.TemporaryDirectory(prefix="radio-atlas-locations-") as directory:
            root = Path(directory)
            payload = root / "stations.json"
            payload.write_text(json.dumps(stations))
            environment = dict(os.environ, XDG_RUNTIME_DIR=str(root / "runtime"),
                               XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "data"),
                               PATH=f"{PROJECT / 'tests/fixtures'}:{os.environ['PATH']}",
                               RADIO_ATLAS_TEST_CURL_PAYLOAD=str(payload))
            result = subprocess.run([str(PROJECT / "radio-fetch"), "resolve",
                                     ",".join(station["stationuuid"] for station in stations)],
                                    env=environment, capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            rows = {row["uuid"]: row for row in json.loads(result.stdout)}
        self.assertEqual([rows[located]["latitude"], rows[located]["longitude"]], known[located])
        self.assertNotIn("estimatedLocation", rows[located])
        self.assertEqual([rows[approximate]["latitude"], rows[approximate]["longitude"]],
                         known[approximate][:2])
        self.assertIs(rows[approximate]["estimatedLocation"], True)
        self.assertIsNone(rows[dropped]["latitude"])
        self.assertIsNone(rows[dropped]["longitude"])
        self.assertEqual([rows[untouched]["latitude"], rows[untouched]["longitude"]], [1.5, 2.5])

    def test_new_locations_file_refreshes_older_cache(self):
        uuid = "ffffffff-1234-1234-1234-123456789abc"
        station = dict(stationuuid=uuid, name="Fresh", countrycode="US",
                       url="https://example.com/stream", geo_lat=1.5, geo_long=2.5)
        cached = dict(uuid=uuid, name="Cached", url="https://example.com/stream",
                      countryCode="US", latitude=9, longitude=9)
        for offset, expected in ((-60, "Fresh"), (60, "Cached")):
            with self.subTest(offset=offset), \
                    tempfile.TemporaryDirectory(prefix="radio-atlas-stale-") as directory:
                root = Path(directory)
                payload = root / "stations.json"
                payload.write_text(json.dumps([station]))
                cache = root / "cache/omarchy-radio-atlas/world.json"
                cache.parent.mkdir(parents=True)
                cache.write_text(json.dumps([cached]))
                # Keep the list within its normal lifetime, on either side of the file.
                shadow = root / "plugin"
                shutil.copytree(PROJECT, shadow, ignore=shutil.ignore_patterns(".git", "tests", "docs", "*.gif", "*.png"))
                now = time.time()
                os.utime(cache, (now - 600, now - 600))
                os.utime(shadow / "assets/station-locations.json", (now - 600 - offset, now - 600 - offset))
                environment = dict(os.environ, XDG_RUNTIME_DIR=str(root / "runtime"),
                                   XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "data"),
                                   PATH=f"{PROJECT / 'tests/fixtures'}:{os.environ['PATH']}",
                                   RADIO_ATLAS_TEST_CURL_PAYLOAD=str(payload))
                result = subprocess.run([str(shadow / "radio-fetch"), "world"], env=environment,
                                        capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(result.stdout)[0]["name"], "Cached")
                deadline = time.time() + (5 if expected == "Fresh" else 1)
                while time.time() < deadline:
                    if json.loads(cache.read_text())[0]["name"] == "Fresh":
                        break
                    time.sleep(0.05)
                self.assertEqual(json.loads(cache.read_text())[0]["name"], expected)


if __name__ == "__main__":
    unittest.main()
