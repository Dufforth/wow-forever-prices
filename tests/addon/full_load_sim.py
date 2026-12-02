"""Loads every addon file in toc order the way Forever's client does, opens every tab and draws the Leveling plan.

Like the game: registering an unknown event (CRAFT_SHOW) is an error, %d rejects decimals,
and GetProfessions leaves empty slots.

    python tests/addon/full_load_sim.py
"""
import os
import sys
import lupa.lua51 as L
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(REPO, "addon", "DufforthTweaksHelper")
src = open(os.path.join(REPO, "tests", "addon", "menu_sim.py"), encoding="utf-8").read()
mock = src[src.index('MOCK = r"""') + len('MOCK = r"""'):]
mock = mock[:mock.index('"""')]
lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(mock)
PATCH = r'''
GetRealmName = function() return "Forever PvP" end
UnitName = function() return "Duff" end
UnitFactionGroup = function() return "Horde" end
DufforthTweaksHelper = nil
local realCreate = CreateFrame
CreateFrame = function(...)
  local f = realCreate(...)
  local reg = f.RegisterEvent
  f.RegisterEvent = function(self, e)
    if string.sub(e, 1, 6) == "CRAFT_" then error("Attempt to register unknown event \"" .. e .. "\"", 2) end
    return reg(self, e)
  end
  f.IsVisible = function() return true end
  return f
end
local realFormat = string.format
string.format = function(pattern, ...)
  local args, i = { ... }, 0
  for spec in string.gmatch(pattern, "%%[-+ #0]*%d*%.?%d*([%a%%])") do
    if spec ~= "%" then
      i = i + 1
      if spec == "d" and type(args[i]) == "number" and args[i] ~= math.floor(args[i]) then error("number has no integer representation", 2) end
    end
  end
  return realFormat(pattern, ...)
end
PROFS = { [1] = { "Tailoring", nil, 87, 150, 0, 0, 197, 0 }, [5] = { "Cooking", nil, 40, 75, 0, 0, 185, 0 } }
GetProfessions = function() return 1, nil, nil, nil, 5, nil end
GetProfessionInfo = function(i) return unpack(PROFS[i], 1, 8) end
'''
lua.execute(PATCH)
toc = open(os.path.join(ADDON, "DufforthTweaksHelper.toc"), encoding="utf-8").read().splitlines()


def addon_file(name):
    path = os.path.join(ADDON, name)
    if name == "MiningData.lua":  # always the empty list: the real one is local to one PC and not in git
        path = os.path.join(ADDON, "..", "MiningData.stub.lua")
    return open(path, encoding="utf-8").read()


ns = lua.table()
bad = False
for f in [l.strip() for l in toc if l.strip().endswith(".lua")]:
    code = addon_file(f)
    try:
        lua.eval("function(src, name, ns) local fn, err = loadstring(src, name); if not fn then error(err) end; fn('DufforthTweaksHelper', ns) end")(code, f, ns)
    except Exception as e:
        bad = True
        print("LOAD ERROR", f, str(e)[:300])
for tab in ("leveling", "zone", "grind", "fishing", "crafting", "warrior", "disenchant", "leveling"):
    try:
        lua.execute(f'DufforthTweaksHelperMenu_Toggle("{tab}")')
    except Exception as e:
        bad = True
        print("OPEN ERROR", tab, str(e)[:300])
chat = lua.eval('table.concat(CHAT, " / ")')
print("chat:", chat[:400])
lua.execute("DufforthTweaksHelperLeveling.Refresh()")
texts = lua.eval('(function() local o = {} for _, f in ipairs(ALL) do local t = rawget(f, "text"); if t and (string.find(t, "/ 150", 1, true) or string.find(t, "To 150", 1, true) or string.find(t, "error", 1, true) or string.find(t, "crafts", 1, true)) then o[#o+1] = t end end return table.concat(o, " || ") end)()')
print("leveling tab:", texts[:500])
# Grind tab: asks the spec first (Forever doesn't give talents), then lists spots; hover and click work.
grind_ok = True
try:
    lua.execute('DufforthTweaksHelperMenu_Toggle("grind"); DufforthTweaksHelperGrind.Refresh()')
    asking = lua.eval('(function() for _, f in ipairs(ALL) do local t = rawget(f, "text"); if t and string.find(t, "Which spec", 1, true) then return true end end return false end)()')
    lua.execute('DufforthTweaksHelperGrind.ChooseSpec("arms")')
    rows = lua.eval('(function() local n = 0 for _, f in ipairs(ALL) do local t = rawget(f, "text"); if t and string.find(t, "xp/h", 1, true) then n = n + 1 end end return n end)()')
    lua.execute('local p = DufforthTweaksHelperGrind.Player(); local list = DufforthTweaksHelperGrind.List(DufforthTweaksHelperGrindSpots, p, DufforthTweaksHelperGrindItems, {}, "xp"); DufforthTweaksHelperGrind.Tooltip(UIParent, list[1]); DufforthTweaksHelperGrind.PinSpot(list[1])')
    print("grind tab: asked spec", asking, "rows", rows)
    grind_ok = asking is True and rows > 3
except Exception as e:
    grind_ok = False
    print("GRIND ERROR", str(e)[:300])
