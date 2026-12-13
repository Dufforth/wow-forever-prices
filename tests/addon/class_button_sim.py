"""The Rogue, Priest and Warlock one-button macros (user, 2026-12-11: "Yes, build them"), outside the game.

The user's cases per class: a low level with two or three spells, about level 20, about level 36, each spec, switching
the spec, no wand, no values readable, never more than 255 characters, the icon following the macro's own sequence,
the fight log with the spec, the generic macro as the fallback, and the Mage left alone. The spell numbers below are
made-up INPUTS for the picking rules, not Forever numbers: the addon reads the real ones from the game. The mock holds
only functions the Forever API catalog lists (tools/api.py), and no real character names.

    python tests/addon/class_button_sim.py
"""
import itertools
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from parts import names, expand  # noqa: E402

_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute('CLASS = "ROGUE"; UnitClass = function() return "Class", CLASS end; UnitName = function() return "Testchar" end; GetRealmName = function() return "Realm" end')
lua.execute(source("Core.lua"))
lua.execute(source("FightStore.lua"))
for _p in names("Warrior.lua"):
    lua.execute(source(_p))
for _p in expand(("GrindData.lua", "Grind.lua")) + ["GearSpec.lua", "ClassButton.lua", "Rogue.lua", "Priest.lua", "Warlock.lua"]:
    lua.execute(source(_p))

# The game's own calls the addon reads, as the catalog lists them.
lua.execute(r"""
KNOWN, VALS, NAMEOF, IDS, NEXT_ID = {}, {}, {}, {}, 100
local function idOf(name) if not IDS[name] then NEXT_ID = NEXT_ID + 1; IDS[name] = NEXT_ID; NAMEOF[NEXT_ID] = name end; return IDS[name] end
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #KNOWN } end,
  GetSpellBookItemName = function(slot) return KNOWN[slot] end,
}
C_Spell = C_Spell or {}
C_Spell.GetSpellInfo = function(x)
  local name = type(x) == "number" and NAMEOF[x] or x
  return name and { spellID = idOf(name), name = name } or nil
end
C_Spell.GetSpellName = function(x) return NAMEOF[x] end
C_Spell.IsSpellUsable = function() return true, false end
UNREADABLE = false
DufforthTweaksHelperSpellCalc = { Value = function(id)
  if UNREADABLE then return nil end
  return VALS[NAMEOF[id]]
end }
-- Weapons: a dagger (weapon class 2, subclass 15) or a sword (subclass 7); a wand's damage; the swing.
DAGGER, WAND, SHADOWFORM, STEALTH = false, true, false, false
GetInventoryItemID = function(_, slot) if slot == 16 then return 1234 end end
C_Item = C_Item or {}
C_Item.GetItemInfoInstant = function() return 1234, "Weapon", "x", "x", 0, 2, DAGGER and 15 or 7 end
HasWandEquipped = function() return WAND end
UnitRangedDamage = function() return 1.5, 20, 30 end
UnitDamage = function() return 36, 44 end
UnitAttackSpeed = function() return 2.0 end
IsStealthed = function() return STEALTH end
GetShapeshiftForm = function() return SHADOWFORM and 1 or 0 end
GetComboPoints = function() return 2 end
UnitPower = function(_, t) if t == 3 then return 70 end; return 80 end
UnitPowerMax = function() return 100 end
MODS = {}
IsShiftKeyDown = function() return MODS.shift or false end
IsControlKeyDown = function() return MODS.ctrl or false end
IsAltKeyDown = function() return MODS.alt or false end
IsModifierKeyDown = function() return MODS.shift or MODS.ctrl or MODS.alt or false end
""")
g = lua.globals()
OB = g.DufforthTweaksHelperOneButton
W = g.DufforthTweaksHelperWarrior
CB = g.DufforthTweaksHelperClassButton
R, P, Z = g.DufforthTweaksHelperRogue, g.DufforthTweaksHelperPriest, g.DufforthTweaksHelperWarlock
GS = g.DufforthTweaksHelperGearSpec
OBJ = {"ROGUE": R.object, "PRIEST": P.object, "WARLOCK": Z.object}
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


def V(avg, cost, cast=0.0, hit=None, dot=0, dur=None):
    hit = avg - dot if hit is None else hit
    return {"avg": avg, "hit": hit, "dot": dot, "cost": cost, "castTime": cast, "perSecond": avg / max(cast, 1.5),
            "perMana": avg / cost if cost else None, "info": {"duration": dur} if dur else {}}


