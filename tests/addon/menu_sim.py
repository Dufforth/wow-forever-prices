"""Runs the disenchant window, its safety checks, the menu and the minimap button outside the game.

    python tests/addon/menu_sim.py
"""
import os
import re
from parts import names, expand
import sys
import lupa.lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")


def source(name):
    return open(os.path.join(ADDON, name), encoding="utf-8").read()


MOCK = r"""
NOW, COMBAT = 1000000, false
CHAT, ALL, NODES = {}, {}, {}
time = function() return NOW end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT+1] = m end }
InCombatLockdown = function() return COMBAT end
UISpecialFrames = {}
tinsert = table.insert
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
GetCursorPosition = function() return 0, 100 end
C_Timer = { After = function(_, f) f() end }
SlashCmdList = {
  DUFFORTHTWEAKSHELPERNODES = function(t) NODES[#NODES+1] = t end,
}
C_Spell = { GetSpellInfo = function() return { name = "Disenchant" } end }

local function object(kind, name)
  local o = { kind = kind, name = name, scripts = {}, attributes = {}, shown = true, enabled = true, events = {}, children = {} }
  function o:GetChildren() return unpack(self.children) end
  function o:SetScript(k, f) self.scripts[k] = f end
  function o:GetScript(k) return self.scripts[k] end
  function o:SetAttribute(k, v) self.attributes[k] = v end
  function o:GetAttribute(k) return self.attributes[k] end
  function o:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  function o:Hide() self.shown = false end
  function o:SetShown(v) if v then self:Show() else self:Hide() end end
  function o:IsShown() return self.shown end
  function o:SetText(t) self.text = t end
  function o:GetText() return self.text end
  function o:SetChecked(v) self.checked = v end
  function o:GetChecked() return self.checked end
  function o:Enable() self.enabled = true end
  function o:Disable() self.enabled = false end
  function o:SetTexture(t) self.texture = t end
  function o:RegisterEvent(e) self.events[e] = true end
  function o:GetWidth() return rawget(self, "width") or 140 end
  function o:GetHeight() return rawget(self, "height") end
  function o:SetWidth(w) self.width = w end
  function o:SetHeight(h) self.height = h end
  function o:SetSize(w, h) self.width, self.height = w, h end
  function o:SetResizeBounds(a, b, c, d) self.bounds = { a, b, c, d } end
  function o:SetBackdrop(b) self.backdrop = b end
  function o:GetEffectiveScale() return 1 end
  function o:GetCenter() return 0, 0 end
  function o:GetLeft() return rawget(self, "left") end
  function o:GetTop() return rawget(self, "top") end
  function o:GetRight() return rawget(self, "right") end
  function o:GetBottom() return rawget(self, "bottom") end
  function o:SetPoint(...) self.point = { ... } end
  function o:CreateFontString() local f = object("FontString"); ALL[#ALL+1] = f; return f end
  function o:CreateTexture() return object("Texture") end
  o.StartMoving, o.StopMovingOrSizing = function() end, function() end
  return setmetatable(o, { __index = function() return function() end end })
end
function CreateFrame(kind, name, parent, template)
  local f = object(kind, name)
  f.template, f.parent = template, parent
  if type(parent) == "table" and type(rawget(parent, "children")) == "table" then table.insert(parent.children, f) end
  if template == "UIPanelButtonTemplate" then f.Left, f.Middle, f.Right = object("Texture"), object("Texture"), object("Texture") end
  if kind ~= "Frame" or name then f.shown = true end
  ALL[#ALL+1] = f
  if name then _G[name] = f end
  return f
end
UIParent, Minimap = object("Frame"), object("Frame")
GameTooltip = object("GameTooltip")

-- Bags: bag 0 holds the items below, slot by slot.
ITEMS = {
  [101] = { "Green Helm", nil, 2, 30, nil, nil, nil, nil, "INVTYPE_HEAD", "helm", 500, 4, nil, 2 },
  [102] = { "Blue Sword", nil, 3, 30, nil, nil, nil, nil, "INVTYPE_WEAPON", "sword", 900, 2, nil, 2 },
  [103] = { "Soulbound Gloves", nil, 2, 30, nil, nil, nil, nil, "INVTYPE_HAND", "gloves", 400, 4, nil, 1 },
  [104] = { "Green Boots", nil, 2, 31, nil, nil, nil, nil, "INVTYPE_FEET", "boots", 600, 4, nil, 2 },
  [105] = { "Linen Cloth", nil, 1, 5, nil, nil, nil, nil, "", "cloth", 13, 7, nil, 0 },
}
C_Item = C_Item or {}; C_Item.GetItemInfo = function(id) local i = ITEMS[id]; if i then return unpack(i, 1, 14) end end
BAG = {
  { itemID = 101, isBound = false, isLocked = false },
  { itemID = 102, isBound = false, isLocked = false },
  { itemID = 103, isBound = true, isLocked = false },
  { itemID = 104, isBound = false, isLocked = false },
  { itemID = 105, isBound = false, isLocked = false },
}
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and #BAG or 0 end,
  GetContainerItemInfo = function(bag, slot) return bag == 0 and BAG[slot] or nil end,
  GetContainerItemEquipmentSetInfo = function(bag, slot) return slot == 4 end,
}
GetProfessions = function() return 1, nil end
GetProfessionInfo = function() return "Enchanting", nil, 100, 300, nil, nil, 333, 0 end
DufforthTweaksHelper = { MarketName = function() return "forever.normal.horde.us" end }
DufforthTweaksHelperPrices = { ["forever.normal.horde.us"] = { [11083] = 1000, [11082] = 4000, [11084] = 6000 } }
DufforthTweaksHelperDB = { nodes = { enabled = true, labels = false, swapEnabled = false, swapSeconds = 4, size = 14, keepMinutes = 30, gatheredMinutes = 60 } }
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
for _loc in ("Locale.lua", "LocaleES.lua"): lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / _loc).read_text(encoding="utf-8"))
lua.execute(MOCK)
rawget_w = None
lua.execute("GetRealmName = function() return 'Realm 4' end; UnitFactionGroup = function() return 'Horde' end")
lua.execute("UnitClass = function() return 'Warrior', 'WARRIOR' end; UnitLevel = function() return 30 end")
for name in expand(("Core.lua", "Settings.lua", "Disenchant.lua", "AutoDisenchant.lua", "Crafting.lua", "Leveling.lua", "Warrior.lua", "ConsumablesData.lua", "Consumables.lua", "GearData.lua", "Gear.lua", "LevelLog.lua", "Rested.lua", "Cooldowns.lua", "MenuKit.lua", "MenuDisenchant.lua", "MenuMacros.lua", "MenuClass.lua", "MenuSettings.lua", "MenuMinimap.lua", "Menu.lua")):
    lua.execute(source(name))
g = lua.globals()
rawget_w = lua.eval("function(f) return rawget(f, 'width') end")
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


AUTO = g.DufforthTweaksHelperAutoDE
opts = AUTO.Options()


def classify(skill=300, **fields):
    item = {"id": 1, "quality": 2, "level": 30, "bindType": 2, "bound": False, "locked": False, "inSet": False}
    item.update(fields)
    result = AUTO.Classify(lua.table_from(item), opts, skill, 5000, 50)
    return result if isinstance(result, tuple) or result is None else (result, None)


check("a plain green BoE is fine", classify() is None)
check("soulbound starts unticked", classify(bound=True) == ("soulbound", None))
check("Bind on Pickup starts unticked", classify(bindType=1)[0] == "not Bind on Equip")
check("blues start unticked by default", classify(quality=3)[0] == "above your quality limit")
check("equipment sets start unticked", classify(inSet=True)[0] == "in an equipment set")
check("worth more on the AH starts unticked (when it sells)", classify(ahPrice=10000, ahSells=True)[0] == "sells for more on the auction house")
check("worth more on the AH but barely sells: no AH reason", classify(ahPrice=10000) is None)
check("vendor pays more starts unticked", classify(sellPrice=6000)[0] == "a vendor pays more")
check("locked items can't be ticked", classify(locked=True) == ("in use", True))
check("a skill the game refused can't be ticked", classify(skill=40) == ("the game refused this at skill 49", True))
check("no Enchanting can't be ticked", classify(skill=False) == ("you don't have Enchanting", True))
opts.keep[1] = True
check("keep list starts unticked", classify()[0] == "on your keep list")
opts.keep[1] = None
opts.maxLevel = 25
check("item level limit", classify()[0] == "above your item level limit")
opts.maxLevel = 0

rows = AUTO.Rows()
names = [rows[i].item.name for i in range(1, len(rows) + 1)]
check("every disenchantable item is listed, cloth is not", names == ["Green Helm", "Blue Sword", "Soulbound Gloves"])
check("an item in an equipment set is not listed at all (user, 2026-12-06)", "Green Boots" not in names)
check("only the safe one starts ticked", [bool(AUTO.IsSelected(rows[i])) for i in range(1, len(rows) + 1)] == [True, False, False])

AUTO.Toggle()
frame, button = g.DufforthTweaksHelperDEFrame, g.DufforthTweaksHelperDEButton
check("the button disenchants the helm in bag 0 slot 1",
      button.attributes["type"] == "spell" and button.attributes["spell"] == "Disenchant" and button.attributes["target-bag"] == 0 and button.attributes["target-slot"] == 1)
check("the button counts ticked items", button.text == "Disenchant next (1)")
lines = lua.eval("function() local out = {} for i = 1, #ALL do local f = ALL[i]; if f.kind == 'CheckButton' and f.point and rawget(f, 'point') then out[#out+1] = f end end return out end")()
checks = [lines[i] for i in range(1, len(lines) + 1)]
check("rows show a short coloured verdict for unticked items", "|cff999999Skip|r" in [str(f.text) for f in g.ALL.values() if f.kind == "FontString"])
sword_box = checks[1]
sword_box.checked = True
sword_box.scripts.OnClick(sword_box)
check("ticking the sword adds it", button.text == "Disenchant next (2)")
helm_box = checks[0]
helm_box.checked = False
helm_box.scripts.OnClick(helm_box)
check("unticking the helm moves the button to the sword", button.attributes["target-slot"] == 2 and button.text == "Disenchant next (1)")
AUTO.SetAll(False)
check("untick all leaves nothing to cast", button.attributes["type"] is None and button.enabled is False)
AUTO.SetAll(True)
check("tick all selects every allowed item", button.text == "Disenchant next (3)")
status = str(frame.status.text)
check("status: ticked count, materials value and time", "3 of 3 ticked: about" in status and "of materials, about" in status and "\u00b7" not in status)
S = AUTO.Summary(AUTO.Rows(), AUTO.IsSelected, 4.5, "x", lua.table_from({}))
check("totals: time is the ticked count times the seconds each", S.count == 3 and S.seconds == 13.5)
mats = [S.mats[i] for i in range(1, len(S.mats) + 1)]
check("totals: expected materials add up per material", len(mats) > 0 and all(m.amount > 0 for m in mats))
check("totals: no price means no value, not zero", all(m.value is None for m in mats))
prices = lua.table_from({"x": lua.table_from({m.id: 100 for m in mats})})
S2 = AUTO.Summary(AUTO.Rows(), AUTO.IsSelected, 4.5, "x", prices)
check("totals: each material is valued after the 5% cut", all(abs(S2.mats[i].value - S2.mats[i].amount * 95) < 1e-6 for i in range(1, len(S2.mats) + 1)))
AUTO.SetAll(False)
S3 = AUTO.Summary(AUTO.Rows(), AUTO.IsSelected, 4.5, "x", prices)
check("totals: nothing ticked, nothing to do", S3.count == 0 and S3.seconds == 0)
AUTO.SetAll(True)
AUTO.LearnPace(100); AUTO.LearnPace(103)
check("pace: learned from two disenchants in a row", abs(AUTO.SecondsPerDE() - (0.7 * 4.5 + 0.3 * 3)) < 1e-9)
AUTO.LearnPace(200)
check("pace: a long pause isn't counted", abs(AUTO.SecondsPerDE() - (0.7 * 4.5 + 0.3 * 3)) < 1e-9)
g.COMBAT = True
frame.status.text = ""
AUTO.Refresh()
check("nothing changes in combat", frame.status.text == "Paused in combat.")
frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
check("the window hides when combat starts", frame.shown is False)
g.COMBAT = False

# Menu and minimap button.
loader = lua.eval("function() for i = #ALL, 1, -1 do local f = ALL[i]; if rawget(f, 'name') == nil and f.events.PLAYER_LOGIN then return f end end end")()
loader.scripts.OnEvent(loader, "PLAYER_LOGIN")
mini = g.DufforthTweaksHelperMinimapButton
check("minimap button exists and shows", mini is not None and mini.shown)
# The guide is minimized: a left-click still opens the window (user: "when click in the menu icon i should be opening
# the app windows not maximazing the leveling windows"); the guide comes back from its own round icon.
lua.execute("""
GUIDE_OPENED = false
DufforthTweaksHelperGuideUI = { Hidden = function() return true end, SetCollapsed = function(on) if not on then GUIDE_OPENED = true end end }
DufforthTweaksHelperDB.guide = { collapsed = true }
TIP_LINES = {}
GameTooltip.AddLine = function(_, t) TIP_LINES[#TIP_LINES + 1] = t end
""")
mini.scripts.OnClick(mini, "LeftButton")
menu = g.DufforthTweaksHelperMenu
check("left-click opens the menu", menu is not None and menu.shown)
check("left-click with the guide minimized opens the window, not the guide (user)", g.GUIDE_OPENED is False)
mini.scripts.OnEnter(mini)
tip = " ".join(str(t) for t in g.TIP_LINES.values())
check("the minimap tooltip says left-click opens the window", "Left-click: open the window" in tip, tip)
check("the minimap tooltip says where the minimized guide is", "round guide icon" in tip, tip)
lua.execute("DufforthTweaksHelperGuideUI = nil; DufforthTweaksHelperDB.guide = nil")
def tabs():
    shown = [f for f in g.ALL.values() if f.kind == "Button" and rawget_tab(f) and f.shown]
    return [f.text for f in sorted(shown, key=lambda f: f.point[4])]  # left to right, as drawn
rawget_tab = lua.eval("function(f) return rawget(f, 'isTab') end")
check("redesign: flat dark window like the guide, not the game's dialog frame (user)",
      menu.template == "BackdropTemplate" and menu.backdrop is not None)
check("tabs, left to right: Alts, your class, Professions, then the rest, Settings last; no Grind, Mining, Money, Gather or Crafting tab (user, 2026-12-06)",
      tabs() == ["Alts", "Warrior", "Professions", "Disenchant", "Zone", "Settings"], tabs())
check("rename: no tab called Leveling, it plans professions (user: 'this is not leveling is profesion leveling')",
      "Leveling" not in tabs(), tabs())
g.DufforthTweaksHelperMenu_Toggle("leveling")
check("rename: /dth leveling still opens the Professions tab", g.DufforthTweaksHelperDB.menuTab == "Professions")
g.DufforthTweaksHelperMenu_Toggle("disenchant"); g.DufforthTweaksHelperMenu_Toggle("professions")
check("rename: /dth professions opens it", g.DufforthTweaksHelperDB.menuTab == "Professions")
g.DufforthTweaksHelperDB.menuTab = "Leveling"
g.DufforthTweaksHelperMenu_ApplySize(520, 520)
check("rename: a saved 'Leveling' tab opens as Professions", g.DufforthTweaksHelperDB.menuTab == "Professions")
lua.execute("""
function UNDER(root, out)
  out = out or {}
  for _, c in ipairs(rawget(root, "children") or {}) do out[#out + 1] = c; UNDER(c, out) end
  return out
end
""")
under = list(lua.globals().UNDER(menu).values())
panel_buttons = [f for f in under if f.template == "UIPanelButtonTemplate"]
check("modern look: the game's red panel buttons are flattened in every tab (user: 'looks rusty')",
      len(panel_buttons) > 5 and all(lua.eval("function(f) return rawget(f, 'dthSkin') == true end")(f) and f.Left.shown is False and f.Right.shown is False and f.Middle.shown is False for f in panel_buttons),
      len(panel_buttons))
check("modern look: the window has a slim header line under the tabs and a footer line", lua.eval("function(f) return rawget(f, 'dthHeaderLine') ~= nil and rawget(f, 'dthFooterLine') ~= nil end")(menu))
check("redesign: the window can be made narrower and shorter (user: cannot resize smaller)",
      menu.bounds is not None and menu.bounds[1] <= 440 and menu.bounds[2] <= 320, menu.bounds and list(menu.bounds.values()))
g.DufforthTweaksHelperMenu_Toggle("crafting")
check("/dufforth crafting opens the Disenchant tab on crafting (merged, user)",
      g.DufforthTweaksHelperDB.menuTab == "Disenchant" and g.DufforthTweaksHelperDB.deView == "craft" and menu.shown)
g.DufforthTweaksHelperMenu_Toggle("disenchant")
check("/dufforth disenchant opens the Disenchant tab on its settings", g.DufforthTweaksHelperDB.deView == "settings")
views = [f.text for f in g.ALL.values() if f.kind == "Button" and not rawget_tab(f) and f.text in ("Settings", "Craft to disenchant")]
check("Disenchant tab: buttons for its two views", sorted(views) == ["Craft to disenchant", "Settings"], views)
order = [f.text for f in g.ALL.values() if f.kind == "Button" and not rawget_tab(f) and f.text in ("Settings", "Craft to disenchant")]
check("Disenchant tab: Craft to disenchant comes before Settings (user, 2026-11-15)", order == ["Craft to disenchant", "Settings"], order)
g.DufforthTweaksHelperMenu_Toggle("warrior")
check("/dufforth warrior opens your class's tab on the macro", g.DufforthTweaksHelperDB.menuTab == "Class" and g.DufforthTweaksHelperDB.classView == "macro")
check("the Warrior tab explains how to use it", any(isinstance(f.text, str) and "How to use it" in f.text for f in g.ALL.values()))
g.DufforthTweaksHelperMenu_Toggle("consumables")
check("/dufforth consumables opens the consumables view", g.DufforthTweaksHelperDB.menuTab == "Class" and g.DufforthTweaksHelperDB.classView == "consumables")
check("the consumables view names your class and level", any(isinstance(f.text, str) and "Consumables for your Warrior, level 30" in f.text for f in g.ALL.values()))
switch = [f for f in g.ALL.values() if f.kind == "Button" and f.text == "Macro"]
check("each other view has a Macro button back (Consumables and Gear; Pets and Log left the class tab)", len(switch) == 2)
switch[0].scripts.OnClick(switch[0])
check("clicking Macro shows the macro again", g.DufforthTweaksHelperDB.classView == "macro")
g.DufforthTweaksHelperMenu_Toggle("gear")
check("/dufforth gear opens the Gear view", g.DufforthTweaksHelperDB.menuTab == "Class" and g.DufforthTweaksHelperDB.classView == "gear")
check("the Gear view has its buttons to Consumables and Macro", len([f for f in g.ALL.values() if f.kind == "Button" and f.text == "Gear"]) == 2)
g.DufforthTweaksHelperMenu_Toggle("levellog")
check("/dufforth levellog opens Settings on its Leveling log view (the log moved to Settings, 2026-12-06)", g.DufforthTweaksHelperDB.menuTab == "Settings" and g.DufforthTweaksHelperDB.settingsView == "levellog")
texts = [f.text for f in g.ALL.values() if isinstance(f.text, str)]
check("the Leveling log view has its switch", any("Log my leveling" in t for t in texts))
check("the Leveling log view says what it kept and how to read it", any("of 5000 events kept" in t for t in texts) and any("analyze_leveling_log.py" in t for t in texts))
clear = [f for f in g.ALL.values() if f.kind == "Button" and isinstance(f.text, str) and f.text.startswith("Clear leveling log (")]
check("the Leveling log view has a Clear button with the count", len(clear) == 1, texts[-20:])

# Rested XP of your alts in the main window (user: "where is the track of the experience reste from my alts").
lua.execute("""
DufforthTweaksHelperDB.rested = { chars = {
  ["Player-1-AAA"] = { name = "Testalt", level = 32, max = 54500, rested = 35660, resting = true, at = time() - 3600, class = "DRUID" },
} }
""")
# Its own tab now (user: "i want to see all my alts reste experience amount in a tab").
g.DufforthTweaksHelperMenu_Toggle("rested")
check("/dth rested opens the Alts tab", g.DufforthTweaksHelperDB.menuTab == "Alts")
g.DufforthTweaksHelperMenu_Toggle("disenchant"); g.DufforthTweaksHelperMenu_Toggle("alts")
check("/dth alts opens the Alts tab", g.DufforthTweaksHelperDB.menuTab == "Alts")
shown_now = lua.eval("function(f) local p = f; while p do if rawget(p, 'shown') == false then return false end; p = rawget(p, 'parent') end; return true end")
texts = [f.text for f in g.ALL.values() if isinstance(f.text, str) and shown_now(f)]
check("the Alts tab has the column titles (the sorted one marked)", all(t in texts for t in ("Name", "Lvl", "Rested", "Buffs", "Mail", "Where", "Full in")) and any(t.startswith("|cffffd100Cooldowns") for t in texts),
      [t for t in texts if len(t) < 14][:30])
check("the Alts tab lists the alt by name and level", "Testalt" in texts and "32" in texts, [t for t in texts if "Testalt" in t])
check("the Alts tab shows the alt's rested as % of a level (user, 2026-12-20)", any(re.match(r"[0-9]+%$", t) for t in texts), [t for t in texts if len(t) < 8])
check("the Alts tab has no legend line (the Rested hover says it)", not any("Red: full" in t for t in texts))
rested_btn = [f for f in g.ALL.values() if f.kind == "Button" and f.text == "Rested"]
check("the class tab has no Rested view any more (moved to Alts)", len(rested_btn) == 0, len(rested_btn))

# Interface 4.20: side tabs, Edit mode, folding sections.
move = [f for f in g.ALL.values() if f.kind == "Button" and f.text in ("Move pieces", "Lock pieces")]
check("Edit mode: a Move pieces button", len(move) == 1)
move[0].scripts.OnClick(move[0])
check("Edit mode: one click turns it on", g.DufforthTweaksHelper.EditMode() is True and move[0].text == "Lock pieces")
move[0].scripts.OnClick(move[0])
check("Edit mode: a second click locks again", g.DufforthTweaksHelper.EditMode() is False and move[0].text == "Move pieces")
lua.execute("""
DufforthTweaksHelperPrices["forever.normal.horde.us"] = DufforthTweaksHelperPrices["forever.normal.horde.us"] or {}
for _, r in ipairs(DufforthTweaksHelperConsumableData) do DufforthTweaksHelperPrices["forever.normal.horde.us"][r[1]] = 100 end
DufforthTweaksHelper.MarketName = function() return "forever.normal.horde.us" end
""")
g.DufforthTweaksHelperMenu_Toggle("consumables")
g.DufforthTweaksHelperConsumables.Refresh()
lua.execute("""
function HEADERLINE(start)
  for _, f in ipairs(ALL) do
    local n = rawget(f, "name")
    if f.kind == "Button" and type(n) == "table" and type(rawget(n, "text")) == "string" and string.sub(n.text, 1, #start) == start then return f end
  end
end
""")
def header_line(start):
    return lua.globals().HEADERLINE(start)
food = header_line("|cffffd100Food")
check("sections: a gold title with a minus button when open", food is not None and "MinusButton" in str(food["icon"].texture))
food.scripts.OnClick(food)
folded = header_line("|cffffd100Food")
check("sections: a click folds it, shows a plus button and remembers", g.DufforthTweaksHelperDB.collapsed["cons:food"] is True
      and "PlusButton" in str(folded["icon"].texture))
folded.scripts.OnClick(folded)
check("sections: a second click opens it", g.DufforthTweaksHelperDB.collapsed["cons:food"] is None)
child = None
for f in g.ALL.values():
    if f.kind == "Button" and lua.eval("function(f) local d = rawget(f, 'dthDecor'); return d and d.guide.shown and rawget(f, 'shown') end")(f):
        child = f
        break
check("sections: items under a title are indented with a guide line", child is not None)
# No Enchanting: the Disenchant tab shows only its Settings, for the tooltip advice (user, 2026-11-15: "Yes, settings only").
def first_with_text(text):
    return [f for f in g.ALL.values() if f.text == text and f.kind == "Button" and not rawget_tab(f)][0]  # not the tab of the same name
lua.execute("GetProfessionInfo = function() return 'Herbalism', nil, 100, 300, nil, nil, 182, 0 end")
g.DufforthTweaksHelperDB.deView = "craft"
g.DufforthTweaksHelperMenu_Toggle("disenchant")
check("no Enchanting: the Disenchant tab stays", "Disenchant" in tabs() and g.DufforthTweaksHelperDB.menuTab == "Disenchant", tabs())
g.DufforthTweaksHelperMenu_Toggle("crafting")
check("no gear profession: Craft to disenchant still opens (it uses every saved alt, 2026-12-06)", g.DufforthTweaksHelperDB.deView == "craft"
      and first_with_text("Craft to disenchant").shown is True)
check("no Enchanting: no disenchant list section", first_with_text("Open disenchant list").parent.shown is False)
# A crafter without Enchanting still gets Craft to disenchant: craft and send to a disenchanting alt (user, 2026-11-16).
lua.execute("GetProfessionInfo = function() return 'Tailoring', nil, 100, 300, nil, nil, 197, 0 end")
g.DufforthTweaksHelperDB.deView = "craft"
g.DufforthTweaksHelperMenu_Toggle("leveling"); g.DufforthTweaksHelperMenu_Toggle("disenchant")
g.DufforthTweaksHelperMenu_Toggle("crafting")
check("crafter without Enchanting: Craft to disenchant shows", g.DufforthTweaksHelperDB.deView == "craft"
      and first_with_text("Craft to disenchant").shown is True and first_with_text("Settings").shown is True)
check("crafter without Enchanting: still no disenchant list section", first_with_text("Open disenchant list").parent.shown is False)
lua.execute("GetProfessionInfo = function() return 'Enchanting', nil, 100, 300, nil, nil, 333, 0 end")
g.DufforthTweaksHelperMenu_Toggle("leveling"); g.DufforthTweaksHelperMenu_Toggle("leveling")
check("Enchanting: view buttons and the list section come back", first_with_text("Craft to disenchant").shown is True
      and first_with_text("Open disenchant list").parent.shown is True)
check("Enchanting learned: the tab comes back", "Disenchant" in tabs(), tabs())
check("the minimap button is the round guide icon (user)", 'GuideIcon" -- the round guide icon' in source("MenuMinimap.lua"))


# Find a checkbox by the label next to it: labels are font strings created right after their box.
items = list(g.ALL.values())
def box_for(label_text):
    for i, f in enumerate(items):
        if f.kind == "FontString" and f.text == label_text:
            for j in range(i - 1, -1, -1):
                if items[j].kind == "CheckButton":
                    return items[j]
    return None


check("Gather removed: no herb and ore options (user)", box_for("Swap tracking automatically") is None
      and not any(isinstance(f.text, str) and "Herb and ore" in f.text for f in items))
check("Gather removed: no Nodes.lua in the addon", not os.path.exists(os.path.join(ADDON, "Nodes.lua")))
tips = box_for("Disenchant advice in item tooltips")
tips.checked = False
tips.scripts.OnClick(tips)
check("unticking tooltips turns them off", g.DufforthTweaksHelperDB.showDisenchant is False)
hide = [f for f in items if f.kind == "Button" and f.text == "Minimap button"][0]
hide.scripts.OnClick(hide)
check("the minimap button can be hidden", mini.shown is False and g.DufforthTweaksHelperDB.minimap.hide is True)
check("/dufforth is registered", g.SlashCmdList.DUFFORTHTWEAKSHELPER is not None)
check("the menu has no auction scan section", box_for("Light scan when the auction house opens") is None)
core = lua.eval("function() for i = 1, #ALL do local f = ALL[i]; if f.events.ADDON_LOADED then return f end end end")()
g.DufforthTweaksHelperDB.scans = lua.table_from({"x": 1})
g.DufforthTweaksHelperDB.autoScan = False
core.scripts.OnEvent(core, "ADDON_LOADED", "DufforthTweaksHelper")
check("old scan data is dropped on load", g.DufforthTweaksHelperDB.scans is None and g.DufforthTweaksHelperDB.autoScan is None)
check("market name for a normal Horde realm", g.DufforthTweaksHelper.MarketName() == "forever.normal.horde.us")
# The real MarketName (stubbed above), in its own runtime: the game's ruleset decides, not the realm's name.
import re as _re
core_src = open("addon/DufforthTweaksHelper/Core.lua", encoding="utf-8").read() if os.path.exists("addon/DufforthTweaksHelper/Core.lua") else open(os.path.join(os.path.dirname(__file__), "..", "..", "addon", "DufforthTweaksHelper", "Core.lua"), encoding="utf-8").read()
market = L.LuaRuntime()
market.execute("DufforthTweaksHelper = {}; GetRealmName = function() return 'Realm 4' end; UnitFactionGroup = function() return 'Horde' end")
start = core_src.index("function DufforthTweaksHelper.MarketName()")
market.execute(core_src[start:core_src.index('-- "Name-Realm"', start)])
check("no PvP rule and no PvP in the name: Normal", market.eval("DufforthTweaksHelper.MarketName()") == "forever.normal.horde.us")
market.execute("Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2 } }; C_GameRules = { IsGameRuleActive = function(id) return id == 1 end }")
check("a PvP ruleset reads the PvP market even when the realm name doesn't say it",
      market.eval("DufforthTweaksHelper.MarketName()") == "forever.pvp.horde.us", market.eval("DufforthTweaksHelper.MarketName()"))
mini.scripts.OnDragStart(mini)
mini.scripts.OnUpdate(mini)
check("dragging saves the button's angle", abs(g.DufforthTweaksHelperDB.minimap.angle - 90) < 1e-6)

g.DufforthTweaksHelperMenu_ApplySize(440, 320)
check("resize: the size is remembered", g.DufforthTweaksHelperDB.menuSize[1] == 440 and g.DufforthTweaksHelperDB.menuSize[2] == 320)
check("resize: narrower pages are rebuilt for the new width",
      any(f.kind == "FontString" and rawget_w(f) == 440 - 16 - 24 for f in g.ALL.values()))


# ---- Disenchant list: its own flat window beside the menu (user screenshot: it covered the Settings view) ----
de = g.DufforthTweaksHelperDEFrame
check("DE list: flat dark window like the menu", de.template == "BackdropTemplate" and de.backdrop is not None, de.template)
same = lua.eval("function(a, b) return rawequal(a, b) end")
own = [f for f in g.ALL.values() if f.kind in ("Button", "Frame", "CheckButton") and same(f.parent, de)]
check("DE list: no Blizzard gray buttons", own and not any("UIPanelButtonTemplate" in str(f.template or "") for f in own),
      [f.template for f in own])
check("DE list: the cast button is a plain secure button", button.template == "SecureActionButtonTemplate", button.template)
check("DE list: refreshes when the game loads item details", de.events["GET_ITEM_INFO_RECEIVED"] is True)

P = AUTO.Place
def place(menu=None, saved=None):
    return P(lua.table_from(menu) if menu else None, 360, 382, 1920, 1080, lua.table_from(saved) if saved else None)
M = {"left": 500, "top": 800, "right": 1020, "bottom": 280}
check("place: beside the menu, on its right", place(M) == (1028, 800), place(M))
check("place: left of the menu when the right has no room", place({"left": 1200, "top": 800, "right": 1700, "bottom": 280}) == (832, 800))
check("place: where you moved it", place({"left": 1200, "top": 800, "right": 1720, "bottom": 280}, {"left": 100, "top": 900}) == (100, 900))
check("place: never on top of the menu", place(M, {"left": 600, "top": 700}) == (1028, 800))
check("place: a saved spot off the screen is ignored", place(None, {"left": 5000, "top": 900}) == (780, 731))
check("place: no menu, nothing saved: centered", place() == (780, 731))

menu = g.DufforthTweaksHelperMenu
menu.shown = True
menu.left, menu.top, menu.right, menu.bottom = 500, 800, 1020, 280
g.UIParent.width, g.UIParent.height = 1920, 1080
de.shown = False
AUTO.Toggle()
check("open: beside the open menu", de.shown and de.point[3] == "BOTTOMLEFT" and de.point[4] == 1028 and de.point[5] == 800, list(de.point.values()))
de.left, de.top = 40, 700
de.scripts.OnDragStop(de)
check("drag: the spot is remembered", AUTO.Options().pos.left == 40 and AUTO.Options().pos.top == 700)
AUTO.Toggle(); AUTO.Toggle()
check("reopen: where you left it", de.point[4] == 40 and de.point[5] == 700, list(de.point.values()))

# Another PC: no global GetItemInfo (GearQuest Forever adds it on the user's PC).
rows = AUTO.Rows()
check("no global GetItemInfo: the list still finds the items", len(rows) == 3, len(rows))

# Tooltip settings in the Disenchant tab's Settings view, saved in DufforthTweaksHelperDB.deTooltip.
g.DufforthTweaksHelperMenu_Toggle("disenchant")
items = list(g.ALL.values())
details_box = box_for("Show the details, not only the verdict")
odds_box = box_for("Show the disenchant odds")
shift_box = box_for("Details only while holding Shift")
check("settings: tooltip options are in the Settings view", details_box is not None and odds_box is not None and shift_box is not None)
odds_box.checked = True
odds_box.scripts.OnClick(odds_box)
shift_box.checked = True
shift_box.scripts.OnClick(shift_box)
details_box.checked = False
details_box.scripts.OnClick(details_box)
T = g.DufforthTweaksHelperDB.deTooltip
check("settings: saved", T.odds is True and T.shift is True and T.details is False)

# Every tab fits left of the X, at any width and with a long class name (user screenshot, 2026-11-28: Paladin past the X).
lua.execute("""
function TABFIT()
  local w = rawget(DufforthTweaksHelperMenu, "width")
  local closeLeft = w - 4 - 20
  local worst, out = -1000, {}
  for _, f in ipairs(ALL) do
    if f.kind == "Button" and rawget(f, "isTab") and rawget(f, "shown") then
      local right = f.point[4] + rawget(f, "width")
      out[#out + 1] = f.text .. "@" .. right
      if right - closeLeft > worst then worst = right - closeLeft end
    end
  end
  return worst, table.concat(out, " ")
end
function SETCLASSTAB(t)
  for _, f in ipairs(ALL) do if f.kind == "Button" and rawget(f, "isTab") and rawget(f, "classTab") then f:SetText(t) end end
end
""")
for cls in ("Warrior", "Paladin", "Caballero de la Muerte"):
    lua.globals().SETCLASSTAB(cls)
    for w in (420, 520, 900):
        g.DufforthTweaksHelperMenu_ApplySize(w, 520)
        worst, layout = lua.globals().TABFIT()
        check(f"tabs fit left of the X: {cls} at width {w}", worst <= -2, layout)
lua.globals().SETCLASSTAB("Warrior")
g.DufforthTweaksHelperMenu_ApplySize(520, 520)
# Mining, Grind and Money tabs are gone even when their modules exist (2026-12-06).
lua.execute("DufforthTweaksHelperMining = { BuildPanel = function() end }; DufforthTweaksHelperMiningData = {}")
g.DufforthTweaksHelperMenu_ApplySize(521, 520); g.DufforthTweaksHelperMenu_ApplySize(520, 520)
worst, layout = lua.globals().TABFIT()
check("removed tabs: Mining, Grind and Money stay out even if their modules load", not any(n in layout for n in ("Mining", "Grind", "Money")), layout)
lua.execute("DufforthTweaksHelperMining, DufforthTweaksHelperMiningData = nil, nil")
g.DufforthTweaksHelperMenu_ApplySize(520, 520)
close = [f for f in g.ALL.values() if f.kind == "Button" and f.text == "X"]
check("the X stays in its own top-right corner", any(c.point[1] == "TOPRIGHT" and c.point[2] == -4 for c in close), len(close))
if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
