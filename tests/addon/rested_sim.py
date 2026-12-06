"""Runs Rested.lua outside the game: how far your rested XP reaches past the current level, the kills it covers,
the time until it is full (this character and your alts) and the progress bar text.

    python tests/addon/rested_sim.py
"""
import os
import re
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
# The game's string.format errors on %d with a fraction; plain Lua 5.1 truncates. Be as strict as the game.
lua.execute("""
local real = string.format
string.format = function(fmt, ...)
  local args, i = {...}, 0
  for spec in string.gmatch(fmt, "%%[%-%d%.]*([%a%%])") do
    if spec ~= "%" then
      i = i + 1
      if spec == "d" and type(args[i]) == "number" and args[i] ~= math.floor(args[i]) then
        error("bad argument #" .. i .. " to 'format' (number has no integer representation)")
      end
    end
  end
  return real(fmt, ...)
end
LEVEL, XP, XPMAX, RESTED, RESTING, NOW = 22, 24570, 27300, 27300, true, 1000000
UnitLevel = function() return LEVEL end
UnitXP = function() return XP end
UnitXPMax = function() return XPMAX end
GetXPExhaustion = function() return RESTED end
IsResting = function() return RESTING end
UnitName = function() return "Testchar", "Lastname" end -- Forever: first and last name
UnitGUID = function() return "Player-1-0001" end
GetRealmName = function() return "Realm" end
UnitClass = function() return "Warrior", "WARRIOR" end
time = function() return NOW end
""")
lua.execute(source("Rested.lua"))
g = lua.globals()
R = g.DufforthTweaksHelperRested
fails = []


def plain(t):
    return re.sub(r"[|]c[0-9a-fA-F]{8}|[|]r", "", t)


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail and not ok else ""))
    if not ok:
        fails.append(name)


T = R.XP_TABLE
check("XP table: level 1 needs 400, level 22 needs 27300, 59 levels", T[1] == 400 and T[22] == 27300 and len(T) == 59)

r = R.Reach(22, 24570, 27300, 27300)
check("90% into 22 with a full level of rested: runs past the level to 23 + 83%",
      r.level == 23 and int(r.pct * 100) == 83 and not r.capped, (r.level, r.pct))
check("rested share of the current level: 100%", int(r.share * 100 + 0.5) == 100, r.share)
r = R.Reach(10, 0, 7600, 11400)
check("1.5 levels of rested from 0: level 11 + 43%", r.level == 11 and int(r.pct * 100) == 43, (r.level, r.pct))
r = R.Reach(10, 0, 7600, 1000)
check("rested inside the level: stays at 10 + 13%", r.level == 10 and int(r.pct * 100) == 13, (r.level, r.pct))
r = R.Reach(10, 7600 - 400, 7600, 400 + 8800)
check("exactly to the next level's end: level 12 + 0%", r.level == 12 and r.pct == 0, (r.level, r.pct))
r = R.Reach(59, 160000, 165200, 50000)
check("near 60: stops at level 60", r.level == 60 and r.capped, (r.level, r.capped))

check("kill XP of your level (Classic): level 22 = 155", R.KillXP(22) == 155)
check("rested doubles kill XP: 27300 rested at 22 covers 177 kills", R.Kills(27300, 155) == 177, R.Kills(27300, 155))
check("no rested: 0 kills", R.Kills(0, 155) == 0)

check("cap = 1.5 levels of the current level", R.Cap(7600) == 11400)
s = R.SecondsToCap(0, 7600, True)
check("from empty, resting: 10 days to full", s == 10 * 86400, s)
s = R.SecondsToCap(0, 7600, False)
check("not resting: 4 times slower (40 days)", s == 40 * 86400, s)
check("already full: 0 seconds", R.SecondsToCap(11400, 7600, True) == 0)

snap = lua.table_from({"level": 10, "max": 7600, "rested": 0, "resting": True, "at": 0, "name": "Alt"})
check("an alt resting 5 days: half of the cap (5700)", int(R.Estimate(snap, 5 * 86400)) == 5700, R.Estimate(snap, 5 * 86400))
check("an alt resting 20 days: capped at 11400", R.Estimate(snap, 20 * 86400) == 11400)

check("duration text: days and hours", R.Duration(3 * 86400 + 4 * 3600 + 59) == "3d 4h", R.Duration(3 * 86400 + 4 * 3600))
check("duration text: hours and minutes", R.Duration(5 * 3600 + 20 * 60) == "5h 20m", R.Duration(5 * 3600 + 20 * 60))

check("short bar text: 'Rested to 23 + 83%'", R.ShortText() == "Rested to 23 + 83%", R.ShortText())
lua.execute("RESTED = 0")
check("no rested XP: no bar text", R.ShortText() == "")
lua.execute("RESTED = nil")
check("GetXPExhaustion gives nil: no bar text, no error", R.ShortText() == "")
lua.execute("RESTED = 27300; LEVEL = 60")
check("level 60: no bar text", R.ShortText() == "")
lua.execute("LEVEL = 22")

