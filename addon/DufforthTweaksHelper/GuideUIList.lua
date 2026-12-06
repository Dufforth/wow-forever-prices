-- Guide view, part 5: browsing, the step list, the target and quest-item bars, step lines and blocks, extras.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- ---- Browsing and scrolling (the controller keeps where you look; the model says what is there) ----
UI.follow, UI.section, UI.offset, UI.scrolled = true, nil, 1, false

function UI.Browse(step)
    if not UI.model then return end
    local count = #UI.model:Sections()
    UI.section = math.max(1, math.min(count, (UI.section or 1) + step))
    UI.follow, UI.scrolled, UI.jump = false, true, UI.section -- the list jumps to that part's header
    UI.Refresh()
end

local WHEEL = 2 -- rows a mouse-wheel notch scrolls

function UI.Scroll(step)
    UI.offset = math.max(1, (UI.offset or 1) + step * WHEEL)
    UI.scrolled = true
    UI.Refresh()
end

function UI.ToggleStep(i)
    if not UI.model then return end
    UI.model:ToggleStep(i)
    Gu.pinned = nil
    UI.Refresh()
end

-- The list's check box on a RestedXP step: every line of it at once.
function UI.ToggleWhole(n)
    if not (UI.model and UI.model.RxToggleWhole) then return end
    UI.model:RxToggleWhole(n)
    Gu.pinned = nil
    UI.Refresh()
end

