"""The compact guide box and its two bars (user, 2026-11-28 screenshot marked in red: "still using to much space in
the window"; "im seeing icons im not going to use yet ... only i want to see it when i am going to use it").
Scenario 1 is the screenshot (a side step, "Step 2: Talk to Tonga / Accept The Forgotten Pools", a long advice line,
"12-17 The Barrens / Level up in 16m") and reports the box height in px. Scenario 2: item and target bars hidden on a
step with nothing to use, shown on a step with it, dragged, saved per character, never changed in a fight."""
import sys
from parts import expand

import lupa.lua51 as L

from rxp_sim import ADDON, FIXTURE, UI_MOCK, check
import rxp_sim

# Text takes room as in game: 6 px a letter, wrapped at the string's width, 14 px a line.
MEASURE = r'''
local function plain(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "XX")) end
local base = CreateFrame
function CreateFrame(kind, name, ...)
  local f = base(kind, name)
  local make = f.CreateFontString
  function f:CreateFontString()
    local s = make(self)
    function s:SetWordWrap(v) rawset(self, "wrap", v) end
    function s:GetStringWidth() return #plain(self.text) * 6 end
    function s:GetStringHeight()
      if not self.text or self.text == "" then return 0 end
      local n, w = 0, rawget(self, "width") or 0
      for part in (plain(self.text) .. "\n"):gmatch("(.-)\n") do
        n = n + ((rawget(self, "wrap") == false or w <= 0) and 1 or math.max(1, math.ceil(#part * 6 / w)))
      end
      return n * 14
    end
    return s
  end
  return f
end
ITEMS = {}
C_Item = { GetItemCount = function(id) return ITEMS[id] or 0 end, GetItemIconByID = function(id) return "icon" .. id end }
LOCKED = false
InCombatLockdown = function() return LOCKED end
NOTE = "Low, but it starts a chain up to level 16: worth doing."
'''

ROUTE = r'''
DATA.routes = { Durotar = { races = { "Orc" }, rxp = true, parts = { "12-17 The Barrens" }, steps = {
    { "note", 0, "Durotar", 20, 20, 1, "Travel to The Crossroads", 0, nil, nil, 1 },
    { "note", 0, "Durotar", 30, 30, 1, "Talk to |cff00ff00Tonga|r", 0, nil, nil, 2 },
    { "accept", 9, "Durotar", 30, 30, 1, "", 0, nil, nil, 2 },
    { "use", 0, "Durotar", 40, 40, 1, "Use the horn", 0, nil, nil, 3, { i = 500 } },
    { "note", 0, "Durotar", 50, 50, 1, "Walk on", 0, nil, nil, 4 },
  }, rx = { { p = 0, s = 1, a = 1, b = 1 }, { p = 0, a = 2, b = 3 },
            { p = 0, a = 4, b = 4, mob = { "Mottled Boar" }, tg = { "Gornek" } }, { p = 0, a = 5, b = 5 } } } }
'''


def runtime(saved=""):
    ui = L.LuaRuntime(unpack_returned_tuples=True)
    for f in ("Locale.lua", "LocaleES.lua"):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    for chunk in (UI_MOCK, MEASURE, FIXTURE, ROUTE, saved, "DufforthTweaksHelperGuideData = DATA"):
        ui.execute(chunk)
    for f in expand(("Guide.lua", "GuideRx.lua", "GuideUI.lua", "GuideRxUI.lua")):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    ui.execute('''
local describe = DufforthTweaksHelperGuide.Describe
DufforthTweaksHelperGuide.Describe = function(model, i, ...)
  local d = describe(model, i, ...)
  if d and i == 2 then d.note = NOTE end
  return d
end
GU = DufforthTweaksHelperGuideUI
GU.PaceText = function(long) return long and "Next level in about 16m." or "Level up in 16m" end
GU.Refresh(); box = DufforthTweaksHelperGuideBox
function CARD(step) for _, b in pairs(box.blocks) do if b.shown and b.rxStep == step then return b end end end
function SHOWN(name) local f = _G[name]; return f ~= nil and f.shown == true end
function ITEMBAR() return SHOWN("DufforthTweaksHelperGuideItemBar") end
function TARGETBAR() return SHOWN("DufforthTweaksHelperGuideBar") end
''')
    return ui


