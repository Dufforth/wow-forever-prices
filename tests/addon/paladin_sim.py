"""Runs the Paladin helper outside the game: the macro text at each level (255 characters, no
Lay on Hands in the spam button, Hammer of Justice on Shift), no edits in combat, the fight log
(Seal and Judgement uptime, mana), and a played fight under the proven macro rules (first matching
global-cooldown spell only, a castsequence step moves only when its spell is cast, reset=combat):
the Seal stays up and Judgement goes off whenever it is ready.

    python tests/addon/paladin_sim.py
"""
import os
from parts import names, expand
import re

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

NAMES = {20154: "Seal of Righteousness", 20424: "Seal of Command", 20271: "Judgement"}
LV1 = ["Seal of Righteousness", "Devotion Aura"]
LV4 = LV1 + ["Judgement", "Blessing of Might"]
LV8 = LV4 + ["Holy Light", "Hammer of Justice", "Lay on Hands"]
LV20 = LV8 + ["Seal of Command", "Flash of Light", "Exorcism", "Consecration", "Blessing of Wisdom"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "PALADIN"; UnitClass = function() return "Paladin", CLASS end')
for name in expand(("Core.lua", "Warrior.lua", "Paladin.lua")):
    lua.execute(source(name))
g = lua.globals()
P = g.DufforthTweaksHelperPaladin
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


def setup(spells, command=False):
    g.SPELLS = lua.table_from(spells)
    P.Options().command = command
    P.state.body = None
    P.Update()
    return g.MACROS[P.MACRO_NAME]


body = setup(LV1)
check("level 1: the Seal once a fight, Aura prepared, nothing else", "/castsequence reset=combat Seal of Righteousness,nil" in body
      and "Judgement" not in body and "Hammer" not in body and "Devotion Aura,nil" in body, body)
check("level 1: Alt puts the Seal back up by hand", "[mod:alt]Seal of Righteousness" in body or "[mod:alt] Seal of Righteousness" in body, body)
body = setup(LV4)
check("level 4: Seal then Judgement, reset when the fight ends", "/castsequence reset=combat Seal of Righteousness,Judgement" in body, body)
check("level 4: Aura then Blessing once out of combat only", "[nocombat,target=player]" in body and "Devotion Aura,Blessing of Might,nil" in body, body)
body = setup(LV8)
check("level 8: Hammer of Justice on Shift", "[mod:shift]Hammer of Justice" in body or "[mod:shift] Hammer of Justice" in body, body)
check("level 8: Lay on Hands is not in the button (own key)", "Lay on Hands" not in body, body)
check("level 8: fits 255 characters", len(body) <= 255, len(body))
body = setup(LV20)
check("level 20: Righteousness unless Command is chosen", "Seal of Righteousness,Judgement" in body and "Seal of Command" not in body, body)
check("level 20: Consecration, Exorcism and Lay on Hands are not in the button", not any(x in body for x in ("Consecration", "Exorcism", "Lay on Hands")), body)
check("level 20: fits 255 characters", len(body) <= 255, len(body))
check("level 20: Flash of Light or Holy Light on Ctrl, on yourself", re.search(r"\[mod:ctrl,target=player\]\s?(Flash of Light|Holy Light)", body) is not None, body)
body = setup(LV20, command=True)
check("level 20 with Command chosen: Command is on the loop", "Seal of Command,Judgement" in body and len(body) <= 255, body)
body = setup(LV8, command=True)
check("Command chosen but not learned: falls back to Righteousness", "Seal of Righteousness,Judgement" in body, body)
body = setup(["Seal of Command", "Judgement"], command=False)
check("only Command known: it is used", "Seal of Command,Judgement" in body, body)
body = setup(["Devotion Aura"])
check("no Seal known: the macro is only the prepare line", "Seal" not in body and len(body) <= 255, body)

# Never edited in combat; unchanged text isn't rewritten.
setup(LV8)
edits = g.EDITS
g.COMBAT = True
g.SPELLS = lua.table_from(LV20)
P.Update()
check("no macro edit in combat", g.EDITS == edits and P.state.pending)
g.COMBAT = False
P.Update()
check("rewritten when the fight ends", g.EDITS == edits + 1)
edits = g.EDITS
P.Update()
check("unchanged macro is not rewritten (keeps the sequences' place)", g.EDITS == edits)
g.CLASS = "WARRIOR"
check("other classes get no paladin macro", P.Update() is False and P.state.status == "Only for paladins.")
g.CLASS = "PALADIN"

# ---- The icon follows the button ----
setup(LV8)


def facts(combat=True):
    return lua.table_from({"known": P.state.known, "stance": 0, "inCombat": combat, "inGroup": False})


pick = P.Pick(facts(), lambda n: True, 0)
check("icon: first pick in a fight is the Seal", pick[0] == "Seal of Righteousness", pick)
pick = P.Pick(facts(False), lambda n: True, 0)
check("icon: out of combat the first pick is the Seal (Aura and Blessing left out to fit from level 8)", pick[0] == "Seal of Righteousness", pick)
check("level 8: Aura and Blessing are the parts left out to fit 255 characters (the heal key stays)", list(P.state.dropped.values()) == ["Devotion Aura", "Blessing of Might"] and "Holy Light" in g.MACROS[P.MACRO_NAME], list(P.state.dropped.values()))
check("level 8: the first line targets the nearest enemy when you have none", g.MACROS[P.MACRO_NAME].startswith("/targetenemy [noharm][dead]\n"), g.MACROS[P.MACRO_NAME][:40])
W = g.DufforthTweaksHelperWarrior
lines = P.MacroLines()
W.SequenceCast(lines, facts(), "Seal of Righteousness", "C", 0, P.OFF_GCD)
pick = P.Pick(facts(), lambda n: True, 0)
check("icon: after the Seal comes Judgement", pick[0] == "Judgement", pick)
ready = lambda n: n != "Judgement"
pick = P.Pick(facts(), ready, 0)
check("icon: Judgement cooling down: greyed, press only auto-attacks", pick[0] == "Judgement" and pick[1] is False, pick)
known = P.state.known
f = lua.table_from({"known": known, "stance": 0, "inCombat": True})
check("prompt: Lay on Hands when almost dead", P.OwnKeyPrompt(f, lambda n: True, False, 10, True)[0] == "Lay on Hands")
check("prompt: a heal under 35% (Ctrl)", P.OwnKeyPrompt(f, lambda n: True, False, 30, True)[0] == "Holy Light")
check("prompt: the stun when the enemy casts (Shift)", P.OwnKeyPrompt(f, lambda n: True, True, 90, True)[0] == "Hammer of Justice")
check("prompt: the Seal when it fell off in a fight (Alt)", P.OwnKeyPrompt(f, lambda n: True, False, 90, False)[0] == "Seal of Righteousness")
check("prompt: nothing when all is well", P.OwnKeyPrompt(f, lambda n: True, False, 90, True) is None)

# ---- The fight log ----
lua.execute("""
SEAL_ON, JUDG_ON, MANA, MAXMANA = true, false, 200, 400
UnitAura = function(unit, i, filter)
    if unit == "player" and SEAL_ON and i == 1 then return "Seal of Righteousness" end
    if unit == "target" and JUDG_ON and i == 1 then return "Judgement of Light" end
end
UnitPower = function() return MANA end
UnitPowerMax = function() return MAXMANA end
""")
setup(LV8)
P.Options().log = True
g.NOW = 1000
P.FightStart()
for step in range(50):  # 5 seconds: Seal up the whole time, Judgement on the target for the last 2.5
    g.NOW = g.NOW + 0.1
    g.JUDG_ON = step >= 25
    P.Sample(0.1)
g.MANA = 100
P.LogCast("Judgement")
g.SEAL_ON = False
g.NOW = g.NOW + 4
P.LogError("Not enough mana")
P.FightEnd()
fights = P.Options().fights
check("fight log: one fight saved", len(fights) == 1, len(fights))
f1 = fights[1]
check("fight log: Seal up the whole 5 s sampled, Judgement half of it",
      f1.seal_up == 100 and 45 <= f1.judgement_up <= 55, (f1.seal_up, f1.judgement_up))
check("fight log: mana start 50, low 25, end 25 percent", f1.mana_start == 50 and f1.mana_end == 25, (f1.mana_start, f1.mana_end))
check("fight log: cast line has Seal, Judgement and mana", re.match(r"^\d+\.\d Judgement s:1 j:1 m:25 p:", str(f1.casts[1])) is not None, f1.casts[1])
check("fight log: error counted", f1.errors["Not enough mana"] == 1)
check("fight log: level and result saved", f1.level == 12 and f1.result == "won")

# ---- A played fight under the macro rules ----
GCD, SEAL_COST, JUDG_COST = 1.5, 40, 25
SEAL_SECONDS, JUDG_CD = 30.0, 10.0


class Fight:
    def __init__(self, body, seconds, mana=400, seal_drop_at=None, alt_recovery=False, in_range=lambda t: True):
        self.lines = [l for l in body.split("\n") if l.startswith("/cast")]
        self.seconds, self.mana, self.t = seconds, mana, 0.0
        self.gcd_until, self.judge_ready, self.seal_until = 0.0, 0.0, 0.0
        self.sequences, self.casts, self.refused = {}, {}, {}
        self.seal_drop_at, self.alt_recovery, self.in_range = seal_drop_at, alt_recovery, in_range
        self.in_combat = False
        self.seal_time = 0.0
        self.judge_times = []
        self.alt_used = 0

    def seal_up(self):
        return self.t < self.seal_until

    def clause(self, text, alt=False):
        for c in text.split(";"):
            groups = re.findall(r"\[([^\]]*)\]", c)
            rest = re.sub(r"\[[^\]]*\]", "", c).strip()
            ok = True
            for gr in groups:
                for part in [p.strip() for p in gr.split(",") if p.strip()]:
                    if part == "nocombat" and self.in_combat: ok = False
                    elif part == "combat" and not self.in_combat: ok = False
                    elif part == "mod:alt" and not alt: ok = False
                    elif part.startswith("mod:"): ok = ok and part == "mod:alt" and alt
            if ok:
                return rest
        return None

    def attempt(self, spell):
        if self.t < self.gcd_until:
            return self.refuse("gcd")
        if spell == "Judgement":
            if self.t < self.judge_ready: return self.refuse("cooldown")
            if not self.seal_up(): return self.refuse("no seal")
            if not self.in_range(self.t): return self.refuse("range")
            if self.mana < JUDG_COST: return self.refuse("mana")
            self.mana -= JUDG_COST
            self.judge_ready = self.t + JUDG_CD
            self.judge_times.append(self.t)
            self.seal_until = 0  # Judgement uses up the Seal
        elif spell.startswith("Seal"):
            if self.mana < SEAL_COST: return self.refuse("mana")
            self.mana -= SEAL_COST
            self.seal_until = self.t + SEAL_SECONDS
        else:  # Aura, Blessing: out of combat only in the macro; cost nothing here
            pass
        self.gcd_until = self.t + GCD
        self.casts[spell] = self.casts.get(spell, 0) + 1
        if spell.startswith("Seal") or spell == "Judgement":
            self.in_combat = True  # the pull; Aura and Blessing are cast before it
        return True

    def refuse(self, why):
        self.refused[why] = self.refused.get(why, 0) + 1
        return False

    def press(self, alt=False):
        for line in self.lines:
            kind, args = line.split(" ", 1)
            if kind == "/castsequence":
                m = re.match(r"(?:\[[^\]]*\]\s?)*(?:reset=\S+\s)?(.*)$", args)
                action = self.clause(args, alt)
                if action is None:
                    continue
                action = re.sub(r"^(?:reset=\S+\s)", "", action)
                steps = [s.strip() for s in action.split(",")]
                i = self.sequences.get(line, 0)
                if steps[i] == "nil":
                    continue
                if self.attempt(steps[i]):
                    self.sequences[line] = (i + 1) % len(steps)
                return  # only the first matching global-cooldown spell is tried
            else:
                action = self.clause(args, alt)
                if action:
                    if self.attempt(action): pass
                    return

    def run(self):
        press_every = 0.4
        next_press = 0.0
        while self.t < self.seconds:
            if self.seal_drop_at is not None and abs(self.t - self.seal_drop_at) < 0.05 and self.seal_up():
                self.seal_until = 0  # dispelled
            if self.seal_up(): self.seal_time += 0.1
            if self.t >= next_press:
                alt = self.alt_recovery and self.in_combat and not self.seal_up() and self.sequences.get(self.lines[-1], 0) == 1
                if alt:
                    self.alt_used += 1
                    if self.attempt("Seal of Righteousness"): pass
                else:
                    self.press()
                next_press += press_every
            self.t = round(self.t + 0.1, 1)
        return self


body = setup(LV8)
# Pull: out of combat the first presses give Aura and Blessing; then the loop starts.
f = Fight(body, 25).run()
casts = f.casts
check("fight: Judgement goes off on every cooldown (25 s: 3 casts, 10-12 s apart)",
      casts.get("Judgement", 0) >= 3 and all(10 <= b - a <= 12.5 for a, b in zip(f.judge_times, f.judge_times[1:])),
      (casts, [round(b - a, 1) for a, b in zip(f.judge_times, f.judge_times[1:])]))
check("fight: Seal re-applied after each Judgement", casts.get("Seal of Righteousness", 0) >= casts.get("Judgement", 0), casts)
upt = f.seal_time * 100 / 25
check("fight: the Seal is up at least 70% (each Judgement uses it up; re-Seal takes one global cooldown)", upt >= 70, round(upt, 1))
check("fight: no Hammer of Justice or Lay on Hands without a modifier", "Hammer of Justice" not in casts and "Lay on Hands" not in casts, casts)
check("fight: no Aura or Blessing at level 8 (macro full), the pull is the Seal", "Blessing of Might" not in casts and casts.get("Seal of Righteousness", 0) >= 1, casts)
body4 = setup(LV4)
f4 = Fight(body4, 5).run()
check("level 4 fight: Aura then Blessing once, then the loop", f4.casts.get("Devotion Aura") == 1 and f4.casts.get("Blessing of Might") == 1, f4.casts)
body = setup(LV8)
check("fight: mana never negative", f.mana >= 0, f.mana)
long = Fight(body, 60).run()
print(f"info: 60 s fight: casts {long.casts}, refused {long.refused}, mana left {long.mana} (the loop alone can't last: see the log)")
print(f"info: 25 s fight: casts {casts}, refused {f.refused}, seal up {upt:.0f}%, mana left {f.mana}")
# Seal dispelled mid-fight and no Alt: the loop waits at Judgement (known limit); with Alt it recovers.
stuck = Fight(body, 40, seal_drop_at=15.0).run()
recovered = Fight(body, 40, seal_drop_at=15.0, alt_recovery=True).run()
check("fight: a dispelled Seal stalls the loop without Alt (documented)", stuck.casts.get("Judgement", 0) <= 2, stuck.casts)
check("fight: Alt re-Seals and the loop continues", recovered.casts.get("Judgement", 0) >= 3 and recovered.alt_used >= 1, (recovered.casts, recovered.alt_used))
# Target out of Judgement range part of the time (kiting caster): the press only auto-attacks, no spam of Seal.
ranged = Fight(body, 30, in_range=lambda t: not (12 <= t < 18)).run()
check("fight: out of range, the Seal is not wasted (never more than one Seal per Judgement)", ranged.casts.get("Seal of Righteousness", 0) <= ranged.casts.get("Judgement", 0) + 1, ranged.casts)

# ---- The analyzer reads a saved fight log ----
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(HERE))
with tempfile.TemporaryDirectory() as tmp:
    sv = os.path.join(tmp, "WTF", "Account", "TESTACCOUNT", "SavedVariables")
    os.makedirs(sv)

    def run():
        return subprocess.run([sys.executable, os.path.join(ROOT, "tools", "analyze_paladin_fights.py"), tmp],
                              capture_output=True, text=True).stdout

    check("analyzer: no data yet says what to do", "No Paladin fights saved yet" in run(), run())
    fight = ('{ at = 1, level = 12, seconds = 20, result = "won", group = false, seal_up = 70, judgement_up = 30, mana_start = 90, '
             'mana_end = 10, mana_low = 8, enemies = 1, errors = { ["Not enough mana"] = 2 }, tried = { Judgement = { F = 3 } }, manual = {}, '
             'casts = { "1.0 Seal of Righteousness s:0 j:0 m:90 p:-", "2.5 Judgement s:1 j:0 m:70 p:-", "13.0 Judgement s:1 j:0 m:40 p:-" } }')
    with open(os.path.join(sv, "DufforthTweaksHelper.lua"), "w") as fh:
        fh.write("DufforthTweaksHelperDB = { paladin = { fights = { %s, %s }, macros = {} } }" % (fight, fight))
    out = run()
    check("analyzer: counts fights and Seal uptime", "fights 2" in out and "Seal up 70%" in out, out)
    check("analyzer: Judgement gap and mana loss named", "gap between Judgements" in out and "mana under 20%" in out, out)
    check("analyzer: refused Judgement tries and errors shown", "Judgement 6" in out and "Not enough mana x4" in out, out)

print("\nFAILED: " + ", ".join(fails) if fails else "\nall paladin checks passed")
raise SystemExit(1 if fails else 0)
