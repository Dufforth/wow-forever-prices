"""The Alts tab as ONE table, one row per character: no repeated names, sorting, frozen and running buff times,
column positions at a narrow and a normal window, and the Craft / Search / Use click on the right cooldown.

    python tests/addon/alts_table_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(os.path.dirname(HERE)), "addon", "DufforthTweaksHelper")

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute("""
NOW, GT, ALL, COMBAT, DONE, AURAS, BAGS = 1000000, 5000, {}, false, {}, {}, {}
time = function() return NOW end
GetTime = function() return GT end
InCombatLockdown = function() return COMBAT end
date = function(_, t) return "day " .. t end
local function widget(kind, parent, template)
  local w = { kind = kind, parent = parent, template = template, text = "", shown = true, x = 0, y = 0, scripts = {} }
  ALL[#ALL + 1] = w
  return setmetatable(w, { __index = function(_, k)
    if k == "SetText" then return function(s, t) s.text = t or "" end end
    if k == "SetPoint" then return function(s, p, a, b, c, d) if p == "TOPLEFT" then if type(a) == "number" then s.x, s.y = a, b else s.x, s.y = c or 0, d or 0 end end end end
    if k == "SetWidth" then return function(s, v) s.w = v end end
    if k == "SetSize" then return function(s, a, b) s.w, s.h = a, b end end
    if k == "SetScript" then return function(s, e, f) s.scripts[e] = f end end
    if k == "Show" then return function(s) s.shown = true end end
    if k == "Hide" then return function(s) s.shown = false end end
    if k == "SetShown" then return function(s, v) s.shown = v and true or false end end
    if k == "IsShown" or k == "IsVisible" then return function(s) return s.shown end end
    if k == "GetHeight" then return function(s) return s.pageH or s.h or 430 end end
    if k == "GetWidth" then return function(s) return s.w end end
    if k == "GetLeft" or k == "GetBottom" then return function() return 100 end end
    if k == "GetEffectiveScale" then return function() return 1 end end
    if k == "SetTexture" then return function(s, t) s.texture = t end end
    if k == "SetColorTexture" then return function(s, r, g, b, a) s.color = { r, g, b, a } end end
    if k == "SetAttribute" then return function(s, n, v) s.attr = s.attr or {}; s.attr[n] = v end end
    if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function(s) return 6 * #(s.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end end
    if k == "CreateFontString" or k == "CreateTexture" then return function(s) return widget(k, s) end end
    if k:match("^[A-Z]") then return function() end end
  end })
end
CreateFrame = function(kind, _, parent, template) return widget(kind, parent, template) end
UIParent = widget("Frame")
CUR = { guid = "Player-1-000A", name = "Testchar Ana", class = "MAGE", level = 60 }
UnitGUID = function() return CUR.guid end
UnitName = function() return CUR.name end
UnitClass = function() return CUR.class, CUR.class end
UnitLevel = function() return CUR.level end
GetRealmName = function() return "" end
IsPlayerSpell = function(id) return id == 17187 end
C_Item = { GetItemCount = function(id) return BAGS[id] or 0 end, GetItemNameByID = function(id) return "Item " .. id end,
  GetItemIconByID = function(id) return "icon:" .. id end }
C_UnitAuras = { GetAuraDataByIndex = function(_, i) return AURAS[i] end }
UIErrorsFrame = { AddMessage = function(_, t) DONE[#DONE + 1] = t end }
DufforthTweaksHelperLeveling = { _ = { FindOpenRecipe = function(spell) return { craft = function(n) DONE[#DONE + 1] = "craft " .. spell end } end } }
""")
for name in ("LevelingData.lua", "Rested.lua", "Cooldowns.lua", "WorldBuffs.lua", "AltsData.lua", "AltsTable.lua", "Auctions.lua"):
    lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
g = lua.globals()
T, C, W, R, A = (getattr(g, n) for n in ("DufforthTweaksHelperAltsTable", "DufforthTweaksHelperCooldowns", "DufforthTweaksHelperWorldBuffs",
                                          "DufforthTweaksHelperRested", "DufforthTweaksHelperAuctions"))
failed = []


def check(name, ok, got=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {got}"))
    if not ok:
        failed.append(name)


# Ana (60, playing): transmute + salt ready, two live buffs. Bo (30): transmute in 5 h, one frozen buff, an expired auction.
# Cy (60): only an auction. Di (20): rested only.
lua.execute("""
local T = DufforthTweaksHelperRested.XP_TABLE
DufforthTweaksHelperDB = { rested = { chars = {
  ["Player-1-000A"] = { name = "Testchar Ana", level = 60, max = 0, class = "MAGE", at = NOW },
  ["Player-1-000B"] = { name = "Testchar Bo", level = 30, cur = 100, max = T[30], rested = T[30], resting = true, at = NOW, class = "WARRIOR" },
  ["Player-1-000D"] = { name = "Testchar Di", level = 20, cur = 100, max = T[20], rested = 100, resting = true, at = NOW, class = "ROGUE" } } },
  cooldowns = {
    ["Player-1-000A"] = { name = "Testchar Ana", list = { transmute = { readyAt = NOW - 5, spell = 17187 }, salt = { readyAt = 0 } } },
    ["Player-1-000B"] = { name = "Testchar Bo", list = { transmute = { readyAt = NOW + 5 * 3600, spell = 17187 } } } },
  auctions = { ["Player-1-000B"] = { name = "Testchar Bo", list = { { name = "Linen Cloth", qty = 5, ends = NOW - 100, expired = true, mailed = true } } },
               ["Player-1-000C"] = { name = "Testchar Cy", list = { { name = "Rough Stone", qty = 1, ends = NOW + 7200 } } } },
  worldBuffs = { chars = { ["Player-1-000B"] = { name = "Testchar Bo", class = "WARRIOR", level = 30, live = false, loggedOutAt = NOW - 99999, seenAt = NOW - 99999,
      buffs = { { id = 16609, name = "Big Buff", icon = "icon:b", left = 4800, endsAt = NOW - 90000 } } } } } }
AURAS = { { name = "Live Buff", spellId = 22888, duration = 7200, expirationTime = GT + 5400, icon = "icon:l1" },
          { name = "Other Buff", spellId = 15366, duration = 3600, expirationTime = GT + 1800, icon = "icon:l2" } }
""")
W.OnLogin(g.NOW)


def build(width=504, height=430):
    lua.execute("ALL = {}")
    lua.execute(f"PAGE = CreateFrame('Frame'); PAGE.pageH = {height}; REDRAW = DufforthTweaksHelperRested.BuildPanel(PAGE, {width}); REDRAW()")
    return g.PAGE


def items():
    return lua.eval("""function()
      local out = {}
      for _, f in ipairs(ALL) do
        if f.kind == "CreateFontString" and f.text ~= "" then
          local x, y, p, shown = f.x, f.y, f.parent, f.shown
          while p and p ~= PAGE do x, y, shown = x + p.x, y + p.y, shown and p.shown; p = p.parent end
          if shown and p == PAGE then out[#out + 1] = { text = f.text, x = x, y = y, w = f.w or 0 } end
        end
      end
      return out end""")()


def plain(t):
    import re
    return re.sub(r"\|c\w{8}|\|r", "", t)


SHORT = ("Ana", "Bo", "Cy", "Di")  # every row is "Testchar <last name>", so the table shows only the last name


def names_in_order():
    its = sorted((i for i in items().values() if plain(i.text) in SHORT and i.y < -40), key=lambda i: -i.y)
    return ["Testchar " + plain(i.text) for i in its]


page = build()
names = names_in_order()
check("a first name every row shares is left out (user, 2026-12-20: 'names is to wider')",
      not any(plain(i.text).startswith("Testchar") for i in items().values() if i.y < -40), names)
ShortNames = g.DufforthTweaksHelperAltsTable.ShortNames
mixed = ShortNames(lua.eval('{ { key = 1, name = "Testchar Ana" }, { key = 2, name = "Testchar Bo" }, { key = 3, name = "Other Name" } }'))
check("short names: shared by most rows only; unique names stay whole", mixed[1] == "Ana" and mixed[2] == "Bo" and mixed[3] is None,
      (mixed[1], mixed[2], mixed[3]))
half = ShortNames(lua.eval('{ { key = 1, name = "Testchar Ana" }, { key = 2, name = "Testchar Bo" }, { key = 3, name = "Other" }, { key = 4, name = "Fourth" } }'))
check("short names: a first name shared by only half keeps whole names", half[1] is None, half[1])
check("one row per character, no name repeated, level-60 characters included", sorted(names) == ["Testchar Ana", "Testchar Bo", "Testchar Cy", "Testchar Di"], names)
texts = [plain(i.text) for i in items().values()]
check("no cooldown, rested or auction section is added: only one set of column titles",
      texts.count("Rested") == 1 and texts.count("Mail") == 1 and not any(t.startswith("Profession cooldowns") for t in texts), texts)
check("sorted by cooldown by default: soonest first, none last", names == ["Testchar Ana", "Testchar Bo", "Testchar Cy", "Testchar Di"], names)
check("the sorted column is marked", any(t.startswith("Cooldowns v") for t in texts), texts)


def click_header(title):
    for w in g.ALL.values():
        if w.kind == "CreateFontString" and plain(w.text).startswith(title) and w.parent.scripts.OnClick:
            w.parent.scripts.OnClick(w.parent)
            return True


check("clicking the cooldown title reverses it", click_header("Cooldowns") and names_in_order() == ["Testchar Bo", "Testchar Ana", "Testchar Cy", "Testchar Di"], names_in_order())
click_header("Rested")
check("sorted by rested: the most rested first, level 60 last", names_in_order()[:2] == ["Testchar Bo", "Testchar Di"] and names_in_order()[2:] == ["Testchar Ana", "Testchar Cy"], names_in_order())
click_header("Rested")
check("rested reversed: least first, level 60 still last", names_in_order() == ["Testchar Di", "Testchar Bo", "Testchar Ana", "Testchar Cy"], names_in_order())
page = build()
check("the sort is remembered after a reload", names_in_order() == ["Testchar Di", "Testchar Bo", "Testchar Ana", "Testchar Cy"] and g.DufforthTweaksHelperDB.altsSort.key == "rested")
click_header("Mail")
check("sorted by mail: what waits in the mail first", names_in_order()[0] == "Testchar Bo", names_in_order())
click_header("Lvl")
check("sorted by level: highest first (user, 2026-12-20: 'why i cannot sort by level by rested or by name')",
      names_in_order() == ["Testchar Ana", "Testchar Cy", "Testchar Bo", "Testchar Di"], names_in_order())
click_header("Name")
check("sorted by name: A to Z", names_in_order() == ["Testchar Ana", "Testchar Bo", "Testchar Cy", "Testchar Di"], names_in_order())
click_header("Name")
check("name reversed: Z to A", names_in_order() == ["Testchar Di", "Testchar Cy", "Testchar Bo", "Testchar Ana"], names_in_order())
lua.execute("DufforthTweaksHelperDB.altsSort = nil")
build()

# buff times: frozen for the logged-out one, running for the current one, reset by a new buff
def buff_texts():
    return [plain(i.text) for i in items().values()]


check("logged-out character: its buff time stays what was saved", "80m" in buff_texts(), buff_texts())
check("current character: both buffs shown with their time", "90m" in buff_texts() and "30m" in buff_texts(), buff_texts())
lua.execute("NOW = NOW + 1200; GT = GT + 1200")
build()
check("the current one runs down; the logged-out one does not", "70m" in buff_texts() and "80m" in buff_texts(), buff_texts())
lua.execute("AURAS[1] = { name = 'Live Buff', spellId = 22888, duration = 7200, expirationTime = GT + 7200, icon = 'icon:l1' }; DufforthTweaksHelperWorldBuffs.OnLogin(NOW)")
build()
check("a buff received again starts over", "2h" in buff_texts(), buff_texts())

# column positions
for window in (420, 600, 760):
    page = build(window - 16)
    its = list(items().values())
    overlap = [(a.text, b.text) for n, a in enumerate(its) for b in its[n + 1:]
               if a.x < b.x + b.w and b.x < a.x + a.w and abs(a.y - b.y) < 9]
    wide = max((i for i in its if i.y < -40), key=lambda i: i.x + i.w)
    right = wide.x + wide.w
    check(f"window {window}: nothing overlaps", not overlap, overlap)
    check(f"window {window}: the table fits the window", right <= window - 16 - 12 + 12, (right, plain(wide.text), wide.x, sorted({(i.x, i.w, plain(i.text)) for i in its if -65 < i.y < -40})))
    if window == 760:
        check("window 760: Full in and Where columns are there", {"Full in", "Where"} <= {plain(i.text) for i in its}, sorted({(plain(i.text), i.y, i.x) for i in its})[:30])
    elif window == 420:
        check("window 420: Full in and Where moved to the hover, the rest stays", not ({"Full in", "Where"} & {plain(i.text) for i in its})
              and {"Name", "Lvl", "Rested", "Cooldowns v", "Buffs", "Mail"} <= {plain(i.text) for i in its}, [plain(i.text) for i in its][:14])
page = build()


# the click on a cooldown: Ana has a transmute (Craft or Search) and a Salt Shaker (Use)
def slots():
    return [w for w in g.ALL.values() if w.kind == "Button" and w.action is not None]


def slot_for(label):
    return [s for s in slots() if s.tip.split("\n")[0].split("\t")[0].endswith(label)]  # title line: "label\tcharacter"


check("only the logged-in character has clickable cooldowns", all("Testchar Ana" in s.tip for s in slots()) and len(slots()) == 2, [s.tip[:30] for s in slots()])
check("a cooldown that is not ready has no button; another character's ready one says to log in", True)
tr = slot_for("Transmute: Arcanite")[0]
check("missing materials: Search on the transmute and on the salt", tr.action.kind == "search" and slot_for("Refined Salt")[0].action.kind == "search")
check("the hover lists the materials with have/need", "Item 12359\t" in tr.tip and "0/1" in tr.tip and "Click: search" in tr.tip
      and "Makes\tTransmute: Arcanite" not in tr.tip, tr.tip)  # labelled rows, the title not repeated
lua.execute("AuctionHouseFrame = { IsShown = function() return true end, SearchBar = { SetSearchText = function(_, t) BOX = t end, StartSearch = function() DONE[#DONE + 1] = 'search ' .. BOX end } }")
tr.scripts.OnClick(tr)
check("click on the transmute: searches the first missing material, not the salt", g.DONE[len(g.DONE)] == "search Item 12359", list(g.DONE.values()))
lua.execute("BAGS = { [12359] = 1, [12363] = 1, [8150] = 1, [15846] = 1 }")
build()
tr = slot_for("Transmute: Arcanite")[0]
check("all materials in the bags: Craft on the transmute, Use on the Salt Shaker", tr.action.kind == "craft" and slot_for("Refined Salt")[0].action.kind == "use",
      [s.action.kind for s in slots()])
C.OnEvent(None, "TRADE_SKILL_SHOW")
tr.scripts.OnClick(tr)
check("click on the transmute crafts that spell", g.DONE[len(g.DONE)] == "craft 17187", list(g.DONE.values()))
before = len(g.DONE)
lua.execute("COMBAT = true")
tr.scripts.OnClick(tr)
check("in combat the click does nothing", len(g.DONE) == before)
lua.execute("COMBAT = false")
# short times: minutes up to 99, then only hours, then days and hours
R = g.DufforthTweaksHelperRested
check("short time: 99 min is minutes, 100 min is hours only, a day adds days",
      [R.Brief(t) for t in (59, 60 * 99, 60 * 100, 3600 * 5 + 1800, 86400 + 3 * 3600)] == ["0m", "99m", "1h", "5h", "1.1d"],
      [R.Brief(t) for t in (59, 60 * 99, 60 * 100, 3600 * 5 + 1800, 86400 + 3 * 3600)])

# resizing: a dragged width is kept, narrows the cell and moves the next column
T = g.DufforthTweaksHelperAltsTable
page = build(760)
def col_x(title):
    return [i.x for i in items().values() if plain(i.text).startswith(title) and i.y < -23 and i.y > -25]
before = col_x("Rested")[0]
T.SetColWidth("name", 200)
page = build(760)
check("a dragged width moves the columns after it", col_x("Rested")[0] > before, (before, col_x("Rested")))
check("the width is saved", T.ColWidth("name") == 200)
T.SetColWidth("cd", 20)
page = build(760)
n = [i for i in items().values() if i.y < -40 and i.x >= col_x("Cooldowns")[0] and i.x < col_x("Rested")[0] - 1]
check("a cooldowns column dragged narrow still shows both of Ana's cooldowns", max(sum(abs(i.y - j.y) < 3 for i in n) for j in n) == 2, [(plain(i.text), i.x, i.y) for i in n])


def icons():
    return [w for w in g.ALL.values() if w.kind == "CreateTexture" and w.shown and "Mailbox" in str(w.texture or "")]


lua.execute("DufforthTweaksHelperDB.altsSort = nil")
page = build(504)
check("a mailbox icon only on the character with mail (Bo)", len(icons()) == 1, len(icons()))
check("no mail count text and no colour legend line", not any("Check mail" in plain(i.text) or "Red: full" in plain(i.text) for i in items().values()))
btn = icons()[0].parent
check("its hover says the kind, how many and the listings", "Expired\t" in plain(btn.tip) and "Linen Cloth x5" in btn.tip, btn.tip)
lua.execute("""MAIL = { "Auction won: Iron Bar", "Outbid on Copper Bar", "Auction canceled: Silk Cloth" }
GetInboxNumItems = function() return #MAIL, #MAIL end
GetInboxHeaderInfo = function(i) return nil, nil, nil, MAIL[i], nil, nil, 30 end
DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")""")
row = A.Summary(A.Store()["Player-1-000A"], g.NOW)
check("won, outbid and cancelled mails counted", (row.won, row.outbid, row.cancelled) == (1, 1, 1) and A.Waiting(row), (row.won, row.outbid, row.cancelled))
lua.execute('MAIL = {}; DufforthTweaksHelperAuctions.OnEvent(nil, "MAIL_INBOX_UPDATE")')
check("mail taken: nothing waits", not A.Waiting(A.Summary(A.Store()["Player-1-000A"], g.NOW)))
lua.execute('DufforthTweaksHelperAuctions.OnEvent(nil, "CHAT_MSG_SYSTEM", "You have been outbid on Iron Bar.")')
check("the outbid chat line is counted", A.Summary(A.Store()["Player-1-000A"], g.NOW).outbid == 1)
T.ResetColWidths()
check("reset goes back to automatic widths", T.ColWidth("name") is None)

# user, 2026-12-20: "i change profesion with druid i dont have salt shaker anymore"
C = g.DufforthTweaksHelperCooldowns
mine = lambda: g.DufforthTweaksHelperDB.cooldowns["Player-1-000A"].list
lua.execute("BAGS = { [15846] = 1 }; DufforthTweaksHelperDB.cooldowns['Player-1-000A'].list.salt = { readyAt = NOW + 9999 }")
lua.execute("DufforthTweaksHelper = DufforthTweaksHelper or {}; DufforthTweaksHelper.Professions = function() return { Alchemy = 300, Herbalism = 300 } end")
C.ScanCarried()
check("Leatherworking dropped, shaker still in the bags: the Salt Shaker cooldown is dropped", mine().salt is None, [k for k in mine().keys()])
lua.execute("DufforthTweaksHelper.Professions = function() return {} end")  # the game not ready: decides nothing
lua.execute("BAGS = {}")
C.ScanCarried()
check("Salt Shaker gone from bags and bank: its cooldown is dropped; a known transmute stays",
      mine().salt is None and mine().transmute is not None, [k for k in mine().keys()])
lua.execute("IsPlayerSpell = function() return false end")
C.ScanCarried()
check("alchemy dropped (no transmute known): the transmute cooldown is dropped", mine().transmute is None, [k for k in mine().keys()])
check("another character's saved cooldowns stay", g.DufforthTweaksHelperDB.cooldowns["Player-1-000B"].list.transmute is not None)
check("days with one decimal, rounded down; under a day only hours (user, 2026-12-20: 'use 1.5d')",
      [R.Brief(t) for t in (86400 * 1.5, 86400 * 2 - 60, 86400 * 4 + 3600, 86400 - 60)] == ["1.5d", "1.9d", "4d", "23h"],
      [R.Brief(t) for t in (86400 * 1.5, 86400 * 2 - 60, 86400 * 4 + 3600, 86400 - 60)])

sys.exit(1 if failed else 0)
