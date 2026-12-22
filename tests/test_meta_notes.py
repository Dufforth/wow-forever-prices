"""Report warnings: old log scores and rosters without bears."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "meta"))
import parse_aotc  # noqa: E402
import parse_timesaver  # noqa: E402


class Notes(unittest.TestCase):
    def test_old_page_is_flagged_and_fresh_page_is_not(self):
        with tempfile.TemporaryDirectory() as folder:
            raw = Path(folder)
            for raid, day in (("barrow-deeps", "2026-12-10"), ("hyjal-summit", "2026-12-19")):
                (raw / f"timesaver-{raid}.html").write_text(f'{{"dateModified":"{day}"}}', encoding="utf-8")
            notes = parse_timesaver.stale_notes(raw, "2026-12-19")
        self.assertEqual(len(notes), 1)
        self.assertIn("barrow-deeps", notes[0])
        self.assertIn("2026-12-10", notes[0])

    def test_rosters_without_bears_are_flagged(self):
        aotc = {"roster-barrow-deeps": {"rows": [{"spec": "Feral"}]},
                "roster-hyjal-summit": {"rows": [{"spec": "Guardian"}]}}
        notes = parse_aotc.bear_notes(aotc)
        self.assertEqual(len(notes), 1)
        self.assertIn("barrow-deeps", notes[0])
        self.assertNotIn("hyjal-summit", notes[0])


if __name__ == "__main__":
    unittest.main()