def box_height():
    # Sized small, as in the screenshot: only the cards and the part line.
    ui = runtime("DufforthTweaksHelperDB = { guide = { size = { 230, 60 }, sizeV = 3 } }")
    ev = ui.eval
    height = ev("box.fitH")
    print(f"     EDD box height on the screenshot scenario: {height} px")
    check("box: icon header + step + RestedXP-style footer (asked 2026-11-28) stay compact", height <= 145, height)
    check("box: the side step's card has no empty header row", ev("CARD(1).size[2]") <= 20, ev("CARD(1).size[2]"))
    first = str(ev("CARD(2).items[1].text.text"))
    check("box: your step says 'Step 2' in words, like RestedXP, not a bare number before the line (user, 2026-11-28)",
          ev("CARD(2).header.text") == "|cffffd100Step 2|r" and not first.startswith("|cffffd1002"), (ev("CARD(2).header.text"), first))
    # RestedXP's "Step N" (GuideWindow.lua): a 17 px tab, 7 right and 5 above the card's corner; the lines start
    # under it (user, 2026-11-28 screenshot: "step 2 is still overlaping").
    pt = [ev(f"CARD(2).tab and CARD(2).tab.pt[{k}]") for k in (1, 4, 5)]
    check("Step tab: where RestedXP puts it", pt == ["TOPLEFT", 7, 5] and ev("CARD(2).tab.size[2]") == 17 and ev("CARD(2).tab.shown") is True, pt)
    line_top = ev("CARD(2).items[1].pt[5]")
    check("Step tab: the first line starts under it, not behind it", line_top <= -(17 - 5) - 2, line_top)
    check("Step tab: the label sits inside the tab", ev("CARD(2).header.pt[2] == CARD(2).tab") is True)
    tab_top = ev("CARD(2).pt[5]") + 5
    check("Step tab: stays inside the box and clear of the card above", tab_top <= ev("CARD(1).pt[5]") - ev("CARD(1).size[2]"),
          (tab_top, ev("CARD(1).pt[5]"), ev("CARD(1).size[2]")))
    check("Step tab: a side step has none", ev("not (CARD(1).tab and CARD(1).tab.shown)") is True)
    # 2026-11-28 (user: "exact same steps and design as rested xp"): no zone % / time line; RestedXP's guide label (the
    # part's name and group) sits under the cards instead.
    check("no zone % line on RestedXP's route", ev("box.progress.shown") is False)
    bar = str(ev("box.bar.label.text"))
    check("part bar under the cards: the part's name only, no counter", ev("box.bar.shown") is True and "12-17 The Barrens" in bar
          and "/" not in bar.replace("|r", "").replace("|c", ""), bar)
    check("part bar: no Done, Next or < > buttons", ev("box.doneToggle.shown or box.nextToggle.shown or box.prevSection.shown or box.nextSection.shown") is False)
    check("box: advice is one row, the full text on the card's hover",
          ev("CARD(2).advice.wrap") is False and "chain up to level 16" in str(ev("CARD(2).fullAdvice")), ev("CARD(2).fullAdvice"))
    ui.execute("TIP = {}; GameTooltip.AddLine = function(_, t) TIP[#TIP+1] = t end; GameTooltip.SetText = GameTooltip.AddLine; "
               "CARD(2).scripts.OnEnter(CARD(2))")
    check("box: hovering the card reads the whole advice", "chain up to level 16" in str(ev("table.concat(TIP, ' ')")))
    ui.execute("DufforthTweaksHelperRested = { ShortText = function() return 'Rested to 18' end, "
               "HoverText = function() return 'Rested XP: 4' end }; GU.Refresh()")
    check("part bar: nothing about rested XP", "ested" not in str(ev("box.bar.label.text")), ev("box.bar.label.text"))
    check("box: Menu and minimize still there", ev("box.menuButton.shown and box.hide.shown") is True)


def line_fits():
    """The part bar at every width: shown under the cards, never hidden by a small box (RestedXP's label always is)."""
    for width in range(190, 330, 7):
        ui = runtime("DufforthTweaksHelperDB = { guide = { size = { %d, 60 }, sizeV = 3 } }" % width)
        if not (ui.eval("box.bar.shown") is True and "12-17 The Barrens" in str(ui.eval("box.bar.label.text"))):
            check(f"part bar at {width} px: shown", False, ui.eval("box.bar.label.text"))
            return
    check("part bar at 190-330 px: always shown under the cards", True)


