"""Runs the Leveling tab's planner outside the game: skill-up chances, the cheapest recipe per
point, learning costs by faction, selling back what you make, caps and the shopping list.

    python tests/addon/leveling_sim.py
"""
import os
from parts import expand
import re
import sys
import lupa.lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")


def source(name):
    return open(os.path.join(ADDON, name), encoding="utf-8").read()


MOCK = r"""
-- Like the game: %d with a number that has decimals is an error (plain Lua 5.1 just truncates).
local realFormat = string.format
string.format = function(pattern, ...)
  local args, i = { ... }, 0
  for spec in string.gmatch(pattern, "%%[-+ #0]*%d*%.?%d*([%a%%])") do
    if spec ~= "%" then
      i = i + 1
      if (spec == "d" or spec == "i") and type(args[i]) == "number" and args[i] ~= math.floor(args[i]) then
        error("bad argument #" .. (i + 1) .. " to 'format' (number has no integer representation)", 2)
      end
    end
  end
  return realFormat(pattern, ...)
end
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
FACTION = "Horde"
UnitFactionGroup = function() return FACTION end
SKILLS = { { "Tailoring", false, false, 40, 0, 0, 75 } }
-- Forever lists professions with GetProfessions / GetProfessionInfo(index) -> name, icon, rank, max, abilities, offset, skillLine, modifier.
SKILLAPI = { list = function() local t = {} for i = 1, #SKILLS do t[i] = i end return unpack(t) end,
  info = function(i) local k = SKILLS[i]; return k[1], nil, k[4], k[7], 0, 0, 0, 0 end }
GetProfessions, GetProfessionInfo = SKILLAPI.list, SKILLAPI.info
"""

# Tailoring (profession 2). Materials: 1 Cloth (AH 10c), 2 Thread (vendor 5c), 3 Dye (AH 100c).
#  Bolt     learn 1,  yellow 25, gray 35: 2 Cloth             -> 20c; sells 1c to a vendor
#  Shirt    learn 1,  yellow 50, gray 70: 3 Cloth + 1 Thread  -> 35c
#  Vest     learn 30, yellow 60, gray 90: 2 Cloth + 1 Thread  -> 25c, trainer: Horde 50c, Alliance 10c
#  Gloves   learn 30, yellow 60, gray 90: 1 Cloth             -> 10c, recipe item 900 (vendor 5000c, AH 3000c)
#  Robe     learn 40, yellow 70, gray 100: 4 Cloth            -> 40c, product sells 200c on the AH
#  Fancy    learn 1, yellow 10, gray 20: 1 Mystery (no price)
DATA = r"""
DufforthTweaksHelperProfessions = { "Blacksmithing", "Tailoring" }
DufforthTweaksHelperVendor = { [2] = 5 }
DufforthTweaksHelperMaterialCrafts = {}
DufforthTweaksHelperLevelRecipes = {
  { 10, 2, 1, 25, 35, 500, 1, 1, "Bolt", "s", 0, { 1, 2 } },
  { 11, 2, 1, 50, 70, 501, 1, 0, "Shirt", "s", 0, { 1, 3, 2, 1 } },
  { 12, 2, 30, 60, 90, 502, 1, 0, "Vest", "t", 0, { 1, 2, 2, 1 } },
  { 13, 2, 30, 60, 90, 503, 1, 0, "Gloves", "v", 900, { 1, 1 } },
  { 14, 2, 40, 70, 100, 504, 1, 0, "Robe", "s", 0, { 1, 4 } },
  { 15, 2, 1, 10, 20, 505, 1, 0, "Fancy", "s", 0, { 4, 1 } },
  { 16, 1, 1, 50, 90, 506, 1, 0, "Smithing", "s", 0, { 1, 1 } },
}
DufforthTweaksHelperLevelNPCs = { { "Horde Trainer", "Tailor", "H", "Orgrimmar", 63.1, 45.2 }, { "Alliance Trainer", "", "A", "Elwynn Forest", 40, 50 }, { "Goblin", "", "", "Tanaris", 50, 28 } }
DufforthTweaksHelperLevelTrainers = { [12] = { 1, 50, 30, 2, 10, 30 } }
DufforthTweaksHelperLevelVendors = { [900] = { 3, 5000, 1 } }
PRICES = { [1] = 10, [2] = 1, [504] = 200, [900] = 3000 }
SOLD = { [504] = { 7000 }, [505] = { 7000 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
lua.execute(MOCK)
lua.execute(DATA)
for name in expand(("Crafting.lua", "Leveling.lua")):
    lua.execute(source(name))
g = lua.globals()
V = g.DufforthTweaksHelperLeveling
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"   [{detail}]" if detail != "" else ""))
    if not ok:
        fails.append(name)


lua.execute("function R(spell) for _, r in ipairs(DufforthTweaksHelperLevelRecipes) do if r[1] == spell then return r end end end")
lua.execute("""function PLAN(skill, target, options, known)
  known = known or { spells = {}, scanned = {} }
  local side = FACTION == "Horde" and "H" or "A"
  P = DufforthTweaksHelperLeveling.Plan(2, skill, target, known, options or { unlearned = true, resale = true, travel = true }, PRICES, side, SOLD)
  local out = {}
  for _, s in ipairs(P.steps) do out[#out + 1] = s.recipe[9] .. " " .. s.from .. "-" .. s.to end
  return table.concat(out, ", ")
end""")

# Chances follow the game's colors.
check("orange: always a point", lua.eval("DufforthTweaksHelperLeveling.Chance(R(11), 30)") == 1)
check("yellow/green: (gray - skill) / (gray - yellow)", abs(lua.eval("DufforthTweaksHelperLeveling.Chance(R(11), 60)") - 0.5) < 1e-9)
check("gray: no points", lua.eval("DufforthTweaksHelperLeveling.Chance(R(11), 70)") == 0)
check("not learnable yet: no points", lua.eval("DufforthTweaksHelperLeveling.Chance(R(12), 29)") == 0)
check("green starts halfway between yellow and gray", lua.eval("DufforthTweaksHelperLeveling.Green(R(11))") == 60 and lua.eval("DufforthTweaksHelperLeveling.Color(R(11), 61)") == "green")

# The plan.
plan = lua.eval("PLAN(1, 75)")
check("cheapest per point: Bolt while orange, then the cheaper recipes as they open", plan.startswith("Bolt 1-"), plan)
check("Fancy is never used: one material has no price", "Fancy" not in plan)
check("other professions' recipes are ignored", "Smithing" not in plan)
check("Robe pays its materials back, so it beats losing the gold on Vest", "Robe 40-" in lua.eval("PLAN(40, 75)"), lua.eval("PLAN(40, 75)"))
plan = lua.eval("PLAN(1, 75)")
check("plan reaches the cap", lua.eval("P.reached") == 75 and lua.eval("P.stoppedAt") is None)
check("totals add up", lua.eval("P.total") == lua.eval("P.materials - P.resale + P.learning"))
crafts = lua.eval("(function() local n = 0; for _, s in ipairs(P.steps) do n = n + s.crafts end; return n end)()")
check("crafts add up", crafts == lua.eval("P.crafts"))
# The plan returns the most gold without gambling (user, 2026-11-29): a vendor, or fast auction sales only.
lua.execute("PRICES[505] = 100000; PRICES[4] = 1")
lua.eval("PLAN(1, 15)")
check("a fast seller that pays more than it costs wins, and its sale counts",
      lua.eval("P.steps[1].recipe[9]") == "Fancy" and lua.eval("P.steps[1].back") == lua.eval("P.steps[1].crafts") * 95000 and lua.eval("P.total") < 0, lua.eval("P.total"))
lua.execute("SOLD[505] = { 19 }")
lua.eval("PLAN(1, 15)")
check("an item that barely sells counts at the vendor's price only", lua.eval("P.total") >= 0, lua.eval("P.total"))
lua.execute("SOLD[505] = { 35 }; R(15)[8] = 7")
lua.eval("PLAN(1, 10)")
check("no more than a day of sales counts at the auction house, the rest at the vendor",
      lua.eval("P.steps[1].atAH") == 5 and lua.eval("P.steps[1].back") == 5 * 95000 + (lua.eval("P.steps[1].crafts") - 5) * 7,
      (lua.eval("P.steps[1].atAH"), lua.eval("P.steps[1].back")))
lua.execute("R(15)[8] = 200000")
lua.eval("PLAN(1, 10)")
check("a vendor that pays more than the auction house takes them all", lua.eval("P.steps[1].atAH") == 0 and lua.eval("P.steps[1].back") == lua.eval("P.steps[1].crafts") * 200000)
lua.execute("R(15)[8] = 0; SOLD[505] = { 7000, 500 }")
lua.eval("PLAN(1, 10)")
check("a price spike above the usual price counts at the usual", lua.eval("P.steps[1].back") == lua.eval("P.steps[1].crafts") * 475, lua.eval("P.steps[1].back"))
lua.execute("SOLD[505] = { 7000 }")
lua.execute("PRICES[505] = nil; PRICES[4] = nil")

plan_no_resale = lua.eval("PLAN(1, 75, { unlearned = true, resale = false, travel = true })")
check("without selling back, Vest stays to the cap: no change for the last few points", "Vest 30-75" in plan_no_resale, plan_no_resale)

plan_known = lua.eval("PLAN(30, 60, { unlearned = false, resale = false })")
check("only known recipes: no trainer or vendor recipes", "Vest" not in plan_known and "Gloves" not in plan_known, plan_known)
plan_learn = lua.eval("PLAN(30, 60, { unlearned = true, resale = false, travel = true })")
check("unknown recipes join when cheaper overall", "Gloves" in plan_learn or "Vest" in plan_learn, plan_learn)
check("learning cost is counted once", lua.eval("P.learning") in (50, 3000), lua.eval("P.learning"))

# Learning: faction and vendor vs auction.
lua.execute('A, K, PL = DufforthTweaksHelperLeveling.Acquire(R(12), { spells = {} }, "H", PRICES)')
check("Horde pays the Horde trainer", lua.eval("A") == 50 and lua.eval("K") == "trainer" and lua.eval("PL[1].npc[1]") == "Horde Trainer")
lua.execute('A, K, PL = DufforthTweaksHelperLeveling.Acquire(R(12), { spells = {} }, "A", PRICES)')
check("Alliance pays the Alliance trainer", lua.eval("A") == 10 and lua.eval("PL[1].npc[4]") == "Elwynn Forest")
lua.execute('A, K = DufforthTweaksHelperLeveling.Acquire(R(13), { spells = {} }, "H", PRICES)')
check("a recipe cheaper on the auction house than at the vendor", lua.eval("A") == 3000 and lua.eval("K") == "auction")
lua.execute('A, K = DufforthTweaksHelperLeveling.Acquire(R(13), { spells = { [13] = true } }, "H", PRICES)')
check("a recipe you know costs nothing", lua.eval("A") == 0 and lua.eval("K") == "known")
lua.execute('PRICES[900] = nil; A, K, PL = DufforthTweaksHelperLeveling.Acquire(R(13), { spells = {} }, "A", PRICES); PRICES[900] = 3000')
check("neutral vendors serve both sides", lua.eval("A") == 5000 and lua.eval("K") == "vendor" and lua.eval("PL[1].npc[1]") == "Goblin")

# Selling back: the better of auction after the cut and vendor.
check("a fast seller counts the auction price after the 5% cut", lua.eval("DufforthTweaksHelperLeveling.Sale(R(14), PRICES, SOLD)")[1] == 190)
check("with no sales data only the vendor counts", lua.eval("DufforthTweaksHelperLeveling.Sale(R(14), PRICES, nil)")[1] is None)

# Stopping and shopping.
lua.execute("PRICES[1] = nil")
check("no prices: the plan stops and says where", lua.eval("PLAN(1, 75)") == "" and lua.eval("P.stoppedAt") == 1)
lua.execute("PRICES[1] = 10")
lua.eval("PLAN(1, 75)")
lua.execute("SHOP = DufforthTweaksHelperLeveling.ShoppingList(P)")
cloth = lua.eval("(function() for _, t in ipairs(SHOP) do if t.id == 1 then return t.count end end end)()")
expected = lua.eval("(function() local n = 0; for _, s in ipairs(P.steps) do for _, p in ipairs(s.candidate.parts) do if p.id == 1 then n = n + p.count * s.crafts end end end; return n end)()")
check("shopping list totals each material", cloth == expected and cloth > 0, cloth)

# A craft with a cooldown is never a leveling step (user, 2026-11-29: "a waste of cd to ... transmute gold").
lua.execute("""table.insert(DufforthTweaksHelperLevelRecipes, { 17, 2, 1, 70, 90, 507, 1, 5000, "Transmute: Cloth to Gold", "s", 0, { 2, 1 } })
table.insert(DufforthTweaksHelperLevelRecipes, { 18560, 2, 1, 70, 90, 508, 1, 5000, "Mooncloth", "s", 0, { 2, 1 } })""")
cd = lua.eval("PLAN(1, 75, nil, { spells = { [17] = true, [18560] = true }, scanned = {} })")
check("cooldown recipes (transmutes, Mooncloth) are never planned, even known and cheapest", "Transmute" not in cd and "Mooncloth" not in cd and cd != "", cd)
check("nor suggested for making a material", lua.eval("DufforthTweaksHelperLeveling.MakerOf(507, 2, 300)") is None)
lua.execute("table.remove(DufforthTweaksHelperLevelRecipes); table.remove(DufforthTweaksHelperLevelRecipes)")

# Green when the whole route is cheaper with it (user, 2026-11-29), while 1 craft in 8 still gives a point.
# expensive gree recipes that is not leveling up to often").
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 20, 2, 1, 30, 50, 600, 1, 0, "Old", "s", 0, { 2, 1 } },      -- cheap, green from 40
  { 21, 2, 1, 40, 60, 601, 1, 0, "Newer", "s", 0, { 1, 3 } },    -- six times the price, orange to 40
}""")
g1 = lua.eval("PLAN(1, 59, { unlearned = true, resale = false })")
check("a green recipe is used when the route is cheaper with it", g1 == "Old 1-39, Newer 39-59", g1)
check("with only green left it still plans", lua.eval("P.reached") == 59, g1)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP")

# Current prices (user, 2026-11-29: "check the current prices from AH and need to update dinamically").
lua.execute("""DufforthTweaksHelperPrices = { at = 1000 }
NOW = 1000 + 5 * 86400; time = function() return NOW end
AGE = { [1] = 0, [2] = 9 }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [1] = 77, [2] = 88 })[id] end,
  GetAuctionAgeByItemID = function(_, id) return AGE[id] end } } }
C_AuctionHouse = { GetCommoditySearchResultInfo = function(id) return { unitPrice = 33 } end,
  GetNumItemSearchResults = function() return 2 end,
  GetItemSearchResultInfo = function(_, i) return { buyoutAmount = ({ 500, 400 })[i], quantity = 1 } end }
function LIVE(id) local p = DufforthTweaksHelperLeveling.LivePrices("m", { [1] = 10, [2] = 20, [3] = 30 }); return p[id] end""")
check("prices: Auctionator's newer scan beats the download", lua.eval("LIVE(1)") == 77)
check("prices: an Auctionator scan older than the download loses", lua.eval("LIVE(2)") == 20)
check("prices: without a newer one, the download", lua.eval("LIVE(3)") == 30)
check("prices: your own search wins", lua.eval('DufforthTweaksHelperLeveling.ReadSearch("m", "COMMODITY_SEARCH_RESULTS_UPDATED", 1)') is True and lua.eval("LIVE(1)") == 33)
lua.execute('DufforthTweaksHelperLeveling.ReadSearch("m", "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3 })')
check("prices: an item search keeps the cheapest buyout", lua.eval("LIVE(3)") == 400)
lua.execute("NOW = NOW + 3 * 86400")
check("prices: an old search gives way to a newer scan", lua.eval("LIVE(1)") == 77)
check("prices: the auction search events are watched", lua.eval("EVENTS.COMMODITY_SEARCH_RESULTS_UPDATED and EVENTS.ITEM_SEARCH_RESULTS_UPDATED") is True)
lua.execute("Auctionator = nil; C_AuctionHouse = nil; DufforthTweaksHelperPrices = nil; DufforthTweaksHelperDB.leveling.seenPrices = nil; time = function() return 1000 end")

