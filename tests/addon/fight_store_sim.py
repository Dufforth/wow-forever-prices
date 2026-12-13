"""Saved fight logs outside the game: at login the classes you do not play are stored as one text each and the
class you play is read back into tables, with every fight kept (user, 2026-12-11: "Yes, fix them" to the memory use).

    python tests/addon/fight_store_sim.py
"""
import os
import sys

import lupa.lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def runtime(mock=""):
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(mock)
    lua.execute(open(os.path.join(ADDON, "FightStore.lua"), encoding="utf-8").read())
    return lua


BUILD = r"""
-- Five classes, 300 fights each; fights hold text, floats, booleans, nested tables, awkward strings.
function Fight(class, i)
  return { at = 1700000000 + i, character = class .. "-char", zone = 'Zone "' .. i .. "\"\n\\x\0end", level = i % 60,
    seconds = i * 0.1 + 1 / 3, result = (i % 2 == 0) and "win" or "died", group = (i % 3 == 0),
    casts = { "0.5|Spell " .. i .. "|T|1", "1.25|Other|T|0" }, errors = { ["not enough rage"] = i, [7] = 2.5 },
    tries = {}, ["end"] = 1, big = 1e300, tiny = -1e-300, huge = 1/0, negative = -42, list = { {1, 2}, { a = { b = { c = i } } } } }
end
DB = {}
for _, class in ipairs({ "warrior", "druid", "hunter", "paladin", "shaman" }) do
  local o = { fights = {}, macros = { "m1" } }
  for i = 1, 300 do o.fights[i] = Fight(class, i) end
  DB[class] = o
end
DufforthTweaksHelperDB = DB
ORIGINAL = {}
for class, o in pairs(DB) do ORIGINAL[class] = DufforthTweaksHelperFightStore.Deserialize(DufforthTweaksHelperFightStore.Serialize(o.fights)) end
"""

lua = runtime()
lua.execute(BUILD)
S = lua.globals().DufforthTweaksHelperFightStore

# ---- The text form reads back exactly ----
check("text: awkward strings, floats, quotes, newlines, zero bytes and nested tables read back equal",
      lua.eval("DufforthTweaksHelperFightStore.Same(DB.warrior.fights, DufforthTweaksHelperFightStore.Deserialize(DufforthTweaksHelperFightStore.Serialize(DB.warrior.fights)))") is True)
check("text: a different value is not equal (the comparison really compares)",
      lua.eval("(function() local b = DufforthTweaksHelperFightStore.Deserialize(DufforthTweaksHelperFightStore.Serialize(DB.warrior.fights)); b[17].list[2].a.b.c = 'x'; return DufforthTweaksHelperFightStore.Same(DB.warrior.fights, b) end)()") is False)

# ---- Login as a warrior: the others go cold, nothing is lost ----
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
check("warrior played: its fights stay tables", lua.eval("#DB.warrior.fights") == 300 and lua.eval("DB.warrior.fightsCold") is None)
for c in ("druid", "hunter", "paladin", "shaman"):
    check(f"warrior played: {c} stored as text, count kept", lua.eval(f"#DB.{c}.fights") == 0 and lua.eval(f"DB.{c}.fightsCold.n") == 300
          and lua.eval(f"DB.{c}.fightsCold.v") == 1 and lua.eval(f"type(DB.{c}.fightsCold.s)") == "string")
check("other saved parts of a class (macros) stay as they were", lua.eval("DB.druid.macros[1]") == "m1")
check("the database is marked with its storage version", lua.eval("DB.storeVersion") == 1)

# ---- Running it again changes nothing ----
before = lua.eval("DB.druid.fightsCold.s")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
check("second login as the same class: nothing changes", lua.eval("DB.druid.fightsCold.s") == before and lua.eval("#DB.warrior.fights") == 300)

# ---- Another character of another class: that class thaws, the old one goes cold; every fight identical ----
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'hunter')")
check("hunter played: hunter fights are tables again, all 300, identical to before",
      lua.eval("#DB.hunter.fights") == 300 and lua.eval("DB.hunter.fightsCold") is None
      and lua.eval("DufforthTweaksHelperFightStore.Same(DB.hunter.fights, ORIGINAL.hunter)") is True)
check("hunter played: warrior is now text with all 300 fights", lua.eval("#DB.warrior.fights") == 0 and lua.eval("DB.warrior.fightsCold.n") == 300)
lua.execute("DufforthTweaksHelperFightStore.ThawAll(DB)")
check("everything thawed (the analysis scripts): every class's 300 fights equal the originals",
      all(lua.eval(f"#DB.{c}.fights") == 300 and lua.eval(f"DufforthTweaksHelperFightStore.Same(DB.{c}.fights, ORIGINAL.{c})") is True
          for c in ("warrior", "druid", "hunter", "paladin", "shaman")))