# Alts: each character's state is saved; others' rested is estimated from the time since.
# Old saves keyed by first name only: two characters with the same first name overwrote each other.
lua.execute('DufforthTweaksHelperDB = { rested = { chars = { ["Testchar-Realm"] = { name = "Testchar", level = 29, max = 44300 } } } }')
R.OnEvent(None, "PLAYER_LOGIN")
store = g.DufforthTweaksHelperDB.rested
R.OnEvent(None, "PLAYER_LOGIN")
me = store.chars["Player-1-0001"]
check("login saves this character by its unique id", me is not None and me.level == 22 and me.rested == 27300 and me.resting, me)
check("the saved name has the last name: 'Testchar Lastname'", me.name == "Testchar Lastname", me.name)
check("the class is saved (UnitClass's second value)", me["class"] == "WARRIOR", me["class"])
check("the old first-name entry is removed", store.chars["Testchar-Realm"] is None)
lua.execute("""
DufforthTweaksHelperDB.rested.chars["Alt-Realm"] = {name = "Alt", level = 10, max = 7600, rested = 0, resting = true, at = NOW - 5 * 86400, class = "MAGE"}
DufforthTweaksHelperDB.rested.chars["Outside-Realm"] = {name = "Outside", level = 30, max = 50800, rested = 76200, resting = false, at = NOW - 3600, class = "ROGUE"}
DufforthTweaksHelperDB.rested.chars["Max-Realm"] = {name = "Max", level = 60, max = 0, rested = 0, resting = true, at = NOW, class = "PRIEST"}
""")
alts = list(R.Alts(store, "Player-1-0001", g.NOW).values())
names = [a.name for a in alts]
check("alts: not me, not level 60, full ones first then soonest", names == ["Outside", "Alt"], names)
check("Alt resting 5 days: 75% of its level rested, full in 5 days", int(alts[1].pct * 100) == 75 and alts[1].left == 5 * 86400,
      (alts[1].pct, alts[1].left))
text = R.HoverText()
for part in ("Rested XP: 27300", "100% of this level", "Reaches level 23 + 83%", "177 kills", "Full in ", "Alts", "Outside (30): full",
             "Alt (10): 75%"):
    check("hover says " + part, part in text, text)
check("hover marks the numbers as estimates", "estimate" in text.lower(), text)
lua.execute("RESTING = false")
check("not resting: hover says it fills 4x slower", "4x slower" in R.HoverText(), R.HoverText())
lua.execute("RESTING = true; XP = 0; RESTED = 40950")
check("full rested: hover says it is full", "full: rest no longer adds" in R.HoverText(), R.HoverText())
R.OnEvent(None, "PLAYER_LOGOUT")
check("logout saves the latest numbers", store.chars["Player-1-0001"].rested == 40950)

rows = list(R.Rows(store, "Player-1-0001", g.NOW).values())
check("window rows: you first, then alts", [r.name for r in rows] == ["Testchar Lastname", "Outside", "Alt"], [r.name for r in rows])
check("window rows: your row is marked", rows[0].me is True and not rows[1].me)
check("window row text: 'Alt (10): 75% rested, full in 5d 0h'", R.RowText(rows[2]) == "Alt (10): 75% rested, full in 5d 0h", R.RowText(rows[2]))
check("window row text: full alt", R.RowText(rows[1]) == "Outside (30): 150% rested, full", R.RowText(rows[1]))
# Alts tab (user: "i want to see all my alts reste experience amount in a tab"): one row per character with
# name and level, rested XP now, the level it reaches, resting or not, and time to full.
check("save keeps the XP into the level, so an alt's reach can be worked out", store.chars["Player-1-0001"].cur == 0,
      store.chars["Player-1-0001"].cur)
lua.execute("""
DufforthTweaksHelperDB.rested.chars["Alt-Realm"].cur = 3800
""")
table = list(R.TableRows(store, "Player-1-0001", g.NOW).values())
check("alts table: soonest full on top, you among them (no level 60)", [r.name for r in table] == ["Outside", "Testchar Lastname", "Alt"],
      [r.name for r in table])
alt = table[2]
check("alts table: rested amount estimated now (5 days in an inn = 5700)", int(alt.rested) == 5700, alt.rested)
check("alts table: reach from where the alt stood (10 + 50%, +5700 rested -> 11 + 21%)",
      alt.reach.level == 11 and int(alt.reach.pct * 100) == 21, (alt.reach.level, alt.reach.pct))
cells = R.Cells(alt)
check("cells: name and level", cells.name == "Alt" and cells.level == "10", (cells.name, cells.level))
check("cells: short amount, bar half way to the cap, green", cells.rested == "5.7k" and cells.fill == 0.5
      and cells.state == "good", (cells.rested, cells.fill, cells.state))
check("cells: worth in levels (5700 of 7600 = 0.75)", cells.worth == "0.75 lvl", cells.worth)
check("cells: resting in an inn or city", plain(cells.where) == "Inn", cells.where)
check("cells: time until full", plain(cells.full) == "5d 0h", cells.full)
out = R.Cells(table[0])
check("cells: an alt out in the world says so", plain(out.where) == "Out", out.where)
check("cells: a full alt says Full", plain(out.full) == "Full" and out.state == "full" and out.full.startswith("|cffff60"), out.full)
lua.execute('DufforthTweaksHelperDB.rested.chars["Old-Realm"] = {name = "Old", level = 20, max = 23200, rested = 0, resting = true, at = NOW}')
old = [r for r in R.TableRows(store, "Player-1-0001", g.NOW).values() if r.name == "Old"][0]
check("cells: no rested is worth 0", R.Cells(old).worth == "0 lvl", R.Cells(old).worth)
check("cells: no rested shows 0", R.Cells(old).rested == "0" and R.Cells(old).state == "low", R.Cells(old).rested)
check("cells: over a level spills into the next, 1.5 at most", R.Worth(lua.table_from({"pct": 1.5})) == "1.5 lvl" and R.Worth(lua.table_from({"pct": 1})) == "1 lvl")
check("class icon: known class gets its picture square, unknown none",
      R.CLASS_COORDS.DRUID[1] == 0.75 and R.CLASS_COORDS.WARRIOR[1] == 0 and R.CLASS_COORDS.MAGE[1] == 0.25)
