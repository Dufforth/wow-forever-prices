-- Dufforth Tweaks Helper, leveling guide: the "Find my step" panel (user, 2026-12-10: "based on the quest i already
-- did ... help me to find which step is the next or where i left over"). Opened from the guide Menu only, runs only
-- when pressed and never moves the step by itself. The matching is GuideFind.lua (pure); this file reads the game
-- (completed quests, log), shows the answer in plain words and, on a click, puts the guide on that step.
--
-- RestedXP running: it has no safe way to set its step from outside (SetStep and LoadGuide live on its private table;
-- the public RXPGuides global only has RegisterGuide and ImportGuide), and our guide sits on RestedXP's step, so a
-- step we moved to would jump straight back. So the panel names the part and step to pick in RestedXP, and the guide
-- follows when you do. RestedXP's files and saved data are never touched.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._
local Find = DufforthTweaksHelperGuide.Find
local RxUI = DufforthTweaksHelperGuideRxUI

local PANEL_W_MIN, ROW_H, BUTTON_H = 260, 15, 20
UI.find = UI.find or { tries = 0 }

-- ---- What the game says ----
-- The completed quests: the full list (nil while the game has not filled it yet), the quest log and the ready ones.
function UI.FindFacts()
    local done, log, ready, n = {}, {}, {}, 0
    local ids
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local ok, list = pcall(C_QuestLog.GetAllCompletedQuestIDs)
        if ok and type(list) == "table" then ids = list end
    end
    if not ids and GetQuestsCompleted then
        local ok, map = pcall(GetQuestsCompleted)
        if ok and type(map) == "table" then ids = {}; for id, v in pairs(map) do if v then ids[#ids + 1] = id end end end
    end
    for _, id in ipairs(ids or {}) do done[id] = true; n = n + 1 end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then
                log[info.questID] = true
                if C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID) then ready[info.questID] = true end
            end
        end
    end
    local level = UnitLevel and UnitLevel("player") or 1
    -- Right after login the list can be empty for a moment: say "loading" once; an empty list on the next press is a
    -- character with nothing done (a level 1 character has nothing to load).
    local loaded = n > 0 or level <= 1 or UI.find.tries >= 1
    if n == 0 then UI.find.tries = UI.find.tries + 1 else UI.find.tries = 0 end
    return { loaded = loaded, level = level, done = done, log = log, ready = ready, nDone = n }
end

-- The routes this character can follow: the one in use first, then the others of its race (with or without dungeons).
function UI.FindRoutes()
    local data = DufforthTweaksHelperGuideData
    local race
    if UnitRace then _, race = UnitRace("player") end
    local names, first = {}, UI.RouteName()
    local function add(name)
        local r = data.routes[name]
        if r and r.rx and #r.rx > 0 then names[#names + 1] = name end
    end
    add(first)
    for name, r in pairs(data.routes or {}) do
        if name ~= first and r.rxp and r.races then
            for _, rc in ipairs(r.races) do if rc == race then add(name) break end end
        end
    end
    table.sort(names, function(a, b) if a == first then return b ~= first end if b == first then return false end return a < b end)
    return names
end

-- ---- Moving, and undoing ----
function UI.FindApply(c)
    local data = DufforthTweaksHelperGuideData
    local before = { route = UI.RouteName(), dungeons = Gu.DB().withDungeons, guideName = Gu.DB().guideName }
    local route = c.route or before.route
    if route ~= before.route then
        Gu.DB().guideName = nil
        Gu.DB().withDungeons = string.find(route, "(dungeons)", 1, true) ~= nil
        route = UI.RouteName()
    end
    local saved = UI.Saved(route)
    local model = DufforthTweaksHelperGuide.NewModel(data, route, UI.adapter or UI.GameAdapter(), saved)
    if not (model.RxGoTo and model:Rec(c.n)) then return false end
    if RxUI and RxUI.Follow then RxUI.Follow(model) end -- note RestedXP's place first, so the hold below is not undone by it
    local st = model:RxState()
    local rec = st.at and model:Rec(st.at)
    before.where = rec and { part = model:RxPartName(rec.p), number = model:RxNumber(st.at) }
    before.at, before.manual, before.held, before.finished, before.route2 = st.at, st.manual, st.held, st.finished, route
    UI.find.undo = before
    model:RxGoTo(c.n)
    UI.viewing, UI.override, UI.follow, UI.scrolled, UI.lastCurrent = nil, nil, true, false, nil
    UI.Refresh()
    return true
end

function UI.FindUndo()
    local u = UI.find.undo
    if not u then return end
    Gu.DB().guideName, Gu.DB().withDungeons = u.guideName, u.dungeons
    local route = UI.RouteName()
    local saved = UI.Saved(route)
    local st = saved.rx
    if st and route == u.route2 then
        st.at, st.manual, st.held, st.finished, st.look = u.at, u.manual, u.held, u.finished, nil
        for j = u.at or 1, #(DufforthTweaksHelperGuideData.routes[route].rx or {}) do if st.skip then st.skip[j] = nil end end
    end
    UI.find.undo = nil
    UI.viewing, UI.override, UI.follow, UI.scrolled, UI.lastCurrent = nil, nil, true, false, nil
    UI.Refresh()
    if UI.find.panel and UI.find.panel:IsShown() then UI.FindOpen() end
end

-- ---- The panel ----
-- Fixed rows of one line each (long text is cut and shown on hover), then the buttons one under the other: nothing
-- can overlap whatever the texts are (user, 2026-12-12: rows were drawn on top of each other).
local STYLE = { gold = "|cffffd100", good = "|cff80ff80", warn = "|cffff9a40", dim = "|cff9a9a9a", head = "|cffffd100" }

local function Hover(b)
    b:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Panel()
    if UI.find.panel then return UI.find.panel end
    local f = CreateFrame("Frame", "DufforthTweaksHelperFindPanel", UIParent, "BackdropTemplate")
    f:SetFrameStrata("HIGH")
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.98)
        f:SetBackdropBorderColor(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
    end
    f:EnableMouse(true)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f.title = Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 12)
    f.title:SetPoint("TOPLEFT", 8, -6); f.title:SetTextColor(1, 0.82, 0); f.title:SetText(L["Find my step"])
    f.close = Gu.Flat(f, "x", 16, 16); f.close:SetPoint("TOPRIGHT", -4, -4)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.rows, f.buttons = {}, {}
    f:Hide()
    UI.find.panel = f
    return f
