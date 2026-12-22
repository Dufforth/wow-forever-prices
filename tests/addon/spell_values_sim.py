"""Spell values on the action bar spells and the next-spell advisor, outside the game (user, 2026-12-06: "show me
the dmg of my spell right below the spell icon ... take into account the dmg modifiers ... my talents ... recommend
the spell that is most efficient ... avoid overkill or overhealing ... healing after a fight, not during the fight").

    python tests/addon/spell_values_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "menu_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "menu_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
for name in ("Core.lua", "OneButton.lua", "SpellCalc.lua", "SpellCalcLive.lua", "ActionBarValues.lua", "SpellAdvisor.lua",
             "SpellAdvisorUI.lua", "SpellValuesSettings.lua"):
    lua.execute(source(name))
g = lua.globals()
C, A, V = g.DufforthTweaksHelperSpellCalc, g.DufforthTweaksHelperSpellAdvisor, g.DufforthTweaksHelperSpellValues
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def near(a, b, tol=0.01):
    return a is not None and abs(a - b) <= tol


def parse(text, name=None):
    return C.ParseDescription(text, name)


# ---- Tooltip parsing (synthetic tooltips) ----
p = parse("Hurls a fiery ball that causes 14 to 22 Fire damage and an additional 2 Fire damage over 4 sec.")
check("parse: direct range, school and the part over time",
      p and p.kind == "damage" and p.min == 14 and p.max == 22 and p.dot == 2 and p.duration == 4 and p.school == "Fire",
      p and (p.kind, p.min, p.max, p.dot, p.duration, p.school))
p = parse("Heals a friendly target for 47 to 58.")
check("parse: a heal range", p and p.kind == "heal" and p.min == 47 and p.max == 58)
p = parse("A word of darkness that causes 30 Shadow damage over 18 sec.")
check("parse: damage over time only", p and p.kind == "damage" and p.dot == 30 and p.duration == 18 and not p.min)
p = parse("Heals the target of 45 damage over 15 sec.")
check("parse: a heal over time is a heal", p and p.kind == "heal" and p.dot == 45 and p.duration == 15)
p = parse("An instant strike that causes 3 damage in addition to your normal weapon damage.", "Sinister Strike")
check("parse: a weapon strike adds to the weapon", p and p.weapon == "melee" and p.min == 3 and p.weaponPct == 100)
p = parse("An instant shot that causes 13 additional Arcane damage.", "Arcane Shot")
check("parse: a shot with its own damage", p and not p.weapon and p.min == 13 and p.school == "Arcane")
p = parse("Sends a wave of fire out, causing 20 to 24 Fire damage to all enemies within 10 yards.")
check("parse: area damage is marked", p and p.aoe)
check("parse: a buff with no damage or heal shows nothing", parse("Increases armor by 30 for 30 min.") is None)
p = parse("|cffffffffCauses 1,234 Holy damage.|r")
check("parse: colours and thousands commas", p and p.min == 1234 and p.school == "Holy")

# ---- Coefficients (generic rule, unverified) ----
def coef(info, cast, level=None):
    return C.Coefficients(lua.table_from(info), cast, level)

d, o = coef({"min": 10, "max": 10, "kind": "damage", "school": "Frost"}, 3.0)
check("coefficient: 3 s cast = 3 / 3.5", near(d, 0.857, 0.001) and o == 0, (d, o))
d, o = coef({"min": 10, "max": 10, "kind": "damage", "school": "Fire"}, 0)
check("coefficient: an instant counts as 1.5 s", near(d, 0.4286, 0.001))
d, o = coef({"dot": 30, "duration": 18, "kind": "damage", "school": "Shadow"}, 0)
check("coefficient: over time = duration / 15, at most 1", near(o, 1.0) and d == 0)
d, o = coef({"min": 10, "max": 10, "dot": 2, "duration": 4, "kind": "damage", "school": "Fire"}, 3.5)
check("coefficient: hit + over time split", near(d, 0.789, 0.001) and near(o, 0.0561, 0.001), (d, o))
d, o = coef({"min": 10, "max": 10, "kind": "damage", "school": "Fire", "aoe": True}, 0)
check("coefficient: area spells a third", near(d, 0.1429, 0.001))
d, o = coef({"min": 10, "max": 10, "kind": "damage", "school": "Frost"}, 3.0, 10)
check("coefficient: spells learned under level 20 get less", near(d, 0.857 * 0.625, 0.002))
d, o = coef({"min": 3, "max": 3, "kind": "damage", "weapon": "melee", "school": "Physical"}, 0)
check("coefficient: weapon strikes get no spell power", d == 0 and o == 0)

# ---- Compute: bonus, talents, crit-weighted average ----
info = lua.table_from({"min": 100, "max": 120, "kind": "damage", "school": "Frost"})
r = C.Compute(info, lua.table_from({"power": 100, "crit": 0.1, "pct": 6, "castTime": 3, "cost": 50}))
hit = (110 + 100 * 3 / 3.5) * 1.06
check("compute: spell power times coefficient, then the talent %", near(r.hit, hit), (r.hit, hit))
check("compute: average with 10% crit at 1.5x", near(r.avg, hit * 1.05), (r.avg, hit * 1.05))
check("compute: per mana and per cast second", near(r.perMana, hit * 1.05 / 50) and near(r.perSecond, hit * 1.05 / 3))
r = C.Compute(info, lua.table_from({"power": 0, "crit": 0.2, "critBonusPct": 100, "castTime": 3}))
check("compute: a talent that doubles the crit bonus makes crits 2x", near(r.critMult, 2.0) and near(r.avg, 110 * 1.2))
winfo = lua.table_from({"min": 3, "max": 3, "kind": "damage", "weapon": "melee", "weaponPct": 100, "school": "Physical"})
r = C.Compute(winfo, lua.table_from({"weaponAvg": 50, "crit": 0.2}))
check("compute: weapon strike = weapon + flat, crits 2x", near(r.hit, 53) and near(r.avg, 53 * 1.2), (r.hit, r.avg))
check("short numbers", C.Short(950) == "950" and C.Short(1234) == "1.2k" and C.Short(12345) == "12k" and C.Short(2000) == "2k",
      (C.Short(950), C.Short(1234), C.Short(12345), C.Short(2000)))

# ---- Talents, read from their own tooltip text ----
def effects(text):
    return list(C.ParseTalentText(text).values())

e = effects("Rank 3/5 Increases the damage done by your Fire spells by 6%.")
check("talent: school damage %", len(e) == 1 and e[0].kind == "pct" and e[0].school == "Fire" and e[0].value == 6)
e = effects("Increases the critical strike damage bonus of your Frost spells by 60%.")
check("talent: crit bonus for a school", len(e) == 1 and e[0].kind == "crit" and e[0].school == "Frost" and e[0].value == 60)
e = effects("Increases the damage done by your Starfire, Moonfire and Wrath spells by 4%.")
check("talent: named spells", len(e) == 1 and list(e[0].spells.values()) == ["Starfire", "Moonfire", "Wrath"],
      e and e[0].spells and list(e[0].spells.values()))
e = effects("Increases the amount healed by your healing spells by 6%.")
check("talent: healing %", len(e) == 1 and e[0].heal and e[0].value == 6)
e = effects("Increases spell damage and healing by up to 15% of your total Spirit.")
check("talent: power from a stat", len(e) == 1 and e[0].kind == "stat" and e[0].stat == 5 and e[0].heal and e[0].damage)
e = effects("Increases your ranged weapon critical strike damage bonus by 18%.")
check("talent: ranged crit bonus", len(e) == 1 and e[0].kind == "crit" and e[0].ranged)
all_e = C.ParseTalentText("Increases the damage done by your Fire spells by 6%. Increases the critical strike damage bonus of your Frost spells by 60%. "
                          "Increases spell damage and healing by up to 15% of your total Spirit.")
fire = lua.table_from({"kind": "damage", "school": "Fire"})
pct, crit, power = C.TalentTotals(all_e, "Fireball", fire, lua.table_from({1: 0, 2: 0, 3: 0, 4: 0, 5: 200}))
check("talent totals: Fire gets its 6%, not the Frost crit; Spirit 200 gives +30 power", pct == 6 and crit == 0 and near(power, 30), (pct, crit, power))

# ---- Advisor: mana, heals ----
def cands(rows):
    return lua.table_from([lua.table_from(r) for r in rows])

def dmg(name, avg, cost, cast, ready=True):
    return {"name": name, "kind": "damage", "avg": avg, "cost": cost, "castTime": cast, "perMana": avg / cost,
            "perSecond": avg / max(cast, 1.5), "ready": ready, "mana": True}

D = [dmg("Big", 400, 120, 3.0), dmg("Medium", 200, 50, 2.0), dmg("Cheap", 90, 20, 1.5)]
pick, why = A.ChooseDamage(cands(D), lua.table_from({"mana": 1000, "manaMax": 1000}))
check("advisor: enough mana: the fastest damage (the target's health is hidden, so there is no kill pick)", pick.name == "Big" and why == "fast", (pick.name, why))
pick, why = A.ChooseDamage(cands(D), lua.table_from({"mana": 300, "manaMax": 1000}))
check("advisor: mana under 40%: most damage per mana", pick.name == "Cheap" and why == "mana", (pick.name, why))
D2 = [dmg("Big", 400, 120, 3.0, ready=False), dmg("Cheap", 90, 20, 1.5)]
pick, why = A.ChooseDamage(cands(D2), lua.table_from({"mana": 1000, "manaMax": 1000}))
check("advisor: a spell on cooldown is skipped", pick.name == "Cheap")

def heal(name, avg, cost):
    return {"name": name, "kind": "heal", "avg": avg, "cost": cost, "castTime": 2.5, "perMana": avg / cost, "ready": True, "mana": True}

H = [heal("Small", 250, 60), heal("Right", 330, 70), heal("Huge", 800, 200)]
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": True, "health": 300, "healthMax": 1000, "mana": 1000, "manaMax": 1000}))
check("advisor: no heals during a fight", pick is None and why == "combat")
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 670, "healthMax": 1000, "mana": 1000, "manaMax": 1000}))
check("advisor: after the fight, the best heal per mana that does not overheal", pick.name == "Right" and why == "heal", (pick and pick.name, why))
pick, why = A.ChooseHeal(cands([heal("Huge", 800, 200), heal("Mid", 500, 120)]),
                         lua.table_from({"inCombat": False, "health": 800, "healthMax": 1000, "mana": 1000, "manaMax": 1000}))
check("advisor: when every heal overheals, nothing (no wasted mana)", pick is None and why == "overheal")
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 950, "healthMax": 1000, "mana": 1000, "manaMax": 1000}))
check("advisor: a scratch needs no heal", pick is None)
pick, why = A.ChooseHeal(cands([]), lua.table_from({"inCombat": False, "health": 500, "healthMax": 1000, "mana": 0, "manaMax": 0}))
check("advisor: no heal known: nothing, never food (user: only spells that fit)", pick is None)
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 300, "healthMax": 1000, "mana": 150, "manaMax": 1000}))
check("advisor: low mana: still the heal that fits, never eat", pick.name == "Right" and why == "heal", (why,))
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 1000, "healthMax": 1000, "mana": 200, "manaMax": 1000}))
check("advisor: full health, low mana: nothing, never drink", pick is None)
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 1000, "healthMax": 1000}))
check("advisor: full health, mana unknown: no drink (user: 'recomending drik with full mana')", pick is None)

# ---- One switch for every class: moving the old saved settings (user, 2026-12-06: "merge it") ----
OB = g.DufforthTweaksHelperOneButton
migrate = lua.eval("""function(db) local o = {}; DufforthTweaksHelperOneButton.Migrate(db, o); return o.enabled, db end""")
on, _ = migrate(lua.eval("{ warrior = { enabled = false }, hunter = {} }"))
check("migration: on when any class helper was on (hunter had no switch = on)", on is True)
on, _ = migrate(lua.eval("{ warrior = { enabled = false }, druid = { enabled = false } }"))
check("migration: off when every saved class helper was off", on is False)
on, _ = migrate(lua.eval("{ spellValues = { advisor = false } }"))
check("migration: no class helper saved, the advisor's switch decides", on is False)
on, db = migrate(lua.eval("{ paladin = { hintPoint = { 'TOP', 'TOP', 5, -50 } } }"))
check("migration: the class icon's place moves to the one icon", db.spellValues.advisorPoint[3] == 5)
lua.execute("DufforthTweaksHelperDB.oneButton = nil; DufforthTweaksHelperDB.spellValues = { advisor = false, takeover = { HUNTER = true } }")
V.DB()
check("migration runs before the old advisor switch is dropped", OB.DB().enabled is False
      and lua.eval("DufforthTweaksHelperDB.spellValues.advisor") is None and lua.eval("DufforthTweaksHelperDB.spellValues.takeover") is None)
OB.DB().enabled = True

# ---- The generic rule for a class without its own (one engine for all) ----
lua.execute("CLASS_TOKEN = 'MAGE'; UnitClass = function() return 'Mage', CLASS_TOKEN end")
check("engine: a mage has no class rules, so the generic rule runs",
      lua.eval("DufforthTweaksHelperOneButton.ClassRules() == nil and DufforthTweaksHelperOneButton.Rules() == DufforthTweaksHelperOneButton.generic"))
best = OB.generic.Choose(cands([dmg("Slow", 300, 50, 3.0), dmg("Quick", 200, 40, 1.5, ready=False)]))
check("engine: the macro casts the most damage per second, cooldowns ignored between fights", best.name == "Quick", best and best.name)
opts = lambda: lua.table_from({"known": lua.table_from({}), "wand": False})
lines = list(OB.generic.Plan(cands([dmg("Quick", 200, 40, 1.5)]), opts()).values())
check("engine: caster macro, no melee start", lines == ["#showtooltip", "/cast [harm,nodead] Quick"], lines)
melee_lines = OB.generic.Plan(cands([dict(dmg("Sinister Strike", 100, 40, 0), mana=False)]), opts())
check("engine: an energy or rage spell also starts the attack", melee_lines is not None and "/startattack [harm,nodead]" in list(melee_lines.values()), melee_lines and list(melee_lines.values()))

# ---- Never a question mark (user, 2026-12-06: "should never show question mark Icon") ----
lua.execute('C_Spell = C_Spell or {}; C_Spell.GetSpellTexture = function(x) if x == "Fake" then return "Interface\\\\Icons\\\\INV_Misc_QuestionMark" end if x == "Fireball" then return "Interface\\\\Icons\\\\Spell_Fire_FlameBolt" end end')
check("icon: no suggestion, no picture", A.Texture(None) is None)
check("icon: a question-mark texture is never shown", A.Texture(lua.table_from({"name": "Fake"})) is None)
check("icon: the game's question-mark file id is never shown", lua.eval("DufforthTweaksHelperSpellAdvisor.Texture({ name = 'X', spellID = 1 })") is None)
check("icon: a real spell shows its own picture", "FlameBolt" in str(A.Texture(lua.table_from({"name": "Fireball"}))))
lua.execute("UnitExists = function() return false end; UnitAffectingCombat = function() return false end; UnitHealth = function() return 100 end; UnitHealthMax = function() return 100 end; UnitPower = function() return 100 end; UnitPowerMax = function() return 100 end")
A.Build()
A.SetUnlocked(False)  # locked in place, as in play
icon = g.DufforthTweaksHelperSpellAdvisorIcon
check("icon: nothing to suggest, it hides", icon.shown is False, icon.shown)
OB.DB().enabled = False
check("icon: the one switch off, nothing at all", A.Now() is None)
OB.DB().enabled = True
A.SetUnlocked(True)
check("icon: moving it shows a plain square, no question mark", icon.shown and "Question" not in str(icon.tex.texture), icon.tex.texture)
A.SetUnlocked(False)

# ---- Log per character ----
A.LogStart("Testchar-Realm", 10)
A.LogRec("Fireball", 10); A.LogCast("Fireball", 11); A.LogRec("Fire Blast", 12); A.LogCast("Frostbolt", 13)
entry = A.LogEnd(20, 12345)
check("log: casts and how many followed the advice", entry.total == 2 and entry.followed == 1 and entry.seconds == 10)
check("log: kept per character", lua.eval("#DufforthTweaksHelperDB.spellAdvisor['Testchar-Realm'].fights") == 1)
for i in range(105):
    A.LogStart("Testchar-Realm", 0); A.LogCast("Fireball", 0); A.LogEnd(1, 0)
check("log: last 100 fights kept", lua.eval("#DufforthTweaksHelperDB.spellAdvisor['Testchar-Realm'].fights") == 100)

# ---- Live: a mage with two spells on the bar ----
lua.execute(r"""
SPELLS = {
  [101] = { "Frostbolt", "Rank 3", 3000, 40, "Launches a bolt of frost at the enemy, causing 100 to 120 Frost damage and slowing movement speed by 40% for 5 sec." },
  [102] = { "Lesser Heal", "Rank 2", 2500, 45, "Heal your target for 71 to 85." },
}
C_Spell = C_Spell or {}
C_Spell.GetSpellInfo = function(id) local s = SPELLS[id]; if s then return { name = s[1], iconID = 1, castTime = s[3], spellID = id } end end
C_Spell.GetSpellName = function(id) local s = SPELLS[id]; return s and s[1] end
C_Spell.GetSpellDescription = function(id) return SPELLS[id] and SPELLS[id][5] end
C_Spell.GetSpellPowerCost = function(id) return { { type = 0, cost = SPELLS[id][4] } } end
GetSpellBonusDamage = function(school) return school == 5 and 100 or 20 end
GetSpellBonusHealing = function() return 50 end
GetSpellCritChance = function() return 10 end
UnitStat = function(_, i) return 0, i == 5 and 200 or 50 end
-- Talents as Forever's own talent window reads them: C_SpecializationInfo.GetTalentInfo({ specializationIndex, talentIndex })
-- and the tooltip from C_TooltipInfo.GetTalent(talentID). Only functions the catalog lists.
SECRET = -999
TALENT_RANK, TALENT_TEXT, TALENT_CALLS = 3, "Increases the damage done by your Frost spells by 6%.", 0
issecretvalue = function(v) return v == SECRET end
C_SpecializationInfo = { GetTalentInfo = function(q)
  TALENT_CALLS = TALENT_CALLS + 1
  if q.specializationIndex ~= 1 or q.talentIndex ~= 1 then return nil end
  return { talentID = 501, name = "Piercing Ice", rank = TALENT_RANK, maxRank = 3, spellID = 12952, tier = 1, column = 1 }
end }
C_TooltipInfo = { GetTalent = function(id)
  if id ~= 501 then return nil end
  return { lines = { { leftText = "Piercing Ice" }, { leftText = "Rank 3/3" }, { leftText = TALENT_TEXT }, { leftText = "Next rank:" }, { leftText = "by 9%." } } }
end }
assert(GetNumTalentTabs == nil and GetNumTalents == nil and GetTalentInfo == nil)
SLOTS = { [1] = 101, [2] = 102 }
GetActionInfo = function(slot) if SLOTS[slot] then return "spell", SLOTS[slot] end end
for i = 1, 3 do local b = CreateFrame("CheckButton", "ActionButton" .. i); b.action = i end
""")
V.Refresh()
labels = lua.eval("function(i) local fs = DufforthTweaksHelperSpellValues.labels[_G['ActionButton' .. i]]; return fs and fs.text, fs and fs.shown end")
frost = (110 + 100 * 3 / 3.5 * 0.95) * 1.06 * 1.05
t1, s1 = labels(1)
check("bar: Frostbolt shows its expected damage with Frost power, Piercing Ice and crit", t1 == C.Short(frost) and s1, (t1, C.Short(frost)))
t2, s2 = labels(2)
healv = (78 + 50 * 2.5 / 3.5) * 1.05
check("bar: Lesser Heal shows its heal (healing power, no Frost talent)", t2 == C.Short(healv), (t2, C.Short(healv)))
t3, s3 = labels(3)
check("bar: an empty slot shows nothing", not s3)
lua.execute("DufforthTweaksHelperSpellValues.DB().show = false")
V.Refresh()
check("settings: off really hides", labels(1)[1] is not None and lua.eval("DufforthTweaksHelperSpellValues.labels[ActionButton1].shown") is False)
lua.execute("DufforthTweaksHelperSpellValues.DB().show = true")
check("settings: defaults are 10 pt, inside the button at the bottom",
      lua.eval("DufforthTweaksHelperSpellValues.DB().size") == 10 and lua.eval("DufforthTweaksHelperSpellValues.DB().position") == "inside")

# ---- Talents read with the functions Forever has (user, 2026-12-11), before and after numbers ----
def talent_value(spell, rank=3, text=None, secret_rank=False, secret_text=False, missing=False):
    lua.execute("TALENT_RANK = %s; TALENT_TEXT = %s" % ("SECRET" if secret_rank else rank, '"Increases the damage done by your Frost spells by 6%."' if text is None else '"%s"' % text))
    if secret_text:
        lua.execute("TALENT_TEXT = SECRET")
    if missing:
        lua.execute("SAVED_CSI = C_SpecializationInfo; C_SpecializationInfo = nil")
    lua.execute("DufforthTweaksHelperSpellCalc.Forget()")
    v = lua.eval("DufforthTweaksHelperSpellCalc.Value(%d)" % spell)
    if missing:
        lua.execute("C_SpecializationInfo = SAVED_CSI")
    return v

def hover_text(v):
    return " | ".join(f"{row[1]} {row[2]}" for row in lua.eval("DufforthTweaksHelperSpellCalc.HoverLines").__call__(v).values())

before = talent_value(101, rank=0)
after = talent_value(101, rank=3)
heal_before = talent_value(102, rank=0)
heal_after = talent_value(102, rank=3)
print(f"   Frostbolt, no talent {before.avg:.2f} -> with Piercing Ice (+6% Frost) {after.avg:.2f};  Lesser Heal, no talent {heal_before.avg:.2f} -> with it {heal_after.avg:.2f}")
check("talents (Forever API): a rank-3 Frost talent raises Frostbolt by 6%", near(after.avg / before.avg, 1.06), (before.avg, after.avg))
check("talents (Forever API): the same talent does not touch a heal", near(heal_after.avg, heal_before.avg))
check("talents: rank 0 gives no bonus and no warning", before.talentUnread in (None, False) and "talents" not in hover_text(before).lower().replace("from talents", ""))
check("talents: a read value says nothing about unreadable talents", after.talentUnread in (None, False))
secret = talent_value(101, secret_rank=True)
check("talents: a secret rank -> the value without the bonus (never a guess)", near(secret.avg, before.avg), (secret.avg, before.avg))
check("talents: a secret rank -> the hover says the bonus is missing", secret.talentUnread and "Talent bonuses not included" in hover_text(secret), hover_text(secret))
secret_t = talent_value(101, secret_text=True)
check("talents: a secret tooltip -> without the bonus, and the hover says so", near(secret_t.avg, before.avg) and secret_t.talentUnread and "Talent bonuses not included" in hover_text(secret_t))
gone = talent_value(101, missing=True)
check("talents: no talent function on this client -> without the bonus, and the hover says so", near(gone.avg, before.avg) and gone.talentUnread and "Talent bonuses not included" in hover_text(gone))
# Cached: reading the value again (every redraw) does not ask the game for talents again; a talent change does.
lua.execute("TALENT_RANK = 3; DufforthTweaksHelperSpellCalc.Forget()")
lua.eval("DufforthTweaksHelperSpellCalc.Value(101)")
lua.execute("TALENT_CALLS = 0")
for _ in range(20):
    lua.eval("DufforthTweaksHelperSpellCalc.Value(101)")
    lua.eval("DufforthTweaksHelperSpellCalc.Value(102)")
check("talents: cached, no talent call per redraw", lua.eval("TALENT_CALLS") == 0, lua.eval("TALENT_CALLS"))
lua.execute("DufforthTweaksHelperSpellCalc.Invalidate(true)")
lua.eval("DufforthTweaksHelperSpellCalc.Value(101)")
check("talents: a talent change reads them again", lua.eval("TALENT_CALLS") > 0)
lua.execute("DufforthTweaksHelperSpellCalc.Forget()")

# ---- The number sits inside the button, bottom centre (user: "it should be inside the spell icon mid buttom part") ----
pt = lua.eval("DufforthTweaksHelperSpellValues.labels[ActionButton1].point")
check("label: anchored to the button's own bottom, inside it", pt[1] == "BOTTOM" and lua.eval("rawequal(DufforthTweaksHelperSpellValues.labels[ActionButton1].point[2], ActionButton1)")
      and pt[3] == "BOTTOM" and pt[5] > 0, list(pt.values()))
check("label: a dark band behind it, so it reads on any icon", lua.eval("rawget(DufforthTweaksHelperSpellValues.labels[ActionButton1], 'dthBand') ~= nil"))
check("label: size clamped to the button (16 pt on a 32 px ElvUI button -> 10)", V.FitSize(16, 32) == 10 and V.FitSize(10, 36) == 10 and V.FitSize(10, None) == 10)
lua.execute("DufforthTweaksHelperDB.spellValues.position = 'under'; DufforthTweaksHelperDB.spellValues.insideV2 = nil")
check("label: a saved 'under the icon' from 4.38.0 moves inside once", lua.eval("DufforthTweaksHelperSpellValues.DB().position") == "inside")
lua.execute("DufforthTweaksHelperDB.spellValues.position = 'under'; DufforthTweaksHelperSpellValues.Restyle()")
pt = lua.eval("DufforthTweaksHelperSpellValues.labels[ActionButton1].point")
check("label: choosing 'under' again later is kept", pt[1] == "TOP" and pt[3] == "BOTTOM")
lua.execute("DufforthTweaksHelperDB.spellValues.position = 'inside'; DufforthTweaksHelperSpellValues.Restyle()")
lua.execute("UNDER = CreateFrame('Frame'); DufforthTweaksHelperSpellValues:BuildSettings(UNDER)")
n = len(list(lua.eval("UNDER.children").values()))
check("settings: the view builds, with no class list", n >= 6 and "Warrior" not in lua.eval("(function() local o = {} for _, c in ipairs(UNDER.children) do o[#o + 1] = tostring(rawget(c, 'text')) end return table.concat(o, ' ') end)()"), n)

# The colour picker is opened through its own function only; nothing is written on it (R27).
lua.execute("""
PICKER = {}
ColorPickerFrame = setmetatable({}, { __newindex = function(_, k) PICKER.wrote = k end, __index = { SetupColorPickerAndShow = function(_, info) PICKER.info = info end, GetColorRGB = function() return 0.1, 0.2, 0.3 end } })
for _, c in ipairs(UNDER.children) do if rawget(c, "tex") and c.scripts and c.scripts.OnClick then SWATCH = SWATCH or c end end
if SWATCH then SWATCH.scripts.OnClick(SWATCH) end
""")
check("colour picker: opens with its own function, no fields written", lua.eval("PICKER.info ~= nil and PICKER.info.swatchFunc ~= nil and PICKER.wrote == nil"), lua.eval("tostring(SWATCH) .. ' ' .. tostring(PICKER.wrote)"))
lua.execute("PICKER = {}; getmetatable(ColorPickerFrame).__index.SetupColorPickerAndShow = nil; pcall(SWATCH.scripts.OnClick, SWATCH)")
check("colour picker: without that function nothing is written either", lua.eval("PICKER.wrote == nil"), lua.eval("tostring(PICKER.wrote)"))

# ---- Weapon abilities: every tooltip phrasing (user, 2026-12-08: "my holy strike said only do 4 damage where is
# the weapon dmg? this for all spells weapon damage based should be reviwed") ----
WEAPON_CASES = [
    # name, tooltip, weapon kind, % of weapon, flat bonus
    ("Holy Strike", "Strikes the target for weapon damage plus 4 Holy damage.", "melee", 100, 4),
    ("Holy Strike", "A holy strike that causes 4 additional Holy damage.", "melee", 100, 4),
    ("Holy Strike", "An instant strike that causes 43.2% weapon damage plus an additional 14 to 18 as Holy damage.", "melee", 43.2, 14),
    ("Heroic Strike", "A strong attack that increases melee damage by 11 and causes a high amount of threat.", "melee", 100, 11),
    ("Raptor Strike", "A strong attack that increases melee damage by 5.", "melee", 100, 5),
    ("Sinister Strike", "An instant strike that causes 3 damage in addition to your normal weapon damage.", "melee", 100, 3),
    ("Mortal Strike", "A vicious strike that deals weapon damage plus 85 and wounds the target.", "melee", 100, 85),
    ("Overpower", "Instantly overpower the enemy, causing weapon damage plus 5.", "melee", 100, 5),
    ("Slam", "Slams the opponent, causing weapon damage plus 32.", "melee", 100, 32),
    ("Cleave", "A sweeping attack that does your weapon damage plus 5 to the target and his nearest ally.", "melee", 100, 5),
    ("Crusader Strike", "An instant strike that causes 110% weapon damage.", "melee", 110, 0),
    ("Backstab", "Backstab the target, causing 150% weapon damage plus 15 to the target.", "melee", 150, 15),
    ("Ambush", "Ambush the target, causing 250% of weapon damage plus 70 to the target.", "melee", 250, 70),
    ("Shred", "Shred the target, causing 225% damage plus 54 to the target.", "melee", 225, 54),
    ("Whirlwind", "In a whirlwind of steel you attack up to 4 enemies within 8 yards, causing weapon damage from your main hand to each enemy.", "melee", 100, 0),
    ("Maul", "Increases the druid's next attack by 18 damage.", "melee", 100, 18),
    ("Aimed Shot", "An aimed shot that increases ranged damage by 70.", "ranged", 100, 70),
    ("Steady Shot", "A steady shot that causes ranged weapon damage plus 30.", "ranged", 100, 30),
    ("Multi-Shot", "Fires several missiles, hitting 3 targets for an additional 30 damage.", "ranged", 100, 30),
    ("Auto Shot", "Automatically shoots the target until cancelled.", "ranged", 100, 0),
]
for name, text, kind, pct, flat in WEAPON_CASES:
    p = parse(text, name)
    ok = p is not None and p.weapon == kind and p.weaponPct == pct and p.min == flat and p.kind == "damage"
    check(f"weapon tooltip: {name} -> {kind} {pct}% + {flat}  ({text[:40]}...)", ok,
          p and (p.weapon, p.weaponPct, p.min, p.kind))
p = parse("Maims the enemy, causing 5 damage and slowing the enemy for 15 sec.", "Hamstring")
check("weapon tooltip: Hamstring's flat 5 is not a weapon hit", p and not p.weapon and p.min == 5)
p = parse("An instant shot that causes 13 additional Arcane damage.", "Arcane Shot")
check("weapon tooltip: Arcane Shot stays a spell hit", p and not p.weapon)
p = parse("Strikes the target for weapon damage plus 10 Holy damage. Damage increased by spell power.", "Holy Strike")
check("weapon tooltip: a holy bonus that scales with spell power is marked", p and p.weapon and p.bonusSpellPower and p.bonusSchool == "Holy")
r = C.Compute(p, lua.table_from({"weaponAvg": 25, "bonusPower": 35, "crit": 0}))
check("compute: spell power on the holy part uses the 1.5/3.5 coefficient (unverified)", near(r.hit, 25 + 10 + 35 * 1.5 / 3.5) and near(r.coefDirect, 1.5 / 3.5), (r.hit, r.coefDirect))
p = parse("Shred the target, causing 225% damage plus 54 to the target.", "Shred")
r = C.Compute(p, lua.table_from({"weaponAvg": 40, "crit": 0}))
check("compute: % of weapon plus flat (Shred 225% of 40 + 54 = 144)", near(r.hit, 144) and near(r.weaponPart, 90) and near(r.bonusPart, 54), (r.hit,))

# Live: Holy Strike with a 20-30 weapon shows about 29, not 4.
lua.execute(r"""
SPELLS[103] = { "Holy Strike", "Rank 4", 0, 0, "A holy strike that causes 4 additional Holy damage." }
SPELLS[104] = { "Auto Shot", "", 0, 0, "Automatically shoots the target until cancelled." }
C_Spell.GetSpellPowerCost = function(id) local s = SPELLS[id]; if s and s[4] > 0 then return { { type = 0, cost = s[4] } } end return {} end
UnitDamage = function() return 20, 30 end
UnitRangedDamage = function() return 2.8, 40, 50 end
GetCritChance = function() return 0 end
GetRangedCritChance = function() return 0 end
C_SpecializationInfo = { GetTalentInfo = function() return nil end }
SLOTS[3] = 103
for i = 4, 6 do local b = CreateFrame("CheckButton", "ActionButton" .. i); b.action = i end
SLOTS[4] = 104
DufforthTweaksHelperSpellCalc.Forget()
""")
V.Refresh()
t, _ = labels(3)
check("bar: Holy Strike with a 20-30 weapon shows 29 (weapon 25 + 4), not 4", t == "29", t)
t, _ = labels(4)
check("bar: Auto Shot shows the ranged weapon's average (45)", t == "45", t)
check("tooltip text kept for checking the phrasing later",
      lua.eval("DufforthTweaksHelperDB.spellValues.tooltips['Holy Strike']") == "A holy strike that causes 4 additional Holy damage.")
hs = C.Value(103)
hl = [list(x.values()) for x in C.HoverLines(hs).values()]
check("hover: Holy Strike shows weapon hit + bonus", ["Weapon hit + bonus", "25 + 4"] in hl, hl)
lua.execute("UnitDamage = function() return SECRET, SECRET end; issecretvalue = function(v) return v == SECRET end; SECRET = {}")
C.Invalidate(False)
check("weapon damage hidden in combat: the last value read is kept (still 29)", near(C.Value(103).hit, 29), C.Value(103).hit)

# ---- Advisor: what shows in a fight and after it (user: "why im not seeing wich spell or skill i should use to not
# over kill where is the healing recomendation?") ----
lua.execute(r"""
SPELLS[105] = { "Exorcism", "Rank 2", 0, 85, "Causes 90 to 102 Holy damage to an Undead or Demon target." }
SPELLS[106] = { "Holy Light", "Rank 4", 2500, 110, "Heals a friendly target for 210 to 250." }
SLOTS[5], SLOTS[6] = 105, 106
SLOTS[1], SLOTS[2], SLOTS[4] = nil, nil, nil
GetSpellBonusDamage = function() return 0 end
GetSpellBonusHealing = function() return 0 end
GetSpellCritChance = function() return 0 end
UnitDamage = function() return 20, 30 end
DufforthTweaksHelperSpellCalc.Forget(); DufforthTweaksHelperSpellCalc.lastMelee = nil
CLASS_TOKEN = 'PALADIN'
DufforthTweaksHelperOneButton.Register('PALADIN', { pick = function() return 'Exorcism', true, nil end,
    prompt = function() return nil end, notes = function() return nil end })