icon = lua.eval("(function() local t = { Hide = function(self) self.hidden = true end, Show = function(self) self.hidden = false end, SetTexture = function(self, v) self.tex = v end, SetTexCoord = function(self, a) self.a = a end } return t end)")()
R.SetClassIcon(icon, "DRUID")
check("class icon: shown with the class texture", icon.hidden is False and icon.a == 0.75 and "CLASSES" in icon.tex, (icon.hidden, icon.a))
R.SetClassIcon(icon, None)
check("class icon: hidden when the class is unknown", icon.hidden is True)
rows_c = list(R.TableRows(store, "Player-1-0001", g.NOW).values())
check("rows carry the class (alts from the save, you from the game)", {r.name: r["class"] for r in rows_c}.get("Outside") == "ROGUE"
      and [r["class"] for r in rows_c if r.me] == ["WARRIOR"], {r.name: r["class"] for r in rows_c})
check("short amounts", [R.Short(n) for n in (10, 2214, 45003, 162000)] == ["10", "2.2k", "45.0k", "162k"])
check("big numbers get thousands separators", R.Thousands(1234567) == "1,234,567" and R.Thousands(999) == "999")
check("hover text for a row has every value spelled out", "Rested XP: 5,700" in R.RowTip(alt) and "Rest lasts until level 11, 21% into it" in R.RowTip(alt),
      R.RowTip(alt))

# Mark alts about to reach the cap (user: "mark the ones that are about to reach the rested limit so i can
# notice and login and consume it"): full now = rest is being wasted; full within a day = soon.
check("alert: a full alt is marked full (rest wasted)", R.Alert(0) == "full")
check("alert: full within 24 hours is marked soon", R.Alert(23 * 3600) == "soon" and R.Alert(24 * 3600) == "soon")
check("alert: more than a day away is not marked", R.Alert(24 * 3600 + 1) is None)
check("cells: the full alt carries the full mark", out.alert == "full", out.alert)
check("cells: an alt 5 days away has no mark", cells.alert is None, cells.alert)
tip = R.RowTip(table[0])
check("hover on a full alt says to log in and use it", "log in" in tip.lower(), tip)
check("count of marked alts (not you) for the tab title", R.MarkedCount(store, "Player-1-0001", g.NOW) == 1,
      R.MarkedCount(store, "Player-1-0001", g.NOW))

# UDD (user, 2026-11-28: "same color to many text resting column cannot be displayed completly if i increase the size i
# still cannot see the others column properly"): the Alts tab with 4 characters at the narrowest, default and widest
# window. Text widths are estimated (px a letter), so "cut" means the text is wider than its column.
# Letter widths calibrated on the user's screenshot (2026-11-29: "35 + 38%" did not fit 52 px, "34d 19h" not 46).
SCALE = [1.0]
WIDE = {"%": 11.0, "+": 9.0, " ": 3.5}


def textw(t, font):
    w = sum(WIDE.get(ch, 7.5 if ch.isdigit() else 6.3) for ch in re.sub(r"[|]c[0-9a-fA-F]{8}|[|]r", "", t))
    return w * (0.87 if "Small" in font else 1.0) * SCALE[0]


lua.globals().TEXTW = textw
lua.execute("""
FS = {}
local function obj(kind, parent)
  local o = { kind = kind, parent = parent, scripts = {}, shown = true, x = 0, y = 0 }
  function o:SetPoint(p, a, b) if p == "TOPLEFT" and type(a) == "number" then self.x, self.y = a, b end end
  function o:SetWidth(w) self.w = w end
  function o:SetHeight(h) self.h = h end
  function o:SetSize(w, h) self.w, self.h = w, h end
  function o:GetHeight() return self.h end
  function o:SetScript(k, f) self.scripts[k] = f end
  function o:SetText(t) self.text = t end
  function o:GetStringWidth() return TEXTW(self.text or "", self.font or "") end
  function o:GetUnboundedStringWidth() return self:GetStringWidth() end
  function o:Show() self.shown = true end
  function o:Hide() self.shown = false end
  function o:SetShown(v) self.shown = v and true or false end
  function o:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
  function o:CreateTexture() return obj("Texture", self) end
  function o:CreateFontString(_, _, font) local f = obj("FontString", self); f.font = font; FS[#FS + 1] = f; return f end
  return setmetatable(o, { __index = function() return function() end end })
end
function PANEL(width, height)
  FS = {}
  CreateFrame = function(kind, _, parent) return obj(kind, parent) end
  local page = obj("Frame"); page.h = height
  local redraw = DufforthTweaksHelperRested.BuildPanel(page, width)
  redraw()
  local out = {}
  for _, f in ipairs(FS) do
    local x, y, p, shown = f.x, f.y, f.parent, f.shown
    while p and p ~= page do x, y, shown = x + p.x, y + p.y, shown and p.shown; p = p.parent end
    if shown and f.text and f.text ~= "" then
      out[#out + 1] = { text = f.text, x = x, y = y, w = f.w or 0, small = (f.font or ""):find("Small") and true or false }
    end
  end
  return out, page
end
XP, XPMAX, RESTED, LEVEL, RESTING, UnitName = 8352, 23200, 0, 18, true, function() return "Testchar", "Ashson" end
UnitGUID = function() return "Player-1-0001" end
local T = DufforthTweaksHelperRested.XP_TABLE
local function alt(name, level, share)
  return { name = name, level = level, cur = math.floor(T[level] * 0.38), max = T[level],
    rested = math.floor(T[level] * share), resting = true, at = NOW }
end
DufforthTweaksHelperDB = { rested = { chars = {
  ["Player-1-0001"] = alt("Testchar Ashson", 18, 0),
  ["Player-1-0002"] = alt("Testalt Alpha", 32, 0.83),
  ["Player-1-0003"] = alt("Testchar Bladeson", 34, 0.37),
  ["Player-1-0004"] = alt("Testchar Beta", 30, 0.05),
} } }
""")


