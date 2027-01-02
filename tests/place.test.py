"""Place stations by rule from a tiny offline GeoNames fixture."""
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
import zipfile


PROJECT = Path(__file__).resolve().parents[1]
PLACE = PROJECT / "radio-place"

# name, other names, latitude, longitude, country, admin-1, admin-2, population
TOWNS = [
    ("New York City", "New York", 40.71427, -74.00597, "US", "NY", "", 8804190),
    ("Buffalo", "", 42.88645, -78.87837, "US", "NY", "029", 278349),
    ("Rochester", "", 43.15478, -77.61556, "US", "NY", "055", 209802),
    ("Newark", "", 40.73566, -74.17237, "US", "NJ", "013", 281944),
    ("Trenton", "", 40.21705, -74.74294, "US", "NJ", "021", 84225),
    ("Kansas City", "", 39.09973, -94.57857, "US", "MO", "095", 475378),
    ("Kansas City", "", 39.11417, -94.62746, "US", "KS", "209", 151306),
    ("Wichita", "", 37.69224, -97.33754, "US", "KS", "173", 389965),
    ("Los Angeles", "", 34.05223, -118.24368, "US", "CA", "037", 3971883),
    ("Sacramento", "", 38.58157, -121.4944, "US", "CA", "067", 490712),
    ("Denver", "", 39.73915, -104.9847, "US", "CO", "031", 682545),
    ("Limon", "", 39.26388, -103.69217, "US", "CO", "073", 5600),
    ("Augusta", "", 44.31062, -69.77949, "US", "ME", "011", 18471),
    ("Augusta", "", 33.47097, -81.97484, "US", "GA", "245", 197166),
    ("Atlanta", "", 33.749, -84.38798, "US", "GA", "121", 463878),
    ("Smalltown", "", 32.5, -83.5, "US", "GA", "001", 6000),
    ("Dublin", "Baile Atha Cliath", 53.33306, -6.24889, "IE", "L", "33", 1024027),
    ("Cork", "Corcaigh", 51.89797, -8.47061, "IE", "M", "04", 190384),
    ("Paris", "", 48.85341, 2.3488, "FR", "11", "75", 2138551),
    ("Saint-Denis", "", -20.88231, 55.4504, "RE", "RE", "974", 137195),
    ("Krakow", "Kraków", 50.06143, 19.93658, "PL", "77", "1261", 804237),
    ("Warsaw", "Warszawa", 52.22977, 21.01178, "PL", "78", "1465", 1702139),
    ("Berlin", "", 52.52437, 13.41053, "DE", "16", "00", 3426354),
    ("Munich", "Muenchen,München,Мюнхен", 48.13743, 11.57549, "DE", "02", "091", 1260391),
    ("Nuremberg", "Nürnberg", 49.45421, 11.07752, "DE", "02", "095", 515543),
    ("Santiago", "", -33.45694, -70.64827, "CL", "12", "", 4837295),
    ("Hanga Roa", "", -27.15253, -109.42438, "CL", "01", "", 7322),
]
REGIONS = [
    ("US.NY", "New York"), ("US.NJ", "New Jersey"), ("US.MO", "Missouri"), ("US.KS", "Kansas"),
    ("US.CA", "California"), ("US.CO", "Colorado"), ("US.ME", "Maine"), ("US.GA", "Georgia"),
    ("IE.L", "Leinster"), ("IE.M", "Munster"), ("DE.16", "Berlin"), ("DE.02", "Bavaria"),
    ("PL.77", "Lesser Poland"), ("PL.78", "Mazovia"),
]
CURL = """#!/usr/bin/env python3
import os, shutil, sys, time
from pathlib import Path
root = Path(os.environ["PLACE_TEST_ROOT"])
arguments = sys.argv[1:]
with (root / "curl.log").open("a") as log:
    log.write("\\t".join(arguments) + "\\n")
time.sleep(float(os.environ.get("PLACE_TEST_DELAY", "0")))
if os.environ.get("PLACE_TEST_FAIL"):
    sys.exit(7)
url = [a for a in arguments if a.startswith("https://")][0]
source = root / "downloads" / url.rsplit("/", 1)[1] if "geonames.org" in url else root / "stations.json"
shutil.copy(source, arguments[arguments.index("--output") + 1])
"""


