"""Exercise radio and TV sharing one player, one queue, and one saved state."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


PROJECT = Path(__file__).resolve().parents[1]
RADIO = ["11111111-1234-1234-1234-123456789abc", "22222222-1234-1234-1234-123456789abc"]
TV = ["TvAAAAAAAAAAA1", "TvAAAAAAAAAAA2"]


def station(uuid, kind=None):
    row = dict(uuid=uuid, name=f"Saved {uuid[:4]}", url=f"https://example.com/{uuid}",
               countryCode="US")
    if kind:
        row["kind"] = kind
    return row


class TvPlaybackTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="radio-atlas-tv-")
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        self.runtime = root / "runtime/omarchy-radio-atlas"
        self.runtime.mkdir(parents=True)
        state_dir = root / "data/radio-atlas"
        state_dir.mkdir(parents=True)
        self.state_file = state_dir / "state.json"
        self.rows = [station(RADIO[0]), station(TV[0], "tv"), station(RADIO[1]), station(TV[1], "tv")]
        self.state_file.write_text(json.dumps(dict(favorites=self.rows, recent=[], volume=70)))
        self.logs = {}
        resolvers = {}
        for kind in ("radio", "tv"):
            self.logs[kind] = root / f"{kind}-resolve.log"
            self.logs[kind].touch()
            resolvers[kind] = root / f"{kind}-resolver"
            resolvers[kind].write_text(
                f"#!/bin/sh\nprintf '%s\\n' \"$*\" >> '{self.logs[kind]}'\nprintf '[]\\n'\n")
            resolvers[kind].chmod(0o700)
        self.tv_marker = root / "tv-started"
        self.radio_marker = root / "radio-started"
        self.env = dict(os.environ, XDG_RUNTIME_DIR=str(root / "runtime"),
                        XDG_DATA_HOME=str(root / "data"), XDG_CACHE_HOME=str(root / "cache"),
                        PATH=f"{PROJECT / 'tests/fixtures'}:{os.environ['PATH']}",
                        RADIO_ATLAS_TEST_SOCAT_MODE="success",
                        RADIO_ATLAS_FETCH_PATH=str(resolvers["radio"]),
                        RADIO_ATLAS_TV_FETCH_PATH=str(resolvers["tv"]),
                        RADIO_ATLAS_TEST_TV_MARKER=str(self.tv_marker),
                        RADIO_ATLAS_TEST_MPV_MARKER=str(self.radio_marker))

    def running_player(self, kind=None):
        """A stand-in player process with an mpv control socket."""
        endpoint = subprocess.Popen([sys.executable, str(PROJECT / "tests/mpv-fixture.py"),
                                     str(self.runtime / "mpv.sock")], stdout=subprocess.PIPE, text=True)
        self.addCleanup(endpoint.stdout.close)
        self.addCleanup(endpoint.wait, timeout=5)
        self.addCleanup(endpoint.terminate)
        self.assertEqual(endpoint.stdout.readline().strip(), "ready")
        player = subprocess.Popen(["sleep", "60"], start_new_session=True)
        self.addCleanup(player.wait, timeout=5)
        self.addCleanup(player.kill)
        start_time = Path(f"/proc/{player.pid}/stat").read_text().split()[21]
        (self.runtime / "player.pid").write_text(f"{player.pid} {start_time}\n")
        if kind:
            (self.runtime / "player.kind").write_text(kind + "\n")
        return player

    def run_action(self, script, *arguments, env=None):
        return subprocess.run([str(PROJECT / script), *arguments], env=env or self.env,
                              capture_output=True, text=True, timeout=20)

    def queue(self):
        return [row["uuid"] for row in json.loads((self.runtime / "playlist.json").read_text())]

    def test_tv_favorite_queues_only_channels_and_refreshes_them_from_the_tv_source(self):
        player = self.running_player("tv")
        result = self.run_action("radio-player", "play", TV[1], "favorites")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.queue(), [TV[1], TV[0]])
        self.assertEqual(self.logs["tv"].read_text().split(), ["resolve", ",".join(TV)])
        self.assertEqual(self.logs["radio"].read_text(), "")
        status = json.loads(result.stdout)
        self.assertEqual(status["station"]["uuid"], TV[1])
        self.assertEqual(status["station"]["kind"], "tv")
        self.assertIsNone(player.poll())

    def test_radio_favorite_queues_only_stations_and_keeps_the_radio_player(self):
        player = self.running_player()
        result = self.run_action("radio-player", "play", RADIO[1], "favorites")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.queue(), [RADIO[1], RADIO[0]])
        self.assertEqual(self.logs["radio"].read_text().split(), ["resolve", ",".join(RADIO)])
        self.assertEqual(self.logs["tv"].read_text(), "")
        self.assertNotIn("kind", json.loads(result.stdout)["station"])
        self.assertIsNone(player.poll())

    def test_playing_the_other_kind_replaces_the_player(self):
        for running, selected in (("radio", TV[0]), ("tv", RADIO[0])):
            with self.subTest(running=running):
                for path in (self.tv_marker, self.radio_marker):
                    path.unlink(missing_ok=True)
                player = self.running_player(running)
                # The fixture player validates its options and sandbox, then exits;
                # the sandbox bridge needs the real socat.
                env = {key: value for key, value in self.env.items()
                       if key != "RADIO_ATLAS_TEST_SOCAT_MODE"}
                result = self.run_action("radio-player", "play", selected, "favorites", env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("could not start", result.stderr)
                player.wait(timeout=5)
                logs = result.stderr + "".join(
                    path.read_text() for path in self.runtime.glob("*.log"))
                self.assertTrue(self.radio_marker.exists(), logs)
                # Only a player started with the TV options leaves the TV marker.
                self.assertEqual(self.tv_marker.exists(), running == "radio", logs)
                expected = "radio" if running == "tv" else "tv"
                self.assertEqual((self.runtime / "player.kind").read_text().strip(), expected)

    def test_saved_state_keeps_the_kind_of_a_channel(self):
        self.state_file.write_text(json.dumps(dict(favorites=[], recent=[], volume=70)))
        (self.runtime / "favorite-selection.json").write_text(json.dumps([station(TV[0], "tv")]))
        result = self.run_action("radio-state", "favorite", TV[0], "selection")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["favorites"][0]["kind"], "tv")
        (self.runtime / "history-selection.json").write_text(json.dumps([station(TV[0], "tv")]))
        result = self.run_action("radio-state", "played", TV[0], "selection")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["recent"][0]["kind"], "tv")
        for invalid in ("short", "bad id!", "x" * 65):
            self.assertEqual(self.run_action("radio-state", "favorite", invalid).returncode, 2, invalid)

    def test_source_is_saved_and_validated(self):
        result = self.run_action("radio-state", "source", "tv")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["source"], "tv")
        self.assertEqual(len(json.loads(result.stdout)["favorites"]), 4)
        self.assertEqual(self.run_action("radio-state", "source", "podcasts").returncode, 2)
        self.assertEqual(json.loads(self.state_file.read_text())["source"], "tv")
        self.assertEqual(json.loads(self.run_action("radio-state", "source", "radio").stdout)["source"], "radio")


if __name__ == "__main__":
    unittest.main()
