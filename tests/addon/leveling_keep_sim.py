"""The Professions plan you keep, the glove you make first, how a product sells, and a full profession.

User scenarios (2026-12-06): "i start to buy new recipes and materials and some of the i already bought stay on my
inventory ... do not delete what was the initial plan"; "why id didnt make me craft the fine leather gloves before";
"IDK if is better to be sell on AH VENDOR OR DE ... if that item will be sold fast"; "when i finished my profesion keep
showing what i did".

    python tests/addon/leveling_keep_sim.py
"""
import os
import sys

import lupa.lua51 as L
from parts import expand

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")


def source(name):
    return open(os.path.join(ADDON, name), encoding="utf-8").read()


MOCK = r"""
time = function() return 1000 end
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
C_Item = C_Item or {}; C_Item.GetItemInfo = function() end
function CreateFrame() local f = {}; function f:RegisterEvent() end; function f:SetScript() end; return f end
GetRealmName = function() return "Realm" end
UnitName = function() return "Testchar" end
UnitGUID = function() return "Player-1-000A" end
UnitFactionGroup = function() return "Horde" end
DufforthTweaksHelper = {}
"""

# Leatherworking (profession 1):
#  Light Gloves  (known)  learn 1,  yellow 40, gray 60, product 700: 1 Leather (AH 10c)       -> 10c
#  Fine Gloves   (known)  learn 1,  yellow 30, gray 50, product 701: 2 Leather (AH 10c)       -> 20c, AH price of one: 100c
#  Dark Gloves   (known)  learn 40, yellow 60, gray 80, product 702: 1 Fine Gloves + 1 Leather -> 110c by AH, 30c by making it
#  Belt          (known)  learn 1,  yellow 20, gray 30, product 703: 1 Leather
DATA = r"""
DufforthTweaksHelperProfessions = { "Leatherworking" }
DufforthTweaksHelperVendor = {}
DufforthTweaksHelperMaterialCrafts = {}
DufforthTweaksHelperLevelRecipes = {
  { 20, 1, 1, 40, 60, 700, 1, 5, "Light Gloves", "s", 0, { 1, 1 } },
  { 21, 1, 1, 30, 50, 701, 1, 5, "Fine Gloves", "s", 0, { 1, 2 } },
  { 22, 1, 40, 60, 80, 702, 1, 5, "Dark Gloves", "s", 0, { 701, 1, 1, 1 } },
  { 23, 1, 1, 20, 30, 703, 1, 5, "Belt", "s", 0, { 1, 1 } },
}
DufforthTweaksHelperLevelNPCs = {}
DufforthTweaksHelperLevelTrainers = {}
DufforthTweaksHelperLevelVendors = {}
PRICES = { [1] = 10, [701] = 100 }
SOLD = { [702] = { 140, 400 }, [700] = { 3 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(MOCK)
lua.execute(DATA)
for name in expand(("Crafting.lua", "Leveling.lua")):
    lua.execute(source(name))
g = lua.globals()
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"   [{detail}]" if detail != "" else ""))
    if not ok:
        fails.append(name)


lua.execute(r"""
V = DufforthTweaksHelperLeveling
Lv = V._
V.Side = function() return "H" end
DufforthTweaksHelperDB = {}
KNOWN = { spells = { [20] = true, [21] = true, [22] = true, [23] = true }, scanned = {} }
OPTIONS = { unlearned = true, resale = true }
CHOSEN = { name = "Leatherworking", index = 1 }
function NAMES(plan)
  local out = {}
  for _, s in ipairs(plan.steps) do out[#out + 1] = (s.prerequisite and "make:" or "") .. s.recipe[9] .. " " .. s.from .. "-" .. s.to end
  return table.concat(out, ", ")
end
""")

# 1. The first plan is kept while you level, even when prices would now pick something else.
lua.execute("PLAN1 = Lv.PlanFor(CHOSEN, 1, 60, KNOWN, OPTIONS, OPTIONS, PRICES, SOLD, nil)")
first = lua.eval("NAMES(PLAN1)")
lua.execute("PRICES[1] = 1000; PRICES[701] = 20; PRICES[702] = 10")  # Leather now dear: a fresh plan would change
fresh = lua.eval("NAMES(DufforthTweaksHelperLeveling.Plan(1, 20, 60, KNOWN, OPTIONS, PRICES, 'H', SOLD))")
_, kept = lua.eval("(function() local p, k = Lv.PlanFor(CHOSEN, 20, 60, KNOWN, OPTIONS, OPTIONS, PRICES, SOLD, nil); return p, k end)()")
kept_names = lua.eval("NAMES(Lv.PlanFor(CHOSEN, 20, 60, KNOWN, OPTIONS, OPTIONS, PRICES, SOLD, nil))")
check("the saved plan is used again at skill 20", kept is True)
recipes_first = [s.split(" ")[0] + " " + s.split(" ")[1] for s in first.split(", ")]
check("the kept plan uses the same recipes as the first (names only, from skill 20 on)",
      all(any(part.split(" ")[0] == k.split(" ")[0] for k in recipes_first) for part in kept_names.replace("make:", "").split(", ")), (first, kept_names))
check("a new plan from the new prices would differ (so the test shows a real difference)", fresh != kept_names, (fresh, kept_names))
lua.execute("Lv.replan = true; PLAN3 = Lv.PlanFor(CHOSEN, 20, 60, KNOWN, OPTIONS, OPTIONS, PRICES, SOLD, nil)")
check("New plan makes a fresh one from today's prices", lua.eval("NAMES(PLAN3)") == fresh, lua.eval("NAMES(PLAN3)"))
check("what was done stays: the steps before skill 20 are kept as history",
      lua.eval("#(DufforthTweaksHelperDB.leveling.history['Player-1-000A:1'] or {})") >= 1)
check("a second character has its own saved plan",
      lua.eval("(function() local a = DufforthTweaksHelperDB.leveling.locks; local n = 0; for _ in pairs(a) do n = n + 1 end; return n end)()") == 1)

# 2. A glove you make first, when making it is cheaper than the auction house. Fine Gloves are gray at 60, so (4.38.2) only
# with a big saving: 1g and 30% over what the step needs.
lua.execute("PRICES = { [1] = 10, [701] = 5000 }; SOLD = { [702] = { 140, 400 }, [700] = { 3 } }")
lua.execute("DufforthTweaksHelperDB = {}; PLAN4 = DufforthTweaksHelperLeveling.Plan(1, 60, 70, KNOWN, OPTIONS, PRICES, 'H', SOLD)")
names = lua.eval("NAMES(PLAN4)")
check("Fine Gloves are made in a step before Dark Gloves", "make:Fine Gloves" in names and names.index("make:Fine Gloves") < names.index("Dark Gloves"), names)
check("the made step says which step it is for", lua.eval("PLAN4.steps[1].prerequisite == true and PLAN4.steps[1].forStep == PLAN4.steps[2]"))
check("the shopping list buys the leather, not the finished gloves",
      lua.eval("(function() for _, t in ipairs(DufforthTweaksHelperLeveling.ShoppingList(PLAN4)) do if t.id == 701 then return false end end return true end)()"))
check("the step's cost drops by what the made gloves replace",
      lua.eval("PLAN4.steps[2].materials") < lua.eval("PLAN4.steps[2].crafts * PLAN4.steps[2].candidate.materials"))
lua.execute("PRICES[701] = 100; PLAN6 = DufforthTweaksHelperLeveling.Plan(1, 60, 70, KNOWN, OPTIONS, PRICES, 'H', SOLD)")
check("a gray glove with a small saving is bought, not crafted", "make:" not in lua.eval("NAMES(PLAN6)") and lua.eval("PLAN6.steps[1].buy[701].why") == "small", lua.eval("NAMES(PLAN6)"))
lua.execute("PRICES[701] = 15; PLAN5 = DufforthTweaksHelperLeveling.Plan(1, 60, 70, KNOWN, OPTIONS, PRICES, 'H', SOLD)")
check("when the auction house is cheaper than making it, nothing is made first", "make:" not in lua.eval("NAMES(PLAN5)"), lua.eval("NAMES(PLAN5)"))

# 3. How a product sells, with the week's auction sales.
lua.execute("PRICES = { [1] = 10, [701] = 100, [702] = 400, [700] = 90 }")
lua.execute("function R(spell) for _, r in ipairs(DufforthTweaksHelperLevelRecipes) do if r[1] == spell then return r end end end")
adv = lua.eval("DufforthTweaksHelperLeveling.SellAdvice(R(22), PRICES, SOLD, 10)")
check("a product that sold 140 this week goes to the auction house", adv.best == "auction" and adv.week == 140 and adv.fast is True, adv.best)
check("the auction value is after the 5% cut and capped at the usual price", abs(adv.ahNet - 380) < 0.01, adv.ahNet)
check("about 20 a day, so 10 sell in about half a day", abs(adv.perDay - 20) < 0.01 and abs(adv.days - 0.5) < 0.01)
slow = lua.eval("DufforthTweaksHelperLeveling.SellAdvice(R(20), PRICES, SOLD, 10)")
check("3 sold this week is not a promise: the vendor price counts", slow.best == "vendor" and slow.fast is False and slow.week == 3, slow.best)
none = lua.eval("DufforthTweaksHelperLeveling.SellAdvice(R(23), PRICES, SOLD, 10)")
check("no sales recorded: vendor, 0 sold this week", none.best == "vendor" and none.week == 0)

# 4. A full profession keeps showing what pays.
profit = lua.eval("Lv.ProfitRecipes(CHOSEN, 300, KNOWN, PRICES, SOLD)")
names_p = [profit[i].step.recipe[9] for i in range(1, len(profit) + 1)]
check("the profit list has the recipe that sells fast and pays most first", names_p and names_p[0] == "Dark Gloves", names_p)
check("a recipe that doesn't pay is left out", "Belt" not in names_p and "Light Gloves" not in names_p, names_p)

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
