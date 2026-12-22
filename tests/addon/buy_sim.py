"""The quantity box that opens from Search at a vendor: type any number, it buys that many through the
game's own purchases, paced, and says what it had to cut.

    python tests/addon/buy_sim.py
"""
import sys

import layout_mock

fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"   [{detail}]" if detail != "" else ""))
    if not ok:
        fails.append(name)


# A vendor whose items are set per scenario. Item 100: one at a time, stacks of 20. Item 200: sold 5 at a time.
SHOP = r"""
ITEMS = {
  { id = 100, price = 10, stackCount = 1, numAvailable = -1 },
  { id = 200, price = 50, stackCount = 5, numAvailable = -1 },
}
MONEY, FREE, HAVE, BOUGHT, SPENT = 1000000, 40, {}, {}, 0
MerchantFrame = CreateFrame("Frame", "MerchantFrame", UIParent)
MerchantFrame:SetSize(336, 444); MerchantFrame:SetPoint("TOPLEFT", 16, -116)
MerchantFrame.page = 1
MerchantFrame_Update = function() end
"""

game = layout_mock.Game("enUS", "WARRIOR")
lua = game.lua
lua.execute(SHOP)
for name, code in {
    "GetMerchantNumItems": "function() return #ITEMS end",
    "GetMerchantItemID": "function(i) return ITEMS[i] and ITEMS[i].id end",
    "GetMerchantItemMaxStack": "function() return 20 end",
    "C_MerchantFrame.GetItemInfo": "function(i) local t = ITEMS[i] return t and { price = t.price, stackCount = t.stackCount, numAvailable = t.numAvailable, isPurchasable = true, hasExtendedCost = false } end",
    "BuyMerchantItem": """function(i, n) local t = ITEMS[i] local units = n or t.stackCount
        BOUGHT[#BOUGHT + 1] = { i, n or false }; HAVE[t.id] = (HAVE[t.id] or 0) + units
        local cost = units / t.stackCount * t.price; MONEY = MONEY - cost; SPENT = SPENT + cost end""",
    "GetMoney": "function() return MONEY end",
    "C_Container.GetContainerNumFreeSlots": "function(bag) if bag == 0 then return FREE, 0 end return 0, 0 end",
    "C_Item.GetItemCount": "function(id) return HAVE[id] or 0 end",
    "C_Item.GetItemMaxStackSizeByID": "function() return 20 end",
    "C_Item.GetItemNameByID": "function(id) return 'Thread ' .. id end",
}.items():
    game.api(name, code)

check("loads", not game.load_errors, "; ".join(game.load_errors))
for event in ("PLAYER_LOGIN", "PLAYER_ENTERING_WORLD"):
    game.fire(event)
game.tick(5)
lua.execute("Lv = DufforthTweaksHelperLeveling._")


def reset(**over):
    lua.execute("MerchantFrame:Show(); if Lv.buyBox then Lv.buyBox:Hide() end")
    game.tick(30)
    lua.execute("MONEY, FREE, HAVE, BOUGHT, SPENT = 1000000, 40, {}, {}, 0; ITEMS[1].numAvailable, ITEMS[2].numAvailable = -1, -1")
    for key, value in over.items():
        lua.execute(f"{key} = {value}")
    game.fire("MERCHANT_SHOW")


def run(seconds=30):
    for _ in range(int(seconds * 4)):
        game.tick(0.25)


def open_box(item=100, missing=45):
    lua.execute(f"Lv.OpenBuyBox({item}, {missing})")


def type_(text):
    lua.execute(f"""local e = Lv.buyBox.edit; e:SetText("{text}"); if e.scripts.OnTextChanged then e.scripts.OnTextChanged(e, true) end""")


def press_buy():
    lua.execute("local b = Lv.buyBox.buy; if b.on then b.scripts.OnClick(b) end")


def enter():
    lua.execute("local e = Lv.buyBox.edit; e.scripts.OnEnterPressed(e)")


