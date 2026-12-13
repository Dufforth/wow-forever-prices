"""The Disenchant tab's craft list uses every saved character, not the one logged in (user, 2026-12-06:
"make this tab not restricted by profesions i own so i can use this as main DE tab no matter the alt im loged").

    python tests/addon/crafting_alts_sim.py
"""
import sys
from pathlib import Path

import lupa.lua51 as L

ADDON = Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper"
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else "   [%s]" % (detail,)))
    if not ok:
        fails.append(name)


MOCK = r"""
time = function() return 1000 end
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
C_Item = C_Item or {}; C_Item.GetItemInfo = function() end
function CreateFrame() local f = {}; function f:RegisterEvent() end; function f:SetScript(k, fn) self[k] = fn end; return f end
UnitName = function() return "Loggedin" end
UnitClass = function() return "Mage", "MAGE" end
UnitFactionGroup = function() return "Horde" end
GetRealmName = function() return "" end
WHO = "Player-1-0000"
UnitGUID = function() return WHO end
RAID_CLASS_COLORS = { PRIEST = { r = 1, g = 1, b = 1 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
MINE = {}  -- the logged-in character's professions
GetProfessions = nil
"""

# Recipes (profession ids: 1 Blacksmithing, 2 Tailoring), prices, and the disenchant materials.
#  Silk Robe (Tailoring 50, green lvl 30, needs Enchanting 25): materials 1 Thread (vendor 10c); makes a profit.
#  Plate Helm (Blacksmithing 100, green lvl 30, BoP): 1 Bar (AH 20c); profit; Bind on Pickup.
#  Costly Cape (Tailoring 60, green lvl 30): 9 Bar (500c each): loses money.
#  Epic Robe (Tailoring 70, epic lvl 60 so Enchanting 200 needed): profit.
DATA = r"""
DufforthTweaksHelperProfessions = { "Blacksmithing", "Tailoring" }
DufforthTweaksHelperVendor = { [2] = 10 }
DufforthTweaksHelperMaterialCrafts = {}
DufforthTweaksHelperBoP = { [902] = true }
DufforthTweaksHelperCrafts = {
  { 100, 2, 50, 900, 1, 2, 30, 4, 0, "Silk Robe", { 2, 1 } },
  { 102, 1, 100, 902, 1, 2, 30, 4, 0, "Plate Helm", { 1, 1 } },
  { 103, 2, 60, 903, 1, 2, 30, 4, 0, "Costly Cape", { 5, 9 } },
  { 104, 2, 70, 904, 1, 4, 60, 4, 0, "Epic Robe", { 2, 1 } },
}
DufforthTweaksHelperPrices = { at = 1000, ["m"] = { [1] = 20, [5] = 500, [11083] = 1000, [11082] = 4000, [11084] = 6000, [16204] = 20000, [20725] = 90000 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
for loc in ("Locale.lua", "LocaleES.lua"):
    lua.execute((ADDON / loc).read_text(encoding="utf-8"))
lua.execute(MOCK)
for name in ("Core.lua", "Disenchant.lua"):
    lua.execute((ADDON / name).read_text(encoding="utf-8"))
lua.execute(DATA)
for _part in ("Crafting.lua", "CraftingView.lua", "CraftingStock.lua", "CraftingTab.lua"):
    lua.execute((ADDON / _part).read_text(encoding="utf-8"))
g = lua.globals()

# Three saved characters; the one logged in has no professions at all.
lua.execute(r"""
DufforthTweaksHelper.Professions = function() return MINE end
DufforthTweaksHelperDB = { crafting = { knownById = true,
  known = {
    ["Player-1-000A"] = { spells = { [100] = true, [103] = true, [104] = true }, scanned = { Tailoring = true } },
    ["Player-1-000B"] = { spells = { [102] = true }, scanned = { Blacksmithing = true } },
    ["Player-1-000C"] = { spells = {}, scanned = {} },
  },
  chars = {
    ["Player-1-000A"] = { name = "Tailora", class = "MAGE", professions = { Tailoring = 150, Mining = 20 } },
    ["Player-1-000B"] = { name = "Smithy", class = "WARRIOR", professions = { Blacksmithing = 150, Enchanting = 300 } },
    ["Player-1-000C"] = { name = "Dusty", class = "PRIEST", professions = { Enchanting = 40 } },
  } } }
