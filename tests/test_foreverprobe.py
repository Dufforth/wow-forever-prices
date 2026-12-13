"""ForeverProbe (addon-dev/ForeverProbe) against a fake Forever client, plus its reader tools/read_probe.py.

The fake client has secret values that raise errors on arithmetic, comparison and text, missing
functions, a fight that starts in the middle of a check, and a reload.

    python tests/test_foreverprobe.py
"""
import re
import sys
import unittest
from pathlib import Path

import lupa.lua51 as L

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
PROBE = ROOT / "addon-dev" / "ForeverProbe"
MOCK = (ROOT / "tests" / "foreverprobe_mock.lua").read_text(encoding="utf-8")
CAP = 300_000
FILES = [l.strip() for l in (PROBE / "ForeverProbe.toc").read_text(encoding="utf-8").splitlines()
         if l.strip() and not l.startswith("#")]
ALLOWED_GLOBALS = {"ForeverProbeDB", "SLASH_FOREVERPROBE1"}
FORBIDDEN_WORDS = ["CastSpell", "UseAction", "TargetUnit", "RunMacro", "EditMacro", "CreateMacro", "SetBinding", "SetCVar",
                   "SendChatMessage", "SendAddonMessage", "BuyMerchantItem", "hooksecurefunc", "securecall", "RunScript",
                   "SetAttribute", "HookScript", "print(", "AddMessage", "PickupContainerItem", "SetOverrideBinding"]


class Game:
    """One fake game session; pass the previous saved text to simulate a reload."""

    def __init__(self, saved=None, remove=(), wrong=(), ghosts_live=(), tweak=None):
        self.lua = L.LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(MOCK)
        self.g = self.lua.globals()
        if saved:
            self.lua.execute(saved)
        self.P = self.lua.table()
        loader = self.lua.eval("function(src, name, P) local f = assert(loadstring(src, '@' .. name)); return f('ForeverProbe', P) end")
        for name in FILES:
            loader((PROBE / name).read_text(encoding="utf-8"), name, self.P)
        for n in self.P.names.values():
            self.g.DefineName(n)
        for n in remove:
            self.g.RemoveName(n)
        for n, v in wrong:
            self.g.SetName(n, v)
        for n in ghosts_live:
            self.g.DefineName(n)
        self.g.ResetGlobals()
        if tweak:
            tweak(self)

    def ev(self, name, *args):
        self.g.FireEvent(name, *args)

    def login(self):
        self.ev("PLAYER_LOGIN")
        self.ev("PLAYER_ENTERING_WORLD")

    def tick(self, seconds):
        self.g.Tick(seconds)

    def fight(self, seconds=14, target=True, spells=True):
        W = self.g.W
        if target:
            W.target = self.lua.eval("{hostile=true, player=false}")
            W.mouse = self.lua.eval("{hostile=true, player=false}")
        self.g.EnterCombat()
        self.tick(seconds / 2)
        if spells:
            for u in ("target", "party1", "nameplate2"):
                self.ev("UNIT_SPELLCAST_SUCCEEDED", u, "guid", self.lua.eval("mksecret('number')"))
            self.ev("CHAT_MSG_SYSTEM", self.lua.eval("mksecret('string')"))
            self.ev("COMBAT_LOG_EVENT_UNFILTERED")
        self.tick(seconds / 2)
        self.g.LeaveCombat()
        self.tick(6)

    def press(self, prefix, index=0):
        btn = self.g.FindButtons(prefix)[index + 1]
        btn._scripts.OnClick(btn)

    def press_memory(self):
        btn = self.g.FindButton("Measure memory")
        btn._scripts.OnClick(btn)
        self.tick(1)

    def logout(self):
        self.ev("PLAYER_LOGOUT")
        return self.g.Serialize("ForeverProbeDB", self.g.ForeverProbeDB)

    def text(self):
        return self.g.AllText()

    def violations(self):
        return list(self.g.VIOLATIONS.values())

    def forbidden(self):
        return list(self.g.FORBIDDEN.values())

    def new_globals(self):
        return [n for n in self.g.NEWGLOBALS.values() if n not in ALLOWED_GLOBALS]


def full_session(game):
    game.login()
    game.tick(30)
    game.fight()
    game.press_memory()
    return game.logout()


