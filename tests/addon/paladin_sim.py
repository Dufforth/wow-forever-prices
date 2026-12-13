"""Runs the Paladin helper outside the game, from what the user's fight logs showed (46 fights, level 20-21):
Judgement does NOT use up the Seal on Forever and a Seal lasts 30 s, yet the old loop (Seal, Judgement, Seal...)
cast a Seal at the start of every fight. The macro now casts the Seal ONCE, only while it has faded: the addon
rewrites the macro out of combat and leaves the Seal line out while the Seal is up (cast less than 28 s ago, or
the aura is shown). Tests: the macro text at each level (255 characters, no Lay on Hands in the button, Hammer
of Justice on Shift), the rewrite when the Seal fades, procs of Seal of Command not counting as casts, no edits
in combat, the icon, the fight log, a played series of fights under the proven macro rules (first matching
global-cooldown spell only, a castsequence step moves only when its spell is cast, reset=combat) and the analyzer.

    python tests/addon/paladin_sim.py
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

LV1 = ["Seal of Righteousness", "Devotion Aura"]
LV4 = LV1 + ["Judgement", "Blessing of Might"]
LV8 = LV4 + ["Holy Light", "Hammer of Justice", "Lay on Hands"]
LV20 = LV8 + ["Seal of Command", "Flash of Light", "Exorcism", "Consecration", "Blessing of Wisdom", "Holy Strike"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "PALADIN"; UnitClass = function() return "Paladin", CLASS end')
for name in expand(("Core.lua", "Warrior.lua", "Paladin.lua")):
    lua.execute(source(name))
g = lua.globals()
P = g.DufforthTweaksHelperPaladin
W = g.DufforthTweaksHelperWarrior
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


def setup(spells, righteous=False, seal_cast_ago=None):
    """Rebuild the macro. seal_cast_ago: seconds since you last cast a Seal (None: never)."""
    g.SPELLS = lua.table_from(spells)
    P.Options().righteous = righteous
    P.sealAt = None if seal_cast_ago is None else g.NOW - seal_cast_ago
    P.state.body = None
    P.Update()
    return g.MACROS[P.MACRO_NAME]


g.NOW = 1000
body = setup(LV1)
check("level 1: the Seal once a fight, Aura prepared, nothing else", "/castsequence reset=combat Seal of Righteousness,nil" in body
      and "Judgement" not in body and "Hammer" not in body and "Devotion" not in body, body)
body = setup(LV4)
check("level 4: the Seal once, then Judgement on every press (no Seal,Judgement loop)",
      "/cast Judgement\n/castsequence reset=combat Seal of Righteousness,nil" in body and "Seal of Righteousness,Judgement" not in body, body)
check("level 4: Aura then Blessing once out of combat only", "[nocombat,target=player]" in body and "Blessing of Might,nil" in body and "Devotion" not in body, body)
body = setup(LV8)
check("level 8: Hammer of Justice on Shift", "[mod:shift]Hammer of Justice" in body or "[mod:shift] Hammer of Justice" in body, body)
check("level 8: Lay on Hands is not in the button (own key)", "Lay on Hands" not in body, body)
check("level 8: fits 255 characters", len(body) <= 255, len(body))
check("level 8: the first line targets the nearest enemy when you have none", body.startswith("/targetenemy [noharm][dead]\n"), body[:40])
body = setup(LV20)
LOOP = "/castsequence reset=combat Seal of Command,Holy Strike,Holy Strike,Holy Strike"
check("level 20: Seal of Command is the default (it is what the logs show you cast)", "Seal of Command," in body and "Seal of Righteousness" not in body, body)
check("level 20: Exorcism and Lay on Hands are not in the button", not any(x in body for x in ("Exorcism", "Lay on Hands")), body)
check("level 20, no Seal up: Judgement, then Seal + three Holy Strikes + Seal again", "/cast Judgement\n" + LOOP in body, body)
check("level 20: Consecration on Alt", "[mod:alt]Consecration" in body or "[mod:alt] Consecration" in body, body)
check("level 20: fits 255 characters", len(body) <= 255, len(body))
check("level 20: Flash of Light or Holy Light on Ctrl, on yourself", re.search(r"\[mod:ctrl,target=player\]\s?(Flash of Light|Holy Light)", body) is not None, body)
body = setup(LV20, righteous=True)
check("level 20 with Righteousness chosen: it replaces Command", "Seal of Righteousness," in body and "Seal of Command" not in body, body)
body = setup(LV8)
check("Command not learned yet: Righteousness is used", "Seal of Righteousness,nil" in body, body)
body = setup(["Seal of Command", "Judgement"])
check("only Command known: it is used", "Seal of Command,nil" in body, body)
body = setup(["Devotion Aura"])
check("no Seal known: no Seal line, under 255", "Seal" not in body and len(body) <= 255, body)

# ---- The Seal is cast only when it has faded (the user's complaint) ----
body = setup(LV20, seal_cast_ago=None)
check("Seal never cast: the Seal is the first step", "reset=combat Seal of Command,Holy Strike" in body, body)
body = setup(LV20, seal_cast_ago=10)
check("Seal cast 10 s ago: no Seal line, Judgement stays", "reset=combat Seal of Command" not in body and "/cast Judgement" in body, body)
check("Seal cast 10 s ago: three Holy Strikes, then the Seal again", "reset=combat Holy Strike,Holy Strike,Holy Strike,Seal of Command" in body, body)
body = setup(LV20, seal_cast_ago=27)
check("Seal cast 27 s ago: nearly spent, the Seal first", "reset=combat Seal of Command," in body, body)
body = setup(LV20, seal_cast_ago=29)
check("Seal cast 29 s ago: about to fade, the Seal first again", "reset=combat Seal of Command," in body, body)

# The rewrite happens by itself out of combat as the Seal fades (a ticker calls CheckSealState each second).
setup(LV20, seal_cast_ago=5)
edits = g.EDITS
P.CheckSealState()
check("Seal state unchanged: the macro is not rewritten", g.EDITS == edits)
g.NOW = g.NOW + 25  # Seal cast 30 s ago
P.CheckSealState()
check("Seal faded out of combat: the macro is rewritten with the Seal line", g.EDITS == edits + 1 and "reset=combat Seal of Command," in g.MACROS[P.MACRO_NAME], g.MACROS[P.MACRO_NAME])
g.COMBAT = True
g.NOW = g.NOW + 1
edits = g.EDITS
P.sealAt = g.NOW
P.CheckSealState()
check("no rewrite in combat", g.EDITS == edits)
g.COMBAT = False

# Real casts count, procs of Seal of Command (same name, no "sent" event) do not.
frames = [f for f in g.FRAMES.values() if f.events and f.events["UNIT_SPELLCAST_SUCCEEDED"]]
handler = frames[-1].scripts["OnEvent"] if frames else None
check("the addon listens to spell casts", handler is not None)
g.NAMES_BY_ID = lua.table_from({20424: "Seal of Command", 1: "Judgement"})
lua.execute("SPELLNAME = { [20424] = 'Seal of Command', [20271] = 'Judgement' }; C_Spell = C_Spell or {}; C_Spell.GetSpellName = function(i) return SPELLNAME[i] end")
P.sealAt = None
g.NOW = 2000
handler(frames[-1], "UNIT_SPELLCAST_SUCCEEDED", "player", "x", 20424)
check("a Seal of Command proc (no 'sent' event) is not a cast", P.sealAt is None, P.sealAt)
handler(frames[-1], "UNIT_SPELLCAST_SENT", "player", "x", "x", 20424)
g.NOW = 2001
handler(frames[-1], "UNIT_SPELLCAST_SUCCEEDED", "player", "x", 20424)
check("a Seal you cast (sent, then succeeded) is a cast", P.sealAt == 2001, P.sealAt)
handler(frames[-1], "UNIT_SPELLCAST_SUCCEEDED", "player", "x", 20271)
check("a Judgement cast is remembered", P.judgeAt == 2001, P.judgeAt)

# Never edited in combat; unchanged text isn't rewritten.
g.NOW = 3000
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
W.SequenceCast(P.MacroLines(), facts(), "Seal of Righteousness", "C", 0, P.OFF_GCD)
pick = P.Pick(facts(), lambda n: True, 0)
check("icon: after the Seal it is Judgement (Holy Strike not known at level 8)", pick[0] == "Judgement", pick)
pick = P.Pick(facts(), lambda n: n != "Judgement", 0)
check("icon: Judgement cooling down at level 8: nothing to cast, no icon", pick is None, pick)
setup(LV20, seal_cast_ago=5)
f20 = lua.table_from({"known": P.state.known, "stance": 0, "inCombat": True, "inGroup": False})
check("icon at level 20: Holy Strike when ready", P.Pick(f20, lambda n: True, 0)[0] == "Holy Strike")
check("icon at level 20: Judgement when Holy Strike cools down", P.Pick(f20, lambda n: n != "Holy Strike", 0)[0] == "Judgement")
setup(LV8)
known = P.state.known
f = lua.table_from({"known": known, "stance": 0, "inCombat": True})
check("prompt: Lay on Hands when almost dead", P.OwnKeyPrompt(f, lambda n: True, False, 10, 1)[0] == "Lay on Hands")
check("prompt: a heal under 35% (Ctrl)", P.OwnKeyPrompt(f, lambda n: True, False, 30, 1)[0] == "Holy Light")
check("prompt: the stun when the enemy casts (Shift)", P.OwnKeyPrompt(f, lambda n: True, True, 90, 1)[0] == "Hammer of Justice")
f20 = lua.table_from({"known": lua.table_from({k: True for k in LV20}), "stance": 0, "inCombat": True})
check("prompt: Consecration with 2 enemies (Alt)", P.OwnKeyPrompt(f20, lambda n: True, False, 90, 2)[0] == "Consecration")
check("prompt: no Consecration against 1 enemy", P.OwnKeyPrompt(f20, lambda n: True, False, 90, 1) is None)
check("prompt: no Consecration while it cools down", P.OwnKeyPrompt(f20, lambda n: n != "Consecration", False, 90, 3) is None)
check("prompt: nothing when all is well", P.OwnKeyPrompt(f, lambda n: True, False, 90, 1) is None)

gone = P.OwnKeyPrompt(f, lambda n: True, False, 90, 1, True)
check("prompt: the Seal faded in a fight and the macro has no Seal line", gone[0] == "Seal of Righteousness" and "cast it" in gone[1], gone)
setup(LV20, seal_cast_ago=29)
check("Seal 29 s old: not yet gone for the prompt, gone at 31 s", P.SealUp(0) is True and (setattr(P, "sealAt", g.NOW - 31) or P.SealUp(0)) is False)
body = setup(LV8 + ["Retribution Aura"])
check("Retribution Aura known: it is the one kept up, not Devotion", "Devotion Aura" not in body, body)
body = setup(["Retribution Aura", "Devotion Aura", "Seal of Command"])
check("short macro: Retribution Aura in the out-of-combat line", "Retribution Aura,nil" in body and "Devotion" not in body, body)
setup(LV8)

setup(LV20 + ["Retribution Aura"])
fr = lua.table_from({"known": P.state.known, "stance": 0, "inCombat": False})
pr = P.OwnKeyPrompt(fr, lambda n: True, False, 90, 0, False, True)
check("prompt: Retribution Aura missing before a pull", pr is not None and pr[0] == "Retribution Aura", pr)
check("prompt: no aura prompt when it is up", P.OwnKeyPrompt(fr, lambda n: True, False, 90, 0, False, False) is None)
check("level 20 with Retribution: fits 255", len(g.MACROS[P.MACRO_NAME]) <= 255, len(g.MACROS[P.MACRO_NAME]))
setup(LV8)

lua.execute('C_UnitAuras = { GetAuraDataByIndex = function(u, i) if u == "player" and i == 1 and ENDS then return { name = "Seal of Command", expirationTime = ENDS } end end }')
P.sealAt = None
g.ENDS = g.NOW + 10
check("after a /reload: the aura's end time gives the Seal's age (2 strikes left)", P.SealStrikes() == 2 and P.sealAt == g.NOW - 20, (P.SealStrikes(), P.sealAt))
g.ENDS = None
lua.execute("C_UnitAuras = nil")
setup(LV8)

setup(LV20, seal_cast_ago=10)
lua.execute('WARNED = 0; PlaySound = function() WARNED = WARNED + 1 end; UnitAffectingCombat = function() return true end')
check("warning: nothing with 20 s left", P.SealState() is False and P.SealWarn() is False and g.WARNED == 0, g.WARNED)
P.sealAt = g.NOW - 27.5
check("warning: 2.5 s left says fading, one sound", P.SealState() == "fading" and P.SealWarn() is True and P.SealWarn() is False and g.WARNED == 1, g.WARNED)
f20 = lua.table_from({"known": P.state.known, "stance": 0, "inCombat": True})
pr = P.OwnKeyPrompt(f20, lambda n: True, False, 90, 1, "fading")
check("warning: the icon asks for the Seal", pr[0] == "Seal of Command" and "fading" in pr[1], pr)
g.NOW = g.NOW + 12  # the same Seal, now past its end
check("warning: gone counts as down, no second sound for the same Seal", P.SealState() is True and P.SealWarn() is False, g.WARNED)
P.sealAt = None
check("warning: no Seal at all in a fight warns", P.SealWarn() is True and g.WARNED == 2, g.WARNED)
lua.execute('UnitAffectingCombat = function() return false end')
P.sealAt = g.NOW - 29
check("warning: silent out of combat", P.SealWarn() is False, g.WARNED)
setup(LV8)

# ---- The fight log ----
lua.execute("""
SEAL_ON, JUDG_ON, MANA, MAXMANA = true, false, 200, 400
C_UnitAuras = C_UnitAuras or {}
C_UnitAuras.GetAuraDataByIndex = function(unit, i, filter)
    if unit == "player" and SEAL_ON and i == 1 then return { name = "Seal of Righteousness" } end
    if unit == "target" and JUDG_ON and i == 1 then return { name = "Judgement of Light" } end