-- RestedXP's step list: one row per step (its lines together), a header where each part starts; steps that aren't
-- for your class or race are left out, like RestedXP does.
-- RestedXP's guide list (GuideWindow.lua, frame.bottom): the part you're in, every step that is yours in order, done
-- ones ticked; #optional and #hidewindow steps left out (their numbers kept); no Done / Next filter, no other parts.
function UI.RxPartItems(model, part)
    local items = {}
    for n, rec in ipairs(model.route.rx) do
        if rec.p == part and not rec.op and not rec.hw and model:RxShown(n) then
            items[#items + 1] = { step = model:RxRows(n)[1], rx = n, state = model:RxStepState(n) or "open" }
        end
    end
    return items
end

local function RxListItems(model)
    local items, db = {}, Gu.DB()
    local secOfPart = {}
    for k, sec in ipairs(model:Sections()) do
        local rec = model.route.rx[model:RxStepOf(sec.first) or 0]
        if rec and secOfPart[rec.p] == nil then secOfPart[rec.p] = k end
    end
    local last
    for n, rec in ipairs(model.route.rx) do
        local k = secOfPart[rec.p]
        local state = k and model:RxStepState(n)
        if state and (state == "current" or state == "along" or (state == "open" and db.showNext) or (state == "done" and db.showDone)) then
            if last ~= k then items[#items + 1] = { header = k }; last = k end
            items[#items + 1] = { step = model:RxRows(n)[1], rx = n, state = state }
        end
    end
    return items
end

-- The whole route as the list shows it: a header where each part starts, then its steps, by state and the
-- Done / Next toggles (user, 2026-11-13: see the steps behind you and the ones ahead, like RestedXP).
function Gu.ListItems(model, states)
    if model.rxp and model.RxStepState then return RxListItems(model) end
    local items, db = {}, Gu.DB()
    for k, sec in ipairs(model:Sections()) do
        local headed = false
        for i = sec.first, sec.last do
            local state = states[i]
            if state == "current" or state == "along" or (state == "open" and db.showNext) or ((state == "done" or state == "passed") and db.showDone) then
                if not headed then items[#items + 1] = { header = k }; headed = true end
                items[#items + 1] = { step = i }
            end
        end
    end
    return items
end

-- "Step 45  The Mills Overrun  49, 42": the zone and route share are in the progress row above, and the kind is
-- the icon and the stripe (user, 2026-11-13: the block repeated itself).
local function Header(model, group, first)
    local i = group[1]
    local number = #group > 1 and string.format("%d + %d", i, group[#group]) or tostring(i)
    if model.RxStepOf then
        -- RestedXP's card: "Step N" (its number in the part) on the pointer's step only; side steps have no tag.
        local n = model:RxStepOf(i)
        if not first then return "" end
        return string.format(L["|cffffd100Step %s|r"], tostring(model.RxNumber and model:RxNumber(n) or n))
    end
    local d = DufforthTweaksHelperGuide.Describe(model, i)
    local quest = d and d.quest and ("  |cffd0d0d0" .. d.quest .. "|r") or ""
    local _, x, y = model:Place(i)
    local at = x and string.format(L["  |cff888888%d, %d|r"], math.floor(x + 0.5), math.floor(y + 0.5)) or ""
    return string.format(first and L["|cffffd100Step %s|r%s%s"] or L["|cffaaaaaaStep %s|r%s%s"], number, quest, at)
end

-- The blocks; the first always, the others only while they fit (a small box shows only your step).
function Gu.DrawErrands(f, errands, w, top)
    for k, r in ipairs(f.errandRows) do
        local e = errands[k]
        r.errand = e
        if e then
            r.icon:SetTexture(e.icon)
            r.label:SetText(e.action)
            r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top); r:SetWidth(w - 2 * Gu.PAD + 8); r:Show()
            top = top - Gu.ERRAND_H - 2
        else
            r:Hide()
        end
    end
    return top
end

function UI.ErrandClicked(e)
    if not e or not e.x then return end
    local map = DufforthTweaksHelperGuideData.uiMaps[e.zone]
    if map then UI.override = { map = map, x = e.x, y = e.y, zone = e.zone, text = e.action } end
    UI.Refresh()
end

-- ---- The target bar and the quest item bar (user, 2026-11-28, "like RXP": RestedXP's Active Targets and Active
-- Items frames) ----
-- Two bars of secure buttons, each dragged by its title tab and saved per character, each shown only while your
-- step has something for it. The game allows showing, hiding, moving and changing them only out of combat.
local BAR_SIZE, BAR_BUTTONS, BAR_GAP, BAR_TAB = 30, 6, 4, 12
-- RestedXP's placeholders (Targeting.lua: mobPlaceholder 135274 Inv_sword_04 for monsters and rares, targetPlaceholder
-- 2056011 Ui_chat for people to talk to); the monster's own portrait once you see it (UI.ShowPortrait), like RestedXP.
local TARGET_ICONS = { mob = 135274, us = 135274, tg = 2056011 }
UI.TARGET_ICONS = TARGET_ICONS

local function Locked() return InCombatLockdown and InCombatLockdown() end

local function BarButton(parent, name, k)
    local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
    b:SetSize(BAR_SIZE, BAR_SIZE)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", (k - 1) * (BAR_SIZE + BAR_GAP), 0)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp", "AnyDown") end -- works with "cast on key down" too
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints()
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.2)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    return b
end

local function StopBar(bar)
    if not bar.moving then return end
    bar.moving = false
    bar:StopMovingOrSizing()
    local x, y = tonumber((bar:GetLeft())), tonumber((bar:GetTop()))
    if not (x and y) then return end
    local c = UI.CharData()
    c.bars = c.bars or {}
    c.bars[bar.key] = { x, y }
    bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

local function MakeBar(f, key, name, title, buttonName)
    local bar = CreateFrame("Frame", name, UIParent)
    bar.key, bar.count, bar.moving = key, 0, false
    bar:SetSize(BAR_SIZE, BAR_SIZE); bar:SetPoint("CENTER", UIParent, "CENTER") -- placed by UI.PlaceSecure
    if bar.SetDontSavePosition then bar:SetDontSavePosition(true) end
    bar:SetMovable(true); bar:SetClampedToScreen(true); bar:EnableMouse(true)
    bar.title = CreateFrame("Button", nil, bar)
    bar.title:SetSize(44, BAR_TAB); bar.title:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 1)
    bar.title.bg = bar.title:CreateTexture(nil, "BACKGROUND"); bar.title.bg:SetAllPoints(); bar.title.bg:SetColorTexture(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.95)
    bar.title.text = Gu.Font(bar.title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 10)
    bar.title.text:SetPoint("CENTER"); bar.title.text:SetText(title)
    for _, handle in ipairs({ bar, bar.title }) do
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function()
            if Locked() then return end
            bar.moving = true
            bar:StartMoving()
        end)
        handle:SetScript("OnDragStop", function() StopBar(bar) end)
    end
    bar.buttons = {}
    for k = 1, BAR_BUTTONS do
        bar.buttons[k] = BarButton(bar, buttonName .. (k == 1 and key == "target" and "" or k), k)
    end
    bar:Hide()
    if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
        DufforthTweaksHelper.RegisterMovable({ label = title, get = function() return bar end,
            enter = function(b) b:Show() end, leave = function() UI.Refresh() end })
    end
    return bar
end

function UI.BuildBar(f)
    f.questBar = MakeBar(f, "target", "DufforthTweaksHelperGuideBar", L["Targets"], "DufforthTweaksHelperGuideTarget")
    f.itemBar = MakeBar(f, "item", "DufforthTweaksHelperGuideItemBar", L["Items"], "DufforthTweaksHelperGuideItem")
    for _, b in ipairs(f.questBar.buttons) do
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(L["Target "] .. (self.who or "?"), 1, 1, 1)
            GameTooltip:AddLine(L["Works when it's close enough to see."], 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
    end
    for _, b in ipairs(f.itemBar.buttons) do
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if self.itemID and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetText(L["Quest item"]) end
            GameTooltip:Show()
        end)
    end