def measure(window):
    items, _ = g.PANEL(window - 16, 430)
    items = [{"text": plain(i.text), "raw": i.text, "x": i.x, "y": i.y, "w": i.w, "font": "Small" if i.small else "",
              "h": 11 if i.small else 12} for i in items.values()]
    cut = [i["text"] for i in items if textw(i["text"], i["font"]) > i["w"] and not i["text"].startswith("None saved")]
    overlap = []
    for n, a in enumerate(items):
        for b in items[n + 1:]:
            if a["x"] < b["x"] + b["w"] and b["x"] < a["x"] + a["w"] and -a["y"] < -b["y"] + b["h"] and -b["y"] < -a["y"] + a["h"]:
                overlap.append((a["text"], b["text"]))
    return items, cut, overlap


for window in (420, 520, 900):
    items, cut, overlap = measure(window)
    chars = sum(len(i["text"]) for i in items)
    right = max(i["x"] + i["w"] for i in items if i["y"] < -40)
    print(f"EDD window {window}: cut {len(cut)}, overlaps {len(overlap)}, text characters {chars}, table right edge {right:.0f}")
    check(f"window {window}: nothing cut", not cut, cut)
    check(f"window {window}: nothing overlaps", not overlap, overlap)
    names = [i["text"] for i in items if i["text"].startswith("Test")]
    check(f"window {window}: soonest full first", names == ["Testalt Alpha", "Testchar Bladeson", "Testchar Beta",
          "Testchar Ashson"], names)
    colors = [i["raw"][:10] for i in items if re.match(r"[0-9]+d [0-9]+h$", i["text"])]
    check(f"window {window}: Full in is coloured by state (83% green, 5% and 0% grey)",
          len(colors) == 4 and colors[0] == "|cff3fd151" and colors[2:] == ["|cff999999"] * 2, colors)
    check(f"window {window}: the table stays together when widened", right <= 600, right)
# A bigger game font (UI scale, font addons): the columns follow the text; only a name may be cut (full in the hover).
SCALE[0] = 1.25
for window in (420, 520):
    items, cut, overlap = measure(window)
    check(f"window {window}, bigger font: only names may be cut", all(t.startswith("Test") or t.startswith("No login") for t in cut), cut)
    check(f"window {window}, bigger font: nothing overlaps", not overlap, overlap)
SCALE[0] = 1.0
titles = [i["text"] for i in measure(520)[0]]
check("the reach column says what it is", "Worth" in titles and "Where" in titles and "Reaches" not in titles, titles)

# Profession cooldowns (user, 2026-11-29: "track the profesions cd of my alts like salt shaker ..., transmute cd from
# alchemy. mooncloth from tailoring"): saved per character from the profession window, the spells and the Salt Shaker.
lua.execute("""
CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
GetTime = function() return 5000 end
C_Timer = { After = function(_, f) f() end }
RECIPES = { [18560] = { "Mooncloth", 3 * 86400 }, [17187] = { "Transmute: Arcanite", 0 }, [17559] = { "Transmute: Air to Fire", 0 },
  [2329] = { "Elixir of Lion's Strength", 0 }, [999999] = { "Some new daily", 7200 } }
C_TradeSkillUI = { GetAllRecipeIDs = function() local t = {} for id in pairs(RECIPES) do t[#t + 1] = id end return t end,
  GetRecipeInfo = function(id) return { name = RECIPES[id][1], learned = true } end,
  GetRecipeCooldown = function(id) return RECIPES[id][2] end }
""")
lua.execute(source("Cooldowns.lua"))
C = g.DufforthTweaksHelperCooldowns


def cds(me="Player-1-0001"):
    return {r.what: r.left for r in C.Rows(me, g.NOW).values() if r.me}


C.OnEvent(None, "TRADE_SKILL_SHOW")
got = cds()
check("window scan: Mooncloth waiting, one shared Transmute ready, a new long cooldown too, plain recipes not",
      got == {"Mooncloth": 3 * 86400, "Transmute": 0, "Some new daily": 7200}, got)
