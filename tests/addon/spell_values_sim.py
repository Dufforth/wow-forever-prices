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

# ---- Advisor: overkill, mana, heals ----
def cands(rows):
    return lua.table_from([lua.table_from(r) for r in rows])

def dmg(name, avg, cost, cast, ready=True):
    return {"name": name, "kind": "damage", "avg": avg, "cost": cost, "castTime": cast, "perMana": avg / cost,
            "perSecond": avg / max(cast, 1.5), "ready": ready, "mana": True}

D = [dmg("Big", 400, 120, 3.0), dmg("Medium", 200, 50, 2.0), dmg("Cheap", 90, 20, 1.5)]
pick, why = A.ChooseDamage(cands(D), lua.table_from({"targetHealth": 150, "mana": 1000, "manaMax": 1000}))
check("advisor: a low target gets the cheapest spell that kills it (no overkill)", pick.name == "Medium" and why == "finish", (pick.name, why))
pick, why = A.ChooseDamage(cands(D), lua.table_from({"targetHealth": 80, "mana": 1000, "manaMax": 1000}))
check("advisor: an almost dead target gets the cheapest spell", pick.name == "Cheap" and why == "finish")
pick, why = A.ChooseDamage(cands(D), lua.table_from({"targetHealth": 2000, "mana": 1000, "manaMax": 1000}))
check("advisor: enough mana for the fight: the fastest damage", pick.name == "Big" and why == "fast", (pick.name, why))
pick, why = A.ChooseDamage(cands(D), lua.table_from({"targetHealth": 2000, "mana": 300, "manaMax": 1000}))
check("advisor: not enough mana for the fight: most damage per mana", pick.name == "Cheap" and why == "mana", (pick.name, why))
D2 = [dmg("Big", 400, 120, 3.0, ready=False), dmg("Cheap", 90, 20, 1.5)]
pick, why = A.ChooseDamage(cands(D2), lua.table_from({"targetHealth": 2000, "mana": 1000, "manaMax": 1000}))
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
check("advisor: when every heal overheals, the smallest", pick.name == "Mid" and why == "small")
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 950, "healthMax": 1000, "mana": 1000, "manaMax": 1000}))
check("advisor: a scratch needs no heal", pick is None)
pick, why = A.ChooseHeal(cands([]), lua.table_from({"inCombat": False, "health": 500, "healthMax": 1000, "mana": 0, "manaMax": 0}))
check("advisor: no heal known: eat", pick.eat and why == "eat")
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 300, "healthMax": 1000, "mana": 150, "manaMax": 1000}))
check("advisor: a heal that costs most of your mana: eat", pick.eat and why == "eat", (why,))
pick, why = A.ChooseHeal(cands(H), lua.table_from({"inCombat": False, "health": 1000, "healthMax": 1000, "mana": 200, "manaMax": 1000}))
check("advisor: full health, low mana: drink", pick.drink and why == "drink")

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
lines = list(OB.generic.BuildLines(best).values())
check("engine: caster macro, no melee start", lines == ["#showtooltip", "/cast [harm,nodead] Quick"], lines)
melee = lua.table_from({"name": "Sinister Strike", "mana": False})
check("engine: an energy or rage spell also starts the attack", "/startattack [harm,nodead]" in list(OB.generic.BuildLines(melee).values()))

# ---- Never a question mark (user, 2026-12-06: "should never show question mark Icon") ----
lua.execute('GetSpellTexture = function(x) if x == "Fake" then return "Interface\\\\Icons\\\\INV_Misc_QuestionMark" end if x == "Fireball" then return "Interface\\\\Icons\\\\Spell_Fire_FlameBolt" end end')
check("icon: no suggestion, no picture", A.Texture(None) is None)
check("icon: a question-mark texture is never shown", A.Texture(lua.table_from({"name": "Fake"})) is None)
check("icon: the game's question-mark file id is never shown", lua.eval("DufforthTweaksHelperSpellAdvisor.Texture({ name = 'X', spellID = 1 })") is None)
check("icon: a real spell shows its own picture", "FlameBolt" in str(A.Texture(lua.table_from({"name": "Fireball"}))))
check("icon: food and drink pictures", "Fork" in A.Texture(lua.table_from({"eat": True})) and "Drink" in A.Texture(lua.table_from({"drink": True})))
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
GetSpellInfo = function(id) local s = SPELLS[id]; if s then return s[1], s[2], "icon", s[3] end end
GetSpellDescription = function(id) return SPELLS[id] and SPELLS[id][5] end
GetSpellPowerCost = function(id) return { { type = 0, cost = SPELLS[id][4] } } end
GetSpellBonusDamage = function(school) return school == 5 and 100 or 20 end
GetSpellBonusHealing = function() return 50 end
GetSpellCritChance = function() return 10 end
UnitStat = function(_, i) return 0, i == 5 and 200 or 50 end
GetNumTalentTabs = function() return 1 end
GetNumTalents = function() return 1 end
GetTalentInfo = function() return "Piercing Ice", nil, 1, 1, 3, 3 end
DufforthTweaksHelperSpellCalc.TipLines = function() return { "Piercing Ice", "Rank 3/3", "Increases the damage done by your Frost spells by 6%.", "Next rank:", "by 9%." } end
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

print(f"\n{len(fails)} failed" if fails else "\nall passed")
sys.exit(1 if fails else 0)