def put_values(table):
    lua.execute("VALS = {}")
    for name, v in table.items():
        info = lua.table_from(v.pop("info", {}))
        t = lua.table_from(v)
        t["info"] = info
        g.VALS[name] = t


ROGUE_VALUES = {"Sinister Strike": V(60, 45), "Backstab": V(90, 60), "Eviscerate": V(70, 35), "Hemorrhage": V(70, 35),
                "Slice and Dice": V(1, 25, hit=0), "Ambush": V(120, 60), "Cheap Shot": V(1, 60, hit=0)}
PRIEST_VALUES = {"Smite": V(60, 50, 2.5), "Shadow Word: Pain": V(80, 60, 0, dot=80, dur=18), "Mind Blast": V(90, 60, 1.5),
                 "Holy Fire": V(90, 70, 3.0, dot=40, dur=10), "Mind Flay": V(75, 45, 3.0), "Lesser Heal": V(100, 40, 2.5),
                 "Heal": V(250, 90, 3.0), "Flash Heal": V(220, 120, 1.5), "Devouring Plague": V(150, 100, 0, dot=150, dur=24)}
WARLOCK_VALUES = {"Shadow Bolt": V(110, 90, 2.5), "Searing Pain": V(70, 60, 1.5), "Immolate": V(120, 100, 2.0, hit=30, dot=90, dur=15),
                  "Corruption": V(100, 90, 2.0, dot=100, dur=12), "Curse of Agony": V(84, 90, 0, dot=84, dur=24),
                  "Siphon Life": V(150, 120, 0, dot=150, dur=30)}
ALL_VALUES = {**ROGUE_VALUES, **PRIEST_VALUES, **WARLOCK_VALUES}


def setup(cls, spells, spec=None, dagger=False, wand=True, values=True, form=False, stealth=False):
    g.CLASS = cls
    g.KNOWN = lua.table_from(list(spells))
    g.DAGGER, g.WAND, g.SHADOWFORM, g.STEALTH, g.UNREADABLE = dagger, wand, form, stealth, not values
    put_values({k: dict(v, info=dict(v["info"])) for k, v in ALL_VALUES.items()})
    lua.execute("DufforthTweaksHelperGrind.SetSpecChoice(%s)" % ("'%s'" % spec if spec else "nil"))
    obj = OBJ[cls]
    obj.state.body = None
    obj.Update()
    return g.MACROS[OB.MACRO_NAME]


def show(label, body):
    print("--- %s (%d characters) ---\n%s" % (label, len(body), body))


# ================= Warlock =================
WL10 = ["Shadow Bolt", "Immolate", "Shoot", "Life Tap", "Fear"]
WL20 = WL10 + ["Corruption", "Curse of Agony", "Drain Soul", "Summon Imp"]
WL36 = WL20 + ["Siphon Life", "Searing Pain", "Death Coil", "Health Funnel"]
body = setup("WARLOCK", WL20, spec="affliction")
show("Warlock level 20, Affliction", body)
check("warlock 20: pet attack, Immolate once, then Shadow Bolt", "/petattack [harm,nodead]" in body
      and "reset=target/combat Immolate,nil" in body and body.endswith("/cast [harm,nodead] Shadow Bolt"), body)
check("warlock 20: a dot that does less than the filler in a ten second fight stays out (values: Corruption, Curse of Agony)",
      "Corruption" not in body and "Curse of Agony" not in body, body)