def drag():
    """User, 2026-11-28: "i cannot drag the window anymore click on anywhere": the cards and the bottom line cover the
    whole box and took the mouse."""
    ui = runtime()
    ev, run = ui.eval, ui.execute
    run("MOVES, STOPS = 0, 0; rawset(box, 'StartMoving', function() MOVES = MOVES + 1 end); "
        "rawset(box, 'StopMovingOrSizing', function() STOPS = STOPS + 1 end); "
        "rawset(box, 'GetPoint', function() return 'TOPLEFT', nil, 'TOPLEFT', 12, -34 end)")
    for label, frame in (("a card", "CARD(2)"), ("the side step's card", "CARD(1)"),
                         ("a list row", "box.rows[1]"), ("the list", "box.list"), ("the part bar", "box.bar")):
        run(f"MOVES, STOPS = 0, 0; DufforthTweaksHelperDB.guide.point = nil; F = {frame}; "
            "if F.scripts.OnDragStart then F.scripts.OnDragStart(F); F.scripts.OnDragStop(F) end")
        check(f"drag: the box moves from {label} and keeps its place", ev("MOVES == 1 and STOPS == 1 and "
              "DufforthTweaksHelperDB.guide.point ~= nil and DufforthTweaksHelperDB.guide.point[3] == 12") is True, ev("MOVES"))
    run("PINNED = 0; GU.PinStep = function() PINNED = PINNED + 1 end; F = CARD(2); F.scripts.OnDragStart(F); "
        "F.scripts.OnMouseUp(F, 'LeftButton'); F.scripts.OnDragStop(F)")
    check("drag: letting go after a drag is not a click on the card", ev("PINNED") == 0, ev("PINNED"))
    run("F.scripts.OnMouseDown(F, 'LeftButton'); F.scripts.OnMouseUp(F, 'LeftButton')")
    check("drag: a plain click still is", ev("PINNED") == 1, ev("PINNED"))


def pins():
    """User, 2026-11-28 screenshots: "why im seeing same steps several times in the map". Step 76's 16 real points
    around Dun Garok, merged as RestedXP merges them (map.lua elementIsCloseToOtherPins): 60 yards on the world map,
    25 on the minimap, one number per group with "+"."""
    ui = runtime()
    ev, run = ui.eval, ui.execute
    run("""
local P = { {71.3,75.2},{71.3,75.2},{69.1,75.2},{68.6,78.5},{69.7,78.7},{71.0,79.1},{70.6,79.7},{71.5,81.6},
  {71.7,80.6},{72.0,81.2},{72.6,80.5},{72.2,80.0},{72.9,79.8},{72.4,79.3},{71.8,78.3},{71.3,78.7} }
GU.model.RxPins = function() local o = {} for k, p in ipairs(P) do
  o[#o+1] = { n = 2, k = k, zone = "Durotar", x = p[1], y = p[2], row = 2, arrow = k == 8 } end return o end
GU.model.RxPinLines = function() return {} end
-- Hillsbrad's size: about 3200 by 2133 yards.
GU.WorldDistance = function(_, x1, y1, _, x2, y2) return math.sqrt(((x1 - x2) * 32) ^ 2 + ((y1 - y2) * 21.33) ^ 2) end
HBD.world, HBD.mini = {}, {}
GU.DrawMapLines(); GU.DrawMinimapPins(GU.model)
function LABELS(list) local o = {} for _, w in ipairs(list) do o[#o+1] = w.icon.num.text end return table.concat(o, " ") end
""")
    world, mini = str(ev("LABELS(HBD.world)")), str(ev("LABELS(HBD.mini)"))
    print(f"     EDD pins for step 76's 16 points: world map {ev('#HBD.world')}, minimap {ev('#HBD.mini')}")
    check("world map: points within 60 yards are one number with +", ev("#HBD.world") == 3 and "2+" in world.split(), world)
    check("minimap: points within 25 yards are one number with +", ev("#HBD.mini") == 7 and "2+" in mini.split(), mini)
    check("a point on its own keeps the plain number", "2" in mini.split(), mini)
    gold = "(function() for _, w in ipairs(HBD.%s) do local c = rawget(w.icon, 'current') if c then return true end end return false end)()"
    check("the group with the arrow's point is the gold one", ev(gold % "world") is True and ev(gold % "mini") is True)
    run("TIP = {}; GameTooltip.AddLine = function(_, t) TIP[#TIP+1] = t end; GameTooltip.SetText = GameTooltip.AddLine; "
        "P1 = HBD.world[1].icon; P1.scripts.OnEnter(P1)")
    tip = str(ev("table.concat(TIP, ' / ')"))
    check("hover: the step once, by RestedXP's number", tip.startswith("Step 2 /") and tip.count("2. ") == 1, tip)


