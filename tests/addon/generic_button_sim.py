"""The One-button macro for classes without their own rules (Mage, Priest, Warlock, Rogue), outside the game
(user, 2026-12-09: "why the mage macro only have 1 spell? it have to be a single target 1 buttom macro i have
several spells and the wand as filler").

Forever's proven macro rules (macros.md): a press tries only the first matching global-cooldown spell; a castsequence
step moves only when its spell is cast; "X,nil" casts X once and is then skipped; macros are locked in combat and
can't test buffs, time or cooldowns. So: every damage spell once per target in one castsequence ending in nil,
then the filler (the wand, or the best repeatable spell with auto-attack).

    python tests/addon/generic_button_sim.py
"""
import os
import sys

import lupa.lua51 as L
from parts import names

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "menu_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "menu_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "MAGE"; UnitClass = function() return "Mage", CLASS end')
for name in ["Core.lua"] + names("Warrior.lua") + ["SpellCalc.lua", "SpellCalcLive.lua", "ActionBarValues.lua",
                                                   "SpellAdvisor.lua", "SpellAdvisorUI.lua"]:
    lua.execute(source(name))
g = lua.globals()
OB, W = g.DufforthTweaksHelperOneButton, g.DufforthTweaksHelperWarrior
G = OB.generic
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def spell(name, avg, cast, mana=True):
    return {"name": name, "kind": "damage", "avg": avg, "cost": 20 if mana else 40, "castTime": cast,
            "perMana": avg / 20, "perSecond": avg / max(cast, 1.5), "mana": mana}


def plan(rows, known=(), wand=None):
    cands = lua.table_from([lua.table_from(r) for r in rows])
    k = lua.table_from({n: True for n in known})
    lines = G.Plan(cands, lua.table_from({"known": k, "wand": wand}))
    return list(lines.values()) if lines else []


# ---- The user's mage (level 12): Fireball, Frostbolt, Fire Blast, Arcane Missiles and a wand ----
MAGE = [spell("Fireball", 60, 2.5), spell("Frostbolt", 45, 2.0), spell("Fire Blast", 40, 0),
        spell("Arcane Missiles", 70, 0), spell("Shoot", 25, 0)]
lines = plan(MAGE, known=("Shoot",), wand=True)
body = "\n".join(lines)
print(body)
seq = [l for l in lines if l.startswith("/castsequence")]
check("mage: several spells, not one", len(seq) == 1 and all(s in seq[0] for s in ("Fireball", "Frostbolt", "Fire Blast", "Arcane Missiles")), body)
check("mage: long casts first (from range), instants last", seq and seq[0].index("Fireball") < seq[0].index("Frostbolt") < seq[0].index("Arcane Missiles") < seq[0].index("Fire Blast"), seq)
check("mage: each spell once per target, then the sequence is done", seq and seq[0].endswith(",nil") and "reset=target/combat" in seq[0], seq)
check("mage: the wand is the filler, last", lines[-1] == "/cast [harm,nodead] !Shoot", lines[-1])
check("mage: the wand never toggles itself off ('!Shoot'), no /stopcasting", "/cast Shoot" not in body and "stopcasting" not in body)
check("mage: Shift casts the wand at any time (out of mana)", "/cast [mod:shift] !Shoot" in lines, lines)
check("mage: the wand is not inside the sequence", "Shoot" not in seq[0])
check("mage: fits 255 characters", len(body) <= 255, len(body))

# What each press tries, following the game's rules (W.ButtonPick, the same code the class buttons use).
# The test world has no game macro parser: use the addon's own (the same rules), no modifier held.
lua.execute("SecureCmdOptionParse = nil; QueryCastSequence = nil; IsShiftKeyDown = function() return false end; IsModifierKeyDown = IsShiftKeyDown")
parsed = W.ParseMacro(body)
facts = lua.table_from({"known": lua.table_from({}), "stance": 0, "inCombat": True})
ready = lambda n: True
order = []
for press in range(7):
    s = W.ButtonPick(parsed, facts, ready, 100 + press, lua.table_from({}), lua.table_from({}))
    order.append(s[0] if isinstance(s, tuple) else s)
    W.SequenceCast(parsed, facts, order[-1], "C", 100 + press, lua.table_from({}))
