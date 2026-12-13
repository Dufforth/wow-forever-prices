"""Gear advice outside the game: who can wear what, points per class, which slot an upgrade replaces,
quest rewards for your level, and a whole run with made-up game data."""
import sys
from pathlib import Path

import lupa.lua51 as L
from parts import expand

ADDON = Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper"
lua = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
lua.execute("CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end")
for name in expand(("GrindData.lua", "Grind.lua")) + ["ConsumablesData.lua", "Consumables.lua", "ZoneData.lua", "GearData.lua", "GearSpec.lua", "Gear.lua"]:
    lua.execute((ADDON / name).read_text(encoding="utf-8"))
lua.execute("G = DufforthTweaksHelperGear")
failed = False


def check(label, cond, detail=""):
    global failed
    print(("PASS " if cond else "FAIL ") + label + (f"   [{detail}]" if detail != "" else ""))
    if not cond:
        failed = True


# Who can wear what (4 armor, 2 weapon).
check("warrior at 26: mail yes, plate not yet", lua.eval("G.CanWear('WARRIOR', 26, 4, 3)") and not lua.eval("G.CanWear('WARRIOR', 26, 4, 4)"))
check("warrior at 40: plate", lua.eval("G.CanWear('WARRIOR', 40, 4, 4)"))
check("mage: cloth only, wands yes, swords one-handed yes, maces no",
      lua.eval("G.CanWear('MAGE', 30, 4, 1)") and not lua.eval("G.CanWear('MAGE', 30, 4, 2)") and lua.eval("G.CanWear('MAGE', 30, 2, 19)")
      and lua.eval("G.CanWear('MAGE', 30, 2, 7)") and not lua.eval("G.CanWear('MAGE', 30, 2, 4)"))
check("rogue: no shields", not lua.eval("G.CanWear('ROGUE', 30, 4, 6)"))

# Points.
lua.execute("""
S = G.Normalize({ ITEM_MOD_STRENGTH_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 5, RESISTANCE0_NAME = 100, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10, SOMETHING_ELSE = 3 })
""")
check("stats: the game's names become the advice's", lua.eval("S.str") == 10 and lua.eval("S.armor") == 100 and lua.eval("S.dps") == 10 and lua.eval("S.SOMETHING_ELSE") is None)
war = lua.eval("G.Score(S, 'WARRIOR')")
check("warrior points: Strength 1, Stamina 0.3, armor 0.02, damage per second x 14 attack power x 0.5", abs(war - (10 + 1.5 + 2 + 70)) < 1e-9, war)
check("a mage gets nothing from Strength or weapon damage", lua.eval("G.Score(G.Normalize({ ITEM_MOD_STRENGTH_SHORT = 10, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }), 'MAGE')") == 0)

# Which slot an upgrade replaces.
lua.execute("""
EQ = { [11] = { score = 10, name = "Good Ring" }, [12] = { score = 4, name = "Weak Ring" },
       [16] = { score = 50, name = "One-hander", inv = 13 }, [17] = { score = 20, name = "Shield", inv = 14 },
       [5] = { score = 30, name = "Old Chest" } }
C = {
  { id = 1, inv = 11, score = 8, source = "auction", price = 100 },   -- ring: beats the weak one by 4
  { id = 2, inv = 17, score = 80, source = "auction", price = 100 },  -- two-hander: you use a one-hander
  { id = 3, inv = 13, score = 60, source = "quest", quest = {} },     -- one-hander: +10
  { id = 4, inv = 14, score = 25, source = "auction", price = 100 },  -- shield: +5
  { id = 5, inv = 5, score = 30.5, source = "auction", price = 100 }, -- chest: too small a gain
  { id = 6, inv = 5, score = 40, source = "auction", price = 900 },   -- chest: +10, dear
  { id = 7, inv = 5, score = 40, source = "auction", price = 300 },   -- chest: +10, cheaper: wins
}
U = G.Upgrades(C, EQ)
function FIND(id) for _, u in ipairs(U) do if u.candidate.id == id then return u end end end
""")
check("rings: compared with your weaker ring", lua.eval("FIND(1) and FIND(1).current.name") == "Weak Ring" and abs(lua.eval("FIND(1).gain") - 4) < 1e-9)
check("a two-hander isn't offered when you fight with a one-hander and shield", lua.eval("FIND(2)") is None)
check("a better one-hander replaces yours", lua.eval("FIND(3) and FIND(3).gain") == 10)
check("a better shield replaces yours", lua.eval("FIND(4) and FIND(4).gain") == 5)
check("a tiny gain isn't worth it", lua.eval("FIND(5)") is None)
check("same gain: the cheaper item", lua.eval("FIND(7) ~= nil") and lua.eval("FIND(6)") is None)
check("one best per slot and source", sum(1 for _ in lua.eval("U").values()) == 4)