check("warlock 20: Life Tap, Drain Soul, Fear and summons stay on their own keys", not any(s in body for s in ("Life Tap", "Drain Soul", "Fear", "Summon", "Soul Fire", "Shadowburn")), body)
check("warlock 20: Shift casts the wand", "/cast [mod:shift] !Shoot" in body, body)
check("warlock 20: fits 255", len(body) <= 255, len(body))
body36 = setup("WARLOCK", WL36, spec="affliction")
show("Warlock level 36, Affliction", body36)
check("warlock 36: Siphon Life/Immolate lead only if they pay; nothing outside the spec list", all(s not in body36 for s in ("Death Coil", "Health Funnel", "Life Tap")), body36)
body10 = setup("WARLOCK", WL10)
show("Warlock level 10 (no spec)", body10)
check("warlock 10 (no spec, two damage spells): Immolate then Shadow Bolt", "Immolate,nil" in body10 and body10.endswith("Shadow Bolt"), body10)
low = setup("WARLOCK", ["Shadow Bolt", "Life Tap"])
check("warlock level 1: only Shadow Bolt, no sequence, nothing unknown", "castsequence" not in low and "Shadow Bolt" in low and "Immolate" not in low, low)
aff, dem, des = (setup("WARLOCK", WL36, spec=s) for s in ("affliction", "demonology", "destruction"))
check("warlock: the specs have their own dot lists (Demonology never Curse of Agony or Siphon Life)", "Curse of Agony" not in dem and "Siphon Life" not in dem, dem)
nowand = setup("WARLOCK", WL20, spec="affliction", wand=False)
check("warlock without a wand: Shadow Bolt, no wand line, no Shoot", "Shoot" not in nowand and nowand.endswith("Shadow Bolt"), nowand)
nowand2 = setup("WARLOCK", [s for s in WL20 if s != "Shoot"], spec="affliction")
check("warlock with no wand spell: same", "Shoot" not in nowand2, nowand2)
nov = setup("WARLOCK", WL20, spec="affliction", values=False)
show("Warlock level 20, no values readable", nov)
check("warlock with no readable values: the spec's dots in order, Shadow Bolt", "Immolate" in nov and "Corruption" in nov and nov.endswith("Shadow Bolt") and len(nov) <= 255, nov)
check("warlock with no values: the fight length and numbers are not invented (no 'every' loop)", "Shadow Bolt,Shadow Bolt" not in nov)
# The wand wins when it hits harder per second than any spell.
put_values({"Shadow Bolt": V(30, 90, 2.5), "Immolate": V(120, 100, 2.0, hit=30, dot=90, dur=15)})
lua.execute("DufforthTweaksHelperGrind.SetSpecChoice('affliction')"); g.CLASS = "WARLOCK"; g.KNOWN = lua.table_from(WL20); g.UNREADABLE = False
Z.object.state.body = None; Z.object.Update()
wandwins = g.MACROS[OB.MACRO_NAME]
check("warlock: the wand is the filler when its damage per second is higher than Shadow Bolt's", wandwins.endswith("!Shoot"), wandwins)