def distance(row, latitude, longitude):
    a, b, c, d = map(math.radians, (row["latitude"], row["longitude"], latitude, longitude))
    return 12742 * math.asin(math.sqrt(math.sin((c - a) / 2) ** 2
                                       + math.cos(a) * math.cos(c) * math.sin((d - b) / 2) ** 2))


def station(name, country, state="", latitude=None, longitude=None, uuid="0d852bc8-3e82-4ad6-a945-5a81e2496b5f"):
    return {"uuid": uuid, "name": name, "countryCode": country, "state": state,
            "latitude": latitude, "longitude": longitude}


class Fixture:
    def __init__(self, directory):
        self.root = Path(directory)
        self.cache = self.root / "cache/omarchy-radio-atlas"
        self.index = self.cache / "places.sqlite"
        (self.root / "bin").mkdir()
        (self.root / "downloads").mkdir()
        curl = self.root / "bin/curl"
        curl.write_text(CURL)
        curl.chmod(0o755)
        self.write_towns(TOWNS)
        (self.root / "downloads/admin1CodesASCII.txt").write_text(
            "".join(f"{code}\t{name}\t{name}\t{number}\n" for number, (code, name) in enumerate(REGIONS)))
        self.environment = dict(os.environ, XDG_CACHE_HOME=str(self.root / "cache"), HOME=str(self.root),
                                PLACE_TEST_ROOT=str(self.root), PATH=f"{self.root / 'bin'}:{os.environ['PATH']}")

    def write_towns(self, towns):
        lines = []
        for number, (name, others, latitude, longitude, country, first, second, people) in enumerate(towns, 1):
            lines.append("\t".join([str(number), name, name, others, str(latitude), str(longitude), "P", "PPL",
                                    country, "", first, second, "", "", str(people), "", "", "", ""]))
        with zipfile.ZipFile(self.root / "downloads/cities5000.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("cities5000.txt", "\n".join(lines) + "\n")

    def run(self, *arguments, rows=None, **environment):
        return subprocess.run(["python3", str(PLACE), *arguments], input=None if rows is None else json.dumps(rows),
                              env=dict(self.environment, **environment), capture_output=True, text=True, timeout=20)

    def refresh(self, **environment):
        return self.run("refresh", **environment)

    def downloads(self):
        log = self.root / "curl.log"
        return log.read_text().splitlines() if log.exists() else []


class PlaceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory(prefix="radio-atlas-place-")
        cls.fixture = Fixture(cls.directory.name)
        result = cls.fixture.refresh()
        assert result.returncode == 0, result.stderr

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def place(self, *rows, arguments=()):
        result = self.fixture.run(*arguments, rows=list(rows))
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def assert_kept(self, row):
        self.assertEqual(self.place(row), [dict(row, locationChecked=True)])

    def assert_near(self, row, latitude, longitude, limit=6):
        self.assertIs(row.get("estimatedLocation"), True)
        self.assertLess(distance(row, latitude, longitude), limit)

    def test_dot_far_outside_its_state_moves_into_the_state(self):
        placed, = self.place(station("101 SMOOTH JAZZ", "US", "California", 39.348104, -103.974609))
        self.assertIs(placed["estimatedLocation"], True)
        self.assertLess(min(distance(placed, 34.05223, -118.24368), distance(placed, 38.58157, -121.4944)), 6)

    def test_dot_far_out_with_no_state_is_no_position(self):
        placed, = self.place(station("Cork Sound", "IE", "", -45.0, -30.0))
        self.assert_near(placed, 51.89797, -8.47061)
        placed, = self.place(station("Radio Eins", "DE", "", -56.97, -55.55))
        self.assertIs(placed["estimatedLocation"], True)
        self.assertLess(min(distance(placed, *town[2:4]) for town in TOWNS if town[4] == "DE"), 6)

    def test_dots_with_no_state_near_a_town_or_their_country_stay(self):
        self.assert_kept(station("Radio Eins", "PL", "", 34.06, -118.25))  # in a town abroad: may be right
        self.assert_kept(station("Radio Eins", "FR", "", -20.9, 55.45))  # in an overseas territory
        self.assert_kept(station("Radio Eins", "IE", "", 50.0, -25.0))  # out at sea, but not far
        self.assert_kept(station("Radio Eins", "US", "", 45.0, -110.0))  # far from towns, inside the country

    def test_dot_on_a_remote_island_of_its_country_stays_marked_as_checked(self):
        self.assert_kept(station("Radio Manukena", "CL", "", -27.1497, -109.4249))  # Easter Island

    def test_positions_it_gives_are_marked_and_dots_it_cannot_check_are_not(self):
        placed, = self.place(station("Radio Eins", "DE", "Bavaria", 51.1657, 10.4515))
        self.assertIs(placed["locationChecked"], True)
        for row in (station("Radio Eins", "US", "Atlantis", 25.0, -40.0), station("Radio Eins", "ZZ", "", 25.0, -40.0)):
            self.assertEqual(self.place(row), [row])
        self.assert_kept(station("Radio Eins", "US", "Atlantis", 40.75, -74.0))  # an unknown state, among its towns

    def test_town_shared_by_two_states_uses_the_listed_state(self):
        placed, = self.place(station("Antenna Web Augusta", "US", "Georgia", 44.3106, -69.7795))
        self.assert_near(placed, 33.47097, -81.97484)

    def test_placeholder_country_centre_is_no_position(self):
        placed, = self.place(station("Radio Eins", "DE", "Bavaria", 51.1657, 10.4515))
        self.assertIs(placed["estimatedLocation"], True)
        self.assertLess(min(distance(placed, 48.13743, 11.57549), distance(placed, 49.45421, 11.07752)), 6)

    def test_zero_zero_is_no_position(self):
        placed, = self.place(station("Cork Community Radio", "IE", "", 0, 0))
        self.assert_near(placed, 51.89797, -8.47061)

    def test_dots_in_border_metros_stay(self):
        self.assert_kept(station("WXYZ", "US", "New Jersey", 40.7128, -74.1))
        self.assert_kept(station("KXYZ", "US", "Kansas", 39.0997, -94.5786))
        self.assert_kept(station("Jersey Shore Sound", "US", "New Jersey", 40.7128, -74.006))

    def test_dot_near_the_town_in_its_name_stays_when_the_state_disagrees(self):
        self.assert_kept(station("Cork's RedFM", "IE", "Dublin", 51.878568, -8.516979))
        self.assert_kept(station("Cork’s RedFM", "IE", "Dublin", 51.878568, -8.516979))

    def test_dot_in_a_real_town_stays_when_the_state_disagrees(self):
        self.assert_kept(station("Unnamed", "US", "California", 39.7392, -104.9847))

    def test_new_york_city_point_moves_only_for_a_town_upstate(self):
        placed, = self.place(station("Buffalo Rock Radio", "US", "New York", 40.7128, -74.006))
        # "buffalo" is an everyday word in station names, so it proves nothing.
        self.assertNotIn("estimatedLocation", placed)
        placed, = self.place(station("Rochester Free Radio", "US", "New York", 40.7128, -74.006))
        self.assert_near(placed, 43.15478, -77.61556)
        self.assert_kept(station("Rochester New York Radio", "US", "New York", 40.7128, -74.006))

    def test_town_in_the_name_places_a_station_without_coordinates(self):
        placed, = self.place(station("Радио Мюнхен", "DE"))
        self.assert_near(placed, 48.13743, 11.57549)

    def test_everyday_words_are_not_towns(self):
        names = {round(self.place(station("Smooth Jazz Paradise Radio", "US", "Georgia", uuid=f"{n:08x}-1111"))[0]
                       ["latitude"]) for n in range(3)}
        self.assertTrue(names <= {32, 33, 34})

    def test_local_region_names_are_understood(self):
        for placed in self.place(*(station("Radio Eins", "DE", "Bayern", uuid=f"{n:08x}-1111") for n in range(12))):
            self.assertLess(min(distance(placed, 48.13743, 11.57549), distance(placed, 49.45421, 11.07752)), 6)

    def test_letters_without_a_plain_form_are_understood(self):
        for placed in self.place(*(station("Radio Eins", "PL", "Małopolskie", uuid=f"{n:08x}-1111") for n in range(12))):
            self.assert_near(placed, 50.06143, 19.93658)

    def test_territory_listed_as_a_state_is_not_placed_on_the_mainland(self):
        for placed in self.place(*(station("Radio Eins", "FR", "La Réunion", uuid=f"{n:08x}-1111") for n in range(4))):
            self.assert_near(placed, -20.88231, 55.4504)
            self.assertEqual(placed["countryCode"], "FR")

    def test_region_in_the_name_is_used_when_no_state_is_listed(self):
        for placed in self.place(*(station("Colorado Public Radio", "US", uuid=f"{n:08x}-1111") for n in range(12))):
            self.assertLess(min(distance(placed, 39.73915, -104.9847), distance(placed, 39.26388, -103.69217)), 6)

    def test_name_population_limits_name_matches_only(self):
        row = station("Smalltown Television", "US", "Georgia")
        self.assert_near(self.place(row)[0], 32.5, -83.5)
        placed, = self.place(row, arguments=("--name-population", "15000"))
        self.assertIs(placed["estimatedLocation"], True)

    def test_estimated_position_is_placed_again(self):
        placed, = self.place(dict(station("Cork TV", "IE", "", 53.9, -7.9), estimatedLocation=True))
        self.assert_near(placed, 51.89797, -8.47061)

    def test_unknown_country_and_odd_rows_pass_through(self):
        rows = [station("Nowhere", "ZZ"), station("No country", ""),
                {"uuid": 5, "name": None, "countryCode": None, "state": ["x"], "latitude": "12", "longitude": {}}, "text"]
        self.assertEqual(self.place(*rows), rows)

    def test_other_fields_order_and_count_survive(self):
        rows = [dict(station(f"Station {n}", "US", uuid=f"{n:08x}-1111"), tags="köln", clicks=n) for n in range(20)]
        placed = self.place(*rows)
        self.assertEqual([(r["uuid"], r["tags"], r["clicks"]) for r in placed],
                         [(r["uuid"], r["tags"], r["clicks"]) for r in rows])
        self.assertGreater(len({(r["latitude"], r["longitude"]) for r in placed}), 15)

    def test_places_are_the_same_every_run_alone_or_in_a_list(self):
        rows = [station("Station", "US", state, uuid=f"{n:08x}-1111")
                for n, state in enumerate(["", "Georgia", "California", "New York"] * 5)]
        together = self.place(*rows)
        self.assertEqual(together, self.place(*rows))
        self.assertEqual(together[7:8], self.place(rows[7]))
        # Pinned so another machine or Python version gives the same dot.
        self.assertEqual([[r["latitude"], r["longitude"]] for r in together[:2]], PINNED)

    def test_bad_input_fails_without_output(self):
        for text in ("{}", "[", ""):
            result = subprocess.run(["python3", str(PLACE)], input=text, env=self.fixture.environment,
                                    capture_output=True, text=True, timeout=20)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stdout, "")


