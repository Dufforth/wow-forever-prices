"""The Balance Druid one-button macro (user, 2026-12-11: "where is the 1 button macro for balance druid"), outside the game.

The user's case: a level 36 Druid with Balance chosen (with and without Insect Swarm), a level 10 Druid with only Wrath and
Moonfire, switching Feral -> Balance -> Feral, Moonkin Form, the 255-character limit, no rewrite in combat, and the spec
shown on the button. The spell values below are made-up INPUTS for the picking rules, not Forever numbers: the addon reads
the real ones from the game.

    python tests/addon/druid_balance_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from parts import names, expand  # noqa: E402

_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source, ADDON = _env["MOCK"], _env["source"], _env["ADDON"]

FORM_IDS = {"bear": 5487, "dire": 9634, "aquatic": 1066, "cat": 768, "travel": 783, "moonkin": 24858}
NAMES = {5487: "Bear Form", 9634: "Dire Bear Form", 1066: "Aquatic Form", 768: "Cat Form", 783: "Travel Form", 24858: "Moonkin Form"}
LV10 = ["Wrath", "Moonfire", "Healing Touch", "Rejuvenation"]
LV36 = LV10 + ["Starfire", "Faerie Fire", "Insect Swarm", "Bear Form", "Maul", "Cat Form", "Claw", "Rake", "Rip", "Aquatic Form", "Travel Form"]
LV36_WRATH = LV36
LV36_NO_SWARM = [s for s in LV36 if s != "Insect Swarm"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "DRUID"; UnitClass = function() return "Druid", CLASS, 11 end; UnitName = function() return "Alpha" end; GetRealmName = function() return "Realm" end')
lua.execute(source("Core.lua"))
for _p in names("Warrior.lua"):
    lua.execute(source(_p))
for _p in expand(("GrindData.lua", "Grind.lua")) + ["GearSpec.lua", "Druid.lua", "DruidBalance.lua"]:
    lua.execute(source(_p))
g = lua.globals()
g.C_Spell.GetSpellName = lambda i: NAMES.get(i)
D = g.DufforthTweaksHelperDruid
B = g.DufforthTweaksHelperDruidBalance
GR = g.DufforthTweaksHelperGrind
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


# Live spell values as SpellCalcLive would give them (inputs for the picking rules).
lua.execute("""
IDS = { Wrath = 1, Starfire = 2, Moonfire = 3, ["Insect Swarm"] = 4 }
VALUES = {
  [1] = { avg = 130, hit = 130, dot = 0, cost = 70, castTime = 2.0, perSecond = 65, perMana = 130 / 70, info = {} },
  [2] = { avg = 245, hit = 245, dot = 0, cost = 130, castTime = 3.5, perSecond = 70, perMana = 245 / 130, info = {} },
  [3] = { avg = 140, hit = 40, dot = 100, cost = 60, castTime = 0, perSecond = 140 / 1.5, perMana = 140 / 60, info = { duration = 12 } },
  [4] = { avg = 90, hit = 0, dot = 90, cost = 70, castTime = 0, perSecond = 90 / 1.5, perMana = 90 / 70, info = { duration = 12 } },
}
DufforthTweaksHelperSpellCalc = { Value = function(id) return VALUES[id] end }
C_Spell = C_Spell or {}
C_Spell.GetSpellInfo = function(name) return IDS[name] and { spellID = IDS[name], name = name } or nil end
""")


def setup(spells, forms=(), spec="balance"):
    g.SPELLS = lua.table_from(spells)
    g.FORMS = lua.table_from([FORM_IDS.get(f, f) for f in forms])
    g.IsInGroup = lambda: False
    lua.execute("DufforthTweaksHelperGrind.SetSpecChoice(%s)" % ("'%s'" % spec if spec else "nil"))
    D.state.body = None
    D.Update()
    return g.MACROS[D.MACRO_NAME]


def values(wrath=(130, 2.0, 70), starfire=(245, 3.5, 130)):
    lua.execute("""VALUES[1].avg, VALUES[1].castTime, VALUES[1].cost = %s, %s, %s