def info():
    return str(lua.eval("(Lv.buyBox.info.text or '') .. ' | ' .. (Lv.buyBox.note.text or '')"))


def have(item=100):
    return int(lua.eval(f"HAVE[{item}] or 0"))


def calls():
    return int(lua.eval("#BOUGHT"))


def shown():
    return bool(lua.eval("Lv.buyBox ~= nil and Lv.buyBox.shown"))


# ---- Opening and preview ----
reset()
open_box(100, 45)
check("the box opens, prefilled with the missing amount", shown() and lua.eval("Lv.buyBox.edit.text") == "45")
check("before buying it says how many and the total", "45" in info() and "Total" in info(), info())
check("opening buys nothing", calls() == 0)

# ---- More than one stack, paced ----
type_("45")
press_buy()
check("one purchase at once, the rest paced", calls() == 1, calls())
press_buy()
enter()
check("a second click or Enter while buying adds nothing", calls() == 1, calls())
run()
check("more than one stack: 20 + 20 + 5", have() == 45 and calls() == 3, f"{have()} in {calls()}")
check("says what was bought", "Bought 45" in info(), info())
enter()
run()
check("Enter after a purchase does not buy it again", have() == 45, have())

reset()
open_box()
type_("500")
enter()
run()
check("Enter buys, any amount", have() == 500 and calls() == 25, f"{have()} in {calls()}")

# ---- Bundles ----
reset()
open_box(200, 12)
check("bundles: rounds up to whole bundles and says so", "15" in info() and "5 at a time" in info(), info())
press_buy()
run()
check("bundles: one call per bundle", have(200) == 15 and calls() == 3 and lua.eval("BOUGHT[1][2]") is False, f"{have(200)} in {calls()}")

# ---- Limits ----
reset()
lua.execute("ITEMS[1].numAvailable = 30")
open_box(100, 45)
check("limited stock: says what was cut and why", "30" in info() and "stock" in info(), info())
press_buy()
run()
check("limited stock: buys only what is there", have() == 30, have())

reset(MONEY=250)
open_box(100, 45)
check("not enough money: says so", "25" in info() and "money" in info(), info())
press_buy()
run()
check("not enough money: buys what you can pay", have() == 25 and lua.eval("MONEY") == 0, have())

reset(FREE=0)
open_box(100, 45)
check("full bags: says so and can't buy", "bags" in info() and lua.eval("Lv.buyBox.buy.on") is False, info())
enter()
run()
check("full bags: Enter buys nothing", calls() == 0)

reset(FREE=1)
lua.execute("HAVE[100] = 5")
open_box(100, 45)
press_buy()
run()
check("nearly full bags: fills the free slot and the partial stack", have() == 5 + 35, have())
check("nearly full bags: says why it was cut", "bags" in info(), info())

reset()
open_box(100, 100)
press_buy()
lua.execute("FREE = 0; HAVE[100] = 20")
run()
check("bags filled midway: stops and says why", have() == 20 and "bags" in info(), f"{have()} {info()}")

reset()
open_box(100, 100)
press_buy()
lua.execute("ITEMS[1].numAvailable = 0")
run()
check("sold out midway: stops", have() == 20 and "stock" in info(), f"{have()} {info()}")

# ---- The vendor window closes ----
reset()
open_box(100, 200)
press_buy()
lua.execute("MerchantFrame:Hide()")
game.fire("MERCHANT_CLOSED")
run()
check("vendor closed midway: the box closes and buying stops", not shown() and have() == 20, have())

reset()
open_box(100, 45)
game.fire("MERCHANT_CLOSED")
check("vendor closed: the box closes", not shown())

reset()
open_box(100, 200)
press_buy()
lua.execute("Lv.buyBox.edit.scripts.OnEscapePressed(Lv.buyBox.edit)")
run()
check("Escape closes the box and stops", not shown() and have() == 20, have())

