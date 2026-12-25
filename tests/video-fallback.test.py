#!/usr/bin/env python3
"""radio-session restarts a TV player with software video after a colour-management conflict."""
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SESSION = Path(__file__).resolve().parent.parent / "radio-session"
CONFLICT = 'wp_color_manager_v1#26: error 1: CM Surface already exists'
# Stands in for mpv: records its last argument, reports the conflict unless it
# was started with software video, then stays up like a player would.
PLAYER = r'''
printf '%s\n' "${@: -1}" >> "$RADIO_ATLAS_TEST_RUNS"
[[ ${@: -1} == --vo=wlshm ]] || [[ -z $RADIO_ATLAS_TEST_CONFLICT ]] \
  || printf '%s\n' "$RADIO_ATLAS_TEST_CONFLICT" >&2
exec sleep 30
'''


class VideoFallbackTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.runtime = root / "run" / "omarchy-radio-atlas"
        self.runtime.mkdir(parents=True, mode=0o700)
        (root / "run").chmod(0o700)
        self.runs = root / "runs"
        self.marker = root / "share" / "radio-atlas" / "software-video"
        self.env = dict(os.environ, XDG_RUNTIME_DIR=str(root / "run"),
                        XDG_DATA_HOME=str(root / "share"), RADIO_ATLAS_TEST_RUNS=str(self.runs),
                        RADIO_ATLAS_TEST_CONFLICT=CONFLICT, RADIO_ATLAS_PLAYER_KIND="tv")
        self.session = None

    def tearDown(self):
        self.stop()
        self.tmp.cleanup()

    def start(self):
        log = open(self.runtime / "mpv.log", "w")
        self.addCleanup(log.close)
        self.session = subprocess.Popen(
            [str(SESSION), "bash", "--noprofile", "--norc", "-c", PLAYER, "player", "--idle=yes"],
            env=self.env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)

    def stop(self):
        if self.session and self.session.poll() is None:
            os.killpg(self.session.pid, signal.SIGTERM)
            self.session.wait(timeout=10)
        self.session = None

    def runs_seen(self, count):
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            lines = self.runs.read_text().split() if self.runs.exists() else []
            if len(lines) >= count:
                return lines
            time.sleep(0.05)
        return self.runs.read_text().split() if self.runs.exists() else []

    def test_conflict_restarts_with_software_video_and_is_remembered(self):
        self.start()
        self.assertEqual(self.runs_seen(2), ["--idle=yes", "--vo=wlshm"])
        self.assertTrue(self.marker.exists())
        self.stop()
        self.runs.unlink()
        self.start()
        self.assertEqual(self.runs_seen(1), ["--vo=wlshm"])
        time.sleep(1.2)
        self.assertEqual(self.runs.read_text().split(), ["--vo=wlshm"])

    def test_no_conflict_keeps_default_video(self):
        self.env["RADIO_ATLAS_TEST_CONFLICT"] = ""
        self.start()
        self.assertEqual(self.runs_seen(1), ["--idle=yes"])
        time.sleep(1.2)
        self.assertEqual(self.runs.read_text().split(), ["--idle=yes"])
        self.assertFalse(self.marker.exists())

    def test_radio_player_is_never_restarted(self):
        self.env["RADIO_ATLAS_PLAYER_KIND"] = "radio"
        self.start()
        self.assertEqual(self.runs_seen(1), ["--idle=yes"])
        time.sleep(1.2)
        self.assertEqual(self.runs.read_text().split(), ["--idle=yes"])
        self.assertFalse(self.marker.exists())

    def test_marker_from_other_versions_is_ignored(self):
        self.marker.parent.mkdir(parents=True, exist_ok=True)
        self.marker.write_text("some other driver and player\n")
        self.env["RADIO_ATLAS_TEST_CONFLICT"] = ""
        self.start()
        self.assertEqual(self.runs_seen(1), ["--idle=yes"])


if __name__ == "__main__":
    unittest.main()