# Quest rewards for your level, side and class.
lua.execute("""
ZONES = { Here = { q = {
  {1, "Fits", 26, 22, "H", 2000, 0, 0, "Bob", 50, 50, "", 0, 0, {900}},
  {2, "Alliance", 26, 22, "A", 2000, 0, 0, "Al", 50, 50, "", 0, 0, {901}},
  {3, "Too high", 31, 29, "", 2000, 0, 0, "Hi", 50, 50, "", 0, 0, {902}},
  {4, "Mage only", 26, 22, "", 2000, 0, 0, "Ma", 50, 50, "", 128, 0, {903}},
  {5, "Dungeon", 26, 22, "", 2000, 0, 0, "Du", 50, 50, "dungeon", 0, 0, {904}},
  {6, "Done", 26, 22, "", 2000, 0, 0, "Do", 50, 50, "", 0, 0, {905}},
  {7, "No gear", 26, 22, "", 2000, 0, 0, "No", 50, 50, "", 0, 0, {}},
} } }
QR = G.QuestRewards(ZONES, 26, "H", 1, function(id) return id == 6 end)
""")
titles = [lua.eval(f"QR[{i}].title") for i in range(1, int(lua.eval("#QR")) + 1)]
check("quests: only ones you can do now, that reward gear", titles == ["Fits"], titles)

# A whole run: a level 26 Horde warrior, made-up stats for every item the game is asked about.
lua.execute("""
UnitClass = function() return "Warrior", "WARRIOR", 1 end
UnitLevel = function() return 26 end
UnitFactionGroup = function() return "Horde" end
DufforthTweaksHelper = { MarketName = function() return "m" end }
DufforthTweaksHelperPrices = { m = {} }
for _, row in ipairs(DufforthTweaksHelperGearData) do DufforthTweaksHelperPrices.m[row[1]] = 1000 end
STATS = function(link) return { ITEM_MOD_STRENGTH_SHORT = 5, ITEM_MOD_STAMINA_SHORT = 5, RESISTANCE0_NAME = 50 } end
C_Item = { GetItemStats = STATS, RequestLoadItemDataByID = function() end,
  GetItemInfoInstant = function(id) return id, "", "", id % 2 == 1 and "INVTYPE_HEAD" or "INVTYPE_CHEST", 0, 4, 3 end,
  GetItemInfo = function(id) return "Item " .. id, nil, 2, 20, 20 end }
GetInventoryItemLink = function(_, slot) return slot == 5 and "item:1" or nil end
GetInventoryItemID = function(_, slot) return slot == 5 and 1 or nil end
C_QuestLog = { IsQuestFlaggedCompleted = function() return false end }
OK, UP, WAIT = pcall(G.Advice)
""")
check("whole run: no error", lua.eval("OK") is True, lua.eval("tostring(UP)"))
n = int(lua.eval("#UP"))
check("whole run: upgrades for empty slots and the chest", n > 0, n)
check("whole run: no plate offered to a level 26 warrior (mail at most)", all(lua.eval(f"UP[{i}].candidate.inv") != 0 for i in range(1, n + 1)))
check("whole run: quest rewards are among the picks", any(lua.eval(f"UP[{i}].candidate.source") == "quest" for i in range(1, n + 1)))

# Spell damage by school (user, 2026-11-13: "a warlock does fire and shadow damage: don't recommend frost or nature
# damage to him"). The school shows only in the tooltip text, so the advice reads those lines.
def sp(lines, cls):
    lua.execute("LINES = {" + ",".join(repr(l).replace("'", '"') for l in lines) + "}")
    return lua.eval(f"G.SchoolSpellDamage(LINES, '{cls}')")
