"""Demand index on a small made-up case, expected numbers computed by hand."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "meta"))

import demand  # noqa: E402

WP, HP, SUB, FROST = ("Warrior", "Protection"), ("Priest", "Holy"), ("Rogue", "Subtlety"), ("Mage", "Frost")
RSHAM = ("Shaman", "Restoration")
ROLES = {"Priest": {"Holy": "healer", "Shadow": "dps"}, "Shaman": {"Restoration": "healer"},
         "Warrior": {"Arms": "dps", "Fury": "dps", "Protection": "tank"}}
SUPPLY = [{"class": k[0], "spec": k[1], "n": n} for k, n in ((WP, 10), (HP, 10), (SUB, 40), (FROST, 40))]


def rows(*entries):
    return [{"class": k[0], "spec": k[1], "role": role, "value": v} for k, role, v in entries]


# raid A: 1 tank (a boss needs 2), 2 healers, 3 + 3 DPS scored 150 and 50 on 50 parses (count as 125 and 75)
# -> 3.75 and 2.25; the second tank comes out of the DPS in proportion -> slots 2, 2, 3.125, 1.875 (9 of 9)
A = rows((WP, "tank", 1), (HP, "healer", 2), (SUB, "dps", 3), (FROST, "dps", 3))
# raid B: slots 1, 1, 0, 8
B = rows((WP, "tank", 1), (HP, "healer", 1), (FROST, "dps", 8))
SCORES = {"barrow-deeps": {SUB: (150, 50), FROST: (50, 50)}}
MECHANICS = {"providers": {"magic": ["Priest"], "curse": ["Mage"]}, "raids": {
    "barrow-deeps": {"bosses": [{"boss": "one", "needs": {"tanks": 2, "magic": 1}}]},
    "hyjal-summit": {"bosses": [{"boss": "two", "needs": {}}]}}}
BUFF = [{"class": "Priest", "spec": "Holy", "live": "pending", "direction": "buff", "text": "healing increased"},
        {"class": "Mage", "spec": "Frost", "live": "live", "direction": "buff", "text": "damage increased"}]


def index(ranking, field="index"):
    return {(r["class"], r["spec"]): r[field] for r in ranking}


def compute(compositions, changes=(), supply=SUPPLY, min_supply=0):
    return demand.compute(supply, compositions, SCORES, MECHANICS, list(changes), ROLES,
                          {"barrow-deeps": 10, "hyjal-summit": 30}, min_supply)


class DemandTest(unittest.TestCase):
    def assertIndex(self, ranking, expected):
        got = index(ranking)
        for spec, value in expected.items():
            self.assertAlmostEqual(got[spec], value, places=2, msg=spec)

    def test_hand_numbers(self):
        out = compute({"barrow-deeps": A, "hyjal-summit": B})
        self.assertIndex(out["raids"]["barrow-deeps"]["ranking"], {WP: 2.22, HP: 2.22, SUB: 0.87, FROST: 0.52})
        # combined 10:30 of A's and B's shares -> .1306, .1306, .0868, .6521
        self.assertIndex(out["overall"], {FROST: 1.63, WP: 1.31, HP: 1.31, SUB: 0.22})
        self.assertEqual(out["weights"], {"barrow-deeps": 0.25, "hyjal-summit": 0.75})

    def test_uncovered_need_is_added_to_the_provider(self):
        slots = demand.raid_slots(A, SCORES["barrow-deeps"], {"tanks": (2, []), "curse": (5, [])},
                                  MECHANICS["providers"], {FROST: 40, SUB: 40}, ROLES)
        self.assertEqual(slots, {WP: 2, HP: 2, SUB: 0, FROST: 5})
        self.assertEqual(sum(slots.values()), sum(r["value"] for r in A))

    def test_top_up_goes_to_healers_not_dps(self):
        slots = demand.raid_slots(A, {}, {"magic": (4, [])}, {"magic": ["Priest"]},
                                  {HP: 10, ("Priest", "Shadow"): 10}, ROLES)
        self.assertEqual(slots, {WP: 1, HP: 4, SUB: 2, FROST: 2})

    def test_pending_healer_buff_stays_inside_the_role(self):
        c = rows((WP, "tank", 1), (HP, "healer", 1), (RSHAM, "healer", 1), (FROST, "dps", 7))
        supply = SUPPLY + [{"class": "Shaman", "spec": "Restoration", "n": 10}]
        ranking = compute({"barrow-deeps": c}, BUFF, supply)["overall"]
        now, later = index(ranking), index(ranking, "forecast_index")
        self.assertEqual((later[WP], later[FROST]), (now[WP], now[FROST]))
        self.assertGreater(later[HP], now[HP])
        self.assertLess(later[RSHAM], now[RSHAM])

    def test_pending_lines(self):
        line = {"class": "Warrior", "spec": None, "live": "pending", "ability": "Unknown Shout", "text": "x"}
        specs, ignored = demand.pending_specs([dict(line, direction="buff"), dict(line, direction="neutral"),
                                               dict(line, direction="buff", live="live", **{"class": "Priest"})],
                                              ROLES)
        self.assertEqual(specs, {("Warrior", "Arms"), ("Warrior", "Fury"), WP})
        self.assertEqual(ignored, ["Warrior (neutral): x"])
        known = dict(line, direction="buff", ability="Mortal Strike")
        self.assertEqual(demand.pending_specs([known], ROLES)[0], {("Warrior", "Arms")})

    def test_rare_spec_is_low_data_not_ranked(self):
        out = compute({"barrow-deeps": A}, min_supply=20)  # tank and healer have 10, the DPS 40
        self.assertEqual(sorted(index(out["low_data"])), [HP, WP])
        self.assertEqual(sorted(index(out["overall"])), [FROST, SUB])
        self.assertEqual(sorted(index(out["raids"]["barrow-deeps"]["low_data"])), [HP, WP])
        self.assertIndex(out["overall"], {SUB: 0.87})  # shares still include the rare specs

    def test_rare_lines_show_index_supply_and_buff(self):
        out = compute({"barrow-deeps": A}, BUFF, min_supply=20)
        lines = demand.rare_lines(out)
        self.assertTrue(lines[0].startswith("Rare specs (few players, index less reliable)"))
        self.assertIn("  Holy Priest: index 2.22, 10 players, after announced buffs 2.22 (pending buff)", lines)
        self.assertIn("  Protection Warrior: index 2.22, 10 players", lines)

    def test_missing_roster_is_noted(self):
        out = compute({"barrow-deeps": A, "hyjal-summit": []})
        self.assertEqual(out["weights"], {"barrow-deeps": 1.0})
        self.assertEqual(out["notes"], ["no roster for hyjal-summit: overall weights are now barrow-deeps 100%"])

    def test_trend(self):
        now = [{"class": "Priest", "spec": "Holy", "index": 2.0}]
        demand.trend(now, {"overall": [{"class": "Priest", "spec": "Holy", "index": 1.5}]})
        self.assertEqual(now[0]["delta"], 0.5)
        demand.trend(now, None)
        self.assertIsNone(now[0]["delta"])


if __name__ == "__main__":
    unittest.main()
