"""Runs the Shaman helper outside the game: the macro text at each level (255 characters, no totems or
Ancestral Spirit in the spam button, Earth Shock on Shift), no edits in combat, the icon, the fight log
(shield and Flame Shock uptime, mana), the analyzer, and a played fight under the proven macro rules
(first matching global-cooldown spell only, a castsequence step moves only when its spell is cast):
Lightning Shield before the pull, Flame Shock once a fight, then Lightning Bolt with no gaps.

    python tests/addon/shaman_sim.py
"""
import os
from parts import names, expand
import re
import subprocess
import sys
import tempfile

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

LV1 = ["Lightning Bolt", "Healing Wave", "Rockbiter Weapon"]
LV4 = LV1 + ["Earth Shock"]
LV8 = LV4 + ["Lightning Shield"]
LV10 = LV8 + ["Flame Shock", "Searing Totem", "Stoneskin Totem"]
LV20 = LV10 + ["Lesser Healing Wave", "Ancestral Spirit", "Stoneclaw Totem"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "SHAMAN"; UnitClass = function() return "Shaman", CLASS end')
for name in expand(("Core.lua", "Warrior.lua", "Shaman.lua")):
    lua.execute(source(name))
g = lua.globals()
S = g.DufforthTweaksHelperShaman
W = g.DufforthTweaksHelperWarrior
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


def setup(spells, shock=True):
    g.SPELLS = lua.table_from(spells)
    S.Options().shock = shock
    S.state.body = None
    S.Update()
    return g.MACROS[S.MACRO_NAME]


body = setup(LV1)
check("level 1: only Lightning Bolt and the heal key", body.endswith("/cast Lightning Bolt") and "Shield" not in body and "Flame" not in body
      and "[mod:ctrl,target=player]" in body, body)
body = setup(LV4)
check("every Shaman macro starts by targeting the nearest enemy when you have none", body.startswith("/targetenemy [noharm][dead]\n"), body[:40])
check("level 4: Earth Shock on Shift", "[mod:shift]Earth Shock" in body or "[mod:shift] Earth Shock" in body, body)
body = setup(LV8)
check("level 8: Lightning Shield once out of combat, Alt puts it back", "[nocombat,target=player] reset=300 Lightning Shield,nil" in body
      and "[mod:alt] Lightning Shield" in body, body)
body = setup(LV10)
check("level 10: Flame Shock once a fight, then Lightning Bolt", "/castsequence reset=combat Flame Shock,nil\n/cast Lightning Bolt" in body, body)
check("level 10: totems are not in the button (own keys)", "Totem" not in body, body)
body = setup(LV20)
check("level 20: Lesser Healing Wave replaces Healing Wave on Ctrl", "Lesser Healing Wave" in body and "[mod:ctrl,target=player] Healing Wave" not in body, body)
check("level 20: Ancestral Spirit and totems are not in the button", not any(x in body for x in ("Ancestral", "Totem", "Rockbiter")), body)
check("level 20: fits 255 characters", len(body) <= 255, len(body))
body = setup(LV20, shock=False)
check("Flame Shock off: only Lightning Bolt in the fight", "Flame Shock" not in body and body.endswith("/cast Lightning Bolt"), body)
body = setup([])
check("nothing known: a harmless line, under 255", len(body) <= 255, body)

setup(LV10)
edits = g.EDITS
g.COMBAT = True
g.SPELLS = lua.table_from(LV20)
S.Update()
check("no macro edit in combat", g.EDITS == edits and S.state.pending)
g.COMBAT = False
S.Update()
check("rewritten when the fight ends", g.EDITS == edits + 1)
edits = g.EDITS
S.Update()
check("unchanged macro is not rewritten", g.EDITS == edits)
g.CLASS = "WARRIOR"
check("other classes get no shaman macro", S.Update() is False and S.state.status == "Only for shamans.")
g.CLASS = "SHAMAN"

# ---- The icon follows the button ----
setup(LV10)


def facts(combat=True):
    return lua.table_from({"known": S.state.known, "stance": 0, "inCombat": combat, "inGroup": False})


pick = S.Pick(facts(False), lambda n: True, 0)
check("icon: out of combat the first pick is Lightning Shield", pick[0] == "Lightning Shield", pick)
pick = S.Pick(facts(), lambda n: True, 0)
check("icon: in a fight the first pick is Flame Shock", pick[0] == "Flame Shock", pick)
W.SequenceCast(S.MacroLines(), facts(), "Flame Shock", "C", 0, S.OFF_GCD)
pick = S.Pick(facts(), lambda n: True, 0)
check("icon: after Flame Shock it is Lightning Bolt", pick[0] == "Lightning Bolt", pick)
known = S.state.known
f = lua.table_from({"known": known, "stance": 0, "inCombat": True})
check("prompt: a heal under 35% (Ctrl)", S.OwnKeyPrompt(f, lambda n: True, False, 30, True)[0] == "Healing Wave")
check("prompt: Earth Shock when the enemy casts (Shift)", S.OwnKeyPrompt(f, lambda n: True, True, 90, True)[0] == "Earth Shock")
check("prompt: the shield when it fell off in a fight (Alt)", S.OwnKeyPrompt(f, lambda n: True, False, 90, False)[0] == "Lightning Shield")
check("prompt: nothing when all is well", S.OwnKeyPrompt(f, lambda n: True, False, 90, True) is None)

# ---- The fight log ----
lua.execute("""
SHIELD_ON, FLAME_ON, MANA, MAXMANA = true, false, 200, 400
UnitAura = function(unit, i, filter)
    if unit == "player" and SHIELD_ON and i == 1 then return "Lightning Shield" end
    if unit == "target" and FLAME_ON and i == 1 then return "Flame Shock" end
end
UnitPower = function() return MANA end
UnitPowerMax = function() return MAXMANA end
""")
setup(LV10)
S.Options().log = True
g.NOW = 1000
S.FightStart()
for step in range(50):
    g.NOW = g.NOW + 0.1
    g.FLAME_ON = step >= 25
    S.Sample(0.1)
g.MANA = 100
S.LogCast("Lightning Bolt")
g.SHIELD_ON = False
g.NOW = g.NOW + 4
S.LogError("Not enough mana")
S.FightEnd()
fights = S.Options().fights
check("fight log: one fight saved", len(fights) == 1, len(fights))
f1 = fights[1]
check("fight log: shield up the whole 5 s sampled, Flame Shock half of it", f1.shield_up == 100 and 45 <= f1.flame_up <= 55, (f1.shield_up, f1.flame_up))
check("fight log: mana start 50, end 25 percent", f1.mana_start == 50 and f1.mana_end == 25, (f1.mana_start, f1.mana_end))
check("fight log: cast line has shield, Flame Shock and mana", re.match(r"^\d+\.\d Lightning Bolt s:1 f:1 m:25 p:", str(f1.casts[1])) is not None, f1.casts[1])
check("fight log: error counted", f1.errors["Not enough mana"] == 1)

# ---- A played fight under the macro rules ----
GCD, COSTS, CAST = 1.5, {"Lightning Shield": 45, "Flame Shock": 55, "Lightning Bolt": 30}, {"Lightning Bolt": 2.5}


class Fight:
    def __init__(self, body, seconds, mana=400):
        self.lines = [l for l in body.split("\n") if l.startswith("/cast")]
        self.seconds, self.mana, self.t = seconds, mana, 0.0
        self.busy_until = 0.0
        self.sequences, self.casts, self.refused = {}, {}, {}
        self.in_combat = False
        self.cast_times = []

    def clause(self, text, mods=()):
        for c in text.split(";"):
            groups = re.findall(r"\[([^\]]*)\]", c)
            rest = re.sub(r"\[[^\]]*\]", "", c).strip()
            ok = True
            for gr in groups:
                for part in [p.strip() for p in gr.split(",") if p.strip()]:
                    if part == "nocombat" and self.in_combat: ok = False
                    elif part == "combat" and not self.in_combat: ok = False
                    elif part.startswith("mod:") and part[4:] not in mods: ok = False
            if ok:
                return rest
        return None

    def attempt(self, spell):
        if self.t < self.busy_until:
            return self.refuse("busy")
        cost = COSTS.get(spell, 0)
        if self.mana < cost:
            return self.refuse("mana")
        self.mana -= cost
        self.busy_until = self.t + max(GCD, CAST.get(spell, 0))
        self.casts[spell] = self.casts.get(spell, 0) + 1
        self.cast_times.append((round(self.t, 1), spell))
        if spell in ("Flame Shock", "Lightning Bolt"):
            self.in_combat = True
        return True

    def refuse(self, why):
        self.refused[why] = self.refused.get(why, 0) + 1
        return False

    def press(self, mods=()):
        for line in self.lines:
            kind, args = line.split(" ", 1)
            action = self.clause(args, mods)
            if action is None:
                continue
            if kind == "/castsequence":
                action = re.sub(r"^reset=\S+\s", "", action)
                steps = [x.strip() for x in action.split(",")]
                i = self.sequences.get(line, 0)
                if steps[i] == "nil":
                    continue
                if self.attempt(steps[i]):
                    self.sequences[line] = (i + 1) % len(steps)
                return
            self.attempt(action)
            return

    def run(self):
        while self.t < self.seconds:
            self.press()
            self.t = round(self.t + 0.4, 1)
        return self


body = setup(LV10)
f = Fight(body, 20).run()
check("fight: Lightning Shield once, before the pull", f.casts.get("Lightning Shield") == 1 and f.cast_times[0][1] == "Lightning Shield", f.cast_times[:3])
check("fight: Flame Shock once", f.casts.get("Flame Shock") == 1, f.casts)
bolts = [t for t, s in f.cast_times if s == "Lightning Bolt"]
gaps = [round(b - a, 1) for a, b in zip(bolts, bolts[1:])]
check("fight: Lightning Bolt every press it can, gaps at most 3 s", bolts and max(gaps) <= 3.0, gaps)
check("fight: no Earth Shock or totem without a modifier", not any(x in f.casts for x in ("Earth Shock", "Searing Totem", "Healing Wave")), f.casts)
check("fight: mana never negative", f.mana >= 0, f.mana)
print(f"info: 20 s fight: casts {f.casts}, refused {f.refused}, mana left {f.mana}")
long = Fight(body, 60).run()
print(f"info: 60 s fight: casts {long.casts}, refused {long.refused}, mana left {long.mana}")
nofs = Fight(setup(LV10, shock=False), 20).run()
check("Flame Shock off: only Bolts after the shield", "Flame Shock" not in nofs.casts and nofs.casts.get("Lightning Bolt", 0) >= 6, nofs.casts)

# ---- The analyzer reads a saved fight log ----
ROOT = os.path.dirname(os.path.dirname(HERE))
with tempfile.TemporaryDirectory() as tmp:
    sv = os.path.join(tmp, "WTF", "Account", "TESTACCOUNT", "SavedVariables")
    os.makedirs(sv)

    def run():
        return subprocess.run([sys.executable, os.path.join(ROOT, "tools", "analyze_shaman_fights.py"), tmp],
                              capture_output=True, text=True).stdout

    check("analyzer: no data yet says what to do", "No Shaman fights saved yet" in run(), run())
    fight = ('{ at = 1, level = 12, seconds = 20, result = "won", group = false, shield_up = 70, flame_up = 30, mana_start = 90, '
             'mana_end = 10, mana_low = 8, enemies = 1, errors = { ["Not enough mana"] = 2 }, tried = { ["Flame Shock"] = { F = 3 } }, manual = {}, '
             'casts = { "1.0 Flame Shock s:1 f:0 m:90 p:-", "2.5 Lightning Bolt s:1 f:1 m:70 p:-", "5.0 Lightning Bolt s:1 f:1 m:40 p:-" } }')
    with open(os.path.join(sv, "DufforthTweaksHelper.lua"), "w") as fh:
        fh.write("DufforthTweaksHelperDB = { shaman = { fights = { %s, %s }, macros = {} } }" % (fight, fight))
    out = run()
    check("analyzer: counts fights and shield uptime", "fights 2" in out and "shield up 70%" in out, out)
    check("analyzer: Flame Shock use, mana loss and errors named", "Flame Shock" in out and "mana under 20%" in out and "Not enough mana x4" in out, out)

# ---- One engine for every class (user, 2026-12-06: "merge it ... for all clasess") ----
check("engine: the shaman rules feed the one engine", lua.eval("DufforthTweaksHelperOneButton.rules.SHAMAN ~= nil and DufforthTweaksHelperOneButton.Rules() == DufforthTweaksHelperOneButton.rules.SHAMAN"))
check("engine: it writes the shared DTH Button macro", S.MACRO_NAME == "DTH Button", S.MACRO_NAME)
check("engine: the icon's pick is the button's next press", lua.eval("(function() local s = DufforthTweaksHelperOneButton.ClassRules().pick(); return s == (DufforthTweaksHelperShaman.Pick(DufforthTweaksHelperShaman.Facts())) end)()"))

print("\nFAILED: " + ", ".join(fails) if fails else "\nall shaman checks passed")
raise SystemExit(1 if fails else 0)