FROST = ["Robe of the Moon", "Equip: Increases damage done by Frost spells and effects by up to 12."]
check("schools: frost damage counts for a mage", sp(FROST, "MAGE") == 12, sp(FROST, "MAGE"))
check("schools: frost damage counts nothing for a warlock", sp(FROST, "WARLOCK") == 0, sp(FROST, "WARLOCK"))
check("schools: a suffix line (+9 Shadow Spell Damage) counts for a warlock", sp(["+9 Shadow Spell Damage"], "WARLOCK") == 9)
check("schools: nature for a shaman and a druid, not a mage",
      sp(["+5 Nature Spell Damage"], "SHAMAN") == 5 and sp(["+5 Nature Spell Damage"], "DRUID") == 5 and sp(["+5 Nature Spell Damage"], "MAGE") == 0)
GENERIC = ["Equip: Increases damage and healing done by magical spells and effects by up to 7."]
check("schools: damage for all spells counts for everyone who casts", sp(GENERIC, "WARLOCK") == 7 and sp(GENERIC, "MAGE") == 7)
check("schools: generic and own school add up", sp(GENERIC + ["+4 Fire Spell Damage"], "WARLOCK") == 11)
check("schools: an item with no spell damage line says so (nil: keep the game's stats)", sp(["+10 Stamina"], "MAGE") is None)
lua.execute("""
N = G.ApplySchools({ sp = 12, int = 5 }, { "Equip: Increases damage done by Frost spells and effects by up to 12." }, "WARLOCK")
M = G.ApplySchools({ sp = 12, int = 5 }, { "Equip: Increases damage done by Frost spells and effects by up to 12." }, "MAGE")
""")
check("schools: a frost item's points for a warlock drop to its other stats", lua.eval("N.sp") == 0 and lua.eval("N.int") == 5)
check("schools: and stay for a mage", lua.eval("M.sp") == 12)
check("schools: the warlock scores it lower than the mage",
      lua.eval("G.Score(N, 'WARLOCK')") < lua.eval("G.Score(M, 'MAGE')"))

# ---- Spec picker (user, 2026-12-11: "gear recomendations should be based on the spec, allow me to select the spec") ----
# The same character and the same candidates must give different advice for two specs.
lua.execute(r"""
GS = DufforthTweaksHelperGearSpec
DufforthTweaksHelperDB = {}
CHAR = "Alpha"
UnitName = function() return CHAR end
GetRealmName = function() return "Realm" end
TALENTS = nil
-- Only functions Forever's catalog lists: Forever's talent window reads points from C_SpecializationInfo.GetSpecializationInfo.
assert(GetNumTalentTabs == nil and GetTalentTabInfo == nil and GetSpecialization == nil)
C_SpecializationInfo = { GetSpecializationInfo = function(tab)
  local p = TALENTS and TALENTS[tab]
  if p == nil then return nil end
  return 100 + tab, "Tree " .. tab, "", 0, "DAMAGER", 1, p, "", 0, true
end }
ITEMS, EQUIPPED = {}, {}
local function item(id, inv, class, sub, stats, rl) ITEMS[id] = { inv = inv, class = class, sub = sub, stats = stats }; return { id, inv, rl or 28, class, sub } end
local INV = { [1] = "INVTYPE_HEAD", [5] = "INVTYPE_CHEST", [13] = "INVTYPE_WEAPON", [14] = "INVTYPE_SHIELD", [17] = "INVTYPE_2HWEAPON", [23] = "INVTYPE_HOLDABLE" }
function SETUP(level, class, equipped, rows)
  UnitClass = function() return class, class, 1 end
  UnitLevel = function() return level end
  UnitFactionGroup = function() return "Horde" end
  DufforthTweaksHelper = { MarketName = function() return "m" end }
  DufforthTweaksHelperPrices = { m = {} }
  DufforthTweaksHelperZoneData = {}
  ITEMS, EQUIPPED = {}, {}
  DufforthTweaksHelperGearData = {}
  for _, r in ipairs(rows) do
    DufforthTweaksHelperGearData[#DufforthTweaksHelperGearData + 1] = item(r[1], r[2], r[3], r[4], r[5])
    DufforthTweaksHelperPrices.m[r[1]] = 100
  end
  for slot, r in pairs(equipped) do item(r[1], r[2], r[3], r[4], r[5]); EQUIPPED[slot] = r[1] end
  C_Item = { GetItemStats = function(link) return ITEMS[tonumber(string.match(link, "item:(%d+)"))].stats end,
    RequestLoadItemDataByID = function() end,
    GetItemInfoInstant = function(id) local i = ITEMS[id]; return id, "", "", INV[i.inv], 0, i.class, i.sub end,
    GetItemInfo = function(id) return "Item " .. id, nil, 2, 20, 20, nil, nil, nil, nil, nil, 500 end }
  GetInventoryItemLink = function(_, slot) return EQUIPPED[slot] and ("item:" .. EQUIPPED[slot]) or nil end
  GetInventoryItemID = function(_, slot) return EQUIPPED[slot] end
  C_QuestLog = { IsQuestFlaggedCompleted = function() return false end }
end
function PICKS()
  local ok, up = pcall(G.Advice)
  assert(ok, up)
  local out = {}
  for _, u in ipairs(up) do out[#out + 1] = u.candidate.id end
  table.sort(out)
  return table.concat(out, ",")
end
local S = function(t) local o = {}; for k, v in pairs(t) do o[k] = v end; return o end
STR, STA, SP, AP = "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT"
AGI, INT, ARM, DPS, HEAL = "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_INTELLECT_SHORT", "RESISTANCE0_NAME", "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", "ITEM_MOD_SPELL_HEALING_DONE_SHORT"
""")


