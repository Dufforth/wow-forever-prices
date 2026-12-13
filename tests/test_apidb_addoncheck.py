"""tools/apidb/addoncheck.py: an addon's API use compared with the catalog (made-up addon, made-up catalog)."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import apidb_fixture as fx  # noqa: E402
from apidb import addoncheck, build, query  # noqa: E402

A_LUA = '''local f = GizmoUndocumented("Frame")
f:RegisterEvent("WIDGET_SPUN")
f:RegisterEvent("WIDGET_NOT_REAL")
local n = C_Widgets.GetWidgetCount(1)
local x = C_Widgets.Vanished(2)
if C_Widgets.Gone then C_Widgets.Gone() end
local function mine() end
mine()
OurGlobal()
local ref = GizmoSpin
-- C_Widgets.Commented()
local text = "C_Widgets.InsideString()"
local kind = Enum.WidgetKind.Round
local bad = Enum.NoSuchEnum.Value
if C_Widgets.Maybe then C_Widgets.Maybe() end
''' + "\n" * 20 + "C_Widgets.Maybe()\n"

B_LUA = '''function OurGlobal() return strmissing(3) end
local t = {}
table.insert(t, 1)
local cb = function(handler) handler() end
'''


class AddonCheck(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        root = Path(cls.tmp.name)
        src = fx.make_sources(root / "src")
        build.build_db(src, root / "db.sqlite")
        addon = root / "addon"
        addon.mkdir()
        (addon / "A.lua").write_text(A_LUA, encoding="utf-8")
        (addon / "B.lua").write_text(B_LUA, encoding="utf-8")
        con = query.connect(root / "db.sqlite")
        cls.rows = {r["name"]: r for r in addoncheck.check(con, addon)}
        con.close()

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def status(self, name):
        self.assertIn(name, self.rows)
        return self.rows[name]["status"]

    def test_found(self):
        for name in ("C_Widgets.GetWidgetCount", "GizmoUndocumented", "GizmoSpin", "WIDGET_SPUN", "Enum.WidgetKind"):
            self.assertEqual(self.status(name), "found", name)

    def test_missing_unguarded_guarded_and_partly(self):
        self.assertEqual(self.status("C_Widgets.Vanished"), "missing")
        self.assertEqual(self.status("strmissing"), "missing")
        self.assertEqual(self.status("WIDGET_NOT_REAL"), "missing")
        self.assertEqual(self.status("Enum.NoSuchEnum"), "missing")
        self.assertEqual(self.status("C_Widgets.Gone"), "missing_guarded")
        self.assertEqual(self.status("C_Widgets.Maybe"), "missing_partly_guarded")

    def test_things_that_are_not_api(self):
        for name in ("mine", "OurGlobal", "handler", "C_Widgets.Commented", "C_Widgets.InsideString"):
            self.assertNotIn(name, self.rows, name)

    def test_standard_library_and_places(self):
        self.assertNotIn("table.insert", self.rows)  # not in the sample catalog's Lua list, and not an API name we can judge
        use = self.rows["C_Widgets.Vanished"]["uses"][0]
        self.assertEqual((use["file"], use["line"], use["guarded"]), ("A.lua", 5, False))
        self.assertEqual(len(self.rows["C_Widgets.Maybe"]["uses"]), 3)

    def test_sorted_with_problems_first_and_markdown(self):
        order = [r["status"] for r in addoncheck.sort_rows(self.rows.values())]
        self.assertEqual(order, sorted(order, key=["missing", "missing_partly_guarded", "missing_guarded", "found"].index))
        text = addoncheck.markdown(addoncheck.sort_rows(self.rows.values()), {"ui_build": "9.9.9.12345", "lists_build": "x"})
        self.assertLess(text.index("C_Widgets.Vanished"), text.index("C_Widgets.GetWidgetCount"))
        self.assertIn("9.9.9.12345", text)


if __name__ == "__main__":
    unittest.main()