PINNED = [[40.69746, -73.99717], [33.45661, -81.98316]]


class PlaceNamesTest(unittest.TestCase):
    def test_bundled_areas_are_complete_codes(self):
        names = json.loads((PROJECT / "assets/place-names.json").read_text())["regions"]
        # "08." would mean every town of area 08 whose district is unknown.
        wrong = [(country, key, areas) for country, keys in names.items() for key, areas in keys.items()
                 if not areas or any(not part for area in areas.split() for part in area.split("."))]
        self.assertEqual(wrong[:3], [])


class RefreshTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="radio-atlas-place-")
        self.addCleanup(directory.cleanup)
        self.fixture = Fixture(directory.name)

    def test_rows_are_unchanged_without_an_index_and_nothing_is_downloaded(self):
        rows = [station("Cork", "IE")]
        result = self.fixture.run(rows=rows)
        self.assertEqual((result.returncode, json.loads(result.stdout)), (0, rows))
        self.assertEqual(self.fixture.downloads(), [])

    def test_damaged_index_leaves_rows_unchanged_and_is_rebuilt(self):
        self.fixture.cache.mkdir(parents=True)
        self.fixture.index.write_bytes(b"not a database" * 100)
        rows = [station("Cork", "IE")]
        result = self.fixture.run(rows=rows)
        self.assertEqual((result.returncode, json.loads(result.stdout)), (0, rows))
        self.assertEqual(self.fixture.refresh().returncode, 0)
        self.assertIs(json.loads(self.fixture.run(rows=rows).stdout)[0].get("estimatedLocation"), True)

    def test_download_is_bounded_https_and_ignores_user_configuration(self):
        self.assertEqual(self.fixture.refresh().returncode, 0)
        calls = [line.split("\t") for line in self.fixture.downloads()]
        self.assertEqual([call[-1] for call in calls],
                         ["https://download.geonames.org/export/dump/cities5000.zip",
                          "https://download.geonames.org/export/dump/admin1CodesASCII.txt"])
        for call in calls:
            self.assertEqual(call[0], "-q")
            self.assertEqual(call[call.index("--proto") + 1], "=https")
            for option in ("--max-filesize", "--max-time", "--connect-timeout"):
                self.assertGreater(int(call[call.index(option) + 1]), 0)
            self.assertTrue(call[call.index("--user-agent") + 1].startswith("Radio Atlas/"))

    def test_recent_index_is_not_downloaded_again_and_an_old_one_is(self):
        self.fixture.refresh()
        self.fixture.refresh()
        self.assertEqual(len(self.fixture.downloads()), 2)
        old = time.time() - 40 * 86400
        os.utime(self.fixture.index, (old, old))
        self.fixture.refresh()
        self.assertEqual(len(self.fixture.downloads()), 4)

    def test_failed_refresh_keeps_the_old_index_and_waits_before_retrying(self):
        self.fixture.refresh()
        before = self.fixture.index.read_bytes()
        old = time.time() - 40 * 86400
        os.utime(self.fixture.index, (old, old))
        self.assertNotEqual(self.fixture.refresh(PLACE_TEST_FAIL="1").returncode, 0)
        self.assertEqual(self.fixture.index.read_bytes(), before)
        calls = len(self.fixture.downloads())
        self.assertEqual(self.fixture.refresh().returncode, 0)
        self.assertEqual(len(self.fixture.downloads()), calls)

    def test_bad_downloads_never_become_the_index(self):
        archive = self.fixture.root / "downloads/cities5000.zip"
        good = archive.read_bytes()
        for payload in (b"<html>busy</html>", good[:len(good) // 2]):
            archive.write_bytes(payload)
            self.assertNotEqual(self.fixture.refresh().returncode, 0)
            self.assertFalse(self.fixture.index.exists())
            (self.fixture.cache / "places.failed").unlink()
        self.fixture.write_towns([])
        self.assertNotEqual(self.fixture.refresh().returncode, 0)
        self.assertFalse(self.fixture.index.exists())
        self.assertEqual([p.name for p in self.fixture.cache.iterdir() if p.is_dir()], [])

    def test_any_damaged_archive_is_a_failure_that_waits_before_retrying(self):
        archive = self.fixture.root / "downloads/cities5000.zip"
        good = archive.read_bytes()
        data = 30 + len("cities5000.txt")
        corrupt = good[:data] + b"\xff\xff" + good[data + 2:]  # zlib.error
        unsupported = bytearray(good)  # NotImplementedError
        unsupported[8] = unsupported[good.rfind(b"PK\x01\x02") + 10] = 99
        for payload in (corrupt, bytes(unsupported)):
            with self.subTest(payload=payload[:12]):
                archive.write_bytes(payload)
                result = self.fixture.refresh()
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("Traceback", result.stderr)
                self.assertTrue((self.fixture.cache / "places.failed").exists())
                calls = len(self.fixture.downloads())
                self.assertEqual(self.fixture.refresh().returncode, 0)
                self.assertEqual(len(self.fixture.downloads()), calls)
                self.assertEqual([p.name for p in self.fixture.cache.iterdir() if p.is_dir()], [])
                (self.fixture.cache / "places.failed").unlink()

    def test_stopped_refresh_removes_its_files(self):
        command = ["python3", str(PLACE), "refresh"]
        process = subprocess.Popen(command, env=dict(self.fixture.environment, PLACE_TEST_DELAY="10"))
        deadline = time.monotonic() + 10
        while not (self.fixture.root / "curl.log").exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.05)
        self.assertTrue([p for p in self.fixture.cache.iterdir() if p.is_dir()])
        process.terminate()
        process.wait(10)
        self.assertEqual([p.name for p in self.fixture.cache.iterdir() if p.is_dir()], [])

    def test_refresh_sweeps_only_its_own_old_leftovers(self):
        self.fixture.cache.mkdir(parents=True)
        old = time.time() - 2 * 3600
        names = ("places.k2x_9q0a", "places.recent00", "places.notours", "countries", "places.olddir99x")
        for name in names:
            (self.fixture.cache / name).mkdir()
            (self.fixture.cache / name / "part").write_text("x")
        for name in ("places.k2x_9q0a", "places.notours", "countries", "places.olddir99x"):
            os.utime(self.fixture.cache / name, (old, old))
        self.assertEqual(self.fixture.refresh().returncode, 0)
        self.assertEqual(sorted(p.name for p in self.fixture.cache.iterdir() if p.is_dir()),
                         ["countries", "places.notours", "places.olddir99x", "places.recent00"])

    def test_two_refreshes_at_once_download_once(self):
        command = ["python3", str(PLACE), "refresh"]
        environment = dict(self.fixture.environment, PLACE_TEST_DELAY="0.5")
        running = [subprocess.Popen(command, env=environment) for _ in range(2)]
        self.assertEqual([process.wait(20) for process in running], [0, 0])
        self.assertEqual(len(self.fixture.downloads()), 2)


class FetchTest(unittest.TestCase):
    """radio-fetch with a directory that lists one station without coordinates."""

    UUID = "0d852bc8-3e82-4ad6-a945-5a81e2496b5f"

    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="radio-atlas-place-")
        self.addCleanup(directory.cleanup)
        self.fixture = Fixture(directory.name)
        (self.fixture.root / "stations.json").write_text(json.dumps([{
            "stationuuid": self.UUID, "name": "Cork Community Radio", "countrycode": "IE",
            "url": "https://example.com/stream", "geo_lat": None, "geo_long": None}]))
        self.environment = dict(
            self.fixture.environment, XDG_RUNTIME_DIR=str(self.fixture.root / "runtime"),
            XDG_DATA_HOME=str(self.fixture.root / "data"),
            PATH=f"{self.fixture.root / 'bin'}:{PROJECT / 'tests/fixtures'}:{os.environ['PATH']}")

    def fetch(self, *arguments):
        result = subprocess.run([str(PROJECT / "radio-fetch"), *arguments], env=self.environment,
                                capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def wait_for(self, ready):
        deadline = time.monotonic() + 15
        while not ready():
            self.assertLess(time.monotonic(), deadline, "background work did not finish")
            time.sleep(0.05)

    def test_first_list_loads_at_once_and_is_placed_when_the_index_is_ready(self):
        row, = self.fetch("world")
        self.assertIsNone(row["latitude"])
        self.assertNotIn("estimatedLocation", row)
        self.wait_for(self.fixture.index.exists)
        # The cached list is older than the index, so serving it also replaces it.
        world = self.fixture.cache / "world.json"
        os.utime(world, (time.time() - 60,) * 2)
        self.fetch("world")
        self.wait_for(lambda: "estimatedLocation" in world.read_text())
        row, = self.fetch("world")
        self.assertLess(distance(row, 51.89797, -8.47061), 1)

    def test_every_kind_of_list_is_placed(self):
        self.assertEqual(self.fixture.refresh().returncode, 0)
        for arguments in (("world",), ("world-more",), ("country", "IE"), ("search", "cork"), ("random",),
                          ("resolve", self.UUID)):
            with self.subTest(arguments[0]):
                row, = self.fetch(*arguments)
                self.assertIs(row.get("estimatedLocation"), True)
                self.assertLess(distance(row, 51.89797, -8.47061), 1)

    def test_country_list_older_than_the_index_is_replaced(self):
        self.fetch("country", "IE")
        self.assertEqual(self.fixture.refresh().returncode, 0)
        cached = self.fixture.cache / "countries/IE.json"
        os.utime(cached, (time.time() - 60,) * 2)
        self.fetch("country", "IE")
        self.wait_for(lambda: "estimatedLocation" in cached.read_text())


if __name__ == "__main__":
    unittest.main()