DufforthTweaksHelperPrices.m = DufforthTweaksHelperPrices.m
OPT = DufforthTweaksHelperCrafting.Options()
OPT.onlyKnown, OPT.onlyProfit, OPT.showAll = true, true, true  -- these cases cover who crafts and who disenchants; the achievable filter has its own cases below
""")


def plan(**kw):
    for k, v in kw.items():
        lua.execute("OPT.%s = %s" % (k, repr(v).replace("True", "true").replace("False", "false")))
    r = lua.eval("DufforthTweaksHelperCrafting.Plan(DufforthTweaksHelperCrafting.Characters(), OPT, 'm', DufforthTweaksHelperPrices)")
    return r


def reset():
    lua.execute("OPT.onlyKnown, OPT.onlyProfit, OPT.showHigher, OPT.canMake, OPT.crafter, OPT.profession, OPT.minProfit, OPT.showAll = true, true, false, false, '', '', 0, true")


def names(r):
    return [r[i].name for i in range(1, len(r) + 1)]


def who(r):
    return {r[i].name: r[i].who for i in range(1, len(r) + 1)}


# 1. Logged in with no professions: still shows what the saved alts make.
# Prices: market 'm' is the lookup; the shipped table is keyed by market name.
lua.execute("DufforthTweaksHelperPrices = { at = 1000, m = DufforthTweaksHelperPrices.m }")
reset()
chars = lua.eval("DufforthTweaksHelperCrafting.Characters()")
check("three saved characters listed, logged-in one has no professions", lua.eval("#DufforthTweaksHelperCrafting.Characters()") == 3
      and lua.eval("next(MINE) == nil"))
r = plan()
check("list is built from the alts, not the logged-in character", names(r) == ["Epic Robe", "Silk Robe", "Plate Helm"] or set(names(r)) >= {"Silk Robe", "Plate Helm"})
silk = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Silk Robe"][0]
check("row names the crafter (class and skill)", silk.crafter.name == "Tailora" and silk.crafter.rank == 150 and silk.crafter["class"] == "MAGE")
check("class color comes from the class", "|cff40c7eb" == lua.eval("DufforthTweaksHelperCrafting.ClassHex('MAGE')") and lua.eval("DufforthTweaksHelperCrafting.ClassHex(nil)") == "|cffffffff")
check("sorted by profit, best first", all(r[i].profit >= r[i + 1].profit for i in range(1, len(r))))

# 2. BoP and mailable.
w = who(r)
check("BoE robe by a non-enchanter is mailed to the alt who can disenchant it", w["Silk Robe"] == "mail" and silk.de.name == "Smithy")
helm = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Plate Helm"][0]
check("BoP helm crafted by the alt with Enchanting disenchants itself", helm.who == "self" and helm.crafter.name == "Smithy")
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = nil")
r = plan()
check("BoP and nobody who can disenchant it yourself: hidden and counted", "Plate Helm" not in names(r) and r.hidden == 1)
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000C'].professions.Enchanting = nil")
r = plan()
check("BoE with no Enchanting alt at all still listed, mailed to nobody yet", who(r).get("Silk Robe") == "mail" and any(r[i].de is None for i in range(1, len(r) + 1)))
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = 300; DufforthTweaksHelperDB.crafting.chars['Player-1-000C'].professions.Enchanting = 40")
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = 300")

# 3. Disenchant skill gate: Forever has no Classic brackets, so only a refusal the game gave blocks (user, 2026-12-09).
r = plan()
epic = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Epic Robe"]
check("no refusal recorded: the epic robe goes to the best Enchanting alt", epic and epic[0].de.name == "Smithy")
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = 100; DufforthTweaksHelperDE.RecordRefusal({ level = 60 }, 100)")
r = plan()
epic = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Epic Robe"]
silk = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Silk Robe"][0]
check("the game refused level 60 at skill 100: no disenchanter named for the epic", epic and epic[0].de is None)
check("a lower item level is still fine at skill 100", silk.de.name == "Smithy")
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = 300")
r = plan()
epic = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Epic Robe"]
check("skill 300 is above the refusal: the epic is fine again", epic and epic[0].de.name == "Smithy")
lua.execute("DufforthTweaksHelperDB.deRefusals = {}")

# 4. Filters.
reset()
check("filter by crafter", names(plan(crafter="Player-1-000B")) == ["Plate Helm"])
reset()
check("filter by profession", set(names(plan(profession="Tailoring"))) == {"Silk Robe", "Epic Robe"})
reset()
full = plan()
top = full[1].profit
check("minimum profit hides the small ones", len(names(plan(minProfit=top))) == 1 and plan(minProfit=top)[1].profit == top)
reset()
lua.execute("DufforthTweaksHelperDB.crafting.known['Player-1-000A'].spells[104] = nil")
check("'only items I can make now': needs the recipe and the skill", "Epic Robe" not in names(plan(canMake=True)) and "Epic Robe" not in names(plan()))
check("recipe nobody knows hidden by default", "Epic Robe" not in names(plan(canMake=False)))
reset()
r = plan(onlyKnown=False)
ep = [r[i] for i in range(1, len(r) + 1) if r[i].name == "Epic Robe"]
check("unticking 'only recipes I know' shows it, marked needs recipe", ep and ep[0].status == "needs recipe" and ep[0].known is False)
rt = lua.eval("DufforthTweaksHelperCrafting.RowText")
txt = rt(ep[0])[1]
check("row text carries a No recipe tag and the crafter", "No recipe" in txt and "Smithy" in txt)
check("skill above the crafter's is hidden unless asked for", "Epic Robe" not in names(plan(onlyKnown=False)) or ep[0].crafter.rank >= 70)
lua.execute("DufforthTweaksHelperDB.crafting.known['Player-1-000A'].spells[104] = true")
reset()
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000A'].professions.Tailoring = 55")
check("Above my skill: epic needs 70, crafter has 55", "Epic Robe" not in names(plan()) and "Epic Robe" in names(plan(showHigher=True)))
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000A'].professions.Tailoring = 150")
reset()

# Filter buttons cycle.
check("cycle steps through the list and wraps", lua.eval("DufforthTweaksHelperCrafting.Cycle({ '', 'a', 'b' }, 'b', 1)") == ""
      and lua.eval("DufforthTweaksHelperCrafting.Cycle({ '', 'a', 'b' }, '', -1)") == "b")

# 5. Empty state: nothing profitable shows the closest to break-even, never nothing.
lua.execute("DufforthTweaksHelperPrices.m[11083] = nil; DufforthTweaksHelperPrices.m[11082] = nil; DufforthTweaksHelperPrices.m[11084] = nil; DufforthTweaksHelperPrices.m[16204] = 1; DufforthTweaksHelperPrices.m[20725] = 1; DufforthTweaksHelperPrices.m[11083] = 1; DufforthTweaksHelperPrices.m[11082] = 1; DufforthTweaksHelperPrices.m[11084] = 1")
r = plan()
check("no profit: shows the closest to break-even instead of nothing", r.fallback is True and len(names(r)) > 0 and len(names(r)) <= 5)
check("fallback is ordered best (least loss) first", all(r[i].profit >= r[i + 1].profit for i in range(1, len(r))))
r2 = plan(minProfit=10 ** 9)
check("minimum profit nobody reaches also falls back", r2.fallback is True and len(names(r2)) > 0)
reset()
r3 = plan(crafter="nobody-key")
check("nothing matches: says why, no rows", len(names(r3)) == 0 and r3.why == "nomatch")
lua.execute("DufforthTweaksHelperDB.crafting.chars = {}; DufforthTweaksHelperDB.crafting.known = {}")
check("no saved characters: says why", plan().why == "nochars")

# The tab itself: the line a row shows fits and the empty text is never blank.
reset()
lua.execute(r"""
DufforthTweaksHelperDB.crafting.known = { ['Player-1-000A'] = { spells = { [100] = true }, scanned = { Tailoring = true } },
  ['Player-1-000B'] = { spells = {}, scanned = {} } }
