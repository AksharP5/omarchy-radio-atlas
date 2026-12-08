"""Unit tests for the bounded YouTube helper used by the YouTube tab."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import signal
import stat
import subprocess
import sys
import tempfile
import time
import time
import unittest
from unittest import mock

sys.dont_write_bytecode = True  # importing the helper must not drop __pycache__ in the plugin


PROJECT = Path(__file__).resolve().parents[1]
LOADER = importlib.machinery.SourceFileLoader(
    "radio_youtube", str(PROJECT / "radio-youtube"))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
youtube = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(youtube)

VIDEO_ID = "Yf_O2NH3Q_c"
PLAYLIST_ID = "PL_mlKCI05giAaANakjFt0IKCtI1n9ju76"


class RowConversionTest(unittest.TestCase):
    def test_ids_are_synthetic_hex(self):
        self.assertEqual(youtube.video_uuid(VIDEO_ID), ("yt:" + VIDEO_ID).encode().hex())
        self.assertEqual(youtube.video_uuid(VIDEO_ID), "79743a59665f4f324e4833515f63")
        self.assertEqual(youtube.playlist_uuid("LM"), "7974703a4c4d")
        self.assertEqual(len(youtube.playlist_uuid(PLAYLIST_ID)),
                         len("ytp:" + PLAYLIST_ID) * 2)

    def test_video_row_normalizes_fields(self):
        row = youtube.video_row({
            "id": VIDEO_ID,
            "title": "  Amore\u0000 Proibito\n",
            "uploader": "View full playlist",
            "duration": 164,
        })
        self.assertEqual(row["uuid"], "79743a59665f4f324e4833515f63")
        self.assertEqual(row["name"], "Amore Proibito")
        self.assertEqual(row["uploader"], "")
        self.assertEqual(row["duration"], 164)
        self.assertEqual(row["source"], "youtube")
        self.assertEqual(row["url"], "https://www.youtube.com/watch?v=" + VIDEO_ID)
        self.assertEqual(row["favicon"], "https://i.ytimg.com/vi/" + VIDEO_ID + "/hqdefault.jpg")
        self.assertIsNone(row["latitude"])

    def test_private_and_deleted_rows_are_hidden(self):
        for title in ("[Private video]", "[Deleted video]", "[unavailable video]"):
            self.assertIsNone(youtube.video_row({"id": VIDEO_ID, "title": title}))

    def test_video_row_rejects_bad_ids_and_durations(self):
        self.assertIsNone(youtube.video_row({"id": "short"}))
        self.assertIsNone(youtube.video_row({"id": "has spaces12"}))
        row = youtube.video_row({"id": VIDEO_ID, "duration": "forever"})
        self.assertEqual(row["duration"], 0)
        self.assertEqual(youtube.video_row({"id": VIDEO_ID, "duration": -5})["duration"], 0)
        self.assertEqual(youtube.video_row({"id": VIDEO_ID, "title": " "})["name"],
                         "YouTube video")

    def test_playlist_row_keeps_special_and_user_playlists(self):
        row = youtube.playlist_row({"id": "LM", "title": "Liked Music"})
        self.assertEqual(row["uuid"], "7974703a4c4d")
        self.assertEqual(row["playlistId"], "LM")
        self.assertEqual(row["source"], "youtube-playlist")
        self.assertEqual(row["url"], "")

        derived = youtube.playlist_row({
            "url": "https://www.youtube.com/playlist?list=" + PLAYLIST_ID,
            "title": "User list",
        })
        self.assertEqual(derived["playlistId"], PLAYLIST_ID)

        base64ish = "PLA8E1BBF35865394E"
        self.assertEqual(youtube.playlist_row({"id": base64ish})["playlistId"], base64ish)
        self.assertIsNone(youtube.playlist_row({"id": "!"}))


class HelperTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="radio-atlas-youtube-")
        self.root = Path(self.directory.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.fake = self.bin / "yt-dlp"
        self.fake.write_text(
            "#!/usr/bin/env python3\n"
            "import json, os, pathlib, sys\n"
            "if os.environ.get('FAKE_YTDLP_ARGS'):\n"
            "    pathlib.Path(os.environ['FAKE_YTDLP_ARGS']).write_text('\\n'.join(sys.argv[1:]))\n"
            "if os.environ.get('FAKE_YTDLP_LOG'):\n"
            "    with open(os.environ['FAKE_YTDLP_LOG'], 'a') as log:\n"
            "        log.write(sys.argv[-1] + '\\n')\n"
            "routes = os.environ.get('FAKE_YTDLP_ROUTES')\n"
            "if routes:\n"
            "    for needle, reply in json.loads(pathlib.Path(routes).read_text()):\n"
            "        if needle in sys.argv[-1]:\n"
            "            sys.stdout.write(reply.get('stdout', ''))\n"
            "            sys.stderr.write(reply.get('stderr', ''))\n"
            "            sys.exit(reply.get('exit', 0))\n"
            "out = os.environ.get('FAKE_YTDLP_STDOUT', '')\n"
            "err = os.environ.get('FAKE_YTDLP_STDERR', '')\n"
            "if out:\n"
            "    sys.stdout.write(pathlib.Path(out).read_text())\n"
            "if err:\n"
            "    sys.stderr.write(pathlib.Path(err).read_text())\n"
            "sys.exit(int(os.environ.get('FAKE_YTDLP_EXIT', '0')))\n")
        self.fake.chmod(self.fake.stat().st_mode | stat.S_IXUSR)
        self.environment = {
            "PATH": str(self.bin) + os.pathsep + os.environ.get("PATH", ""),
            "HOME": str(self.root / "home"),
            "XDG_CONFIG_HOME": str(self.root / "config"),
            "XDG_DATA_HOME": str(self.root / "data"),
            "XDG_RUNTIME_DIR": str(self.root / "runtime"),
            "FAKE_YTDLP_EXIT": "0",
        }
        for name in ("home", "config", "data", "runtime"):
            (self.root / name).mkdir()

    def tearDown(self):
        self.directory.cleanup()

    def run_helper(self, stdout_lines, *arguments, **environment):
        fixture = self.root / "rows.jsonl"
        fixture.write_text("\n".join(json.dumps(line) for line in stdout_lines) + "\n")
        error = self.root / "error.txt"
        error.write_text(environment.pop("stderr", ""))
        env = dict(self.environment, FAKE_YTDLP_STDOUT=str(fixture),
                   FAKE_YTDLP_STDERR=str(error), **environment)
        with mock.patch.dict(os.environ, env, clear=False):
            return subprocess.run([str(PROJECT / "radio-youtube"), *arguments],
                                  env=env, capture_output=True, text=True, timeout=10)

    def test_search_returns_normalized_rows(self):
        result = self.run_helper([
            {"id": VIDEO_ID, "title": "One", "uploader": "DJ", "duration": 90},
            {"id": VIDEO_ID, "title": "Duplicate"},
            {"id": "bad", "title": "Invalid"},
            {"id": "e7yGD6NZe-E", "title": "Two"},
        ], "search", "daft punk")
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = json.loads(result.stdout)
        self.assertEqual([row["name"] for row in rows], ["One", "Two"])
        self.assertEqual(rows[0]["source"], "youtube")

    def routed(self, routes, *arguments, **environment):
        """Run the helper against a fake yt-dlp that answers by target URL."""
        table = self.root / "routes.json"
        table.write_text(json.dumps([[needle, reply] for needle, reply in routes]))
        log = self.root / "calls.log"
        log.unlink(missing_ok=True)
        env = dict(self.environment, FAKE_YTDLP_ROUTES=str(table),
                   FAKE_YTDLP_LOG=str(log), **environment)
        result = subprocess.run([str(PROJECT / "radio-youtube"), *arguments],
                                env=env, capture_output=True, text=True, timeout=20)
        calls = log.read_text().splitlines() if log.exists() else []
        return result, calls

    @staticmethod
    def lines(*entries):
        return "".join(json.dumps(entry) + "\n" for entry in entries)

    def test_search_uses_the_youtube_music_filters(self):
        result, calls = self.routed([
            ("#songs", {"stdout": self.lines({"id": VIDEO_ID, "title": "One"})}),
        ], "search", "daft punk & co")
        self.assertEqual(result.returncode, 0, result.stderr)
        base = "https://music.youtube.com/search?q=daft+punk+%26+co"
        for suffix in ("#songs", "#featured_playlists", "#albums"):
            self.assertIn(base + suffix, calls)

    def test_search_lists_playlists_and_albums_before_songs(self):
        info = lambda playlist, title, count, first, uploader=None: json.dumps({
            "playlist_id": playlist, "playlist_title": title, "playlist_count": count,
            "playlist_uploader": uploader, "id": first})
        result, calls = self.routed([
            ("#featured_playlists", {"stdout": self.lines(
                {"id": "VL" + PLAYLIST_ID}, {"id": "UCartist0000000000000000"},
                {"id": VIDEO_ID, "title": "A song in the playlist results"})}),
            ("#albums", {"stdout": self.lines({"id": "MPREb_TdJcd6MR7BD"})}),
            ("#songs", {"stdout": self.lines({"id": VIDEO_ID, "title": "Fado Song"})}),
            ("browse/VL" + PLAYLIST_ID, {"stdout": info(
                PLAYLIST_ID, "Best Fado", 40, VIDEO_ID, "Redlist") + "\n"}),
            ("browse/MPREb_TdJcd6MR7BD", {"stdout": info(
                "OLAK5uy_moA3GcNJWgxbG6V6dFCdtAHc4QjXV0AXg", "Album - Fado Classics",
                25, "bEWmfMJGiN4") + "\n"}),
        ], "search", "fado")
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = json.loads(result.stdout)
        self.assertEqual([row["source"] for row in rows],
                         ["youtube-playlist", "youtube-playlist", "youtube"])
        self.assertEqual(rows[0]["name"], "Best Fado")
        self.assertEqual(rows[0]["itemCount"], 40)
        self.assertEqual(rows[1]["name"], "Fado Classics")
        self.assertEqual(rows[1]["uploader"], "Album")
        self.assertEqual(rows[1]["playlistId"], "OLAK5uy_moA3GcNJWgxbG6V6dFCdtAHc4QjXV0AXg")
        self.assertTrue(rows[1]["favicon"].endswith("/bEWmfMJGiN4/hqdefault.jpg"))
        self.assertEqual(rows[2]["name"], "Fado Song")
        # Artist links and bare songs from the playlist filter are never resolved.
        self.assertFalse([call for call in calls if "UCartist" in call])

    def test_search_survives_unresolvable_playlists(self):
        result, _ = self.routed([
            ("#featured_playlists", {"stdout": self.lines({"id": "VL" + PLAYLIST_ID})}),
            ("#songs", {"stdout": self.lines({"id": VIDEO_ID, "title": "Fado Song"})}),
            ("browse/", {"stdout": "", "exit": 1, "stderr": "ERROR: nope\n"}),
        ], "search", "fado")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([row["name"] for row in json.loads(result.stdout)], ["Fado Song"])

    def test_radio_lists_the_songs_mix(self):
        result, calls = self.routed([
            ("RDAMVM", {"stdout": self.lines(
                {"id": VIDEO_ID, "title": "Seed"}, {"id": "bEWmfMJGiN4", "title": "Next"},
                {"id": "yAKhdhUYPqE", "title": "After"})}),
        ], "radio", VIDEO_ID)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([row["name"] for row in json.loads(result.stdout)],
                         ["Seed", "Next", "After"])
        self.assertIn("https://music.youtube.com/watch?v=%s&list=RDAMVM%s" % (VIDEO_ID, VIDEO_ID),
                      calls)

    def test_search_radio_starts_with_the_top_songs_then_interleaved_mixes(self):
        first, second, third = "aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"
        result, calls = self.routed([
            ("#songs", {"stdout": self.lines(
                {"id": first, "title": "Top Fado"}, {"id": second, "title": "Second Fado"},
                {"id": third, "title": "Third Fado"})}),
            ("RDAMVM" + first, {"stdout": self.lines(
                {"id": first, "title": "Top Fado"}, {"id": "ddddddddddd", "title": "Drifted"},
                {"id": "ggggggggggg", "title": "Drifted Again"})}),
            ("RDAMVM" + second, {"stdout": self.lines(
                {"id": second, "title": "Second Fado"}, {"id": "eeeeeeeeeee", "title": "Fado Two"},
                {"id": "hhhhhhhhhhh", "title": "Fado Four"})}),
            ("RDAMVM" + third, {"stdout": self.lines(
                {"id": third, "title": "Third Fado"}, {"id": "fffffffffff", "title": "Fado Three"},
                {"id": "iiiiiiiiiii", "title": "Fado Five"})}),
        ], "searchradio", "fado")
        self.assertEqual(result.returncode, 0, result.stderr)
        names = [row["name"] for row in json.loads(result.stdout)]
        self.assertEqual(names, ["Top Fado", "Second Fado", "Third Fado",
                                 "Drifted", "Fado Two", "Fado Three",
                                 "Drifted Again", "Fado Four", "Fado Five"])
        self.assertIn("https://music.youtube.com/search?q=fado#songs", calls)

    def test_search_radio_keeps_going_when_a_mix_fails(self):
        first, second = "aaaaaaaaaaa", "bbbbbbbbbbb"
        result, _ = self.routed([
            ("#songs", {"stdout": self.lines(
                {"id": first, "title": "Top"}, {"id": second, "title": "Second"})}),
            ("RDAMVM" + first, {"exit": 1, "stderr": "ERROR: broken\n"}),
            ("RDAMVM" + second, {"stdout": self.lines(
                {"id": second, "title": "Second"}, {"id": "eeeeeeeeeee", "title": "More"},
                {"id": "fffffffffff", "title": "Even More"})}),
        ], "searchradio", "fado")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([row["name"] for row in json.loads(result.stdout)],
                         ["Top", "Second", "More", "Even More"])

    def test_search_radio_falls_back_to_the_songs_when_no_mix_comes_back(self):
        result, _ = self.routed([
            ("#songs", {"stdout": self.lines(
                {"id": "aaaaaaaaaaa", "title": "Top"}, {"id": "bbbbbbbbbbb", "title": "Second"})}),
            ("RDAMVM", {"exit": 1, "stderr": "ERROR: broken\n"}),
        ], "searchradio", "fado")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([row["name"] for row in json.loads(result.stdout)], ["Top", "Second"])

    def test_search_radio_without_matches_is_an_error(self):
        result, _ = self.routed([("#songs", {"stdout": ""})], "searchradio", "zzzz")
        self.assertEqual(result.returncode, 3)
        self.assertIn("No songs match", result.stderr)

    def test_search_radio_rejects_empty_text(self):
        result = self.run_helper([], "searchradio", "  ")
        self.assertEqual(result.returncode, 2)

    def test_a_mix_with_only_the_seed_counts_as_a_failure(self):
        result, _ = self.routed([
            ("RDAMVM", {"stdout": self.lines({"id": VIDEO_ID, "title": "Seed"})}),
        ], "radio", VIDEO_ID)
        self.assertEqual(result.returncode, 3)
        self.assertIn("did not return a mix", result.stderr)

    def test_mixes_try_the_signed_in_browser_before_going_anonymous(self):
        attempts = []

        def operation(browser):
            attempts.append(browser)
            raise youtube.YoutubeError("no", 3)

        with mock.patch.object(youtube, "configured_browser", return_value="chrome"), \
                mock.patch.object(youtube, "browser_candidates", return_value=["firefox"]), \
                mock.patch.object(youtube, "remember_browser"):
            with self.assertRaises(youtube.YoutubeError):
                youtube.with_browser(operation, anonymous_last=True)
            self.assertEqual(attempts, ["chrome", "firefox", ""])
            attempts.clear()
            with self.assertRaises(youtube.YoutubeError):
                youtube.with_browser(operation)
            self.assertEqual(attempts, ["", "chrome", "firefox"])

    def test_radio_rejects_unsafe_ids(self):
        result = self.run_helper([], "radio", "../etc")
        self.assertEqual(result.returncode, 2)

    def test_classify_sorts_playlists_and_caches_the_verdict(self):
        (self.root / "config" / "google-chrome").mkdir()
        routes = [
            ("list=PLmusic0000", {"stdout": '["Music"]\n'}),
            ("list=PLnews00000", {"stdout": '["News & Politics"]\n'}),
        ]
        result, calls = self.routed(routes, "classify", "PLmusic0000,PLnews00000,LM")
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = {row["playlistId"]: row["music"] for row in json.loads(result.stdout)}
        self.assertEqual(rows, {"PLmusic0000": True, "PLnews00000": False})
        cache = self.root / "data" / "radio-atlas" / "youtube-classes.json"
        self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o600)
        # A second run answers from the cache without asking YouTube again.
        again, calls = self.routed(routes, "classify", "PLmusic0000,PLnews00000")
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(calls, [])

    def test_failed_classification_is_not_cached(self):
        (self.root / "config" / "google-chrome").mkdir()
        result, _ = self.routed([
            ("list=PLbroken000", {"exit": 1, "stderr": "ERROR: Video unavailable\n"}),
        ], "classify", "PLbroken000")
        self.assertEqual(result.returncode, 3)
        self.assertFalse((self.root / "data" / "radio-atlas" / "youtube-classes.json").exists())

    def test_library_reports_cached_music_flags(self):
        (self.root / "config" / "google-chrome").mkdir()
        cache = self.root / "data" / "radio-atlas"
        cache.mkdir(parents=True)
        (cache / "youtube-classes.json").write_text(json.dumps({
            "PLmusic0000": {"music": True, "at": int(time.time())},
            "PLoldnews00": {"music": False, "at": int(time.time()) - 40 * 24 * 3600}}))
        result, _ = self.routed([
            ("feed/playlists", {"stdout": self.lines(
                {"id": "PLmusic0000", "title": "Fado"}, {"id": "PLnews00000", "title": "News"},
                {"id": "PLoldnews00", "title": "Expired"})}),
        ], "library")
        self.assertEqual(result.returncode, 0, result.stderr)
        flags = {row["playlistId"]: row["music"] for row in json.loads(result.stdout)}
        self.assertEqual(flags, {"LM": True, "PLmusic0000": True,
                                 "PLnews00000": None, "PLoldnews00": None})

    def test_library_prepends_liked_music_deduplicates_and_hides_video_lists(self):
        (self.root / "config" / "google-chrome").mkdir()
        result = self.run_helper([
            {"id": PLAYLIST_ID, "title": "User list"},
            {"id": "LM", "title": "Liked Music"},
            {"id": "WL", "title": "Watch later"},
            {"id": "LL", "title": "Liked videos"},
            {"id": "PLA8E1BBF35865394E", "title": "Movies"},
        ], "library")
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = json.loads(result.stdout)
        self.assertEqual([row["playlistId"] for row in rows],
                         ["LM", PLAYLIST_ID, "PLA8E1BBF35865394E"])

    def test_library_requires_a_browser_profile(self):
        result = self.run_helper([], "library")
        self.assertEqual(result.returncode, 3)
        self.assertIn("signed-in browser", result.stderr)

    def test_auth_failure_explains_the_browser_requirement(self):
        (self.root / "config" / "google-chrome").mkdir()
        result = self.run_helper([], "playlist", "LM",
                                 stderr="ERROR: Sign in to confirm you're not a bot\n",
                                 FAKE_YTDLP_EXIT="1")
        self.assertEqual(result.returncode, 3)
        self.assertIn("signed-in browser", result.stderr)

    def test_missing_secretstorage_is_reported_as_such(self):
        (self.root / "config" / "google-chrome").mkdir()
        result = self.run_helper(
            [], "playlist", "LM", FAKE_YTDLP_EXIT="1",
            stderr="ERROR: secretstorage not available as the `secretstorage` "
                   "module is not installed. Please install by running `python3 -m pip install secretstorage`\n")
        self.assertEqual(result.returncode, 3)
        self.assertIn("python-secretstorage", result.stderr)
        self.assertNotIn("signed-in browser", result.stderr)

    def test_playlist_rejects_unsafe_ids(self):
        result = self.run_helper([], "playlist", "../../etc/passwd")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Invalid YouTube playlist", result.stderr)

    def test_terminating_the_helper_stops_yt_dlp(self):
        pid_file = self.root / "ytdlp.pid"
        self.fake.write_text(
            "#!/usr/bin/env python3\n"
            "import os, pathlib, time\n"
            "pathlib.Path(os.environ['FAKE_YTDLP_PID']).write_text(str(os.getpid()))\n"
            "time.sleep(60)\n")
        env = dict(self.environment, FAKE_YTDLP_PID=str(pid_file))
        helper = subprocess.Popen([str(PROJECT / "radio-youtube"), "search", "lofi"],
                                  env=env, stderr=subprocess.DEVNULL)
        for _ in range(100):
            if pid_file.exists() and pid_file.read_text():
                break
            time.sleep(0.05)
        extractor = int(pid_file.read_text())
        helper.terminate()
        helper.wait(timeout=10)
        for _ in range(100):
            try:
                os.kill(extractor, 0)
            except ProcessLookupError:
                return
            time.sleep(0.05)
        os.kill(extractor, signal.SIGKILL)
        self.fail("yt-dlp outlived the terminated helper")

    def test_unknown_action_is_an_error(self):
        result = self.run_helper([], "download")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Unknown action", result.stderr)

    def test_rows_are_bounded(self):
        rows = [{"id": "v%010d" % index, "title": "x" * 500} for index in range(60)]
        result = self.run_helper(rows, "search", "test")
        parsed = json.loads(result.stdout)
        self.assertEqual(len(parsed), youtube.SEARCH_SONGS)
        self.assertLessEqual(len(parsed[0]["name"]), youtube.MAX_TEXT)


class BrowserCandidateTest(unittest.TestCase):
    def test_firefox_stays_ahead_of_niche_forks_within_the_attempt_budget(self):
        with tempfile.TemporaryDirectory(prefix="radio-atlas-browsers-") as directory:
            home = Path(directory)
            config = home / ".config"
            for name in ("google-chrome", "chromium", "BraveSoftware/Brave-Browser",
                         "vivaldi", "microsoft-edge"):
                (config / name).mkdir(parents=True)
            (home / ".mozilla/firefox").mkdir(parents=True)
            (home / ".local/share/keyrings").mkdir(parents=True)
            with mock.patch.dict(os.environ, {
                    "HOME": str(home), "XDG_CONFIG_HOME": str(config)}, clear=False):
                candidates = youtube.browser_candidates()
        self.assertEqual(len(candidates), youtube.MAX_ATTEMPTS)
        self.assertIn("firefox", candidates)
        self.assertLess(candidates.index("firefox"), candidates.index("brave+gnomekeyring"))
        self.assertEqual(candidates[0], "chrome+gnomekeyring")

    def test_firefox_keeps_a_slot_when_chromium_variants_fill_the_budget(self):
        with tempfile.TemporaryDirectory(prefix="radio-atlas-browsers-") as directory:
            home = Path(directory)
            config = home / ".config"
            for name in ("google-chrome", "chromium"):
                (config / name).mkdir(parents=True)
            (home / ".mozilla/firefox").mkdir(parents=True)
            (home / ".local/share/keyrings").mkdir(parents=True)
            (home / ".local/share/kwalletd").mkdir(parents=True)
            with mock.patch.dict(os.environ, {
                    "HOME": str(home), "XDG_CONFIG_HOME": str(config)}, clear=False):
                candidates = youtube.browser_candidates()
        self.assertEqual(len(candidates), youtube.MAX_ATTEMPTS)
        self.assertEqual(candidates[-1], "firefox")

    def test_cap_attempts_keeps_firefox_after_a_remembered_browser(self):
        browsers = ["brave"] + ["chrome", "chrome+kwallet", "chromium", "chromium+kwallet",
                                "chromium+gnomekeyring", "firefox"]
        capped = youtube.cap_attempts(browsers)
        self.assertEqual(len(capped), youtube.MAX_ATTEMPTS)
        self.assertIn("firefox", capped)

    def test_no_browser_profiles_means_no_candidates(self):
        with tempfile.TemporaryDirectory(prefix="radio-atlas-browsers-") as directory:
            home = Path(directory)
            with mock.patch.dict(os.environ, {
                    "HOME": str(home), "XDG_CONFIG_HOME": str(home / "config")}, clear=False):
                self.assertEqual(youtube.browser_candidates(), [])


if __name__ == "__main__":
    unittest.main()