# Step 24 of the screenshots (Darrow Hill yetis), the real points from GuideData: RestedXP's ".goto x,y,0" (a map
# pin) and six ".goto x,y,25,0" (optional walk-through: hidePin, no map pin).
YETI = r'''
DATA.routes = { Durotar = { races = { "Orc" }, rxp = true, parts = { "31-32 Hillsbrad/Arathi" }, steps = {
    { "do", 552, "Durotar", 47.9, 31.5, 1, "Kill Yetis", 1, nil, nil, 1 } },
  rx = { { p = 0, loop = 1, a = 1, b = 1, mob = { "Cave Yeti" }, pt = {
    { "Durotar", 47.9, 31.5, nil, 4, "" }, { "Durotar", 47.9, 31.5, 25, 1, "" }, { "Durotar", 46.1, 33.2, 25, 1, "" },
    { "Durotar", 43.5, 27.3, 25, 1, "" }, { "Durotar", 43.9, 30.2, 25, 1, "" }, { "Durotar", 41.8, 30.6, 25, 1, "" },
    { "Durotar", 43.6, 24.9, 25, 1, "" } } } } } }
'''


def yeti():
    """User, 2026-11-28: "im still seeing to many in the map also i want to have the option to hide all the numbers or
    steps in the map"."""
    ui = runtime(YETI)
    ev, run = ui.eval, ui.execute
    run("""
WAYPOINTS, CLEARS = 0, 0
C_Map.SetUserWaypoint = function() WAYPOINTS = WAYPOINTS + 1 end
C_Map.ClearUserWaypoint = function() CLEARS = CLEARS + 1 end
GU.WorldDistance = function(_, x1, y1, _, x2, y2) return math.sqrt(((x1 - x2) * 32) ^ 2 + ((y1 - y2) * 21.33) ^ 2) end
function DRAW() HBD.world, HBD.mini = {}, {}
  GU.DrawMapLines(); GU.DrawMinimapPins(GU.model) end
function DRAWN() local n = 0 for _, l in ipairs(LINES) do if l.shown then n = n + 1 end end return n end
DRAW()
""")
    print(f"     EDD step 24 (7 points): world map {ev('#HBD.world')}, minimap {ev('#HBD.mini')}; RestedXP shows 1")
    check("step 24: one number on each map, as RestedXP (walk-through points have no pin)", ev("#HBD.world") == 1 and ev("#HBD.mini") == 1,
          (ev("#HBD.world"), ev("#HBD.mini")))
    check("step 24: the arrow still walks the loop's points", ev("GU.target ~= nil and GU.target.x ~= nil") is True)
    check("route lines: off by default (RestedXP draws none for this step)", ev("DRAWN()") == 0, ev("DRAWN()"))
    rows = ("worldToggle", "miniToggle", "linesToggle")
    labels = [str(ev(f"box.{r} and box.{r}.text and box.{r}.text.text or box.{r} and box.{r}.text")) for r in rows]
    run("TIP = {}; GameTooltip.SetText = function(_, t) TIP[#TIP+1] = t end; "
        "for _, r in ipairs({ 'worldToggle', 'miniToggle', 'linesToggle' }) do box[r].scripts.OnEnter(box[r]) end")
    check("Menu: three switches, each with its own hover", ev("#TIP") == 3 and len(set(str(ev(f"TIP[{k}]")) for k in (1, 2, 3))) == 3,
          (labels, ev("#TIP")))
    run("box.linesToggle.scripts.OnClick(box.linesToggle); DRAW()")
    check("route lines: switched on, they join the step's points", ev("DRAWN()") >= 5, ev("DRAWN()"))
    run("CLEARS = 0; box.worldToggle.scripts.OnClick(box.worldToggle); DRAW()")
    check("world map off: nothing of ours on it, the minimap keeps its number",
          ev("#HBD.world") == 0 and ev("DRAWN()") == 0 and ev("#HBD.mini") == 1, (ev("#HBD.world"), ev("DRAWN()"), ev("#HBD.mini")))
    check("no game map waypoint at all", ev("WAYPOINTS") == 0, ev("WAYPOINTS"))
    run("WAYPOINTS = 0; box.miniToggle.scripts.OnClick(box.miniToggle); DRAW(); GU.Refresh()")
    check("both off: no numbers, no lines, no waypoint; the arrow stays",
          ev("#HBD.world == 0 and #HBD.mini == 0 and DRAWN() == 0 and WAYPOINTS == 0 and GU.target ~= nil") is True,
          (ev("#HBD.world"), ev("#HBD.mini"), ev("WAYPOINTS")))
    saved = ev("(function() for _, c in pairs(DufforthTweaksHelperDB.guide.chars) do if c.worldNumbers ~= nil then "
               "return tostring(c.worldNumbers) .. tostring(c.miniNumbers) .. tostring(c.routeLines) end end end)()")
    check("Menu: saved for this character", saved == "falsefalsetrue", saved)
    run("box.worldToggle.scripts.OnClick(box.worldToggle); box.miniToggle.scripts.OnClick(box.miniToggle); DRAW()")
    check("switched back on: the number returns", ev("#HBD.world") == 1 and ev("#HBD.mini") == 1)
    old = runtime(YETI + "; DufforthTweaksHelperDB = { guide = { mapLines = false } }")
    check("who had the old map switch off keeps both maps clean", old.eval("GU.MapOption('worldNumbers') == false and "
          "GU.MapOption('miniNumbers') == false and GU.MapOption('routeLines') == false") is True)
    # Settings switches (2026-12-06): map pins and the guide box can be turned off for the whole account.
    run((ADDON / "Settings.lua").read_text(encoding="utf-8"))
    run("GS = DufforthTweaksHelperSettings; GS.SetOn('mapPins', false); DRAW(); GU.Refresh()")
    check("Settings: map pins off -> no numbers on either map and no lines",
          ev("#HBD.world == 0 and #HBD.mini == 0 and DRAWN() == 0 and GU.MapOption('routeLines') == false") is True)
    run("GS.SetOn('mapPins', true); DRAW(); GU.Refresh()")
    check("Settings: map pins on again -> the numbers return", ev("#HBD.world == 1 and #HBD.mini == 1") is True)
    run("GS.SetOn('guideBox', false); GU.Refresh()")
    check("Settings: guide box off -> the box and the arrow are hidden", ev("box.shown == false") is True)
    run("GS.SetOn('guideBox', true); GU.Refresh()")
    check("Settings: guide box on again -> it shows", ev("box.shown == true") is True)


