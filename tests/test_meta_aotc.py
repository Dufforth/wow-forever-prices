"""Meta analyzer: trimmed aotc.gg pages of 2026-12-13 -> snapshots; fetch reuses files and never solves a check."""
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "meta"))

import fetch_browser  # noqa: E402
import parse_aotc  # noqa: E402

FIXTURES = ROOT / "tests" / "data" / "meta" / "aotc"


def n(snaps, label, cls, spec=None):
    return next(r["n"] for r in snaps[label]["rows"] if r["class"] == cls and r["spec"] == spec)


class ParseTest(unittest.TestCase):
    def test_fixtures(self):
        with tempfile.TemporaryDirectory() as tmp:
            snaps = parse_aotc.parse_date(FIXTURES, Path(tmp))
        self.assertEqual(n(snaps, "pop-us-pvp-class", "Shaman"), 19993)
        self.assertEqual(n(snaps, "pop-us-pvp-spec", "Shaman", "Restoration"), 4222)  # 19.2% of 21,987 healers
        self.assertEqual(n(snaps, "pop-us-pvp-spec", "Paladin", "Holy"), 2748)  # 12.5% of 21,987
        self.assertEqual(n(snaps, "pop-us-pvp-horde-class", "Shaman"), 12480)
        # 12,480 x 4,222 / (12,241 Enhancement + 3,060 Elemental + 4,222 Restoration)
        self.assertEqual(n(snaps, "pop-us-pvp-horde-spec", "Shaman", "Restoration"), 2699)
        self.assertEqual(len(snaps["pop-all-spec"]["rows"]), 28)
        self.assertEqual(snaps["roster-hyjal-summit"]["notes"],
                         ["groups_cleared=18 per_group_tank=1.6 per_group_healer=4 per_group_dps=14.3"])
        self.assertIn("groups_cleared=0", snaps["roster-barrow-deeps"]["notes"][0])

    def test_unknown_spec_fails(self):
        with self.assertRaises(ValueError):
            parse_aotc.role_of("Shaman", "Gladiator")


class FetchTest(unittest.TestCase):
    def test_existing_and_imported_pages_need_no_browser(self):
        names = list(fetch_browser.PAGES)
        with tempfile.TemporaryDirectory() as tmp:
            raw, hand = Path(tmp) / "raw", Path(tmp) / "import"
            raw.mkdir()
            hand.mkdir()
            shutil.copy(FIXTURES / f"{names[0]}.html", raw)
            for name in names[1:]:
                shutil.copy(FIXTURES / f"{name}.html", hand)  # shutil.copy stamps a new mtime
            paths = fetch_browser.fetch_aotc(raw, import_dir=hand)
            self.assertTrue(all(p.exists() for p in paths))

    def test_blocked_falls_back_to_window_and_never_fails(self):
        tries = []

        def blocked(names, raw_dir, headed):
            tries.append(headed)
            raise fetch_browser.Blocked("check")

        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(fetch_browser.fetch_aotc(Path(tmp), Path(tmp), blocked), [])
            self.assertEqual(parse_aotc.parse_date(Path(tmp), Path(tmp)), {})
        self.assertEqual(tries, [False, True])

    def test_checkpoint_blocks_without_headed(self):
        class Page:
            def goto(self, url, **kwargs):
                return None

            def title(self):
                return "Vercel Security Checkpoint"

        with self.assertRaises(fetch_browser.Blocked):
            fetch_browser.load(Page(), "u", headed=False)


class MechanicsTest(unittest.TestCase):
    def test_every_boss_has_needs_source_and_status(self):
        data = json.loads((ROOT / "tools" / "meta" / "mechanics.json").read_text(encoding="utf-8"))
        self.assertEqual({r: len(v["bosses"]) for r, v in data["raids"].items()},
                         {"barrow-deeps": 8, "hyjal-summit": 13, "onyxias-lair": 1})
        for raid in data["raids"].values():
            for boss in raid["bosses"]:
                self.assertTrue(boss["source"].startswith("https://"), boss["boss"])
                self.assertIn(boss["status"], ("checked", "unverified"))
                self.assertLessEqual(set(boss["needs"]) - {"tanks"}, set(data["providers"]))

if __name__ == "__main__":
    unittest.main()