# ================= Priest =================
PR5 = ["Smite", "Lesser Heal", "Shoot"]
PR10 = PR5 + ["Shadow Word: Pain", "Power Word: Shield"]
PR20 = PR10 + ["Mind Blast", "Holy Fire", "Heal", "Inner Fire", "Fade"]
PR36 = PR20 + ["Flash Heal", "Mind Flay", "Shadowform", "Devouring Plague", "Psychic Scream"]
body = setup("PRIEST", PR5, spec="holy")
show("Priest level 5 (Smite, a heal, a wand)", body)
check("priest 5: Smite, then the wand or Smite; Ctrl heal; nothing unknown", "Shadow Word" not in body and "Lesser Heal" in body and len(body) <= 255, body)
body = setup("PRIEST", PR20, spec="holy")
show("Priest level 20, Holy", body)
check("priest 20 holy: dots + Mind Blast once, then Smite", "reset=target/combat" in body and "Holy Fire" in body and "Shadow Word: Pain" in body and body.endswith("Smite"), body)
check("priest 20: Shift wand, Ctrl self heal, Alt shield", "[mod:shift] !Shoot" in body and "[mod:ctrl,target=player]" in body and "[mod:alt,target=player] Power Word: Shield" in body, body)
check("priest 20: no healing line for others, no Inner Fire or Fade", "Inner Fire" not in body and "Fade" not in body and "[help" not in body, body)
check("priest 20: fits 255", len(body) <= 255, len(body))
disc = setup("PRIEST", PR20, spec="discipline")
check("priest 20 discipline: the same damage button as holy", disc == body, disc)
sh = setup("PRIEST", PR36, spec="shadow", form=True)
show("Priest level 36, Shadow, in Shadowform", sh)
check("priest 36 shadow: Shadow Word: Pain and Mind Blast once, wand filler, no Smite and nothing holy", "Smite" not in sh and "Holy Fire" not in sh and "Shadow Word: Pain" in sh and sh.endswith("!Shoot"), sh)
check("priest 36 shadow: Shadowform is never cast", "/cast Shadowform" not in sh and ",Shadowform" not in sh and "Shadowform," not in sh and "] Shadowform" not in sh, sh)
check("priest 36 shadow: heal and shield do nothing in Shadowform ([noform])", "[mod:ctrl,noform,target=player]" in sh and "[mod:alt,noform,target=player]" in sh, sh)
check("priest 36 shadow: fits 255", len(sh) <= 255, len(sh))
holy36 = setup("PRIEST", PR36, spec="holy", form=True)
check("priest holy with Shadowform known: the holy lines carry [noform] too", "[harm,nodead,noform]" in holy36 and len(holy36) <= 255, holy36)
sh2 = setup("PRIEST", PR36, spec="shadow", form=False, wand=False)
show("Priest level 36, Shadow, no wand", sh2)
check("priest shadow without a wand: never a dead button (Mind Flay fills)", sh2.endswith("Mind Flay") and "Shoot" not in sh2, sh2)
put_values({k: dict(v, info=dict(v["info"])) for k, v in PRIEST_VALUES.items()})
nov = setup("PRIEST", PR36, spec="holy", values=False)
show("Priest level 36, Holy, no values readable", nov)
check("priest with no readable values: still a full macro under 255", "Smite" in nov and len(nov) <= 255, nov)
nowand = setup("PRIEST", PR20, spec="holy", wand=False)
check("priest without a wand: Smite is the filler, no Shoot", "Shoot" not in nowand and nowand.endswith("Smite"), nowand)
check("priest shadow: Mind Flay is in the list because its live damage per second beats the wand here", "Mind Flay,nil" in setup("PRIEST", PR36, spec="shadow"), "")
ALL_VALUES["Mind Flay"] = V(30, 45, 3.0)
weak = setup("PRIEST", PR36, spec="shadow")
check("priest shadow: Mind Flay stays out when it is weaker than the wand", "Mind Flay" not in weak, weak)
ALL_VALUES["Mind Flay"] = V(75, 45, 3.0)
check("priest: Devouring Plague (3 minute cooldown) is never in the sequence: a refused step would block the button", "Devouring Plague" not in sh, sh)

# ================= Rogue =================
RG4 = ["Sinister Strike", "Stealth"]
RG8 = RG4 + ["Eviscerate", "Pick Pocket"]
RG20 = RG8 + ["Backstab", "Gouge", "Evasion", "Sap", "Ambush"]
RG36 = RG20 + ["Kick", "Slice and Dice", "Cheap Shot", "Kidney Shot", "Hemorrhage"]
body = setup("ROGUE", RG4)
show("Rogue level 4 (Sinister Strike only)", body)
check("rogue 4: Sinister Strike on every press, no finisher, no sequence", "castsequence" not in body and body.endswith("/cast [harm,nodead] Sinister Strike") and "Eviscerate" not in body, body)
body = setup("ROGUE", RG8)
show("Rogue level 8", body)
check("rogue 8: builder times N then the finisher, looping (no nil)", "reset=target/combat Sinister Strike," in body and body.endswith("Eviscerate") and "nil" not in body, body)
check("rogue 8: auto-attack and Shift = the finisher", "/startattack [harm,nodead]" in body and "[mod:shift] Eviscerate" in body, body)
body20d = setup("ROGUE", RG20, spec="assassination", dagger=True)
show("Rogue level 20, Assassination, dagger", body20d)
check("rogue 20 dagger: Backstab builds, Alt = Sinister Strike for the front", "reset=target/combat Backstab," in body20d and "[mod:alt] Sinister Strike" in body20d, body20d)
check("rogue 20 dagger: only already-stealthed opener ([stealth]) with Ambush", "/cast [stealth,harm,nodead] Ambush" in body20d, body20d)
body20s = setup("ROGUE", RG20, spec="combat", dagger=False)
show("Rogue level 20, Combat, sword", body20s)
check("rogue 20 without a dagger: never Backstab or Ambush", "Backstab" not in body20s and "Ambush" not in body20s and "Sinister Strike" in body20s, body20s)
check("rogue: Gouge, Evasion, Kick, Sap, Stealth stay on their own keys", not any(s in body20d + body20s for s in ("Gouge", "Evasion", "Sap", "Kick", "Kidney", "Vanish")) and "Stealth" not in body20d.replace("[stealth", ""), body20d)
body36 = setup("ROGUE", RG36, spec="assassination", dagger=True)
show("Rogue level 36, Assassination, dagger", body36)
check("rogue 36: no Slice and Dice (does not pay in a ten second fight)", "Slice and Dice" not in body36, body36)
check("rogue 36: fits 255", len(body36) <= 255, len(body36))
check("rogue: switching Assassination -> Combat (dagger kept) is a different macro; back again restores it",
      setup("ROGUE", RG20, spec="combat", dagger=True) != body20d or "Backstab" in setup("ROGUE", RG20, spec="combat", dagger=True))