def look():
    """User, 2026-11-28 screenshot (step 44): "do not use pin map anymore ... same as rested exp only also the icon is
    broken, and the backgorun gray is so disgusting ... improve fonts and backgrounds and the color on the left side i
    have no idea what tha means the menyu have previoyus and next steps as menus ... should be only icons in the header"."""
    ui = runtime("""
local base = CreateFrame
function CreateFrame(kind, name, ...)
  local f = base(kind, name)
  local make = f.CreateTexture
  function f:CreateTexture(...) local t = make(self, ...)
    function t:SetColorTexture(r, g, b, a) rawset(self, "color", { r, g, b, a }) end
    function t:SetTexture(path) rawset(self, "path", path) end
    return t end
  return f
end
WAYPOINTS = 0
DATA.routes.Durotar.steps[2][7] = "|cRXP_WARN_This next quest can be quite hard|r"
""")
    ev, run = ui.eval, ui.execute
    run("C_Map.SetUserWaypoint = function() WAYPOINTS = WAYPOINTS + 1 end; GU.Refresh()")
    icons = ("back", "skip", "menuButton", "hide")
    check("header: previous, next, menu and minimize are icons", all(ev(f"box.{n}.shown and rawget(box.{n}, 'icon') ~= nil and rawget(box.{n}.icon, 'path') ~= nil") for n in icons),
          [ev(f"rawget(box.{n}, 'icon') and box.{n}.icon.path") for n in icons])
    check("no header: your step starts at the top", ev("CARD(1).pt[5] >= -4 and not box.strip.shown") is True, ev("CARD(1).pt[5]"))
    run("for k = 1, 3 do box.skip.scripts.OnClick(box.skip); break end")
    check("header: the next icon skips the step, the previous one comes back", ev("GU.model:RxAt() > 2"), ev("GU.model:RxAt()"))
    run("box.back.scripts.OnClick(box.back)")
    check("header: back", ev("GU.model:RxAt()") == 2, ev("GU.model:RxAt()"))
    check("Menu: no 'Previous step' or 'Skip this step' rows", ev("box.backRow == nil and box.skipRow == nil") is True
          or ev("type(rawget(box, 'backRow')) ~= 'table' and type(rawget(box, 'skipRow')) ~= 'table'") is True)
    check("cards: no coloured stripe on the left", ev("not (rawget(CARD(2), 'accent') and CARD(2).accent.shown)") is True)
    navy = lambda c: c is not None and c[3] > c[1] * 1.5  # blue-black, like RestedXP's {12,12,27}
    band = ev("CARD(2).band.color")
    check("colours: RestedXP's navy, not gray", band is not None and navy(band) and band[1] < 0.1, band and list(band.values()))
    check("pins: the game's big map waypoint is never set", ev("WAYPOINTS") == 0, ev("WAYPOINTS"))
    texts = [str(ev(f"CARD(2).items[{k}].shown and CARD(2).items[{k}].text.text")) for k in (1, 2)]
    check("text: RestedXP's colour names are colours, never raw '|cRXP_'", not any("cRXP_" in t for t in texts)
          and "|cFFFCDC00This next" in texts[0], texts[0])
    d = str(ev("DufforthTweaksHelperGuide.Describe(GU.model, 2).action"))
    check("text: nor in hovers and the arrow", "cRXP_" not in d, d)
    check("check boxes: drawn big enough to read as boxes", ev("CARD(2).items[2].check.box.pt[4] ~= nil and CARD(2).items[2].check.box.pt[4] >= 3") is True)


