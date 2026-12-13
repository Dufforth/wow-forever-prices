"""Runs the Crafting tab's logic outside the game: material prices (vendor first), profit,
which recipes are shown, and remembering the recipes a character knows.

    python tests/addon/crafting_sim.py
"""
import os
import sys
import lupa.lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")


def source(name):
    return open(os.path.join(ADDON, name), encoding="utf-8").read()


MOCK = r"""
time = function() return 1000 end
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
C_Item = C_Item or {}; C_Item.GetItemInfo = function() end
EVENTS = {}
function CreateFrame()
  local f = {}
  function f:RegisterEvent(e) EVENTS[e] = true end
  function f:SetScript(k, fn) self[k] = fn end
  return f
end
GetRealmName = function() return "Realm" end
UnitName = function() return "Duff" end
UnitFactionGroup = function() return "Horde" end
-- The trade skill window, as the game shows it while open.
TRADE = {}
-- Forever's profession window API: the recipe ids of the open window, each recipe's info, the window's profession.
C_TradeSkillUI = {
  GetAllRecipeIDs = function()
    local out = {}
    for _, t in ipairs(TRADE) do
      local id = t[2] ~= "header" and tonumber(string.match(t[3] or "", "enchant:(%d+)"))
      if id then out[#out + 1] = id end
    end
    return out
  end,
  GetRecipeInfo = function() return { learned = true } end,
  GetBaseProfessionInfo = function() return { professionName = "Tailoring" } end,
}
"""