# As few recipes as possible (user, 2026-11-29: "do not make me change recipes every 5 levels").
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 30, 2, 1, 70, 90, 700, 1, 0, "Steady", "s", 0, { 1, 2 } },   -- 20c, orange to 70
  { 31, 2, 20, 25, 35, 701, 1, 0, "Blip", "s", 0, { 1, 1 } },    -- 10c, but only 20 to 30
}""")
few = lua.eval("PLAN(1, 70, { unlearned = true, resale = false })")
check("a cheaper recipe good for only a few points doesn't force two changes", few == "Steady 1-70", few)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP")

# Small saving, no change (user, 2026-12-20: "don't change recipes a lot if the saving is small"): a recipe stays while
# it is green and still lands a point one try in eight, when the next recipe would cost about the same per point.
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 60, 2, 1, 20, 60, 800, 1, 0, "Old", "s", 0, { 1, 1 } },         -- 10c a try; chance 0.25 at 50, 0.175 at 53
  { 61, 2, 1, 60, 80, 801, 1, 0, "Next", "s", 0, { 1, 8 } },        -- 80c a try, orange to 60
}""")
stay = lua.eval("PLAN(1, 53, { unlearned = true, resale = false })")
check("a small saving doesn't change the recipe for the last few points", stay == "Old 1-53", stay)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP")

# Little gold to spend (user, 2026-11-29): a dear craft doesn't win for what the auction house would pay later.
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 50, 2, 1, 40, 60, 900, 1, 0, "Cheap", "s", 0, { 1, 2 } },    -- 20c, sells to nobody
  { 51, 2, 1, 40, 60, 901, 1, 0, "Rich", "s", 0, { 1, 100 } },   -- 1000c, 5000c on the AH
  { 52, 2, 1, 40, 60, 902, 1, 0, "Close", "s", 0, { 3, 1 } },    -- 21c, 50c on the AH
}
PRICES[901] = 5000; SOLD[901] = { 7000 }; PRICES[3] = 21""")
purse = lua.eval("PLAN(1, 40)")
check("big auction profit doesn't make you spend a hundred times more", "Rich" not in purse, purse)
lua.execute("PRICES[902] = 50; SOLD[902] = { 7000 }")
purse = lua.eval("PLAN(1, 40)")
check("about as cheap: the one that sells well wins", purse == "Close 1-40", purse)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP; PRICES[901], PRICES[902], SOLD[901], SOLD[902], PRICES[3] = nil")

# Trainers (user, 2026-11-29): a capital city's trainer is used and preferred; no other trainer or vendor trips.
lua.execute("""KEEP, KT, KN = DufforthTweaksHelperLevelRecipes, DufforthTweaksHelperLevelTrainers, DufforthTweaksHelperLevelNPCs
DufforthTweaksHelperLevelNPCs = { { "City", "", "H", "Thunder Bluff", 1, 1 }, { "Far", "", "H", "Desolace", 1, 1 } }
DufforthTweaksHelperLevelTrainers = { [97] = { 1, 0, 1 }, [98] = { 2, 0, 1 } }
DufforthTweaksHelperLevelRecipes = {
  { 97, 2, 1, 40, 60, 960, 1, 0, "Capital", "t", 0, { 1, 3 } },
  { 98, 2, 1, 40, 60, 961, 1, 0, "Far away", "t", 0, { 1, 1 } },
}""")
home = lua.eval("PLAN(1, 40, { unlearned = true, resale = false })")
check("capital trainers are used, other trainers never", home == "Capital 1-40", home)
lua.execute("DufforthTweaksHelperLevelRecipes, DufforthTweaksHelperLevelTrainers, DufforthTweaksHelperLevelNPCs = KEEP, KT, KN")

# A master who only trains from 200 isn't suggested below it (user, 2026-11-29: Rogvar at Alchemy 195).
lua.execute("""DufforthTweaksHelperLevelTalk = { Rogvar = 200 }
PL = { { npc = { "Rogvar", "", "H", "Swamp of Sorrows" } }, { npc = { "Halsey", "", "H", "Undercity" } } }""")
check("below 200 Rogvar is left out", lua.eval('DufforthTweaksHelperLeveling.Open(PL, 195)[1].npc[1]') == "Halsey" and lua.eval('#DufforthTweaksHelperLeveling.Open(PL, 195)') == 1)
check("from 200 he's offered", lua.eval('#DufforthTweaksHelperLeveling.Open(PL, 200)') == 2)
check("real data: Troll's Blood Elixir is a recipe item, not Yelmak's", "\"Troll's Blood Elixir\",\"i\"" in source("LevelingData.lua"))
check("real data knows Rogvar trains from 200", '["Rogvar"]=200' in source("LevelingData.lua"))
lua.execute("DufforthTweaksHelperLevelTalk = nil")

# One visit per trainer (user, 2026-11-29): the rank trainer's recipes you can learn there and then, nothing later.
lua.execute("""KEEP, KT, KN = DufforthTweaksHelperLevelRecipes, DufforthTweaksHelperLevelTrainers, DufforthTweaksHelperLevelNPCs
DufforthTweaksHelperLevelNPCs = { { "Master", "", "H", "Undercity", 1, 1 }, { "Other", "", "H", "Desolace", 1, 1 } }
DufforthTweaksHelperLevelTrainers = { [80] = { 1, 0, 1 }, [81] = { 1, 0, 1 }, [82] = { 2, 0, 1 } }
DufforthTweaksHelperLevelRecipes = {
  { 80, 2, 140, 200, 220, 930, 1, 0, "Now", "t", 0, { 1, 2 } },
  { 81, 2, 170, 200, 220, 931, 1, 0, "Later", "t", 0, { 1, 1 } },
  { 82, 2, 140, 200, 220, 932, 1, 0, "Elsewhere", "t", 0, { 1, 1 } },
}
V = DufforthTweaksHelperLeveling.Visit(2, { how = "t", places = { { npc = { "Master" } } } }, 150)""")
check("one visit: only that trainer's recipes you can already learn", lua.eval("V[80]") is True and lua.eval("V[81]") is None and lua.eval("V[82]") is None)
visit = lua.eval("PLAN(150, 190, { unlearned = true, resale = false, visit = V })")
check("one visit: the plan uses that capital trainer and never one outside a capital", "Now 150-" in visit and "Elsewhere" not in visit, visit)
lua.execute("DufforthTweaksHelperLevelRecipes, DufforthTweaksHelperLevelTrainers, DufforthTweaksHelperLevelNPCs = KEEP, KT, KN")

# Green when it's very cheap and pays back (user, 2026-11-29).
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 90, 2, 1, 30, 50, 940, 1, 9, "Old green", "s", 0, { 1, 1 } },  -- 10c, vendor 9c, green from 40
  { 91, 2, 40, 80, 90, 941, 1, 0, "New dear", "s", 0, { 1, 10 } }, -- 100c, nothing back
}""")
g = lua.eval("PLAN(1, 50, { unlearned = true, resale = true })")
check("a very cheap green that pays back is kept past green", lua.eval("P.steps[1].recipe[9]") == "Old green" and lua.eval("P.steps[1].to") > 40, g)
lua.execute("DufforthTweaksHelperLevelRecipes[1][12] = { 1, 100 }")
g = lua.eval("PLAN(1, 50, { unlearned = true, resale = true })")
check("a green that is dearer than the orange one stops at green", lua.eval("P.steps[1].to") <= 40, g)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP")

# The goal is max skill without losing gold, not profit (user, 2026-11-29).
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 95, 2, 1, 40, 60, 950, 1, 0, "Loses", "s", 0, { 1, 2 } },     -- 20c, nothing back
  { 96, 2, 1, 40, 60, 951, 1, 0, "Pays back", "s", 0, { 1, 3 } }, -- 30c, sells for 100c
}
PRICES[951] = 100; SOLD[951] = { 7000 }""")
even = lua.eval("PLAN(1, 40)")
check("a bit dearer but you get the gold back: it wins over losing it", even == "Pays back 1-40", even)
lua.execute("DufforthTweaksHelperLevelRecipes[2][12] = { 1, 500 }; PRICES[951] = 100000")
even = lua.eval("PLAN(1, 40)")
check("profit doesn't make you spend a hundred times more", even == "Loses 1-40", even)
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP; PRICES[951], SOLD[951] = nil")

# Staying with a recipe (user, 2026-12-06: "if there is a recipe good enough to craft more times why i should be
# changing?"): a switch must save more than 10% of its span plus a floor; a grey recipe or a much cheaper one switches.
lua.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 60, 2, 1, 70, 90, 800, 1, 0, "Stay", "s", 0, { 1, 10 } },     -- 100c, orange to 70
  { 61, 2, 30, 70, 90, 801, 1, 0, "Near", "s", 0, { 1, 9 } },     -- 90c from 30: saves only 10c a point
}""")
stay = lua.eval("PLAN(1, 70, { unlearned = true, resale = false })")
check("switch penalty: a recipe that saves only a little is not worth changing to", stay == "Stay 1-70", stay)
check("switch penalty: the step says what the next option would save", lua.eval("P.steps[1].why.kept.name") == "Near" and lua.eval("P.steps[1].why.kept.saving") == 400,
      (lua.eval("P.steps[1].why.kept.name"), lua.eval("P.steps[1].why.kept.saving")))
check("switch penalty: cost per point, crafts and range are shown", lua.eval("P.steps[1].why.points") == 69 and lua.eval("P.steps[1].why.from") == 1 and abs(lua.eval("P.steps[1].why.perPoint") - 100) < 1e-6,
      lua.eval("P.steps[1].why.perPoint"))
lua.execute("DufforthTweaksHelperLevelRecipes[2][12] = { 1, 4 }")  # 40c: much cheaper
cheap = lua.eval("PLAN(1, 70, { unlearned = true, resale = false })")
check("a much cheaper recipe is switched to", cheap == "Stay 1-30, Near 30-70", cheap)
check("no 'kept' note when the plan did switch", lua.eval("P.steps[1].why.kept") is None)
lua.execute("""DufforthTweaksHelperLevelRecipes = {
  { 62, 2, 1, 30, 40, 802, 1, 0, "Soon grey", "s", 0, { 1, 10 } },  -- 100c, gray at 40
  { 63, 2, 30, 60, 90, 803, 1, 0, "Lasts", "s", 0, { 1, 11 } },     -- 110c, opens at 30, lasts
}""")
grey = lua.eval("PLAN(1, 60, { unlearned = true, resale = false })")
check("a recipe that goes grey is left for the next one", grey.startswith("Soon grey 1-") and "Lasts" in grey and lua.eval("P.steps[1].to") <= 40, grey)
lua.execute("table.remove(DufforthTweaksHelperLevelRecipes)")
lua.eval("PLAN(1, 40, { unlearned = true, resale = false })")
check("a step that runs to its recipe's gray point says it ends there", lua.eval("P.steps[1].why.ends") == "gray", lua.eval("P.steps[1].why.ends"))