def footer():
    """User, 2026-11-28 screenshot next to RestedXP: "font still too big idk if is font or just text size let me choose
    also to many letters in the heager create an footer like rested xp to split steps from current using my logo and put
    the settings in there also show the class im playing ... background should be darker"."""
    ui = runtime("""
local base = CreateFrame
function CreateFrame(kind, name, ...)
  local f = base(kind, name)
  local texture, font = f.CreateTexture, f.CreateFontString
  function f:CreateTexture(...) local t = texture(self, ...)
    function t:SetColorTexture(r, g, b, a) rawset(self, "color", { r, g, b, a }) end
    function t:SetTexture(path) rawset(self, "path", path) end
    return t end
  function f:CreateFontString(...) local s = font(self, ...)
    function s:SetFont(file, size) rawset(self, "face", file); rawset(self, "points", size) end
    return s end
  return f
end
CLASS_ICON_TCOORDS = { WARRIOR = { 0, 0.25, 0, 0.25 } }
""")
    ev, run = ui.eval, ui.execute
    check("footer: under your step, like RestedXP's banner", ev("box.bar.shown and box.bar.pt[5] < CARD(2).pt[5] - CARD(2).size[2] + 1") is True,
          (ev("box.bar.pt[5]"), ev("CARD(2).pt[5]")))
    check("footer: our logo", ev("box.bar.logo.shown and box.bar.logo.path == GU.ICON") is True, ev("rawget(box.bar.logo, 'path')"))
    check("footer: your class, as its icon and name", ev("box.bar.classIcon.shown and rawget(box.bar.classIcon, 'path') ~= nil") is True
          and "Warrior" in str(ev("box.bar.sub.text")), ev("box.bar.sub.text"))
    check("footer: the part on one line, the guide on the other", "12-17 The Barrens" in str(ev("box.bar.label.text")), ev("box.bar.label.text"))
    check("footer: the settings are there", ev("box.menuButton.shown and box.menuButton.pt[2] == box.bar") is True)
    check("footer: previous, next and minimize are there too (user, 2026-11-28: no header)",
          ev("box.back.shown and box.skip.shown and box.hide.shown") is True
          and all(ev(f"box.{n}.pt[2] == box.bar") for n in ("back", "skip", "hide", "menuButton")))
    check("footer: the part's name still fits", ev("box.bar.label.width >= 130") is True, ev("box.bar.label.width"))
    size = ev("CARD(2).items[1].text.points")
    check("text: smaller by default (RestedXP's is 9, ours was 13)", size == 11, size)
    face = str(ev("CARD(2).items[1].text.face"))
    run("box.narrowToggle.scripts.OnClick(box.narrowToggle)")
    check("Menu: 'Narrow font' changes the letters", str(ev("CARD(2).items[1].text.face")) != face and "ARIALN" in str(ev("CARD(2).items[1].text.face")),
          (face, ev("CARD(2).items[1].text.face")))
    run("for k = 1, 6 do box.fontButton.down.scripts.OnClick(box.fontButton.down) end")
    check("Menu: text size goes down to RestedXP's", ev("CARD(2).items[1].text.points") == 9, ev("CARD(2).items[1].text.points"))
    run("for k = 1, 9 do box.fontButton.up.scripts.OnClick(box.fontButton.up) end")
    check("Menu: and up for who wants it bigger", ev("CARD(2).items[1].text.points") == 14, ev("CARD(2).items[1].text.points"))
    band = ev("CARD(2).band.color")
    check("colours: darker", band[1] < 0.05 and band[3] < 0.09, list(band.values()))


