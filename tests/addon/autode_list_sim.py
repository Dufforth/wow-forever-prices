"""The Disenchant list window (AutoDisenchant.lua): never offers what you wear, short colour-coded verdicts,
and the auction house only for items that sell (user, 2026-12-06).

    python tests/addon/autode_list_sim.py
"""
import sys
from pathlib import Path

import lupa.lua51 as L

ADDON = Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper"
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


MOCK = r"""
NOW = 1000000
time = function() return NOW end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UISpecialFrames = {}
tinsert = table.insert
-- name, link, quality, level, minlevel, type, subtype, stack, slot, icon, sellPrice, classID, subclassID, bindType
ITEMS = {
  [1] = { "Test Helm", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_HEAD", 1, 10, 4, nil, 2 },
  [2] = { "Test Sword", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_WEAPON", 2, 10, 2, nil, 2 },
  [3] = { "Set Gloves", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_HAND", 3, 10, 4, nil, 2 },
  [4] = { "Worn Cape", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_CLOAK", 4, 10, 4, nil, 2 },
  [5] = { "Popular Belt", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_WAIST", 5, 10, 4, nil, 2 },
  [6] = { "Dusty Boots", nil, 2, 30, nil, nil, nil, 1, "INVTYPE_FEET", 6, 10, 4, nil, 2 },
}
C_Item = C_Item or {}; C_Item.GetItemInfo = function(id) local i = ITEMS[id]; if i then return unpack(i, 1, 14) end end
-- bag 0: slot -> item id; slot 3 is in an equipment set
BAG = { 1, 2, 3, 4, 5, 6 }
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and #BAG or 0 end,
  GetContainerItemInfo = function(bag, slot) if bag == 0 and BAG[slot] then return { itemID = BAG[slot], isLocked = false, isBound = false } end end,
  GetContainerItemEquipmentSetInfo = function(bag, slot) return bag == 0 and slot == 3 end,
}
WORN = { [15] = 4 }   -- what you wear: slot -> item id
GetInventoryItemID = function(_, slot) return WORN[slot] end
SKILL = 300
DufforthTweaksHelper = { MarketName = function() return "m" end, Professions = function() return { Enchanting = SKILL } end }
DufforthTweaksHelperSold = { m = { [5] = { 60, 5 }, [6] = { 2, 0 } } }
DufforthTweaksHelperPrices = { at = NOW, m = { [11083] = 1000, [11082] = 4000, [11084] = 6000, [5] = 100000, [6] = 100000 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
for loc in ("Locale.lua", "LocaleES.lua"):
    lua.execute((ADDON / loc).read_text(encoding="utf-8"))
lua.execute(MOCK)
for name in ("Disenchant.lua", "AutoDisenchant.lua"):
    lua.execute((ADDON / name).read_text(encoding="utf-8"))
g = lua.globals()
A = g.DufforthTweaksHelperAutoDE


def rows():
    r = A.Rows()
    return {r[i].item.id: r[i] for i in range(1, len(r) + 1)}


# 1. Equipped and equipment-set items are never listed.
r = rows()
check("an item you wear is never listed (same id as a bag copy)", 4 not in r)
check("an item in an equipment set is never listed", 3 not in r)
check("the other bag items are listed", {1, 2, 5, 6} <= set(r))
lua.execute("WORN = {}")
check("not worn any more: it is listed again", 4 in rows())
lua.execute("WORN = { [15] = 4 }")

# 2. Short, colour-coded verdicts.
v = lambda row: A.VerdictOf(row)
V2 = lambda row: A.VerdictOf(row)[2]
check("plain item: DE, purple", v(r[1])[1] == "DE" and V2(r[1]) == "|cffa335ee")
check("an item that sells often and pays more on the AH: AH, green", r[5].code == "ah" and v(r[5])[1] == "AH" and V2(r[5]) == "|cff40ff40", r[5].reason)
check("barely sells: never AH, so it is DE", r[6].reason is None and v(r[6])[1] == "DE")

# 2b. The user's scenario: this character has no Enchanting, an alt does (user, 2026-12-09: "i cannot select to
# desenchant some items in my bag it sayd no enchanter"). The row says who to mail it to; ticking stays off.
lua.execute("""SKILL = false
DufforthTweaksHelperCrafting = { ClassHex = function() return '|cffff7d0a' end,
  Characters = function() return { { name = 'Enchanta', class = 'DRUID', professions = { Enchanting = 300 } },
    { name = 'Lowbie', class = 'MAGE', professions = { Enchanting = 5 } }, { name = 'Me', me = true, professions = {} } } end }""")
r2 = rows()
check("no Enchanting here: cannot be ticked", r2[1].hard is True and A.IsSelected(r2[1]) is False)
check("the row says who to mail it to, not 'No enchanter'", v(r2[1])[1] == "Mail: Enchanta" and V2(r2[1]) == "|cffff7d0a", v(r2[1])[1])
check("the best Enchanting alt comes first", r2[1].alts[1].name == "Enchanta")
check("verdict words are short (fit a narrow column)", all(len(v(x)[1]) <= 20 for x in r2.values()))
d = A.VerdictDetail(r2[1])
check("hover says why it can't be ticked and who gets it", "can't be ticked here" in d and "Enchanta" in d, d)
note = A.NoteText(lua.table_from([r2[i] for i in sorted(r2)]))
check("one-line note on top explains it", "need Enchanting this character lacks" in note and "Enchanta" in note and chr(10) not in note, note)
lua.execute("DufforthTweaksHelperCrafting.Characters = function() return { { name = 'Lowbie', class = 'MAGE', professions = {} } } end")
r2 = rows()
check("no alt can: the row says Vendor (it has a sell price)", v(r2[1])[1] == "Vendor", v(r2[1])[1])
check("no alt can: hover says to sell it", "sell it to a vendor" in A.VerdictDetail(r2[1]))
check("no alt can: note says sell or use an enchanter", "sell them" in A.NoteText(lua.table_from([r2[i] for i in sorted(r2)])))
lua.execute("ITEMS[1][11] = 0")
check("no alt and no sell price: Skip", v(rows()[1])[1] == "Skip")
lua.execute("ITEMS[1][11] = 10")
lua.execute("DufforthTweaksHelperCrafting = nil")
check("nothing saved: still a plain word, no error", v(rows()[1])[1] == "Vendor")

# 2b'. The user's real case (user, 2026-12-09: "character im using it does have enchanting and also can DE thos items"):
# Enchanting 60 and Guardian Belts. Forever has no Classic skill brackets, so nothing is blocked on a table.
lua.execute("""SKILL = 60
ITEMS[1][4] = 30   -- the belt: Classic would say it needs more than 60
DufforthTweaksHelperCrafting = { ClassHex = function() return '|cffff7d0a' end,
  Characters = function() return { { name = 'Enchanta', class = 'DRUID', professions = { Enchanting = 300 } }, { name = 'Me', me = true, professions = { Enchanting = 60 } } } end }""")
r4 = rows()
check("Enchanting 60: the belt can be ticked (no Classic bracket blocks it)", r4[1].hard is None and r4[1].reason is None and A.IsSelected(r4[1]) is True)
check("it says DE, not 'Needs' or 'No enchanter' or 'Mail'", v(r4[1])[1] == "DE")
check("no note on top when nothing is blocked", A.NoteText(lua.table_from([r4[i] for i in sorted(r4)])) == "")

# 2b''. Learning the real limit from the game: a refusal is recorded against the skill, and only that blocks.
lua.execute("ITEMS[1][4] = 40")
check("before any refusal a level 40 item is still tickable", rows()[1].hard is None)
lua.execute("CLOCK = 100; GetTime = function() return CLOCK end")
A.NoteTry(rows()[1].item, 100)
check("a message that is not a skill refusal is ignored", A.OnError("Out of range", 101) is False and g.DufforthTweaksHelperDB.deRefusals == None or A.OnError("Out of range", 101) is False)
check("the game says skill not high enough: recorded", A.OnError("Skill not high enough", 102) is True and g.DufforthTweaksHelperDB.deRefusals[60] == 40)
r5 = rows()
check("that item level at that skill is now blocked", r5[1].code == "lowskill" and r5[1].hard is True and r5[1].have == 60)
check("verdict: Refused, orange", v(r5[1])[1] == "Refused" and V2(r5[1]) == "|cffff8000")
d = A.VerdictDetail(r5[1])
check("hover: the game refused this at skill 60, and who to mail it to", "refused this at skill 60" in d and "Enchanta" in d, d)
n = A.NoteText(lua.table_from([r5[i] for i in sorted(r5)]))
check("note: refused by the game at your skill 60", "refused by the game at your skill 60" in n and "Enchanta" in n, n)
check("a lower item level is not blocked", (lua.execute("ITEMS[1][4] = 39") or True) and rows()[1].hard is None)
check("a refusal with no item tried is ignored", A.OnError("Skill not high enough", 103) is False)
A.NoteTry(rows()[1].item, 100)
check("a refusal long after the click is ignored", A.OnError("Skill not high enough", 200) is False)
lua.execute("SKILL = 61; ITEMS[1][4] = 40")
check("a higher skill is not blocked by the older refusal", rows()[1].hard is None)
lua.execute("DufforthTweaksHelperCrafting = nil; ITEMS[1][4] = 30; SKILL = 300; DufforthTweaksHelperDB.deRefusals = {}")

# 2c. Detection: the skill list not loaded yet (empty list) must not turn an enchanter into 'No enchanter'.
lua.execute("""SKILL = 300
DufforthTweaksHelper.Professions = function() return {} end
DufforthTweaksHelperCrafting = { Key = function() return 'Player-1-0001' end }
DufforthTweaksHelperDB = { crafting = { chars = { ['Player-1-0001'] = { professions = { Enchanting = 150 } } } } }""")
check("skill list not loaded: this character's saved Enchanting is used", g.DufforthTweaksHelperDE.EnchantingSkill() == 150 and rows()[1].hard is None)
lua.execute("DufforthTweaksHelperDB.crafting.chars = {}")
check("empty list and nothing saved: no Enchanting", g.DufforthTweaksHelperDE.EnchantingSkill() is False)
lua.execute("DufforthTweaksHelper.Professions = function() return { Enchanting = SKILL } end; DufforthTweaksHelperCrafting = nil")

# 3. Vendor verdict: grey/white.
lua.execute("ITEMS[2][11] = 99999999")
r3 = rows()
check("a vendor pays more: Vendor, grey", r3[2].code == "vendor" and v(r3[2])[1] == "Vendor")

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