# Expected crafts from the skill-up chance: one recipe, yellow 50, gray 70, points 50 to 60.
lua.execute("""DufforthTweaksHelperLevelRecipes = { { 64, 2, 1, 50, 70, 804, 1, 0, "Only", "s", 0, { 1, 10 } } }""")
lua.eval("PLAN(50, 60, { unlearned = true, resale = false })")
expected = sum(20 / (70 - at) for at in range(50, 60))
check("expected crafts add 1 / chance for each point", lua.eval("P.steps[1].why.crafts") == int(-(-(expected - 0.01) // 1)) and abs(lua.eval("P.crafts") - lua.eval("P.steps[1].why.crafts")) < 1e-9,
      (expected, lua.eval("P.crafts")))

# Resale only for fast sellers that really profit; otherwise vendor or disenchant, never slow auction sales.
lua.execute("""DufforthTweaksHelperLevelRecipes = { { 65, 2, 1, 60, 90, 805, 1, 30, "Sells", "s", 0, { 1, 10 } } }
PRICES[805] = 130; SOLD[805] = { 7000 }""")
S = lua.eval("{ DufforthTweaksHelperLeveling.Sale(R(65), PRICES, SOLD, 100) }")
check("resale: a fast seller that beats the materials by 15% counts at the auction price after the cut", abs(S[2] - 123.5) < 1e-6 and S[4] == "auction", S)
lua.execute("PRICES[805] = 120")
S = lua.eval("{ DufforthTweaksHelperLeveling.Sale(R(65), PRICES, SOLD, 100) }")
check("resale: a fast seller without a good profit counts at the vendor's price", S[2] is None and S[1] == 30, S)
lua.execute("PRICES[805] = 130; SOLD[805] = { 19 }")
S = lua.eval("{ DufforthTweaksHelperLeveling.Sale(R(65), PRICES, SOLD, 100) }")
check("resale: a slow seller counts at the vendor's price, never the auction", S[2] is None and S[1] == 30, S)
lua.eval("PLAN(1, 60, { unlearned = true, resale = true })")
check("resale: the plan's money back for a slow seller is the vendor's", lua.eval("P.resale") == lua.eval("P.crafts * 30") or lua.eval("P.steps[1].back") == lua.eval("P.steps[1].crafts * 30"), lua.eval("P.steps[1].back"))
lua.execute("DufforthTweaksHelperLevelRecipes = KEEP; PRICES[805], SOLD[805] = nil")

# Intermediate crafts (user, 2026-12-06: "craft until the craft is gray, green only if take less than 5 sec ... gray only if
# the saving is a lot or I get more gold back"). Material "Mat" (product 7): 2 Cloth = 20c a craft, yellow 30, gray 50, green 40.
lua.execute("""CAST = {}
C_Spell = C_Spell or {}; C_Spell.GetSpellInfo = function(id) return { name = "n", castTime = CAST[id] } end
KEEP, KP, KS = DufforthTweaksHelperLevelRecipes, PRICES, SOLD
PRICES = { [1] = 10, [7] = 5000 }; SOLD = { [7] = { 7000 } }
DufforthTweaksHelperLevelRecipes = {
  { 70, 2, 1, 30, 50, 7, 1, 0, "Mat", "s", 0, { 1, 2 } },
  { 71, 2, 1, 30, 50, 7, 2, 0, "Mat pair", "s", 0, { 1, 2 } },
  { 80, 2, 1, 60, 90, 810, 1, 0, "Uses", "s", 0, { 7, 5 } },
}
KN = { spells = {}, scanned = {} }
function MC(spell) return DufforthTweaksHelperLeveling.Candidate(R(spell), KN, { unlearned = true, resale = true }, PRICES, "H", SOLD) end
function CB(spell, skill, units, each) return DufforthTweaksHelperLeveling.CraftOrBuy(MC(spell), skill, units, each, 0) end""")
d = lua.eval("CB(70, 10, 10, 100)")
check("orange: craft it, for the skill", d.craft and d.color == "orange" and d.why == "skill", (d.color, d.why))
d = lua.eval("CB(70, 35, 10, 100)")
check("yellow: craft it, for the skill", d.craft and d.color == "yellow" and d.why == "skill", (d.color, d.why))
lua.execute("CAST[70] = 2000")
d = lua.eval("CB(70, 45, 10, 100)")
check("green and quick (2s): craft it", d.craft and d.color == "green" and d.cast == 2 and d.castKnown, (d.color, d.cast, d.why))
lua.execute("CAST[70] = 6000")
d = lua.eval("CB(70, 45, 10, 100)")
check("green but slow (6s): buy it, and say why", (not d.craft) and d.why == "cast" and d.cast == 6, (d.craft, d.why))
lua.execute("CAST[70] = 5000")
check("green at exactly 5s is already too slow", not lua.eval("CB(70, 45, 10, 100)").craft)
lua.execute("CAST[70] = 2000")
d = lua.eval("CB(70, 50, 10, 25)")
check("grey with a small saving: buy it", (not d.craft) and d.why == "small" and d.saving == 50, (d.craft, d.why, d.saving))
d = lua.eval("CB(70, 50, 1000, 100)")
check("grey with a big saving (30% and 1g): craft it", d.craft and d.why == "big", (d.craft, d.why, d.saving))
d = lua.eval("CB(70, 50, 200, 40)")
check("grey: 30% less isn't enough without 1g saved", (not d.craft) and d.saving >= 0.3 * 8000 and d.saving < 10000, (d.craft, d.why, d.saving))
d = lua.eval("CB(71, 50, 5, 12)")
check("grey: a surplus that sells fast for a profit makes it worth crafting", d.craft and d.why == "surplus" and d.surplus == 1, (d.craft, d.why, d.surplus))
lua.execute("SOLD[7] = { 19 }")
d = lua.eval("CB(71, 50, 5, 12)")
check("grey: a slow-selling surplus counts for nothing", (not d.craft) and d.why == "small", (d.craft, d.why))
lua.execute("""SOLD[7] = { 7000 }; PRICES[7] = 2000; CAST[80] = 1000; CAST[72] = 2000
DufforthTweaksHelperLevelRecipes = {
  { 72, 2, 1, 10, 20, 7, 1, 0, "Mat old", "s", 0, { 1, 2 } },   -- gray from 20
  { 80, 2, 1, 60, 90, 810, 1, 0, "Uses", "s", 0, { 7, 5 } },
}""")
lua.eval("PLAN(40, 60, { unlearned = true, resale = false })")
check("plan: a grey material with a big saving is crafted first, with the reason",
      lua.eval("#P.steps") == 2 and lua.eval("P.steps[1].prerequisite") is True and lua.eval("P.steps[1].decision.why") == "big", lua.eval("#P.steps"))
check("plan: the subcraft step shows the skill points it gives", lua.eval("P.steps[1].points") == 0 and lua.eval("P.bonusPoints") == 0, lua.eval("P.steps[1].points"))
lua.execute("DufforthTweaksHelperLevelRecipes[1][4], DufforthTweaksHelperLevelRecipes[1][5] = 80, 100")
lua.execute("""PRICES[7] = 2000
P = DufforthTweaksHelperLeveling.PlanLocked(2, 40, 60, { steps = { { spell = 80, from = 40, to = 60 } } }, { spells = {}, scanned = {} },
  { unlearned = true, resale = false }, PRICES, "H", SOLD)""")
check("plan: an orange subcraft gives a point per craft, counted in the plan",
      lua.eval("P.steps[1].prerequisite") is True and lua.eval("P.steps[1].points") == min(lua.eval("P.steps[1].crafts"), 60) and lua.eval("P.bonusPoints") == lua.eval("P.steps[1].points"), lua.eval("P.steps[1].points"))
lua.execute("DufforthTweaksHelperLevelRecipes[1][4], DufforthTweaksHelperLevelRecipes[1][5] = 10, 20")
lua.eval("PLAN(40, 60, { unlearned = true, resale = false })")
check("plan: time is counted, crafts x cast",
      lua.eval("P.seconds") == lua.eval("(function() local t = 0; for _, s in ipairs(P.steps) do t = t + s.crafts * s.cast end; return t end)()") and lua.eval("P.steps[1].cast") == 2 and lua.eval("P.seconds") > 0, lua.eval("P.seconds"))
lua.execute("PRICES[7] = 100")
lua.eval("PLAN(40, 60, { unlearned = true, resale = false })")
check("plan: a grey material with a small saving is bought, and the step says so",
      lua.eval("#P.steps") == 1 and lua.eval("P.steps[1].buy[7].why") == "small", lua.eval("#P.steps"))
check("plan: the shopping list keeps the bought material", lua.eval("DufforthTweaksHelperLeveling.ShoppingList(P)[1].id") == 7)
lua.execute("DufforthTweaksHelperLevelRecipes, PRICES, SOLD = KEEP, KP, KS")

# Speed: crafting time counts, and green points that take long are avoided (user, 2026-12-06).
lua.execute("""CAST = {}
C_Spell = C_Spell or {}; C_Spell.GetSpellInfo = function(id) return { name = "n", castTime = CAST[id] } end
KEEP, KP, KS = DufforthTweaksHelperLevelRecipes, PRICES, SOLD
PRICES = { [1] = 10 }; SOLD = {}
DufforthTweaksHelperLevelRecipes = {
  { 90, 2, 1, 40, 60, 950, 1, 0, "Quick", "s", 0, { 1, 1 } },
  { 91, 2, 1, 40, 60, 951, 1, 0, "Slow", "s", 0, { 1, 1 } },
}
CAST[90] = 1000; CAST[91] = 8000""")
sp = lua.eval("PLAN(1, 40, { unlearned = true, resale = false })")
check("speed: of two equally cheap recipes the one that crafts faster wins", sp == "Quick 1-40", sp)
lua.execute("""DufforthTweaksHelperLevelRecipes = {
  { 92, 2, 1, 30, 50, 952, 1, 0, "Old", "s", 0, { 1, 1 } },       -- cheap, green from 40
  { 93, 2, 1, 40, 70, 953, 1, 0, "Later", "s", 0, { 1, 3 } },     -- dearer, orange to 40
}
CAST[92] = 1000; CAST[93] = 1000""")
fast = lua.eval("PLAN(1, 50, { unlearned = true, resale = false })")
fast_to = lua.eval("P.steps[1].to")
lua.execute("CAST[92] = 5000")
slow = lua.eval("PLAN(1, 50, { unlearned = true, resale = false })")
slow_to = lua.eval("P.steps[1].to")
check("speed: a green recipe that takes long per point is left sooner than a quick one", slow_to < fast_to and slow_to <= 45, (fast, slow))
lua.execute("DufforthTweaksHelperLevelRecipes, PRICES, SOLD = KEEP, KP, KS")

# Making on the way what later steps would buy (user, 2026-12-06: "why im not using light leather craft ... a -9 copper loss and
# that gives me leveling ... i will use light leather in the next recipes"). Light: 10c, vendor 1c (net -9c), makes item 7.
# Cheap: 5c, sells for nothing. Uses: 2 of item 7 (100c each at the auction house) a craft.
lua.execute("""KEEP, KP, KS = DufforthTweaksHelperLevelRecipes, PRICES, SOLD
PRICES = { [1] = 10, [7] = 100 }; SOLD = {}
DufforthTweaksHelperLevelRecipes = {
  { 100, 2, 1, 30, 50, 7, 1, 1, "Light", "s", 0, { 1, 1 } },
  { 101, 2, 1, 100, 150, 820, 1, 0, "Uses", "s", 0, { 7, 2 } },
  { 102, 2, 1, 30, 50, 830, 1, 0, "Cheap", "s", 0, { 2, 1 } },   -- vendor Thread, 5c
}""")
lua.eval("PLAN(1, 60, { unlearned = true, resale = true })")
names = [lua.eval(f"P.steps[{i}].recipe[9]") for i in range(1, lua.eval("#P.steps") + 1)]
check("subcraft: the cheap recipe that makes a later material is a step of its own, before it is used", "Light" in names and "Uses" in names and names.index("Light") < names.index("Uses"), names)
check("subcraft: the later step doesn't buy what the earlier one made",
      lua.eval("(function() for _, s in ipairs(P.steps) do if s.recipe[9] == 'Uses' then return s.supplied and s.supplied[7] or (s.made and s.made[7] and 1) or 0 end end return 0 end)()") > 0)
check("subcraft: the shopping list buys less of it", lua.eval("(function() for _, t in ipairs(DufforthTweaksHelperLeveling.ShoppingList(P)) do if t.id == 7 then return t.count end end return 0 end)()") == 0
      or lua.eval("(function() for _, t in ipairs(DufforthTweaksHelperLeveling.ShoppingList(P)) do if t.id == 7 then return t.count end end return 0 end)()") < 2 * lua.eval("(function() for _, s in ipairs(P.steps) do if s.recipe[9] == 'Uses' then return s.crafts end end end)()"))
total_with = lua.eval("P.total")
lua.execute("PRICES[7] = nil")
lua.eval("PLAN(1, 60, { unlearned = true, resale = true })")
check("subcraft: without a use for it, the cheaper recipe is chosen instead", "Light" not in lua.eval("PLAN(1, 30, { unlearned = true, resale = true })"))
lua.execute("DufforthTweaksHelperLevelRecipes, PRICES, SOLD = KEEP, KP, KS")

# Bracket plans (user, 2026-12-06): brackets follow the trainer ranks.
def bracket(skill, pick=None):
    b = lua.eval("DufforthTweaksHelperLeveling.BracketOf(%d, %s)" % (skill, "nil" if pick is None else pick))
    return None if b is None else (b["from"], b["to"])
check("brackets: 1 is in 1-75", bracket(1) == (1, 75))
check("brackets: your skill to the bracket's end", bracket(40) == (40, 75))
check("brackets: at 75 the next rank's bracket", bracket(75) == (75, 150) and bracket(149) == (149, 150))
check("brackets: pick the next one", bracket(40, 1) == (75, 150) and bracket(200, 1) == (225, 300))
check("brackets: 225-300 is the last", bracket(230) == (230, 300) and bracket(250, 1) == (250, 300))
check("brackets: nothing to plan at 300", bracket(300) is None)
# A recipe that turned gray before its step ended: the next step starts at once, with no gap (4.38.2).
lua.execute("""KP = PRICES
LOCK = { steps = { { spell = 10, from = 1, to = 35 }, { spell = 11, from = 35, to = 70 } } }
OLDGRAY = R(10)[5]; R(10)[5] = 30
function LOCKED(skill, known)
  P = DufforthTweaksHelperLeveling.PlanLocked(2, skill, 70, LOCK, known or { spells = {}, scanned = {} }, { unlearned = true, resale = false }, PRICES, "H", SOLD, true)
  return P
end""")
lua.eval("LOCKED(31)")
check("bracket plan: a recipe that turned gray early is skipped and the next step starts at your skill",
      lua.eval("P.steps[1].recipe[9]") == "Shirt" and lua.eval("P.steps[1].from") == 31 and lua.eval("#P.broken") == 0, (lua.eval("P.steps[1].recipe[9]"), lua.eval("P.steps[1].from")))
lua.execute("R(10)[5] = OLDGRAY")
lua.eval("LOCKED(20)")
check("bracket plan: skill-ups only move along the saved steps", lua.eval("P.steps[1].recipe[9]") == "Bolt" and lua.eval("P.steps[1].from") == 20 and lua.eval("P.steps[2].recipe[9]") == "Shirt")
lua.eval("LOCKED(40)")
check("bracket plan: a step finished early is skipped", lua.eval("P.steps[1].recipe[9]") == "Shirt" and lua.eval("P.steps[1].from") == 40)
lua.execute("SKIPPED = { spells = {}, scanned = {}, skip = { [10] = true } }")
lua.eval("LOCKED(20, SKIPPED)")
check("bracket plan: a step that can't be done any more is named, the rest stays", lua.eval("P.broken[1]") == "Bolt" and lua.eval("#P.steps") >= 1, lua.eval("P.broken[1]"))

# Reading professions and the cap.
check("reads skill and cap", lua.eval('DufforthTweaksHelperLeveling.ReadProfessions().Tailoring.rank') == 40 and lua.eval('DufforthTweaksHelperLeveling.ReadProfessions().Tailoring.max') == 75)
check("faction side", lua.eval("DufforthTweaksHelperLeveling.Side()") == "H")
lua.execute("""GetProfessions = function() return nil, 7, nil, nil, 5, nil end
PROFS = { [7] = { "Schneiderei", nil, 87, 150, 0, 0, 197, 0 }, [5] = { "Cooking", nil, 40, 75, 0, 0, 185, 0 } }
GetProfessionInfo = function(i) return unpack(PROFS[i], 1, 8) end""")
check("reads every profession slot, even after an empty one, and matches by skill line",
      lua.eval("DufforthTweaksHelperLeveling.ReadProfessions().Tailoring.rank") == 87 and lua.eval("DufforthTweaksHelperLeveling.ReadProfessions().Tailoring.max") == 150)
lua.execute("GetProfessions, GetProfessionInfo = SKILLAPI.list, SKILLAPI.info")
check("profession windows (and Enchanting's craft window) are watched", lua.eval('EVENTS.TRADE_SKILL_SHOW and EVENTS.CRAFT_SHOW') is True)

# Real data: the generated file loads and plans every profession without errors.
real = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): real.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
real.execute(MOCK)
real.execute('DufforthTweaksHelperProfessions = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Leatherworking", "Mining", "Tailoring" }')
real.execute('DufforthTweaksHelperVendor = {}; DufforthTweaksHelperMaterialCrafts = {}')
real.execute(source("LevelingData.lua"))
for name in expand(("Crafting.lua", "Leveling.lua")):
    real.execute(source(name))
real.execute("""PR = {}
for _, r in ipairs(DufforthTweaksHelperLevelRecipes) do for i = 1, #r[12], 2 do PR[r[12][i]] = 50 end; if r[11] > 0 then PR[r[11]] = 5000 end end
OUT = {}
for p = 1, 9 do if p == 8 then OUT[p] = 0 else
  local plan = DufforthTweaksHelperLeveling.Plan(p, 1, 300, { spells = {}, scanned = {} }, { unlearned = true, resale = false }, PR, "H")
  OUT[p] = plan.reached
  STOP = STOP or {}; STOP[p] = plan.stoppedAt
end end""")
reached = [real.eval(f"OUT[{p}]") for p in range(1, 10)]
check("real data: every crafting profession plans from 1 (with stand-in prices)", all(r > 1 for i, r in enumerate(reached) if i != 7), reached)
check("Mining isn't offered in the tab: it levels by mining", any('GATHERING_NAMES = { Mining = true }' in source(_p) for _p in expand(("Leveling.lua",))))
real.execute("""CD = {} for p = 1, 9 do if p ~= 8 then
  for _, s in ipairs(DufforthTweaksHelperLeveling.Plan(p, 1, 300, { spells = {}, scanned = {} }, { unlearned = true, resale = true }, PR, "H").steps) do
    if string.find(s.recipe[9], "^Transmute") or s.recipe[1] == 18560 then CD[#CD + 1] = s.recipe[9] end end end end""")
check("real data: no cooldown craft in any profession's plan", int(real.eval("#CD")) == 0, real.eval("table.concat(CD, ', ')"))
# The same approach for every profession (user, 2026-11-29): a dear recipe never wins just by lasting longer.
real.execute("""KEEP = DufforthTweaksHelperLevelRecipes
DufforthTweaksHelperLevelRecipes = {
  { 40, 2, 1, 12, 30, 800, 1, 0, "Short", "s", 0, { 1, 1 } },
  { 41, 2, 1, 14, 30, 801, 1, 0, "Gold sink", "s", 0, { 2, 1 } },
}
local pl = DufforthTweaksHelperLeveling.Plan(2, 1, 20, { spells = {}, scanned = {} }, { unlearned = true, resale = true }, { [1] = 10, [2] = 100000 }, "H")
FIRST = pl.steps[1].recipe[9]
DufforthTweaksHelperLevelRecipes = KEEP""")
check("a recipe thousands of times dearer isn't picked to save one change", real.eval("FIRST") == "Short", real.eval("FIRST"))
check("real data: tailoring plans all the way to 300 with prices for everything", real.eval("OUT[9]") == 300, real.eval("OUT[9]"))


# The tab itself, with the real data and the real bundled prices: Tailoring 40/75, Horde, PvP realm.
UI = r"""
CHAT, TIP, FRAMES = {}, {}, {}
local function widget(kind)
  local w = { shown = true, scripts = {}, kind = kind }
  FRAMES[#FRAMES + 1] = w
  return setmetatable(w, { __index = function(t, k)
    if k == "SetText" then return function(self, v) self.text = v end end
    if k == "SetShown" then return function(self, v) self.shown = v end end
    if k == "Show" then return function(self) self.shown = true end end
    if k == "Hide" then return function(self) self.shown = false end end
    if k == "SetScript" or k == "HookScript" then return function(self, e, f) self.scripts[e] = f end end
    if k == "IsVisible" then return function() return true end end
    if k == "GetChecked" then return function(self) return self.checked end end
    if k == "SetChecked" then return function(self, v) self.checked = v end end
    if k == "SetEnabled" then return function(self, v) self.enabled = v end end
    if k == "SetWordWrap" then return function(self, v) self.wrap = v end end
    if k == "SetValue" then return function(self, v) self.value = v end end
    if k == "SetStatusBarColor" then return function(self, r, g, b) self.color = (g > 0.7 and "done") or (r > 0.8 and "stopped") or "crafting" end end
    if k == "SetPoint" then return function(self, a, b, c, d, e) self.point = { a, b, c, d, e } end end
    if k == "CreateFontString" then return function() return widget("font") end end
    if k == "CreateTexture" then return function() return widget("texture") end end
    if k == "row" or k == "text" or k == "point" or k == "wrap" or k == "enabled" or k == "value" or k == "color" then return nil end
    return function() end
  end })
end
CreateFrame = function() return widget("frame") end
PARENT = widget("frame")
GameTooltip = setmetatable({}, { __index = function(_, k)
  if k == "AddLine" then return function(_, t) TIP[#TIP + 1] = t end end
  if k == "AddDoubleLine" then return function(_, a, b) TIP[#TIP + 1] = a .. " | " .. b end end
  if k == "SetOwner" then return function() TIP = {} end end
  return function() end
end })
print = function(t) CHAT[#CHAT + 1] = t end
C_Timer = nil
GetRealmName = function() return "Forever PvP" end
DufforthTweaksHelperDB = { leveling = { travel = true } }
function TEXTS()
  local out = {}
  for _, f in ipairs(FRAMES) do local t = rawget(f, "text"); if t and rawget(f, "shown") ~= false then out[#out + 1] = t end end
  return table.concat(out, "\n")
end
function ALLROWS()
  local out = {}
  for _, f in ipairs(FRAMES) do if rawget(f, "row") and rawget(f, "shown") ~= false then out[#out + 1] = f end end
  return out
end
-- The plan's own rows (not the "Earlier steps" header and the done steps under it).
function ROWS()
  local out = {}
  for _, f in ipairs(ALLROWS()) do if not f.row.earlierHeader and not f.row.done then out[#out + 1] = f end end
  return out
end
function HOVER(f) f.scripts.OnEnter(f); return table.concat(TIP, "\n") end
"""
ui_lua = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): ui_lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
ui_lua.execute(MOCK)
ui_lua.execute(UI)
for name in expand(("Core.lua", "Prices.lua", "Crafts.lua", "Disenchant.lua", "Crafting.lua", "LevelingData.lua", "Leveling.lua")):
    ui_lua.execute(source(name))