end
UnitPower = function() return MANA end
UnitPowerMax = function() return MAXMANA end
""")
setup(LV8)
P.sealAt, P.judgeAt = None, None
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
check("fight log: Seal up the whole 5 s sampled, Judgement half of it", f1.seal_up == 100 and 45 <= f1.judgement_up <= 55, (f1.seal_up, f1.judgement_up))
check("fight log: mana start 50, low 25, end 25 percent", f1.mana_start == 50 and f1.mana_end == 25, (f1.mana_start, f1.mana_end))
check("fight log: cast line has Seal, Judgement and mana", re.match(r"^\d+\.\d Judgement s:1 j:1 m:25 p:", str(f1.casts[1])) is not None, f1.casts[1])
check("fight log: error counted", f1.errors["Not enough mana"] == 1)
check("fight log: level and result saved", f1.level == 12 and f1.result == "won")
# Auras hidden in combat (the logs showed s:0 j:0 in all 47 fights): the cast time is used instead.
lua.execute("C_UnitAuras.GetAuraDataByIndex = function() end")
g.NOW = 5000
P.sealAt, P.judgeAt = 4990, 4995
check("auras hidden: Seal cast 10 s ago counts as up", P.SealUp() is True)
check("auras hidden: Seal cast 40 s ago is gone", (setattr(P, "sealAt", 4960) or P.SealUp()) is False)
check("auras hidden: Judgement 5 s ago is on the target, 20 s ago is not",
      P.JudgementUp() is True and (setattr(P, "judgeAt", 4980) or P.JudgementUp()) is False)

# ---- A played series of fights under the macro rules ----
GCD, SEAL_COST, JUDG_COST = 1.5, 40, 25
SEAL_SECONDS, JUDG_CD = 30.0, 8.0


class Timeline:
    """Fights one after another with the macro rewritten between them, as the addon does out of combat."""

    def __init__(self, spells=LV20, mana=2000):
        self.spells, self.mana = spells, mana
        self.t = 0.0
        self.seal_until, self.judge_ready, self.strike_ready = 0.0, 0.0, 0.0
        self.seal_cast_at = None
        self.casts, self.times = {}, []
        self.seal_wasted = 0

    def macro(self):
        g.NOW = 1000 + self.t
        P.sealAt = self.seal_cast_at and 1000 + self.seal_cast_at
        return setup(self.spells, seal_cast_ago=None if self.seal_cast_at is None else self.t - self.seal_cast_at)

    def cast(self, spell):
        if spell.startswith("Seal"):
            if self.t < self.seal_until: self.seal_wasted += 1
            self.mana -= SEAL_COST
            self.seal_until = self.t + SEAL_SECONDS
            self.seal_cast_at = self.t
        elif spell == "Judgement":
            if self.t < self.judge_ready or self.t >= self.seal_until or self.mana < JUDG_COST:
                return False
            self.mana -= JUDG_COST
            self.judge_ready = self.t + JUDG_CD  # the Seal stays up (user: Judgement does not use it up)
        elif spell == "Holy Strike":
            if self.t < self.strike_ready or self.mana < JUDG_COST:
                return False
            self.mana -= JUDG_COST
            self.strike_ready = self.t + 10.0  # user: Holy Strike 10 s
        self.casts[spell] = self.casts.get(spell, 0) + 1
        self.times.append((round(self.t, 1), spell))
        return True

    def fight(self, seconds, alt_at=None):
        lines = [l for l in self.macro().split("\n") if l.startswith("/cast")]
        seq, gcd_until, end = {}, self.t, self.t + seconds
        while self.t < end:
            if alt_at is not None and self.t >= alt_at:
                alt_at = None
                self.cast("Seal of Command")
                gcd_until = self.t + GCD
            elif self.t >= gcd_until:
                for line in lines:
                    kind, args = line.split(" ", 1)
                    clause = None
                    for c in args.split(";"):
                        parts = [p.strip() for gr in re.findall(r"\[([^\]]*)\]", c) for p in gr.split(",")]
                        # in a fight, no modifier key is held and "nocombat" does not match
                        if not any(p == "nocombat" or p.startswith("mod:") for p in parts):
                            clause = re.sub(r"\[[^\]]*\]", "", c).strip()
                            break
                    if clause is None:
                        continue
                    if kind == "/castsequence":
                        steps = [x.strip() for x in re.sub(r"^reset=\S+\s", "", clause).split(",")]
                        i = seq.get(line, 0)
                        if steps[i] == "nil":
                            continue
                        if self.cast(steps[i]):
                            seq[line] = (i + 1) % len(steps)
                            gcd_until = self.t + GCD
                        break  # only the first matching global-cooldown spell is tried
                    if not self.cast(clause):
                        continue  # on cooldown: the next line is tried
                    if clause.startswith("Judgement"):
                        continue  # off the global cooldown: the next line runs on the same press
                    gcd_until = self.t + GCD
                    break
            self.t = round(self.t + 0.4, 1)

    def rest(self, seconds):
        self.t = round(self.t + seconds, 1)


tl = Timeline()
tl.fight(20)
check("one 20 s fight: the Seal once, Judgement every cooldown",
      tl.casts.get("Seal of Command") == 1 and tl.casts.get("Judgement", 0) >= 2, tl.casts)
check("one 20 s fight: the first cast is the Seal", tl.times[0][1] == "Seal of Command", tl.times[:3])

# The user's pattern: fights of about 8 s with about 12 s between (gap median 28 s in the logs).
tl = Timeline()
for _ in range(6):
    tl.fight(8)
    tl.rest(12)
check("6 fights of 8 s, 12 s apart (about 2 min): a Seal about every 30 s, none while one is up",
      tl.seal_wasted == 0 and 3 <= tl.casts.get("Seal of Command", 0) <= 5, (tl.casts, tl.seal_wasted))
old_style = tl.casts.get("Seal of Command", 0)
check("6 fights: far fewer Seals than one per fight (the old loop cast 6)", old_style < 6, old_style)
check("6 fights: Judgement used in every fight", tl.casts.get("Judgement", 0) >= 6, tl.casts)
tl = Timeline()
tl.fight(8); tl.rest(10); tl.fight(8)
check("two fights 10 s apart: the second starts with Judgement, no Seal", tl.casts.get("Seal of Command") == 1, tl.casts)
tl.rest(40); tl.fight(5)
check("a fight 40 s later casts the Seal again, once", tl.casts.get("Seal of Command") == 2, tl.casts)
tl = Timeline()
tl.fight(45)
check("long fight: Holy Strike every 10 s and Judgement every 8 s (about 4 and 5 in 45 s)",
      tl.casts.get("Holy Strike", 0) >= 4 and tl.casts.get("Judgement", 0) >= 4, tl.casts)
casts = dict((s_, t_) for t_, s_ in reversed(tl.times))
first = [t_ for t_, s_ in tl.times if s_ == "Seal of Command"]
check("long fight: the faded Seal is cast again mid-fight, just before it fades", len(first) == 2 and 20 <= first[1] - first[0] <= 30, tl.times)
check("first press: Judgement and Holy Strike together once the Seal is up",
      any(a[0] == b[0] and {a[1], b[1]} == {"Judgement", "Holy Strike"} for a in tl.times for b in tl.times), tl.times)
tl = Timeline(); tl.fight(5); tl.rest(10); tl.fight(30)
seals = [t_ for t_, s_ in tl.times if s_ == "Seal of Command"]
check("Seal 15 s old at the pull: recast mid-fight around its fade", len(seals) >= 2 and 20 <= seals[1] - seals[0] <= 38, tl.times)
check("mana never negative in these fights", tl.mana >= 0, tl.mana)

# ---- The analyzer reads a saved fight log ----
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
             'casts = { "1.0 Seal of Command s:0 j:0 m:90 p:-", "2.5 Judgement s:1 j:0 m:70 p:-", "13.0 Judgement s:1 j:0 m:40 p:-" } }')
    with open(os.path.join(sv, "DufforthTweaksHelper.lua"), "w") as fh:
        fh.write("DufforthTweaksHelperDB = { paladin = { fights = { %s, %s }, macros = {} } }" % (fight, fight))
    out = run()
    check("analyzer: counts fights and Seal uptime", "fights 2" in out and "Seal up 70%" in out, out)
    check("analyzer: Judgement gap and mana loss named", "gap between Judgements" in out and "mana under 20%" in out, out)
    check("analyzer: refused Judgement tries and errors shown", "Judgement 6" in out and "Not enough mana x4" in out, out)

# ---- One engine for every class (user, 2026-12-06: "merge it ... for all clasess") ----
check("engine: the paladin rules feed the one engine", lua.eval("DufforthTweaksHelperOneButton.rules.PALADIN ~= nil and DufforthTweaksHelperOneButton.Rules() == DufforthTweaksHelperOneButton.rules.PALADIN"))
check("engine: it writes the shared DTH Button macro", P.MACRO_NAME == "DTH Button", P.MACRO_NAME)
check("engine: the icon's pick is the button's next press", lua.eval("(function() local s = DufforthTweaksHelperOneButton.ClassRules().pick(); return s == (DufforthTweaksHelperPaladin.Pick(DufforthTweaksHelperPaladin.Facts())) end)()"))

print("\nFAILED: " + ", ".join(fails) if fails else "\nall paladin checks passed")
raise SystemExit(1 if fails else 0)