end

-- A fight starts: the game won't let a drag finish later.
function UI.StopBars()
    if not Gu.box then return end
    StopBar(Gu.box.questBar); StopBar(Gu.box.itemBar)
end

-- Each bar shows while it has buttons and the guide is on screen.
function UI.ShowBars()
    if not Gu.box then return end
    if Locked() then return end
    if not UI.GuideOn() then Gu.box.questBar:Hide(); Gu.box.itemBar:Hide(); return end
    local hidden = not Gu.DB().shown or UI.Hidden()
    local editing = DufforthTweaksHelper and DufforthTweaksHelper.EditMode and DufforthTweaksHelper.EditMode()
    for _, bar in ipairs({ Gu.box.questBar, Gu.box.itemBar }) do
        bar:SetShown(editing or (not hidden and bar.count > 0))
    end
end

-- Who the step is about: the monster to kill or loot from, or the NPC to talk to.
function UI.TargetName(model, i)
    local step = i and model.steps[i]
    if not step then return nil end
    local S = DufforthTweaksHelperGuide.STEP
    local who = model:TalkTo(i)
    if who then return who end
    if step[S.KIND] == "flight" then return string.match(step[S.TEXT] or "", "from (.+)$") end
    local g = model:Goal(i)
    if g then
        if g[1] == "kill" then return g[2] end
        if g[1] == "collect" and g[7] and g[7] ~= "" then return g[7] end
    end
    return nil
end

-- A quest's own item to use on its objective (the game's quest log knows it): itemID, icon, name; nil when none.
function UI.QuestItemFor(questID)
    if not (questID and C_QuestLog and C_QuestLog.GetLogIndexForQuestID and GetQuestLogSpecialItemInfo) then return nil end
    local okI, index = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
    if not (okI and index) then return nil end
    local ok, link, icon = pcall(GetQuestLogSpecialItemInfo, index)
    if not (ok and link) then return nil end
    local id = tonumber(string.match(link, "item:(%d+)"))
    local name = string.match(link, "%[(.-)%]") or "?"
    return id, icon, name
end

-- The hint on a step card (user, 2026-11-15: "an icon that suggests use the item on the quest objective").
function UI.UseItemHint(questID)
    local id, icon, name = UI.QuestItemFor(questID)
    if not id then return nil end
    return string.format(L["|T%s:14|t |cffffd100Use %s|r (item bar)"], tostring(icon or "Interface\\Icons\\INV_Misc_QuestionMark"), name)
end