def moves():
    """User, 2026-11-28: "the buttons to go next and back does not work" (RestedXP running next to us)."""
    ui = runtime()
    ev, run = ui.eval, ui.execute
    run("RXPCData = { currentGuideGroup = 'RestedXP Forever Guide (H)', currentGuideName = '12-17 The Barrens', currentStep = 2 }; GU.Refresh()")
    check("RestedXP on step 2: so are we", ev("GU.model:RxAt()") == 2, ev("GU.model:RxAt()"))
    click = lambda name: run(f"box.{name}.scripts.OnClick(box.{name})")
    click("skip")
    check("next: moves on, and stays there while RestedXP is still on step 2", ev("GU.model:RxAt()") == 3, ev("GU.model:RxAt()"))
    run("GU.Refresh(); GU.Refresh()")
    check("next: redraws don't snap it back", ev("GU.model:RxAt()") == 3)
    click("back")
    check("previous: back to step 2", ev("GU.model:RxAt()") == 2, ev("GU.model:RxAt()"))
    run("GU.ToggleStep(2); GU.ToggleStep(3)")
    at = ev("GU.model:RxAt()")
    click("back")
    check("previous: goes back to a step already done, and shows it", ev("GU.model:RxAt()") == 2 and ev("CARD(2) ~= nil") is True,
          (at, ev("GU.model:RxAt()")))
    run("GU.Refresh()")
    check("previous: it stays on that done step", ev("GU.model:RxAt()") == 2, ev("GU.model:RxAt()"))
    run("RXPCData.currentStep = 4; GU.Refresh()")
    check("when RestedXP moves, we follow it again", ev("GU.model:RxAt()") == 4, ev("GU.model:RxAt()"))
    run("RXPCData = nil; GU.Saved('Durotar').rx = nil; GU.Refresh(); GU.ToggleStep(2); GU.ToggleStep(3)")
    click("back")
    check("previous without RestedXP, with nothing skipped before: the step before", ev("GU.model:RxAt()") == 2, ev("GU.model:RxAt()"))


def bars():
    ui = runtime()
    ev, run = ui.eval, ui.execute
    check("bars: both hidden on a step with nothing to use or target", ev("not ITEMBAR() and not TARGETBAR()") is True,
          (ev("ITEMBAR()"), ev("TARGETBAR()")))
    # Tick step 2's lines: step 3 uses an item on a monster and talks to an NPC.
    run("GU.ToggleStep(2); GU.ToggleStep(3)")
    check("bars: no item in your bags: only the target bar", ev("TARGETBAR() and not ITEMBAR()") is True)
    run("ITEMS[500] = 1; GU.Refresh()")
    check("bars: shown on a step with an item and targets", ev("ITEMBAR() and TARGETBAR()") is True)
    run("IB = DufforthTweaksHelperGuideItemBar; TB = DufforthTweaksHelperGuideBar")
    check("item bar: the step's item, one secure button", ev("IB.buttons[1].attrs.item") == "item:500" and ev("not IB.buttons[2].shown") is True)
    names = [ev(f"TB.buttons[{k}].attrs.macrotext") for k in (1, 2)]
    check("target bar: a button per target", sorted(names) == ["/cleartarget\n/targetexact Gornek", "/cleartarget\n/targetexact Mottled Boar"]
          and ev("not TB.buttons[3].shown") is True, names)
    check("bars: independent (neither is anchored to the other)", ev("IB.pt[2] ~= TB and TB.pt[2] ~= IB") is True)
    # Drag each by its title tab; the place is saved for this character.
    run("rawset(IB, 'GetLeft', function() return 300 end); rawset(IB, 'GetTop', function() return 500 end); "
        "IB.title.scripts.OnDragStart(IB.title); IB.title.scripts.OnDragStop(IB.title)")
    run("rawset(TB, 'GetLeft', function() return 600 end); rawset(TB, 'GetTop', function() return 200 end); "
        "TB.title.scripts.OnDragStart(TB.title); TB.title.scripts.OnDragStop(TB.title)")
    saved = ev("(function() for _, c in pairs(DufforthTweaksHelperDB.guide.chars) do if c.bars then return "
               "c.bars.item[1] .. ',' .. c.bars.item[2] .. ' ' .. c.bars.target[1] .. ',' .. c.bars.target[2] end end end)()")
    check("bars: each dragged and saved on its own", saved == "300,500 600,200", saved)
    run("GU.Refresh()")
    check("bars: stay where you put them on redraw", ev("IB.pt[4] .. ',' .. IB.pt[5]") == "300,500" and ev("TB.pt[4] .. ',' .. TB.pt[5]") == "600,200")
    again = runtime("DufforthTweaksHelperDB = { guide = { chars = { ['nil '] = { bars = { item = { 111, 222 } } } } } }; "
                    "UnitGUID = function() return 'nil ' end")
    check("bars: the saved place is used after a relog", again.eval("DufforthTweaksHelperGuideItemBar.pt[4]") == 111)
    # In a fight the game forbids showing, hiding or moving them: it waits.
    run("LOCKED = true; IB.pt = false; GU.ToggleStep(4)")
    check("combat: bars left as they are", ev("ITEMBAR() and TARGETBAR() and IB.pt == false") is True)
    run("IB.title.scripts.OnDragStart(IB.title)")
    check("combat: no dragging", ev("rawget(IB, 'moving')") is not True)
    run("LOCKED = false; GU.Refresh()")
    check("after the fight: hidden on the step with nothing", ev("not ITEMBAR() and not TARGETBAR()") is True)
    # Minimized or the guide closed: the bars go too.
    run("GU.Saved('Durotar').rx = nil; GU.Refresh(); GU.ToggleStep(2); GU.ToggleStep(3)")
    check("back on the item step: shown again", ev("ITEMBAR() and TARGETBAR()") is True)
    run("GU.SetCollapsed(true)")
    check("minimized: bars hidden, not just invisible and clickable", ev("not ITEMBAR() and not TARGETBAR()") is True)
    run("GU.SetCollapsed(false); GU.SetShown(false)")
    check("guide closed: bars hidden", ev("not ITEMBAR() and not TARGETBAR()") is True)


