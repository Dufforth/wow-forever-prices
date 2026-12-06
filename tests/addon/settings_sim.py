"""Runs the Settings tab and the tab order outside the game (user, 2026-12-06): the Grind, Mining, Money and Pet
tabs are gone; Settings holds the on/off switches, the look and the logs; the tabs can be moved and the order is kept.

    python tests/addon/settings_sim.py
"""
import os
import sys

import lupa.lua51 as L
from parts import expand

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(os.path.dirname(HERE)), "addon", "DufforthTweaksHelper")
_src = open(os.path.join(HERE, "menu_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "menu_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
lua.execute("GetRealmName = function() return 'Realm 4' end; UnitFactionGroup = function() return 'Horde' end")
lua.execute("CLASS = 'WARRIOR'; UnitClass = function() return CLASS:sub(1, 1) .. CLASS:sub(2):lower(), CLASS end; UnitLevel = function() return 30 end")
for name in expand(("Core.lua", "Settings.lua", "Disenchant.lua", "AutoDisenchant.lua", "Crafting.lua", "Leveling.lua", "Warrior.lua",
                    "Hunter.lua", "Paladin.lua", "ConsumablesData.lua", "Consumables.lua", "GearData.lua", "Gear.lua", "LevelLog.lua",
                    "Rested.lua", "Cooldowns.lua", "Auctions.lua", "MenuKit.lua", "MenuDisenchant.lua", "MenuMacros.lua", "MenuClass.lua",
                    "MenuSettings.lua", "MenuMinimap.lua", "Menu.lua")):
    lua.execute(source(name))
g = lua.globals()
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def ev(code):
    return lua.eval(code)


def tbl(lst):
    return lua.table_from(lst)


def order(all_tabs):
    return list(g.DufforthTweaksHelperSettings.Order(tbl(all_tabs)).values())


ALL = ["Disenchant", "Professions", "Zone", "Fishing", "Alts", "Class", "Settings"]
DEFAULT = ["Alts", "Class", "Professions", "Disenchant", "Zone", "Fishing", "Settings"]
S = g.DufforthTweaksHelperSettings

# ---- The tab order: logic ----
check("order: default is Alts, class, Professions, the rest, Settings last", order(ALL) == DEFAULT, order(ALL))
check("order: a tab that does not exist is not listed (no Fishing skill)", order([t for t in ALL if t != "Fishing"]) == [t for t in DEFAULT if t != "Fishing"])
check("order: nothing saved yet", ev("DufforthTweaksHelperDB.settings.tabOrder") is None)
check("order: Class moves down one place", S.Move("Class", 1, tbl(ALL)) is True and order(ALL)[:3] == ["Alts", "Professions", "Class"], order(ALL))
check("order: the move is saved in the account's saved variables", ev("#DufforthTweaksHelperDB.settings.tabOrder") == 6)
check("order: the top tab cannot move up", S.Move("Alts", -1, tbl(ALL)) is False)
check("order: the last tab cannot move down, Settings cannot move", S.Move("Fishing", 1, tbl(ALL)) is False and S.Move("Settings", -1, tbl(ALL)) is False)
check("order: Settings stays last", order(ALL)[-1] == "Settings")
lua.execute("DufforthTweaksHelperDB.settings.tabOrder = { 'Settings', 'Zone', 'Alts' }")
check("order: a saved order wins over the default; unknown names are skipped; the rest follow; Settings last",
      order(ALL) == ["Zone", "Alts", "Class", "Professions", "Disenchant", "Fishing", "Settings"], order(ALL))
S.Reset()
check("order: Reset order brings the default back", order(ALL) == DEFAULT and ev("DufforthTweaksHelperDB.settings.tabOrder") is None)

# ---- The window ----
lua.execute("""
function UNDER(root, out)
  out = out or {}
  for _, c in ipairs(rawget(root, "children") or {}) do out[#out + 1] = c; UNDER(c, out) end
  return out
end
""")
rawget_tab = lua.eval("function(f) return rawget(f, 'isTab') end")
loader = lua.eval("function() for i = #ALL, 1, -1 do local f = ALL[i]; if rawget(f, 'name') == nil and f.events.PLAYER_LOGIN then return f end end end")()
loader.scripts.OnEvent(loader, "PLAYER_LOGIN")


def tabs():
    shown = [f for f in g.ALL.values() if f.kind == "Button" and rawget_tab(f) and f.shown]
    return [f.text for f in sorted(shown, key=lambda f: f.point[4])]


g.DufforthTweaksHelperMenu_Toggle("zone")
check("window: tabs left to right in the default order, no Grind, Mining, Money", tabs() == ["Alts", "Warrior", "Professions", "Disenchant", "Zone", "Settings"], tabs())
check("window: it opens on a saved tab as before", g.DufforthTweaksHelperDB.menuTab == "Zone")
lua.execute("DufforthTweaksHelperDB.menuTab = 'Grind'")
g.DufforthTweaksHelperMenu_ApplySize(521, 520); g.DufforthTweaksHelperMenu_ApplySize(520, 520)
check("window: a saved Grind, Mining or Money tab opens the first tab instead", g.DufforthTweaksHelperDB.menuTab == "Alts", g.DufforthTweaksHelperDB.menuTab)
for old in ("grind", "mining", "money", "pets"):
    g.DufforthTweaksHelperMenu_Toggle(old)
check("window: the old slash tabs just open the window", g.DufforthTweaksHelperMenu.shown is True)
check("window: no Pets view for a hunter's class tab", "pets" not in list(g.DufforthTweaksHelperMenuKit.classViews.keys()))

g.DufforthTweaksHelperMenu_Toggle("settings")
check("/dth settings opens the Settings tab", g.DufforthTweaksHelperDB.menuTab == "Settings")
buttons = lambda text: [f for f in g.ALL.values() if f.kind == "Button" and not rawget_tab(f) and f.text == text]
for view in ("Features", "Look", "Tabs", "Logs"):
    check(f"Settings has a {view} view", len(buttons(view)) >= 1)

# ---- Tabs view: arrows, hide, reset ----
downs, ups = buttons("Down")[-7:], buttons("Up")[-7:]
check("Tabs view: one Up and Down pair per tab", len(downs) == 7 and len(ups) == 7, (len(downs), len(ups)))
downs[0].scripts.OnClick(downs[0])  # Alts down
check("Tabs view: Down moves the tab on the tab bar", tabs() == ["Warrior", "Alts", "Professions", "Disenchant", "Zone", "Settings"], tabs())
check("Tabs view: and the order is saved", ev("DufforthTweaksHelperDB.settings.tabOrder[1]") == "Class" and ev("DufforthTweaksHelperDB.settings.tabOrder[2]") == "Alts")
ups[3].scripts.OnClick(ups[3])  # row 4 (Disenchant) up
check("Tabs view: Up moves a tab", tabs() == ["Warrior", "Alts", "Disenchant", "Professions", "Zone", "Settings"], tabs())
g.DufforthTweaksHelperMenu_ApplySize(540, 520)  # pages rebuilt, as after a resize
check("Tabs view: the order survives the pages being rebuilt", tabs() == ["Warrior", "Alts", "Disenchant", "Professions", "Zone", "Settings"], tabs())
lua.execute("""
function RESETBTN() for i = #ALL, 1, -1 do local f = ALL[i]; if f.kind == "Button" and f.text == "Reset order" then return f end end end
""")
rb = g.RESETBTN()
rb.scripts.OnClick(rb)
check("Tabs view: Reset order puts the default back", tabs() == ["Alts", "Warrior", "Professions", "Disenchant", "Zone", "Settings"] and g.DufforthTweaksHelperDB.settings.tabOrder is None, tabs())

items = list(g.ALL.values())


def box_for(label_text):
    for i in range(len(items) - 1, -1, -1):
        f = items[i]
        if f.kind == "FontString" and f.text == label_text:
            for j in range(i - 1, -1, -1):
                if items[j].kind == "CheckButton":
                    return items[j]
    return None


def click(box, on):
    box.checked = on
    box.scripts.OnClick(box)


zone_box = box_for("Zone")
click(zone_box, False)
check("Tabs view: unticking Zone hides its tab", "Zone" not in tabs() and tabs()[-1] == "Settings", tabs())
check("Tabs view: and is saved account-wide", g.DufforthTweaksHelperDB.settings.off["tab:Zone"] is True)
click(box_for("Zone"), True)
check("Tabs view: ticking brings it back", "Zone" in tabs())
check("Tabs view: Settings can't be hidden", box_for("Settings (always last)").enabled is False if box_for("Settings (always last)") else False)
lua.execute("DufforthTweaksHelperDB.menuTab = 'Zone'")
click(box_for("Zone"), False)
check("hiding the open tab moves to the first tab", g.DufforthTweaksHelperDB.menuTab == "Alts", g.DufforthTweaksHelperDB.menuTab)
click(box_for("Zone"), True)

# ---- Features: the switches really switch things off ----
labels = [f.text for f in g.ALL.values() if f.kind == "FontString" and isinstance(f.text, str)]
for want in ("Map pins and route lines", "Leveling guide", "Auction expiry alerts (Alts)", "Profession cooldown alerts",
             "One-button helper"):
    check(f"Features: a switch for {want}", want in labels)

# auction alerts
row = lua.table_from({"expired": 1, "ended": 0, "money": 0, "soon": 0, "up": 1})
A = g.DufforthTweaksHelperAuctions
check("auction alerts on: a character with expired auctions is flagged", A.Waiting(row) is True)
click(box_for("Auction expiry alerts (Alts)"), False)
check("auction alerts off: nothing is flagged, nobody is moved to the top", A.Waiting(row) is False and g.DufforthTweaksHelperDB.settings.off.auctionAlerts is True)
click(box_for("Auction expiry alerts (Alts)"), True)
check("auction alerts back on", A.Waiting(row) is True)

# cooldown alerts
lua.execute("""
SHOWN_NOTICES = 0
local C = DufforthTweaksHelperCooldowns
C.Pending = function() return { { entry = {}, char = "Testchar", what = "Transmute", key = "transmute" } } end
C.ShowNotice = function() SHOWN_NOTICES = SHOWN_NOTICES + 1 end
""")
g.DufforthTweaksHelperCooldowns.Check()
check("cooldown alerts on: the notice shows", g.SHOWN_NOTICES == 1)
click(box_for("Profession cooldown alerts"), False)
g.DufforthTweaksHelperCooldowns.Check()
check("cooldown alerts off: no notice", g.SHOWN_NOTICES == 1)
click(box_for("Profession cooldown alerts"), True)
g.DufforthTweaksHelperCooldowns.Check()
check("cooldown alerts back on", g.SHOWN_NOTICES == 2)

# One-button helper: one row for every class (user, 2026-12-06: "i dont want features for specific class only")
labels = [rawtext for rawtext in lua.eval("(function() local o = {} for _, f in ipairs(ALL) do local t = rawget(f, 'text'); if type(t) == 'string' then o[#o + 1] = t end end return o end)()").values()]
check("Features: no per-class helper rows", not any(t.endswith("macro helper") for t in labels), [t for t in labels if "helper" in t])
for token, glob in (("HUNTER", "DufforthTweaksHelperHunter"), ("PALADIN", "DufforthTweaksHelperPaladin"), ("WARRIOR", "DufforthTweaksHelperWarrior")):
    lua.execute(f"CLASS = '{token}'")
    click(box_for("One-button helper"), False)
    check(f"{token.title()}: the one switch off is saved", ev("DufforthTweaksHelperOneButton.DB().enabled") is False)
    lua.execute(f"{glob}.state.pending = false; pcall({glob}.Update)")
    check(f"{token.title()}: off, its rules don't write the macro", ev(f"{glob}.state.status") == "Off.", ev(f"tostring({glob}.state.status)"))
    click(box_for("One-button helper"), True)
    check(f"{token.title()}: on again", ev("DufforthTweaksHelperOneButton.DB().enabled") is True)
lua.execute("CLASS = 'WARRIOR'")

# ---- Look ----
lua.execute("""
local m = DufforthTweaksHelperMenu
m.SetScale = function(self, s) self.scaleSet = s end
m.SetBackdropColor = function(self, r, g, b, a) self.alphaSet = a end
""")
menu = g.DufforthTweaksHelperMenu
K = g.DufforthTweaksHelperMenuKit
S.Set("scale", 0.8); S.Set("alpha", 0.6)
K.ApplyVisual()
check("look: window scale", abs(menu.scaleSet - 0.8) < 1e-9, menu.scaleSet)
check("look: transparency", abs(menu.alphaSet - 0.6) < 1e-9, menu.alphaSet)
S.Set("scale", 9); S.Set("alpha", 0)
K.ApplyVisual()
check("look: out-of-range values are held to the limits", menu.scaleSet == 1.4 and menu.alphaSet == 0.4, (menu.scaleSet, menu.alphaSet))
lua.execute("""
local function fs(size) local f = { size = size, GetFont = function(self) return "Fonts\\\\FRIZQT__.TTF", self.size, "" end }
  f.SetFont = function(self, font, s) self.size = s end; return f end
FAKE_A, FAKE_B = fs(12), fs(10)
FAKE_ROOT = { GetRegions = function() return FAKE_A end, GetChildren = function() return { GetRegions = function() return FAKE_B end, GetChildren = function() end } end }
""")
K.ApplyFont(g.FAKE_ROOT, 2)
check("look: text size +2 grows every font string", g.FAKE_A.size == 14 and g.FAKE_B.size == 12, (g.FAKE_A.size, g.FAKE_B.size))
K.ApplyFont(g.FAKE_ROOT, 2)
check("look: applying again does not add up", g.FAKE_A.size == 14)
K.ApplyFont(g.FAKE_ROOT, -1)
check("look: and back from its own base size", g.FAKE_A.size == 11 and g.FAKE_B.size == 9, (g.FAKE_A.size, g.FAKE_B.size))
K.ApplyFont(g.FAKE_ROOT, 0)
check("look: 0 is the normal size again", g.FAKE_A.size == 12 and g.FAKE_B.size == 10)
S.Set("scale", 1); S.Set("alpha", 0.97); S.Set("fontDelta", 0)

tex = lua.eval("(function() local t = { Hide = function(self) self.hidden = true end, Show = function(self) self.hidden = false end, SetTexture = function() end, SetTexCoord = function() end }; return t end)()")
R = g.DufforthTweaksHelperRested
R.SetClassIcon(tex, "DRUID")
check("icons on: the class icon shows", tex.hidden is False)
click(box_for("Show icons"), False)
R.SetClassIcon(tex, "DRUID")
check("icons off: the class icon is hidden", tex.hidden is True)
click(box_for("Show icons"), True)

# ---- Logs ----
texts = [f.text for f in g.ALL.values() if isinstance(f.text, str)]
check("logs: the leveling log is in Settings", any("Log my leveling" in t for t in texts) and any("analyze_leveling_log.py" in t for t in texts))
check("logs: no Log view on the class tab any more", not any(f.kind == "Button" and f.text == "Log" for f in g.ALL.values()))
check("logs: no per-class fight-log switch (the gameplay log covers every class)", not any(t == "Log my fights" for t in texts))
lua.execute("""
GL_PARENT, GL_SELF = nil, nil
DufforthTweaksHelper.GameplayLog = { BuildPanel = function(self, parent) GL_SELF = self; GL_PARENT = parent end }
""")
g.DufforthTweaksHelperMenu_ApplySize(560, 520)  # pages rebuilt
check("logs: the gameplay log's BuildPanel is called with the Settings container, as a method", g.GL_PARENT is not None and g.GL_SELF is not None
      and ev("rawequal(GL_PARENT, DufforthTweaksHelperMenuKit.logHost)"))
lua.execute("DufforthTweaksHelper.GameplayLog = { BuildPanel = function() error('boom') end }")
g.DufforthTweaksHelperMenu_ApplySize(580, 520)
check("logs: an error in the gameplay log shows in its container and the window still works", any(isinstance(f.text, str) and "gameplay log hit an error" in f.text for f in g.ALL.values()))
lua.execute("DufforthTweaksHelper.GameplayLog = nil")

# ---- Sections other modules add ----
lua.execute("""
SEC_PARENT, SV_SELF = nil, nil
EXTRA_OK = DufforthTweaksHelper.Settings:Register("Extra", function(parent) SEC_PARENT = parent end)
DOT_OK = DufforthTweaksHelperSettings.Register("Dot form", function(parent) DOT_PARENT = parent end)
BAD_OK = DufforthTweaksHelperSettings.Register("Bad", function(parent) error("boom") end)
REJECTED = DufforthTweaksHelperSettings.Register("", "nope")
DufforthTweaksHelper.SpellValues = { BuildSettings = function(self, parent) SV_SELF = self; SV_PARENT = parent end }
""")
check("API: DufforthTweaksHelper.Settings:Register and the dot form accept a section; a bad call is refused",
      g.EXTRA_OK is True and g.DOT_OK is True and g.REJECTED is False)
g.DufforthTweaksHelperMenu_ApplySize(600, 520)  # pages rebuilt
labels = [f.text for f in g.ALL.values() if f.kind == "Button" and not rawget_tab(f) and isinstance(f.text, str)]
check("API: each registered section has its own button next to the built-in views", all(n in labels for n in ("Extra", "Dot form", "Bad", "Spell values")), labels[-12:])
check("API: the builder gets a frame to fill", g.SEC_PARENT is not None and g.DOT_PARENT is not None)
check("API: SpellValues:BuildSettings is called as a method with its own frame", g.SV_SELF is not None and g.SV_PARENT is not None)
check("API: a section that errors shows the error in its view and the rest still build",
      any(isinstance(f.text, str) and "hit an error while opening" in f.text for f in g.ALL.values()) and g.SV_PARENT is not None)
count = lambda: len([f for f in g.ALL.values() if f.kind == "Button" and not rawget_tab(f) and f.text == "Spell values"])
before = count()
lua.execute("DufforthTweaksHelper.SpellValues = nil")
g.DufforthTweaksHelperMenu_ApplySize(620, 520)
check("API: without SpellValues no Spell values section is built", count() == before)

# ---- Gone from the files ----
src = source("Menu.lua")
check("Menu.lua builds no Grind, Mining or Money page", all(f'{n} = function(page)' not in src for n in ("Grind", "Mining", "Money")))
check("the Pets view is gone from the class tab", 'key = "pets"' not in source("MenuClass.lua"))
check("Settings.lua and MenuSettings.lua are in the toc", "Settings.lua" in source("DufforthTweaksHelper.toc") and "MenuSettings.lua" in source("DufforthTweaksHelper.toc"))

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
