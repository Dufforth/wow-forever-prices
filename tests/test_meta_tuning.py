import datetime
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools" / "meta"))
import parse_forum  # noqa: E402
import tuning  # noqa: E402

TOPIC = json.loads((HERE / "data" / "meta" / "forum" / "2447984.json").read_text(encoding="utf-8"))
TODAY = datetime.date(2026, 12, 13)


class TuningTest(unittest.TestCase):
    def test_healer_lines_are_pending_buffs(self):
        changes, raid = tuning.parse_topic(TOPIC, TODAY)
        for klass, count in (("Paladin", 5), ("Priest", 4), ("Shaman", 5)):
            rows = [c for c in changes if c["class"] == klass]
            self.assertEqual(len(rows), count, klass)
            self.assertEqual({(c["direction"], c["live"]) for c in rows}, {("buff", "pending")}, klass)
        self.assertEqual(raid, [])

    def test_staff_reply_with_a_change_list_is_kept(self):
        rows = [c for c in tuning.parse_topic(TOPIC, TODAY)[0] if c["class"] == "Warrior"]
        self.assertIn(("Arms", "Mortal Strike", "buff"), {(c["spec"], c["ability"], c["direction"]) for c in rows})

    def test_live_after_the_date_in_the_title(self):
        changes = tuning.parse_topic(TOPIC, datetime.date(2026, 12, 16))[0]
        self.assertEqual({c["live"] for c in changes}, {"live"})

    def test_direction_rules(self):
        for line, want in (("Volley now has a 30 second cooldown.", "nerf"), ("Mana cost reduced by 20%.", "buff"),
                           ("Lone Wolf increases damage by 15% (was 20%).", "nerf"), ("Lunar Mark cooldown increased by 7 seconds.", "nerf"),
                           ("Spearing Strike now generates 15 Rage (was a 15 Rage cost).", "buff"), ("Fixed an issue.", "neutral"),
                           ("Boot Knife decreases the cost of your next move by 10 Energy.", "buff")):
            self.assertEqual(tuning.direction(line), want, line)

    def test_hotfix_post_dates_raids_and_repeats(self):
        cooked = ("<p><strong>December 11, 2026</strong></p><p>Dungeons and Raids</p><ul><li>Hyjal Summit<ul><li>Anara Chillwind<ul>"
                  "<li>Starfall damage reduced by 35%</li></ul></li></ul></li></ul><p><strong>December 4, 2026</strong></p>"
                  "<p>Classes</p><ul><li>Rogue<ul><li>Subtlety<ul><li>Hemorrhage damage reduced by 10%.</li></ul></li></ul></li></ul>")
        post = {"post_number": 1, "staff": True, "created_at": "2026-11-06T00:00:00Z", "cooked": cooked}
        topic = {"id": 1, "title": "WoW: Forever Hotfixes", "created_at": post["created_at"], "post_stream": {"posts": [post]}}
        data = parse_forum.build([topic, dict(topic, id=2)], "2026-12-10", TODAY)
        self.assertEqual(data["changes"], [])
        self.assertEqual([(r["raid"], r["boss"], r["date"]) for r in data["raid"]], [("Hyjal Summit", "Anara Chillwind", "2026-12-11")])
        data = parse_forum.build([topic], "2026-12-01", TODAY)
        self.assertEqual([(c["class"], c["spec"], c["direction"]) for c in data["changes"]], [("Rogue", "Subtlety", "nerf")])
        rogue = tuning.predictions(data["changes"], "2026-12-01")[0]
        self.assertEqual(rogue["status"], "confirmed")

    def test_summary_is_short_and_has_the_predictions(self):
        with tempfile.TemporaryDirectory() as tmp:
            data = parse_forum.build([TOPIC], "2026-12-10", TODAY)
            (Path(tmp) / "tuning.json").write_text(json.dumps(data), encoding="utf-8")
            lines = tuning.tuning_summary(tmp)
        self.assertLessEqual(len(lines), 25)
        self.assertIn("| Paladin | 5 | 0 | 0 | pending |", lines)
        self.assertTrue(any(l.startswith("| Subtlety Rogue nerf | not yet") for l in lines))


if __name__ == "__main__":
    unittest.main()