lua.execute("""
IsPlayerSpell = function(id) return id == 18560 or id == 17187 end
C_Spell = { GetSpellCooldown = function(id) if id == 17187 then return { startTime = 4000, duration = 86400 } end
  return { startTime = 0, duration = 0 } end }
""")
C.OnEvent(None, "UNIT_SPELLCAST_SUCCEEDED", "player")
lua.execute("C_TradeSkillUI = nil")
C.OnEvent(None, "PLAYER_ENTERING_WORLD")
got = cds()
check("a cast transmute starts its wait; a spell read of 0 does not clear Mooncloth's saved wait",
      got["Transmute"] == 85400 and got["Mooncloth"] == 3 * 86400, got)
lua.execute("""
C_Item = { GetItemCount = function(id) return id == 15846 and 1 or 0 end }
C_Container = { GetItemCooldown = function() return 5000, 3 * 86400, 1 end }
IsPlayerSpell = nil
""")
C.OnEvent(None, "PLAYER_LOGOUT")
check("Salt Shaker in the bags: its item cooldown is saved", cds().get("Salt Shaker") == 3 * 86400, cds())
lua.execute("""
GetNumTradeSkills = function() return 1 end
GetTradeSkillCooldown = function() return nil end
GetTradeSkillRecipeLink = function() return "|cffffd000|Henchant:18560|h[Mooncloth]|h|r" end
GetTradeSkillInfo = function() return "Mooncloth" end
""")
C.OnEvent(None, "TRADE_SKILL_UPDATE")
check("old-style profession window saying no wait: Mooncloth ready", cds()["Mooncloth"] == 0, cds())
lua.execute("""
DufforthTweaksHelperDB.cooldowns["Player-1-0002"] = { name = "Testchar Bladeson", list = {
  transmute = { readyAt = NOW - 5 }, mooncloth = { readyAt = NOW + 4 * 86400 + 3600 } } }
""")
rows = list(C.Rows("Player-1-0001", g.NOW).values())
check("rows: ready first, then soonest", rows[0].left == 0 and rows[-1].left == 4 * 86400 + 3600, [(r.char, r.what, r.left) for r in rows])
for window in (420, 520):
    items, cut, overlap = measure(window)
    texts = [i["text"] for i in items]
    check(f"window {window}: cooldowns under the rested table, nothing cut or overlapping", not cut and not overlap, (cut, overlap))
    check(f"window {window}: lists ready count, names, cooldowns and Ready", "Profession cooldowns: 2 ready" in texts
          and "Transmute" in texts and "Salt Shaker" in texts and "Ready" in texts and "4d 01:00:00" in texts, texts)
# user, 2026-11-30: "the alt cooldown is not droping is not a counter is still displaying the same hour"
lua.execute("""
DufforthTweaksHelperDB.cooldowns = { ["Player-1-0002"] = { name = "Testchar Bladeson",
  list = { transmute = { readyAt = NOW + 86400 + 17 * 3600 + 51 * 60 + 9 } } } }
""")
_, page = g.PANEL(504, 430)
shown_texts = lua.eval("function() local t = {} for _, f in ipairs(FS) do t[#t + 1] = rawget(f, 'text') or '' end return table.concat(t, '|') end")
check("cooldown is a clock with seconds", "1d 17:51:09" in shown_texts(), shown_texts())
lua.execute("NOW = NOW + 5")
tick = page.scripts.OnUpdate
if tick:
    tick(page, 0.5)
    check("no redraw before a second passes", "1d 17:51:09" in shown_texts())
    tick(page, 0.6)
check("the open tab counts down by itself", "1d 17:51:04" in shown_texts(), shown_texts())
lua.execute("NOW = NOW - 5")
check("clock under a day and under a minute", R.Clock(3909) == "1:05:09" and R.Clock(9) == "0:00:09" if R.Clock else False)
# user, 2026-11-30: "why is showing wrong data?": a transmute made before the PC was switched on. The game then reports
# its start 4294967.296 s too high, and clamping that to the duration showed the full 47 h at every reading.
lua.execute("""
DufforthTweaksHelperDB.cooldowns = nil
IsPlayerSpell = function(id) return id == 17187 end
C_Item = nil
C_Spell = { GetSpellCooldown = function() return { startTime = 4294967.296 - 80000, duration = 169200 } end }
""")
C.OnEvent(None, "PLAYER_ENTERING_WORLD")
check("cooldown from before the PC booted: the real time left, not the full duration", cds().get("Transmute") == 84200, cds())
lua.execute("C_Spell = { GetSpellCooldown = function() return { startTime = 900000, duration = 169200 } end }")
C.OnEvent(None, "PLAYER_ENTERING_WORLD")
check("an answer that makes no sense keeps the saved time", cds().get("Transmute") == 84200, cds())