ui_lua.execute("DufforthTweaksHelperLeveling.BuildPanel(PARENT, 424); DufforthTweaksHelperLeveling.Refresh()")
texts = ui_lua.eval("TEXTS()")
check("UI: the tab shows the profession, skill and cap", "Tailoring  |cffffffff40 / 75|r" in texts)
check("UI: one-line summary and the total beside the view buttons", "To 75: about" in texts and "Spend " in texts, texts[:300])
check("UI: asks to open the profession window once", "Open your Tailoring window once" in texts)

# Layout: every line has its own row, so nothing can overlap (the user's screenshot showed a wrapped
# summary running into the list), and single-line text never wraps.
layout = ui_lua.eval("DufforthTweaksHelperLeveling.LAYOUT")
order = [layout.title, layout.options, layout.views, layout.summary, layout.notice, layout.rows]
check("UI: header lines stack top to bottom with room for one line each", all(a - b >= 14 for a, b in zip(order, order[1:])), order)
check("UI: the rows start below the notice line", layout.rows <= layout.notice - 16)
check("UI: summary, notice and row text never wrap into the next line",
      ui_lua.eval("(function() for _, f in ipairs(FRAMES) do if rawget(f, 'kind') == 'font' and rawget(f, 'point') and rawget(f, 'wrap') == nil then local p = rawget(f, 'point'); if p[1] == 'TOPLEFT' and (p[3] == -78 or p[3] == -94) then return false end end end return true end)()") is True)
check("UI: no arrow characters in buttons, which the game's fonts can't draw", all("\u25b2" not in source(n) and "\u25bc" not in source(n) for n in expand(("Leveling.lua", "Crafting.lua", "AutoDisenchant.lua"))))
check("UI: scroll arrows use the game's scroll textures", "UI-ScrollBar-Scroll" in source("Core.lua"))

rows = ui_lua.eval("ROWS()")
check("UI: plan rows are drawn", rows is not None and len(rows) > 0)
first = ui_lua.eval("ROWS()[1]")
name, sub, cost = first.name.text, first.sub.text, first.cost.text
check("UI: a plan row says the skill range, recipe, crafts and how to learn it", "-" in name and "crafts." in sub, f"{name} | {sub} | {cost}")
tip = ui_lua.eval("HOVER(ROWS()[1])")
check("UI: hovering a step explains colors, materials, totals and how to learn it",
      "Orange|r to" in tip and "Materials for one craft" in tip and "Total" in tip and "How to learn" in tip, tip[:200])
print("     plan row:", name, "|", sub, "|", cost)
second = ui_lua.eval("ROWS()[2]")
check("UI: each step is followed by its materials, amount for the whole step", second.row.part is not None and re.search(r"\d+x\|r", second.name.text) and "a craft" in second.sub.text,
      f"{second.name.text} | {second.sub.text} | {second.cost.text} | {second.detail.text}")
check("UI: a step's material rows add up to its materials cost",
      ui_lua.eval("(function() local r = ROWS(); local s = r[1].row.step; local sum = 0; for _, p in ipairs(s.candidate.parts) do sum = sum + p.each * p.count * s.crafts end; return math.abs(sum - s.materials) < 0.5 end)()") is True)
check("UI: material rows say have/need", re.search(r"\d+\|r/\d+|\d+/\d+", second.detail.text or "") is not None, second.detail.text)
tip = ui_lua.eval("HOVER(ROWS()[2])")
check("UI: hovering a material row says per craft, crafts and bags", "a craft x" in tip and "In your bags" in tip, tip[:160])
# Bags are shared out step by step: the same material in two steps isn't counted twice.
ui_lua.execute("""
SHARED = nil
for _, f in ipairs(ROWS()) do if f.row.part then SHARED = SHARED or f.row.part.id end end
C_Item = C_Item or {}; C_Item.GetItemCount = function(id) if id == SHARED then return 1000000 end return 0 end
DufforthTweaksHelperLeveling.Refresh()
""")
shared = [r.row for r in ui_lua.eval("ROWS()").values() if r.row.part and r.row.part.id == ui_lua.eval("SHARED")]
check("UI: with plenty in your bags every step shows it has enough", all(r.have == r.need for r in shared) and "|cff40c040" in ui_lua.eval("ROWS()[2]").detail.text)
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function(id) if id == SHARED then return 5 end return 0 end; DufforthTweaksHelperLeveling.Refresh()")
rows_all = [r.row for r in ui_lua.eval("ROWS()").values() if r.row.part and r.row.part.id == ui_lua.eval("SHARED")]
check("UI: a few in your bags count for the first step only", rows_all[0].have == min(5, rows_all[0].need) and sum(r.have for r in rows_all) <= 5)
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function() return 0 end; DufforthTweaksHelperLeveling.Refresh()")
print("     material row:", second.name.text, "|", second.sub.text, "|", second.cost.text, "|", second.detail.text)

# The shopping list is a view in the tab, not chat lines.
ui_lua.execute("PARENT.shopButton.scripts.OnClick(PARENT.shopButton)")
texts = ui_lua.eval("TEXTS()")
check("UI: Shopping list view sums what to buy", "buy" in texts and "of materials" in texts, texts[:200])
first = ui_lua.eval("ROWS()[1]")
check("UI: shopping rows show recipes to learn first, then materials with amount and price",
      ("Learn" in first.name.text) or ("x" in first.name.text and "each" in first.sub.text), f"{first.name.text} | {first.sub.text}")
buy_rows = [r for r in ui_lua.eval("ROWS()").values() if "each" in (r.sub.text or "")]
check("UI: material rows say where it's cheapest and the price each", len(buy_rows) > 0)
tip = ui_lua.eval("HOVER(ROWS()[#ROWS()])")
check("UI: hovering a material says how many and the total", "Needed for this plan" in tip and "All of them" in tip, tip[:200])
for r in list(ui_lua.eval("ROWS()").values())[:5]:
    print("     shop row:", r.name.text, "|", r.sub.text, "|", r.cost.text)
check("UI: nothing is printed to chat", int(ui_lua.eval("#CHAT")) == 0)
check("UI: the open view is remembered", ui_lua.eval("DufforthTweaksHelperDB.leveling.view") == "shopping")
check("UI: the active view's button is shown selected, both stay clickable (modern toggle)",
      ui_lua.eval("rawget(PARENT.shopButton, 'dthSelected')") is True and not ui_lua.eval("rawget(PARENT.planButton, 'dthSelected')")
      and ui_lua.eval("PARENT.shopButton.enabled") is not False and ui_lua.eval("PARENT.planButton.enabled") is not False)

ui_lua.execute('SKILLS = {}; DufforthTweaksHelperLeveling.Refresh()')
check("UI: no crafting profession says what to do", "Learn a crafting profession" in ui_lua.eval("TEXTS()"))


# ---- Buying and crafting: the pure helpers ----
lua.execute("""
LIST = { { id = 1, count = 10, each = 10, source = "auction" }, { id = 2, count = 5, each = 5, source = "vendor" },
         { id = 3, count = 4, each = 3, source = "auction" }, { id = 4, count = 2, each = 1, source = "crafted" } }
BAGS = { [1] = 10, [3] = 1 }
HAVE = function(id) return BAGS[id] or 0 end
""")
lua.execute("B, TOTAL = DufforthTweaksHelperLeveling.VendorPlan(LIST, HAVE, { [2] = { index = 4, price = 5, bundle = 1, available = -1 }, [3] = { index = 5, price = 50, bundle = 1, available = -1 } })")
check("vendor: buys only what's missing", lua.eval("#B") == 1 and lua.eval("B[1].units") == 5 and lua.eval("TOTAL") == 25)
check("vendor: skips items it sells dearer than the list", lua.eval("B[1].id") == 2)
lua.execute("B, TOTAL = DufforthTweaksHelperLeveling.VendorPlan(LIST, HAVE, { [2] = { index = 4, price = 20, bundle = 3, available = -1 } })")
check("vendor: bundles round up to cover what's missing", lua.eval("B[1].purchases") == 2 and lua.eval("B[1].units") == 6 and lua.eval("TOTAL") == 40)
lua.execute("B, TOTAL = DufforthTweaksHelperLeveling.VendorPlan(LIST, HAVE, { [2] = { index = 4, price = 5, bundle = 1, available = 2 } })")
check("vendor: no more than it has in stock", lua.eval("B[1].purchases") == 2)
check("progress: halfway through the 2nd of 4 crafts of 3s", lua.eval("(DufforthTweaksHelperLeveling.CraftProgress({ done = 1, total = 4 }, 11.5, 10, 13))") == 1.5 / 4)
check("progress: time left counts the gap between crafts", abs(lua.eval("select(2, DufforthTweaksHelperLeveling.CraftProgress({ done = 1, total = 4 }, 11.5, 10, 13))") - 2.5 * 3.3) < 1e-9)
check("progress: measured pace wins once known", lua.eval("select(2, DufforthTweaksHelperLeveling.CraftProgress({ done = 2, total = 4, per = 4 }, 0))") == 8)
check("progress: durations read plainly", [lua.eval(f"DufforthTweaksHelperLeveling.Duration({n})") for n in (7, 75, 120, 3700)] == ["7s", "1m 15s", "2m", "1h 1m"])
check("bags: 3 free slots of stacks of 20, 5 already in a stack, 1 per craft", lua.eval("DufforthTweaksHelperLeveling.CraftsThatFit(3, 20, 5, 1)") == 75)
check("bags: items that don't stack need a slot each", lua.eval("DufforthTweaksHelperLeveling.CraftsThatFit(4, 1, 7, 1)") == 4)
check("bags: crafts that make 2 at a time", lua.eval("DufforthTweaksHelperLeveling.CraftsThatFit(3, 1, 0, 2)") == 1)
check("bags: full bags fit nothing", lua.eval("DufforthTweaksHelperLeveling.CraftsThatFit(0, 1, 0, 1)") == 0)
check("craft: what the step needs, or what materials allow", lua.eval("DufforthTweaksHelperLeveling.CraftCount({ crafts = 12 }, 5)") == 5
      and lua.eval("DufforthTweaksHelperLeveling.CraftCount({ crafts = 12 }, 40)") == 12 and lua.eval("DufforthTweaksHelperLeveling.CraftCount({ crafts = 12 }, nil)") == 0)

# ---- The button in the tab, with the real data ----
ui_lua.execute("""
T = 100; GetTime = function() return T end
MONEY = 10000000; GetMoney = function() return MONEY end
BOUGHT, SEARCHED, CRAFTED = {}, {}, {}
SKILLS = { { "Tailoring", false, false, 40, 0, 0, 75 } }
DufforthTweaksHelperDB.leveling.view = "shopping"
EVENT = function(e, ...) DufforthTweaksHelperLeveling.OnEvent(nil, e, ...) end
""")
ui_lua.execute("DufforthTweaksHelperLeveling.Refresh()")
ui_lua.execute("""
DufforthTweaksHelperDB.leveling.view = "plan"; DufforthTweaksHelperLeveling.Refresh()
function STEPLINE(n) local k = 0; for _, f in ipairs(ROWS()) do if f.row.step then k = k + 1; if k == (n or 1) then return f end end end end
""")
check("button: no top button away from vendors", ui_lua.eval("PARENT.action.shown") is False)
check("craft: every plan step has its own button", all(r.rowButton.shown for r in ui_lua.eval("ROWS()").values() if r.row.step))
check("craft: a step you can't craft yet says why on the button",
      all(r.rowButton.text in ("Craft", "Learn", "Search") and r.rowButton.enabled is False for r in ui_lua.eval("ROWS()").values() if r.row.step))
check("craft: hovering it says to open the window or where to learn", any("Open your Tailoring window" in ui_lua.eval("HOVER(STEPLINE(%d).rowButton)" % i) or "know" in ui_lua.eval("HOVER(STEPLINE(%d).rowButton)" % i) for i in (1, 2)))
check("craft: material rows have no button away from the auction house and vendors", not any(r.rowButton.shown for r in ui_lua.eval("ROWS()").values() if r.row.part))
ui_lua.execute('DufforthTweaksHelperDB.leveling.view = "shopping"; DufforthTweaksHelperLeveling.Refresh()')