check("mage presses: Fireball, Frostbolt, Arcane Missiles, Fire Blast, then the wand",
      order == ["Fireball", "Frostbolt", "Arcane Missiles", "Fire Blast", "Shoot", "Shoot", "Shoot"], order)
lua.execute("for text, e in pairs(DufforthTweaksHelperWarrior.sequences) do e.index = 1 end")

# No wand equipped: the best repeatable spell is the filler instead (never a dead button).
lines = plan(MAGE, known=("Shoot",), wand=False)
best = max((r for r in MAGE if r["name"] != "Shoot"), key=lambda r: r["perSecond"])["name"]
check("mage without a wand: the most damage per second repeats after the opener (never a dead button)",
      lines[-1] == "/cast [harm,nodead] " + best and "Shoot" not in "\n".join(lines)
      and any(l.startswith("/castsequence") and l.count(",") >= 3 for l in lines), lines)

# ---- Priest and Warlock: casters with a wand ----
PRIEST = [spell("Smite", 50, 2.5), spell("Shadow Word: Pain", 60, 0), spell("Mind Blast", 70, 1.5)]
lines = plan(PRIEST, known=("Shoot",), wand=True)
check("priest: Smite, Mind Blast and Shadow Word: Pain once, then the wand",
      "Smite,Mind Blast,Shadow Word: Pain,nil" in "\n".join(lines) and lines[-1].endswith("!Shoot"), lines)
WARLOCK = [spell("Shadow Bolt", 55, 2.5), spell("Immolate", 50, 2.0), spell("Corruption", 60, 2.0)]
lines = plan(WARLOCK, known=("Shoot",), wand=True)
check("warlock: Shadow Bolt, then the two DoTs, then the wand",
      any(l.startswith("/castsequence") and l.endswith("Shadow Bolt,Corruption,Immolate,nil") for l in lines) and lines[-1].endswith("!Shoot"), lines)

# ---- Rogue: energy, no wand: openers once, then the repeatable strike and auto-attack ----
ROGUE = [spell("Sinister Strike", 30, 0, mana=False), spell("Eviscerate", 45, 0, mana=False)]
lines = plan(ROGUE)
body = "\n".join(lines)
check("rogue: auto-attack starts", "/startattack [harm,nodead]" in lines, lines)
check("rogue: both spells used, one repeats every press", "Sinister Strike" in body and "Eviscerate" in body
      and lines[-1].startswith("/cast [harm,nodead] ") and any(l.endswith(",nil") for l in lines), lines)

# ---- One spell only: a plain cast (no sequence needed) ----
lines = plan([spell("Fireball", 60, 2.5)])
check("one spell known: it repeats", lines == ["#showtooltip", "/cast [harm,nodead] Fireball"], lines)

# ---- Too many spells for 255 characters: the shortest-cast extras drop, the filler stays ----
MANY = [spell("Spell Number %d With A Long Name" % i, 50 + i, 3.0 - i * 0.1) for i in range(12)]
lines = plan(MANY, known=("Shoot",), wand=True)
body = "\n".join(lines)
check("many spells: fits 255 and keeps the wand", len(body) <= 255 and lines[-1].endswith("!Shoot"), len(body))

# ---- Heals, the wand itself and duplicates never go in the sequence ----
rows = MAGE + [{"name": "Lesser Heal", "kind": "heal", "avg": 80, "cost": 30, "castTime": 2.5}, spell("Fireball", 60, 2.5)]
seq = [l for l in plan(rows, known=("Shoot",), wand=True) if l.startswith("/castsequence")][0]
check("no heals, no Shoot, each spell once", "Heal" not in seq and seq.count("Fireball") == 1 and "Shoot" not in seq, seq)

# ---- A cast moves the sequence: the spell's name comes from C_Spell.GetSpellName (Forever has no GetSpellInfo global) ----
lua.execute("""
C_Spell = C_Spell or {}
C_Spell.GetSpellName = function(id) return id == 133 and "Fireball" or nil end
SEEN = {}
DufforthTweaksHelperWarrior.SequenceCast = function(_, _, name) SEEN[#SEEN + 1] = tostring(name) end
""")
G.Follow("UNIT_SPELLCAST_SUCCEEDED", "player", 133)
check("follow: a cast reports the spell by name", lua.eval("SEEN[1]") == "Fireball", lua.eval("SEEN[1]"))

print(f"\n{len(fails)} failed" if fails else "\nall passed")
sys.exit(1 if fails else 0)