# Notice when a cooldown is ready (user, 2026-12-01): on screen, once per ready cooldown, not for ones never waiting.
lua.execute("""
DufforthTweaksHelperDB.cooldowns = { ["Player-1-0002"] = { name = "Testchar Bladeson", list = {
    transmute = { readyAt = NOW - 60 }, mooncloth = { readyAt = NOW + 3600 }, salt = { readyAt = 0 } } } }
SHOWN = {}
UIParent = UIParent or {}
""")
pending = [(p.char, p.what) for p in C.Pending(g.NOW).values()]
check("pending: only the one that was waiting and is ready now", pending == [("Testchar Bladeson", "Transmute")], pending)
C.Check()
check("told once: nothing pending after the notice", len(C.Pending(g.NOW)) == 0)
lua.execute("DufforthTweaksHelperDB.cooldowns['Player-1-0002'].list.transmute = { readyAt = NOW + 100 }; NOW = NOW + 200")
check("a new wait that ends is told again", len(C.Pending(g.NOW)) == 1)
lua.execute("""
DufforthTweaksHelperDB.cooldowns = { ["Player-1-0001"] = { name = "Testchar Lastname", list = { transmute = { readyAt = NOW - 5 } } } }
UnitGUID = function() return "Player-1-0001" end
IsPlayerSpell = function(id) return id == 17187 end
C_Spell = { GetSpellCooldown = function() return { startTime = 0, duration = 0 } end }
""")
C.OnEvent(None, "PLAYER_ENTERING_WORLD")
e = g.DufforthTweaksHelperDB.cooldowns["Player-1-0001"].list.transmute
check("logging in on the character whose cooldown ended still gets the notice (told, not wiped)", e.readyAt == g.NOW - 5 and e.told == e.readyAt, (e.readyAt, e.told))
# The notice card: one readable line each (name, cooldown, own icon), a cap with "+ N more".
lua.execute("FS = {}")
lua.execute(source("Cooldowns.lua"))  # a fresh card, built through the recording frames
C = g.DufforthTweaksHelperCooldowns
many = lua.eval("""function() local t = {}
  for k = 1, 7 do t[k] = { char = "Testchar " .. k, what = (k % 2 == 0) and "Transmute" or "Mooncloth", key = (k % 2 == 0) and "transmute" or "mooncloth" } end
  return t end""")()
C.ShowNotice(many)
texts = lua.eval("function() local t = {} for _, f in ipairs(FS) do if rawget(f, 'text') and f.text ~= '' then t[#t + 1] = f.text end end return table.concat(t, '|') end")()
check("notice: title says how many", "7 profession cooldowns ready" in texts, texts)
check("notice: five lines, then how many more", "Testchar 5" in texts and "Testchar 6" not in texts and "+ 2 more, see the Alts tab" in texts, texts)
check("notice: a line has the character and the cooldown on their own", "Testchar 1|Mooncloth" in texts and "Testchar 2|Transmute" in texts, texts)
lua.execute("DufforthTweaksHelperDB.cooldowns = nil")
check("no cooldowns saved saved: says how to get them", any(i["text"].startswith("None saved yet") for i in measure(520)[0]))

# Auctions per character (user, 2026-12-01: "see when my posted items in the AH already expired to login and repost").
lua.execute("""
SETUP_CREATE = CreateFrame
hooksecurefunc = function(t, name, post)
  local old = t[name]
  t[name] = function(...) local r = old(...); post(...); return r end
end
date = function(_, t) return "day " .. t end
NAMES = { [2589] = "Linen Cloth", [2835] = "Rough Stone", [765] = "Silverleaf" }
C_Item = { DoesItemExist = function() return true end, GetItemID = function(loc) return loc.id end,
  GetItemLink = function(loc) return "|cffffffff|Hitem:" .. loc.id .. "|h[" .. NAMES[loc.id] .. "]|h|r" end,
  GetItemNameByID = function(id) return NAMES[id] end }
OWNED, QUERIED = {}, 0
C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end,
  QueryOwnedAuctions = function() QUERIED = QUERIED + 1 end, HasFullOwnedAuctionResults = function() return true end,
  GetNumOwnedAuctions = function() return #OWNED end, GetOwnedAuctionInfo = function(i) return OWNED[i] end }
MAIL = {}
GetInboxNumItems = function() return #MAIL, #MAIL end
GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", MAIL[i][1], 0, 0, MAIL[i][2] end
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_SOLD_MAIL_SUBJECT = "Auction expired: %s", "Auction successful: %s"
NOW = 1000000
UnitGUID = function() return "Player-1-0002" end
UnitName = function() return "Testalt", "Alpha" end
DufforthTweaksHelperDB = { rested = { chars = {
  ["Player-1-0001"] = { name = "Testchar Ashson", level = 18, cur = 100, max = 23200, rested = 0, resting = true, at = NOW },
  ["Player-1-0002"] = { name = "Testalt Alpha", level = 32, cur = 100, max = 38900, rested = 100, resting = true, at = NOW },
  ["Player-1-0003"] = { name = "Testchar Bladeson", level = 34, cur = 100, max = 44300, rested = 100, resting = true, at = NOW },
} } }
function AUCTION_PANEL(width, height) CreateFrame = SETUP_CREATE; return PANEL(width, height) end
""")
lua.execute(source("Auctions.lua"))
A = g.DufforthTweaksHelperAuctions
A.Hook()
lua.execute("""
local A = DufforthTweaksHelperAuctions
local function post(call, id, duration, quantity, auction)
  C_AuctionHouse[call]({ id = id }, duration, quantity, 100)
  A.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", auction)
end
post("PostCommodity", 2589, 1, 5, 11) -- 2 h: will expire
post("PostCommodity", 2835, 3, 10, 12) -- 24 h: will sell
post("PostItem", 765, 2, 1, 13) -- 8 h: still up
""")