# A vendor that sells every material on the list at 1c.
ui_lua.execute("""
SHOP = {}
for _, t in ipairs(DufforthTweaksHelperLeveling.ShoppingList(DufforthTweaksHelperLeveling.Current().plan)) do
  SHOP[#SHOP + 1] = t.id
end
GetMerchantNumItems = function() return #SHOP end
C_MerchantFrame = { GetItemInfo = function(i) return { name = "x", texture = 1, price = 1, stackCount = 1, numAvailable = -1, isPurchasable = true, isUsable = true, hasExtendedCost = false } end }
GetMerchantItemID = function(i) return SHOP[i] end
GetMerchantItemMaxStack = function() return 20 end
BuyMerchantItem = function(i, n) BOUGHT[#BOUGHT + 1] = { i, n or 1 } end
EVENT("MERCHANT_SHOW")
""")
check("vendor: Buy shows how many things it buys", ui_lua.eval("PARENT.action.shown") is True and ui_lua.eval("PARENT.action.text").startswith("Buy "), ui_lua.eval("PARENT.action.text"))
check("vendor: the total shows before buying", "This vendor sells" in ui_lua.eval("TEXTS()"))
tip = ui_lua.eval("HOVER(PARENT.action)")
check("vendor: hovering Buy lists each item and the total", "Total" in tip and "x " in tip, tip[:160])
ui_lua.execute("PARENT.action.scripts.OnClick(PARENT.action)")
n_bought = int(ui_lua.eval("#BOUGHT"))
check("vendor: one click buys", n_bought > 0, n_bought)
check("vendor: says what it spent", "Bought for" in ui_lua.eval("TEXTS()"))
ui_lua.execute("PARENT.action.scripts.OnClick(PARENT.action)")
check("vendor: a second click before your bags update buys nothing more", int(ui_lua.eval("#BOUGHT")) == n_bought and ui_lua.eval("PARENT.action.enabled") is False)
check("vendor: stacks of up to 20 per purchase", all(ui_lua.eval(f"BOUGHT[{i}][2]") <= 20 for i in range(1, n_bought + 1)))
ui_lua.execute("BOUGHT = {}; MONEY = 3; T = 200; EVENT('BAG_UPDATE_DELAYED'); PARENT.action.scripts.OnClick(PARENT.action)")
check("vendor: stops when money runs out and says so", "ran out of money" in ui_lua.eval("TEXTS()") and int(ui_lua.eval("#BOUGHT")) <= 3)
# Clicking a material at the vendor finds it in the vendor window.
ui_lua.execute("""
MERCHANT_ITEMS_PER_PAGE = 10
MerchantFrame = { page = 1, open = true, IsShown = function(self) return self.open end }
UPDATED = 0
MerchantFrame_Update = function() UPDATED = UPDATED + 1 end
for i = 1, 10 do _G["MerchantItem" .. i] = CreateFrame("Frame"); _G["MerchantItem" .. i].ItemButton = CreateFrame("Button") end
T = 300; DufforthTweaksHelperLeveling.Refresh()
""")
sold = [r for r in ui_lua.eval("ROWS()").values() if r.rowButton.shown]
check("vendor: rows this vendor sells get a button", len(sold) > 0, len(sold))
target = sold[-1]
target.scripts.OnClick(target)
check("vendor: clicking a material finds it without redrawing the vendor window", int(ui_lua.eval("UPDATED")) == 0 and ui_lua.eval("MerchantFrame.page") == 1 and "each here" in ui_lua.eval("TEXTS()"), ui_lua.eval("PARENT.notice.text"))
ui_lua.execute("MONEY = 10000000; MerchantFrame.open = false; EVENT('MERCHANT_CLOSED')")
check("vendor: Buy goes away when the vendor closes", ui_lua.eval("PARENT.action.shown") is False)

# The auction house: a Search button on every material row, opening the item by its ID.
ui_lua.execute("""
SELECTED = {}
C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end, GetItemKeyInfo = function(key) return { isCommodity = true } end,
  SendSearchQuery = function(key) SEARCHED[#SEARCHED + 1] = key.itemID end }
AuctionHouseFrame = { SelectBrowseResult = function(self, result) SELECTED[#SELECTED + 1] = result.itemKey.itemID end }
EVENT("AUCTION_HOUSE_SHOW")
""")
check("auction: no top button; the note says to use the rows", ui_lua.eval("PARENT.action.shown") is False and "Click Search on a material" in ui_lua.eval("TEXTS()"))
search_rows = [r for r in ui_lua.eval("ROWS()").values() if r.rowButton.shown]
check("auction: every material row has a Search button", len(search_rows) > 0 and all(r.row.buy or r.row.part or r.row.learn for r in search_rows), len(search_rows))
check("layout: name and second line keep their own lines on every row",
      all(r.name.point[1] == "TOPLEFT" and r.name.point[3] == -3 and r.sub.point[1] == "BOTTOMLEFT" and r.sub.point[3] == 4 for r in ui_lua.eval("ROWS()").values()))
check("layout: material rows are indented past their icon", all(r.name.point[2] == 50 for r in ui_lua.eval("ROWS()").values() if r.row.part))
check("auction: the button doesn't cover the price", all(r.cost.point[2] == -66 for r in search_rows))
check("auction: one money column, every row's price ends at the same place (modern look)",
      len({r.cost.point[2] for r in ui_lua.eval("ALLROWS()").values()}) == 1, sorted({r.cost.point[2] for r in ui_lua.eval("ALLROWS()").values()}))
target = search_rows[-1]
want = target.row.buy.id if target.row.buy else (target.row.part.id if target.row.part else None)
target.rowButton.scripts.OnClick(target.rowButton)
check("auction: Search opens that exact item by ID", ui_lua.eval("SELECTED[#SELECTED]") == want and ui_lua.eval("SEARCHED[#SEARCHED]") == want, f"{ui_lua.eval('SELECTED[#SELECTED]')} vs {want}")
check("auction: says how many to buy", "buy " in ui_lua.eval("TEXTS()") and "more" in ui_lua.eval("TEXTS()"))
other = search_rows[0]
other.scripts.OnClick(other)
check("auction: clicking the row itself searches it too", int(ui_lua.eval("#SELECTED")) == 2)
ui_lua.execute("C_AuctionHouse.GetItemKeyInfo = function() return nil end; AuctionHouseFrame.SearchBar = { SetSearchText = function(self, t) self.text = t end, StartSearch = function(self) SEARCHED[#SEARCHED + 1] = self.text end }")
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemNameByID = function(id) return 'Name ' .. id end")
other.rowButton.scripts.OnClick(other.rowButton)
check("auction: an item the AH doesn't know yet falls back to its name", str(ui_lua.eval("SEARCHED[#SEARCHED]")).startswith("Name "))
ui_lua.execute("C_Item.GetItemNameByID = function() end")
other.rowButton.scripts.OnClick(other.rowButton)
check("auction: an item still loading says to click again", "still loading" in ui_lua.eval("TEXTS()"))
ui_lua.execute("EVENT('AUCTION_HOUSE_CLOSED')")
check("auction: the Search buttons go away when it closes", not any(r.rowButton.shown for r in ui_lua.eval("ROWS()").values()))

# The profession window: crafts the current step.
ui_lua.execute("""
DufforthTweaksHelperDB.leveling.view = "plan"
DufforthTweaksHelperLeveling.Refresh()
STEP = DufforthTweaksHelperLeveling.Current().plan.steps[1]
DufforthTweaksHelperCrafting.Known().spells[STEP.recipe[1]] = true
AVAILABLE = 3
-- Forever's profession window: the window's profession, its recipe ids, each recipe's info, and CraftRecipe(recipeID, count).
WINDOW = "Tailoring"
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = WINDOW } end,
  GetAllRecipeIDs = function() return { STEP.recipe[1] } end,
  GetRecipeInfo = function(id) return { learned = true, numAvailable = AVAILABLE, name = STEP.recipe[9] } end,
  CraftRecipe = function(id, n) CRAFTED[#CRAFTED + 1] = { id, n } end,
}
EVENT("TRADE_SKILL_SHOW")
""")
label = ui_lua.eval("STEPLINE(1).rowButton.text")
check("craft: the step's button says Craft N, limited by your materials", label == "Craft 3", label)
ui_lua.execute("STEPLINE(1).rowButton.scripts.OnClick(STEPLINE(1).rowButton)")
check("craft: crafts that step's recipe that many times", int(ui_lua.eval("#CRAFTED")) == 1 and ui_lua.eval("CRAFTED[1][1]") == ui_lua.eval("STEP.recipe[1]") and ui_lua.eval("CRAFTED[1][2]") == 3)
ui_lua.execute("STEPLINE(1).rowButton.scripts.OnClick(STEPLINE(1).rowButton)")
check("craft: a second quick click doesn't queue it twice", int(ui_lua.eval("#CRAFTED")) == 1)
check("craft: says what it's crafting", "Crafting " in ui_lua.eval("TEXTS()"))
ui_lua.execute("function PROG() local b = PARENT.progress; return (b.label.text or '') .. ' | ' .. (b.count.text or '') .. ' | ' .. (b.timeLeft.text or '') end")
check("progress: blue while crafting, in place of the summary", ui_lua.eval("PARENT.summary.shown") is False)
check("progress: the bar shows over the notice line when crafting starts", ui_lua.eval("PARENT.progress.shown") is True and ui_lua.eval("PARENT.notice.shown") is False)
check("progress: says how many of how many and the time left", "0 / 3" in ui_lua.eval("PROG()") and "about" in ui_lua.eval("PROG()"), ui_lua.eval("PROG()"))
ui_lua.execute("SP = STEP.recipe[1]; T = T + 3; EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', SP); T = T + 3; EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', SP)")
check("progress: counts each finished craft", "2 / 3" in ui_lua.eval("PROG()") and abs(ui_lua.eval("PARENT.progress.value") - 2 / 3) < 0.01, ui_lua.eval("PROG()"))
check("progress: time left uses the measured pace", "about 3s left" in ui_lua.eval("PROG()"), ui_lua.eval("PROG()"))
ui_lua.execute("EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', 99999)")
check("progress: other spells don't count", "2 / 3" in ui_lua.eval("PROG()"))
ui_lua.execute("T = T + 3; EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', SP)")
check("progress: says Done at the end", ui_lua.eval("PROG()").startswith("Done: "))
ui_lua.execute("T = T + 6; DufforthTweaksHelperLeveling.UpdateProgress()")
check("progress: green when done", ui_lua.eval("PARENT.progress.color") == "done")
check("progress: goes away a few seconds later and the notice comes back", ui_lua.eval("PARENT.progress.shown") is False and ui_lua.eval("PARENT.notice.shown") is True)
ui_lua.execute("UnitCastingInfo = function() return 'Craft' end; T = 400; DufforthTweaksHelperLeveling.Refresh()")
ui_lua.execute("UnitCastingInfo = nil; T = 500; C_Container = C_Container or {}; C_Container.GetContainerNumFreeSlots = function(bag) if bag == 0 then return 2, 0 end return 0, 0 end; DufforthTweaksHelperLeveling.Refresh()")
check("bags: the Craft button crafts only what fits", ui_lua.eval("STEPLINE(1).rowButton.text") == "Craft 2", ui_lua.eval("STEPLINE(1).rowButton.text"))
check("bags: its hover says when the bags fill up", "bags fill up after 2" in ui_lua.eval("HOVER(STEPLINE(1).rowButton)"))
ui_lua.execute("CRAFTED = {}; STEPLINE(1).rowButton.scripts.OnClick(STEPLINE(1).rowButton)")
check("bags: the bar says the batch stops when the bags are full", "Bags full after 2" in (ui_lua.eval("PARENT.progress.note.text") or ""))
ui_lua.execute("C_Container.GetContainerNumFreeSlots = function() return 0, 0 end; T = 600; DufforthTweaksHelperLeveling.UpdateProgress(); DufforthTweaksHelperLeveling.Refresh()")
check("bags: no room says Bags full", ui_lua.eval("STEPLINE(1).rowButton.text") == "Bags full")
ui_lua.execute("C_Container.GetContainerNumFreeSlots = nil; T = 700; DufforthTweaksHelperLeveling.UpdateProgress(); UnitCastingInfo = function() return 'Craft' end; DufforthTweaksHelperLeveling.Refresh()")
check("craft: while crafting the buttons wait", ui_lua.eval("STEPLINE(1).rowButton.text") == "Crafting" and ui_lua.eval("STEPLINE(1).rowButton.enabled") is False)
ui_lua.execute("UnitCastingInfo = nil; AVAILABLE = 0; DufforthTweaksHelperLeveling.Refresh()")
check("craft: no materials says No mats", ui_lua.eval("STEPLINE(1).rowButton.text") == "No mats" and ui_lua.eval("STEPLINE(1).rowButton.enabled") is False)
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function() return 1000 end; DufforthTweaksHelperLeveling.Refresh()")
label = ui_lua.eval("STEPLINE(1).rowButton.text")
check("craft: the window says 0 but your bags have the materials: still crafts", label.startswith("Craft ") and label != "Craft", label)
check("craft: the hover shows both numbers", "Your bags have materials for" in ui_lua.eval("HOVER(STEPLINE(1).rowButton)"))
check("craft: bag count uses the recipe's materials", ui_lua.eval("DufforthTweaksHelperLeveling.CanMake({ [12] = { 1, 2, 3, 5 } })") == 200)
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function() return 0 end; DufforthTweaksHelperLeveling.Refresh()")
check("craft: hovering No mats points at the material rows", "what's missing" in ui_lua.eval("HOVER(STEPLINE(1).rowButton)"))
ui_lua.execute("DufforthTweaksHelperCrafting.Known().spells[STEP.recipe[1]] = nil; AVAILABLE = 3; DufforthTweaksHelperLeveling.Refresh()")
check("craft: a recipe you don't know says Learn", ui_lua.eval("STEP.recipe[10]") == "s" or ui_lua.eval("STEPLINE(1).rowButton.text") == "Learn")
ui_lua.execute("EVENT('TRADE_SKILL_CLOSE'); DufforthTweaksHelperCrafting.Known().spells[STEP.recipe[1]] = true; DufforthTweaksHelperLeveling.Refresh()")
check("craft: the buttons grey out when the window closes", ui_lua.eval("STEPLINE(1).rowButton.enabled") is False and ui_lua.eval("STEPLINE(1).rowButton.text") == "Craft")
# Opening a profession window opens this tab on it, and closing it closes the window again.
ui_lua.execute("""
SHOWN, OPENED = false, nil
DufforthTweaksHelperMenu = { IsShown = function() return SHOWN end, Hide = function() SHOWN = false end }
DufforthTweaksHelperMenu_Toggle = function(tab) OPENED = tab; SHOWN = true end
DufforthTweaksHelperDB.leveling.profession = "Blacksmithing"
EVENT("TRADE_SKILL_SHOW")
""")
check("auto-open: opening Tailoring opens the Leveling tab on Tailoring", ui_lua.eval("OPENED") == "leveling" and ui_lua.eval("DufforthTweaksHelperDB.leveling.profession") == "Tailoring")
ui_lua.execute("EVENT('TRADE_SKILL_CLOSE')")
check("auto-open: closing the profession window closes it again", ui_lua.eval("SHOWN") is False)
ui_lua.execute("SHOWN, OPENED = true, nil; EVENT('TRADE_SKILL_SHOW'); EVENT('TRADE_SKILL_CLOSE')")
check("auto-open: a window you opened yourself stays open", ui_lua.eval("SHOWN") is True)
ui_lua.execute("SHOWN, OPENED = false, nil; WINDOW = 'Mining'; EVENT('TRADE_SKILL_SHOW')")
check("auto-open: smelting (Mining) doesn't open it", ui_lua.eval("OPENED") is None)
ui_lua.execute("WINDOW = 'Tailoring'; DufforthTweaksHelperDB.leveling.openWithProfession = false; EVENT('TRADE_SKILL_SHOW')")
check("auto-open: the checkbox turns it off", ui_lua.eval("OPENED") is None)
# Forever: the game doesn't name the window; the recipes in it tell which profession it is.
ui_lua.execute("""
SHOWN, OPENED = false, nil
DufforthTweaksHelperDB.leveling.openWithProfession = true
DufforthTweaksHelperDB.leveling.profession = "Blacksmithing"
WINDOW = nil
EVENT("TRADE_SKILL_SHOW")
""")
check("auto-open: an unnamed window is told by its recipes and opens the tab", ui_lua.eval("OPENED") == "leveling" and ui_lua.eval("DufforthTweaksHelperDB.leveling.profession") == "Tailoring",
      ui_lua.eval("DufforthTweaksHelperDB.leveling.profession"))
