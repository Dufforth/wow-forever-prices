"""The minimap button (user, 2026-12-06): a real icon, a LibDataBroker + LibDBIcon registration when those libraries
exist (so minimap button collectors recognise it), a tooltip that says how to use it, and a Settings switch.

    python tests/addon/minimap_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "menu_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "menu_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def runtime(libs):
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    for name in ("Locale.lua", "LocaleES.lua"):
        lua.execute(source(name))
    lua.execute(MOCK)
    lua.execute("""
GetRealmName = function() return 'Realm 4' end; UnitFactionGroup = function() return 'Horde' end
UnitClass = function() return 'Warrior', 'WARRIOR' end; UnitLevel = function() return 30 end
DufforthTweaksHelperAutoDE = { Toggle = function() DE_TOGGLED = (DE_TOGGLED or 0) + 1 end }
TIP = {}
GameTooltip.AddLine = function(_, t) TIP[#TIP + 1] = t end
GameTooltip.AddDoubleLine = function(_, a, b) TIP[#TIP + 1] = a .. " " .. b end
""")
    if libs:
        lua.execute("""
BROKER, REG, HIDDEN = {}, {}, {}
local ldb = { NewDataObject = function(_, name, obj) BROKER[name] = obj; return obj end }
local dbi = { Register = function(_, name, obj, saved) REG[name] = { obj = obj, saved = saved } end,
              Hide = function(_, name) HIDDEN[name] = true end, Show = function(_, name) HIDDEN[name] = false end }
LibStub = function(name, silent)
  if name == "LibDataBroker-1.1" then return ldb elseif name == "LibDBIcon-1.0" then return dbi end
  if not silent then error("no " .. name) end
end
""")
    for name in ("Core.lua", "Settings.lua", "MenuKit.lua", "MenuMinimap.lua"):
        lua.execute(source(name))
    return lua


# ---- With the libraries ----
lua = runtime(True)
g = lua.globals()
K = g.DufforthTweaksHelperMenuKit
K.ToggleMenu = lua.eval("function() OPENED = true end")
lua.execute("DufforthTweaksHelperDB.minimap = { angle = 123 }")
K.BuildMinimapButton()
check("libraries: registered with LibDBIcon under the addon's proper name", g.REG["Dufforth Tweaks Helper"] is not None)
obj = g.BROKER["Dufforth Tweaks Helper"]
check("libraries: a launcher with a real game icon, not the question mark", obj.type == "launcher" and "QuestionMark" not in obj.icon and obj.icon.startswith("Interface\\Icons\\"), obj.icon)
check("libraries: the saved angle is used as the button's position", g.REG["Dufforth Tweaks Helper"].saved.minimapPos == 123)
check("libraries: no plain button of ours is made (so collectors don't complain)", g.DufforthTweaksHelperMinimapButton is None)
obj.OnClick(None, "LeftButton")
check("libraries: left-click opens the window", g.OPENED is True)
obj.OnClick(None, "RightButton")
check("libraries: right-click opens the disenchant list", g.DE_TOGGLED == 1)
obj.OnTooltipShow(g.GameTooltip)
tip = " | ".join(str(t) for t in g.TIP.values())
check("tooltip: title is the addon's name", str(g.TIP[1]) == "Dufforth Tweaks Helper", tip)
check("tooltip: says how to use it", "Left-click: open the window" in tip and "Right-click: disenchant list" in tip and "Drag: move this button" in tip, tip)
K.SetMinimapShown(False)
check("Settings: hiding goes through the library and is saved", g.HIDDEN["Dufforth Tweaks Helper"] is True and g.DufforthTweaksHelperDB.minimap.hide is True and K.MinimapShown() is False)
K.SetMinimapShown(True)
check("Settings: showing again", g.HIDDEN["Dufforth Tweaks Helper"] is False and K.MinimapShown() is True)

# ---- Without them: the plain button ----
lua = runtime(False)
g = lua.globals()
K = g.DufforthTweaksHelperMenuKit
K.ToggleMenu = lua.eval("function() OPENED = true end")
K.BuildMinimapButton()
button = g.DufforthTweaksHelperMinimapButton
check("no libraries: the plain button is made and shows", button is not None and button.shown)
button.scripts.OnEnter(button)
tip = " | ".join(str(t) for t in g.TIP.values())
check("no libraries: the same tooltip, title first", str(g.TIP[1]) == "Dufforth Tweaks Helper" and "Right-click: disenchant list" in tip and "Left-click: open the window" in tip, tip)
K.SetMinimapShown(False)
check("no libraries: hiding hides the button and is saved", button.shown is False and g.DufforthTweaksHelperDB.minimap.hide is True)
K.SetMinimapShown(True)
check("no libraries: showing again", button.shown is True)

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