-- The items your step needs you to use now, and nothing else (user, 2026-11-28: "im seeing icons im not going to
-- use yet"): the quest's own item of an open objective, RestedXP's .use items, the item that starts the quest or
-- your Hearthstone on a hearth step.
function UI.NeededItems(model, current)
    local out, seen = {}, {}
    local count = (UI.adapter and UI.adapter.itemCount) or (C_Item and C_Item.GetItemCount) or GetItemCount
    local function iconOf(id)
        local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
        return get and get(id)
    end
    local function add(id, icon)
        if id and not seen[id] then seen[id] = true; out[#out + 1] = { id = id, icon = icon or iconOf(id) } end
    end
    local function have(id) if id and count and (count(id) or 0) > 0 then add(id) end end
    local function questItem(r)
        local row = r and model.steps[r]
        if row and row[1] == "do" then add(UI.QuestItemFor(row[2])) end
    end
    local d = current and DufforthTweaksHelperGuide.Describe(model, current)
    if d then have(d.useItem) end
    questItem(current)
    if model.rxp and model.RxActive then
        for _, n in ipairs(model:RxActive()) do
            for _, r in ipairs(model:RxOpenRows(n)) do questItem(r) end
        end
    end
    if model.RxItems then
        for _, id in ipairs(model:RxItems()) do have(id) end
    end
    return out
end

-- The names to target: RestedXP's NPCs and monsters of the active steps (like the "DTH Target" macro), seen on a
-- nameplate first; elsewhere who the step is about.
function UI.NeededTargets(model, current)
    local rxui = DufforthTweaksHelperGuideRxUI
    local names = model.RxTargets and model:RxTargets() or {}
    if names[1] and rxui and rxui.Order then names = rxui.Order(names, model) end
    local kinds = {}
    if model.rxp and model.RxScanNames then kinds = model:RxScanNames() end
    if not names[1] then
        local who = UI.TargetName(model, current)
        if who then
            local row = model.steps[current]
            names, kinds = { who }, { [who] = (row[1] == "do") and "mob" or "tg" }
        end
    end
    return names, kinds
end

-- A bar with a saved place goes there; otherwise it follows the box on the screen (targets right under it, items
-- under them), without being anchored to it, so the box itself can hide or minimize in a fight.
-- Where a bar's top-left goes, in the bar's own units: the box's bottom-left, 4 px lower.
function UI.BarSpot(left, bottom, boxScale, barScale)
    local r = boxScale / ((barScale and barScale > 0) and barScale or 1)
    return left * r, bottom * r - 4
end

function UI.PlaceSecure(f)
    if Locked() then return end
    local s = (tonumber((f:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local left, bottom = tonumber((f:GetLeft())), tonumber((f:GetBottom()))
    local saved = UI.CharData().bars or {}
    local below = BAR_TAB
    for _, bar in ipairs({ f.questBar, f.itemBar }) do
        if bar and not bar.moving then
            local p = saved[bar.key]
            if p then
                bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2])
            elseif left and bottom then
                -- Under the box (user, 2026-11-27: the box sits at the screen's left edge). The bar has its own
                -- scale, so convert screen pixels into its units.
                local x, y = UI.BarSpot(left, bottom, tonumber((f:GetEffectiveScale())) or 1, tonumber((bar:GetEffectiveScale())) or 1)
                bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y - below)
            end
            below = below + BAR_SIZE + BAR_TAB + 4
        end
    end
end

function UI.UpdateBar(f, model, current)
    if not f.questBar or Locked() then return end
    local rxui = DufforthTweaksHelperGuideRxUI
    local names, kinds = {}, {}
    local items = {}
    if current then
        names, kinds = UI.NeededTargets(model, current)
        items = UI.NeededItems(model, current)
    end
    for k, b in ipairs(f.questBar.buttons) do
        local who = names[k]
        b.who = who
        if who then
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", rxui and ("/cleartarget\n" .. rxui.MacroText({ who })) or ("/cleartarget\n/targetexact " .. who))
            if b.portraitOf ~= who then
                b.icon:SetTexture(TARGET_ICONS[kinds[who] or "mob"] or TARGET_ICONS.mob)
                b.portraitOf = false
            end
            b:Show()
        else
            b:Hide()
        end
    end
    for k, b in ipairs(f.itemBar.buttons) do
        local it = items[k]
        b.itemID = it and it.id
        if it then
            b:SetAttribute("type", "item"); b:SetAttribute("item", "item:" .. it.id)
            b.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            b:Show()
        else
            b:Hide()
        end
    end
    for bar, n in pairs({ [f.questBar] = #names, [f.itemBar] = #items }) do
        bar.count = math.min(n, BAR_BUTTONS)
        bar:SetWidth(math.max(1, bar.count) * (BAR_SIZE + BAR_GAP) - BAR_GAP)
    end
    UI.ShowBars()
end

-- The target's own picture on its button once you see it (nameplate, mouse-over or target), like RestedXP's
-- Active Targets (SetPortraitTexture on its button); the button keeps it while the same name stays on it.
function UI.ShowPortrait(name, unit)
    local f = Gu.box
    local bar = f and f.questBar
    if not (bar and name and unit and SetPortraitTexture) then return false end
    for _, b in ipairs(bar.buttons) do
        if b.who == name then
            if pcall(SetPortraitTexture, b.icon, unit) then b.portraitOf = name; return true end
        end
    end
    return false
end

-- One line of a RestedXP step in its card: a check box and the line's text.
local function LineItem(b, k)
    local it = b.items[k]
    if it then return it end
    it = CreateFrame("Frame", nil, b)
    it.check = CreateFrame("Button", nil, it)
    it.check:SetSize(14, 14); it.check:SetPoint("TOPLEFT", 0, 0)
    it.check.box = it.check:CreateTexture(nil, "ARTWORK"); it.check.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    it.check.mark = it.check:CreateTexture(nil, "OVERLAY"); it.check.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    for _, t in ipairs({ it.check.box, it.check.mark }) do -- the picture is mostly margin: drawn 4 px past the button
        t:SetPoint("TOPLEFT", it.check, "TOPLEFT", -4, 4); t:SetPoint("BOTTOMRIGHT", it.check, "BOTTOMRIGHT", 4, -4)
    end
    it.check:SetScript("OnClick", function(self) if self.row and not self.locked then UI.ToggleStep(self.row) end end)
    it.check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.locked and L["Done: the game says so."] or L["Tick this line when you've done it; click again to undo."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    it.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    it.text = Gu.Font(it:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), 11)
    it.text:SetPoint("TOPLEFT", 18, 0); it.text:SetJustifyH("LEFT")
    if it.text.SetSpacing then it.text:SetSpacing(1) end
    b.items[k] = it
    return it
end

-- One line of a RestedXP step as RestedXP writes it: its own text (colours and icons kept) or RestedXP's default for
-- that kind ("Accept <quest>", "<item>: 1/3", the objective's progress); names, never ids.
function UI.RxLineText(model, r, adapter, said)
    local text = UI.RawLineText(model, r, adapter, said)
    return model.Colorize and model.Colorize(text) or text
end

function UI.RawLineText(model, r, adapter, said)
    local row = model.steps[r]
    if not row then return "" end
    local kind, id, a = row[1], row[2], row[12] or {}
    local d = DufforthTweaksHelperGuide.Describe(model, r)
    local icon = DufforthTweaksHelperGuide.Inline(d and d.icon) .. " "
    local title = (id and id > 0 and model.Title and model:Title(id)) or (d and d.quest) or ""
    if kind == "collect" then
        local name = a.nm
        if not name and a.i then
            if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(a.i) end
            if not name and GetItemInfo then name = GetItemInfo(a.i) end
        end
        local have = adapter and adapter.itemCount and adapter.itemCount(a.i) or 0
        local count = string.format("%d/%d", math.min(have, a.n or 1), a.n or 1)
        if said then return icon .. said .. "\n" .. count end
        return icon .. (name or L["Item"]) .. ": " .. count
    end
    if said then return icon .. said end
    if kind == "do" and model.rxp then
        -- RestedXP (functions.lua complete): the quest log's objective line as the game writes it, "0/10 Dun Garok
        -- Mountaineer slain" (user, 2026-11-28 screenshot); without it, the objective's name.
        local list = adapter and adapter.objectives and adapter.objectives(id) or {}
        local o = list[row[8] or 0]
        if type(o) == "table" and type(o.text) == "string" and o.text ~= "" then return icon .. o.text end
        local action = Gu.StepText(model, r, adapter)
        return action
    end
    if kind == "accept" and title ~= "" then return icon .. L["Accept "] .. title end
    if kind == "turnin" and title ~= "" then return icon .. L["Turn in "] .. title end
    if kind == "abandon" and title ~= "" then return icon .. L["Abandon "] .. title end
    local action, lines = Gu.StepText(model, r, adapter)
    if kind == "do" and lines ~= "" then return lines end
    if row[7] and row[7] ~= "" then return icon .. row[7] end
    return action .. (lines ~= "" and ("\n" .. lines) or "")
end

-- RestedXP's "Step N" tab (RXPGuides GuideWindow.lua: a 17 px bordered label, 7 right of and 5 above the card's top
-- left corner; the step's lines start under it). Drawn by hand inside the card, the label overlapped the first line
-- (user, 2026-11-28: "we have the answer in the rested xp addon").
local TAB_H, TAB_X, TAB_UP, TAB_ROOM = 17, 7, 5, 2
local function StepTab(b, head)
    if not head or head == "" then
        if b.tab then b.tab:Hide(); b.tabEdge:Hide() end
        return false
    end
    if not b.tab then
        b.tabEdge = b:CreateTexture(nil, "ARTWORK", nil, 0); b.tabEdge:SetColorTexture(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
        b.tab = b:CreateTexture(nil, "ARTWORK", nil, 1); b.tab:SetColorTexture(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 1)
        b.tabEdge:SetPoint("TOPLEFT", b.tab, "TOPLEFT", -1, 1); b.tabEdge:SetPoint("BOTTOMRIGHT", b.tab, "BOTTOMRIGHT", 1, -1)
    end
    local width = (UI.TextWidth or UI.MeasureText)(b.header, head)
    b.tab:ClearAllPoints(); b.tab:SetPoint("TOPLEFT", b, "TOPLEFT", TAB_X, TAB_UP); b.tab:SetSize(width + 10, TAB_H)
    b.header:ClearAllPoints(); b.header:SetPoint("LEFT", b.tab, "LEFT", 5, 0); b.header:SetWidth(width + 2)
    b.tab:Show(); b.tabEdge:Show()
    return true
end

-- RestedXP's step frame: every line of step n with its own check box (ticked and locked when the game says it's
-- done, ticked by you otherwise; RestedXP's SetElementComplete), then the advice. Returns the card's height.
-- Compact (user, 2026-11-28): "Step N" only on your step, in its tab; advice on one row; `corner`: the card holds
-- the "=" and "_" icons, so its first row ends left of them.
local CORNER = 22
local function RxLines(b, model, adapter, n, inner, advice, corner)
    b.check:Hide(); b.action:SetText(""); b.lines:SetText("")
    local y = -3
    if StepTab(b, b.header:GetText()) then
        y = -(TAB_H - TAB_UP + TAB_ROOM)
        corner = false -- the lines start below the icons
    end
    -- RestedXP's order: its text lines (no check box) and the lines you act on (a check box each).
    local shown = model.RxDisplay and model:RxDisplay(n) or {}
    for k, line in ipairs(shown) do
        local it = LineItem(b, k)
        local text, r = line.text, line.row
        if r then
            local state = model:RxLineState(r)
            text = UI.RxLineText(model, r, adapter, line.said)
            if state ~= "open" then text = Gu.DONE_COLOR .. Gu.Plain(text) .. "|r" end
            it.check.row, it.check.locked = r, state == "game"
            it.check.mark:SetShown(state ~= "open")
            it.check:SetAlpha(state == "game" and 0.5 or 1)
            it.check:Show()
        else
            it.check.row = false
            it.check:Hide()
        end
        local width = inner - 18 - ((k == 1 and corner) and CORNER or 0)
        it.text:SetWidth(width); it.text:SetText(text)
        local h = math.max(13, Gu.Height(it.text, text))
        it:ClearAllPoints(); it:SetPoint("TOPLEFT", b, "TOPLEFT", 8, y); it:SetSize(width + 18, h); it:Show()
        y = y - h - 1
    end
    for k = #shown + 1, #b.items do b.items[k]:Hide() end
    b.fullAdvice = advice ~= "" and advice or false
    local row = (advice:gsub("\n", "  "))
    if b.advice.SetWordWrap then b.advice:SetWordWrap(false) end
    b.advice:SetWidth(inner); b.advice:SetText(row)
    b.advice:ClearAllPoints(); b.advice:SetPoint("TOPLEFT", b, "TOPLEFT", 8, y)
    return -y + (row ~= "" and Gu.Height(b.advice, row) + 1 or 0) + 1
end

function Gu.DrawBlocks(f, model, adapter, blocks, w, top, bottom)
    local inner, fits = w - 2 * Gu.PAD - 12, true
    -- One card per step (user, 2026-11-15); the trip's cards are always drawn, the next ones while they fit.
    local trip = math.max(1, blocks.trip or 1)
    for k = 1, math.max(Gu.ACTIVE, #blocks, #f.blocks) do
        f.blocks[k] = f.blocks[k] or Gu.Block(f)
        local b, group = f.blocks[k], blocks[k]
        if group then
            local action, lines, note, kind = Gu.GroupText(model, group, adapter)
            local c = Gu.KIND[kind] or Gu.KIND.travel
            b.group = group
            local isCurrent = group[1] == model:Current() or (k == 1 and not blocks.trip)
            if model.rxp and model.RxAt then isCurrent = model:RxStepOf(group[1]) == model:RxAt() end
            b.header:SetText(Header(model, group, isCurrent))
            local band = isCurrent and Gu.BAND_CURRENT or Gu.BAND_NEXT
            b.band:SetColorTexture(band[1], band[2], band[3], 1)
            -- Waits on an earlier step (user, 2026-11-14: a hand-in looked doable before its objectives): gray, with a
            -- gray question mark and which step comes first.
            local waits = k > 1 and model:WaitsFor(group[1])
            -- Not for a pick-up right after handing in to the same NPC (one talk, two rows).
            local prev = blocks[k - 1] and blocks[k - 1][#blocks[k - 1]]
            if waits and prev and waits == prev and model:TalkTo(prev) and model:TalkTo(prev) == model:TalkTo(group[1]) then waits = nil end
            if waits then
                c = { 0.45, 0.45, 0.45 }
                b.header:SetText(b.header:GetText() .. (type(waits) == "number" and string.format(L["  |cff888888after step %d|r"], waits)
                    or L["  |cff888888after its objectives|r"]))
                action = "|T" .. Gu.WAIT_ICON .. L[":0|t |cff888888"] .. (Gu.Plain(action):gsub("^%s+", ""):gsub("\n%s+", "\n")) .. "|r"
                lines = lines ~= "" and ("|cff888888" .. Gu.Plain(lines) .. "|r") or lines
            end
            local advice = note and ("|cffffd100" .. note .. "|r") or ""
            local st = model.steps[group[1]]
            local useHint = st and st[1] == "do" and UI.UseItemHint(st[2])
            if useHint then advice = useHint .. (advice ~= "" and ("\n" .. advice) or "") end
            local legs = isCurrent and not model.rxp and model:Directions(group[1])
            if legs then
                -- One line (user, 2026-11-15: less text): "Route: Go to Orgrimmar: Undercity zeppelin › Zeppelin to Undercity › Fly to ..."
                local parts = {}
                for _, leg in ipairs(legs) do parts[#parts + 1] = leg.text end
                advice = advice .. (advice ~= "" and "\n" or "") .. L["|cff80b3ffRoute:|r "] .. "|cffd0d0d0" .. table.concat(parts, " > ") .. "|r"
            end
            local rxn = model.rxp and model.RxLineState and model:RxStepOf(group[1]) or nil
            b.rxStep = rxn or false
            local h
            if rxn then
                h = RxLines(b, model, adapter, rxn, inner, advice, false)
            else
                b.fullAdvice = false
                StepTab(b, nil)
                b.header:ClearAllPoints(); b.header:SetPoint("TOPLEFT", 8, -4)
                if b.advice.SetWordWrap then b.advice:SetWordWrap(true) end
                for _, it in ipairs(b.items) do it:Hide() end
                b.check:Show()
                b.advice:ClearAllPoints(); b.advice:SetPoint("TOPLEFT", b.lines, "BOTTOMLEFT", -20, -3)
                for _, fs in ipairs({ b.header, b.action, b.advice }) do fs:SetWidth(inner) end
                b.lines:SetWidth(inner - 20)
                b.action:SetText(action); b.lines:SetText(lines); b.advice:SetText(advice)
                h = 4 + Gu.Height(b.header, "x") + 3 + Gu.Height(b.action, action) + (lines ~= "" and 3 + Gu.Height(b.lines, lines) or 0)
                    + (advice ~= "" and 3 + Gu.Height(b.advice, advice) or 0) + 5
            end
            local up = (rxn and b.tab and b.tab:IsShown()) and TAB_UP or 0 -- room for the tab above the card
            if k > trip and (not fits or top - up - h < bottom) then fits = false end
            if fits then
                top = top - up
                b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top); b:SetSize(w - 2 * Gu.PAD + 8, h); b:Show()
                top = top - h - (rxn and 1 or 3)
            else
                b:Hide()
            end
        else
            b:Hide()
        end
    end
    if not blocks[1] then
        local b = f.blocks[1]
        b.header:SetText(L["Leveling guide"]); b.action:SetText(L["Route finished. Well done!"]); b.lines:SetText(""); b.advice:SetText("")
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top); b:SetSize(w - 2 * Gu.PAD + 8, 40); b:Show()
        top = top - 43
    end
    return top, fits
end

-- The arrow's line: the first step's action, without the quest name after it, and how many more steps the
-- block holds (user, 2026-11-13: the arrow showed every grouped step with its quest name).
function UI.ArrowText(model, group, adapter)
    local d = DufforthTweaksHelperGuide.Describe(model, group[1])
    local action = string.gsub(d and d.action or "", "%s*|cffaaaaaa%(.-%)|r$", "")
    local more = #group > 1 and string.format(L[" |cffaaaaaa+%d more|r"], #group - 1) or ""
    return DufforthTweaksHelperGuide.Inline(d and d.icon) .. " " .. action .. more
end

-- Class, dungeon and gray quests: what each is, where its giver is, and what a click does.
local function Where2(e) return e.zone and string.format("%s %d, %d", e.zone, math.floor((e.x or 0) + 0.5), math.floor((e.y or 0) + 0.5)) or "?" end

local function QuestItem(e, kind, indent)
    local dungeon = e.dungeon and ("|cff73bfff" .. e.dungeon .. ":|r ") or ""
    return {
        text = string.format(L["%s%s%s%s |cffaaaaaa(level %d)|r"], indent, kind ~= "" and ("|cffc080ff" .. kind .. ":|r ") or "", dungeon, e.title, e.level),
        entry = e, kind = kind ~= "" and kind or L["Dungeon quest"], tipTitle = e.title,
        tip = { (e.dungeon and (L["For the dungeon "] .. e.dungeon .. ". ") or "") .. L["Level "] .. e.level .. ".",
                L["From "] .. (e.giver or "?") .. ", " .. Where2(e) .. ".",
                L["Click: a map pin and the arrow to "] .. (e.giver or L["the giver"]) .. L[" (click again to go back to your step)."] },
    }
end

local function ExtraItems(model)
    -- RestedXP's steps only (user, 2026-11-26): no class, dungeon, off-route, Forever or gray-quest rows of ours.
    if model.rxp then return {} end
    local items, db = {}, Gu.DB()
    for _, e in ipairs(model:ClassQuests()) do items[#items + 1] = QuestItem(e, L["Class quest"], "") end
    local dungeons = model:DungeonQuests()
    if #dungeons > 0 then
        items[#items + 1] = { toggle = "showDungeons", tipTitle = L["Dungeon quests"],
            text = string.format(L["|cff73bfff%s %d dungeon quest%s to pick up|r"], db.showDungeons and "[-]" or "[+]", #dungeons, #dungeons == 1 and "" or "s"),
            tip = { L["Quests for dungeons near your level, worth taking before you run the dungeon."], L["Click to list them; click one for a map pin and the arrow to its giver."] } }
        if db.showDungeons then for _, e in ipairs(dungeons) do items[#items + 1] = QuestItem(e, "", "    ") end end
    end
    -- Quests in your log the route doesn't plan (a random drop started it, you took it on your own): a row each; a
    -- click points the arrow at its next objective, or at the NPC once it's complete (user, 2026-11-14).
    -- Folded into one row (user, 2026-11-15 screenshot: ten "Your quest" rows crowded the box); open on demand.
    local off = model:OffRoute()
    if #off > 0 then
        items[#items + 1] = { toggle = "showOff", tipTitle = L["Other quests in your log"],
            text = string.format(L["|cffffd100%s %d other quests in your log|r"], db.showOff and "[-]" or "[+]", #off),
            tip = { L["Quests in your log this route doesn't plan. Click to list them; click one for the arrow."] } }
    end
    for _, e in ipairs(db.showOff and off or {}) do
        items[#items + 1] = { text = string.format(L["    |cffffd100Your quest:|r %s |cffaaaaaa(%s)|r"], e.title, e.giver or "?"),
            entry = e, kind = "Your quest", tipTitle = e.title,
            tip = { L["In your log, but not in this route (it starts from a random drop, or you took it yourself)."],
                    e.zone and (L["Next: "] .. (e.giver or "?") .. ", " .. Where2(e) .. ".") or L["Its place isn't in the data: read the quest text."],
                    L["Click: the arrow and a map pin there (click again to go back to your step)."] } }
    end
    -- Forever's own quests (not in the Classic data the route comes from): from your quest log (user, 2026-11-14).
    for _, q in ipairs(UI.ForeverQuests(model)) do
        items[#items + 1] = { text = L["|cffff9933Forever quest:|r "] .. q.title .. (q.progress ~= "" and (" |cffaaaaaa" .. q.progress .. "|r") or ""),
            tipTitle = q.title, forever = q,
            tip = { L["A quest Forever added: the guide has no route for it, so it follows your quest log."],
                    q.x and L["Click: the arrow points at it on your map."] or L["Its place isn't on this map."] } }
    end
    local gray = model:GrayInLog()
    if #gray > 0 then
        items[#items + 1] = { toggle = "showGray", tipTitle = L["Gray quests"],
            text = string.format(L["|cff9d9d9d%s Abandon %d gray quest%s|r"], db.showGray and "[-]" or "[+]", #gray, #gray == 1 and "" or "s"),
            tip = { L["Quests in your log far below your level give little experience."], L["Open your quest log (L) and abandon them to make room. Click to list them."] } }
        if db.showGray then
            for _, e in ipairs(gray) do
                items[#items + 1] = { text = "    |cff9d9d9d" .. e.title .. L[" (level "] .. e.level .. ")|r", tipTitle = e.title,
                    tip = { L["Gray: little experience left. Abandon it in your quest log (L)."] } }
            end
        end
    end
    return items
end

-- How tall the extras (class, dungeon, your own quests) would be at this width.
function Gu.ExtrasHeight(f, model, w)
    local total, items = 0, ExtraItems(model)
    for k, r in ipairs(f.extraRows) do
        local item = items[k]
        if not item then break end
        r.label:SetWidth(w - 2 * Gu.PAD - 4)
        total = total + Gu.Height(r.label, item.text) + 3
    end
    return total + (#items > 0 and 3 or 0)
end

function Gu.DrawExtras(f, model, w, top, bottom, fits)
    local items, y = ExtraItems(model), top
    for k, r in ipairs(f.extraRows) do
        local item = items[k]
        if item and fits then
            r.item = item
            r.label:SetWidth(w - 2 * Gu.PAD - 4); r.label:SetText(item.text)
            local h = Gu.Height(r.label, item.text) + 3
            if y - h < bottom then fits = false; r:Hide()
            else
                r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 2, y); r:SetSize(w - 2 * Gu.PAD + 4, h); r:Show()
                y = y - h
            end
        else
            r.item = nil; r:Hide()
        end
    end
    return y - (#items > 0 and 3 or 0), fits
end
