"""tools/mining_value.py: which standing spot's ore spawn points are worth the most at auction house prices."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import mining_value as mv  # noqa: E402


class MiningValue(unittest.TestCase):
    def test_item_price_is_the_better_of_auction_after_cut_and_vendor(self):
        self.assertEqual(mv.item_price([90, 100, 5, 0, 0, 200, 50], 10), 190)  # 7-day average, 5% cut
        self.assertEqual(mv.item_price([90, 100, 5, 0, 0, None, 50], 10), 95)
        self.assertEqual(mv.item_price([90, 9000, 5, 0, 0, 9000, 0], 10), 10)  # nothing sold: vendor only
        self.assertEqual(mv.item_price(None, 10), 10)

    def test_node_value_from_how_often_players_saw_each_item(self):
        loot = [{"id": 1, "count": 100, "outof": 100, "lo": 1, "hi": 3},
                {"id": 2, "count": 5, "outof": 100, "lo": 1, "hi": 1},
                {"id": 3, "count": -1, "outof": 100, "lo": 1, "hi": 1}]
        self.assertEqual(mv.node_value(loot, {1: 100, 2: 1000, 3: 10 ** 6}), 250)

    def test_shared_point_counts_each_ore_by_how_often_it_is_mined_and_by_skill(self):
        values, mined = {"Tin": (100, 65), "Gold": (1000, 155)}, {"Tin": 9000, "Gold": 1000}
        self.assertEqual(mv.point_value({"Tin", "Gold"}, values, mined, 300), 190)
        self.assertEqual(mv.point_value({"Tin", "Gold"}, values, mined, 100), 90)

    def test_reports_a_few_yards_apart_are_one_spawn_point(self):
        places, ores = mv.merge_nodes({"Tin": [(0, 0), (6, 0)], "Silver": [(3, 3), (500, 0)]})
        self.assertEqual(len(places), 2)
        self.assertEqual(ores, [{"Tin", "Silver"}, {"Silver"}])

    def test_a_few_rich_points_beat_many_cheap_ones_and_you_stand_between_them(self):
        places = [(0, 0), (40, 0), (80, 0), (1000, 0), (1080, 0)]
        spots = mv.best_spots(places, [1, 1, 1, 50, 50])
        self.assertAlmostEqual(spots[0]["x"], 1040, delta=2)
        self.assertEqual(spots[0]["value"], 100)
        self.assertLessEqual(spots[0]["walk"], 42)
        self.assertEqual(spots[1]["points"][100], 3)

    def test_addon_spot_says_how_many_nodes_of_each_ore_to_expect(self):
        ores = [{"Tin", "Gold"}, {"Tin"}, {"Tin"}]
        inside = [True, True, False]
        self.assertEqual(mv.spot_ores(ores, inside, {"Tin": 9000, "Gold": 1000}), {"Tin": [1.9, 2], "Gold": [0.1, 1]})

    def test_zone_levels_from_guide_names_else_forever_quests(self):
        names = ["24-27 Duskwood/Redridge", "29-32 Duskwood", "30-33 Hillsbrad/Arathi", "1-60 ADV Duskwood Mage AoE"]
        quests = [{"zone": "Mount Hyjal", "level": 57}, {"zone": "Mount Hyjal", "level": 60}]
        levels = mv.zone_levels(["Duskwood", "Arathi Highlands", "Mount Hyjal", "Nowhere"], names, quests)
        self.assertEqual(levels, {"Duskwood": (24, 32), "Arathi Highlands": (30, 33), "Mount Hyjal": (57, 60)})

    def test_zone_side(self):
        self.assertEqual([mv.zone_side(z, {"Westfall"}, {"Durotar"}) for z in ("Westfall", "Duskwood", "Durotar", "Feralas")],
                         ["A", "A", "H", None])

    def test_each_side_gets_its_own_best_spots(self):
        found = [(9, "A"), (8, "A"), (7, "A"), (3, None), (2, "H")]
        self.assertEqual(mv.best_per_side(found, 2, lambda f: f[1]), [(9, "A"), (8, "A"), (3, None), (2, "H")])

    def test_lua_data(self):
        text = mv.lua_value({"a": [1, 2.5, "x\"y", True], 7: "z"})
        self.assertEqual(text, '{["a"]={1,2.5,"x\\"y",true},[7]="z"}')

    def test_single_point_is_not_a_spot(self):
        self.assertEqual(mv.best_spots([(0, 0), (900, 900)], [5, 5]), [])


if __name__ == "__main__":
    unittest.main()