# ---- A fight added while a class is warm, then the class is stored and read back: order and count kept ----
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'druid')")
lua.execute("DB.druid.fights[#DB.druid.fights + 1] = { at = 5, zone = 'new' }")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'druid')")
check("a fight added to a played class survives a round trip, last", lua.eval("#DB.druid.fights") == 301 and lua.eval("DB.druid.fights[301].zone") == "new"
      and lua.eval("DB.druid.fights[1].at") == 1700000001)

# ---- Fights logged before the stored ones are read back (login order) come after them ----
lua = runtime()
lua.execute(BUILD)
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
lua.execute("DB.paladin.fights = { { at = 9, zone = 'early' } }; DufforthTweaksHelperFightStore.Upgrade(DB, 'paladin')")
check("a fight written before the thaw is kept after the older ones",
      lua.eval("#DB.paladin.fights") == 301 and lua.eval("DB.paladin.fights[301].zone") == "early" and lua.eval("DB.paladin.fightsCold") is None)

# ---- Fallback: a value that cannot be stored leaves the tables as they are ----
lua = runtime()
lua.execute(BUILD)
lua.execute("DB.druid.fights[10].bad = function() end; DB.shaman.fights[3].nan = 0/0")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
check("a fight with a function in it: that class is not stored, all 300 fights stay tables, the reason is noted",
      lua.eval("#DB.druid.fights") == 300 and lua.eval("DB.druid.fightsCold") is None and lua.eval("DB.druid.coldError") is not None)
check("a fight with a NaN: same", lua.eval("#DB.shaman.fights") == 300 and lua.eval("DB.shaman.fightsCold") is None)
check("the other classes still went cold", lua.eval("DB.hunter.fightsCold.n") == 300 and lua.eval("DB.paladin.fightsCold.n") == 300)

# ---- Fallback: stored text that cannot be read back is kept and not lost ----
lua = runtime()
lua.execute(BUILD)
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior'); DB.hunter.fightsCold.s = DB.hunter.fightsCold.s:sub(1, 500)")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'hunter')")
check("damaged text: not thrown away (still stored), the problem is noted, the game goes on",
      lua.eval("DB.hunter.fightsCold ~= nil") is True and lua.eval("DB.hunter.coldError") is not None and lua.eval("#DB.hunter.fights") == 0)
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior')")
check("damaged text: a class that is not played is not touched either", lua.eval("DB.hunter.fightsCold ~= nil") is True)

# ---- An empty log, no class table, an unknown class ----
lua = runtime()
lua.execute("DB = { warrior = { fights = {} } }; DufforthTweaksHelperDB = DB")
ok = lua.eval("function() return (pcall(DufforthTweaksHelperFightStore.Upgrade, DB, 'priest')) end")()
check("empty logs, missing classes and a class with no log of its own: no error", ok is True and lua.eval("DB.warrior.fightsCold") is None)
check("no database yet: no error", lua.eval("function() return (pcall(DufforthTweaksHelperFightStore.Upgrade, nil, 'warrior')) end")() is True)

# ---- The login event does it with the real player's class ----
lua = runtime("""
local frames = {}
function CreateFrame() local f = { scripts = {} }; function f:RegisterEvent() end; function f:SetScript(k, fn) self.scripts[k] = fn end; frames[#frames + 1] = f; return f end
FRAMES = frames
UnitClass = function() return "Hunter", "HUNTER" end
""")
lua.execute("DufforthTweaksHelperFightStore = nil")
lua.execute(open(os.path.join(ADDON, "FightStore.lua"), encoding="utf-8").read())
lua.execute(BUILD)
lua.execute("FRAMES[#FRAMES].scripts.OnEvent(nil, 'PLAYER_LOGIN')")
check("login event: the class you play (from the game) stays warm, the others go cold",
      lua.eval("#DB.hunter.fights") == 300 and lua.eval("DB.warrior.fightsCold.n") == 300)

# ---- Memory: measured on the fake data (lua 5.1, 64-bit, relative) ----
def mem(lua, expr):
    return lua.eval(f"(function() {expr}; collectgarbage(); collectgarbage(); return collectgarbage('count') end)()")


lua = runtime()
lua.execute(BUILD)
warm = mem(lua, "local _ = 0")
lua.execute("DufforthTweaksHelperFightStore.Upgrade(DB, 'warrior'); ORIGINAL = nil")
cold = mem(lua, "local _ = 0")
check("memory: four of five classes as text uses clearly less memory", cold < warm * 0.6, (round(warm), round(cold)))

print(f"{len(fails)} failed" if fails else "all passed")
sys.exit(1 if fails else 0)