ui_lua.execute("WINDOW = 'UNKNOWN'; DufforthTweaksHelperDB.leveling.profession = 'Blacksmithing'; EVENT('TRADE_SKILL_SHOW')")
check("auto-open: 'UNKNOWN' is not a name either", ui_lua.eval("DufforthTweaksHelperDB.leveling.profession") == "Tailoring")
ui_lua.execute("DufforthTweaksHelperCrafting.Known().scanned = {}; DufforthTweaksHelperCrafting.ScanOpenProfession()")
check("crafting: the window's recipes count as scanned for that profession", ui_lua.eval("DufforthTweaksHelperCrafting.Known().scanned.Tailoring") is True)
ui_lua.execute("WINDOW = 'Tailoring'; EVENT('TRADE_SKILL_CLOSE')")
check("auto-open: on by default, with a checkbox in the tab", any(rawb == "openWithProfession" for rawb in [b.key for b in ui_lua.eval("PARENT.boxes").values()]))
# Earlier steps (user, 2026-11-14): the plan below your skill, folded under a header; open, greyed and done.
ui_lua.execute("""
DufforthTweaksHelperDB.leveling.view = "plan"; DufforthTweaksHelperDB.leveling.showEarlier = false
DufforthTweaksHelperLeveling.Refresh()
function EARLIER() for _, f in ipairs(ALLROWS()) do if f.row and f.row.earlierHeader then return f end end end
function DONE_ROWS() local n = 0 for _, f in ipairs(ALLROWS()) do if f.row and f.row.done then n = n + 1 end end return n end
""")
check("earlier steps: a folded header at the top of the plan", ui_lua.eval("EARLIER() ~= nil") and ui_lua.eval("DONE_ROWS()") == 0)
ui_lua.execute("EARLIER().scripts.OnClick(EARLIER())")
check("earlier steps: a click shows them, greyed and marked Done", ui_lua.eval("DONE_ROWS()") > 0 and "Done" in ui_lua.eval("TEXTS()"),
      ui_lua.eval("DONE_ROWS()"))
ui_lua.execute("EARLIER().scripts.OnClick(EARLIER())")
check("earlier steps: and folds them again", ui_lua.eval("DONE_ROWS()") == 0)
# The step you are on is not also an earlier step (user, 2026-12-06: "why im seeing as early step the same step im currently in").
ui_lua.execute("""
DufforthTweaksHelperDB.leveling.view = "plan"; DufforthTweaksHelperDB.leveling.showEarlier = true
DufforthTweaksHelperLeveling.Refresh()
CUR = DufforthTweaksHelperLeveling.Current()
CURSTEP = CUR.plan.steps[1]
SKILLNOW = CUR.skill
KEY = DufforthTweaksHelperLeveling._.LockKey(CUR.chosen)
function SETHIST(list) local db = DufforthTweaksHelperDB.leveling; db.history = db.history or {}; db.history[KEY] = list; DufforthTweaksHelperLeveling.Refresh() end
do
  local Lv = DufforthTweaksHelperLeveling._
  local market = Lv.Market()
  local prices = DufforthTweaksHelperLeveling.LivePrices(market, DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market])
  local early = DufforthTweaksHelperLeveling.Plan(CUR.chosen.index, 1, 30, DufforthTweaksHelperCrafting.Known(), { unlearned = true, resale = true }, prices, "H", nil)
  for _, st in ipairs(early.steps) do if st.recipe[1] ~= CURSTEP.recipe[1] then OTHER = st.recipe[1]; break end end
end
function CURSTEP1() return DufforthTweaksHelperLeveling.Current().plan.steps[1] end
function DONE_SPELLS() local out = {} for _, f in ipairs(ALLROWS()) do if f.row and f.row.done then out[#out + 1] = f.row.step.recipe[1] end end return out end
""")
ui_lua.execute("DufforthTweaksHelperDB.leveling.locks = {}; SETHIST({ { spell = CURSTEP.recipe[1], from = 1, to = SKILLNOW } })")
check("merge: the recipe you are on is not listed again as a done earlier step", ui_lua.eval("#DONE_SPELLS()") == 0 and ui_lua.eval("EARLIER()") is None, ui_lua.eval("#DONE_SPELLS()"))
check("merge: the current step shows the whole range, from where you started", ui_lua.eval("STEPLINE(1).name.text:find('1-', 1, true) ~= nil") and ui_lua.eval("CURSTEP1().shownFrom") == 1, ui_lua.eval("STEPLINE(1).name.text"))
check("merge: its line says how many crafts are left", "crafts left" in ui_lua.eval("STEPLINE(1).sub.text"), ui_lua.eval("STEPLINE(1).sub.text"))
ui_lua.execute("SETHIST({ { spell = OTHER, from = 1, to = 20 }, { spell = CURSTEP.recipe[1], from = 20, to = SKILLNOW } })")
check("merge: other earlier steps stay, the header counts only them", ui_lua.eval("EARLIER().row.count") == 1 and ui_lua.eval("#DONE_SPELLS()") == 1 and ui_lua.eval("DONE_SPELLS()[1] == OTHER") is True)
ui_lua.execute("SETHIST({ { spell = OTHER, from = 1, to = SKILLNOW } })")
check("merge: a different recipe is not merged", ui_lua.eval("#DONE_SPELLS()") == 1 and ui_lua.eval("CURSTEP1().shownFrom") is None)
# A done step never has a craft button, even with the profession window open (it showed a stale "Craft 27").
ui_lua.execute("EVENT('TRADE_SKILL_SHOW'); DufforthTweaksHelperLeveling.Refresh()")
done_rows = [f for f in ui_lua.eval("ALLROWS()").values() if f.row.done]
check("done steps have no craft button", len(done_rows) > 0 and not any(f.rowButton.shown for f in done_rows), len(done_rows))
check("only the current step has the craft button", ui_lua.eval("STEPLINE(1).rowButton.shown") is True)
# One count: the step line, the button and the bar.
ui_lua.execute("""
SETHIST({}); AVAILABLE = 1000; DufforthTweaksHelperLeveling.Refresh()
LEFT0 = DufforthTweaksHelperLeveling.Current().plan.steps[1].crafts
""")
check("one count: the button crafts the crafts left in the step", ui_lua.eval("STEPLINE(1).rowButton.text") == "Craft %d" % ui_lua.eval("LEFT0"), ui_lua.eval("STEPLINE(1).rowButton.text"))
ui_lua.execute("STEPLINE(1).rowButton.scripts.OnClick(STEPLINE(1).rowButton)")
check("one count: the bar starts at the same number", ("0 / %d" % ui_lua.eval("LEFT0")) in ui_lua.eval("PROG()"), ui_lua.eval("PROG()"))
ui_lua.execute("SP = CURSTEP.recipe[1]; T = T + 3; EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', SP); T = T + 3; EVENT('UNIT_SPELLCAST_SUCCEEDED', 'player', 'guid', SP); DufforthTweaksHelperLeveling.Refresh()")
left_now = ui_lua.eval("DufforthTweaksHelperLeveling.Current().plan.steps[1].crafts")
check("one count: the bar's total follows the step (done + crafts left), not above the batch", ui_lua.eval("PROG()").split("|")[1].strip() == "2 / %d" % min(ui_lua.eval("LEFT0"), 2 + left_now), (ui_lua.eval("PROG()"), left_now))
ui_lua.execute("EVENT('TRADE_SKILL_CLOSE'); AVAILABLE = 3")

# A material you can craft: its own materials under it (user, 2026-11-14: a glove that needs a glove).
nested = ui_lua.eval("DufforthTweaksHelperLeveling.NestedMaterials(2996, 3, 8, 300)")  # Bolt of Linen Cloth, Tailoring
check("nested: a craftable material lists what it takes to make it", nested is not None and nested[1].id == 2589 and nested[1].need == 6,
      nested and (nested[1].id, nested[1].need))
check("nested: nothing to make when you have enough", ui_lua.eval("DufforthTweaksHelperLeveling.NestedMaterials(2996, 0, 8, 300)") is None)
ui_lua.execute("DufforthTweaksHelperDB.leveling.view = 'plan'; DufforthTweaksHelperDB.leveling.openNested = nil; DufforthTweaksHelperLeveling.Refresh()")
NESTN = "(function() local n = 0 for _, f in ipairs(ROWS()) do if f.row.nested then n = n + 1 end end return n end)()"
check("nested: folded until you open them (user: on demand)", ui_lua.eval(NESTN) == 0)
ui_lua.execute("for _, f in ipairs(ROWS()) do if f.row.nestFold then f.fold.scripts.OnClick(f.fold); break end end")
nest_rows = ui_lua.eval("(function() local n, t = 0, nil for _, f in ipairs(ROWS()) do if f.row.nested then n = n + 1; t = t or f.sub.text end end return n, t end)()")
check("nested: the plan shows them under the material, one level deeper, saying what they're for",
      nest_rows[0] > 0 and "you make" in str(nest_rows[1]), nest_rows)
ui_lua.execute("for _, f in ipairs(ROWS()) do if f.row.nestFold then f.fold.scripts.OnClick(f.fold); break end end")
check("nested: a second click folds them again", ui_lua.eval(NESTN) == 0)
PARTS = "(function() local n = 0 for _, f in ipairs(ROWS()) do if f.row.part then n = n + 1 end end return n end)()"
before = ui_lua.eval(PARTS)
ui_lua.execute("for _, f in ipairs(ROWS()) do if f.row.step and f.row.foldKey then f.fold.scripts.OnClick(f.fold); break end end")
check("fold: a step's materials fold away with its button", ui_lua.eval(PARTS) < before, (before, ui_lua.eval(PARTS)))
ui_lua.execute("DufforthTweaksHelperDB.leveling.foldSteps = nil; DufforthTweaksHelperLeveling.Refresh()")
check("nested: an item nobody crafts has none", ui_lua.eval("DufforthTweaksHelperLeveling.NestedMaterials(2589, 5, 8, 300)") is None)
# A step whose recipe is an item: Search, not Learn.
ui_lua.execute("""
DufforthTweaksHelperDB.leveling.view = "plan"
RSTEP = nil
for _, f in ipairs(ROWS()) do if f.row.step and f.row.step.candidate.kind == "auction" then RSTEP = RSTEP or f.row.step end end
if not RSTEP then
  -- Make the first step's recipe an item sold on the auction house (how "i", 5c).
  RSTEP = DufforthTweaksHelperLeveling.Current().plan.steps[1]
  RSTEP.recipe[10] = "i"; RSTEP.recipe[11] = 900001
  DufforthTweaksHelperPrices[DufforthTweaksHelper.MarketName()][900001] = 5
  -- Near-free materials, so it stays the pick although a capital trainer's recipe is preferred.
  for i = 1, #RSTEP.recipe[12], 2 do DufforthTweaksHelperPrices[DufforthTweaksHelper.MarketName()][RSTEP.recipe[12][i]] = 1 end
end
DufforthTweaksHelperLeveling.Refresh()
function RLINE() for _, f in ipairs(ROWS()) do if f.row.step and f.row.step.recipe[1] == RSTEP.recipe[1] then return f end end end
DufforthTweaksHelperCrafting.Known().spells[RSTEP.recipe[1]] = nil
EVENT('AUCTION_HOUSE_CLOSED'); EVENT('MERCHANT_CLOSED')
""")
print("     recipe step:", ui_lua.eval("RSTEP.recipe[9]"), ui_lua.eval("RLINE().row.step.candidate.kind"))
check("recipe item: the test step is learned from an AH recipe", ui_lua.eval("RLINE().row.step.candidate.kind") == "auction")
if True:
    check("recipe item: away from the auction house the step says Search, greyed", ui_lua.eval("RLINE().rowButton.text") == "Search" and ui_lua.eval("RLINE().rowButton.enabled") is False)
    check("recipe item: hovering says to open the auction house", "Open the auction house" in ui_lua.eval("HOVER(RLINE().rowButton)"))