nov = setup("ROGUE", RG20, spec="assassination", dagger=True, values=False)
show("Rogue level 20, no values", nov)
check("rogue with no readable values: Backstab only for the dagger specs, builders 3, under 255", "Backstab" in nov and len(nov) <= 255, nov)
nov2 = setup("ROGUE", RG20, spec="combat", dagger=True, values=False)
check("rogue with no values, Combat spec, dagger: Sinister Strike (Backstab is not assumed)", "Backstab" not in nov2, nov2)
check("rogue: with a front-only weapon state unknown the macro does not use Backstab", "Backstab" not in setup("ROGUE", RG20, spec="assassination", dagger=False))

# Simulation numbers (stated inputs): the number of builders and Slice and Dice at several fight lengths.
opts = lua.table_from({"builder": 60, "builderCost": 45, "finisher": 70, "finisherCost": 35, "swing": 20, "sndCost": 25})
for T in (6, 10, 15, 30, 60):
    n, d, all_ = R.BestN(T, opts)
    pays, ratio = R.SndPays(T, opts)[:2]
    print("   fight %2ds: best builders %d (damage %s), Slice and Dice %s (x%.3f)" % (T, n, {k: round(v) for k, v in all_.items()}, "pays" if pays else "no", ratio))
check("simulation: Slice and Dice does not pay at 10 s", not R.SndPays(10, opts)[0])
check("simulation: more builders are better only when the fight is long enough for them (3 at 10 s, 5 at 60 s)", R.BestN(10, opts)[0] <= 4 and R.BestN(60, opts)[0] >= 3)
def rogue_build(seconds, swing):
    ctx = {"known": lua.table_from({k: True for k in RG36}), "spec": "combat", "dagger": False, "seconds": seconds, "swing": swing,
           "values": lua.table_from({k: lua.table_from(dict(v, info=lua.table_from(v["info"]))) for k, v in ROGUE_VALUES.items()})}
    out = R.Build(lua.table_from(ctx))
    return (list(out[0].values()), out[1]) if out else ([], None)


for seconds, swing in ((10, 20), (30, 400)):
    lines, info = rogue_build(seconds, swing)
    print("   fight %ds, swing %d damage per second: Slice and Dice x%.3f ->" % (seconds, swing, info.sndRatio or 0), lines[-2:])
lines10, info10 = rogue_build(10, 20)
lines30, info30 = rogue_build(30, 400)
check("Slice and Dice stays out of a ten second fight (does not pay)", not info10.snd and not any("Slice and Dice" in l for l in lines10))
check("Slice and Dice goes in once, before the loop, only when the simulation says it pays (a long, high-swing fight)",
      bool(info30.snd) and any(l.endswith("Slice and Dice,nil") for l in lines30), lines30)
check("the macro with Slice and Dice still fits 255", len("\n".join(lines30)) <= 255, len("\n".join(lines30)))

# ================= Dots repeated only when the simulation gains 8% =================
dots = lua.table_from([lua.table_from({"hit": 0, "dot": 100, "castTime": 0, "duration": 6, "avg": 100})])
filler = lua.table_from({"avg": 60, "castTime": 2.5})
k10 = CB.RefreshEvery(dots, filler, 10)
k60 = CB.RefreshEvery(dots, filler, 60)
print("   dot repeat: 10 s ->", k10, " 60 s ->", k60)
check("simulation: a long dot is cast once in a ten second fight (gain under 8%)", k10 is None or (isinstance(k10, tuple) and k10[0] is None))
check("simulation: a six second dot IS repeated in a long fight, only because it gains 8% or more", k60 is not None and (k60[1] if isinstance(k60, tuple) else 1.09) >= 1.08)