def mine():
    return {e.name: e for e in g.DufforthTweaksHelperDB.auctions["Player-1-0002"].list.values()}


got = mine()
check("posting saves each listing with its end: 2, 24 and 8 hours", {n: (e.ends - 1000000) / 3600 for n, e in got.items()}
      == {"Linen Cloth": 2, "Rough Stone": 24, "Silverleaf": 8} and got["Linen Cloth"].qty == 5, list(got))
lua.execute("""
NOW = 1000000 + 3 * 3600
MAIL = { { "Auction expired: Linen Cloth (5)", 29.9 }, { "Auction successful: Rough Stone (10)", 29.9 },
  { "A letter", 3 } }
DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")
DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")
""")
got = mine()
check("mail: the sold one leaves, the expired one is confirmed with its pickup deadline, twice read changes nothing",
      sorted(got) == ["Linen Cloth", "Silverleaf"] and got["Linen Cloth"].expired and got["Linen Cloth"].mailBy > g.NOW
      and len(list(g.DufforthTweaksHelperDB.auctions["Player-1-0002"].list.values())) == 2, list(got))
# the auction house: Silverleaf's band says under 30 minutes... then 2 to 12 hours
lua.execute("""
local A = DufforthTweaksHelperAuctions
C_Timer = { After = function(_, f) f() end }
A.OnEvent(nil, "AUCTION_HOUSE_SHOW")
OWNED = { { auctionID = 13, itemKey = { itemID = 765 }, status = 0, quantity = 1, timeLeft = 2 } }
A.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
""")
got = mine()
check("AH visit asks for your list; the band agrees, so the saved end stays; the expired one stays",
      g.QUERIED == 1 and got["Silverleaf"].ends == 1000000 + 8 * 3600 and "Linen Cloth" in got, (g.QUERIED, list(got)))
lua.execute("OWNED[1].timeLeft = 1; DufforthTweaksHelperAuctions.OnEvent(nil, 'OWNED_AUCTIONS_UPDATED')")
check("a shorter band corrects the estimate to 2 hours", mine()["Silverleaf"].ends == g.NOW + 7200, mine()["Silverleaf"].ends - g.NOW)
lua.execute("UnitGUID = function() return 'Player-1-0001' end; UnitName = function() return 'Testchar', 'Ashson' end")


def panel(window=520):
    items, page = g.AUCTION_PANEL(window - 16, 430)
    items = [{"text": plain(i.text), "raw": i.text, "x": i.x, "y": i.y, "w": i.w, "font": "Small" if i.small else "",
              "h": 11 if i.small else 12} for i in items.values()]
    cut = [i["text"] for i in items if textw(i["text"], i["font"]) > i["w"]
           and not i["text"].startswith(("None saved", "Log in to repost"))]
    overlap = [(a["text"], b["text"]) for n, a in enumerate(items) for b in items[n + 1:]
               if a["x"] < b["x"] + b["w"] and b["x"] < a["x"] + a["w"] and -a["y"] < -b["y"] + b["h"] and -b["y"] < -a["y"] + a["h"]]
    low = min(i["y"] - i["h"] for i in items)
    return items, cut, overlap, low


items, cut, overlap, low = panel()
raw = {i["text"]: i["raw"] for i in items}
check("row: expired in red", any(t.startswith("Mail:") for t in raw), list(raw))
# user, 2026-12-05: only what waits in the mail: expired (seen there), ended (not read yet), sold money; taken = gone.
S = g.DufforthTweaksHelperAuctions.Summary
got = S(lua.eval("{ list = { { name = 'A', ends = NOW - 100, expired = true, mailed = true, collected = true }, { name = 'B', ends = NOW - 100, expired = true, mailed = true }, { name = 'C', ends = NOW - 100 } }, sales = { NOW }, mail = { sold = { ['D\\n1'] = 2 } } }"), g.NOW)
check("mail: 1 expired, 1 ended, 3 sold; the taken one is forgotten", (got.expired, got.ended, got.money, len(got["items"])) == (1, 1, 3, 2),
      (got.expired, got.ended, got.money, len(got["items"])))
check("row: an alt with no data says to visit", "Visit the AH on this character once" in raw, list(raw))
check("row: listings up and next end", "2h 0m" in raw and "1" in raw, list(raw))
check("top line is one short count of what needs you, not a name list", "Check mail: 1" in raw and not any(t.startswith("Log in") for t in raw), list(raw))
order = [i["text"] for i in sorted(items, key=lambda i: -i["y"]) if i["text"].startswith("Test")]
ys = {i["text"].split(":")[0]: i["y"] for i in items if i["text"].startswith(("Profession cooldowns", "Auctions"))}
check("cooldowns are above auctions (user, 2026-12-02)", "Profession cooldowns" in ys and "Auctions" in ys and ys["Profession cooldowns"] > ys["Auctions"], ys)
check("the one to repost is on top of both tables", order[0] == "Testalt Alpha" and order[3] == "Testalt Alpha", order)
for window in (420, 520, 900):
    items, cut, overlap, low = panel(window)
    check(f"auctions, window {window}: nothing cut, overlapping or below the page",
          (not cut if window > 420 else all(t.startswith("Test") for t in cut)) and not overlap and low >= -430, (cut, overlap, low))
    print(f"EDD auctions window {window}: cut {len(cut)} {cut}, overlaps {len(overlap)}, lowest y {low:.0f}")
