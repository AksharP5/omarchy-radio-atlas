"""Unit tests for the bounded anonymous YouTube search helper."""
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
import unittest

sys.dont_write_bytecode = True  # importing the helper must not drop __pycache__ in the plugin


PROJECT = Path(__file__).resolve().parents[1]
LOADER = importlib.machinery.SourceFileLoader(
    "radio_youtube", str(PROJECT / "radio-youtube"))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
youtube = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(youtube)

VIDEO_ID = "Yf_O2NH3Q_c"


class RowConversionTest(unittest.TestCase):
    def test_ids_are_synthetic_hex(self):
        self.assertEqual(youtube.video_uuid(VIDEO_ID), ("yt:" + VIDEO_ID).encode().hex())
        self.assertEqual(youtube.video_uuid(VIDEO_ID), "79743a59665f4f324e4833515f63")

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
        self.assertEqual(youtube.video_row({"id": VIDEO_ID, "duration": 9999999})["duration"], 0)
        self.assertEqual(youtube.video_row({"id": VIDEO_ID, "title": " "})["name"],
                         "YouTube video")

    def test_removed_signed_in_flows_are_gone(self):
        for name in ("playlist_row", "browser_candidates", "with_browser", "configured_browser"):
            self.assertFalse(hasattr(youtube, name), name)
        self.assertEqual(youtube.SEARCH_LIMIT, 20)


class HelperTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="radio-atlas-youtube-")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.fake = self.bin / "yt-dlp"
        self.log = self.root / "calls.log"
        self.args_file = self.root / "args.txt"
        self.fake.write_text(
            "#!/usr/bin/env python3\n"
            "import json, os, pathlib, sys\n"
            "with open(os.environ['FAKE_YTDLP_LOG'], 'a') as log:\n"
            "    log.write(json.dumps(sys.argv[1:]) + '\\n')\n"
            "if os.environ.get('FAKE_YTDLP_ARGS'):\n"
            "    pathlib.Path(os.environ['FAKE_YTDLP_ARGS']).write_text('\\n'.join(sys.argv[1:]))\n"
            "out = os.environ.get('FAKE_YTDLP_STDOUT', '')\n"
            "if out:\n"
            "    sys.stdout.write(pathlib.Path(out).read_text())\n"
            "err = os.environ.get('FAKE_YTDLP_STDERR', '')\n"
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
            "FAKE_YTDLP_LOG": str(self.log),
            "FAKE_YTDLP_ARGS": str(self.args_file),
            "FAKE_YTDLP_EXIT": "0",
        }
        for name in ("home", "config", "data", "runtime"):
            (self.root / name).mkdir()

    def run_helper(self, stdout_lines, *arguments, **environment):
        fixture = self.root / "rows.jsonl"
        fixture.write_text("".join(json.dumps(line) + "\n" for line in stdout_lines))
        error = self.root / "error.txt"
        error.write_text(environment.pop("stderr", ""))
        env = dict(self.environment, FAKE_YTDLP_STDOUT=str(fixture),
                   FAKE_YTDLP_STDERR=str(error), **environment)
        return subprocess.run([str(PROJECT / "radio-youtube"), *arguments],
                              env=env, capture_output=True, text=True, timeout=20)

    def calls(self):
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines() if line]

    def test_search_runs_one_anonymous_flat_ytsearch(self):
        result = self.run_helper(
            [{"id": VIDEO_ID, "title": "One", "uploader": "DJ", "duration": 90}],
            "search", "daft punk & co")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertEqual(len(calls), 1)
        args = calls[0]
        self.assertIn("--skip-download", args)
        self.assertIn("--flat-playlist", args)
        self.assertEqual(args[args.index("--playlist-end") + 1], "20")
        self.assertEqual(args[args.index("--print") + 1], youtube.PRINT_FIELDS)
        self.assertEqual(args[args.index("--") + 1], "ytsearch20:daft punk & co")
        joined = " ".join(args)
        for removed in ("cookies", "music.youtube.com", "youtube.com/feed", "list="):
            self.assertNotIn(removed, joined)
        rows = json.loads(result.stdout)
        self.assertEqual([row["name"] for row in rows], ["One"])
        self.assertEqual(rows[0]["source"], "youtube")

    def test_search_lists_longest_duration_first_and_is_stable(self):
        result = self.run_helper([
            {"id": "aaaaaaaaaaa", "title": "Short", "duration": 90},
            {"id": "bbbbbbbbbbb", "title": "Mix", "duration": 3600},
            {"id": "ccccccccccc", "title": "Compilation", "duration": 3600},
            {"id": "ddddddddddd", "title": "Unknown"},
            {"id": VIDEO_ID, "title": "Duplicate", "duration": 50},
            {"id": VIDEO_ID, "title": "Duplicate again", "duration": 50},
            {"id": "short", "title": "Invalid", "duration": 500},
        ], "search", "daft punk")
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = json.loads(result.stdout)
        self.assertEqual([row["name"] for row in rows],
                         ["Mix", "Compilation", "Short", "Duplicate", "Unknown"])
        self.assertEqual([row["duration"] for row in rows], [3600, 3600, 90, 50, 0])

    def test_unavailable_titles_are_hidden(self):
        result = self.run_helper([
            {"id": "aaaaaaaaaaa", "title": "[Private video]"},
            {"id": "bbbbbbbbbbb", "title": "[Deleted video]"},
            {"id": VIDEO_ID, "title": "Playable", "duration": 30},
        ], "search", "test")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([row["name"] for row in json.loads(result.stdout)], ["Playable"])

    def test_empty_search_is_rejected_without_running_yt_dlp(self):
        result = self.run_helper([], "search", "  \t ")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Search text is empty", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_removed_actions_are_unknown_and_run_nothing(self):
        for action in ("download", "playlist", "radio", "classify", "library", "searchradio"):
            with self.subTest(action=action):
                result = self.run_helper([], action, "value")
                self.assertEqual(result.returncode, 2)
                self.assertIn("Unknown action", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_failure_reports_the_last_diagnostic_line(self):
        result = self.run_helper(
            [], "search", "test", FAKE_YTDLP_EXIT="1",
            stderr="WARNING: ignored\nERROR: Sign in to confirm you're not a bot\n")
        self.assertEqual(result.returncode, 3)
        self.assertIn("Sign in to confirm", result.stderr)
        self.assertEqual(result.stdout, "")

    def test_rows_are_bounded(self):
        rows = [{"id": "v%010d" % index, "title": "x" * 500, "duration": index}
                for index in range(60)]
        result = self.run_helper(rows, "search", "test")
        self.assertEqual(result.returncode, 0, result.stderr)
        parsed = json.loads(result.stdout)
        self.assertEqual(len(parsed), youtube.SEARCH_LIMIT)
        self.assertLessEqual(len(parsed[0]["name"]), youtube.MAX_TEXT)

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
        try:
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
        finally:
            if helper.poll() is None:
                helper.kill()
                helper.wait()


if __name__ == "__main__":
    unittest.main()
