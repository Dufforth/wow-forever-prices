-- Leveling (Professions tab): the tab's controls and the events.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

local ROWS_TOP = -112
Leveling.LAYOUT = { title = -2, options = -26, views = -52, summary = -78, notice = -94, rows = ROWS_TOP, rowHeight = Lv.ROW_HEIGHT }

-- Builds the tab inside `parent` (the window's Leveling tab).
function Leveling.BuildPanel(parent, width)
    Lv.panel = parent
    local LAY = Leveling.LAYOUT
    Lv.panel.prev = Lv.SmallButton(parent, "<", 24); Lv.panel.prev:SetPoint("TOPLEFT", 4, LAY.title)
    Lv.panel.prev:SetScript("OnClick", function() Lv.Cycle(-1) end)
    Lv.Tip(Lv.panel.prev, L["Previous profession"])
    Lv.panel.next = Lv.SmallButton(parent, ">", 24); Lv.panel.next:SetPoint("TOPRIGHT", -4, LAY.title)
    Lv.panel.next:SetScript("OnClick", function() Lv.Cycle(1) end)
    Lv.Tip(Lv.panel.next, L["Next profession"])
    Lv.panel.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Lv.panel.title:SetPoint("TOP", 0, LAY.title - 4)

    Lv.panel.boxes = {
        Lv.Check(parent, 4, LAY.options, "unlearned", L["Include recipes I don't know"], L["Also plans with recipes you don't know: from a capital city's trainer first, or listed on the auction house. No other trainer or vendor trips."]),
        Lv.Check(parent, 220, LAY.options, "resale", L["Count selling what I make"], L["Takes off what you get back without gambling: a vendor's price, or the auction price after the 5% cut for items that sell fast, only up to about a day of their sales. Untick to ignore selling."]),
    }

    Lv.panel.planButton = Lv.SmallButton(parent, L["Plan"], 56); Lv.panel.planButton:SetPoint("TOPLEFT", 6, LAY.views)
    Lv.panel.planButton:SetScript("OnClick", function() Lv.SetView(Lv.VIEW_PLAN) end)
    Lv.Tip(Lv.panel.planButton, L["What to craft at each skill, cheapest per point. Green recipes only when the whole route is cheaper with them; cooldown crafts are left out."])
    Lv.panel.shopButton = Lv.SmallButton(parent, L["Shopping list"], 96); Lv.panel.shopButton:SetPoint("LEFT", Lv.panel.planButton, "RIGHT", 4, 0)
    Lv.panel.shopButton:SetScript("OnClick", function() Lv.SetView(Lv.VIEW_SHOP) end)
    Lv.Tip(Lv.panel.shopButton, L["Everything to buy and learn for the whole plan, most expensive first. At a vendor, the auction house or your profession window, a button next to this buys, searches or crafts it."])
    -- One button for where you are: Buy at a vendor, Search next at the auction house, Craft at
    -- your profession window. Hidden anywhere else.
    Lv.panel.action = Lv.SmallButton(parent, L["Craft"], 116); Lv.panel.action:SetPoint("LEFT", Lv.panel.shopButton, "RIGHT", 8, 0)
    Lv.panel.action:Hide()
    Lv.panel.action:SetScript("OnClick", function()
        local action = Lv.current.action
        if not (action and action.enabled and action.run) then return end
        local ok, result = pcall(action.run)
        Lv.current.status = { at = Lv.Now(), text = ok and result or (L["|cffff5555That didn't work: "] .. tostring(result) .. "|r") }
        Leveling.Refresh()
    end)
    Lv.panel.action:SetScript("OnEnter", function(self)
        local action = Lv.current.action
        if not action then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(action.label, 1, 0.82, 0)
        for _, line in ipairs(action.tip or {}) do
            if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 0.8, 0.8, 0.8, 1, 1, 1)
            else GameTooltip:AddLine(line, 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    Lv.panel.action:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- The plan is kept until you ask for a new one (user, 2026-12-06).
    -- Build bracket plan / Rebuild (user, 2026-12-06): plans the whole bracket once, from today's prices, and keeps it.
    Lv.panel.replan = Lv.SmallButton(parent, L["Build bracket plan"], 112); Lv.panel.replan:SetPoint("TOPRIGHT", -4, LAY.views)
    Lv.panel.replan:SetScript("OnClick", function()
        if Lv.current.ctx and Lv.current.ctx.bracket then Leveling.BuildBracket() else Leveling.NewPlan() end
    end)
    Lv.Tip(Lv.panel.replan, L["Plans the whole bracket (1-75, 75-150, 150-225, 225-300) once, with the auction prices seen now, and keeps it: skill-ups only move you along its steps. Best pressed at the auction house. Rebuild makes a new one from your skill. It never buys anything."])
    Lv.panel.bracketButton = Lv.SmallButton(parent, "1-75", 56); Lv.panel.bracketButton:SetPoint("RIGHT", Lv.panel.replan, "LEFT", -4, 0)
    Lv.panel.bracketButton:SetScript("OnClick", function()
        local db = Lv.DB()
        db.bracketPick = db.bracketPick == 1 and 0 or 1
        Leveling.Refresh()
    end)
    Lv.Tip(Lv.panel.bracketButton, L["Which bracket the plan button builds: the one with your skill, or the next one. Click to switch."])
    Lv.panel.total = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Lv.panel.total:SetPoint("TOPRIGHT", -8, LAY.summary); Lv.panel.total:SetJustifyH("RIGHT") -- on the summary line, clear of the buttons

    Lv.panel.summary = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Lv.panel.summary:SetPoint("TOPLEFT", 8, LAY.summary); Lv.OneLine(Lv.panel.summary, width - 110) -- the total is at its right
    Lv.panel.notice = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Lv.panel.notice:SetPoint("TOPLEFT", 8, LAY.notice); Lv.OneLine(Lv.panel.notice, width - 16)
    -- Hovering the summary or notice shows the cost breakdown and every note in full.
    Lv.panel.noticeHover = CreateFrame("Frame", nil, parent)
    Lv.panel.noticeHover:SetPoint("TOPLEFT", 4, LAY.summary + 2); Lv.panel.noticeHover:SetSize(width - 8, 32)
    Lv.panel.noticeHover:EnableMouse(true)
    Lv.panel.noticeHover:SetScript("OnEnter", Lv.ShowSummaryTooltip)
    Lv.panel.noticeHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Crafting progress: a framed, colored bar in place of the summary and notice lines while a
    -- batch is crafting (blue), then green when done or red when stopped.
    local bar = CreateFrame("StatusBar", nil, parent)
    Lv.panel.progress = bar
    bar:SetPoint("TOPLEFT", 8, LAY.summary + 1); bar:SetSize(width - 16, 20)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(unpack(Lv.BAR_COLORS.crafting))
    bar:SetMinMaxValues(0, 1); bar:SetValue(0)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(bar); back:SetColorTexture(0, 0, 0, 0.7)
    -- A thin gold frame so it stands apart from the rows and buttons.
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 }, { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
        local edge = bar:CreateTexture(nil, "OVERLAY")
        edge:SetColorTexture(1, 0.82, 0, 0.9)
        edge:SetPoint(side[1], bar, side[1], 0, 0); edge:SetPoint(side[2], bar, side[2], 0, 0)
        if side[3] then edge:SetWidth(side[3]) else edge:SetHeight(side[4]) end
    end
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bar.label:SetPoint("LEFT", 6, 0); bar.label:SetJustifyH("LEFT"); Lv.OneLine(bar.label, width - 210)
    bar.count = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bar.count:SetPoint("RIGHT", -110, 0)
    bar.timeLeft = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.timeLeft:SetPoint("RIGHT", -6, 0); bar.timeLeft:SetJustifyH("RIGHT")
    bar.note = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.note:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2); Lv.OneLine(bar.note, width - 16)
    local sinceDraw = 0
    bar:SetScript("OnUpdate", function(_, elapsed)
        sinceDraw = sinceDraw + (elapsed or 0)
        if sinceDraw >= 0.1 then sinceDraw = 0; Lv.UpdateProgress() end
    end)
    bar:SetScript("OnShow", function() Lv.panel.total:Hide() end) -- the bar takes the summary line
    bar:SetScript("OnHide", function() Lv.panel.total:Show() end)
    Lv.panel.progress:Hide()

    Lv.panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Lv.panel.empty:SetPoint("TOPLEFT", 12, LAY.rows - 8); Lv.panel.empty:SetWidth(width - 24); Lv.panel.empty:SetJustifyH("LEFT")

    -- Rows fill the space down to the page bar.
    local height = parent.GetHeight and parent:GetHeight() or 0
    local count = height > 0 and math.floor((height + LAY.rows - 28) / Lv.ROW_HEIGHT) or Lv.VISIBLE_ROWS
    count = 20 -- more than fit; VisibleRows() decides how many show
    for i = 1, count do
        local line = CreateFrame("Button", nil, parent)
        line:SetSize(width - 8, Lv.ROW_HEIGHT)
        line:SetPoint("TOPLEFT", 4, LAY.rows - (i - 1) * Lv.ROW_HEIGHT)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        line.band = line:CreateTexture(nil, "BACKGROUND")
        line.band:SetPoint("TOPLEFT", 0, 0); line.band:SetPoint("BOTTOMRIGHT", 0, 0)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(26, 26); line.icon:SetPoint("LEFT", 2, 0)
        line.cost = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        line.cost:SetPoint("TOPRIGHT", -4, -3); line.cost:SetJustifyH("RIGHT")
        line.detail = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        line.detail:SetPoint("BOTTOMRIGHT", -4, 4); line.detail:SetJustifyH("RIGHT")
        local thisLine = line
        line.rowButton = Lv.SmallButton(line, L["Search"], 58)
        line.rowButton:SetPoint("RIGHT", -4, 0)
        line.rowButton:Hide()
        if line.rowButton.SetMotionScriptsWhileDisabled then line.rowButton:SetMotionScriptsWhileDisabled(true) end
        line.rowButton:SetScript("OnClick", function() pcall(Lv.RowButtonClick, thisLine.row) end)
        line.rowButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local craft = thisLine.row and thisLine.row.craft
            if craft then
                GameTooltip:AddLine(craft.label, 1, 0.82, 0)
                for _, text in ipairs(craft.tip) do GameTooltip:AddLine(text, 1, 1, 1, true) end
            else
                GameTooltip:SetText(Lv.placeNow.merchant and L["Shows this item in the vendor window."] or L["Opens this item on the auction house. You buy with the game's own buttons."], 1, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        line.rowButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- Fold or open a step's materials, or a craftable material's own materials.
        line.fold = CreateFrame("Button", nil, line)
        line.fold:SetSize(14, 14)
        line.fold.icon = line.fold:CreateTexture(nil, "ARTWORK"); line.fold.icon:SetAllPoints()
        line.fold:SetScript("OnClick", function() Leveling.ToggleFold(thisLine.row) end)
        line.fold:SetScript("OnEnter", function(self)
            local row = thisLine.row
            if not row then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.nestFold and (row.folded and L["Show what it takes to make it yourself"] or L["Hide what it takes to make it"])
                or (row.folded and L["Show this step's materials"] or L["Hide this step's materials"]), 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        line.fold:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line.fold:Hide()
        if line.RegisterForClicks then line:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        line:SetScript("OnClick", function(_, button)
            local row = thisLine.row
            if row and row.skipped then
                Leveling.Unskip(row.profession)
                return
            end
            if button == "RightButton" then
                local s = row and not row.done and (row.step or row.learn)
                if s then Leveling.Skip(s.recipe) end
                return
            end
            if row and row.earlierHeader then
                Lv.DB().showEarlier = not Lv.DB().showEarlier
                Leveling.Refresh()
                return
            end
            if row and row.done then return end
            if row and row.rank then
                if row.trainer then
                    local said = Leveling.PointAt(row.trainer)
                    if said then Lv.current.status = { at = Lv.Now(), text = said }; Leveling.Refresh() end
                end
                return
            end
            pcall(Lv.SearchRow, row)
        end)
        line.textWidth = width - 150
        line.name = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        line.name:SetPoint("TOPLEFT", 34, -3); Lv.OneLine(line.name, width - 150)
        line.sub = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        line.sub:SetPoint("BOTTOMLEFT", 34, 4); Lv.OneLine(line.sub, width - 150)
        line:SetScript("OnEnter", Lv.ShowRowTooltip)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Lv.lines[i] = line
    end
    Leveling.LAYOUT.rowCount = count

    Lv.panel.up = DufforthTweaksHelper.ArrowButton(parent, "up", function() Lv.Scroll(-Lv.VisibleRows()) end)
    Lv.panel.up:SetPoint("BOTTOMRIGHT", -30, 2)
    Lv.panel.down = DufforthTweaksHelper.ArrowButton(parent, "down", function() Lv.Scroll(Lv.VisibleRows()) end)
    Lv.panel.down:SetPoint("LEFT", Lv.panel.up, "RIGHT", 4, 0)
    Lv.panel.pageText = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Lv.panel.pageText:SetPoint("RIGHT", Lv.panel.up, "LEFT", -6, 0); Lv.panel.pageText:SetJustifyH("RIGHT")
    -- Bottom left: opening this tab with your profession window (on by default).
    local auto = Lv.Check(parent, 4, 0, "openWithProfession", L["Open with my profession window"],
        L["Opening a profession window (Leatherworking, Tailoring...) also opens this tab on that profession, and closing it closes this window again if it opened it. Hover a row for details; places are Classic estimates."])
    auto:ClearAllPoints(); auto:SetPoint("BOTTOMLEFT", 2, 2)
    Lv.panel.boxes[#Lv.panel.boxes + 1] = auto
    parent:EnableMouseWheel(true)
    parent:SetScript("OnMouseWheel", function(_, delta) Lv.Scroll(-delta) end)
    parent:HookScript("OnShow", Leveling.Refresh)
end

-- Opening a profession window shows that profession here.
local watcher = CreateFrame("Frame")
-- Unknown events are errors in some game versions (Forever has no CRAFT_SHOW): try each.
for _, event in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "SKILL_LINES_CHANGED", "GET_ITEM_INFO_RECEIVED",
    "TRADE_SKILL_CLOSE", "CRAFT_CLOSE", "MERCHANT_SHOW", "MERCHANT_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
    "TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
    "BAG_UPDATE_DELAYED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
    "PLAYERBANKSLOTS_CHANGED", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_FAILED" }) do
    pcall(watcher.RegisterEvent, watcher, event)
end
local redrawSoon, refreshSoon = false, false
local openedByProfession = false
-- Where-you-are events: which window opened or closed.
local PLACES = {
    MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    TRADE_SKILL_SHOW = { "tradeSkill", true }, CRAFT_SHOW = { "tradeSkill", true },
    TRADE_SKILL_CLOSE = { "tradeSkill", false }, CRAFT_CLOSE = { "tradeSkill", false },
    TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
}
local function RefreshSoon(delay)
    if refreshSoon then return end
    refreshSoon = true
    local function go() refreshSoon = false; Leveling.Refresh() end
    if C_Timer then C_Timer.After(delay, go) else go() end
end
-- A profession window opened: show that profession here, and open this tab on it.
local function ProfessionShown()
    local name = Leveling.OpenProfessionName()
    if name then Lv.DB().profession = name end
    local plans = false
    for _, known in ipairs(Lv.Professions()) do if known == name and not Lv.GATHERING[name] then plans = true end end
    if plans and Lv.DB().openWithProfession and DufforthTweaksHelperMenu_Toggle then
        local menu = _G.DufforthTweaksHelperMenu
        if not (menu and menu.IsShown and menu:IsShown()) then openedByProfession = true end
        DufforthTweaksHelperMenu_Toggle("leveling")
    end
    RefreshSoon(0.1)
end

local function OnEvent(_, event, unit, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_FAILED" then
        if unit == "player" then Lv.TrackCraft(event, select(2, ...)) end
        return
    end
    if event == "UNIT_SPELLCAST_INTERRUPTED" and unit == "player" then Lv.TrackCraft(event, select(2, ...)) end
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED" then
        local ok, kept = pcall(Leveling.ReadSearch, Lv.Market(), event, unit)
        if ok and kept then RefreshSoon(0.5) end
        return
    end
    local place = PLACES[event]
    if place then
        Lv.placeNow[place[1]] = place[2]
        Lv.current.status = nil
        Lv.busyUntil = 0 -- a wait for one window doesn't block another
    end
    -- What a trainer shows, saved for diagnosis (DB().trainerSeen): the user saw Learn greyed at a
    -- profession trainer (2026-11-12) and the cause has to come from the game, not a guess.
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        local function save()
            local seen = { at = time and time() or 0, event = event, signal = Lv.placeNow.trainer and true or false,
                classFrame = ClassTrainerFrame and ClassTrainerFrame.IsShown and ClassTrainerFrame:IsShown() and true or false,
                api = (GetNumTrainerServices and GetTrainerServiceInfo) and true or false, services = {} }
            if seen.api then
                seen.count = GetNumTrainerServices() or 0
                for i = 1, math.min(seen.count, 40) do
                    local name, sub, category = GetTrainerServiceInfo(i)
                    seen.services[#seen.services + 1] = tostring(name) .. " | " .. tostring(sub) .. " | " .. tostring(category)
                end
            end
            local skills = Leveling.ReadProfessions and Leveling.ReadProfessions() or {}
            local bs = skills.Blacksmithing
            seen.blacksmithing = bs and (bs.rank .. "/" .. bs.max) or "?"
            Lv.DB().trainerSeen = seen
        end
        pcall(save)
        if C_Timer then C_Timer.After(1, function() pcall(save) end) end -- the list can fill a moment later
    end
    if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" or event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED"
        or event == "PLAYERBANKSLOTS_CHANGED" or event == "MAIL_CLOSED" then
        if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" then pcall(Lv.SnapshotMail) end
        RefreshSoon(0.5) -- the list counts bank and mail too; throttled like the bags
        return
    end
    if event == "BAG_UPDATE_DELAYED" or event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if (event ~= "BAG_UPDATE_DELAYED" and unit ~= "player") then return end
        Lv.busyUntil = 0
        RefreshSoon(0.3) -- have/need counts follow your bags; does nothing while the tab is closed
        return
    end
    if event == "MERCHANT_CLOSED" or event == "AUCTION_HOUSE_CLOSED" or event == "TRADE_SKILL_CLOSE" or event == "CRAFT_CLOSE"
        or event == "MERCHANT_SHOW" or event == "AUCTION_HOUSE_SHOW"
        or event == "TRAINER_SHOW" or event == "TRAINER_CLOSED" or event == "TRAINER_UPDATE" then
        if (event == "TRADE_SKILL_CLOSE" or event == "CRAFT_CLOSE") and openedByProfession then
            -- It opened with the profession window, so it closes with it.
            openedByProfession = false
            local menu = _G.DufforthTweaksHelperMenu
            if menu and menu.Hide then menu:Hide() end
        end
        RefreshSoon(0.2)
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" then
        -- Many names arrive at once: redraw once, shortly after, and only while the tab is open.
        if Lv.waitingForNames and not redrawSoon and Lv.panel and Lv.panel:IsVisible() then
            redrawSoon = true
            local function redraw() redrawSoon = false; Lv.waitingForNames = false; pcall(Lv.Draw) end
            if C_Timer then C_Timer.After(0.2, redraw) else redraw() end
        end
        return
    end
    if event == "TRADE_SKILL_SHOW" or event == "CRAFT_SHOW" then
        if C_Timer then C_Timer.After(0.3, ProfessionShown) else ProfessionShown() end
        return
    end
    RefreshSoon(0.3)
end
watcher:SetScript("OnEvent", OnEvent)
Leveling.OnEvent = OnEvent