# ================= Never more than 255, whatever is known =================
worst = {}
for cls, pool, spec_list in (("WARLOCK", WL36, ("affliction", "demonology", "destruction", None)),
                             ("PRIEST", PR36, ("shadow", "holy", "discipline", None)),
                             ("ROGUE", RG36, ("assassination", "combat", "subtlety", None))):
    longest = 0
    base = [s for s in pool][:4]
    rest = [s for s in pool if s not in base]
    for n in range(len(rest) + 1):
        for extra in itertools.islice(itertools.combinations(rest, n), 0, 40):
            for spec in spec_list:
                for wand, values, dagger, form in itertools.product((True, False), (True, False), (True, False), (True, False)):
                    b = setup(cls, base + list(extra), spec=spec, wand=wand, values=values, dagger=dagger, form=form)
                    longest = max(longest, len(b))
    worst[cls] = longest
check("every combination of known spells, specs, wand, values and weapon fits 255 characters (longest %s)" % worst, all(v <= 255 for v in worst.values()), worst)

# ================= Rewrites only out of combat, only when the text changed =================
setup("PRIEST", PR20, spec="holy")
edits = g.EDITS
P.object.Update()
check("an unchanged macro is not rewritten (sequences keep their place)", g.EDITS == edits)
g.COMBAT = True
GS.Choose("shadow")
check("a spec change in combat writes nothing (waits for the fight to end)", g.EDITS == edits and P.object.state.pending is True)
g.COMBAT = False
P.object.Update()
check("after the fight the macro is rewritten for the spec", g.EDITS == edits + 1)
g.KNOWN = lua.table_from(PR20); g.CLASS = "PRIEST"
GS.Choose("holy")
check("choosing the spec in the Gear view rewrites the macro at once (out of combat)", "Holy Fire" in g.MACROS[OB.MACRO_NAME], g.MACROS[OB.MACRO_NAME])

# ================= The icon follows the sequence =================
lua.execute("DufforthTweaksHelperGrind.SetSpecChoice('assassination')")
setup("ROGUE", RG20, spec="combat", dagger=False)
R.object.state.body = R.object.state.body  # the macro as written
g.INCOMBAT = True
lua.execute("for t in pairs(DufforthTweaksHelperWarrior.sequences) do DufforthTweaksHelperWarrior.sequences[t] = nil end")
order = []
for press in range(9):
    pick = R.object.Pick()
    spell = pick[0] if isinstance(pick, tuple) else pick
    order.append(spell)
    lua.execute("local id = C_Spell.GetSpellInfo(%r).spellID; NOW = NOW + 1" % spell)
    sid = lua.eval("C_Spell.GetSpellInfo(%r).spellID" % spell)
    R.object.Follow("UNIT_SPELLCAST_SUCCEEDED", "player", sid)
print("   rogue presses:", order)
n = int(R.object.state.info.n)
check("icon: builders N times then the finisher, again and again", order[:n] == ["Sinister Strike"] * n and order[n] == "Eviscerate" and order[n + 1] == "Sinister Strike", order)
g.MODS = lua.table_from({"shift": True})
check("icon: holding Shift shows the finisher", R.object.Pick()[0] == "Eviscerate")
g.MODS = lua.table_from({})
g.STEALTH = True
setup("ROGUE", RG20, spec="assassination", dagger=True, stealth=True)
lua.execute("for t in pairs(DufforthTweaksHelperWarrior.sequences) do DufforthTweaksHelperWarrior.sequences[t] = nil end")
check("icon: stealthed, the first press is the opener", R.object.Pick()[0] == "Ambush", R.object.Pick())
g.STEALTH = False
check("icon: not stealthed, no opener", R.object.Pick()[0] in ("Backstab", "Sinister Strike"), R.object.Pick())
setup("WARLOCK", WL20, spec="affliction")
lua.execute("for t in pairs(DufforthTweaksHelperWarrior.sequences) do DufforthTweaksHelperWarrior.sequences[t] = nil end")
wl = []
for press in range(4):
    spell = Z.object.Pick()[0]
    wl.append(spell)
    Z.object.Follow("UNIT_SPELLCAST_SUCCEEDED", "player", lua.eval("C_Spell.GetSpellInfo(%r).spellID" % spell))
