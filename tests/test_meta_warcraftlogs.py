"""Saved Warcraft Logs tables: parsing, and their priority over timesaver in the demand index."""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "meta"))
import demand  # noqa: E402
import parse_warcraftlogs as wcl  # noqa: E402

URL = "https://forever.warcraftlogs.com/zone/statistics/3003?sample=1"
PAGE = "\n".join([URL, wcl.HEAD, "Rogue|Subtlety|90.00|129.74|57,367", "Mage|Arcane|60.00|90.00|10",
                  "Mage|Frost|45.00|80.42|1,405"])


class WarcraftLogs(unittest.TestCase):
    def test_middle_spec_is_100(self):
        rows = wcl.parse(PAGE, "barrow-deeps", "2026-12-19")["rows"]
        self.assertEqual([(r["spec"], r["value"], r["n"]) for r in rows],
                         [("Subtlety", 150.0, 57367), ("Arcane", 100.0, 10), ("Frost", 75.0, 1405)])

    def test_wrong_page_is_refused(self):
        healing = "\n".join([URL, wcl.HEAD, "Druid|Restoration|84.21|142.68|81,599"])
        for text, raid in ((PAGE, "hyjal-summit"), (healing, "barrow-deeps"), (f"{URL}\n{wcl.HEAD}", "barrow-deeps")):
            with self.assertRaises(ValueError):
                wcl.parse(text, raid, "2026-12-19")

    def test_replaces_timesaver_only_where_saved(self):
        with tempfile.TemporaryDirectory() as folder:
            snap = Path(folder)
            (snap / "warcraftlogs-barrow-deeps.txt").write_text(PAGE, encoding="utf-8")
            row = {"class": "Rogue", "spec": "Subtlety", "value": 110, "n": 5}
            for raid in ("barrow-deeps", "hyjal-summit"):
                (snap / f"timesaver-{raid}.json").write_text(json.dumps({"rows": [row]}), encoding="utf-8")
            found = wcl.parse_date(snap, snap, "2026-12-19")
            scores = demand.load_scores(snap)
        self.assertEqual(scores["barrow-deeps"]["Rogue", "Subtlety"], (150.0, 57367))
        self.assertEqual(scores["hyjal-summit"]["Rogue", "Subtlety"], (110, 5))
        self.assertNotIn("onyxias-lair", scores)
        self.assertIn("hyjal-summit, onyxias-lair", wcl.missing_note(found))


if __name__ == "__main__":
    unittest.main()