lua.execute("""DufforthTweaksHelperDB.cooldowns = { ["Player-1-0002"] = { name = "Testalt Alpha",
  list = { transmute = { readyAt = NOW + 86400 }, mooncloth = { readyAt = 0 } } } }""")
items, cut, overlap, low = panel()
texts = [i["text"] for i in items]
check("rested, auctions and cooldowns together fit the default window", not cut and not overlap and low >= -430
      and "Profession cooldowns: 1 ready" in texts and "Transmute" in texts and "Mooncloth" in texts, (cut, overlap, low, texts))
lua.execute("DufforthTweaksHelperDB.cooldowns = nil")
row = [r for r in A.Rows("Player-1-0001", g.NOW, True).values() if r.char == "Testalt Alpha"][0]
tip = plain(A.RowTip(row, g.NOW))
check("hover lists items with end or expiry time and the mail deadline", "Linen Cloth x5: expired at day " in tip
      and "Pick up the mail before day " in tip and "Silverleaf: ends in 2h 0m" in tip, tip)
lua.execute("NOW = NOW + 3600 + 1800")
items = panel()[0]
raw = {i["text"]: i["raw"] for i in items}
check("the soonest to end within an hour is gold in the next column", raw.get("30m", "").startswith("|cffffd1"), list(raw))
lua.execute("""
DufforthTweaksHelperAuctions.Forget("Player-1-0002")
""")
raw = {i["text"]: i["raw"] for i in panel()[0]}
check("right-click forgets the expired; then 'expire within 1 h' is gold",
      raw.get("1 expire within 1 h", "").startswith("|cffffd1"), list(raw))
lua.execute("""
local A = DufforthTweaksHelperAuctions
UnitGUID = function() return "Player-1-0002" end
UnitName = function() return "Testalt", "Alpha" end
NOW = NOW + 7200
C_AuctionHouse.PostItem({ id = 765 }, 3, 1, 100)
A.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 14)
A.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 15)
""")
now_list = list(g.DufforthTweaksHelperDB.auctions["Player-1-0002"].list.values())
check("reposting replaces the expired one", [(e.id, e.ends - g.NOW) for e in now_list] == [(14, 86400)], len(now_list))
lua.execute("NOW = NOW + 600; OWNED = {}; DufforthTweaksHelperAuctions.OnEvent(nil, 'OWNED_AUCTIONS_UPDATED')")
check("gone from the list before its end: sold or cancelled, dropped",
      len(list(g.DufforthTweaksHelperDB.auctions["Player-1-0002"].list.values())) == 0)

lua.execute("""
local A = DufforthTweaksHelperAuctions
C_AuctionHouse.PostCommodity({ id = 2589 }, 3, 10, 100)
A.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 20)
MAIL = { { "Auction successful: Linen Cloth (4)", 30 } }
A.OnEvent(nil, "MAIL_INBOX_UPDATE")
""")
qty = lambda: [e.qty for e in g.DufforthTweaksHelperDB.auctions["Player-1-0002"].list.values()]
check("part of a stack bought: the rest stays listed", qty() == [6], qty())
lua.execute("""
local A = DufforthTweaksHelperAuctions
A.OnEvent(nil, "CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Linen Cloth.")
""")
check("the game's buyer-found line takes it off at once", qty() == [5], qty())
lua.execute("""
MAIL = { { "Auction successful: Linen Cloth (4)", 30 }, { "Auction successful: Linen Cloth", 30 } }
DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")
""")
check("its sold mail does not take it off twice", qty() == [5], qty())
lua.execute("""
OWNED = { { auctionID = 20, itemKey = { itemID = 2589 }, status = 0, quantity = 2, timeLeftSeconds = 3000 } }
DufforthTweaksHelperAuctions.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
MAIL[3] = { "Auction successful: Linen Cloth (3)", 30 }
DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")
""")
check("part sold, seen first on the auction list, then in the mail: counted once", qty() == [2], qty())
lua.execute("""
OWNED = { { auctionID = 20, itemKey = { itemID = 2589 }, status = 1, quantity = 2 } }
DufforthTweaksHelperAuctions.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
""")
check("the auction list says sold: removed", qty() == [], qty())
lua.execute("""
local A = DufforthTweaksHelperAuctions
MAIL = { { "Auction expired: Rough Stone (3)", 29 } }
A.OnEvent(nil, "MAIL_INBOX_UPDATE")
""")
check("an expired mail for a listing never seen still shows as expired", qty() == [1], qty())
lua.execute("""
local A = DufforthTweaksHelperAuctions
C_AuctionHouse.PostCommodity({ id = 2835 }, 3, 3, 100)
A.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 21)
""")
check("and reposting it replaces it", qty() == [3], qty())

lua.execute('UnitGUID = nil; UnitName = function() return "Testchar", "Lastname" end')
key = R.Key()[0]
check("no UnitGUID: falls back to name and realm", key == "Testchar Lastname-Realm", key)

print(f"{len(fails)} failed" if fails else "all passed")
sys.exit(1 if fails else 0)
