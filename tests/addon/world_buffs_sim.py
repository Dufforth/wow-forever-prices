"""World buffs per character, in the Alts rested table (no new section).

    python tests/addon/world_buffs_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(os.path.dirname(HERE)), "addon", "DufforthTweaksHelper")

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute("""
NOW, ALL, COMBAT, GT = 1000000, {}, false, 5000
AURAS, SECRET = {}, {}
time = function() return NOW end
GetTime = function() return GT end
InCombatLockdown = function() return COMBAT end
local function widget(kind, parent)
  local w = { kind = kind, parent = parent, text = "", shown = true, x = 0, y = 0, scripts = {} }
  ALL[#ALL + 1] = w
  return setmetatable(w, { __index = function(_, k)
    if k == "SetText" then return function(s, t) s.text = t or "" end end
    if k == "SetPoint" then return function(s, p, a, b, c, d) if type(a) == "number" then s.x, s.y = a, b else s.x, s.y = c or 0, d or 0 end end end
    if k == "SetScript" then return function(s, e, f) s.scripts[e] = f end end
    if k == "Show" then return function(s) s.shown = true end end
    if k == "Hide" then return function(s) s.shown = false end end
    if k == "IsVisible" or k == "IsShown" then return function(s) return s.shown end end
    if k == "GetHeight" then return function(s) return 430 end end
    if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function(s) return 6 * #s.text end end
    if k == "CreateFontString" or k == "CreateTexture" then return function(s) return widget(k, s) end end
    if k:match("^[A-Z]") then return function() end end
  end })
end
CreateFrame = function(kind, _, parent) return widget(kind, parent) end
UIParent = widget("Frame")
CUR = { guid = "Player-1-000A", name = "Testchar One", class = "MAGE", level = 60 }
UnitGUID = function() return CUR.guid end
UnitName = function() return CUR.name end
UnitClass = function() return CUR.class, CUR.class end
UnitLevel = function() return CUR.level end
GetRealmName = function() return "" end
issecretvalue = function(v) return SECRET[v] == true end
C_UnitAuras = { GetAuraDataByIndex = function(_, i) return AURAS[i] end }
""")
for name in ("Rested.lua", "WorldBuffs.lua"):
    lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
g = lua.globals()
W = g.DufforthTweaksHelperWorldBuffs
failed = []


def check(name, ok, got=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {got}"))
    if not ok:
        failed.append(name)


def aura(**kw):
    base = dict(name="Buff", spellId=1, duration=7200, expirationTime=0, icon=1, isFromPlayerOrPlayerPet=False, sourceUnit=None)
    base.update(kw)
    return base


def put(*auras):
    lua.execute("AURAS = {}")
    for i, a in enumerate(auras, 1):
        lua.execute(f"AURAS[{i}] = {{ name = '{a['name']}', spellId = {a['spellId']}, duration = {a['duration']}, "
                    f"expirationTime = GT + {a['expirationTime']}, icon = {a['icon']}, "
                    f"isFromPlayerOrPlayerPet = {str(a['isFromPlayerOrPlayerPet']).lower()}, "
                    f"sourceUnit = {('nil' if a['sourceUnit'] is None else repr(a['sourceUnit']))} }}")


# what counts as a world buff
world = aura(name="Big Buff", spellId=22888, expirationTime=5400, sourceUnit="npc")
elixir = aura(name="Elixir", spellId=12, expirationTime=3000, isFromPlayerOrPlayerPet=True, sourceUnit="player")
food = aura(name="Well Fed", spellId=13, duration=900, expirationTime=800)
group = aura(name="Group Buff", spellId=14, expirationTime=3000, sourceUnit="party2")
passer = aura(name="Arcane Intellect", spellId=1460, expirationTime=3000)
put(world, elixir, food, group, passer)
got = [b.name for b in W.Read().values()]
check("only the listed world buff counted; elixir, food, group and a passer's buff not", got == ["Big Buff"], got)
check("fields the game filled in are saved", W.Store().fields.source and W.Store().fields.expiration)
lua.execute("COMBAT = true")
check("in combat the auras are not read", W.Read() is None)
lua.execute("COMBAT = false; SECRET = { [22888] = true }")
check("a secret spell id is not guessed", len(W.Read()) == 0)
lua.execute("SECRET = {}")

# character A (60) logs in with two buffs and logs out; character B (below 60) is playing
put(world, aura(name="Second Buff", spellId=16609, expirationTime=4000, sourceUnit="npc"))
W.OnLogin(g.NOW)
check("login saves the buffs; the aura events may save from now on", W.ready is True and len(W.For("Player-1-000A", g.NOW)) == 2)
lua.execute("NOW = NOW + 600")
W.Logout(g.NOW)
rec = W.Store().chars["Player-1-000A"]
check("logout freezes the time left", rec.live is False and abs(rec.buffs[1].left - 4800) < 1, rec.buffs[1].left)
lua.execute("""
CUR = { guid = "Player-1-000B", name = "Testchar Two", class = "WARRIOR", level = 30 }
UnitXP = function() return 100 end; UnitXPMax = function() return 1000 end
GetXPExhaustion = function() return 500 end; IsResting = function() return true end
DufforthTweaksHelperRested.Store().chars["Player-1-000C"] = { name = "Testchar Three", level = 20, cur = 10, max = 900, rested = 0, resting = false, at = NOW, class = "ROGUE" }
""")
put()
W.OnLogin(g.NOW)
R = g.DufforthTweaksHelperRested
rows = {r.name: r for r in R.TableRows(R.Store(), "Player-1-000B", g.NOW).values()}
check("the level-60 character with buffs has a row, flagged max", "Testchar One" in rows and rows["Testchar One"].maxed)
check("rested cell of a max row says max", "max" in R.Cells(rows["Testchar One"]).rested, R.Cells(rows["Testchar One"]).rested)
check("characters without buffs get no buff rows", len(W.For("Player-1-000C", g.NOW)) == 0 and "Testchar Two" in rows)
tip = R.RowTip(rows["Testchar One"])
check("row hover stays short: buffs have their own hover in the Buffs column", "Big Buff" not in tip and "none at max level" in tip, tip)
names = [b.name for b in W.For("Player-1-000A", g.NOW).values()]
check("the buff list (shown in the Buffs column) names both buffs", "Big Buff" in names and "Second Buff" in names, names)
lua.execute("DufforthTweaksHelperWorldBuffs.Store().chars['Player-1-000A'].buffs[3] = { id = 1460, name = 'Arcane Intellect', left = 3000 }")
check("an already saved class buff is not shown", len(W.For('Player-1-000A', g.NOW)) == 2)
lua.execute("DufforthTweaksHelperWorldBuffs.Store().chars['Player-1-000A'].buffs[3] = nil")

# timer rule: frozen while logged out, running only while logged in, reset on a new buff
before = W.For("Player-1-000A", g.NOW)
lua.execute("NOW = NOW + 7200")
after = W.For("Player-1-000A", g.NOW)
check("logged out: the time stays frozen however long it is away", len(after) == 2 and after[1].mode == "frozen" and abs(after[1].left - before[1].left) < 1, [b.left for b in after.values()])
lua.execute("CUR = { guid = 'Player-1-000A', name = 'Testchar One', class = 'MAGE', level = 60 }")
put(world, aura(name="Second Buff", spellId=16609, expirationTime=4000, sourceUnit="npc"))
W.OnLogin(g.NOW)
live = W.For("Player-1-000A", g.NOW)
check("logged in: the time runs", live[1].mode == "live", live[1].mode)
lua.execute("NOW = NOW + 300")
later = W.For("Player-1-000A", g.NOW)
check("logged in: 300 s later it shows 300 s less", abs((live[1].left - later[1].left) - 300) < 1, (live[1].left, later[1].left))
put(aura(name="Big Buff", spellId=22888, expirationTime=7200 + 0, duration=7200, sourceUnit="npc"))
W.Update(W.Read(), g.NOW)
reset = W.For("Player-1-000A", g.NOW)
check("a buff received again starts over, the one not seen is dropped", len(reset) == 1 and reset[1].left > later[1].left, [b.left for b in reset.values()])
lua.execute("NOW = NOW + 9000")
check("an expired current buff is dropped", len(W.For("Player-1-000A", g.NOW)) == 0)
sys.exit(1 if failed else 0)