end

local function Row(f, i)
    local r = f.rows[i]
    if not r then
        r = CreateFrame("Button", nil, f)
        r.text = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
        r.text:SetPoint("LEFT", 0, 0); r.text:SetJustifyH("LEFT")
        if r.text.SetWordWrap then r.text:SetWordWrap(false) end
        Hover(r)
        f.rows[i] = r
    end
    return r
end

local function Button(f, i)
    local b = f.buttons[i]
    if not b then
        b = Gu.Flat(f, "", 100, BUTTON_H)
        Hover(b)
        f.buttons[i] = b
    end
    return b
end

local function Place(f)
    local box = Gu.box
    f:ClearAllPoints()
    if box then f:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -4) else f:SetPoint("CENTER") end
    local w = box and box.GetWidth and tonumber((box:GetWidth())) or PANEL_W_MIN
    f:SetWidth(math.max(PANEL_W_MIN, math.min(w, 400)))
    f.wide = math.max(PANEL_W_MIN, math.min(w, 400))
end

-- Draws view = { rows, buttons } (Find.View, or a short message) top down.
function UI.FindDraw(view)
    local f = Panel()
    local width, y = (f.wide or PANEL_W_MIN) - 16, -24
    UI.find.view = view
    for i, row in ipairs(view.rows) do
        local r = Row(f, i)
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 8, y); r:SetSize(width, ROW_H)
        r.text:SetWidth(width)
        r.text:SetText((STYLE[row.style] or "") .. row.text .. (STYLE[row.style] and "|r" or ""))
        r.tip = row.tip
        r:Show()
        y = y - ROW_H
    end
    for i = #view.rows + 1, #f.rows do f.rows[i]:Hide() end
    y = y - 2
    for i, button in ipairs(view.buttons) do
        local b = Button(f, i)
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", 8, y - 2); b:SetSize(width, BUTTON_H)
        b:SetText(button.label)
        b.tip = button.tip
        b:SetScript("OnClick", button.run or function() UI.FindGo(button.choice) end)
        b:Show()
        y = y - BUTTON_H - 4
    end
    for i = #view.buttons + 1, #f.buttons do f.buttons[i]:Hide() end
    f:SetHeight(-y + 6)
    f:Show()