HP = { player = { 1000, 1000 }, target = { 500, 500 } }
INCOMBAT = true
UnitExists = function(u) return u == 'player' or u == 'target' end
UnitCanAttack = function() return true end
UnitIsDead = function() return false end
UnitIsPlayer = function() return false end
UnitName = function(u) return u == 'target' and 'Mottled Boar' or 'Testchar' end
UnitLevel = function() return 10 end
UnitAffectingCombat = function() return INCOMBAT end
UnitHealth = function(u) return HP[u][1] end
UnitHealthMax = function(u) return HP[u][2] end
UnitHealthPercent = nil
UnitPower = function() return 1000 end
UnitPowerMax = function() return 1000 end
C_Spell.IsSpellUsable = function() return true, false end
""")
now = lua.eval("function() local p, why, c, note = DufforthTweaksHelperSpellAdvisor.Now(); return p and p.name, why, note end")
name, why, _ = now()
check("fight, target full: the DTH Button's next press shows", (name, why) == ("Exorcism", "button"), (name, why))
lua.execute("HP.target = { 20, 500 }")
name, why, _ = now()
check("fight, target at 20 health: no kill pick any more, the button still shows (health is hidden in a fight)",
      (name, why) == ("Exorcism", "button"), (name, why))
check("the advisor no longer reads or stores the target's health", lua.eval("DufforthTweaksHelperSpellAdvisor.TargetHealth == nil and DufforthTweaksHelperSpellAdvisor.HealthNote == nil and DufforthTweaksHelperSpellAdvisor.LearnKill == nil"))

ev = lua.eval("function(e) local f = DufforthTweaksHelperSpellAdvisor.events; f.scripts.OnEvent(f, e) end")
lua.execute("INCOMBAT = false; HP.player = { 600, 1000 }; UnitCanAttack = function() return false end")
ev("PLAYER_REGEN_ENABLED")
name, why, _ = now()
check("after the fight with 40% health missing: the heal shows", (name, why) == ("Holy Light", "heal"), (name, why))
lua.execute("UnitCanAttack = function() return true end; HP.target = { 500, 500 }; UnitName = function(u) return u == 'target' and 'Mottled Boar' or 'Testchar' end")
name, why, _ = now()
check("after the fight, a new enemy targeted but no fight yet: the heal still shows first", why == "heal", (name, why))
lua.execute("HP.player = { 950, 1000 }")
name, why, _ = now()
check("5% missing after the fight, every heal would overheal: no heal, the next attack shows, never food or drink", why == "button" and lua.eval("DufforthTweaksHelperSpellAdvisor.recovering") is True, (name, why))
lua.execute("HP.player = { 1000, 1000 }")
name, why, _ = now()
check("full again: the heal clears and the button comes back", why == "button" and lua.eval("DufforthTweaksHelperSpellAdvisor.recovering") is False, (name, why))
lua.execute("HP.player = { 950, 1000 }")
name, why, _ = now()
check("a scratch later (not right after a fight): no heal", why == "button", (name, why))
lua.execute("HP.player = { 500, 1000 }; INCOMBAT = true")
ev("PLAYER_REGEN_DISABLED")
name, why, _ = now()
check("a new fight starts: no heal in combat", why != "heal" and lua.eval("DufforthTweaksHelperSpellAdvisor.recovering") is False, (name, why))

# Visibility: the icon shows the pick, with its name and a hover.
lua.execute("INCOMBAT = false; HP.player = { 500, 1000 }; UnitCanAttack = function() return false end; C_Spell.GetSpellTexture = function(id) if id == 106 then return 135920 end end")
ev("PLAYER_REGEN_ENABLED")
A.Update()
check("icon: shown after the fight with the heal's name", icon.shown and "Holy Light" in str(icon.spell.text), (icon.shown, icon.spell.text))
lua.execute("ADVHOVER = {}; GameTooltip = CreateFrame('GameTooltip', 'GameTooltip'); GameTooltip.AddLine = function(_, t) ADVHOVER[#ADVHOVER + 1] = t end; GameTooltip.SetOwner = function() end")
A.ShowHover(icon)
hover = list(lua.eval("ADVHOVER").values())
check("icon hover: says it never casts and explains after-fight healing", any("never casts" in str(x) for x in hover) and any("no overheal" in str(x) for x in hover), hover)
OB.DB().enabled = False
A.Update()
check("icon: the one switch off hides it", icon.shown is False)
OB.DB().enabled = True

# ---- Advice log: target health, overkill and heals can be checked afterwards (user's play check: "no target
# health, overkill or heal rows in the log") ----
lua.execute(r"""
NOW = 100; GetTime = function() return NOW end
DufforthTweaksHelper.CharacterKey = function() return "Testchar-Realm" end
DufforthTweaksHelperDB.spellAdvisor = {}
DufforthTweaksHelperSpellAdvisor.ForgetLastEvent()
UnitCanAttack = function() return true end; UnitIsDead = function() return false end
UnitName = function(u) return u == 'target' and 'Mottled Boar' or 'Testchar' end
HP.player = { 1000, 1000 }; HP.target = { 20, 500 }; INCOMBAT = true
""")
EVENTS = "DufforthTweaksHelperDB.spellAdvisor['Testchar-Realm'].events"
cast = lua.eval("function(id) local f = DufforthTweaksHelperSpellAdvisor.events; f.scripts.OnEvent(f, 'UNIT_SPELLCAST_SUCCEEDED', 'player', 'g', id) end")
ev("PLAYER_REGEN_DISABLED")
lua.execute("NOW = 104")
A.Update()
row = lua.eval(EVENTS + "[#" + EVENTS + "]")
check("log: a fight row has the time, spell, value and why",
      row.k == "D" and row.t == 4 and row.s == "Exorcism" and row.w == "button" and row.p is None and row.e is None, row and dict(row.items()))
A.Update()
check("log: the same suggestion is one row, not one per tick", lua.eval("#" + EVENTS) == 1)
cast(103)
check("log: what you cast is attached", row.c == "Holy Strike")
lua.execute("NOW = 106")

lua.execute("INCOMBAT = false; HP.player = { 600, 1000 }; UnitCanAttack = function() return false end; NOW = 110")
ev("PLAYER_REGEN_ENABLED")
lua.execute("NOW = 112")
A.Update()
row = lua.eval(EVENTS + "[#" + EVENTS + "]")
check("log: after the fight, the heal row has missing health, the heal and its value",
      row.k == "H" and row.t == 2 and row.m == 400 and row.s == "Holy Light" and row.v == 230, dict(row.items()))
cast(106)
lua.execute("HP.player = { 830, 1000 }; NOW = 113.5")
A.CheckPending(113.5)
check("log: you followed it; it restored 230 with no overheal", row.c == "Holy Light" and row.f == 1 and row.h == 230 and row.o == 0, dict(row.items()))
for i in range(700):
    A.LogSuggest("Testchar-Realm", lua.table_from({"k": "D", "s": "S%d" % i}))
check("log: a ring buffer, the last 600 rows", lua.eval("#" + EVENTS) == 600)

# ---- Seen in your fights: the shown value checked against the game's damage meter ----
lua.execute(r"""
Enum = Enum or {}; Enum.DamageMeterSessionType = { Current = 1 }; Enum.DamageMeterType = { DamageDone = 1 }
UnitGUID = function() return "Player-1" end
C_DamageMeter = { GetCombatSessionSourceFromType = function() return { combatSpells = {
    { spellID = 103, totalAmount = 190 }, { spellID = 105, totalAmount = 96 } } } end }
""")
check("meter: damage per spell name after the fight", dict(A.MeterDamage().items()) == {"Holy Strike": 190, "Exorcism": 96})
A.LogStart("Testchar-Realm", 0)
A.LogCast("Holy Strike", 1, 27); A.LogCast("Holy Strike", 3, 27)
entry = A.LogEnd(5, 0, A.MeterDamage(), 180)
real, shown, n = A.Seen("Testchar-Realm", "Holy Strike")
check("seen: Holy Strike really did 95 per cast against 27 shown (2 casts)", near(real, 95) and near(shown, 27) and n == 2, (real, shown, n))
check("seen: the fight keeps your weapon's average hit", entry.melee == 180)
hl = [list(x.values()) for x in C.HoverLines(C.Value(103)).values()]
check("hover: the measured value and how far off the shown one is",
      ["Seen in your fights (per cast)", "95  (2)"] in hl and any(x[0] == "Shown value is off by" for x in hl), hl)

print(f"\n{len(fails)} failed" if fails else "\nall passed")
sys.exit(1 if fails else 0)