ui_lua.execute("SELECTED = {}; C_AuctionHouse.GetItemKeyInfo = function() return {} end; EVENT('AUCTION_HOUSE_SHOW')")
check("recipe item: at the auction house it's an active Search", ui_lua.eval("RLINE().rowButton.text") == "Search" and ui_lua.eval("RLINE().rowButton.enabled") is True)
ui_lua.execute("RLINE().rowButton.scripts.OnClick(RLINE().rowButton)")
check("recipe item: Search opens the recipe item", ui_lua.eval("SELECTED[#SELECTED]") == ui_lua.eval("RSTEP.recipe[11]"))
# Material sources are short and colored: AH and Vendor.
texts = ui_lua.eval("TEXTS()")
check("materials: the auction house is written AH, in orange", "|cffff9933AH|r" in texts and "auction house," not in texts, texts[:300])
W = ui_lua.eval("DufforthTweaksHelperLeveling.SOURCE_WORDS")
check("materials: vendor and AH have different colors", W.vendor[:10] != W.auction[:10] and "Vendor" in W.vendor)
# At a trainer: Learn learns the step's recipe.
ui_lua.execute("""
EVENT('AUCTION_HOUSE_CLOSED')
RSTEP = DufforthTweaksHelperLeveling.Current().plan.steps[1] -- a step the plan keeps (2026-11-14 data: Simple Linen Pants comes with Tailoring)
DufforthTweaksHelperCrafting.Known().spells[RSTEP.recipe[1]] = nil
RSTEP.recipe[10] = "t"; RSTEP.recipe[11] = 0
DufforthTweaksHelperLevelTrainers[RSTEP.recipe[1]] = { 1, 1, 1 } -- 1c: the plan keeps this step
SERVICES = { { "Other Recipe", "", "available" }, { RSTEP.recipe[9], "", "available" } }
GetNumTrainerServices = function() return #SERVICES end
GetTrainerServiceInfo = function(i) return SERVICES[i][1], SERVICES[i][2], SERVICES[i][3] end
LEARNED = nil; BuyTrainerService = function(i) LEARNED = i end
DufforthTweaksHelperLeveling.Refresh()
""")
check("trainer: away from a trainer Learn is greyed", ui_lua.eval("RLINE().rowButton.text") == "Learn" and ui_lua.eval("RLINE().rowButton.enabled") is False)
check("trainer: the hover names the trainer and says to talk to one", "Trainer " in ui_lua.eval("HOVER(RLINE().rowButton)") and "Talk to the trainer" in ui_lua.eval("HOVER(RLINE().rowButton)"))
ui_lua.execute("EVENT('TRAINER_SHOW')")
check("trainer: at the trainer Learn is active", ui_lua.eval("RLINE().rowButton.text") == "Learn" and ui_lua.eval("RLINE().rowButton.enabled") is True)
ui_lua.execute("RLINE().rowButton.scripts.OnClick(RLINE().rowButton)")
check("trainer: Learn buys that recipe's entry", ui_lua.eval("LEARNED") == 2)
check("trainer: it counts as known right away", ui_lua.eval("DufforthTweaksHelperCrafting.Known().spells[RSTEP.recipe[1]]") is True)
ui_lua.execute("DufforthTweaksHelperCrafting.Known().spells[RSTEP.recipe[1]] = nil; SERVICES[2][3] = 'unavailable'; DufforthTweaksHelperLeveling.Refresh()")
check("trainer: too low skill: greyed, and says why", ui_lua.eval("RLINE().rowButton.enabled") is False and "too low" in ui_lua.eval("HOVER(RLINE().rowButton)"))
ui_lua.execute("SERVICES = { SERVICES[1] }; DufforthTweaksHelperLeveling.Refresh()")
check("trainer: a trainer that doesn't teach it says so", "doesn't teach" in ui_lua.eval("HOVER(RLINE().rowButton)"))
ui_lua.execute("EVENT('TRAINER_CLOSED'); DufforthTweaksHelperLeveling.Refresh()")
check("trainer: closing the trainer greys it again", ui_lua.eval("RLINE().rowButton.enabled") is False)
# Forever: a hidden ClassTrainerFrame must not switch Learn off while the trainer is open.
ui_lua.execute("""
SERVICES = { { "Other Recipe", "", "available" }, { RSTEP.recipe[9], "", "available" } }
ClassTrainerFrame = { IsShown = function() return false end }
EVENT('TRAINER_SHOW'); DufforthTweaksHelperLeveling.Refresh()
""")
check("trainer: a hidden ClassTrainerFrame doesn't turn Learn off at the trainer", ui_lua.eval("RLINE().rowButton.enabled") is True)
ui_lua.execute("SERVICES = { SERVICES[1] }; DufforthTweaksHelperLeveling.Refresh()")
check("trainer: the hover lists what the trainer offers", "The trainer lists 1 spell: Other Recipe" in ui_lua.eval("HOVER(RLINE().rowButton)"), ui_lua.eval("HOVER(RLINE().rowButton)"))
# The trainer you're talking to, then one in your zone, comes first.
ui_lua.execute("""
PL = { { npc = { "James Van Brunt", "", "H", "Undercity", 61, 31 } }, { npc = { "Far One", "", "H", "Orgrimmar", 1, 1 } },
       { npc = { "Karn Stonehoof", "", "H", "Thunder Bluff", 39, 55 } }, { npc = { "Local", "", "H", "Thunder Bluff", 40, 50 } } }
N1 = DufforthTweaksHelperLeveling.Nearest(PL, "Thunder Bluff", "Karn Stonehoof")
N2 = DufforthTweaksHelperLeveling.Nearest(PL, "Thunder Bluff", nil)
N3 = DufforthTweaksHelperLeveling.Nearest(PL, "Ashenvale", nil)
""")
check("trainer place: the one you're talking to first", ui_lua.eval("N1[1].npc[1]") == "Karn Stonehoof" and ui_lua.eval("#N1") == 4)
check("trainer place: then one in your zone", ui_lua.eval("N2[1].npc[1]") == "Karn Stonehoof" and ui_lua.eval("N2[2].npc[1]") == "Local")
check("trainer place: elsewhere, the usual order", ui_lua.eval("N3[1].npc[1]") == "James Van Brunt")
# Forever's trainer list: (name, category, icon), not Classic's (name, rank, category).
ui_lua.execute("""
SERVICES = { { "Other Recipe", "available", 133476 }, { RSTEP.recipe[9], "available", 133483 } }
DufforthTweaksHelperLeveling.Refresh()
""")
check("trainer: Forever's list layout (name, category, icon) still finds an available recipe", ui_lua.eval("RLINE().rowButton.enabled") is True)
ui_lua.execute("SERVICES[2] = { RSTEP.recipe[9], 'unavailable', 133483 }; DufforthTweaksHelperLeveling.Refresh()")
check("trainer: Forever layout, unavailable stays greyed", ui_lua.eval("RLINE().rowButton.enabled") is False)
ui_lua.execute("EVENT('TRAINER_CLOSED'); ClassTrainerFrame = nil; DufforthTweaksHelperLeveling.Refresh()")
ui_lua.execute("REAL = DufforthTweaksHelperLevelNPCs; DufforthTweaksHelperLevelNPCs = { { 'Horde Trainer', '', 'H', 'Orgrimmar', 1, 1 }, {}, { 'Goblin', '', '', 'Tanaris', 1, 1 } }")
ui_lua.execute("PC = DufforthTweaksHelperLeveling.Places({ 3, 10, 0, 1, 50, 0 }, nil, true); PN = DufforthTweaksHelperLeveling.Places({ 3, 10, 0, 1, 50, 0 }, nil)")
check("trainers: a capital city's trainer comes first", ui_lua.eval("PC[1].npc[4]") == "Orgrimmar")
check("vendors: still cheapest first", ui_lua.eval("PN[1].npc[1]") == "Goblin")
ui_lua.execute("DufforthTweaksHelperLevelNPCs = REAL")
ui_lua.execute("EVENT('AUCTION_HOUSE_CLOSED')")
check("button: nothing is printed to chat", int(ui_lua.eval("#CHAT")) == 0)

# At the cap the note shows once, in the list area, not also on the small notice line (user screenshot, 2026-11-28).
ui_lua.execute('SKILLS = { { "Tailoring", false, false, 75, 0, 0, 75 } }; DufforthTweaksHelperLeveling.Refresh()')
notice, empty = str(ui_lua.eval("PARENT.notice.text") or ""), str(ui_lua.eval("PARENT.empty.text") or "")
check("at the cap: the cap note shows once", (notice + empty).count("at your cap") == 1, (notice, empty))

# User scenario (2026-11-29): at 75, 150 and 225 the tab says where to train (NPC, zone) and still plans past the cap.
ui_lua.execute("""
SKILLNAME = "Alchemy"
UnitLevel = function() return 34 end
DufforthTweaksHelperDB = { leveling = { view = "plan", travel = true } }
DufforthTweaksHelperGuideUI = { Refresh = function() end }
function AT(cap, name)
  SKILLS = { { name or SKILLNAME, false, false, cap, 0, 0, cap } }
  DufforthTweaksHelperDB.leveling.profession = name or SKILLNAME
  DufforthTweaksHelperLeveling.Refresh()
end
function NAMES() local out = {} for _, f in ipairs(ROWS()) do out[#out + 1] = (f.name.text or "") .. " // " .. (f.sub.text or "") end return table.concat(out, "\\n") end
""")
for cap, rank, who, zone in ((75, "Journeyman", None, None), (150, "Expert", "Doctor Herbert Halsey", "Undercity"),
                             (225, "Artisan", "Rogvar", "Swamp of Sorrows")):
    ui_lua.execute(f"AT({cap})")
    rows = ui_lua.eval("ROWS()")
    text = ui_lua.eval("NAMES()")
    first = ui_lua.eval("ROWS()[1]")
    head = first.name.text + " | " + first.sub.text
    check(f"cap {cap}: the first row names the trainer, zone and spot",
          f"Train {rank}: " in head and re.search(r"\d+, \d+", head) is not None and (who is None or (who in head and zone in head)), head)
    steps = ui_lua.eval("(function() local n = 0 for _, f in ipairs(ROWS()) do if f.row.step then n = n + 1 end end return n end)()")
    check(f"cap {cap}: a next-rank line, then a plan past the cap", f"Next rank, after you train {rank}:" in text and steps > 0, text[:400])
    check(f"cap {cap}: the plan starts at the cap and goes higher",
          ui_lua.eval("DufforthTweaksHelperLeveling.Current().plan.reached") > cap)
    check(f"cap {cap}: no Craft button for a rank you don't have",
          ui_lua.eval("(function() for _, f in ipairs(ROWS()) do if f.row.craft and string.find(f.row.craft.label, 'Craft') then return false end end return true end)()") is True)
    print(f"     cap {cap}: {len(rows)} rows shown (before: 0), {steps} plan steps | {head}")
ui_lua.execute("AT(150)")
check("cap 150: Rogvar, who only trains from 200, isn't named", "Rogvar" not in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:200])
ui_lua.execute("AT(225)")
text = ui_lua.eval("NAMES()")
check("at the cap: recipes you don't know say when to learn them", "Learn at " in text, text[:500])
check("at the cap: your level short of the rank's is said", "you're 34" in ui_lua.eval("ROWS()[1].sub.text"))
check("at the cap: only your faction's trainers", "Kylanna" not in text)
tip = ui_lua.eval("HOVER(ROWS()[1])")
check("at the cap: the trainer hover says needs, places and the click", "Rogvar" in tip and "Needs " in tip and "arrow points there" in tip, tip)
ui_lua.execute("ROWS()[1].scripts.OnClick(ROWS()[1])")
check("at the cap: a click points the guide arrow at the trainer, no game waypoint",
      ui_lua.eval("DufforthTweaksHelperGuideUI.override.map") == 1435 and all("SetUserWaypoint" not in source(_p) for _p in expand(("Leveling.lua",))),
      ui_lua.eval("DufforthTweaksHelperLeveling.Current().status.text"))
ui_lua.execute("PARENT.shopButton.scripts.OnClick(PARENT.shopButton)")
text = ui_lua.eval("NAMES()")
check("at the cap: the shopping list has the trainer and what to buy", "Train Artisan" in text and "each" in text, text[:400])
ui_lua.execute("PARENT.planButton.scripts.OnClick(PARENT.planButton)")
ui_lua.execute("FACTION = 'Alliance'; AT(225)")
check("at the cap: Alliance gets Alliance trainers", "Kylanna" in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:200])
ui_lua.execute("FACTION = 'Horde'; AT(150, 'Cooking')")
check("a rank from a book says which one and who sells it", "Buy Expert Cookbook from Wulan" in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:200])
ui_lua.execute("AT(225, 'First Aid')")
check("a rank from a quest says which one and who gives it", "Quest Triage: Doctor Gregory Victor" in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:200])
# A recipe you can't learn: right-click takes it out, and you can bring it back (user, 2026-11-29).
ui_lua.execute("DufforthTweaksHelperDB.leveling.view = 'plan'; FACTION = 'Horde'; AT(150, 'Alchemy')")
ui_lua.execute("function FIRSTSTEP() for _, f in ipairs(ROWS()) do if f.row.step then return f end end end")
gone = ui_lua.eval("FIRSTSTEP().row.step.recipe[9]")
ui_lua.execute("FIRSTSTEP().scripts.OnClick(FIRSTSTEP(), 'RightButton')")
text = ui_lua.eval("NAMES()")
check("skip: a right-click takes the recipe out of the plan", ui_lua.eval("FIRSTSTEP().row.step.recipe[9]") != gone and "Skipped recipes: 1" in text, (gone, text[:300]))
ui_lua.execute("for _, f in ipairs(ROWS()) do if f.row.skipped then f.scripts.OnClick(f, 'LeftButton') break end end")
check("skip: a click on that line brings it back", ui_lua.eval("FIRSTSTEP().row.step.recipe[9]") == gone)

ui_lua.execute("DufforthTweaksHelperLevelRanks = {}; AT(225)")
check("no trainer data: still says what to do, with 'an' before Alchemy", "Train Artisan at an Alchemy trainer" in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:200])
ui_lua.execute("REALRECIPES = DufforthTweaksHelperLevelRecipes; DufforthTweaksHelperLevelRecipes = {}; AT(225)")
check("nothing to plan past the cap: the line says why", "No recipe with prices gives points at 225" in ui_lua.eval("NAMES()"), ui_lua.eval("NAMES()")[:300])

# A full profession (user, 2026-12-06: "when i finished my profesion keep showing what i did"): the tab says so, keeps
# the earlier steps and lists what pays, with no error.
ui_lua.execute("DufforthTweaksHelperLevelRecipes = REALRECIPES; DufforthTweaksHelperLevelRanks = nil")
ui_lua.execute('SKILLS = { { "Tailoring", false, false, 300, 0, 0, 300 } }; DufforthTweaksHelperCrafting.Known().spells = {}; DufforthTweaksHelperLeveling.Refresh()')
texts = ui_lua.eval("TEXTS()")
check("full profession: no error, says the profession is full", "hit an error" not in texts and "Profession full" in texts, texts[:300])
check("full profession: shows the section for recipes that pay", "Recipes that pay now" in texts, texts[:300])
ui_lua.execute("SKILLS = { { 'Tailoring', false, false, 40, 0, 0, 75 } }; DufforthTweaksHelperLeveling.Refresh()")
check("a plan row is numbered", "Step 1" in ui_lua.eval("TEXTS()"), ui_lua.eval("TEXTS()")[:300])

# Bracket plan in the tab: build once, keep, rebuild (user, 2026-12-06).
ui_lua.execute("""
SKILLS = { { "Tailoring", false, false, 40, 0, 0, 75 } }
AH = false
AuctionHouseFrame = { IsShown = function() return AH end }
local db = DufforthTweaksHelperDB.leveling
db.locks, db.history, db.brackets, db.view, db.showEarlier, db.bracketPick, db.profession = nil, nil, nil, "plan", false, nil, "Tailoring"
DufforthTweaksHelperCrafting.Known().skip = nil
DufforthTweaksHelperLeveling.Refresh()
LV = DufforthTweaksHelperLeveling._
function SAVED() return LV.SavedBracket({ index = DufforthTweaksHelperLeveling.Current().chosen.index }, 75) end
function STEPSPELLS() local out = {} for _, s in ipairs(DufforthTweaksHelperLeveling.Current().plan.steps) do if not s.prerequisite then out[#out + 1] = s.recipe[1] end end return out end
function NOTES() return table.concat(DufforthTweaksHelperLeveling.Current().notes, "\\n") end
""")
check("bracket: with no saved plan the button is the call to action", ui_lua.eval("SAVED()") is None and ui_lua.eval("PARENT.replan.text") == "Build bracket plan" and ui_lua.eval("PARENT.replan.dthSelected") is True)
check("bracket: the button shows the bracket of your skill", ui_lua.eval("PARENT.bracketButton.text") == "40-75")
check("bracket: today's live plan is still shown, with a note", "No fixed plan yet" in ui_lua.eval("NOTES()") and ui_lua.eval("#STEPSPELLS()") > 0)
ui_lua.execute("PARENT.replan.scripts.OnClick(PARENT.replan)")
check("bracket: pressing it saves the whole plan", ui_lua.eval("SAVED() ~= nil") and ui_lua.eval("#SAVED().steps") > 0 and ui_lua.eval("SAVED().from") == 40 and ui_lua.eval("SAVED().to") == 75)
check("bracket: with the shopping list, expected cost and prices kept", ui_lua.eval("#SAVED().shopping") > 0 and ui_lua.eval("SAVED().total") is not None and ui_lua.eval("next(SAVED().prices) ~= nil") is True)
check("bracket: built without the auction house open says so, and old prices", ui_lua.eval("SAVED().ahOpen") is False and "built without AH open" in ui_lua.eval("NOTES()") and "old prices" in ui_lua.eval("NOTES()"), ui_lua.eval("NOTES()"))
check("bracket: the button becomes Rebuild", ui_lua.eval("PARENT.replan.text") == "Rebuild" and ui_lua.eval("PARENT.replan.dthSelected") is False)
saved_spells = [ui_lua.eval("SAVED().steps[%d].spell" % i) for i in range(1, ui_lua.eval("#SAVED().steps") + 1)]
# Frozen: skill-ups and new prices don't change it.
ui_lua.execute("KEEPPRICES = DufforthTweaksHelperPrices; DufforthTweaksHelperPrices = { at = 5 }; SKILLS[1][4] = 46; DufforthTweaksHelperLeveling.Refresh()")
after = [ui_lua.eval("STEPSPELLS()[%d]" % i) for i in range(1, ui_lua.eval("#STEPSPELLS()") + 1)]
check("bracket: skill-ups and lost prices don't change the plan, only where you are in it", after == saved_spells[len(saved_spells) - len(after):] and ui_lua.eval("DufforthTweaksHelperLeveling.Current().plan.steps[1].from") == 46, (after, saved_spells))
check("bracket: it says it is kept", "stays as it is" in ui_lua.eval("NOTES()"))
# Impossible step: a clear warning, the plan stays.
ui_lua.execute("DufforthTweaksHelperCrafting.Known().skip = { [SAVEDFIRST or DufforthTweaksHelperLeveling.Current().plan.steps[1].recipe[1]] = true }; DufforthTweaksHelperLeveling.Refresh()")
check("bracket: an impossible step shows a warning and the plan is kept", "can't go on" in ui_lua.eval("NOTES()") and ui_lua.eval("SAVED() ~= nil"), ui_lua.eval("NOTES()")[:200])
check("bracket: the button then says Rebuild from here", ui_lua.eval("PARENT.replan.text") == "Rebuild from here")
ui_lua.execute("DufforthTweaksHelperPrices = KEEPPRICES")
ui_lua.execute("time = function() return 5000 end; PARENT.replan.scripts.OnClick(PARENT.replan)")
check("bracket: Rebuild makes a new plan from your skill without the impossible step", ui_lua.eval("SAVED().builtAt") == 5000 and ui_lua.eval("#DufforthTweaksHelperLeveling.Current().plan.broken") == 0 and ui_lua.eval("SAVED().from") == 46, ui_lua.eval("SAVED().from"))
# Per character and profession.
check("bracket: saved per profession", ui_lua.eval("LV.SavedBracket({ index = 1 }, 75)") is None)
ui_lua.execute("UnitGUID = function() return 'Player-1-OTHER' end")
check("bracket: and per character", ui_lua.eval("LV.SavedBracket({ index = DufforthTweaksHelperLeveling.Current().chosen.index }, 75)") is None)
ui_lua.execute("UnitGUID = nil")
ui_lua.execute('DufforthTweaksHelperCrafting.Known().skip = nil; DufforthTweaksHelperLeveling.Refresh(); PARENT.replan.scripts.OnClick(PARENT.replan)')
# AH open: tagged, and prices from a search count as live.
ui_lua.execute("""AH = true
local id
for _, part in ipairs(DufforthTweaksHelperLeveling.Current().plan.steps[1].candidate.parts) do if part.source == "auction" then id = part.id; break end end
DufforthTweaksHelperLeveling.SawPrice(DufforthTweaksHelperLeveling._.Market(), id, 77)
DufforthTweaksHelperDB.leveling.seenPrices[DufforthTweaksHelperLeveling._.Market()][id][2] = 4000000000 -- newer than the download
DufforthTweaksHelperLeveling.Refresh()
PARENT.replan.scripts.OnClick(PARENT.replan)""")
check("bracket: built at the auction house says so", ui_lua.eval("SAVED().ahOpen") is True and "auction house open" in ui_lua.eval("NOTES()"), ui_lua.eval("NOTES()")[:200])
check("bracket: prices from your searches are not tagged old", ui_lua.eval("SAVED().live") is True and "old prices" not in ui_lua.eval("NOTES()"))
# Leftovers.
ui_lua.execute("SHOPID = SAVED().shopping[1].id; C_Item = C_Item or {}; C_Item.GetItemCount = function(id) if id == SHOPID then return 100000 end return 0 end; DufforthTweaksHelperLeveling.Refresh()")
check("bracket: materials beyond what the rest needs are listed as leftovers",
      ui_lua.eval("#DufforthTweaksHelperLeveling.Current().plan.leftovers") > 0 and "Leftover materials" in ui_lua.eval("TEXTS()"))
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function() return 0 end; AH = false")
# Next bracket: pick it and build.
ui_lua.execute("DufforthTweaksHelperDB.leveling.bracketPick = 1; DufforthTweaksHelperLeveling.Refresh()")
check("bracket: the next bracket can be picked", ui_lua.eval("PARENT.bracketButton.text") == "75-150" and ui_lua.eval("PARENT.replan.text") == "Build bracket plan")
ui_lua.execute("DufforthTweaksHelperDB.leveling.bracketPick = nil; DufforthTweaksHelperLeveling.Refresh()")