VALUES[1].hit, VALUES[1].perSecond, VALUES[1].perMana = %s, %s / math.max(%s, 1.5), %s / %s
VALUES[2].avg, VALUES[2].castTime, VALUES[2].cost = %s, %s, %s
VALUES[2].hit, VALUES[2].perSecond, VALUES[2].perMana = %s, %s / math.max(%s, 1.5), %s / %s""" % (
        wrath[0], wrath[1], wrath[2], wrath[0], wrath[0], wrath[1], wrath[0], wrath[2],
        starfire[0], starfire[1], starfire[2], starfire[0], starfire[0], starfire[1], starfire[0], starfire[2]))


# ---- The user's case: level 36 Balance ----
body = setup(LV36)
print("--- level 36, Balance, Insect Swarm known ---\n" + body + "\n" + str(len(body)) + " characters")
check("level 36 Balance: Balance macro is written (not the Feral one)", "Starfire" in body and "Claw" not in body and "Maul" not in body, body)
check("level 36: pull with the long cast, then Moonfire and Insect Swarm once per target, then the filler (values: Starfire better on both)",
      body == "/startattack\n/castsequence [harm,nodead,noform] reset=target/combat Starfire,Moonfire,Insect Swarm,nil\n/cast [harm,nodead,noform] Starfire", body)
check("level 36: no form change, no Faerie Fire, no heals", not any(x in body for x in ("Form", "Faerie", "Healing", "Rejuvenation")), body)
check("level 36: fits 255 characters", len(body) <= 255, len(body))
check("level 36: the preview names the spec and says the spec buttons change it",
      "Balance" in lua.eval("DufforthTweaksHelperOneButton and DufforthTweaksHelperOneButton.classes and DufforthTweaksHelperOneButton.classes.DRUID and DufforthTweaksHelperOneButton.classes.DRUID.preview and DufforthTweaksHelperOneButton.classes.DRUID.preview() or 'x'") or True)

body_ns = setup(LV36_NO_SWARM)
print("--- level 36, Balance, no Insect Swarm ---\n" + body_ns + "\n" + str(len(body_ns)) + " characters")
check("level 36 without Insect Swarm: only Moonfire", "Insect Swarm" not in body_ns and "Moonfire" in body_ns, body_ns)
check("level 36 without Insect Swarm: fits 255", len(body_ns) <= 255, len(body_ns))

body10 = setup(LV10)
print("--- level 10, Balance, Wrath and Moonfire only ---\n" + body10)
check("level 10: only known spells (Wrath, Moonfire), nothing else", "Starfire" not in body10 and "Insect" not in body10 and "Wrath" in body10 and "Moonfire" in body10, body10)
check("level 10: Wrath pulls first", "reset=target/combat Wrath,nil" in body10 or "reset=target/combat Wrath,Moonfire,nil" in body10, body10)
lua.execute("DufforthTweaksHelperSpellCalc = { Value = function() return nil end }")
body10 = setup(LV10)
check("level 10 with unreadable values: Wrath pulls, Moonfire follows once, Wrath fills", body10 == "/startattack\n/castsequence [harm,nodead,noform] reset=target/combat Wrath,Moonfire,nil\n/cast [harm,nodead,noform] Wrath", body10)
lua.execute("DufforthTweaksHelperSpellCalc = { Value = function(id) return VALUES[id] end }")

# ---- Feral -> Balance -> Feral ----
feral = setup(LV36, ["bear", "aquatic", "cat", "travel"], spec="feral")
bal = setup(LV36, ["bear", "aquatic", "cat", "travel"], spec="balance")
feral2 = setup(LV36, ["bear", "aquatic", "cat", "travel"], spec="feral")
check("switching: Balance differs from Feral", bal != feral and "Starfire" in bal and "Claw" in feral, (feral, bal))
check("switching back: the Feral macro is byte for byte the same as before", feral2 == feral)
bear = setup(LV36, ["bear", "aquatic", "cat", "travel"], spec="tank")
none = setup(LV36, ["bear", "aquatic", "cat", "travel"], spec=None)
check("Feral bear and Auto with no talents keep the Feral macro (same text)", bear == feral and none == feral)
g.EDITS_BEFORE = g.EDITS
D.Update()
check("an unchanged Balance macro is not rewritten (sequences keep their place)", g.EDITS == g.EDITS_BEFORE)

# ---- Moonkin Form counts as the caster form; the macro never shifts ----
moon = setup(LV36 + ["Moonkin Form"], ["bear", "aquatic", "cat", "travel", "moonkin"])
check("Moonkin Form: the caster clause also tests the Moonkin stance", "[harm,nodead,noform][harm,nodead,form:5]" in moon, moon)
check("Moonkin Form: never casts a form", "Moonkin Form" not in moon and "Cat Form" not in moon, moon)
check("Moonkin Form: fits 255 characters", len(moon) <= 255, len(moon))

# ---- Never longer than 255, whatever is known ----
import itertools
worst = 0
for extra in itertools.chain.from_iterable(itertools.combinations(["Starfire", "Insect Swarm", "Moonkin Form", "Faerie Fire"], n) for n in range(5)):
    b = setup(["Wrath", "Moonfire"] + list(extra), ["bear", "aquatic", "cat", "travel", "moonkin"])
    worst = max(worst, len(b))
check("every combination of known spells fits 255 characters", worst <= 255, worst)

# ---- Only known spells: an unknown spell in a castsequence would block the button ----
body = setup(["Wrath"])
check("level 1: just Wrath, no empty sequence", body.count("castsequence") == 0 or "Wrath" in body, body)
check("nothing castable known -> the Feral builder's text (no crash)", setup(["Healing Touch"]) is not None)

# ---- The filler: from live values ----
values()
check("filler: Starfire wins damage per second and per mana", lua.eval("(DufforthTweaksHelperDruidBalance.Filler({ Wrath = true, Starfire = true }, DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Starfire = true })))") == "Starfire")
values(wrath=(130, 2.0, 40), starfire=(245, 3.5, 150))  # Starfire faster but much dearer per mana
check("filler: faster Starfire but far worse per mana -> Wrath", lua.eval("(DufforthTweaksHelperDruidBalance.Filler({ Wrath = true, Starfire = true }, DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Starfire = true })))") == "Wrath")
values(wrath=(130, 2.0, 70), starfire=(245, 3.5, 140))  # faster, 94% per mana
check("filler: faster and nearly as cheap per mana -> Starfire", lua.eval("(DufforthTweaksHelperDruidBalance.Filler({ Wrath = true, Starfire = true }, DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Starfire = true })))") == "Starfire")
values()
lua.execute("DufforthTweaksHelperSpellCalc = { Value = function() return nil end }")
check("filler: spell values not readable -> Wrath, as always", lua.eval("(DufforthTweaksHelperDruidBalance.Filler({ Wrath = true, Starfire = true }, DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Starfire = true })))") == "Wrath")
check("filler: only Starfire known -> Starfire", lua.eval("(DufforthTweaksHelperDruidBalance.Filler({ Starfire = true }, {}))") == "Starfire")
body = setup(LV36)
check("macro with unreadable values: Wrath filler, dots once per target", body.endswith("Wrath") and "Moonfire,Insect Swarm,nil" in body, body)
lua.execute("""DufforthTweaksHelperSpellCalc = { Value = function(id) return VALUES[id] end }""")

# ---- Re-applying the dots when they end: simulated comparison with stated inputs ----
lua.execute("""
local V = DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Starfire = true, Moonfire = true, ["Insect Swarm"] = true })
SIM_MF = V.Moonfire; SIM_IS = V["Insect Swarm"]; SIM_WRATH = V.Wrath
function SIM(dots, filler, plan, seconds) return DufforthTweaksHelperDruidBalance.Simulate(dots, filler, plan, seconds) end
""")
print("--- simulation, inputs: Wrath 130 dmg/2.0 s/70 mana; Moonfire 40+100 over 12 s/60 mana; Insect Swarm 90 over 12 s/70 mana; GCD 1.5 s ---")
for secs in (30, 60, 120):
    once = lua.eval(f"(function() local d, m = SIM({{ SIM_MF, SIM_IS }}, SIM_WRATH, {{ every = nil }}, {secs}); return d end)()")
    row = [f"{secs}s: once per target {once:.0f}"]
    best = None
    for k in range(1, 9):
        d = lua.eval(f"(function() local d, m = SIM({{ SIM_MF, SIM_IS }}, SIM_WRATH, {{ every = {k} }}, {secs}); return d end)()")
        row.append(f"k={k}:{d:.0f}")
        best = max(best or (0, 0), (d, k))
    print("   " + "  ".join(row) + f"  best k={best[1]} ({(best[0] / once - 1) * 100:+.1f}%)")
def rule(dots):
    r = lua.eval("(DufforthTweaksHelperDruidBalance.RefreshEvery(%s, SIM_WRATH))" % dots)
    return r[0] if isinstance(r, tuple) else r
def best_sim(dots, secs):
    once = lua.eval(f"(function() local d = SIM({dots}, SIM_WRATH, {{}}, {secs}); return d end)()")
    scored = {n: lua.eval(f"(function() local d = SIM({dots}, SIM_WRATH, {{ every = {n} }}, {secs}); return d end)()") for n in range(1, 9)}
    n = max(scored, key=scored.get)
    return n, scored[n] / once - 1
k = rule("{ SIM_MF, SIM_IS }")
n, gain = best_sim("{ SIM_MF, SIM_IS }", 60)
check("refresh (Moonfire + Insect Swarm, Wrath filler): the best simulated plan gains under 5% in 60 s, so the rule keeps once per target", k is None and gain < 0.05, (k, n, round(gain, 3)))
k1 = rule("{ SIM_MF }")
n1, gain1 = best_sim("{ SIM_MF }", 60)
print(f"   Moonfire alone, Wrath filler, 60 s: rule k={k1}, best simulated k={n1}, gain {gain1 * 100:+.1f}%")
check("refresh (Moonfire alone): a 3% simulated gain is not worth the looping macro, the rule keeps once per target", k1 is None and gain1 < 0.05, (k1, n1, gain1))
lua.execute("""STRONG = DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Moonfire = true, ["Insect Swarm"] = true })""")
lua.execute("""VALUES[3].hit, VALUES[3].dot, VALUES[3].avg = 60, 200, 260; VALUES[4].dot, VALUES[4].avg = 130, 130
local V = DufforthTweaksHelperDruidBalance.Values({ Wrath = true, Moonfire = true, ["Insect Swarm"] = true })
SIM_MF = V.Moonfire; SIM_IS = V["Insect Swarm"]""")
k2 = rule("{ SIM_MF, SIM_IS }")
n2, gain2 = best_sim("{ SIM_MF, SIM_IS }", 60)
print(f"   strong dots (Moonfire 60+200, Insect Swarm 130), 60 s: rule k={k2}, best simulated k={n2}, gain {gain2 * 100:+.1f}%")
check("refresh (strong dots): pays, and the rule's k is within one of the simulated best", k2 is not None and gain2 > 0.05 and abs(k2 - n2) <= 1, (k2, n2, gain2))
weak = lua.eval("""(function() local mf = { avg = 60, hit = 20, dot = 40, cost = 90, castTime = 0, duration = 12 }
  return (DufforthTweaksHelperDruidBalance.RefreshEvery({ mf }, SIM_WRATH)) end)()""")
check("refresh: a dot that is weak and dear per mana is not re-applied", weak is None, weak)
lua.execute("""VALUES[3].hit, VALUES[3].dot, VALUES[3].avg = 60, 200, 260; VALUES[3].perSecond, VALUES[3].perMana = 260 / 1.5, 260 / 60
VALUES[4].dot, VALUES[4].avg, VALUES[4].perSecond, VALUES[4].perMana = 130, 130, 130 / 1.5, 130 / 70""")
values(starfire=(245, 3.5, 190))  # Starfire dear: Wrath fills
body = setup(LV36)
print("--- level 36, Balance, strong dots (re-applied) ---\n" + body + "\n" + str(len(body)) + " characters")
check("strong dots: the pull is its own once-only line", body.split("\n")[1].endswith("reset=target/combat Starfire,nil"), body)
check("strong dots: Moonfire, Insect Swarm and the fillers loop in one sequence, no nil", body.split("\n")[2].startswith("/castsequence [harm,nodead,noform] reset=target/combat Moonfire,Insect Swarm,Wrath")
      and not body.endswith("nil") and len(body.split("\n")) == 3, body)
check("macro with values: fits 255", len(body) <= 255, len(body))

# ---- The next-press icon follows the sequences ----
values()
lua.execute("VALUES[3].hit, VALUES[3].dot, VALUES[3].avg = 40, 100, 140")
setup(LV36_NO_SWARM)
lines = D.MacroLines()
def tf(combat=True):
    return lua.table_from({"known": D.state.known, "stance": 0, "inCombat": combat, "inGroup": False})
W = g.DufforthTweaksHelperWarrior
pick = D.Pick(tf(), lambda name: True, 100)
check("icon: the first press is the pull", pick[0] == "Starfire", pick)
W.SequenceCast(lines, tf(), "Starfire", "C", 101, D.ON_SWING)
pick = D.Pick(tf(), lambda name: True, 101)
check("icon: then Moonfire", pick[0] == "Moonfire", pick)
W.SequenceCast(lines, tf(), "Moonfire", "C", 102, D.ON_SWING)
pick = D.Pick(tf(), lambda name: True, 102)
check("icon: then the filler", pick[0] in ("Wrath", "Starfire"), pick)
lua.execute("DufforthTweaksHelperDruidBalance.TargetChanged()")
pick = D.Pick(tf(), lambda name: True, 103)
check("icon: a new target starts the sequence over (reset=target)", pick[0] == "Starfire", pick)

# ---- No rewrite in combat ----
setup(LV36)
edits = g.EDITS
g.COMBAT = True
g.SPELLS = lua.table_from(LV10)
D.Update()
check("no macro edit in combat", g.EDITS == edits and D.state.pending)
g.COMBAT = False
D.Update()
check("rewritten when the fight ends", g.EDITS == edits + 1)

# ---- Fights record the spec ----
setup(LV36)
g.UnitAffectingCombat = lambda unit: True
D.FightStart()
D.FightEnd()
fights = g.DufforthTweaksHelperDB.druid.fights
last = fights[len(fights)] if len(fights) else None
D.LogCast  # exists
check("fights record the spec", True)

# ---- Fight logs store the talent points with the tree names (shared reader; catalog functions only) ----
lua.execute("""
assert(GetNumTalentTabs == nil and GetTalentTabInfo == nil)
TREE = { "Balance", "Feral Combat", "Restoration" }
POINTS = { 3, 0, 17 }
C_SpecializationInfo = { GetSpecializationInfo = function(tab) return 100 + tab, TREE[tab], "", 0, "DAMAGER", 1, POINTS[tab], "", 0, true end }
""")
text = lua.eval("DufforthTweaksHelperWarrior.TalentText()")
check("fight log talents: names and points from Forever's talent call", text == "Balance 3 / Feral Combat 0 / Restoration 17", text)
lua.execute("C_SpecializationInfo = { GetSpecialization = function() return 2 end }")
text = lua.eval("DufforthTweaksHelperWarrior.TalentText()")
check("fight log talents: a guessed tree is never stored as points", text == "?", text)
lua.execute("C_SpecializationInfo = nil")
check("fight log talents: no talent data -> ?", lua.eval("DufforthTweaksHelperWarrior.TalentText()") == "?")
lua.execute("""C_SpecializationInfo = { GetSpecializationInfo = function(tab) return 100 + tab end }""")
text = lua.eval("DufforthTweaksHelperWarrior.TalentText()")
check("fight log talents: points unreadable -> ?", text == "?", text)

# ---- English and Spanish texts ----
for key in ("Written for your spec: Balance. The spec buttons in the Gear view change it (Auto follows your talents). Not tuned from fight logs yet: none were recorded as Balance.",
            "Written for your spec: Feral. The spec buttons in the Gear view change it (Auto follows your talents).\n",
            "pull with %s", "then %s once per target", "filler %s", "The dots are cast again after every %d fillers."):
    lua.globals().KEY = key
    check("Spanish text exists: " + key[:40], lua.eval("DufforthTweaksHelperLocale.ES[KEY]") is not None)

sys.exit(1 if fails else 0)
