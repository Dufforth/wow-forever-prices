"""The Mining tab and mining log outside the game: the user opens the tab, sees spots worth the most at today's
prices for their skill, clicks one and follows the arrow, mines, and later reads their own numbers for that spot.

    python tests/addon/mining_sim.py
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
lua.execute(r"""
local realCreate = CreateFrame
local function widget(kind, name)
  local f = realCreate(kind, name)
  f.CreateFontString = function()
    local t = realCreate("FontString")
    t.SetText = function(self, v) self.text = v end
    t.GetText = function(self) return rawget(self, "text") end
    t.GetUnboundedStringWidth = function(self)
      -- Like the game's own surprise (user screenshot, 2026-11-30): icons in a text add nothing to its width.
      local s = tostring(rawget(self, "text") or ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      return #s * 5.6
    end
    t.SetWidth = function(self, w) self.width = w end
    t.SetPoint = function(self, _, _, _, x) self.x = x end
    t.SetJustifyH = function(self, j) self.justify = j end
    return t
  end
  f.CreateTexture = function() local x = realCreate("Texture"); x.SetTexture = function(self, v) self.texture = v end; x.SetShown = function(self, v) self.shown = v end; return x end
  f.SetText = function(self, v) self.text = v end
  f.SetShown = function(self, v) self.shown = v end
  f.Show = function(self) self.shown = true end
  f.Hide = function(self) self.shown = false end
  return f
end
CreateFrame = widget
-- A world where 1 map unit is 1000 yards, on one continent; world north/west grow up and left.
PLAYER = { map = 1417, x = 0.50, y = 0.50 }
C_Map = {
  GetBestMapForUnit = function() return PLAYER.map end,
  GetPlayerMapPosition = function() return { x = PLAYER.x, y = PLAYER.y } end,
  GetWorldPosFromMapPos = function(map, v) return map == 1417 and 0 or 1, { x = -v.y * 1000, y = -v.x * 1000 } end,
}
CreateVector2D = function(x, y) return { x = x, y = y } end
GetPlayerFacing = function() return 0 end
time = function() return NOW end
MARKET = "forever.pvp.horde.us"
SKILL = 200
LOOT = {}
GetNumLootItems = function() return #LOOT end
GetLootSourceInfo = function(slot) return LOOT[slot].guid, 1 end
GetLootSlotLink = function(slot) return "|Hitem:" .. LOOT[slot].item .. ":0|h[x]|h" end
GetLootSlotInfo = function(slot) return 1, "x", LOOT[slot].count end
UNITS = {}
UnitExists = function(u) return UNITS[u] ~= nil end
UnitGUID = function(u) return UNITS[u] and UNITS[u].guid end
UnitName = function(u) return UNITS[u] and UNITS[u].name end
UnitLevel = function(u) if u == "player" then return 34 end return UNITS[u] and UNITS[u].level end
UnitCanAttack = function(_, u) return UNITS[u] and UNITS[u].attack or false end
UnitReaction = function(u) return UNITS[u] and UNITS[u].reaction end
UnitClassification = function(u) return UNITS[u] and UNITS[u].class or "normal" end
UnitIsDead = function() return false end
UnitLevelPlayer = 34
OPENED = nil
local function place(f)
  f.SetPoint = function(self, ...) self.point = { ... } end
  return f
end
WorldMapFrame = { map = 1417, GetMapID = function(self) return self.map end,
  GetCanvas = function() return { GetWidth = function() return 1000 end, GetHeight = function() return 1000 end } end }
OpenWorldMap = function(map) OPENED = map; WorldMapFrame.map = map end
local make = CreateFrame
CreateFrame = function(kind, name, ...) local f = make(kind, name, ...); if name == "DufforthTweaksHelperMiningPin" then place(f) end; return f end
C_Item = { GetItemIconByID = function(id) return 9000000 + id end, GetItemInfo = function(id) return "x", nil, 1, 1, 1, "", "", 1, "", 1, id == 2835 and 2 or 5 end }
TIP = {}
GameTooltip = { SetOwner = function() TIP = {} end, SetText = function(_, t) TIP[#TIP+1] = t end,
  AddLine = function(_, t) TIP[#TIP+1] = t end, AddDoubleLine = function(_, a, b) TIP[#TIP+1] = a .. ": " .. b end,
  Show = function() end, Hide = function() end }
DufforthTweaksHelperDB = {}
DufforthTweaksHelperPrices = { ["forever.pvp.horde.us"] = { [2772] = 1000, [2775] = 100 } }
DufforthTweaksHelper = { MarketName = function() return MARKET end,
  Professions = function() return SKILL and { Mining = SKILL } or {} end }
DufforthTweaksHelperGuide = { Bearing = function(pn, pw, tn, tw, facing)
  local dn, dw = tn - pn, tw - pw
  return math.atan2(dw, dn) - facing, math.sqrt(dn * dn + dw * dw) end }
DufforthTweaksHelperMiningData = {
  objects = { [1735] = "Iron", [2040] = "Mithril" },
  ores = {
    { name = "Iron", skill = 125, icon = 2772, loot = { { 2772, 1.0 } } },
    { name = "Mithril", skill = 175, icon = 3858, loot = { { 3858, 1.0 } } },
  },
  spots = {
    { zone = "Mount Hyjal", map = 1500, x = 5.0, y = 5.0, low = 57, high = 60, points = 3, ores = { Iron = { 3, 3 } } },
    { zone = "Arathi Highlands", low = 30, high = 40, map = 1417, x = 80.0, y = 30.0, points = 8, ores = { Iron = { 8, 8 } } },
    { zone = "Arathi Highlands", map = 1417, x = 20.0, y = 70.0, low = 30, high = 40, points = 12, ores = { Mithril = { 12, 12 } } },
    { zone = "Redridge Mountains", low = 19, high = 27, side = "A", map = 1433, x = 25.0, y = 12.0, points = 3, ores = { Iron = { 3, 3 } } },
  },
}
""")
for f in ("MiningLog.lua", "Mining.lua"):
    lua.execute(source(f))
g = lua.globals()
M, Log = g.DufforthTweaksHelperMining, g.DufforthTweaksHelperMiningLog
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


rows = lambda: list(M.Rows().values())
at = lambda: [(x.spot.x, x.ready, x.value) for x in rows()]
# Level 34, Mining 200. Arathi (30-40) and Redridge (19-27) are fine; Mount Hyjal (57-60) is not.
# Prices: iron 10s after the 5% cut = 950c; mithril has no auction price, so the vendor's 5c.
check("spots you can use come first, lowest zone level first", [x[:2] for x in at()] == [(25, True), (80, True), (20, True), (5, False)], at())
check("a zone far above you is marked not ready, and why", rows()[3].tooHigh and rows()[3].zone == "Mount Hyjal")
check("value from today's prices", rows()[1].value == 8 * 950 and rows()[2].value == 12 * 5, at())
g.DufforthTweaksHelperPrices[g.MARKET][3858] = 2000
check("a new price changes the value and the order within a level", rows()[1].value == 12 * 1900 and rows()[1].spot.x == 20)
g.SKILL = 150
check("too little skill: not ready, still listed", [x[:2] for x in at()] == [(25, True), (80, True), (20, False), (5, False)] and rows()[2].noSkill, at())
g.SKILL = None
check("no Mining skill read: skill doesn't hold a spot back", [x[1] for x in at()] == [True, True, True, False], at())
g.SKILL = 200

g.UnitFactionGroup = lua.eval('function() return "Horde" end')
check("a Horde character sees no Alliance zones by default", M.Side() == "H" and [x.spot.x for x in rows() if x.zone == "Redridge Mountains"] == [], at())
M.SetSide("A")
check("Alliance view lists them", any(x.zone == "Redridge Mountains" for x in rows()))
M.SetSide("all")
check("All lists everything, and the pick is remembered", len(rows()) == 4 and g.DufforthTweaksHelperDB.mining.side == "all", at())

parent = lua.eval("CreateFrame('Frame')")
M.BuildPanel(parent, 420)
panel = parent


def lines():
    return [line for line in panel.lines.values() if line.shown]


names = [l.name.text for l in lines()]
sides = list(panel.sides.values())
sides[0].scripts["OnClick"](sides[0])
check("the Horde button hides the Alliance rows at once", not any("Redridge" in l.name.text for l in lines()) and sides[0].on and not sides[2].on)
sides[2].scripts["OnClick"](sides[2])
check("two groups with headings", "You can go now (3)" in names[0] and "Not yet" in names[4], names)
row = lines()[2]  # Arathi 20, 70: mithril, now above the iron spot
check("a row shows place, zone levels, ore icon, value", "Arathi Highlands 20, 70" in row.name.text and "30-40" in row.level.text
      and "|T9003858:14" in row.ores.text and row.value.text, (row.name.text, row.level.text, row.ores.text))
check("ready and not ready have their own picture", "ReadyCheck-Ready" in row.status.texture and "NotReady" in lines()[5].status.texture)
check("the too-high level is red, an Alliance zone has its crest", "ff4040" in lines()[5].level.text and "UI-PVP-Alliance" in lines()[1].name.text,
      (lines()[5].level.text, lines()[1].name.text))
# The user's screenshot: columns over each other, headings elsewhere, a wide gap after the place.
spots = [l for l in lines() if l.name.text and "You can go" not in l.name.text and "Not yet" not in l.name.text]
order = ("name", "level", "ores", "value", "yours")
check("every row's columns start at the same place", all(len({getattr(l, k).x for l in spots}) == 1 for k in order))
first_row = spots[0]
check("no column overlaps the next", all(getattr(first_row, a).x + getattr(first_row, a).width <= getattr(first_row, b).x
      for a, b in zip(order, order[1:])), [(getattr(first_row, k).x, getattr(first_row, k).width) for k in order])
most = max(l.ores.text.count("|T") for l in spots)
check("the ore column holds every icon", first_row.ores.width >= most * 14, (first_row.ores.width, most))
longest = max(len(l.name.text.split("|t")[-1]) for l in spots) * 5.6
check("no wide gap after the place", first_row.level.x - (first_row.name.x + longest) <= 20, (first_row.level.x, longest))
check("everything fits the window", first_row.yours.x + first_row.yours.width <= 420 - 16, first_row.yours.x + first_row.yours.width)

lines()[5].scripts["OnEnter"](lines()[5])
tip = " | ".join(str(t) for t in g.TIP.values())
check("its hover says why you can't go", "level 57-60, you are 34" in tip, tip)
row.scripts["OnEnter"](row)
tip = " | ".join(str(t) for t in g.TIP.values())
check("the hover says the ores, the skill and what clicking does", "Mithril" in tip and "175" in tip and "map" in tip.lower(), tip)
first = row

# Click: an arrow points at the spot; click again: it goes away.
first.scripts["OnClick"](first)
pin = g.DufforthTweaksHelperMiningPin
check("clicking opens the map on that zone with a mark at the spot", g.OPENED == 1417 and pin.shown
      and round(pin.point[4]) == 200 and round(pin.point[5]) == -700, (g.OPENED, pin.point and list(pin.point.values())))
g.WorldMapFrame.map = 1433
M.DrawMark()
check("another zone's map has no mark", not pin.shown)
g.WorldMapFrame.map = 1417
arrow = g.DufforthTweaksHelperMiningArrow
M.UpdateArrow()
check("clicking a spot shows an arrow with the distance", arrow.shown and "361 yd" in arrow.dist.text, arrow.dist.text)
g.PLAYER.map = 1433
M.UpdateArrow()
check("on another continent it says where to go", "Arathi Highlands" in arrow.dist.text, arrow.dist.text)
g.PLAYER.map = 1417
first.scripts["OnClick"](first)
check("clicking again turns the arrow and the mark off", not arrow.shown and not pin.shown)

# Standing at the spot: time counts, a mined node is logged once, hostile mobs are noted.
g.PLAYER.x, g.PLAYER.y = 0.20, 0.70
for _ in range(130):
    g.NOW = g.NOW + 5
    Log.Tick()
lua.execute('LOOT = { { guid = "GameObject-0-1-1-1-2040-00001", item = 3858, count = 2 }, { guid = "GameObject-0-1-1-1-2040-00001", item = 2835, count = 1 } }')
Log.Loot()
Log.Loot()  # the window opened again on the same node
lua.execute('LOOT = { { guid = "Creature-0-1-1-1-555-00002", item = 2772, count = 1 } }')
Log.Loot()  # a corpse is not a node
lua.execute('UNITS.target = { guid = "Creature-0-1-1-1-2552-0000A", name = "Witherbark Troll", level = 38, attack = true, reaction = 2 }')
Log.Unit("target")
lua.execute('UNITS.target = { guid = "Creature-0-1-1-1-9999-0000B", name = "Yellow Beast", level = 36, attack = true, reaction = 4 }')
Log.Unit("target")
# The log's timer and events run only while Mining is in the window (it was taken out of it on 2026-12-06).
lua.execute("""
TICKERS = {}
C_Timer.NewTicker = function(s, f) local t = { fn = f, cancelled = false }; function t:Cancel() self.cancelled = true end; TICKERS[#TICKERS+1] = t; return t end
DufforthTweaksHelperMenuKit = { TABS = { "Disenchant", "Fishing" } }
local f = DufforthTweaksHelperMiningLog.events; f.registered = {}
f.RegisterEvent = function(self, e) self.registered[e] = true end
f.scripts.OnEvent(f, "PLAYER_LOGIN")
""")
check("mining: not in the window, so no timer starts and no unit or loot events are registered",
      lua.eval("#TICKERS") == 0 and lua.eval("next(DufforthTweaksHelperMiningLog.events.registered)") is None, lua.eval("#TICKERS"))
lua.execute("""
DufforthTweaksHelperMenuKit.TABS[#DufforthTweaksHelperMenuKit.TABS + 1] = "Mining"
local f = DufforthTweaksHelperMiningLog.events
f.scripts.OnEvent(f, "PLAYER_LOGIN"); f.scripts.OnEvent(f, "PLAYER_LOGIN")
""")
check("mining: in the window, one timer and the events start (a second login event changes nothing)",
      lua.eval("#TICKERS") == 1 and lua.eval("DufforthTweaksHelperMiningLog.events.registered.LOOT_OPENED") is True, lua.eval("#TICKERS"))
lua.execute("DufforthTweaksHelperMenuKit = nil")

# A mob whose name or level the game hides (secret): no error, nothing hidden is saved.
lua.execute("""
local function boom() error('attempt to perform arithmetic on a secret value') end
SECRETV = setmetatable({}, { __add = boom, __lt = boom, __le = boom, __concat = boom })
issecretvalue = function(v) return rawequal(v, SECRETV) end
UNITS.target = { guid = "Creature-0-1-1-1-7777-0000C", name = SECRETV, level = SECRETV, attack = true, reaction = 2 }
""")
check("mining: a hostile with a hidden name or level raises no error",
      lua.eval("function() return (pcall(DufforthTweaksHelperMiningLog.Unit, 'target')) end")() is True)
check("mining: nothing hidden is saved for it",
      lua.eval("(function() for _, r in pairs(DufforthTweaksHelperDB.mining.spots) do if r.mobs[7777] then return true end end return false end)()") is False)
mines = list(g.DufforthTweaksHelperDB.mining.mines.values())
check("one mined node, once, with what it gave and where", len(mines) == 1 and mines[0].ore == "Mithril"
      and mines[0]["items"][3858] == 2 and mines[0].map == 1417 and mines[0].x == 20, len(mines))
best = [x for x in rows() if x.spot.x == 20][0]
s = Log.Stats(best.spot)
check("your numbers for the spot: minutes, nodes, mobs", 9 <= s.minutes <= 11 and s.nodes == 1 and s.mobs == 1 and s.low == 38, (s.minutes, s.nodes, s.mobs))
check("gold per hour from what you looted, at today's prices", abs(best.perHour - (2 * 1900 + 2) * 3600 / s.seconds) < 2, best.perHour)
M.Refresh()
check("the row shows your result", any("/h" in l.yours.text for l in lines()), [l.yours.text for l in lines()])

g.PLAYER.x, g.PLAYER.y = 0.55, 0.55
before = Log.Stats(best.spot).seconds
g.NOW = g.NOW + 5
Log.Tick()
check("away from every spot nothing is counted", Log.Stats(best.spot).seconds == before)

g.DufforthTweaksHelperMiningData = None
check("without spot data the tab says why instead of failing", len(rows()) == 0)
M.Refresh()
check("empty reason shown", panel.empty.text == "No spot data on this PC.", panel.empty.text)
g.DufforthTweaksHelperMiningData = None
lua.execute(open(os.path.join(HERE, "..", "..", "addon", "MiningData.stub.lua"), encoding="utf-8").read())
M.Refresh()
check("the public copy's empty list: no rows, and says why", len(rows()) == 0 and g.DufforthTweaksHelperMiningData.available is False
      and panel.empty.text == "No spot data on this PC." and not lines(), panel.empty.text)

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