class Normal(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import read_probe
        cls.rp = read_probe
        cls.game = Game(remove=["C_Secrets.ShouldAurasBeSecret"], wrong=[("C_CombatLog.IsCombatLogRestricted", "x")],
                        ghosts_live=["GetItemInfo"])
        cls.saved = full_session(cls.game)
        cls.db = read_probe.load_saved(cls.saved)

    def test_no_forbidden_call_no_chat_no_new_globals(self):
        self.assertEqual(self.game.forbidden(), [])
        self.assertEqual(self.game.new_globals(), [])

    def test_no_secret_touched_outside_the_q10_file(self):
        self.assertEqual(self.game.violations(), [])

    def test_no_name_or_guid_saved(self):
        for bad in ("Thrall", "Jaina", "Realm", "Player-1234", "0ABCDEF", "Warrior"):
            self.assertNotIn(bad, self.saved)

    def test_size_cap(self):
        self.assertLess(len(self.saved.encode()), CAP)

    def test_no_check_failed(self):
        self.assertEqual(dict(self.db.get("err", {})), {})

    def test_steps_done_and_final_line_after_reload(self):
        for step in ("login", "fight", "post", "mem"):
            self.assertTrue(self.db["steps"].get(step), step)
        self.assertNotIn("Done, you can turn", self.game.text())
        again = Game(saved=self.saved)
        again.login()
        again.tick(2)
        self.assertIn("Done, you can turn this addon off", again.text())

    def test_garbage_collection_only_out_of_combat(self):
        gc = list(self.game.g.GC.values())
        self.assertGreaterEqual(len(gc), 2)
        self.assertTrue(all(c is False for c in gc))
        kinds = {m["k"]: m for m in self.db["mem"].values()}
        self.assertEqual(set(kinds), {"login", "request"})
        self.assertLess(kinds["login"]["o1"], kinds["login"]["o0"])
        self.assertIn("ver", kinds["request"])
        self.assertEqual(kinds["request"]["ver"], "4.38.5")
        self.assertIn("version 4.38.5", self.rp.report(self.db))

    def test_secret_answers(self):
        q = self.db["q"]
        self.assertEqual(q["Q3|-|combat|none"]["health"], "number:S")
        self.assertEqual(q["Q3|-|ooc|none"]["health"], "number:p")
        ops = q["Q10|-|combat|none"]
        self.assertTrue(ops["add"].startswith("err:"))
        self.assertTrue(ops["if"].startswith("ok:"))
        self.assertEqual(ops["source"], "UnitHealth:target")
        self.assertEqual(q["Q4|hostileNPC|combat|none"]["health"], "number:S")
        self.assertEqual(q["Q7|target|combat|none"]["name"], "string:S")
        self.assertEqual(q["Q13|handler|combat|none"]["can_access_handler"], "false")

    def test_events_and_counts(self):
        evs = [e["e"] for e in self.db["ev"].values()]
        self.assertIn("RD", evs)
        self.assertIn("RE", evs)
        self.assertIn("ARS", evs)
        cnt = self.db["cnt"]
        self.assertEqual(cnt["q8|combat|party|secretid"], 1)
        self.assertEqual(cnt["q9|system_msg|none|secret"], 1)
        self.assertEqual(cnt["q9|combatlog_event|combat|none"], 1)

    def test_spell_table(self):
        self.assertEqual(len(self.db["spells"]), 5)
        self.assertRegex(self.db["spells"][101], r"^n\d,n\d,n\d$")

    def test_api_walk_only_differences(self):
        api = self.db["api"]["result"]
        self.assertEqual(list(api["missing"].values()), ["C_Secrets.ShouldAurasBeSecret"])
        self.assertEqual(dict(api["wrong"]), {"C_CombatLog.IsCombatLogRestricted": "string"})
        self.assertEqual(dict(api["extra"]), {"GetItemInfo": "function"})

    def test_census_and_frames(self):
        fr = self.db["census"]["frames"]
        self.assertGreaterEqual(fr["total"], 200)
        self.assertEqual(fr["ours"], 20)
        rows = self.db["census"]["tables"]["rows"]
        labels = [r["l"] for r in rows.values()]
        self.assertIn("DufforthTweaksHelperDB.logs", labels)
        self.assertIn("DufforthTweaksHelperDB.alts", labels)

    def test_cpu_not_changed(self):
        cpu = self.db["cpu"]["info"]
        self.assertEqual(cpu["script_profile"], "0")
        self.assertIs(cpu["available"], False)
        self.assertEqual(self.game.g.W.scriptProfile, "0")

    def test_reader_report(self):
        text = self.rp.report(self.db)
        for q in range(1, 16):
            self.assertRegex(text, r"(?m)^Q%d\b" % q)
        self.assertIn("C_Secrets.ShouldAurasBeSecret", text)
        self.assertIn("Memory", text)
        self.assertNotIn("Thrall", text)


class HealthHint(unittest.TestCase):
    """The Health hint panel: all 6 variants at once, opens by itself in a fight, takes screenshots, draws only."""
    VARIANTS = ["step01", "step100", "lin01", "lin100", "color01", "special"]

    def start(self, **w):
        game = Game()
        for k, v in w.items():
            setattr(game.g.W, k, v)
        game.g.W.always = True
        game.login()
        game.lua.execute("ForeverProbeDB.shots.auto = true")  # the automatic panel is off by default
        game.tick(20)
        return game

    def test_automatic_panel_and_screenshots_are_off_by_default(self):
        game = Game()
        game.g.W.always = True
        game.login()
        game.tick(20)
        game.g.EnterCombat()
        game.tick(10)
        game.g.LeaveCombat()
        game.tick(10)
        self.assertFalse(self.shown(game))
        self.assertFalse(game.lua.eval("function(P) return P.hwin ~= nil end")(game.P))
        self.assertEqual(game.g.W.shots or 0, 0)
        game.press("Health hint test")  # the button still works, without screenshots
        self.assertTrue(self.shown(game))
        game.g.EnterCombat()
        game.tick(5)
        self.assertEqual(game.g.W.shots or 0, 0)

    def shown(self, game):
        return game.lua.eval("function(P) return P.hwin ~= nil and P.hwin:IsShown() end")(game.P)

    def test_hidden_until_a_fight_then_opens_and_hides_by_itself(self):
        game = self.start()
        self.assertFalse(self.shown(game))
        game.g.EnterCombat()
        game.tick(1)
        self.assertTrue(self.shown(game))
        game.g.LeaveCombat()
        game.tick(3)
        self.assertTrue(self.shown(game))
        game.tick(5)
        self.assertFalse(self.shown(game))

    def test_every_variant_called_in_and_out_of_combat(self):
        game = self.start()
        game.g.W.target = game.lua.eval("{hostile=true, player=false}")
        game.g.EnterCombat()
        game.tick(2)
        game.g.LeaveCombat()
        game.tick(2)
        game.g.W.combat = False
        game.press("Heal ready", 0)  # window is still open for 6 s: out-of-combat drawing happens here
        game.tick(1)
        db = __import__("read_probe").load_saved(game.logout())
        q = db["q"]
        for hint in ("heal", "finisher"):
            for v in self.VARIANTS:
                key = f"Q16|{hint}.{v}|combat|none"
                self.assertIn(key, q, key)
                self.assertTrue(q[key]["apply"].startswith("ok"), (key, q[key]))
            self.assertEqual(q[f"Q16|{hint}.bar|combat|none"]["bar"], "ok")
        self.assertEqual(q["Q16|heal.step01|combat|none"]["call"], "number:S")
        self.assertIn("Q16|heal.step01|ooc|none", q)  # drawn out of combat as well (the 6 s after the fight)
        self.assertEqual(game.violations(), [])
        self.assertEqual(game.forbidden(), [])
        self.assertEqual(db.get("err", {}), {})

    def test_percent_text_takes_the_secret_or_records_the_error(self):
        game = self.start()
        game.g.EnterCombat()
        game.tick(2)
        db = __import__("read_probe").load_saved(game.logout())
        o = db["q"]["Q16|heal.bar|combat|none"]
        self.assertEqual(o["pct"], "number:S")
        self.assertIn("text_format", o)
        self.assertEqual(game.violations(), [])

    def test_secret_goes_straight_to_the_icon(self):
        game = self.start()
        game.g.W.target = game.lua.eval("{hostile=true, player=false}")
        game.g.EnterCombat()
        game.tick(2)
        isSecret = game.lua.eval("function(h) return issecretvalue(h.rows.heal.items[1].icon._alpha) end")
        self.assertTrue(isSecret(game.P.hint))
        self.assertEqual(game.violations(), [])

    def test_errors_are_recorded_not_raised(self):
        game = self.start(hp_error=True)
        game.g.EnterCombat()
        game.tick(2)
        game.g.LeaveCombat()
        db = __import__("read_probe").load_saved(game.logout())
        self.assertTrue(db["q"]["Q16|heal.step01|combat|none"]["call"].startswith("err:"))
        self.assertEqual(db.get("err", {}), {})

    def test_mouse_is_off_on_every_icon(self):
        game = self.start()
        game.g.EnterCombat()
        game.tick(1)
        off = game.lua.eval("function(h) for _, r in pairs(h.rows) do for _, it in ipairs(r.items) do "
                            "if it.icon:IsMouseEnabled() or it.parent:IsMouseEnabled() then return false end end end return true end")
        self.assertTrue(off(game.P.hint))
        db = __import__("read_probe").load_saved(game.logout())
        self.assertEqual(db["q"]["Q16|mouse|ooc|none"]["icon_mouse_enabled"], "false")

    def test_curve_edges_and_edits_in_combat(self):
        game = self.start(curve_locked=True)
        game.g.EnterCombat()
        game.tick(3)
        game.g.LeaveCombat()
        game.tick(3)
        db = __import__("read_probe").load_saved(game.logout())
        step = db["q"]["Q16|curve.step01|ooc|none"]
        self.assertEqual(step["edges"], "1,1,0,0,0")
        lin = db["q"]["Q16|curve.lin01|ooc|none"]
        self.assertEqual(lin["edges"], "1,1,1,0,0")
        self.assertTrue(db["q"]["Q16|curve.step01|combat|none"]["edit_clear"].startswith("err:"))
        self.assertEqual(db["q"]["Q16|curve.step01|ooc|none"]["edit_clear"], "nil")
        self.assertEqual(db["q"]["Q16|curve.step01|combat|none"]["evaluate_secret"], "number:S")

    def test_computed_threshold_rebuilds_the_curve_in_combat(self):
        game = self.start()
        game.g.W.target = game.lua.eval("{hostile=true, player=false}")
        game.g.EnterCombat()
        game.tick(3)
        db = __import__("read_probe").load_saved(game.logout())
        self.assertEqual(db["q"]["Q16|finisher.special|combat|none"]["rebuild"], "ok")

    def test_two_conditions_use_a_plain_parent(self):
        game = self.start()
        game.g.EnterCombat()
        game.tick(2)
        parent = game.lua.eval("function(h) return h.rows.heal.items[6].parent._alpha end")
        self.assertEqual(parent(game.P.hint), 0)
        game.press("Heal ready")
        game.tick(1)
        self.assertEqual(parent(game.P.hint), 1)

    def test_unit_health_events_are_counted_only_while_shown(self):
        game = self.start()
        game.ev("UNIT_HEALTH", "player")
        game.g.EnterCombat()
        game.ev("UNIT_HEALTH", "player")
        game.ev("UNIT_HEALTH", "target")
        game.ev("PLAYER_TARGET_CHANGED")
        game.tick(2)
        db = __import__("read_probe").load_saved(game.logout())
        self.assertEqual(db["cnt"]["q16|event|UNIT_HEALTH|player|combat"], 1)
        self.assertEqual(db["cnt"]["q16|event|UNIT_HEALTH|target|combat"], 1)
        self.assertNotIn("q16|event|UNIT_HEALTH|player|ooc", db["cnt"])
        text = __import__("read_probe").report(db)
        self.assertRegex(text, r"(?m)^Q16\b")

    def test_screenshots_per_fight_and_overall_limits(self):
        game = self.start()
        game.g.EnterCombat()
        game.tick(60)  # a long fight: capped at 12
        game.g.LeaveCombat()
        game.tick(10)
        self.assertEqual(game.g.W.shots, 12)
        for _ in range(3):
            game.g.EnterCombat()
            game.tick(8)
            game.g.LeaveCombat()
            game.tick(8)
        db = __import__("read_probe").load_saved(game.logout())
        s = db["shots"]
        self.assertEqual(s["fights"], 2)  # the third fight is ignored
        kinds = [e["k"] for e in sorted(s["list"].values(), key=lambda e: e["n"])]
        self.assertEqual(kinds[0], "start")
        self.assertIn("end", kinds)
        self.assertEqual(game.g.W.shots, s["n"])
        self.assertTrue(all(e["r"] == "ok" for e in s["list"].values()))
        self.assertEqual(game.violations(), [])
        self.assertEqual(game.forbidden(), [])

    def test_screenshot_error_is_recorded_and_fallback_buttons_appear(self):
        game = self.start(shot_error=True)
        game.g.EnterCombat()
        game.tick(5)
        db = __import__("read_probe").load_saved(game.logout())
        first = db["shots"]["list"][1]
        self.assertTrue(first["r"].startswith("err:"))
        self.assertEqual(db.get("err", {}), {})
        self.assertTrue(game.lua.eval("function(h) return h.ask:IsShown() end")(game.P.hint))

    def test_turn_off_button_stops_the_test(self):
        game = self.start()
        game.g.EnterCombat()
        game.tick(1)
        game.press("Turn test off")
        game.g.LeaveCombat()
        game.tick(8)
        game.g.EnterCombat()
        game.tick(6)
        self.assertFalse(self.shown(game))
        self.assertLessEqual(game.g.W.shots or 0, 2)

    def test_stop_by_itself_survives_a_reload(self):
        game = self.start()
        for _ in range(2):
            game.g.EnterCombat()
            game.tick(8)
            game.g.LeaveCombat()
            game.tick(8)
        saved = game.logout()
        before = game.g.W.shots
        again = Game(saved=saved)
        again.g.W.always = True
        again.login()
        again.tick(20)
        again.g.EnterCombat()
        again.tick(8)
        self.assertEqual(again.g.W.shots or 0, 0)
        self.assertGreater(before, 0)

    def test_manual_button_still_opens_the_panel(self):
        game = self.start()
        game.press("Health hint test")
        self.assertTrue(self.shown(game))


class StepsAndMemory(unittest.TestCase):
    def test_reload_counts_without_the_button_and_memory_reads_by_itself(self):
        game = Game()
        game.login()
        game.tick(30)
        game.fight()
        game.tick(340)  # a reading is taken by itself after the 5 minute counters, out of combat
        saved = game.logout()
        import read_probe
        db = read_probe.load_saved(saved)
        self.assertTrue(db["steps"].get("mem"))
        self.assertIn("auto", {m["k"] for m in db["mem"].values()})
        again = Game(saved=saved)
        again.login()
        again.tick(2)
        self.assertTrue(read_probe.load_saved(again.logout())["steps"].get("reload"))

    def test_reload_counts_even_if_memory_was_never_read(self):
        game = Game()
        game.login()
        game.tick(30)
        saved = game.logout()
        again = Game(saved=saved)
        again.login()
        import read_probe
        self.assertTrue(read_probe.load_saved(again.logout())["steps"].get("reload"))

    def test_button_clicks_are_counted(self):
        game = Game()
        game.login()
        game.tick(30)
        game.press_memory()
        import read_probe
        db = read_probe.load_saved(game.logout())
        self.assertEqual(db["cnt"]["click|mem|ooc"], 1)

    def test_q5_numbers_are_in_the_report(self):
        game = Game()
        game.login()
        game.tick(20)
        game.fight()
        import read_probe
        text = read_probe.report(read_probe.load_saved(game.logout()))
        self.assertRegex(text, r"Q5 .*start_secret=\d")


FAKE_MAIN = """
local function alloc(kb) W.mem.lua = W.mem.lua + kb; W.mem.ours = W.mem.ours + kb end
local UI = {}
rawset(_G, "DufforthTweaksHelperGuideUI", UI)
UI.Inner = function() alloc(40) end
UI.Refresh = function(...) alloc(100); UI.Inner(); return 1, 2, "tail" end
UI.Collect = function() W.mem.lua = W.mem.lua - 50 end
UI.Boom = function() alloc(5); error("boom") end
local tick = CreateFrame("Frame", nil, UIParent)
UI.ticker = tick
local n = 0
tick:SetScript("OnUpdate", function() n = n + 1; alloc(10); if n % 20 == 0 then UI.Refresh(1, 2) end end)
local ev = CreateFrame("Frame", nil, UIParent)
UI.events = ev
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:SetScript("OnEvent", function() alloc(5) end)
local child = CreateFrame("Frame", nil, tick)
child:SetScript("OnUpdate", function() alloc(1) end)
-- things that must never be wrapped
local sec = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
sec:SetScript("OnUpdate", function() alloc(1) end)
UI.secure = sec
local tip = CreateFrame("Frame", "GameTooltip", UIParent)
tip:SetScript("OnUpdate", function() alloc(1) end)
UI.tip = tip
rawset(_G, "DufforthTweaksHelperWarriorMacro", { Update = function() alloc(1) end })
rawset(_G, "ORIG", { tick = tick._scripts.OnUpdate, ev = ev._scripts.OnEvent, child = child._scripts.OnUpdate, sec = sec._scripts.OnUpdate,
  tip = tip._scripts.OnUpdate, refresh = UI.Refresh, macro = DufforthTweaksHelperWarriorMacro.Update, macrot = DufforthTweaksHelperWarriorMacro })
rawset(_G, "FRAMES_TICK", tick)
"""


class Profiler(unittest.TestCase):
    """The garbage counters: wrap the main addon's repeating entry points for 5 minutes, then put everything back."""

    def setup_game(self):
        game = Game(tweak=lambda g: g.lua.execute(FAKE_MAIN))
        game.login()
        game.tick(14)
        return game

    def run_full(self, game):
        for i in range(300):
            game.tick(1)
            if i == 100:
                game.ev("PLAYER_TARGET_CHANGED")

    def prof(self, game):
        import read_probe
        return read_probe.load_saved(game.logout())["prof"]

    def test_counts_inclusive_and_exclusive_and_attributes_events(self):
        game = self.setup_game()
        self.run_full(game)
        p = self.prof(game)
        e = p["ents"]
        refresh, inner = e["f:GuideUI.Refresh"], e["f:GuideUI.Inner"]
        self.assertGreater(refresh["n"], 100)
        self.assertAlmostEqual(refresh["i"], refresh["n"] * 140, delta=refresh["n"] * 0.2)
        self.assertAlmostEqual(refresh["x"], refresh["n"] * 100, delta=refresh["n"] * 0.2)
        self.assertEqual(inner["n"], refresh["n"])
        self.assertAlmostEqual(inner["x"], inner["n"] * 40, delta=inner["n"] * 0.2)
        ticker = e["u:GuideUI.ticker"]
        self.assertAlmostEqual(ticker["x"], ticker["n"] * 10, delta=ticker["n"] * 0.2)
        self.assertAlmostEqual(ticker["i"] - ticker["x"], refresh["i"], delta=refresh["n"] * 0.5)
        self.assertEqual(e["e:GuideUI.events.PLAYER_TARGET_CHANGED"]["n"], 1)
        self.assertTrue(any(k.startswith("u:GuideUI.ticker.") for k in e))  # an unnamed child frame

    def test_collections_are_counted_apart(self):
        game = self.setup_game()
        game.g.DufforthTweaksHelperGuideUI.Collect()
        game.tick(2)
        game.g.DufforthTweaksHelperGuideUI.Collect()
        p = self.prof(game)
        self.assertEqual(p["ents"]["f:GuideUI.Collect"]["g"], 2)
        self.assertEqual(p["ents"]["f:GuideUI.Collect"]["x"], 0)

    def test_stops_by_itself_and_puts_everything_back(self):
        game = self.setup_game()
        self.run_full(game)
        game.tick(5)
        p = self.prof(game)
        self.assertEqual(p["meta"]["reason"], "done")
        self.assertTrue(p["meta"]["unwrapped"])
        same = game.lua.eval("function() return FRAMES_TICK._scripts.OnUpdate == ORIG.tick and DufforthTweaksHelperGuideUI.Refresh == ORIG.refresh end")
        self.assertTrue(same())
        self.assertGreater(p["ents"]["f:GuideUI.Refresh"]["n"], 100)

    def test_never_wraps_protected_blizzard_or_macro_code(self):
        game = self.setup_game()
        self.run_full(game)
        p = self.prof(game)
        self.assertEqual(p["meta"].get("install_err"), None)
        keys = " ".join(p["ents"].keys())
        self.assertNotIn("secure", keys)
        self.assertNotIn("tip", keys)
        self.assertNotIn("Macro", keys)
        same = game.lua.eval("function() return ORIG.sec == DufforthTweaksHelperGuideUI.secure._scripts.OnUpdate and ORIG.tip == DufforthTweaksHelperGuideUI.tip._scripts.OnUpdate "
                             "and ORIG.macrot.Update == ORIG.macro end")
        self.assertTrue(same())
        self.assertGreaterEqual(p["meta"]["skipped"], 2)

    def test_memory_timeline_without_forcing_a_collection(self):
        game = self.setup_game()
        self.run_full(game)
        p = self.prof(game)
        ts = [s["t"] for s in sorted(p["mem"].values(), key=lambda s: s["t"])]
        self.assertEqual(ts[0], 0)
        self.assertGreaterEqual(len(ts), 10)
        self.assertLessEqual(ts[-1], 305)
        self.assertEqual(sum(1 for c in game.g.GC.values()), 1)  # only the login reading, before the counters start
        first = [s for s in p["mem"].values() if s["t"] == 0][0]
        last = max(p["mem"].values(), key=lambda s: s["t"])
        self.assertGreater(last["a"], first["a"])

    def test_counters_explain_the_growth(self):
        game = self.setup_game()
        self.run_full(game)
        p = self.prof(game)
        last = max(p["mem"].values(), key=lambda s: s["t"])
        first = [s for s in p["mem"].values() if s["t"] == 0][0]
        own, gross = last["s"] - first["s"], last["gr"] - first["gr"]
        self.assertGreater(own / gross, 0.85)  # the secure, tooltip and macro frames allocate too and are not wrapped
        self.assertLessEqual(own / gross, 1.05)

    def test_errors_pass_through_and_nesting_recovers(self):
        game = self.setup_game()
        ok, _ = game.lua.eval("function() return pcall(DufforthTweaksHelperGuideUI.Boom) end")()
        self.assertFalse(ok)
        game.tick(2)
        game.g.DufforthTweaksHelperGuideUI.Refresh()
        game.g.DufforthTweaksHelperGuideUI.Refresh()
        e = self.prof(game)["ents"]
        self.assertAlmostEqual(e["f:GuideUI.Refresh"]["x"] / e["f:GuideUI.Refresh"]["n"], 100, delta=1)

    def test_return_values_are_untouched(self):
        game = self.setup_game()
        r = game.lua.eval("function() return select('#', DufforthTweaksHelperGuideUI.Refresh(1, 2)), (select(3, DufforthTweaksHelperGuideUI.Refresh(1, 2))) end")()
        self.assertEqual(tuple(r), (3, "tail"))

    def test_probe_cost_is_recorded_and_low(self):
        game = self.setup_game()
        self.run_full(game)
        m = self.prof(game)["meta"]
        self.assertLess(m["us_per_call"], 50)
        self.assertEqual(m["calls"] > 0, True)
        self.assertIn("overhead_ms", m)
        self.assertEqual(game.violations(), [])
        self.assertEqual(game.forbidden(), [])
        self.assertEqual(game.new_globals(), [])

    def test_starts_only_out_of_combat_and_unwraps_after_combat(self):
        game = Game(tweak=lambda g: g.lua.execute(FAKE_MAIN))
        game.login()
        game.tick(3)
        game.g.EnterCombat()
        game.tick(20)
        self.assertFalse(game.lua.eval("function(P) return P.prof.started == true end")(game.P))
        game.g.LeaveCombat()
        game.tick(20)
        self.assertTrue(game.lua.eval("function(P) return P.prof.started == true end")(game.P))
        game.g.EnterCombat()
        game.tick(320)
        wrapped = game.lua.eval("function() return FRAMES_TICK._scripts.OnUpdate ~= ORIG.tick end")
        self.assertTrue(wrapped())  # not touched in combat
        game.g.LeaveCombat()
        game.tick(5)
        self.assertFalse(wrapped())

    def test_big_entries_are_never_lost_and_the_rest_is_summed(self):
        game = Game(tweak=lambda g: g.lua.execute(FAKE_MAIN + """
local MOD = {}
rawset(_G, "DufforthTweaksHelperMany", MOD)
for i = 1, 300 do
  MOD["F" .. i] = function() W.mem.lua = W.mem.lua + (i == 250 and 900 or 1); W.mem.ours = W.mem.ours + 1 end
end
UI.Big = function() W.mem.lua = W.mem.lua + 5000 end
local calls = CreateFrame("Frame", nil, UIParent)
UI.calls = calls
calls:SetScript("OnUpdate", function() for i = 1, 300 do MOD["F" .. i]() end; if n % 40 == 0 then UI.Big() end end)
"""))
        game.login()
        game.tick(14)
        self.run_full(game)
        p = self.prof(game)
        e = p["ents"]
        self.assertEqual(p["meta"]["entries"] > 250, True)
        self.assertIn("f:Many.F250", e)  # the biggest by own KB survives although 300 entries were counted
        self.assertIn("f:GuideUI.Big", e)  # the biggest single call
        self.assertLess(len(e), 110)
        self.assertGreater(e["other"]["cnt"], 100)
        self.assertGreater(e["other"]["x"], 0)
        total = sum(v["x"] for v in e.values())
        self.assertAlmostEqual(total, game.lua.eval("function(P) local s = 0 for _, x in pairs(P.prof.ents) do s = s + x.x end return s end")(game.P), delta=len(e))

    def test_callers_of_the_top_entries_are_recorded(self):
        game = self.setup_game()
        self.run_full(game)
        e = self.prof(game)["ents"]
        self.assertIn("u:GuideUI.ticker", e["f:GuideUI.Refresh"]["cl"])
        self.assertEqual(e["f:GuideUI.Refresh"]["mc"], "u:GuideUI.ticker")
        self.assertIn("f:GuideUI.Refresh", e["f:GuideUI.Inner"]["cl"])

    def test_window_open_and_closed_are_reported_separately(self):
        game = self.setup_game()
        game.lua.execute("DufforthTweaksHelperGuideUI.ticker._w = 300")  # a window wider than 50 that is visible
        for i in range(150):
            game.tick(1)
        game.lua.execute("DufforthTweaksHelperGuideUI.ticker._shown = false")
        for i in range(160):
            game.tick(1)
        import read_probe
        db = read_probe.load_saved(game.logout())
        opens = [s["o"] for s in sorted(db["prof"]["mem"].values(), key=lambda s: s["t"])]
        self.assertGreater(opens[2], 0)
        self.assertEqual(opens[-1], 0)
        text = read_probe.report(db)
        self.assertIn("window open", text)
        self.assertIn("window closed", text)

    def test_main_addon_absent_is_not_an_error(self):
        game = Game(tweak=lambda g: g.lua.execute("DufforthTweaksHelper = nil; DufforthTweaksHelperDB = nil"))
        game.login()
        game.tick(330)
        import read_probe
        db = read_probe.load_saved(game.logout())
        self.assertEqual(db.get("err", {}), {})
        self.assertIn("Garbage counters", read_probe.report(db))

    def test_reader_prints_ranked_table_and_unexplained_share(self):
        game = self.setup_game()
        self.run_full(game)
        import read_probe
        text = read_probe.report(read_probe.load_saved(game.logout()))
        self.assertIn("Garbage counters", text)
        self.assertRegex(text, r"(?m)^\s+1\s+[\d.]+\s+[\d.]+\s+\d+\s.*u:GuideUI.ticker")
        self.assertIn("f:GuideUI.Refresh", text)
        self.assertIn("unexplained", text)
        self.assertIn("C_Timer", text)


class OurAddonAbsent(unittest.TestCase):
    def test_no_dufforth_globals_records_not_found(self):
        import read_probe
        game = Game(tweak=lambda g: g.lua.execute("DufforthTweaksHelperDB = nil; DufforthTweaksHelper = nil; GetAddOnMemoryUsage = nil"))
        db = read_probe.load_saved(full_session(game))
        self.assertEqual(game.violations(), [])
        self.assertFalse(db["census"]["tables"]["found"])
        self.assertIn("not found", read_probe.report(db))


class MissingFunctions(unittest.TestCase):
    def test_nothing_crashes_when_apis_are_missing(self):
        gone = ["C_Secrets", "C_RestrictedActions", "GetAddOnMemoryUsage", "UpdateAddOnMemoryUsage", "UnitHealth", "issecretvalue",
                "EnumerateFrames", "C_AddOns", "C_Spell", "C_DamageMeter", "GetActionInfo", "InCombatLockdown", "IsInInstance"]
        game = Game(remove=gone)
        text = full_session(game)
        import read_probe
        db = read_probe.load_saved(text)
        self.assertEqual(game.violations(), [])
        self.assertEqual(game.forbidden(), [])
        self.assertIn("Q9|-|ooc|none", db["q"])
        self.assertTrue(db["api"]["result"]["done"])
        self.assertIn("C_Secrets.HasSecretRestrictions", list(db["api"]["result"]["missing"].values()))
        self.assertLess(len(text.encode()), CAP)
        self.assertTrue(read_probe.report(db))


class FightStartsMidCheck(unittest.TestCase):
    def test_baseline_check_interrupted_by_combat(self):
        game = Game()
        game.login()
        game.tick(3)

        def start_fight():
            game.g.W.combat = True
            game.ev("PLAYER_REGEN_DISABLED")
        game.g.W.mid = start_fight
        game.tick(10)
        self.assertTrue(game.g.W.combat)
        game.tick(4)
        game.g.LeaveCombat()
        game.tick(40)
        text = game.logout()
        import read_probe
        db = read_probe.load_saved(text)
        self.assertGreaterEqual(db.get("raced", 0), 1)
        self.assertEqual(game.violations(), [])
        self.assertEqual(game.forbidden(), [])
        self.assertTrue(all(c is False for c in game.g.GC.values()))
        self.assertTrue(db["steps"].get("login"))

    def test_fight_starts_while_measuring_memory(self):
        game = Game()
        game.login()
        game.g.W.on_update_mem = lambda: None
        calls = {"n": 0}

        def second_read_starts_fight():
            game.g.W.combat = True
            game.ev("PLAYER_REGEN_DISABLED")
        game.g.W.on_update_mem = second_read_starts_fight
        game.tick(8)
        self.assertEqual([c for c in game.g.GC.values() if c], [])
        db = __import__("read_probe").load_saved(game.logout())
        login = [m for m in db["mem"].values() if m["k"] == "login"]
        self.assertEqual(login[0]["gc"], "skipped-combat")


class Caps(unittest.TestCase):
    def test_many_fights_and_events_stay_under_the_cap(self):
        game = Game()
        game.login()
        game.tick(30)
        for i in range(12):
            game.fight(seconds=8)
            for _ in range(300):
                game.ev("ADDON_RESTRICTION_STATE_CHANGED", 1, 2)
        text = game.logout()
        self.assertLess(len(text.encode()), CAP)
        self.assertEqual(game.violations(), [])

    def test_tiny_cap_is_respected(self):
        game = Game(tweak=lambda g: setattr(g.P, "CAP", 5000))
        game.login()
        game.tick(30)
        game.fight()
        text = game.logout()
        self.assertLess(len(text.encode()), 5000 * 1.3)
        import read_probe
        self.assertTrue(read_probe.load_saved(text).get("capHit", 0) > 0 or read_probe.load_saved(text).get("trunc"))

    def test_secret_in_data_is_removed_before_saving(self):
        game = Game()
        game.login()
        game.lua.execute("P_ = nil")
        game.lua.eval("function(P) P.db.q['bad'] = { v = mksecret('number'), s = 'ok' } end")(game.P)
        text = game.logout()
        self.assertEqual(text.count('["v"]'), 1)  # only the data version; the secret under "bad" is gone
        self.assertIn('["s"] = "ok"', text)


class Privacy(unittest.TestCase):
    def test_error_text_with_a_name_is_cleaned(self):
        game = Game(tweak=lambda g: setattr(g.g.W, "name_error", "Thrall-Realm Player-1234-ABC"))
        text = full_session(game)
        self.assertNotIn("Thrall", text)
        self.assertNotIn("Player-1234", text)
        self.assertIn("err:", text)


class SourceRules(unittest.TestCase):
    def source(self, name):
        text = (PROBE / name).read_text(encoding="utf-8")
        return "\n".join(re.sub(r"--.*$", "", l) for l in text.splitlines())

    def test_no_forbidden_word_in_code(self):
        for name in FILES:
            if name == "ProbeNames.lua":
                continue
            code = self.source(name)
            for word in FORBIDDEN_WORDS:
                self.assertNotIn(word, code, f"{word} in {name}")

    def test_probe_is_separate_from_the_addon(self):
        for p in (ROOT / "addon" / "DufforthTweaksHelper").rglob("*.lua"):
            self.assertNotIn("ForeverProbe", p.read_text(encoding="utf-8", errors="replace"), p.name)
        for tool in ("build_addon_zip.py", "install_addon.py"):
            self.assertNotIn("addon-dev", (ROOT / "tools" / tool).read_text(encoding="utf-8"))
        self.assertNotIn("ForeverProbe", (ROOT / "tools" / "build_addon_zip.py").read_text(encoding="utf-8"))

    def test_files_stay_small(self):
        for name in FILES:
            if name != "ProbeNames.lua":
                self.assertLess(len((PROBE / name).read_text(encoding="utf-8").splitlines()), 600, name)

    def test_names_exist_in_the_catalog(self):
        try:
            from apidb import paths, query
            con = query.connect(paths.db_path(None))
        except Exception:
            self.skipTest("catalog not built")
        code = "\n".join(self.source(n) for n in FILES if n != "ProbeNames.lua")
        paths_used = set(re.findall(r'P\.try[E]?\(o, "[\w]+", "([\w.]+)"', code))
        paths_used |= set(re.findall(r'P\.get\("([\w.]+)"\)', code))
        paths_used |= set(re.findall(r'\bcall\("([\w.]+)"', code))
        paths_used |= {"UpdateAddOnMemoryUsage", "GetAddOnMemoryUsage", "UpdateAddOnCPUUsage", "GetAddOnCPUUsage", "collectgarbage",
                       "EnumerateFrames", "GetBuildInfo", "InCombatLockdown", "IsInInstance", "issecretvalue", "GetActionInfo"}
        missing = []
        paths_used -= {"C_CombatLog.GetCurrentEventInfo"}  # read on purpose: the catalog says it is absent
        for full in sorted(paths_used):
            ns, _, name = full.rpartition(".")
            if full.startswith("Enum."):
                continue
            row = con.execute("SELECT 1 FROM entries WHERE kind IN ('function','ui_function') AND name=? AND namespace=?", (name, ns)).fetchone()
            if not row:
                missing.append(full)
        events = set(re.findall(r'"([A-Z][A-Z_]{5,})"', code))
        for e in sorted(events):
            if not con.execute("SELECT 1 FROM entries WHERE kind='event' AND name=?", (e,)).fetchone() and e.startswith(("PLAYER_", "ADDON_", "UNIT_", "CHAT_", "ENCOUNTER_", "COMBAT_")):
                missing.append("event " + e)
        methods = set(re.findall(r":([A-Z]\w+)\(", code)) | set(re.findall(r'P\.tryM\([^,]+,[^,]+,[^,]+, "(\w+)"', code))
        methods -= {"GetRGBA"}  # ColorMixin (a Lua mixin in the catalog, its methods are not listed); the game's answer is recorded
        for m in sorted(methods):
            if not con.execute("SELECT 1 FROM entries WHERE kind='method' AND name=?", (m,)).fetchone():
                missing.append("method " + m)
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