# ---- Bad input ----
for text in ("", "0", "abc", "-5", "1.5"):
    reset()
    open_box(100, 45)
    type_(text)
    press_buy()
    enter()
    run(2)
    check(f"input {text!r}: nothing is bought and it says what to type", calls() == 0 and "Type" in info() and lua.eval("Lv.buyBox.buy.on") is False, info())

reset()
open_box(100, 0)
check("nothing missing: empty box, no purchase", (lua.eval("Lv.buyBox.edit.text") or "") == "" and "Type" in info(), info())

# ---- Search opens it ----
reset()
lua.execute("Lv.placeNow.merchant = true; Lv.current.merchant = Lv.ReadMerchant(); Lv.SearchRow({ buy = { id = 100, count = 33 } })")
check("Search at a vendor opens the box with the missing amount", shown() and lua.eval("Lv.buyBox.edit.text") == "33")
check("Search never buys by itself", calls() == 0)
reset()
lua.execute("Lv.placeNow.merchant = true; Lv.current.merchant = Lv.ReadMerchant(); Lv.SearchRow({ buy = { id = 999, count = 3 } })")
check("an item the vendor doesn't sell opens no box", not shown())

# ---- Finding the item in the vendor window: the page is only read, never turned (R27) ----
reset()
lua.execute("""
MERCHANT_ITEMS_PER_PAGE, UPDATES = 10, 0
MerchantFrame_Update = function() UPDATES = UPDATES + 1 end
for i = 1, 10 do local f = CreateFrame("Frame", "MerchantItem" .. i, MerchantFrame); f.ItemButton = CreateFrame("Button", nil, f) end
hooksecurefunc = function(name, f) local old = _G[name]; _G[name] = function(...) old(...); f(...) end end
SLOT = function(i) return _G["MerchantItem" .. i].ItemButton end
""")
check("an item on the open page is lit up", lua.eval("(Lv.ShowAtVendor(3))") is True and lua.eval("Lv.vendorGlow.shown and Lv.vendorGlow.parent == SLOT(3)"))
page = lua.eval("(function() local p, n = Lv.ShowAtVendor(13) return n end)()")
check("an item on another page: says which page, turns nothing", page == 2 and lua.eval("MerchantFrame.page") == 1 and lua.eval("UPDATES") == 0 and not lua.eval("Lv.vendorGlow.shown"), page)
lua.execute("MerchantFrame.page = 2; MerchantFrame_Update()")
check("turning to that page yourself lights it up", lua.eval("Lv.vendorGlow.shown and Lv.vendorGlow.parent == SLOT(3)"))
lua.execute("MerchantFrame.page = 1; MerchantFrame_Update()")
check("leaving that page puts the light out", not lua.eval("Lv.vendorGlow.shown"))
lua.execute("MerchantFrame.page = 2; MerchantFrame.selectedTab = 2; MerchantFrame_Update()")
check("the buyback tab is never lit", not lua.eval("Lv.vendorGlow.shown"))
lua.execute("MerchantFrame.selectedTab = 1; MerchantFrame_Update()")
run(6)
check("the light goes out after a few seconds", not lua.eval("Lv.vendorGlow.shown"))
lua.execute("MerchantFrame_Update()")
check("and does not come back", not lua.eval("Lv.vendorGlow.shown"))
lua.execute("Lv.ShowAtVendor(3)")
game.fire("MERCHANT_CLOSED")
check("closing the vendor puts it out", not lua.eval("Lv.vendorGlow.shown"))
lua.execute("MerchantFrame.page = 1")

# ---- Layout ----
reset(FREE=1)
open_box(200, 500)
check("layout: nothing overlaps or leaves the box", not layout_mock.problems(game, "Lv.buyBox"), "; ".join(layout_mock.problems(game, "Lv.buyBox")))

check("no Lua errors", not game.errors(), game.errors()[:400])
print("all passed" if not fails else f"FAILED: {len(fails)}")
sys.exit(1 if fails else 0)