def multi_returns():
    """Two-value game calls kept whole (lint, 2026-12-11): the right-click menu opens at the mouse; the login line has race and class."""
    ui = runtime()
    ev, run = ui.eval, ui.execute
    run("GetCursorPosition = function() return 120, 340 end; UIParent.GetEffectiveScale = function() return 1 end")
    run("GU.StepMenu(2, UIParent)")
    pt = [ev(f"GU.stepMenu.pt[{k}]") for k in (1, 2, 4, 5)]
    check("step menu: opens at the mouse (x, y from GetCursorPosition), not at the fallback", pt[0] == "TOPLEFT" and pt[2] == 120 and pt[3] == 340, pt)
    run("UnitRace = function() return 'Orc', 'Orc' end; UnitClass = function() return 'Warrior', 'WARRIOR' end; UnitLevel = function() return 12 end; "
        "LOGGED = {}; GU.Log = function(kind, msg) LOGGED[#LOGGED + 1] = kind .. '|' .. msg end; GU.LogLogin()")
    line = str(ev("LOGGED[1]"))
    check("login line: race and class are in it, not 'nil'", "Orc WARRIOR level 12" in line and "nil Orc" not in line, line)
    run("UnitName = function() return 'Testchar', 'Realm' end; UnitGUID = nil; GU.CharData()")
    check("character key without a GUID: name and realm both kept", ui.eval("(function() return DufforthTweaksHelperDB.guide.chars['Testchar Realm'] ~= nil end)()") is True)


def forever_reads():
    """Reads that only worked through globals Forever lacks (mock_check, 2026-12-11): skill ranks, items carried, the hearthstone."""
    ui = runtime()
    ev, run = ui.eval, ui.execute
    a = "GU.GameAdapter()"
    run("GetProfessions = function() return 1, 2 end; GetProfessionInfo = function(i) if i == 1 then return 'Herbalism', 0, 150, 300, 0, 0, 182, 10 end return 'Mining', 0, 40, 300, 0, 0, 186, 0 end")
    got = [ev(f"{a}.skill('herbalism')"), ev(f"{a}.skill('Mining')"), ev(f"{a}.skill('Cooking')")]
    check("skill: ranks come from the profession list, with the bonus (Forever has no skill-line globals)", got == [160, 40, 0], got)
    run("GetItemCount = nil; C_Item = C_Item or {}; C_Item.GetItemCount = function(id) return id == 600 and 2 or 0 end")
    check("items: counted with C_Item.GetItemCount", ev(f"{a}.hasItem(600)") is True and ev(f"{a}.hasItem(601)") is False)


if __name__ == "__main__":
    forever_reads()
    multi_returns()
    box_height()
    line_fits()
    drag()
    pins()
    yeti()
    look()
    footer()
    moves()
    bars()
    sys.exit(1 if rxp_sim.failed else 0)
