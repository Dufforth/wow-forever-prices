"""Meta analyzer pilot: timesaver pages of 2026-12-13 -> snapshots; fetch is idempotent and fails loudly."""
import contextlib
import io
import shutil
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "meta"))

import fetch  # noqa: E402
import parse_timesaver  # noqa: E402
import run  # noqa: E402

FIXTURES = ROOT / "tests" / "data" / "meta" / "timesaver"
# raid -> (ranked rows, notes, top spec, top class, score, parses, Subtlety parses), from one verified run
EXPECTED = {
    "hyjal-summit": (15, 5, "Subtlety", "Rogue", 117.8, 13, 13),
    "barrow-deeps": (19, 1, "Subtlety", "Rogue", 128.1, 535, 535),
}


class ParseTest(unittest.TestCase):
    def test_fixtures(self):
        with tempfile.TemporaryDirectory() as tmp:
            snaps = parse_timesaver.parse_date(FIXTURES, Path(tmp))
            self.assertEqual(len(list(Path(tmp).glob("timesaver-*.json"))), 2)
        for raid, (count, notes, spec, cls, score, parses, subtlety) in EXPECTED.items():
            with self.subTest(raid):
                snap = snaps[raid]
                self.assertEqual(set(snap), {"source", "fetched_at", "url", "rows", "notes"})
                self.assertEqual((len(snap["rows"]), len(snap["notes"])), (count, notes))
                top = snap["rows"][0]
                self.assertEqual(top, {"class": cls, "spec": spec, "role": "dps", "value": score, "n": parses})
                self.assertEqual([r["n"] for r in snap["rows"] if r["spec"] == "Subtlety"], [subtlety])

    def test_fails_loudly(self):
        with self.assertRaises(ValueError):
            parse_timesaver.parse("<html></html>", "u", "t")
        with self.assertRaises(ValueError):
            parse_timesaver.split_spec("Frost Death Knight")
        self.assertEqual(parse_timesaver.split_spec("Beast Mastery Hunter"), ("Hunter", "Beast Mastery", "dps"))


class FetchTest(unittest.TestCase):
    def test_existing_file_is_not_fetched(self):
        with mock.patch("urllib.request.urlopen", side_effect=AssertionError("network used")):
            self.assertEqual(len(fetch.fetch_timesaver(FIXTURES)), 2)

    def test_non_200_raises_and_leaves_nothing(self):
        error = urllib.error.HTTPError("u", 429, "Too Many Requests", {}, None)
        with tempfile.TemporaryDirectory() as tmp, mock.patch("urllib.request.urlopen", side_effect=error):
            with self.assertRaises(urllib.error.HTTPError):
                fetch.fetch_timesaver(Path(tmp))
            self.assertEqual(list(Path(tmp).iterdir()), [])


class RunTest(unittest.TestCase):
    def test_offline_prints_top_five_per_raid(self):
        with tempfile.TemporaryDirectory() as tmp:
            shutil.copytree(FIXTURES, Path(tmp) / "raw" / "2026-12-13")
            out = io.StringIO()
            with mock.patch.object(fetch, "STATE", Path(tmp)), contextlib.redirect_stdout(out):
                run.main(["--offline", "--only", "timesaver"])
        lines = out.getvalue().splitlines()
        self.assertEqual(lines[0], "Meta 2026-12-13")
        self.assertEqual(len(lines), 1 + 2 * 6)
        self.assertIn("Subtlety Rogue 128.1 (535 parses)", out.getvalue())


if __name__ == "__main__":
    unittest.main()