# Two gear recipes and their materials:
#  Green Robe (Tailoring 50): 2 Bolt (crafted from 2 Cloth each) + 1 Thread (vendor 10c; AH 1c is ignored).
#  Blue Hat (Tailoring 120): 1 Rare Dye (no price).
#  Green Shield (Blacksmithing 30): 1 Bar (AH 500c).
DATA = r"""
DufforthTweaksHelperProfessions = { "Blacksmithing", "Tailoring" }
DufforthTweaksHelperVendor = { [2] = 10 }
DufforthTweaksHelperMaterialCrafts = { [3] = { 1, { 1, 2 } } }
DufforthTweaksHelperCrafts = {
  { 100, 2, 50, 900, 1, 2, 30, 4, 0, "Green Robe", { 3, 2, 2, 1 } },
  { 101, 2, 120, 901, 1, 3, 28, 4, 555, "Blue Hat", { 4, 1 } },
  { 102, 1, 30, 902, 1, 2, 30, 4, -1, "Green Shield", { 5, 1 } },
  { 103, 2, 60, 903, 1, 2, 30, 4, 0, "Costly Gloves", { 5, 9 } },
}
DufforthTweaksHelperPrices = { at = 1000, ["forever.normal.horde.us"] = {
  [1] = 20, [2] = 1, [5] = 500, [11083] = 1000, [11082] = 4000, [11084] = 6000, [900] = 2000 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
lua.execute(MOCK)
for name in ("Core.lua", "Disenchant.lua"):
    lua.execute(source(name))
lua.execute(DATA)
for _part in ("Crafting.lua", "CraftingView.lua", "CraftingStock.lua", "CraftingTab.lua"):
    lua.execute(source(_part))
g = lua.globals()
C = g.DufforthTweaksHelperCrafting
market = "forever.normal.horde.us"
prices = g.DufforthTweaksHelperPrices[market]
fails = []


def check(name, ok):
    print(("ok   " if ok else "FAIL ") + name)
    if not ok:
        fails.append(name)


check("vendor price always wins, even over a cheaper auction", C.MaterialCost(2, prices) == (10, "vendor"))
check("auction price when no vendor sells it", C.MaterialCost(1, prices) == (20, "auction"))
check("crafted materials cost their own materials", C.MaterialCost(3, prices) == (40, "crafted"))
check("no price at all", C.MaterialCost(4, prices) is None)

robe = C.Evaluate(g.DufforthTweaksHelperCrafts[1], market, g.DufforthTweaksHelperPrices)
de_value = (0.75 * 1.5 * 1000 + 0.2 * 1.5 * 4000 + 0.05 * 6000) * 0.95
check("cost adds every material", robe.cost == 2 * 40 + 10)
check("value is the average disenchant value", abs(robe.value - de_value) < 1e-6)
check("profit is value minus cost", abs(robe.profit - (de_value - 90)) < 1e-6 and robe.profession == "Tailoring")
check("its own auction price is kept for the hover", robe.ah == 2000)
check("each material says where its price comes from",
      [robe.parts[i].source for i in (1, 2)] == ["crafted", "vendor"])

known = C.Known()
options = C.Options()
options.onlyKnown = True  # the tab's default is off since 4.38.1; this sim covers the filter itself


def names(professions):
    rows = C.Recommend(lua.table_from(professions), known, options, market, g.DufforthTweaksHelperPrices)
    return [rows[i].name for i in range(1, len(rows) + 1)]


check("only your professions and skill", names({"Tailoring": 100}) == ["Green Robe"])
options.showHigher = True
check("above my skill adds harder recipes (if they have prices)", names({"Tailoring": 100}) == ["Green Robe"])
options.showHigher = False
check("another profession, another list", names({"Blacksmithing": 40}) == ["Green Shield"])
check("no matching profession, no rows", names({"Mining": 300}) == [])
options.onlyProfit = False
check("untick only profitable to see losses too", names({"Tailoring": 100}) == ["Green Robe", "Costly Gloves"])
options.onlyProfit = True

# Opening the Tailoring window remembers the recipes you know; then unknown ones hide.
g.TRADE = lua.table_from([lua.table_from(["Cloth", "header", None]), lua.table_from(["Costly Gloves", "optimal", "|cffffd000|Henchant:103|h[Costly Gloves]|h|r"])])
check("the profession window is watched", g.EVENTS["TRADE_SKILL_SHOW"] is True)
check("scanning reads the recipes", C.ScanOpenProfession() == 1 and known.spells[103] is True and known.scanned.Tailoring is True)
check("only recipes I know hides the robe now", names({"Tailoring": 100}) == [])
options.onlyKnown = False
check("untick it to see what's worth learning", names({"Tailoring": 100}) == ["Green Robe"])
options.onlyKnown = True
check("other professions aren't hidden before you open them", names({"Blacksmithing": 40}) == ["Green Shield"])
check("professions read from the game", g.DufforthTweaksHelper.Professions() is None)
lua.execute("GetProfessions = function() return 1, 2 end; GetProfessionInfo = function(i) if i == 1 then return 'Tailoring', nil, 150, 300, nil, nil, 197, 5 else return 'Enchanting', nil, 80, 300, nil, nil, 333, 0 end end")
prof = g.DufforthTweaksHelper.Professions()
check("profession skill includes bonuses", prof.Tailoring == 155 and prof.Enchanting == 80)
check("Enchanting skill for the tooltips", g.DufforthTweaksHelperDE.EnchantingSkill() == 80)

# Materials under each item, each with a Search button (user, 2026-11-15: "craft to de tab does not have the search button and
# i dont see the mats needed under each item").
lua.execute("""
DR = DufforthTweaksHelperCrafting.DisplayRows({ { product = 10, name = "Gloves", parts = { { id = 2, count = 3 }, { id = 4, count = 1 } } },
  { product = 11, name = "Boots", parts = { { id = 2, count = 5 } } } })
