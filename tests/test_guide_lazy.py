"""The guide's RestedXP routes are written as text and built on first use (tools/build_addon_guide.py). The built
tables must be exactly the old all-tables file's: every step, step record, quest and note of every route."""
import json
import sys
import unittest
from pathlib import Path

import lupa.lua51 as L

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import build_addon_guide as B  # noqa: E402

STORE = (ROOT / "addon" / "DufforthTweaksHelper" / "FightStore.lua").read_text(encoding="utf-8")
FIELDS = ["uiMaps", "extras", "travel", "guides", "spirit", "routes", "quests"]


def runtime(source):
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STORE)
    lua.execute(source)
    return lua


class LazyGuideTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads((ROOT / "catalog" / "route.json").read_text(encoding="utf-8"))
        cls.generated = B.lua(cls.data, lazy=True)
        cls.shipped = (ROOT / "addon" / "DufforthTweaksHelper" / "GuideData.lua").read_text(encoding="utf-8")

    def setUp(self):
        self.lazy = runtime(self.generated)

    def test_shipped_file_is_what_the_builder_writes(self):
        self.assertEqual(self.shipped.replace("\r\n", "\n"), self.generated)

    def test_routes_are_not_built_until_read(self):
        n = self.lazy.eval("(function() local c = 0 for _ in pairs(DufforthTweaksHelperGuideData.text) do c = c + 1 end return c end)()")
        self.assertEqual(n, 6)
        self.assertIsNone(self.lazy.eval("rawget(DufforthTweaksHelperGuideData.routes['Durotar'], 'rx')"))
        self.assertEqual(self.lazy.eval("DufforthTweaksHelperGuideData.routes['Durotar'].parts[1] ~= nil"), True)  # the menu needs no build

    def test_every_route_quest_and_note_is_unchanged(self):
        # Builds every route, then compares each top-level part of the new data with the old one, cell by cell.
        self.flat = runtime(B.lua(self.data, lazy=False))
        self.lazy.execute("local d = DufforthTweaksHelperGuideData; for name, r in pairs(d.routes) do local _ = r.rx end")
        self.assertIsNone(self.lazy.eval("next(DufforthTweaksHelperGuideData.text)"), "text left over after building")
        self.lazy.execute("DufforthTweaksHelperGuideData.text = nil")
        self.flat.execute("local S = DufforthTweaksHelperFightStore; FLAT = {} for k, v in pairs(DufforthTweaksHelperGuideData) do FLAT[k] = S.Serialize(v) end")
        for field in FIELDS:
            self.lazy.globals().FLAT_TEXT = self.flat.eval(f"FLAT['{field}']")
            same = self.lazy.eval(f"DufforthTweaksHelperFightStore.Same(DufforthTweaksHelperFightStore.Deserialize(FLAT_TEXT), DufforthTweaksHelperGuideData['{field}'])")
            self.assertTrue(same, field)
        steps = self.lazy.eval("(function() local n = 0 for _, r in pairs(DufforthTweaksHelperGuideData.routes) do n = n + #r.steps end return n end)()")
        self.assertEqual(steps, 39929)

    def test_pruning_a_start_drops_its_text(self):
        lua = self.lazy
        lua.execute("Guide = {}")
        src = (ROOT / "addon" / "DufforthTweaksHelper" / "GuideRxPoints.lua").read_text(encoding="utf-8")
        start = src.index("function Guide.PruneRoutes")
        lua.execute(src[start:src.index("\nend\n", start) + 5])
        lua.execute("Guide.PruneRoutes(DufforthTweaksHelperGuideData, { Durotar = true, ['Durotar (dungeons)'] = true })")
        left = lua.eval("(function() local t = {} for k in pairs(DufforthTweaksHelperGuideData.text) do t[#t + 1] = k end table.sort(t) return table.concat(t, '|') end)()")
        self.assertEqual(left, "Durotar|Durotar (dungeons)")
        self.assertIsNotNone(lua.eval("DufforthTweaksHelperGuideData.pruned['Mulgore']"))


if __name__ == "__main__":
    unittest.main()