# Fishing tab: hidden without Fishing, shown and built (key, perks) once Fishing is known.
fish_ok = True
try:
    hidden = lua.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "isTab") and rawget(f, "text") == "Fishing" then return f.shown end end end)()')
    lua.execute('IsPlayerSpell = function(id) return id == 7620 end; DufforthTweaksHelperMenu_Toggle("fishing")')
    shown = lua.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "isTab") and rawget(f, "text") == "Fishing" then return f.shown end end end)()')
    keyrow = lua.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "text") == "Fishing key" then return true end end return false end)()')
    print("fishing tab: hidden without Fishing", hidden is False, "shown with it", shown, "built", keyrow)
    fish_ok = hidden is False and shown is True and keyrow is True and lua.eval("DufforthTweaksHelperDB.menuTab") == "Fishing"
except Exception as e:
    fish_ok = False
    print("FISHING ERROR", str(e)[:300])
# A druid: the Class tab opens on the DTH Druid macro view.
druid_ok = True
try:
    lua2 = L.LuaRuntime(unpack_returned_tuples=True)
    lua2.execute(mock)
    lua2.execute(PATCH)
    lua2.execute('UnitClass = function() return "Druid", "DRUID" end')
    ns2 = lua2.table()
    for f in [l.strip() for l in toc if l.strip().endswith(".lua")]:
        code = addon_file(f)
        lua2.eval("function(src, name, ns) local fn, err = loadstring(src, name); if not fn then error(err) end; fn('DufforthTweaksHelper', ns) end")(code, f, ns2)
    lua2.execute('DufforthTweaksHelperMenu_Toggle("druid")')
    header = lua2.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "text") == "One button for your druid" then return true end end return false end)()')
    view = lua2.eval("DufforthTweaksHelperDB.classView")
    print("druid class tab: macro view", view, "header", header)
    druid_ok = header is True and view == "macro"
except Exception as e:
    druid_ok = False
    print("DRUID ERROR", str(e)[:300])
# A paladin: the Class tab opens on the DTH Paladin macro view.
paladin_ok = True
try:
    lua3 = L.LuaRuntime(unpack_returned_tuples=True)
    lua3.execute(mock)
    lua3.execute(PATCH)
    lua3.execute('UnitClass = function() return "Paladin", "PALADIN" end')
    ns3 = lua3.table()
    for f in [l.strip() for l in toc if l.strip().endswith(".lua")]:
        code = addon_file(f)
        lua3.eval("function(src, name, ns) local fn, err = loadstring(src, name); if not fn then error(err) end; fn('DufforthTweaksHelper', ns) end")(code, f, ns3)
    lua3.execute('DufforthTweaksHelperMenu_Toggle("paladin")')
    header = lua3.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "text") == "One button for your paladin" then return true end end return false end)()')
    view = lua3.eval("DufforthTweaksHelperDB.classView")
    print("paladin class tab: macro view", view, "header", header)
    paladin_ok = header is True and view == "macro"
except Exception as e:
    paladin_ok = False
    print("PALADIN ERROR", str(e)[:300])
# A shaman: the Class tab opens on the DTH Shaman macro view.
shaman_ok = True
try:
    lua4 = L.LuaRuntime(unpack_returned_tuples=True)
    lua4.execute(mock)
    lua4.execute(PATCH)
    lua4.execute('UnitClass = function() return "Shaman", "SHAMAN" end')
    ns4 = lua4.table()
    for f in [l.strip() for l in toc if l.strip().endswith(".lua")]:
        code = addon_file(f)
        lua4.eval("function(src, name, ns) local fn, err = loadstring(src, name); if not fn then error(err) end; fn('DufforthTweaksHelper', ns) end")(code, f, ns4)
    lua4.execute('DufforthTweaksHelperMenu_Toggle("shaman")')
    header = lua4.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "text") == "One button for your shaman" then return true end end return false end)()')
    view = lua4.eval("DufforthTweaksHelperDB.classView")
    print("shaman class tab: macro view", view, "header", header)
    shaman_ok = header is True and view == "macro"
except Exception as e:
    shaman_ok = False
    print("SHAMAN ERROR", str(e)[:300])
# A hunter: the Class tab's macro view shows the DTH Hunter macro.
hunter_ok = True
try:
    lua3 = L.LuaRuntime(unpack_returned_tuples=True)
    lua3.execute(mock)
    lua3.execute(PATCH)
    lua3.execute('UnitClass = function() return "Hunter", "HUNTER" end')
    ns3 = lua3.table()
    for f in [l.strip() for l in toc if l.strip().endswith(".lua")]:
        code = addon_file(f)
        lua3.eval("function(src, name, ns) local fn, err = loadstring(src, name); if not fn then error(err) end; fn('DufforthTweaksHelper', ns) end")(code, f, ns3)
    lua3.execute('DufforthTweaksHelperDB.classView = "macro"; DufforthTweaksHelperMenu_Toggle("class")')
    header = lua3.eval('(function() for _, f in ipairs(ALL) do if rawget(f, "text") == "One button for your hunter" then return true end end return false end)()')
    built = lua3.eval('(function() local s = DufforthTweaksHelperHunter.state; return s.lines and table.concat(s.lines, "\\n") or "" end)()')
    print("hunter class tab: header", header, "macro lines", built.count("\n") + 1 if built else 0)
    hunter_ok = header is True and "/cast !Auto Shot" in built
except Exception as e:
    hunter_ok = False
    print("HUNTER ERROR", str(e)[:300])
ok = not bad and "error" not in texts.lower() and druid_ok and paladin_ok and shaman_ok and hunter_ok and "crafts" in texts and grind_ok and fish_ok
print("all passed" if ok else "FAILED")
sys.exit(0 if ok else 1)
