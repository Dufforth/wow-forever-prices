"""Runs the Money tab outside the game with the real MoneyData.lua: your market's ideas, the four views, row texts,
Search only at the auction house, and a market with no data.

    python tests/addon/money_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute("""
local realCreate = CreateFrame
CreateFrame = function(...)
  local f = realCreate(...)
  f.CreateFontString = function()
    local t = realCreate("FontString")
    t.SetText = function(self, v) self.text = v end
    t.SetWidth = function(self, w) self.w = w end
    t.SetPoint = function(self, p, a) if p == "LEFT" and type(a) == "number" then self.x = a end end
    t.GetUnboundedStringWidth = function(self)
      local s, icons = tostring(self.text or ""):gsub("|T.-|t", "")
      s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      return #s * 5.6 + icons * 14
    end
    return t
  end
  f.CreateTexture = function() local t = realCreate("Texture"); t.SetTexture = function(self, v) self.texture = v end; return t end
  f.SetText = function(self, v) self.text = v end
  f.SetShown = function(self, v) self.shown = v end
  return f
end
MARKET = "forever.pvp.horde.us"
DufforthTweaksHelper = { MarketName = function() return MARKET end }
time = function() return DufforthTweaksHelperMoneyData and DufforthTweaksHelperMoneyData.at + 3 * 3600 or 0 end
SEARCHED = nil
TIP = {}
GameTooltip = { SetOwner = function() TIP = {} end, SetText = function(_, t) TIP[#TIP+1] = t end,
  AddLine = function(_, t) TIP[#TIP+1] = t end, SetHyperlink = function(_, l) TIP[#TIP+1] = l end,
  AddDoubleLine = function(_, a, b) TIP[#TIP+1] = a .. ": " .. b end,
  Show = function() end, Hide = function() end }
C_Item = { GetItemIconByID = function(id) if id ~= 7 then return 1000 + id end end,
  GetItemQualityByID = function(id) if id ~= 7 then return 2 end end,
  GetItemInfoInstant = function(id) return id, "", "", "", 1000 + id, id % 2 == 0 and 9 or 4 end }
ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" } }
DufforthTweaksHelperLeveling = { where = { auction = false }, SearchAuctionHouse = function(id) SEARCHED = id; return true end }
""")
lua.execute(source("MoneyData.lua"))
lua.execute(source("Money.lua"))
g = lua.globals()
M = g.DufforthTweaksHelperMoney
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


name, market = M.Market()
check("your market has ideas", market is not None and name == "forever.pvp.horde.us")
check("money text", M.Gold(1234567) == "123.5g" and M.Gold(250) == "2s" and M.Gold(40) == "40c")
check("prices' age", M.Age(1000, 1000 + 3 * 3600) == "3 hours ago" and M.Age(1000, 1000 + 50 * 3600) == "2 days ago")
for view in ("cheap", "crafts", "flips", "farm"):
    rows = list(M.Rows(view, market).values())
    n = len(list(M.COLUMNS[view].values()))
    check(f"{view}: rows with a name and a value in every column", all(r.name and len(list(r.cells.values())) == n for r in rows), view)
cheap = list(M.Rows("cheap", market).values())
check("underpriced rows: something to buy, with profit", len(cheap) > 0 and cheap[0].id and cheap[0].value.startswith("+"))
short = [M.Short(c) for c in (4890000, 12345678, 39000, 170000, 9999, 4500, 40)]
check("short money, copper only under 1g", short == ["489g", "1.2k g", "3.9g", "17g", "99s 99c", "45s", "40c"], short)
farm = list(M.Rows("farm", market).values())
check("farming rows: per hour, nothing to search, the best drop's icon", len(farm) > 0 and farm[0].each > 0 and farm[0].id is None and farm[0].iconId)

parent = lua.eval("CreateFrame('Frame')")
M.BuildPanel(parent, 420)
texts = [f.text for f in g.FRAMES.values() if isinstance(getattr(f, "text", None), str)]
check("the tab shows its title and the prices' age on one small line", "Money ideas" in texts
      and "Prices from 3 hours ago" in texts, texts[:6])
parent.info.scripts["OnEnter"](parent.info)
check("its hover names your market and says to check the AH", any("forever.pvp.horde.us" in str(t) for t in g.TIP.values())
      and any("check" in str(t).lower() for t in g.TIP.values()), list(g.TIP.values()))
rawget = lua.eval("rawget")
LINES = list(parent.lines.values())
shown = [f for f in LINES if rawget(f, "row") is not None and rawget(f, "shown")]
check("rows are filled", len(shown) > 0)
check("away from the AH: no Search buttons", not any(rawget(f.search, "shown") for f in shown))
lua.execute("DufforthTweaksHelperLeveling.where.auction = true")
M.ShowView("crafts")
shown = [f for f in LINES if rawget(f, "row") is not None and rawget(f, "shown")]
check("at the AH: Search on item rows", any(rawget(f.search, "shown") for f in shown))
check("the view is remembered", g.DufforthTweaksHelperDB.money.view == "crafts")
first = shown[0]
first.search.scripts["OnClick"]()
check("Search opens the item at the AH", g.SEARCHED == first.row.id, (g.SEARCHED, first.row.id))
lua.execute('MARKET = "forever.nowhere.horde.us"')
M.Refresh()
texts = [f.text for f in g.FRAMES.values() if isinstance(getattr(f, "text", None), str)]
check("a market with no data says so", any("No money ideas" in t for t in texts))
lua.execute('MARKET = "forever.pvp.horde.us"; local m = DufforthTweaksHelperMoneyData.markets[MARKET]; m.keep = m.flips; m.flips = {}')
M.ShowView("flips")
check("an empty list says why", rawget(parent.empty, "shown") and "vendor pays" in parent.empty.text, parent.empty.text)
lua.execute('local m = DufforthTweaksHelperMoneyData.markets["forever.pvp.horde.us"]; m.flips = m.keep')

# ---- Vendor flips explain themselves (user, 2026-11-27: "i dont understand this") ----
check("exact coins when silver hides the margin", M.Coins(483) == "4s 83c" and M.Coins(500) == "5s"
      and M.Coins(12345) == "1g 23s 45c" and M.Coins(40) == "40c" and M.Coins(20000) == "2g", (M.Coins(483), M.Coins(12345)))
fake = lua.eval('{ flips = { { 7, "Rough Bronze Leggings", 483, 590, 500 } } }')
flip = list(M.Rows("flips", fake).values())[0]
cells = [c.text for c in flip.cells.values()]
check("flip row: buy, vendor, profit and listed columns", cells == ["4s 83c", "5s 90c", "+1s 7c", "500"], cells)
check("flip row: the profit is PER ITEM", flip.value == "+1s 7c", flip.value)
tip = " ".join(list(flip.tip.values()))
check("flip hover: total if you buy all, and what to do", "5g 35s" in tip and "500" in tip
      and "sell them to any vendor" in tip, tip)
real = list(M.Rows("flips", market).values())
check("real flips: every one makes at least 1s per item", all(r.each >= 100 for r in real), [(r.name, r.each) for r in real][:3])
for key in ("cheap", "crafts", "flips", "farm"):
    M.ShowView(key)
    legend = panel_legend = rawget(parent.legend, "text") or ""
    check(f"{key}: a note that fits one line even in the narrowest window", 20 < len(legend) and len(legend) * 5.6 <= 404 - 16, legend)
    on = [b.key for b in parent.views.values() if rawget(b, "on")]
    check(f"{key}: only the selected view button is marked", on == [key] and all(
        bool(rawget(b.mark, "shown")) == (b.key == key) for b in parent.views.values()), on)
M.ShowView("flips")
lua.execute('MARKET = "forever.pvp.horde.us"'); M.Refresh()
row = [f for f in LINES if rawget(f, "row") is not None and rawget(f, "shown")]
if row:
    row[0].scripts["OnEnter"](row[0])
    hover = " ".join(str(t) for t in g.TIP.values())
    check("row hover explains it with an action", "vendor" in hover and "Buy" in hover, hover)
M.ShowView("farm")
row = [f for f in LINES if rawget(f, "row") is not None and rawget(f, "shown")]
row[0].scripts["OnEnter"](row[0])
hover = " ".join(str(t) for t in g.TIP.values())
check("farm hover explains it with an action", "Kill" in hover, hover)

# ---- One aligned row per item, with an icon (user, 2026-11-29: "overwhelming ... not organized and doest not have icons") ----
lua.execute('MARKET = "forever.normal.horde.us"; DufforthTweaksHelperLeveling.where.auction = true')
# Your market has no vendor flips today: use another market's, or made-up ones.
lua.execute("""local flips = {}
for i = 1, 12 do flips[i] = { 100 + i, "Rough Bronze Leggings of the Falcon", 1483000 + i, 1500000 + 2 * i, 500 } end
DufforthTweaksHelperMoneyData.markets["forever.normal.horde.us"].flips = flips""")
for width in (404, 504, 884):
    parent = lua.eval("CreateFrame('Frame')")
    M.BuildPanel(parent, width)
    for key in ("cheap", "crafts", "flips", "farm"):
        M.ShowView(key)
        lines = [l for l in parent.lines.values() if rawget(l, "shown")]
        expect = min(12, len(list(M.Rows(key, M.Market()[1]).values())))
        cuts, overlap, noicon, chars = [], [], 0, 0
        columns = len(list(M.COLUMNS[key].values()))
        heads = list(parent.heads.values())[:columns + 1]
        for h in heads:
            if h.label.GetUnboundedStringWidth(h.label) > h.label.w + 0.5:
                cuts.append(h.label.text)
        for l in lines:
            noicon += 0 if rawget(l.icon, "texture") else 1
            end = 22
            for fs in [l.name] + [l.cells[i] for i in range(1, columns + 1)]:
                chars += len(fs.text or "")
                if fs.x < end:
                    overlap.append((fs.text, fs.x, end))
                end = fs.x + fs.w
                if fs.GetUnboundedStringWidth(fs) > fs.w + 0.5:
                    cuts.append(fs.text)
            if end > width - 8 - (22 if rawget(l.search, "shown") else 0):
                overlap.append(("past the edge", end))
        check(f"{width} {key}: {expect} rows, each with an icon", len(lines) == expect and noicon == 0, (len(lines), noicon))
        check(f"{width} {key}: no overlap", not overlap, overlap[:3])
        if width >= 504:
            check(f"{width} {key}: nothing cut", not cuts, cuts[:4])
        else:
            check(f"{width} {key}: no number or title is cut",
                  all(c not in [h.label.text for h in heads[1:]] and not str(c)[:1].isdigit() and not str(c).startswith(("+", "|T")) for c in cuts), cuts[:4])
        print("EDD", width, key, "rows", len(lines), "lines/item 1 chars", chars, "cut", len(cuts))

widths = []
for width in (504, 884):
    parent = lua.eval("CreateFrame('Frame')")
    M.BuildPanel(parent, width)
    M.ShowView("cheap")
    widths.append((parent.lines[1].name.w, parent.lines[1].cells[1].w))
check("wider window: the extra room goes to the name", widths[1][0] - widths[0][0] == 380 and widths[1][1] == widths[0][1], widths)


def col(i):
    return [r.cells[i].sort for r in (rawget(l, "row") for l in parent.lines.values()) if r is not None]


profit = col(3)
check("sorted by profit first", profit == sorted(profit, reverse=True), profit)
parent.heads[2].scripts["OnClick"](parent.heads[2])  # heads[1] is the item column
check("click a title: sorted by it", col(1) == sorted(col(1), reverse=True), col(1))
parent.heads[2].scripts["OnClick"](parent.heads[2])
check("click again: the other way", col(1) == sorted(col(1)), col(1))
parent.heads[1].scripts["OnClick"](parent.heads[1])
kinds = [rawget(l, "row").kind for l in parent.lines.values() if rawget(l, "row") is not None]
check("click Item: recipes, then gear, then the rest", kinds == sorted(kinds), kinds)
for h in list(parent.heads.values())[:4]:
    g.TIP = lua.table()
    h.scripts["OnEnter"](h)
    check(f"column title {h.label.text} has a hover", len(list(g.TIP.values())) > 0)
parent.lines[1].scripts["OnEnter"](parent.lines[1])
hover = [str(t) for t in g.TIP.values()]
check("row hover: the item's own tooltip first, then exact labelled prices", hover[0] == "item:%d" % parent.lines[1].row.iconId and any(t.startswith("Buy at: ") for t in hover)
      and any(t.startswith("Sold in 7 days: ") for t in hover), hover)
check("an item the game hasn't loaded gets a question mark", M.Icon(7).endswith("INV_Misc_QuestionMark"), M.Icon(7))

print(f"{len(fails)} failed" if fails else "all passed")
sys.exit(1 if fails else 0)