end

local function Message(text, extra)
    local view = { rows = {}, buttons = extra or {} }
    for _, line in ipairs(text) do view.rows[#view.rows + 1] = { text = line, tip = line } end
    return view
end

local function UndoButton()
    local u = UI.find.undo
    local back = u and u.where
    local label = back and string.format(L["Undo: back to %s, step %s"], Find.Zone(back.part), tostring(back.number or "?")) or L["Undo"]
    return { label = label, run = UI.FindUndo, tip = L["Puts the guide back where it was before."] }
end

-- Where the guide is now, in the route it shows.
local function Now()
    local model = UI.model
    if not (model and model.RxAt) then return nil end
    local n = model:RxAt()
    local rec = n and model:Rec(n)
    if not rec then return nil end
    return { part = model:RxPartName(rec.p), number = model:RxNumber(n), route = model.routeName or UI.RouteName() }
end

function UI.FindShow()
    local r, adapter = UI.find.result, UI.adapter or UI.GameAdapter()
    local now = Now()
    local model = UI.model
    local rx = RxUI and model and RxUI.RestedXPPlace and RxUI.RestedXPPlace(model.routeName)
    local view = Find.View({ result = r, now = now, L = L, confirm = UI.find.confirm, rxp = rx ~= nil,
        quest = function(ask) return ask and ask.q and adapter and adapter.questTitle and adapter.questTitle(ask.q) end })
    if UI.find.undo then view.buttons[#view.buttons + 1] = UndoButton() end
    UI.FindDraw(view)
end

function UI.FindGo(i)
    local r = UI.find.result
    local c = r and r.choices and r.choices[i]
    if not c then return end
    if c.conf == 1 and UI.find.confirm ~= i then UI.find.confirm = i; UI.FindShow(); return end
    UI.find.confirm = nil
    if UI.FindApply(c) then
        UI.find.result = nil
        UI.FindDraw(Message({ string.format(L["Done: the guide is on %s, step %s."], Find.Zone(c.part), tostring(c.number or "?")) }, { UndoButton() }))
    end
end

-- The button: facts, every route that fits, the answer. Never moves anything.
function UI.FindOpen()
    if not UI.GuideOn() then return end
    local f = Panel()
    Place(f)
    UI.find.confirm = nil
    local data, adapter = DufforthTweaksHelperGuideData, UI.adapter or UI.GameAdapter()
    local facts = UI.FindFacts()
    local runs = {}
    if facts.loaded then
        for _, name in ipairs(UI.FindRoutes()) do
            local ok, model = pcall(DufforthTweaksHelperGuide.NewModel, data, name, adapter, { skipped = {} })
            if ok and model and model.RxShown then runs[#runs + 1] = { route = name, result = Find.Run(model, facts), model = model } end
        end
    end
    local r = facts.loaded and Find.Compare(runs) or { status = "loading", choices = {} }
    r.facts = facts
    UI.find.result = r
    local undo = UI.find.undo and UndoButton()
    if r.status == "loading" then
        UI.FindDraw(Message({ L["Your completed quests are still loading."], L["Try again in a few seconds."] },
            { { label = L["Try again"], run = UI.FindOpen } }))
    elseif r.status == "none" or #r.choices == 0 then
        local usual = runs[1] and Find.UsualPart(runs[1].model)
        local text = { L["None of your quests matches the route yet."] }
        if usual then text[#text + 1] = string.format(L["Usual part at level %d: %s"], facts.level, Find.Zone(usual.part)) end
        UI.FindDraw(Message(text, { undo }))
    else
        UI.FindShow()
    end
end

-- The guide switched off hides the panel with the rest.
function UI.FindHideIfOff()
    if not UI.GuideOn() and UI.find.panel then UI.find.panel:Hide() end
end
