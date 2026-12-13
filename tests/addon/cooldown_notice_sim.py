"""The "cooldown ready" popup outside the game: icon and label per cooldown, class colours, no overlap.

    python tests/addon/cooldown_notice_sim.py
"""
import os
import re
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(os.path.dirname(HERE)), "addon", "DufforthTweaksHelper")

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute("""
NOW, FS, TEX = 100000, {}, {}
time = function() return NOW end
local function widget()
  local w = { text = "" }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetText" then return function(s, t) s.text = t or "" end end
    if k == "Show" then return function(s) s.visible = true end end
    if k == "Hide" then return function(s) s.visible = false end end
    if k == "IsShown" then return function(s) return s.visible end end
    if k == "SetTexture" then return function(s, t) s.tex = t end end
    if k == "SetPoint" then return function(s, p, x, y) s.point, s.x, s.y = p, x, y end end
    if k == "SetWidth" then return function(s, v) s.w = v end end
    if k == "SetHeight" then return function(s, v) s.h = v end end
    if k == "SetSize" then return function(s, a, b) s.w, s.h = a, b end end
    if k == "GetUnboundedStringWidth" then return function(s) return 7 * #(s.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end end
    if k == "CreateFontString" then return function() local f = widget(); FS[#FS + 1] = f; return f end end
    if k == "CreateTexture" then return function() local f = widget(); TEX[#TEX + 1] = f; return f end end
    if k:match("^[A-Z]") then return function() end end
  end })
end
CreateFrame = function(_, name) local f = widget(); if name then CARD = f end; return f end
UIParent = widget()
C_Item = { GetItemIconByID = function(id) return "item:" .. id end }
RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" } }
DufforthTweaksHelperDB = {}
""")
for name in ("LevelingData.lua", "Cooldowns.lua"):
    lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
g = lua.globals()
C = g.DufforthTweaksHelperCooldowns
failed = []


def check(name, ok, got=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {got}"))
    if not ok:
        failed.append(name)


ICON = "Interface\\Icons\\"
for key, spell, want in (("transmute", 17187, "item:12360"), ("mooncloth", None, "item:14342"), ("salt", None, "item:15846"),
                         ("transmute", None, ICON + "Trade_Alchemy"), ("recipe:999999", None, ICON + "INV_Misc_PocketWatch_01")):
    check(f"icon of {key} {spell}", C.IconFor(key, spell) == want, C.IconFor(key, spell))
lua.execute("saved = C_Item; C_Item = nil")
check("no item icon: the profession's", C.IconFor("mooncloth") == ICON + "Trade_Tailoring" and C.IconFor("salt") == ICON + "Trade_LeatherWorking")
lua.execute("C_Item = saved")


def pending(count):
    lua.execute("""
    local kinds = { { "transmute", 17187 }, { "salt" }, { "mooncloth" } }
    DufforthTweaksHelperDB.cooldowns = {}
    for k = 1, %d do
      local kind = kinds[(k - 1) %% 3 + 1]
      DufforthTweaksHelperDB.cooldowns["Player-1-000" .. k] = { name = "Testchar " .. string.rep("x", k * 4), class = "MAGE",
        list = { [kind[1]] = { readyAt = NOW - 1, spell = kind[2] } } }
    end""" % count)
    return C.Pending(g.NOW)


for count in (2, 6):
    C.ShowNotice(pending(count))
    texts = [f.text for f in g.FS.values() if f.text]
    plain = [re.sub(r"\|c\w{8}|\|r", "", t) for t in texts]
    check(f"{count} rows: labels say which cooldown", "Transmute: Arcanite" in plain and "Refined Salt" in plain, plain)
    check(f"{count} rows: names in class colour", any(t.startswith("|cff3fc7ebTestchar") for t in texts), texts)
    card = g.CARD
    boxes = [(f.x, -f.y, f.x + 7 * len(re.sub(r"\|c\w{8}|\|r", "", f.text)), -f.y + 14, f.text)
             for f in g.FS.values() if f.text and f.point == "TOPLEFT"]
    overlap = [(a[4], b[4]) for i, a in enumerate(boxes) for b in boxes[i + 1:]
               if a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]]
    check(f"{count} rows: nothing overlaps", not overlap, overlap)
    check(f"{count} rows: everything inside the card, above the footer",
          all(b[2] <= card.w and b[3] <= card.h - 22 for b in boxes), (card.w, card.h, boxes))
    check(f"{count} rows: no Unicode", all(t.isascii() for t in texts), texts)
    columns = {f.x for f in g.FS.values() if f.text.startswith(("Transmute", "Refined", "Mooncloth"))}
    check(f"{count} rows: one cooldown column", len(columns) == 1, columns)

# which transmute: remembered from the cast, kept across later scans
lua.execute("""
DufforthTweaksHelperDB.cooldowns = nil
DufforthTweaksHelperRested = { Key = function() return "Player-1-0001", "Testchar Lastname" end }
GetTime = function() return 5000 end
C_Timer = { After = function(_, f) f() end }
IsPlayerSpell = function(id) return id == 17187 or id == 17559 end
C_Spell = { GetSpellCooldown = function() return { startTime = 4000, duration = 86400 } end }
""")
C.OnEvent(None, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 17559)
C.OnEvent(None, "PLAYER_ENTERING_WORLD")
entry = g.DufforthTweaksHelperDB.cooldowns["Player-1-0001"].list.transmute
check("the cast transmute is remembered", entry.spell == 17559, entry.spell)

# the notice comes back after a reload until the cooldown is used
lua.execute("""
DufforthTweaksHelperDB.cooldowns = { ["Player-1-0001"] = { name = "Testchar", list = { transmute = { readyAt = NOW - 5, spell = 17187 } } } }
C_Spell = { GetSpellCooldown = function() return { startTime = 0, duration = 0 } end }
""")


def reload():
    lua.execute("CARD = nil")
    lua.execute(open(os.path.join(ADDON, "Cooldowns.lua"), encoding="utf-8").read())
    c = g.DufforthTweaksHelperCooldowns
    lua.execute("C_Timer = { After = function(_, f) f() end }")
    c.Check()
    return c


for n in (1, 2):
    C = reload()
    check(f"reload {n}: shown again", g.CARD is not None and g.CARD.visible, g.CARD)
    C.Close()
    C.Check()
    check(f"reload {n}: closed stays closed", not g.CARD.visible)
C = reload()
C.OnEvent(None, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 17187)
check("cast seen: the notice goes", not g.CARD.visible and len(C.Pending(g.NOW)) == 0)
C = reload()
check("used: not shown after a reload", g.CARD is None)

sys.exit(1 if failed else 0)
