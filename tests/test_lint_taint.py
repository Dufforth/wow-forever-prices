"""tools/lint_taint.py: taint patterns, translation formats and unused functions, on small made-up files (no downloads)."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import lint_taint as lt  # noqa: E402


class Case(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)

    def write(self, text, name="A.lua"):
        p = self.dir / name
        p.write_text(text, encoding="utf-8")
        return p

    def taint(self, text):
        return [(f[1], f[2]) for f in lt.check_taint([self.write(text)], frames=lt.GAME_FRAMES, functions={"MerchantFrame_Update"})]


class Taint(Case):
    def test_each_pattern_is_found(self):
        for text in ("MerchantFrame.page = 2", "PlayerFrame.myData.x = 1", "MerchantFrame:SetScript('OnShow', f)",
                     "StaticPopupDialogs.MINE = {}", "StaticPopupDialogs['MINE'] = {}", "StaticPopup_Show('MINE')", "HelpTip:Show(a, b)",
                     "OpenAllBags()", "ToggleBag(1)", "RegisterGameMenuEscHandler(1, f)", "UIPanelWindows['X'] = {}",
                     "f:RegisterEvent('COMBAT_LOG_EVENT_UNFILTERED')", "function MerchantFrame_Update() end",
                     "_G.MerchantFrame_Update = f", "_G['MerchantFrame_Update'] = f", "MerchantFrame_Update = f"):
            with self.subTest(text):
                self.assertEqual(self.taint(text), [(1, "taint")])

    def test_safe_code_is_quiet(self):
        for text in ("local p = MerchantFrame.page", "if MerchantFrame.page == 2 then end", "MerchantFrame:HookScript('OnShow', f)",
                     "hooksecurefunc('MerchantFrame_Update', f)", "MerchantFrame_Update()", "CloseAllBags()", "-- OpenAllBags()",
                     "print('OpenAllBags()')", "myFrame.page = 2", "ns.MerchantFrame.page = 2", "ns:OpenAllBags()", "ns.OpenBag(1)",
                     "tinsert(UISpecialFrames, 'X')", "SlashCmdList.MINE = f", "local t = { MerchantFrame_Update = f }", "local t = {\n  MerchantFrame_Update = f,\n}",
                     "local MerchantFrame = {}\nMerchantFrame.page = 1", "if e == 'COMBAT_LOG_EVENT_UNFILTERED' then end",
                     "local MerchantFrame_Update = MerchantFrame_Update", "function ns.MerchantFrame_Update() end"):
            with self.subTest(text):
                self.assertEqual(self.taint(text), [])


class Formats(Case):
    def formats(self, en, es):
        self.write(f'local ES = {{}}\nES["{en}"] = "{es}"\n', "LocaleES.lua")
        return [f[1] for f in lt.check_formats(self.dir)]

    def test_wrong_order_count_and_type(self):
        for en, es in (("%s has %d", "%d tiene %s"), ("%s of %s", "%s"), ("%d left", "quedan %s"), ("%.1f g", "%d g"), ("Buy", "Compra %d")):
            with self.subTest(en):
                self.assertEqual(self.formats(en, es), [2])

    def test_same_or_positional_is_quiet(self):
        for en, es in (("%s has %d", "%s tiene %d"), ("%s has %d", "%2$d de %1$s"), ("5% cut", "tras el 5%"), ("%d%% off", "%d%% menos"),
                       ("%.1f g", "%.2f g"), ("50% cheaper", "50% de rebaja")):
            with self.subTest(en):
                self.assertEqual(self.formats(en, es), [])

    def test_no_spanish_file(self):
        self.assertEqual(lt.check_formats(self.dir), [])


class Unused(Case):
    def test_only_functions_named_nowhere_else(self):
        self.write("local M = {}\nfunction M.Used() end\nfunction M.Dead() end\nfunction M:Method() end\nM.ByName = function() end\n"
                   "function M.Loop()\n  M.Loop()\nend\n")
        self.write("M.Used()\nlocal key = 'ByName'\n-- Dead is only in a comment\n", "B.lua")
        self.assertEqual([f[3].split()[0] for f in lt.find_unused(self.dir)], ["Dead", "Method"])


if __name__ == "__main__":
    unittest.main()
