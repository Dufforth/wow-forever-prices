"""Do the gates still go red? Breaks a temporary copy of the real addon in one known way at a time and expects the matching
check to report that break, and nothing of that kind to be new before it. The real files are never touched.
tests/test_lint.py does the same on a small made-up addon; this one proves it on the code that ships."""
import shutil
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import lint  # noqa: E402
import lint_taint  # noqa: E402
import mock_check  # noqa: E402

HAVE_CATALOG = (lint.DEV / "apidb.sqlite").exists() and (lint.DEV / "lint" / "forever_names.json").exists()
TARGET = "Zone.lua"
# check tag: (file, text added at its end)
BREAKS = {
    "syntax": (TARGET, "local broken = = 1"),
    "toc": ("GateRedNew.lua", "local ADDON, ns = ..."),
    "locale": (TARGET, 'local gateRed = L["Gate red: no Spanish text for this"]'),
    "format": ("LocaleES.lua", 'ES["Gate red %s has %d"] = "%d tiene %s"'),
    "taint": (TARGET, "local function GateRed() OpenAllBags() end"),
    "nilable": (TARGET, "local function GateRed(id) return C_Spell.GetSpellInfo(id).name end"),
    "secret": (TARGET, 'local function GateRed() return UnitHealth("target") / 2 end'),
    "api": (TARGET, "local function GateRed() return GetNumTalentTabs() end"),
}
NEEDS_CATALOG = {"nilable", "secret", "api"}


def findings(addon, name):
    """The findings of every check except the language server (slow; test_lint.py covers it) for one file of the copy."""
    files = [addon / name] if name.endswith(".lua") and name != "LocaleES.lua" else []
    out = lint.check_syntax(files)[0] + lint.check_toc(addon, files)[0] + lint.check_locale(addon, files)[0]
    out += lint_taint.check_formats(addon) + lint_taint.check_taint(files, *lint.game_names())
    if HAVE_CATALOG:
        con = sqlite3.connect(lint.DEV / "apidb.sqlite")
        try:
            out += lint.check_catalog_calls(files, lint.load_names()) + lint.check_api(addon, files, lint.api_rows(addon, con))
        finally:
            con.close()
    return out


class GatesGoRed(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addon = Path(cls.tmp.name) / lint.DEFAULT_ADDON.name
        shutil.copytree(lint.DEFAULT_ADDON, cls.addon)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_each_break_is_reported(self):
        for tag, (name, text) in BREAKS.items():
            if tag in NEEDS_CATALOG and not HAVE_CATALOG:
                continue
            with self.subTest(tag):
                path = self.addon / name
                before = path.read_text(encoding="utf-8") if path.exists() else None
                old = {lint.key(f) for f in findings(self.addon, name if before is not None else TARGET)}
                try:
                    path.write_text((before or "") + "\n" + text + "\n", encoding="utf-8")
                    new = [f for f in findings(self.addon, name) if lint.key(f) not in old]
                finally:
                    path.unlink() if before is None else path.write_text(before, encoding="utf-8")
                self.assertIn(tag, [f[2] for f in new])

    @unittest.skipUnless(HAVE_CATALOG, "needs the local catalog")
    def test_mock_check_reports_an_invented_function(self):
        sim = Path(self.tmp.name) / "gate_red_sim.py"
        sim.write_text('LUA = """\nGetTalentTabInfo = function() return 1 end\n"""\n', encoding="utf-8")
        self.assertEqual(mock_check.main(["--baseline", str(Path(self.tmp.name) / "none.json"), str(sim)]), 1)


if __name__ == "__main__":
    unittest.main()
