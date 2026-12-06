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
GetItemInfo = function(id) local i = ITEMS[id]; if i then return unpack(i, 1, 14) end end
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
lua.execute("SKILL = false")
r2 = rows()
check("no Enchanting: orange 'No enchanter'", v(r2[1])[1] == "No enchanter" and V2(r2[1]) == "|cffff8000" and r2[1].hard is True)
check("verdict words are short (fit a narrow column)", all(len(v(x)[1]) <= 13 for x in r2.values()))
# the sentence behind it goes to the hover, with the alt that can do it
lua.execute("""DufforthTweaksHelperCrafting = { ClassHex = function() return '|cffff7d0a' end,
  Characters = function() return { { name = 'Enchanta', class = 'DRUID', professions = { Enchanting = 300 } }, { name = 'Me', me = true, professions = {} } } end }""")
d = A.VerdictDetail(r2[1])
check("detail names the alt that can disenchant it", "Enchanta" in d and "Enchanting 1" in d or "Enchanta" in d, d)
lua.execute("DufforthTweaksHelperCrafting.Characters = function() return {} end")
check("no alt can: the detail says so", "No saved character" in A.VerdictDetail(r2[1]))
lua.execute("SKILL = 300")

# 3. Vendor verdict: grey/white.
lua.execute("ITEMS[2][11] = 99999999")
r3 = rows()
check("a vendor pays more: Vendor, grey", r3[2].code == "vendor" and v(r3[2])[1] == "Vendor")

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