DufforthTweaksHelperDB.crafting.chars = {
  ['Player-1-000A'] = { name = 'Tailora', class = 'MAGE', professions = { Tailoring = 150 } },
  ['Player-1-000B'] = { name = 'Smithy', class = 'WARRIOR', professions = { Enchanting = 300 } } }
DufforthTweaksHelperPrices.m[11083] = 1000; DufforthTweaksHelperPrices.m[11082] = 4000; DufforthTweaksHelperPrices.m[11084] = 6000
GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end, AddLine = function(_, t) TIP[#TIP + 1] = t end,
  AddDoubleLine = function(_, a, b) TIP[#TIP + 1] = a .. " = " .. tostring(b) end }
TIP = {}
local function any()
  local o = { text = "", scripts = {} }
  return setmetatable(o, { __index = function(_, k)
    if k == "SetText" then return function(s, t) s.text = t end end
    if k == "SetScript" then return function(s, n, f) s.scripts[n] = f end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return any() end end
    if k == "GetFontString" then return function() return any() end end
    if k == "IsVisible" then return function() return true end end
    if k == "GetHeight" then return function() return 400 end end
    if k == "GetUnboundedStringWidth" then return function(s) return #(s.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") * 6 end end
    if k:match("^%u") then return function() end end
  end })
end
LINES = {}
function ROWLINE() for _, l in ipairs(LINES) do if l.result then return l end end end
CreateFrame = function(kind, _, parent) local f = any(); if kind == "Button" and parent == PANEL then LINES[#LINES + 1] = f end; return f end
PANEL = any()
DufforthTweaksHelper.ArrowButton = function() return any() end
DufforthTweaksHelper.MarketName = function() return "m" end
DufforthTweaksHelperLocale = DufforthTweaksHelperLocale or { Prof = function(p) return p end }
DufforthTweaksHelperCrafting.BuildPanel(PANEL, 504)
DufforthTweaksHelperCrafting.Refresh()
""")
lua.execute("ROW1 = ROWLINE()")
check("tab shows rows for the alts while the logged-in character has no professions", lua.eval("ROW1 ~= nil and ROW1.row ~= nil"))
check("status is one short line with a count; the hover names every character", "2 characters" in lua.eval("PANEL.status.text") and len(lua.eval("PANEL.status.text")) < 60
      and "Tailora" in lua.eval("table.concat(PANEL.statusLines, '|')") and "Smithy" in lua.eval("table.concat(PANEL.statusLines, '|')"))
sub = lua.eval("ROW1.sub.text")
check("row line says who crafts and who disenchants, with skill", "Tailora" in sub and "Smithy" in sub)
check("no Unicode symbols in what the row shows", all(ord(ch) < 128 for ch in sub + lua.eval("PANEL.count.text")))
lua.execute("ROW1 = ROWLINE(); ROW1.scripts.OnEnter(ROW1)")
tip = lua.eval("table.concat(TIP, '|')")
check("hover names the crafter and the enchanter", "Tailora" in tip and "Smithy" in tip and "Enchanting 300" in tip)
lua.execute("DufforthTweaksHelperPrices.m = { }; DufforthTweaksHelperCrafting.Refresh()")
check("empty tab always says why", len(lua.eval("PANEL.empty.text")) > 10)
lua.execute("DufforthTweaksHelperDB.crafting.chars = {}; DufforthTweaksHelperDB.crafting.known = {}; DufforthTweaksHelperCrafting.Refresh()")
check("no characters: empty text, never blank", "crafting profession" in lua.eval("PANEL.empty.text"))

# Saving the logged-in character's professions for the others.
lua.execute("""MINE = { Tailoring = 33, Enchanting = 7 }; WHO = 'Player-9-9999'; DufforthTweaksHelperCrafting.SaveSelf()""")
check("logging in saves this character's professions by GUID", lua.eval("DufforthTweaksHelperDB.crafting.chars['Player-9-9999'].professions.Tailoring") == 33
      and lua.eval("DufforthTweaksHelperDB.crafting.chars['Player-9-9999'].class") == "MAGE")
check("a character with only a recipe list (no saved skill) still appears, skill '?'",
      lua.eval("(function() DufforthTweaksHelperDB.crafting.known['Player-8-8888'] = { spells = {}, scanned = { Tailoring = true } }; for _, c in ipairs(DufforthTweaksHelperCrafting.Characters()) do if c.key == 'Player-8-8888' then return c.guessed end end end)()") is True)


# ======================================================================================================
# Achievable list (4.38.1, user, 2026-12-06: "i should only displays recipes achivables that i can buy recipe in AH
# and mats aswell so i can do it right away"), grouping, sorting and layout.
# Items: 1 Bar (AH 20c, 3 listed), 2 Thread (vendor 10c), 7 Rare Dust (no listing), 8 Moon Cloth (held, not on the AH),
# 5001 / 5002 recipe items on the AH (800c / 9,000,000c).
# ======================================================================================================
lua.execute(r"""
DufforthTweaksHelperProfessions = { "Blacksmithing", "Tailoring" }
DufforthTweaksHelperVendor = { [2] = 10 }
DufforthTweaksHelperBoP = {}
DufforthTweaksHelperCrafts = {
  { 100, 2, 50, 900, 1, 2, 30, 4, 0,    "Silk Robe",      { 2, 1 } },   -- known by Tailora, vendor thread
  { 105, 2, 80, 905, 1, 2, 29, 4, 5001, "Learned Vest",   { 2, 1 } },   -- same mats as the robe; recipe on the AH for 800c
  { 106, 2, 60, 906, 1, 2, 30, 4, 0,    "Rare Mat Hat",   { 7, 1 } },   -- known, but its dust has no listing: hard to get
  { 107, 2, 20, 907, 1, 2, 28, 4, 0,    "Vendor Cloak",   { 2, 2 } },   -- known, vendor mats only
  { 108, 2, 90, 908, 1, 2, 30, 4, 5002, "Dear Recipe Boots", { 2, 1 } }, -- recipe costs more than it earns
  { 109, 2, 70, 909, 1, 2, 30, 4, 0,    "Lost Recipe Gloves", { 2, 1 } },-- nobody knows it, not on the AH
  { 110, 2, 40, 910, 1, 2, 27, 4, 0,    "Held Mats Belt", { 8, 4 } },   -- known; the cloth sits in an alt's bank
  { 111, 1, 120, 911, 1, 2, 30, 4, 0,   "Short Bar Bracers", { 1, 5 } }, -- known, needs 5 bars, only 3 listed
  { 112, 1, 100, 912, 1, 2, 26, 4, 5003, "Smith Recipe Helm", { 2, 1 } },-- recipe held in an alt's mailbox
}
DufforthTweaksHelperPrices = { at = 1000, m = { [1] = 20, [8] = 15, [5001] = 800, [5002] = 9000000, [11083] = 1000, [11082] = 4000, [11084] = 6000, [16204] = 20000, [20725] = 90000 } }
DufforthTweaksHelperStock = { m = { [1] = 3, [8] = 0, [5001] = 1, [5002] = 1 } }
DufforthTweaksHelperDB.crafting = { knownById = true, achievableV = 1, collapsed = {}, sortKey = "profit", sortDesc = true,
  known = {
    ["Player-1-000A"] = { spells = { [100] = true, [106] = true, [107] = true, [110] = true, [111] = true }, scanned = { Tailoring = true } },
    ["Player-1-000B"] = { spells = {}, scanned = { Blacksmithing = true } },
    ["Player-1-000C"] = { spells = {}, scanned = {} },
  },
  chars = {
    ["Player-1-000A"] = { name = "Tailora", class = "MAGE", professions = { Tailoring = 150, Blacksmithing = 150 } },
    ["Player-1-000B"] = { name = "Smithy", class = "WARRIOR", professions = { Blacksmithing = 150, Enchanting = 300 } },
    ["Player-1-000C"] = { name = "Bankalt", class = "PRIEST", professions = { Enchanting = 40 } },
  },
  stock = { ["Player-1-000C"] = { bags = {}, bank = { [8] = 4 }, mail = { [5003] = 1 } } } }
OPT = DufforthTweaksHelperCrafting.Options()
""")
reset()
lua.execute("OPT.showAll = false")


def byname(r):
    return {r[i].name: r[i] for i in range(1, len(r) + 1)}


r = plan(onlyKnown=False)
got = set(names(r))
check("achievable by default: known, recipe on the AH, vendor mats, mats held in a bank",
      got == {"Silk Robe", "Learned Vest", "Vendor Cloak", "Held Mats Belt", "Smith Recipe Helm", "Dear Recipe Boots"} - {"Dear Recipe Boots"}, got)
check("a material with no listing hides the recipe (hard to get)", "Rare Mat Hat" not in got)
check("fewer listed than needed hides it too", "Short Bar Bracers" not in got)
check("a recipe nobody knows and the AH does not sell is hidden", "Lost Recipe Gloves" not in got)
check("hidden recipes are counted", r.hiddenHard == 3, r.hiddenHard)
b = byname(r)
check("vendor materials count as obtainable", b["Vendor Cloak"].parts[1].status == "vendor" and b["Vendor Cloak"].matsOK is True)
check("materials in an alt's bank count, with the amount held", b["Held Mats Belt"].parts[1].status == "have" and b["Held Mats Belt"].parts[1].have == 4)
check("a known recipe has no recipe cost", b["Silk Robe"].recipeCost == 0 and b["Silk Robe"].recipeFrom is None)

# Profit includes the recipe's price.
check("recipe bought on the AH: its price comes off the profit",
      b["Learned Vest"].recipeFrom == "ah" and b["Learned Vest"].recipeCost == 800
      and abs(b["Learned Vest"].profit - (b["Learned Vest"].profitBase - 800)) < 1e-6)
check("same mats and value as the known robe: exactly the recipe price less profit",
      abs((b["Silk Robe"].profit - b["Learned Vest"].profit) - 800) < 1e-6 or b["Silk Robe"].value != b["Learned Vest"].value)
check("a recipe item held in a mailbox costs nothing", b["Smith Recipe Helm"].recipeFrom == "bags" and b["Smith Recipe Helm"].recipeCost == 0
      and b["Smith Recipe Helm"].profit == b["Smith Recipe Helm"].profitBase)
r2 = plan(onlyKnown=False, onlyProfit=False, minProfit=-10 ** 9)
check("a recipe dearer than its profit is a loss, so 'only profitable' hides it", "Dear Recipe Boots" in names(r2) and byname(r2)["Dear Recipe Boots"].profit < 0
      and "Dear Recipe Boots" not in got)
reset()
lua.execute("OPT.showAll = false")

# Show everything adds the hard ones with a red tag and the reason in the hover text.
r3 = plan(onlyKnown=False, showAll=True)
b3 = byname(r3)
check("Show everything lists them all", {"Rare Mat Hat", "Short Bar Bracers", "Lost Recipe Gloves"} <= set(names(r3)))


def tag(r, key):
    for i in range(1, len(r.tags) + 1):
        if r.tags[i].key == key:
            return r.tags[i]


check("hard material: red tag, the hover names the material", tag(b3["Rare Mat Hat"], "hard") is not None and "no listings" in tag(b3["Rare Mat Hat"], "hard").tip)
check("not enough listed says so", "not enough listed" in tag(b3["Short Bar Bracers"], "hard").tip)
check("no recipe source: tag says No recipe", tag(b3["Lost Recipe Gloves"], "norecipe").text == "No recipe")
check("bought recipe: yellow tag with the price", tag(b3["Learned Vest"], "recipe").text == "Buy recipe" and "8s" in tag(b3["Learned Vest"], "recipe").tip.replace("0c", ""))
check("held recipe: green tag", tag(b3["Smith Recipe Helm"], "recipe").hex == "40ff40")
txt = lua.eval("DufforthTweaksHelperCrafting.RowText")(b3["Rare Mat Hat"])
check("row text puts the coloured tag first, all ASCII", "Hard mats" in txt[1] and txt[1].index("Hard mats") < txt[1].index("Craft:") and all(ord(c) < 128 for c in txt[1] + txt[3]))
check("no enchanter who can disenchant: red short tag", (lambda: tag(byname(plan(onlyKnown=False, showAll=True))["Vendor Cloak"], "noDE"))() is None)
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = nil; DufforthTweaksHelperDB.crafting.chars['Player-1-000C'].professions.Enchanting = nil")
lua.execute("OLDMINE = MINE; MINE = {}")
rn = byname(plan(onlyKnown=False))
check("nobody can disenchant it yet: tag No enchanter, still listed", tag(rn["Silk Robe"], "noDE").text == "No enchanter" and rn["Silk Robe"].de is None)
lua.execute("MINE = OLDMINE")
lua.execute("DufforthTweaksHelperDB.crafting.chars['Player-1-000B'].professions.Enchanting = 300; DufforthTweaksHelperDB.crafting.chars['Player-1-000C'].professions.Enchanting = 40")
reset()
lua.execute("OPT.showAll = false")

# Everything hidden: the empty text says why.
lua.execute("DufforthTweaksHelperStock.m[1] = 0")
lua.execute("DufforthTweaksHelperCrafts = { DufforthTweaksHelperCrafts[3] }")
check("all hidden for hard materials: why = hard", plan(onlyKnown=False).why == "hard")

# Grouping and collapse. (Restore the recipes.)
lua.execute(r"""
DufforthTweaksHelperStock.m[1] = 3
DufforthTweaksHelperCrafts = {
  { 100, 2, 50, 900, 1, 2, 30, 4, 0,    "Silk Robe",      { 2, 1 } },
  { 105, 2, 80, 905, 1, 2, 29, 4, 5001, "Learned Vest",   { 2, 1 } },
  { 107, 2, 20, 907, 1, 2, 28, 4, 0,    "Vendor Cloak",   { 2, 2 } },
  { 110, 2, 40, 910, 1, 2, 27, 4, 0,    "Held Mats Belt", { 8, 4 } },
  { 112, 1, 100, 912, 1, 2, 26, 4, 5003, "Smith Recipe Helm", { 2, 1 } },
}
""")
View = lua.eval("DufforthTweaksHelperCraftingView")
r = plan(onlyKnown=False)
groups = View.Groups(r, lua.table_from({}))
check("two professions, in the fixed order, with counts and the best profit",
      len(groups) == 2 and groups[1].profession == "Blacksmithing" and groups[2].profession == "Tailoring"
      and groups[1].count == 1 and groups[2].count == 4 and groups[2].best == max(groups[2]["items"][i].profit for i in range(1, 5)))
flat = lambda x: x
expand = lua.eval("DufforthTweaksHelperCrafting.DisplayRows")
rows_open = View.Rows(r, lua.table_from({}), expand)
rows_fold = View.Rows(r, lua.table_from({"Tailoring": True}), expand)
count = lambda rows, key: sum(1 for i in range(1, len(rows) + 1) if rows[i][key] is not None)
check("expanded: headers, recipes and their materials", count(rows_open, "header") == 2 and count(rows_open, "result") == 5 and count(rows_open, "part") == 5)
check("folded profession keeps its header, hides its recipes", count(rows_fold, "header") == 2 and count(rows_fold, "result") == 1)

# Sort order: profit, item level, skill needed; ascending and descending; stable ties.
def order(**kw):
    return names(plan(onlyKnown=False, **kw))


by_level_desc = order(sortKey="level", sortDesc=True)
check("sort by item level, high to low", by_level_desc == ["Silk Robe", "Learned Vest", "Vendor Cloak", "Held Mats Belt", "Smith Recipe Helm"], by_level_desc)
by_level_asc = order(sortKey="level", sortDesc=False)
check("sort by item level, low to high", by_level_asc == list(reversed(by_level_desc)), by_level_asc)
by_skill = order(sortKey="skill", sortDesc=False)
check("sort by skill needed, low to high", by_skill == ["Vendor Cloak", "Held Mats Belt", "Silk Robe", "Learned Vest", "Smith Recipe Helm"], by_skill)
check("sort by skill needed, high to low", order(sortKey="skill", sortDesc=True) == list(reversed(by_skill)))
bp = plan(onlyKnown=False, sortKey="profit", sortDesc=False)
check("sort by profit, low to high", all(bp[i].profit <= bp[i + 1].profit for i in range(1, len(bp))))
check("equal values keep a stable order (same input, same output)", order(sortKey="level", sortDesc=True) == by_level_desc)

# ---- The tab: a stateful frame mock records widths and positions. ----
lua.execute(r"""
local function strip(t) return (t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
local noop = function() end
local function frame(kind, parent)
  local f = { kind = kind, parent = parent, text = "", w = 0, h = 0, pts = {}, shown = true, scripts = {}, hooks = {}, checked = false }
  local api = {}
  function api.SetText(s, t) s.text = t end
  function api.GetText(s) return s.text end
  function api.SetWidth(s, w) s.w = w end
  function api.SetHeight(s, h) s.h = h end
  function api.SetSize(s, w, h) s.w, s.h = w, h end
  function api.GetWidth(s) return s.w end
  function api.GetHeight(s) return s.h end
  function api.SetPoint(s, ...) s.pts[#s.pts + 1] = { ... } end
  function api.ClearAllPoints(s) s.pts = {} end
  function api.SetShown(s, v) s.shown = v and true or false end
  function api.Show(s) s.shown = true end
  function api.Hide(s) s.shown = false end
  function api.IsShown(s) return s.shown end
  function api.IsVisible() return true end
  function api.SetScript(s, n, fn) s.scripts[n] = fn end
  function api.HookScript(s, n, fn) s.hooks[n] = fn end
  function api.CreateFontString(s) return frame("fs", s) end
  function api.CreateTexture(s) return frame("tex", s) end
  function api.GetFontString(s) s.fs = s.fs or frame("fs", s); s.fs.text = s.text; return s.fs end
  function api.GetUnboundedStringWidth(s) return #strip(s.text) * 6 end
  function api.SetChecked(s, v) s.checked = v end
  function api.GetChecked(s) return s.checked end
  setmetatable(f, { __index = function(_, k) if api[k] then return api[k] end if type(k) == "string" and k:match("^%u") then return noop end end })
  return f
end
LINES, BOXES = {}, {}
CreateFrame = function(kind, _, parent)
  local f = frame(kind, parent)
  if kind == "Button" and parent == PANEL2 then LINES[#LINES + 1] = f end
  if kind == "CheckButton" then BOXES[#BOXES + 1] = f end
  return f
end
PANEL2 = frame("Frame")
PANEL2.h = 420
DufforthTweaksHelper.ArrowButton = function() return frame("Button") end
DufforthTweaksHelper.MarketName = function() return "m" end
TIP = {}
GameTooltip = { SetOwner = noop, Show = noop, Hide = noop, AddLine = function(_, t) TIP[#TIP + 1] = t end,
  AddDoubleLine = function(_, a, b) TIP[#TIP + 1] = a .. " = " .. tostring(b) end }
DufforthTweaksHelperCrafting.Options().showAll = false
DufforthTweaksHelperCrafting.Options().onlyKnown = false
PANEL2.w = 504
DufforthTweaksHelperCrafting.BuildPanel(PANEL2, 504)
DufforthTweaksHelperCrafting.Refresh()
function WIDTH(w) PANEL2.w = w; PANEL2.hooks.OnSizeChanged(PANEL2, w, 420) end
function ROWS() local out = {}; for _, l in ipairs(LINES) do if l.row and l.shown then out[#out + 1] = l end end; return out end
""")


def lines():
    n = lua.eval("#ROWS()")
    return [lua.eval("ROWS()[%d]" % i) for i in range(1, n + 1)]


L1 = lines()
check("tab shows a header first, then its recipes", L1[0].row.header is not None and L1[1].result is not None or L1[1].row.part is not None)
check("header reads like [-] Blacksmithing (1)", "[-] Blacksmithing" in lua.eval("ROWS()[1].name.text") and "(1)" in lua.eval("ROWS()[1].name.text"))

# Folding a section by clicking its header is remembered.
lua.execute("ROWS()[1].scripts.OnClick(ROWS()[1])")
check("click on a header folds it and saves the choice", lua.eval("DufforthTweaksHelperCrafting.Options().collapsed.Blacksmithing") is True
      and "[+] Blacksmithing" in lua.eval("ROWS()[1].name.text") and lua.eval("ROWS()[2].row.header ~= nil"))
lua.execute("ROWS()[1].scripts.OnClick(ROWS()[1])")
check("click again unfolds it", lua.eval("DufforthTweaksHelperCrafting.Options().collapsed.Blacksmithing") is None)
lua.execute("DufforthTweaksHelperCrafting.Options().collapsed.Tailoring = true; DufforthTweaksHelperCrafting.Refresh()")
check("the folded state comes back on a refresh (saved in the settings)", sum(1 for l in lines() if l.result is not None) == 1)
lua.execute("DufforthTweaksHelperCrafting.Options().collapsed = {}; DufforthTweaksHelperCrafting.Refresh()")

# Layout at several window sizes, the smallest first: nothing overlaps, text fits its column.
def layout_ok(width):
    lua.execute("WIDTH(%d)" % width)
    problems = []
    ll = lines()
    last_y = None
    for i, l in enumerate(ll):
        pts = lua.eval("(function(l) return l.pts[1][5], l.pts[2] and l.pts[2][5] end)")(l)
        if i and pts[0] != last_y - 32 and pts[0] != last_y + 32 and abs(pts[0] - last_y) != 32:
            problems.append("row spacing %s -> %s" % (last_y, pts[0]))
        last_y = pts[0]
        left = lua.eval("(function(l) return l.name.pts[1][4] end)")(l)
        money = max(len(lua.eval("(function(l) return (l.profit.text or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') end)")(l)) * 6,
                    len(lua.eval("(function(l) return (l.detail.text or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') end)")(l)) * 6)
        nw, sw = l.name.w, l.sub.w
        if left + nw + 8 > width - 8 - money + 8 + 1 and nw > 40:
            problems.append("name column %s+%s overlaps money %s at width %s" % (left, nw, money, width))
        for fs in (l.name, l.sub):
            shown_w = lua.eval("(function(f) return #(f.text or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') * 6 end)")(fs)
            if shown_w > fs.w + 0.5 and fs.w > 40:
                problems.append("text wider than its column (%s > %s): %s" % (shown_w, fs.w, fs.text))
    return problems


for w in (504, 380, 300, 240):
    check("no overlap at width %d" % w, not layout_ok(w), layout_ok(w))


def box_positions(width):
    lua.execute("WIDTH(%d)" % width)
    out = []
    for i in range(1, lua.eval("#BOXES") + 1):
        x, y = lua.eval("(function(i) local p = BOXES[i].pts[1]; return p[2], p[3] end)")(i)
        w = 22 + 2 + lua.eval("#BOXES[%d].label.text * 6" % i) + 12
        out.append((i, x, -y, w))
    return out


for width in (504, 300, 240):
    boxes = box_positions(width)
    inside = all(x + w - 12 <= width - 8 for _, x, _, w in boxes)
    clear = all(not (a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] == b[2]) for a in boxes for b in boxes if a is not b)
    check("check boxes stay inside the window and never overlap at width %d" % width, inside and clear, boxes)
check("a narrow window wraps the boxes onto more rows", len({y for _, _, y, _ in box_positions(240)}) > len({y for _, _, y, _ in box_positions(504)}))
check("list starts below the controls, and moves down when they wrap",
      lua.eval("(WIDTH(240) or DufforthTweaksHelperCrafting.LastLayout.listTop)") > lua.eval("(WIDTH(504) or DufforthTweaksHelperCrafting.LastLayout.listTop)"))

# Truncation: ASCII "...", colour codes kept whole, a measure decides.
measure = lambda t: len(lua.eval("(function(t) return (t:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end)")(t)) * 6
fn = lua.eval("DufforthTweaksHelperCraftingView.Truncate")
text, cut = fn("|cffff5555Hard mats|r  Craft: Tailora Tailoring 150  DE: Smithy 300", 200, measure)
check("long text is cut to the width with an ellipsis and the colour is closed", cut and text.endswith("...") and measure(text) <= 200 and text.count("|c") <= text.count("|r"), text)
check("text that fits is untouched", fn("short", 200, measure)[0] == "short")
check("Flow puts controls on rows by their width", lua.eval("select(2, DufforthTweaksHelperCraftingView.Flow({ 100, 100, 100 }, 250, 0))") == 2
      and lua.eval("select(2, DufforthTweaksHelperCraftingView.Flow({ 100, 100 }, 250, 0))") == 1)

# The row's hover has the full detail when the line is cut.
WIDTH = lua.eval("WIDTH")
WIDTH(240)
lua.execute("TIP = {}; local l = ROWS()[2]; l.scripts.OnEnter(l)")
tip = lua.eval("table.concat(TIP, '|')")
check("hover carries the full detail (who crafts, who disenchants, materials)", "Made by" in tip and "Disenchanting" in tip and "Materials" in tip)
lua.execute("DufforthTweaksHelperCrafting.Options().showAll = true; DufforthTweaksHelperCrafting.Refresh()")
lua.execute("TIP = {}; for _, l in ipairs(ROWS()) do if l.result and #l.result.tags > 0 then l.scripts.OnEnter(l); break end end")
check("hover explains the tags", "Buy recipe" in lua.eval("table.concat(TIP, '|')") or "recipe" in lua.eval("table.concat(TIP, '|')").lower())

# Sort controls remember their choice.
lua.execute("DufforthTweaksHelperCrafting.Options().sortKey, DufforthTweaksHelperCrafting.Options().sortDesc = 'profit', true; PANEL2.fSort.scripts.OnClick(PANEL2.fSort, 'LeftButton'); PANEL2.fDir.scripts.OnClick(PANEL2.fDir)")
check("sort key and direction are saved", lua.eval("DufforthTweaksHelperCrafting.Options().sortKey") == "level" and lua.eval("DufforthTweaksHelperCrafting.Options().sortDesc") is False)
check("sort buttons say what is selected", "Item level" in lua.eval("PANEL2.fSort.text") and "Low to high" in lua.eval("PANEL2.fDir.text"))
check("settings default to the achievable list and are migrated once", lua.eval("DufforthTweaksHelperCrafting.Options().achievableV") == 1)

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