# Warrior: Arms wants the two-hander and Strength, Protection the shield and Stamina.
def stats(**kw):
    names = {"STR": "ITEM_MOD_STRENGTH_SHORT", "STA": "ITEM_MOD_STAMINA_SHORT", "SP": "ITEM_MOD_SPELL_POWER_SHORT", "AP": "ITEM_MOD_ATTACK_POWER_SHORT",
             "AGI": "ITEM_MOD_AGILITY_SHORT", "INT": "ITEM_MOD_INTELLECT_SHORT", "ARM": "RESISTANCE0_NAME", "DPS": "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
             "HEAL": "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "MP5": "ITEM_MOD_MANA_REGENERATION_SHORT", "SPI": "ITEM_MOD_SPIRIT_SHORT"}
    return "{" + ", ".join(f"{names[k]} = {v}" for k, v in kw.items()) + "}"
def eq(d): return "{" + ", ".join(f"[{s}] = {{ {i}, {inv}, {c}, {sub}, {stats(**st)} }}" for s, (i, inv, c, sub, st) in d.items()) + "}"
def rows(lst): return "{" + ", ".join(f"{{ {i}, {inv}, {c}, {sub}, {stats(**st)} }}" for i, inv, c, sub, st in lst) + "}"

def run(cls, spec, level, equipped, cands, talents=None):
    lua.globals().TALENTS = talents
    lua.execute(f"SETUP({level}, '{cls}', {eq(equipped)}, {rows(cands)})")
    lua.execute("GS.Choose(" + (f"'{spec}'" if spec else "nil") + ")")
    return lua.eval("PICKS()")

WEQ = {5: (110, 5, 4, 3, {"STA": 1}), 16: (100, 13, 2, 4, {"STR": 5}), 17: (101, 14, 4, 6, {"STA": 6, "ARM": 100})}
WC = [(200, 17, 2, 5, {"STR": 15, "DPS": 20}), (201, 14, 4, 6, {"STA": 12, "ARM": 200}), (202, 5, 4, 3, {"STA": 20, "ARM": 150}), (203, 5, 4, 3, {"STR": 12, "AGI": 6})]
arms = run("WARRIOR", "arms", 30, WEQ, WC)
prot = run("WARRIOR", "protection", 30, WEQ, WC)
check("warrior: Arms gets the two-hander and the Strength chest, no shield", arms == "200,203", arms)
check("warrior: Protection gets the shield and the Stamina chest, no two-hander", prot == "201,202", prot)

# Shaman: the same chests, Elemental wants spell power, Enhancement attack power.
SEQ = {5: (110, 5, 4, 2, {"STA": 1})}
SC = [(300, 5, 4, 2, {"SP": 20, "INT": 8}), (301, 5, 4, 2, {"STR": 8, "AGI": 6, "AP": 20})]
check("shaman: Elemental takes the spell power chest, Enhancement the attack power chest",
      run("SHAMAN", "elemental", 30, SEQ, SC) == "300" and run("SHAMAN", "enhancement", 30, SEQ, SC) == "301")
check("shaman: Restoration takes neither melee nor spell-damage gear over healing",
      run("SHAMAN", "restoration", 30, SEQ, SC + [(302, 5, 4, 2, {"HEAL": 30, "INT": 8})]) == "302")
# Druid: Balance spell power, Feral (cat) agility/Strength, bear Stamina and armor, Restoration healing.
DEQ = {5: (110, 5, 4, 2, {"STA": 1})}
DC = [(310, 5, 4, 2, {"SP": 20, "INT": 8}), (311, 5, 4, 2, {"STR": 8, "AGI": 12, "AP": 20}), (312, 5, 4, 2, {"STA": 25, "ARM": 150}), (313, 5, 4, 2, {"HEAL": 30, "INT": 8})]
check("druid: Balance, Feral cat, Feral bear and Restoration each get their own chest",
      [run("DRUID", k, 30, DEQ, DC) for k in ("balance", "feral", "tank", "restoration")] == ["310", "311", "312", "313"],
      [run("DRUID", k, 30, DEQ, DC) for k in ("balance", "feral", "tank", "restoration")])
# Paladin: Holy healing, Retribution Strength, Protection Stamina; Retribution and Protection differ on weapons too.
PEQ = {5: (110, 5, 4, 3, {"STA": 1}), 16: (100, 13, 2, 4, {"STR": 2}), 17: (101, 14, 4, 6, {"ARM": 40})}
PC = [(320, 5, 4, 3, {"HEAL": 30, "INT": 8}), (321, 5, 4, 3, {"STR": 14, "AGI": 4}), (322, 5, 4, 3, {"STA": 22, "ARM": 150}),
      (323, 17, 2, 5, {"STR": 14, "DPS": 22})]
ph, pr, pp = (run("PALADIN", k, 30, PEQ, PC) for k in ("holy", "retribution", "protection"))
check("paladin: Holy takes healing", ph == "320", ph)
check("paladin: Retribution takes Strength and the two-hander", pr == "321,323", pr)
check("paladin: Protection takes the Stamina chest and no two-hander", pp == "322", pp)
# Rogue: a dagger spec offers a dagger over a sword of equal numbers; Combat does not prefer it.
REQ = {16: (400, 13, 2, 7, {"AGI": 2, "DPS": 5})}
RC = [(410, 13, 2, 15, {"AGI": 2, "DPS": 12}), (411, 13, 2, 7, {"AGI": 2, "DPS": 12})]
check("rogue: Assassination prefers the dagger, Combat the sword",
      run("ROGUE", "assassination", 30, REQ, RC) == "410" and run("ROGUE", "combat", 30, REQ, RC) == "411",
      (run("ROGUE", "assassination", 30, REQ, RC), run("ROGUE", "combat", 30, REQ, RC)))
# Weapons the spec's abilities can't use are never offered: a caster spec gets no melee-only two-hander points.
check("holy paladin: weapon damage per second is worth nothing", lua.eval("G.Score(G.Normalize({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 20 }), 'PALADIN', false, GS.Find('PALADIN', 'holy'), { inv = 17 })") == 0)
check("without a spec the old class weights still apply", abs(lua.eval("G.Score(S, 'WARRIOR', false, nil, nil)") - war) < 1e-9)

# Auto: the tree with the most points.
lua.execute("DufforthTweaksHelperDB = {}; CHAR = 'Alpha'")
def auto(cls, points):
    lua.globals().TALENTS = lua.eval("{" + ",".join(str(p) for p in points) + "}") if points else None
    spec, how = lua.eval(f"(function() local s, h = GS.Current('{cls}'); return s and s.key, h end)()")
    return spec, how
check("auto: warrior with most points in the third tree is Protection", auto("WARRIOR", [3, 0, 17]) == ("protection", "talents"), auto("WARRIOR", [3, 0, 17]))
check("auto: shaman 31/5/0 is Elemental", auto("SHAMAN", [31, 5, 0])[0] == "elemental")
check("auto: shaman 0/20/0 is Enhancement", auto("SHAMAN", [0, 20, 0])[0] == "enhancement")
check("auto: paladin 0/0/20 is Retribution", auto("PALADIN", [0, 0, 20])[0] == "retribution")
check("auto: druid Feral tree is read as cat (bear is a button)", auto("DRUID", [0, 20, 0])[0] == "feral")
check("auto: a tie takes the first of the tied trees", auto("MAGE", [10, 10, 0])[0] == "arcane")
check("auto: no points yet -> no spec, class weights, says so", auto("WARRIOR", [0, 0, 0]) == (None, "none"))
check("auto: the game gives no talent data -> unreadable, not 'no points'", auto("WARRIOR", None) == (None, "unreadable"), auto("WARRIOR", None))
lua.globals().TALENTS = None
text = lua.eval("GS.Status('WARRIOR')")
check("unreadable: the note says it can't read the talents and to pick", "can't read" in text.lower() and "pick" in text.lower(), text)
lua.globals().TALENTS = lua.eval("{0, 0, 0}")
text = lua.eval("GS.Status('WARRIOR')")
check("no talents: the note says so in plain words", "talent" in text.lower() and "class" in text.lower(), text)
lua.globals().TALENTS = lua.eval("{3, 0, 17}")
check("auto: the note names the detected spec", "Protection" in lua.eval("GS.Status('WARRIOR')") and "Auto" in lua.eval("GS.Status('WARRIOR')"), lua.eval("GS.Status('WARRIOR')"))
lua.execute("UnitClass = function() return 'Warrior', 'WARRIOR', 1 end; GS.Choose('arms')")
check("chosen: the note says it is your choice and what Auto would pick", "Arms" in lua.eval("GS.Status('WARRIOR')") and "Protection" in lua.eval("GS.Status('WARRIOR')"), lua.eval("GS.Status('WARRIOR')"))

# Grind and Gear share ONE saved spec per character.
lua.execute("UnitClass = function() return 'Warrior', 'WARRIOR', 1 end; DufforthTweaksHelperDB = {}; CHAR = 'Alpha'; GS.Choose('fury')")
check("shared: Grind sees the spec chosen in Gear", lua.eval("DufforthTweaksHelperGrind.CurrentSpec().key") == "fury")
lua.execute("DufforthTweaksHelperGrind.Refresh = function() end; DufforthTweaksHelperGrind.ChooseSpec('protection')")
check("shared: Gear sees the spec chosen in Grind", lua.eval("GS.Chosen()") == "protection")
lua.execute("UnitClass = function() return 'Druid', 'DRUID', 11 end; DufforthTweaksHelperDB = { gearSpec = { ['Alpha-Realm'] = 'cat', ['Beta-Realm'] = 'bear' } }; CHAR = 'Alpha'")
check("migration: an older Gear-only choice moves to the shared spec (cat -> feral)", lua.eval("GS.Chosen()") == "feral" and lua.eval("DufforthTweaksHelperGrind.CurrentSpec().key") == "feral")
lua.execute("CHAR = 'Beta'")
check("migration: bear -> tank, and the old entry is gone", lua.eval("GS.Chosen()") == "tank" and lua.eval("DufforthTweaksHelperDB.gearSpec['Beta-Realm']") is None)
lua.execute("DufforthTweaksHelperDB = { grind = { spec = { ['Alpha-Realm'] = 'balance' } }, gearSpec = { ['Alpha-Realm'] = 'cat' } }; CHAR = 'Alpha'")
check("migration: never overwrites a spec already chosen", lua.eval("GS.Chosen()") == "balance")
lua.execute("UnitClass = function() return 'Warrior', 'WARRIOR', 1 end")

# Reading the talents with the functions Forever has.
lua.execute("TALENTS = { 3, 0, 17 }")
check("talents: read from C_SpecializationInfo.GetSpecializationInfo (pointsSpent)", list(lua.eval("(DufforthTweaksHelperGrind.ReadTalents())").values()) == [3, 0, 17])
lua.execute("""
local real = C_SpecializationInfo.GetSpecializationInfo
issecretvalue = function(v) return v == 99 end
TALENTS = { 99, 4, 5 }
""")
check("talents: a secret value counts as unknown, never an error", list(lua.eval("(DufforthTweaksHelperGrind.ReadTalents())").values()) == [0, 4, 5])
lua.execute("issecretvalue = nil; C_SpecializationInfo = nil")
check("talents: no talent function at all -> nil (the Gear note says it can't read)", lua.eval("(DufforthTweaksHelperGrind.ReadTalents())") is None)
lua.execute("""C_SpecializationInfo = { GetSpecialization = function() return 2 end }""")
check("talents: only the current tree known -> that tree counts", list(lua.eval("(DufforthTweaksHelperGrind.ReadTalents())").values()) == [0, 5, 0])
lua.execute("""
C_SpecializationInfo = { GetSpecializationInfo = function(tab)
  local p = TALENTS and TALENTS[tab]
  if p == nil then return nil end
  return 100 + tab, "Tree " .. tab, "", 0, "DAMAGER", 1, p, "", 0, true
end }
TALENTS = nil
""")

# The choice is saved per character and survives a reload.
lua.execute("UnitClass = function() return 'Warrior', 'WARRIOR', 1 end; DufforthTweaksHelperDB = {}; CHAR = 'Alpha'; GS.Choose('arms'); CHAR = 'Beta'; GS.Choose('protection')")
check("choice: separate per character", lua.eval("GS.Chosen()") == "protection")
lua.execute("CHAR = 'Alpha'")
check("choice: the other character kept theirs", lua.eval("GS.Chosen()") == "arms")
lua.execute("KEEP = DufforthTweaksHelperDB; DufforthTweaksHelperGearSpec = nil")
lua.execute((ADDON / "GearSpec.lua").read_text(encoding="utf-8"))
lua.execute("GS = DufforthTweaksHelperGearSpec; DufforthTweaksHelperDB = KEEP")
check("choice: survives a reload (the saved variable)", lua.eval("GS.Chosen()") == "arms")
lua.execute("GS.Choose(nil)")
check("choice: Auto clears it", lua.eval("GS.Chosen()") is None)
lua.execute("GS.Choose('nonsense')")
check("choice: an unknown key is ignored", lua.eval("GS.Chosen()") is None)
lua.execute("CHAR = 'Alpha'; GS.Choose('arms')")
check("choice: changing it redraws at once", lua.eval("(function() local n = 0; G.Refresh = function() n = n + 1 end; GS.Choose('fury'); return n end)()") == 1)

# The equipped item is scored with the same spec: a shield you wear counts for Protection, not for Arms.
lua.globals().TALENTS = None
a1 = run("WARRIOR", "arms", 30, WEQ, WC)
check("equipped item scored with the same spec (Arms: shield worth nothing extra, so a better shield is not offered)", "201" not in a1)

# Quest rewards follow the spec.
lua.execute("""
GetNumQuestChoices = function() return 2 end
local links = { "item:202", "item:203" }
GetQuestItemLink = function(_, i) return links[i] end
""")
def reward(spec):
    lua.execute(f"SETUP(30, 'WARRIOR', {eq(WEQ)}, {rows(WC)}); GS.Choose('{spec}')")
    return lua.eval("(function() local i, why = G.PickReward(G.RewardChoices()); return i end)()")
check("quest reward: Arms picks the Strength chest (choice 2), Protection the Stamina chest (choice 1)", (reward("arms"), reward("protection")) == (2, 1), (reward("arms"), reward("protection")))

# The hover says why, in plain words: the stats that make the difference.
lua.execute(f"SETUP(30, 'WARRIOR', {eq(WEQ)}, {rows(WC)}); GS.Choose('arms')")
why = lua.eval("""(function()
  local up = G.Advice()
  for _, u in ipairs(up) do if u.candidate.id == 203 then return GS.WhyText(u, GS.Find('WARRIOR', 'arms')) end end end)()""")
check("hover: names the two or three stats that make the difference", why and "Strength" in why and "Arms" in why and why.count(",") <= 2, why)

# Estimates are marked as estimates; every spec has a source line.
srcs = lua.eval("""(function() local bad = {}
  for class, list in pairs(GS.SPECS) do for _, s in ipairs(list) do
    if not (s.src == 'estimate' or s.src == 'advisor') or not s.name or not s.tip then bad[#bad + 1] = class .. ':' .. s.key end end end
  return table.concat(bad, ',') end)()""")
check("every spec says whether its weights are an estimate or from the advisor files", srcs == "", srcs)
check("all 9 classes have specs, 3 buttons (druid 4)", all(lua.eval(f"#GS.SPECS.{c}") == (4 if c == "DRUID" else 3) for c in ("WARRIOR PALADIN HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID".split())))

# The picker fits the window: widths come from the measured text.
check("layout: natural widths when they fit", list(lua.eval("GS.Layout({ 50, 60, 70 }, 400, 4)").values()) == [50, 60, 70])
shrunk = list(lua.eval("GS.Layout({ 90, 120, 130, 100 }, 300, 4)").values())
check("layout: too wide -> shrunk to fit with the gaps", sum(shrunk) + 3 * 4 <= 300 and all(w >= 30 for w in shrunk), shrunk)
lua.execute("""
FRAMES = {}
local function make(kind)
  local f = { kind = kind, points = {}, scripts = {}, text = "" }
  function f:SetSize(w, h) self.w, self.h = w, h end
  function f:SetWidth(w) self.w = w end
  function f:SetHeight(h) self.h = h end
  function f:GetWidth() return self.w or 0 end
  function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function f:ClearAllPoints() self.points = {} end
  function f:SetText(t) self.text = t end
  function f:GetText() return self.text end
  function f:GetUnboundedStringWidth() return #self.text * 7 end
  function f:SetScript(name, fn) self.scripts[name] = fn end
  function f:SetJustifyH() end
  function f:SetWordWrap() end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:SetShown(v) self.shown = v end
  function f:CreateFontString() local c = make("fs"); FRAMES[#FRAMES + 1] = c; return c end
  function f:SetEnabled() end
  function f:LockHighlight() self.locked = true end
  function f:UnlockHighlight() self.locked = false end
  return f
end
CreateFrame = function(kind) local f = make(kind); FRAMES[#FRAMES + 1] = f; return f end
""")
def picker(cls, width, spanish=False):
    lua.execute(f"FRAMES = {{}}; DufforthTweaksHelperLocale = DufforthTweaksHelperLocale; DufforthTweaksHelperLocale.spanish = {'true' if spanish else 'false'}")
    lua.execute(f"UnitClass = function() return '{cls}', '{cls}', 1 end; PARENT = CreateFrame('Frame'); PICK = GS.BuildPicker(PARENT, {width}, 36)")
    return lua.eval("""(function() local out = {}
      for _, b in ipairs(PICK.buttons) do out[#out + 1] = { b.points[1][2] or 0, b.w, b.text } end
      return out end)()""")
for cls in "WARRIOR PALADIN HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID".split():
    for spanish in (False, True):
        for width in (560, 340):
            bs = picker(cls, width, spanish)
            right = max(b[1] + b[2] for b in bs.values())
            check(f"picker fits: {cls} {'ES' if spanish else 'EN'} at {width}px", right <= width and all(b[2] >= 30 for b in bs.values()) and len(bs) == (5 if cls == "DRUID" else 4), (right, len(bs)))
lua.execute("DufforthTweaksHelperLocale.spanish = false")
check("picker: Auto first, then one button per tree", lua.eval("PICK.buttons[1].text") == "Auto")
check("picker: every button has a hover", all(lua.eval(f"PICK.buttons[{i}].scripts.OnEnter ~= nil") for i in range(1, 5)))
lua.execute("CHAR = 'Alpha'; GS.Choose(nil); PICK.buttons[2].scripts.OnClick(PICK.buttons[2])")
check("picker: clicking a button chooses that spec", lua.eval("GS.Chosen()") == lua.eval("GS.SPECS.DRUID[1].key"))
check("spanish texts exist for the picker", all(lua.eval(f"DufforthTweaksHelperLocale.ES[{k}] ~= nil") for k in ('"Auto"', '"Fury"', '"Feral (cat)"')))

# Title: the class name in the player's language (UnitClass returns it first; lint 2026-12-11).
lua.execute((ADDON / "Gear.lua").read_text(encoding="utf-8"))  # the sim above replaced Refresh with a counter
lua.execute("""
G = DufforthTweaksHelperGear
local mt = {}
mt.__index = function() return function() return setmetatable({}, mt) end end
CreateFrame = function() return setmetatable({}, mt) end
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.ArrowButton = function() return setmetatable({}, mt) end
UnitClass = function() return 'Guerrero', 'WARRIOR', 1 end; UnitLevel = function() return 30 end
local function fs() return setmetatable({ SetText = function(self, t) self.text = t end }, { __index = function() return function() end end }) end
local parent = setmetatable({ GetHeight = function() return 0 end, CreateFontString = function() return fs() end, IsVisible = function() return true end },
  { __index = function() return function() return fs() end end })
G.Advice = function() return {}, nil, nil end
G.BuildPanel(parent, 400)
parent.IsVisible = function() return true end
TITLEPANEL = parent
pcall(G.Refresh) -- the lines below the title need more game data than this test gives
""")
title = lua.eval("TITLEPANEL.title.text")
check("gear title: names the class in the player's language", title is not None and "Guerrero" in str(title) and "your class" not in str(title), title)

sys.exit(1 if failed else 0)