""")
check("craft view: the item, then each of its materials", lua.eval("#DR") == 5 and lua.eval("DR[1].result.product") == 10
      and lua.eval("DR[2].part.id") == 2 and lua.eval("DR[3].part.id") == 4 and lua.eval("DR[4].result.product") == 11)
check("craft view: a material row knows its item", lua.eval("DR[2].of.product") == 10 and lua.eval("DR[5].of.product") == 11)
check("craft view: what to search for: the item, or the material and how many",
      lua.eval("(DufforthTweaksHelperCrafting.SearchItem(DR[1]))") == 10 and lua.eval("(select(2, DufforthTweaksHelperCrafting.SearchItem(DR[2])))") == 3)

# What you have next to each material, and a Craft button (user, 2026-11-15).
check("craft view: what you have, green when it's enough", "have 5" in lua.eval("DufforthTweaksHelperCrafting.HaveText(5, 2)") and "40ff40" in lua.eval("DufforthTweaksHelperCrafting.HaveText(5, 2)"))
check("craft view: red when it's short", "have 1" in lua.eval("DufforthTweaksHelperCrafting.HaveText(1, 3)") and "ff5555" in lua.eval("DufforthTweaksHelperCrafting.HaveText(1, 3)"))
lua.execute("""
CRAFTED = 0
DufforthTweaksHelperLeveling = DufforthTweaksHelperLeveling or {}
DufforthTweaksHelperLeveling.FindOpenRecipe = function(spell, name) if spell == 77 then return { available = 3, craft = function(n) CRAFTED = CRAFTED + n end } end end
CR = DufforthTweaksHelperCrafting.CraftFor({ spell = 77, name = "Gloves" })
""")
check("craft view: the recipe in the open profession window, how many you can make", lua.eval("CR.available") == 3)
lua.execute("CR.craft(1)")
check("craft view: Craft makes one", lua.eval("CRAFTED") == 1)
check("craft view: no profession window, no Craft", lua.eval("DufforthTweaksHelperCrafting.CraftFor({ spell = 9, name = 'x' })") is None)

# Bind on Pickup gear can't be mailed to an enchanter alt (user, 2026-11-29: "why is showing me items i cannot send to my DE alt").
lua.execute("""
DufforthTweaksHelperCrafts = {
  { 200, 1, 125, 950, 1, 3, 30, 4, 0, "Bound Helm", { 1, 1 } },
  { 201, 1, 30, 951, 1, 2, 30, 4, 0, "Open Shield", { 1, 1 } },
}
DufforthTweaksHelperBoP = { [950] = true }
""")
fresh = C.Known("Testchar")


def view(professions):
    rows = C.Recommend(lua.table_from(professions), fresh, options, market, g.DufforthTweaksHelperPrices)
    return {rows[i].name: rows[i].who for i in range(1, len(rows) + 1)}, rows.hidden


check("blacksmith without Enchanting: no BoP row, BoE goes to the enchanter, one hidden",
      view({"Blacksmithing": 189}) == ({"Open Shield": "mail"}, 1))
check("same blacksmith with Enchanting disenchants both",
      view({"Blacksmithing": 189, "Enchanting": 200}) == ({"Bound Helm": "self", "Open Shield": "self"}, 0))
check("Enchanting 1, no refusal recorded: the game may let it (Forever has no Classic brackets)",
      view({"Blacksmithing": 189, "Enchanting": 1}) == ({"Bound Helm": "self", "Open Shield": "self"}, 0))
g.DufforthTweaksHelperDE.RecordRefusal(lua.table_from({"level": 30}), 1)
check("the game refused this level at skill 1: BoP hidden, BoE mailed",
      view({"Blacksmithing": 189, "Enchanting": 1}) == ({"Open Shield": "mail"}, 1))

# What the user sees on the tab: the summary or empty line says why, the hover says who disenchants.
lua.execute("""
TIP = {}
GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end, AddLine = function(_, t) TIP[#TIP + 1] = t end,
  AddDoubleLine = function(_, a, b) TIP[#TIP + 1] = a .. " = " .. tostring(b) end }
local function any()
  local o = { text = "", scripts = {} }
  return setmetatable(o, { __index = function(_, k)
    if k == "SetText" then return function(s, t) s.text = t end end
    if k == "SetScript" then return function(s, n, f) s.scripts[n] = f end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return any() end end
    if k == "IsVisible" then return function() return true end end
    if k == "GetHeight" then return function() return 400 end end
    if k:match("^%u") then return function() end end
  end })
end
LINES = {}
CreateFrame = function(kind, _, parent) local f = any(); if kind == "Button" and parent == PANEL then LINES[#LINES + 1] = f end; return f end
PANEL = any()
DufforthTweaksHelper.ArrowButton = function() return any() end
DufforthTweaksHelper.MarketName = function() return "forever.normal.horde.us" end
DufforthTweaksHelper.CharacterKey = function() return "Testalt" end
DufforthTweaksHelper.Professions = function() return { Blacksmithing = 189 } end
DufforthTweaksHelperLocale = DufforthTweaksHelperLocale or { Prof = function(p) return p end }
DufforthTweaksHelperCrafting.Options().showAll = true  -- this block covers the hover and summary text, not the achievable filter
DufforthTweaksHelperCrafting.BuildPanel(PANEL, 450)
DufforthTweaksHelperCrafting.Refresh()
""")
check("the summary line says why recipes are hidden", "1 hidden" in lua.eval("PANEL.count.text") and "Bind on Pickup" in lua.eval("PANEL.count.text"))
lua.execute("LINES[3].scripts.OnEnter(LINES[3])")
check("hover: mail it to your enchanter", "mail to your enchanter" in lua.eval("table.concat(TIP, '|')"))
lua.execute("DufforthTweaksHelperCrafts[2] = nil; DufforthTweaksHelperCrafting.Refresh()")
check("empty list says why in plain words", "Bind on Pickup" in lua.eval("PANEL.empty.text") and "mail" in lua.eval("PANEL.empty.text"))
lua.execute("TIP = {}; DufforthTweaksHelper.Professions = function() return { Blacksmithing = 189, Enchanting = 200 } end; DufforthTweaksHelperCrafting.Refresh(); LINES[3].scripts.OnEnter(LINES[3])")
check("hover: you disenchant it", "you disenchant it" in lua.eval("table.concat(TIP, '|')"))
check("the shipped recipes mark Crusader's Chain Helm as Bind on Pickup", "[250502]=true" in source("Crafts.lua"))

# ---- UDD: an alt's first visit to the same profession must not inherit the main's recipes ----
lua.execute(r"""
DufforthTweaksHelperDB = { crafting = { known = {
  ["Testchar-"] = { spells = { [100] = true }, scanned = { Tailoring = true } },
  ["Testchar-Realm"] = { spells = { [100] = true }, scanned = { Tailoring = true } } } } }
WHO = "Player-1-000A"
UnitGUID = function() return WHO end
UnitName = function() return "Testchar", "Mainlast" end
DufforthTweaksHelper.CharacterKey = nil
TRADE = { { "Green Robe", "optimal", "|cff|Henchant:100|h[x]|h|r" }, { "Blue Hat", "optimal", "|cff|Henchant:101|h[x]|h|r" } }
MAIN = DufforthTweaksHelperCrafting.Known()
DufforthTweaksHelperCrafting.ScanOpenProfession()
""")
check("old first-name lists are dropped once (owner can't be told apart)", lua.eval("DufforthTweaksHelperDB.crafting.known['Testchar-'] == nil and DufforthTweaksHelperDB.crafting.known['Testchar-Realm'] == nil"))
check("main: scan records the recipes under its own id", lua.eval("MAIN.spells[100] == true and MAIN.spells[101] == true and MAIN.scanned.Tailoring == true"))
lua.execute('WHO = "Player-1-000B"; ALT = DufforthTweaksHelperCrafting.Known()')
check("alt at skill 1 (same profession): nothing known, not scanned", lua.eval("next(ALT.spells) == nil and ALT.scanned.Tailoring ~= true"))
lua.execute("""DufforthTweaksHelperCrafts = { { 100, 2, 50, 900, 1, 2, 30, 4, 0, "Green Robe", { 3, 2, 2, 1 } } }
DufforthTweaksHelperPrices = { at = 1000, ["forever.normal.horde.us"] = { [1] = 20, [2] = 1, [5] = 500, [11083] = 1000, [11082] = 4000, [11084] = 6000, [900] = 2000 } }""")
lua.execute("OPT = { onlyKnown = true, onlyProfit = true, showHigher = false }")
rows = lua.eval("DufforthTweaksHelperCrafting.Recommend({ Tailoring = 100 }, ALT, OPT, 'forever.normal.horde.us', DufforthTweaksHelperPrices)")
check("alt: 'Only recipes I know' hides nothing before its first scan (Green Robe still listed)", rows[1] is not None and rows[1].name == "Green Robe")
check("alt: Green Robe is not labelled known and the profession is unscanned", rows[1].known is False and rows[1].scanned is False)
lua.execute('WHO = "Player-1-000A"; MROWS = DufforthTweaksHelperCrafting.Recommend({ Tailoring = 100 }, DufforthTweaksHelperCrafting.Known(), OPT, "forever.normal.horde.us", DufforthTweaksHelperPrices); WHO = "Player-1-000B"')
check("main: Green Robe is known", lua.eval("MROWS[1].known == true"))
lua.execute('DufforthTweaksHelperCrafting.ScanOpenProfession(); WHO = "Player-1-000A"')
check("main's list is unchanged after the alt scanned", lua.eval("DufforthTweaksHelperCrafting.Known() == MAIN and MAIN.spells[101] == true"))
# same first name: UnitName is the first name only, so the old key was identical
lua.execute('UnitName = function() return "Testchar" end; WHO = "Player-1-000C"; TWIN = DufforthTweaksHelperCrafting.Known()')
check("two characters sharing a first name keep separate lists", lua.eval("TWIN ~= MAIN and next(TWIN.spells) == nil and TWIN.scanned.Tailoring ~= true"))

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