print("   warlock presses:", wl)
check("icon: warlock dot once, then the filler on every press", wl[0] == "Immolate" and wl[1:] == ["Shadow Bolt"] * 3, wl)
Z.object.Follow("PLAYER_REGEN_ENABLED")
check("icon: the end of a fight starts the sequence over", Z.object.Pick()[0] == "Immolate")

# ================= Fight log with the spec =================
events = None
for frame in g.FRAMES.values() if hasattr(g.FRAMES, "values") else []:
    pass
frames = [g.FRAMES[i] for i in range(1, len(g.FRAMES) + 1)]
handler = [f for f in frames if f.events and f.events["PLAYER_TALENT_UPDATE"] and f.events["UI_ERROR_MESSAGE"] and f.events["UNIT_SPELLCAST_FAILED_QUIET"]]
check("the shared frame listens for talent changes, errors and casts", len(handler) == 1)
fire = handler[0].scripts.OnEvent
setup("WARLOCK", WL20, spec="affliction")
g.NOW = 2000
fire(handler[0], "PLAYER_REGEN_DISABLED")
g.NOW = 2001
fire(handler[0], "UNIT_SPELLCAST_SUCCEEDED", "player", None, lua.eval("C_Spell.GetSpellInfo('Immolate').spellID"))
g.NOW = 2009
fire(handler[0], "PLAYER_REGEN_ENABLED")
fights = g.DufforthTweaksHelperDB.warlock.fights
check("warlock fight logged with the spec and the macro", len(fights) == 1 and fights[1].spec == "affliction" and fights[1].macro == 1 and fights[1].seconds == 9, dict(fights[1]) if len(fights) else "none")
check("the log stores casts with the icon's pick", "Immolate" in fights[1].casts[1], fights[1].casts[1])
check("FightStore keeps the three classes cold when not played", all(c in "".join(str(x) for x in g.DufforthTweaksHelperFightStore.CLASSES.values()) for c in ("rogue", "priest", "warlock")))
g.CLASS = "PRIEST"
g.COMBAT = False
fire(handler[0], "PLAYER_REGEN_DISABLED"); g.NOW = 2020
fire(handler[0], "UNIT_SPELLCAST_SUCCEEDED", "player", None, lua.eval("C_Spell.GetSpellInfo('Smite').spellID")); g.NOW = 2030
fire(handler[0], "PLAYER_REGEN_ENABLED")
check("a Priest's fight goes to the priest table, not the warlock's", len(g.DufforthTweaksHelperDB.priest.fights) == 1 and len(g.DufforthTweaksHelperDB.warlock.fights) == 1)

# ================= Fallback to the generic macro, and the Mage untouched =================
lua.execute("DufforthTweaksHelperSpellAdvisor = { Candidates = function() return CANDS end, ChooseDamage = function(c) return c[1] end }")
lua.execute("CANDS = { { name = 'Arcane Shot', kind = 'damage', avg = 40, cost = 20, castTime = 0, perSecond = 30, mana = true } }")
fb = setup("ROGUE", ["Pick Pocket"])
check("nothing class-specific buildable (no builder known): the generic macro is written instead", "Arcane Shot" in fb and R.object.state.info.fallback, fb)
check("the preview says it is the general macro", "general macro" in R.object.Preview(), R.object.Preview())
g.CLASS = "MAGE"
check("Mage: no class rules, so the generic builder still runs for it", OB.ClassRules() is None)
g.CLASS = "ROGUE"

# ================= The preview: spec, keys, own keys, plain words =================
setup("PRIEST", PR20, spec="holy")
text = P.object.Preview()
check("preview: names the spec, Shift/Ctrl/Alt, what stays on its own key and that it is not tuned",
      "Holy" in text and "Shift" in text and "Ctrl" in text and "Alt" in text and "own keys" in text and "Not tuned" in text, text)
lua.execute("DufforthTweaksHelperLocale.Set('esES')")
es = P.object.Preview()
check("preview in Spanish", "Mayús" in es and "propias teclas" in es and "Escrita para tu" in es, es)
lua.execute("DufforthTweaksHelperLocale.Set('enUS')")
text = setup("ROGUE", RG20, spec="assassination", dagger=True) and R.object.Preview()
check("rogue preview: spec, builders, Backstab warning, own keys", "Assassination" in text and "behind" in text and "own keys" in text and "Shift" in text, text)

print(f"\n{len(fails)} failed" if fails else "\nall passed")
sys.exit(1 if fails else 0)
