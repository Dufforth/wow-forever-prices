"""The API catalog on the real Forever sources: counts match the source files, 20 hand-checked lookups, short answers.

Skipped when the catalog or the downloaded sources are not on this PC (build them with tools/apidb_build.py).
"""
import contextlib
import io
import re
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import api  # noqa: E402
from apidb import paths, query  # noqa: E402

DB = paths.db_path()
SRC = paths.sources_path()
UI = SRC / "wow-ui-source"
DOCS = UI / "Interface/AddOns/Blizzard_APIDocumentationGenerated"
RES = SRC / "blizzard-interface-resources/Resources"
READY = DB.is_file() and DOCS.is_dir() and RES.is_dir()
TOKEN_LIMIT = 1000
CHARS_PER_TOKEN = 3  # a cautious estimate: real text averages 3.5 to 4 characters per token


def raw(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def doc_text() -> str:
    return "\n".join(raw(p) for p in sorted(DOCS.glob("*Documentation.lua")))


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = api.main(["--db", str(DB), *argv])
    return code, out.getvalue() + err.getvalue()


def names_in_list(filename: str, pattern: str) -> list:
    return re.findall(pattern, raw(RES / filename), re.M)


@unittest.skipUnless(READY, "catalog or sources not available on this PC")
class CountsMatchSources(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.con = query.connect(DB)
        cls.docs = doc_text()

    @classmethod
    def tearDownClass(cls):
        cls.con.close()

    def count(self, sql):
        return self.con.execute(sql).fetchone()[0]

    def test_documented_functions_and_methods(self):
        db = self.count("SELECT count(*) FROM entries WHERE kind IN ('function','method') AND documented=1 AND detail NOT LIKE '%\"documented_as\"%'")
        self.assertEqual(db, len(re.findall(r'Type = "Function"', self.docs)))

    def test_events_enums_structs_callbacks(self):
        self.assertEqual(self.count("SELECT count(*) FROM entries WHERE kind='event' AND documented=1"), len(re.findall(r'Type = "Event"', self.docs)))
        self.assertEqual(self.count("SELECT count(*) FROM entries WHERE kind='enum' AND documented=1"), len(re.findall(r'Type = "Enumeration"', self.docs)))
        self.assertEqual(self.count("SELECT count(*) FROM entries WHERE kind='struct'"), len(re.findall(r'Type = "Structure"', self.docs)))
        self.assertEqual(self.count("SELECT count(*) FROM entries WHERE kind='callback'"), len(re.findall(r'Type = "CallbackType"', self.docs)))

    def test_documented_constants(self):
        rows = re.findall(r"^\s*\{ Name = \"\w+\", Type = \"[^\"]+\", Value = ", self.docs, re.M)
        self.assertEqual(self.count("SELECT count(*) FROM entries WHERE kind='constant' AND documented=1"), len(rows))

    def test_every_listed_global_function_and_event_is_present(self):
        names = names_in_list("GlobalAPI.lua", r'^\t"([^"]+)",')
        have = {r[0] for r in self.con.execute("SELECT full_name FROM entries WHERE kind='function'")}
        self.assertGreater(len(names), 7000)
        self.assertEqual(sorted(set(names) - have), [])
        events = names_in_list("Events.lua", r'^\t\t"([A-Z0-9_]+)",')
        have_ev = {r[0] for r in self.con.execute("SELECT full_name FROM entries WHERE kind='event'")}
        self.assertEqual(sorted(set(events) - have_ev), [])
        literal = set(re.findall(r'LiteralName = "([A-Z0-9_]+)"', self.docs))
        self.assertEqual(sorted(literal - have_ev), [])

    def test_name_lists_templates_cvars_strings(self):
        def n(kind):
            return self.count(f"SELECT count(*) FROM entries WHERE kind='{kind}'")
        self.assertEqual(n("mixin"), len(names_in_list("Mixins.lua", r'^\t"([^"]+)",')))
        self.assertEqual(n("frame"), len(names_in_list("Frames.lua", r'^\t"([^"]+)",')))
        self.assertEqual(n("ui_function"), len(names_in_list("FrameXML.lua", r'^\t"([^"]+)",')))
        self.assertEqual(n("template"), len(names_in_list("Templates.lua", r'^\t\["([^"]+)"\] = ')))
        live = raw(RES / "CVars.lua").split("local PTR")[0]
        var_part, command_part = live.split("\tcommand = {") if "\tcommand = {" in live else (live, "")
        self.assertEqual(n("cvar"), len(re.findall(r'^\t\t\["([^"]+)"\] = ', var_part, re.M)))
        self.assertEqual(n("command"), len(re.findall(r'^\t\t\["([^"]+)"\] = ', command_part, re.M)))
        self.assertEqual(n("string"), len(re.findall(r'^(?:_G\["[^"]+"\]|\w+) = ', raw(RES / "GlobalStrings/enUS.lua"), re.M)))

    def test_every_enum_in_the_lists_is_present(self):
        names = set(re.findall(r"^\t(\w+) = \{", raw(RES / "LuaEnum.lua").split("\nConstants = {")[0], re.M))
        have = {r[0].replace("Enum.", "", 1) for r in self.con.execute("SELECT full_name FROM entries WHERE kind='enum'")}
        self.assertEqual(sorted(names - have), [])


@unittest.skipUnless(READY, "catalog or sources not available on this PC")
class HandCheckedLookups(unittest.TestCase):
    """20 lookups; each expectation was read from the source file by hand (file and line are checked against the file itself)."""

    def lookup(self, *argv):
        code, out = run(*argv)
        self.assertLess(len(out) // CHARS_PER_TOKEN, TOKEN_LIMIT, f"too long for {argv}: {len(out)} characters")
        return code, out

    def has(self, out, *needles):
        for needle in needles:
            self.assertIn(needle, out)

    def source_line_names(self, out, name):
        """The 'source:' line points at a file line that really holds the entry's name."""
        m = re.search(r"source: (\S+):(\d+)", out)
        self.assertIsNotNone(m, out)
        text = raw(SRC / m.group(1)).splitlines()[int(m.group(2)) - 1]
        self.assertIn(name, text)

    def test_01_unit_health(self):
        _, out = self.lookup("UnitHealth")
        self.has(out, "UnitHealth(unit, usePredicted) -> result", "usePredicted: bool (Default=true)", "SecretReturns=true", "SecretArguments=AllowedWhenUntainted")
        self.source_line_names(out, '"UnitHealth"')

    def test_02_spell_cooldown(self):
        _, out = self.lookup("C_Spell.GetSpellCooldown")
        self.has(out, "SecretWhenCooldownsRestricted=true", "SecretArguments=AllowedWhenTainted", "MayReturnNothing=true", "Returns nil if spell is not found",
                 "returns: spellCooldownInfo: SpellCooldownInfo")
        self.source_line_names(out, '"GetSpellCooldown"')

    def test_03_aura_by_index(self):
        _, out = self.lookup("C_UnitAuras.GetAuraDataByIndex")
        self.has(out, "filter: AuraFilters?", "returns: aura: AuraData?", "RequiresUnitAuraAccess=true", "SecretWhenUnitAuraRestricted=true")
        self.source_line_names(out, '"GetAuraDataByIndex"')

    def test_04_quest_flagged(self):
        _, out = self.lookup("C_QuestLog.IsQuestFlaggedCompleted")
        self.has(out, "questID: number", "isCompleted: bool", "SecretArguments=AllowedWhenUntainted")
        self.source_line_names(out, '"IsQuestFlaggedCompleted"')

    def namespace_count(self, ns):
        """Functions the raw documentation files put in a namespace."""
        total = 0
        for path in DOCS.glob("*Documentation.lua"):
            text = raw(path)
            if f'Namespace = "{ns}"' in text:
                total += len(re.findall(r'Type = "Function"', text))
        return total

    def test_05_auction_house_namespace(self):
        _, out = run("--ns", "C_AuctionHouse", "--kind", "function", "--limit", "500")  # a whole namespace is a list, not a normal lookup
        lines = [ln for ln in out.splitlines() if ln.startswith("function")]
        self.assertEqual(len(lines), self.namespace_count("C_AuctionHouse"))
        self.assertTrue(all("C_AuctionHouse." in ln for ln in lines))

    def test_06_damage_meter_namespace(self):
        con = query.connect(DB)
        try:
            names = {r["full_name"] for r in query.find(con, "", kind="function", namespace="C_DamageMeter", limit=500)}
        finally:
            con.close()
        self.assertEqual(len(names), self.namespace_count("C_DamageMeter"))
        self.assertIn("C_DamageMeter.IsDamageMeterAvailable", names)

    def test_07_issecretvalue(self):
        _, out = self.lookup("issecretvalue")
        self.has(out, "issecretvalue(value) -> isSecret", "value: LuaValueReference", "SecureHooksAllowed=false", "Returns true if a supplied value is a secret value.")
        self.source_line_names(out, '"issecretvalue"')

    def test_08_spellcast_succeeded(self):
        _, out = self.lookup("UNIT_SPELLCAST_SUCCEEDED")
        self.has(out, "unitTarget: UnitTokenVariant; castGUID: WOWGUID; spellID: number; castBarID: UnitCastBarID? (NeverSecret=true)",
                 "SecretWhenUnitSpellCastRestricted=true", "SynchronousEvent=true")
        self.source_line_names(out, '"UnitSpellcastSucceeded"')

    def test_09_name_that_does_not_exist(self):
        code, out = self.lookup("NoSuchFunctionAnywhere")
        self.assertEqual(code, 1)
        self.assertIn("not found in the Forever catalog", out)

    def test_10_item_quality_enum(self):
        _, out = self.lookup("Enum.ItemQuality")
        self.has(out, "Poor = 0", "Epic = 4", "Heirloom = 7", "WoWToken = 8")
        self.source_line_names(out, '"ItemQuality"')
        _, member = self.lookup("Enum.ItemQuality.Epic")
        self.has(member, "Epic = 4")

    def test_11_timer_after(self):
        _, out = self.lookup("C_Timer.After")
        self.has(out, "seconds: number; callback: TimerCallback", "SecretArguments=AllowedWhenUntainted")
        self.source_line_names(out, '"After"')

    def test_12_listed_but_undocumented_function(self):
        _, out = self.lookup("CreateFrame")
        self.has(out, "[no documentation: name only]")
        self.source_line_names(out, '"CreateFrame"')

    def test_13_widget_method_linked_to_its_documentation(self):
        _, out = self.lookup("Frame:RegisterEvent")
        self.has(out, "eventName: cstring", "registered: bool", "SecretArguments=AllowedWhenUntainted")
        self.source_line_names(out, '"RegisterEvent"')

    def test_14_global_that_is_not_in_the_client(self):
        self.assertNotIn('"GetSpellInfo"', raw(RES / "GlobalAPI.lua"))
        code, out = self.lookup("GetSpellInfo")
        self.assertNotIn("function    GetSpellInfo", out)
        self.assertIn("C_Spell.GetSpellInfo", out)

    def test_15_struct(self):
        _, out = self.lookup("SpellCooldownInfo")
        self.has(out, "startTime: number", "duration: number")
        self.source_line_names(out, '"SpellCooldownInfo"')

    def test_16_template(self):
        _, out = self.lookup("UIPanelButtonTemplate")
        self.has(out, "mixin: UIPanelButtonMixin", "type: Button", "inherits: UIPanelButtonNoTooltipTemplate")
        self.source_line_names(out, '"UIPanelButtonTemplate"')

    def test_17_mixin(self):
        _, out = self.lookup("CallbackRegistryMixin")
        self.has(out, "mixin CallbackRegistryMixin")
        self.source_line_names(out, '"CallbackRegistryMixin"')

    def test_18_global_string_english_and_spanish(self):
        _, out = self.lookup("ERR_NOT_IN_COMBAT")
        for loc in ("enUS", "esES", "esMX"):
            line = next(ln for ln in raw(RES / f"GlobalStrings/{loc}.lua").splitlines() if ln.startswith("ERR_NOT_IN_COMBAT = "))
            text = re.search(r'= "(.*)";$', line).group(1)
            self.assertIn(text, out)

    def test_19_cvar(self):
        _, out = self.lookup("Sound_EnableAllSound")
        self.has(out, "default: 1", "category: 7")
        self.source_line_names(out, '"Sound_EnableAllSound"')

    def test_20_item_info_and_a_lua_defined_global(self):
        _, out = self.lookup("C_Item.GetItemInfo")
        self.has(out, "MayReturnNothing=true", "itemInfo: ItemInfo")
        self.source_line_names(out, '"GetItemInfo"')
        _, cv = self.lookup("GetCVar")
        self.has(cv, "ui_function GetCVar")  # defined by Blizzard's own Lua, not a C function

    def test_usage_examples_point_at_real_lines(self):
        _, out = run("C_Timer.After", "--examples", "3")
        shown = re.findall(r"^  (wow-ui-source/\S+\.lua):(\d+): (.+)$", out, re.M)
        self.assertGreaterEqual(len(shown), 3)
        for f, line, text in shown:
            self.assertEqual(raw(SRC / f).splitlines()[int(line) - 1].strip()[:160], text)
            self.assertIn("C_Timer.After", text)

    def test_build_info(self):
        _, out = run("--info")
        self.has(out, "1.60.1.71346", "1.60.1.71139")


if __name__ == "__main__":
    unittest.main()