# Shopping list with what you hold (user, 2026-12-06: "the shoping list doesnt have what i already bought or how many more
# items i need if i already have some in my bag").
ui_lua.execute("""
SKILLS = { { "Tailoring", false, false, 40, 0, 0, 75 } }
AH = false
local db = DufforthTweaksHelperDB.leveling
db.locks, db.history, db.brackets, db.mail, db.view, db.showEarlier, db.bracketPick = nil, nil, nil, nil, "plan", false, nil
DufforthTweaksHelperCrafting.Known().skip = nil
HAVE, BANK, MAILBOX = {}, {}, {}
C_Item = C_Item or {}; C_Item.GetItemCount = function(id, bank) return (HAVE[id] or 0) + (bank and (BANK[id] or 0) or 0) end
GetInboxNumItems = function() return 1 end
GetInboxItem = function(i, j) local k = 0 for id, n in pairs(MAILBOX) do k = k + 1; if k == j then return "n", id, "t", n end end return nil end
DufforthTweaksHelperLeveling.Refresh()
LV = DufforthTweaksHelperLeveling._
function COST() return (select(2, DufforthTweaksHelperLeveling.ShoppingNeeds(DufforthTweaksHelperLeveling.Current().plan))) end
function ALLDONE() return (select(3, DufforthTweaksHelperLeveling.ShoppingNeeds(DufforthTweaksHelperLeveling.Current().plan))) end
function NEEDROWS() return (DufforthTweaksHelperLeveling.ShoppingNeeds(DufforthTweaksHelperLeveling.Current().plan)) end
function NEEDS() return DufforthTweaksHelperLeveling.ShoppingNeeds(DufforthTweaksHelperLeveling.Current().plan) end
function NEED(id) for _, t in ipairs((NEEDS())) do if t.id == id then return t end end end
FIRST = (NEEDS())[1]
function BUYLINE(id) for _, f in ipairs(ROWS()) do if f.row.buy and f.row.buy.id == id then return f end end end
""")
need0 = ui_lua.eval("FIRST.count")
check("list: nothing in the bags: all missing, the cost is the whole amount", ui_lua.eval("FIRST.missing") == need0 and ui_lua.eval("FIRST.have") == 0 and ui_lua.eval("FIRST.cost") == ui_lua.eval("FIRST.each * FIRST.count"))
ui_lua.execute("HAVE[FIRST.id] = math.floor(FIRST.count / 2); DufforthTweaksHelperLeveling.Refresh()")
have_half = need0 // 2
check("list: partial have shows have/need and how many are missing", ui_lua.eval("NEED(FIRST.id).have") == have_half and ui_lua.eval("NEED(FIRST.id).missing") == need0 - have_half,
      (ui_lua.eval("NEED(FIRST.id).have"), ui_lua.eval("NEED(FIRST.id).missing")))
check("list: the cost counts only what is missing", ui_lua.eval("NEED(FIRST.id).cost") == ui_lua.eval("NEED(FIRST.id).each") * (need0 - have_half))
ui_lua.execute("PARENT.shopButton.scripts.OnClick(PARENT.shopButton)")
buy_rows = [r for r in ui_lua.eval("ROWS()").values() if r.row.buy and r.row.buy.missing is not None]
mine = [r for r in buy_rows if r.row.buy.id == ui_lua.eval("FIRST.id")][0]
check("list: the line says have/need and what is missing", f"{have_half}/{need0}" in mine.name.text and f"need {need0 - have_half}" in mine.name.text, mine.name.text)
check("list: the line's price is only for the missing part", mine.cost.text == ui_lua.eval("LV.Money(NEED(FIRST.id).cost)"), mine.cost.text)
total_missing = ui_lua.eval("COST()")
check("list: the summary counts only the missing quantity", ui_lua.eval("LV.Money(COST())") in ui_lua.eval("PARENT.summary.text"), ui_lua.eval("PARENT.summary.text"))
check("list: that is less than the whole list costs", total_missing < sum(r.row.buy.each * r.row.buy.count for r in buy_rows), total_missing)
tip = ui_lua.eval("HOVER(BUYLINE(FIRST.id))")
check("list: hovering splits what you hold by place", "In your bags" in tip and "Still to get" in tip, tip[:200])
# Bank and mail count too, with a hover split.
ui_lua.execute("HAVE[FIRST.id] = 2; BANK[FIRST.id] = 3; MAILBOX[FIRST.id] = 4; EVENT('MAIL_INBOX_UPDATE')")
held = ui_lua.eval("NEED(FIRST.id).held")
check("list: bank and mail are counted with the bags", ui_lua.eval("NEED(FIRST.id).have") == 9 and held.bags == 2 and held.bank == 3 and held.mail == 4, (ui_lua.eval("NEED(FIRST.id).have"),))
mine_row = [r for r in ui_lua.eval("ROWS()").values() if r.row.buy and r.row.buy.id == ui_lua.eval("FIRST.id")][0]
tip = ui_lua.eval("HOVER(BUYLINE(FIRST.id))")
check("list: the hover shows bags, bank and mailbox separately", all(w in tip for w in ("In your bags", "In your bank", "In your mailbox", "You have")), tip[:300])
check("list: mail events save the mailbox per character", ui_lua.eval("DufforthTweaksHelperDB.leveling.mail[DufforthTweaksHelperCrafting.Key()][FIRST.id]") == 4)
# A complete item turns green and goes to the bottom.
ui_lua.execute("HAVE[FIRST.id] = 100000; BANK[FIRST.id] = 0; MAILBOX = {}; EVENT('MAIL_INBOX_UPDATE')")
rows_after = [r for r in ui_lua.eval("ROWS()").values() if r.row.buy and r.row.buy.missing is not None]
check("list: a complete item turns green", "|cff40c040" in rows_after[-1].name.text and rows_after[-1].row.buy.id == ui_lua.eval("FIRST.id"), rows_after[-1].name.text)
check("list: and moves to the bottom with no price", rows_after[-1].cost.text == "" and all(not r.row.buy.done for r in rows_after[:-1]))
# Everything had: the list says so.
ui_lua.execute("for _, t in ipairs((NEEDS())) do HAVE[t.id] = 100000 end; DufforthTweaksHelperLeveling.Refresh()")
check("list: everything held: it says so", "you have all the materials on the list" in ui_lua.eval("PARENT.summary.text") and ui_lua.eval("ALLDONE()") is True and ui_lua.eval("COST()") == 0)
# Step rows agree with the list.
ui_lua.execute("DufforthTweaksHelperDB.leveling.view = 'plan'; DufforthTweaksHelperLeveling.Refresh()")
part_rows = [r.row for r in ui_lua.eval("ROWS()").values() if r.row.part and not r.row.nested and not r.row.made]
check("list: the step's material rows use the same counts (bags + bank + mail)", all(p.have == p.need for p in part_rows) and len(part_rows) > 0)
# Materials already spent by crafts are not asked for again (the frozen plan only counts the crafts left).
ui_lua.execute("""
HAVE, BANK, MAILBOX = {}, {}, {}
DufforthTweaksHelperDB.leveling.view = "plan"
DufforthTweaksHelperLeveling.Refresh()
PARENT.replan.scripts.OnClick(PARENT.replan)
""")
n40 = {t.id: t.count for t in ui_lua.eval("NEEDROWS()").values()}
ui_lua.execute("for _, t in ipairs((NEEDS())) do HAVE[t.id] = t.count end; SKILLS[1][4] = 46; DufforthTweaksHelperLeveling.Refresh()")
n46 = {t.id: t.count for t in ui_lua.eval("NEEDROWS()").values()}
check("spent: after crafting, the plan needs fewer of each material (the spent ones are not asked for again)", all(n46[i] <= n40[i] for i in n46) and any(n46[i] < n40[i] for i in n46), (n40, n46))
ui_lua.execute("for _, t in ipairs((NEEDS())) do HAVE[t.id] = t.count end; DufforthTweaksHelperLeveling.Refresh()")
check("spent: what is left in the bags covers what is left to craft", ui_lua.eval("COST()") == 0 and ui_lua.eval("ALLDONE()") is True)
ui_lua.execute("C_Item = C_Item or {}; C_Item.GetItemCount = function() return 0 end; GetInboxNumItems = nil; GetInboxItem = nil")

# Enchants: cast on the same item again and again, no product (profession 3 here so nothing above changes).
lua.execute("""
C_Spell = C_Spell or {}
ENCHANT_ROWS = {
  { 60, 3, 1, 100, 140, 0, 1, 0, "Cheap Enchant", "?", 0, { 1, 1 }, 6218 },
  { 61, 3, 1, 100, 140, 601, 1, 10, "Expensive Wand", "s", 0, { 900, 5 } },
}
for _, r in ipairs(ENCHANT_ROWS) do table.insert(DufforthTweaksHelperLevelRecipes, r) end
function PLAN3(known)
  P = DufforthTweaksHelperLeveling.Plan(3, 40, 60, { spells = known, scanned = {} }, { unlearned = true, resale = true }, PRICES, "H", SOLD)
  local out = {}
  for _, s in ipairs(P.steps) do out[#out + 1] = s.recipe[9] .. " " .. s.from .. "-" .. s.to end
  return table.concat(out, ", ")
end
""")
plan = lua.eval("PLAN3({ [60] = true })")
check("enchant: a cheap known one beats an expensive item craft", plan == "Cheap Enchant 40-60", plan)
check("enchant: nothing to sell, so no sell advice", lua.eval("P.steps[1].sell") is None and lua.eval("P.steps[1].back") == 0)
check("enchant: the gold lost is the materials", lua.eval("P.total") == lua.eval("P.steps[1].materials") and lua.eval("P.total") > 0, lua.eval("P.total"))
plan = lua.eval("PLAN3({})")
check("enchant: one with no known source is only used when you know it", plan == "Expensive Wand 40-60", plan)
lua.execute("for _ = 1, #ENCHANT_ROWS do table.remove(DufforthTweaksHelperLevelRecipes) end")

# The enchant on screen: its row says to cast it again and again, and the button only shows it in the game's window.
ench = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): ench.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
ench.execute(MOCK)
ench.execute(UI)
for name in expand(("Core.lua", "Prices.lua", "Crafts.lua", "Disenchant.lua", "Crafting.lua", "LevelingData.lua", "Leveling.lua")):
    ench.execute(source(name))
ench.execute("""
DufforthTweaksHelperLevelRecipes = { { 60, 9, 1, 100, 140, 0, 1, 0, "Cheap Enchant", "s", 0, { 2996, 1 }, 6218 } }
C_Item = C_Item or {}; C_Item.GetItemCount = function() return 50 end
C_Spell = C_Spell or {}; C_Spell.GetSpellTexture = function(id) return "spellicon" .. id end
OPENED, CRAFTED = {}, {}
C_TradeSkillUI = { GetRecipeInfo = function() return { learned = true, numAvailable = 50 } end,
  CraftRecipe = function(id) CRAFTED[#CRAFTED + 1] = id end, OpenRecipe = function(id) OPENED[#OPENED + 1] = id end }
DufforthTweaksHelperCrafting.Known().spells[60] = true
DufforthTweaksHelperLeveling._.placeNow.tradeSkill = true
DufforthTweaksHelperLeveling.BuildPanel(PARENT, 424); DufforthTweaksHelperLeveling.Refresh()
""")
text = ench.eval("TEXTS()")
check("enchant UI: the step says to cast it on the same item again and again", "on the same item, again and again" in text and "gold lost" in text, text[:600])
tip = ench.eval("(function() for _, f in ipairs(ROWS()) do if f.row.step then return HOVER(f) end end return '' end)()")
check("enchant UI: the tooltip names the rod and says each cast replaces it", "each cast replaces the enchant" in tip and "Needs in your bags:" in tip, tip)
step = "(function() local Lv = DufforthTweaksHelperLeveling._; return Lv.current.plan.steps[1] end)()"
state = ench.eval("DufforthTweaksHelperLeveling._.EnchantCraftState(" + step + ", DufforthTweaksHelperLeveling._.FindOpenRecipe(60, 'Cheap Enchant'))")
check("enchant UI: the button shows the enchant instead of casting it without a target", state.label == "Show" and state.enabled, state.label)
state.run()
check("enchant UI: a click opens it and casts nothing", int(ench.eval("#OPENED")) == 1 and int(ench.eval("#CRAFTED")) == 0)

print(f"\n{len(fails)} failed" if fails else "\nall passed")
sys.exit(1 if fails else 0)
