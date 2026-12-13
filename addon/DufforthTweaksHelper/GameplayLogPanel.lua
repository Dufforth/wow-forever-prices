-- The Logs panel: DufforthTweaksHelper.GameplayLog:BuildPanel(parent) (the Settings tab's Logs section calls it).
-- A character picker (every character logged), the last 24 hours / 7 days / all time, the recent fights (hover for
-- the opener, rotation and damage by spell), and Recommend: the advisor's suggestions with their evidence and
-- simulated gains on hover. It only shows; nothing here changes a macro or a setting.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local GL = DufforthTweaksHelperGameplayLog
local A = DufforthTweaksHelperGameplayAdvisor

local ROWS, ROW_H, LINE_H = 12, 16, 14

local function Tip(owner, lines)
    if not (GameTooltip and lines and #lines > 0) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(lines[1], 1, 0.82, 0, 1, true)
    for i = 2, #lines do GameTooltip:AddLine(lines[i], 1, 1, 1, true) end
    GameTooltip:Show()
end

local function Hover(frame, lines)
    frame:SetScript("OnEnter", function(self)
        local l = type(lines) == "function" and lines(self) or lines
        Tip(self, l)
    end)
    frame:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function Width(fs)
    local ok, w = pcall(function() return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() end)
    if ok and type(w) == "number" and w > 0 then return w end
    return string.len(fs:GetText() or "") * 6
end

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Button(parent, text, width, tip, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    Hover(b, { text, tip })
    return b
end

-- Every logged character, the one you play first, then by name.
function GL.Characters()
    local list, me = {}, GL.game.guid()
    for guid, c in pairs(GL.DB().chars) do list[#list + 1] = { guid = guid, c = c } end
    table.sort(list, function(a, b)
        if (a.guid == me) ~= (b.guid == me) then return a.guid == me end
        return tostring(a.c.name or a.guid) < tostring(b.c.name or b.guid)
    end)
    return list
end

local function Who(c)
    return string.format(L["%s, level %d %s"], tostring(c.name or "?"), c.level or 0, tostring(c.class or "?"))
end

function GL.BuildPanel(self, parent)
    if parent == nil and self ~= GL then parent = self end -- also works as GL.BuildPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints(parent)
    local state = { index = 1, mode = "fights", offset = 0, items = {} }
    panel.state = state

    local note = Text(panel, "GameFontNormalSmall")
    note:SetPoint("TOPLEFT", 8, -4)
    note:SetText(L["Every character's play is logged: fights, kills, quests and time. Recommend reads the logs."])
    if DufforthTweaksHelper and DufforthTweaksHelper.OneRow then DufforthTweaksHelper.OneRow(note, panel, (tonumber((parent:GetWidth())) or 504) - 16) end

    local who = Text(panel, "GameFontHighlight")
    local prev = Button(panel, "<", 24, L["Previous character"], function() state.index = state.index - 1; panel.Refresh() end)
    local nextB = Button(panel, ">", 24, L["Next character"], function() state.index = state.index + 1; panel.Refresh() end)
    prev:SetPoint("TOPLEFT", 8, -22)
    who:SetPoint("LEFT", prev, "RIGHT", 6, 0)
    local whoHover = CreateFrame("Frame", nil, panel)
    whoHover:SetPoint("TOPLEFT", who, "TOPLEFT"); whoHover:SetSize(220, 20)
    Hover(whoHover, function()
        local lines = { L["Characters logged"] }
        for _, e in ipairs(GL.Characters()) do lines[#lines + 1] = Who(e.c) end
        return lines
    end)
    local recommend = Button(panel, L["Recommend"], 100,
        L["Reads this character's logs and suggests changes, with the numbers and a simulated gain. It never changes your macros."],
        function() state.mode, state.offset = "recs", 0; panel.Refresh() end)
    recommend:SetPoint("TOPRIGHT", -8, -22)
    local fightsB = Button(panel, L["Fights"], 70, L["The last fights of this character."],
        function() state.mode, state.offset = "fights", 0; panel.Refresh() end)
    fightsB:SetPoint("RIGHT", recommend, "LEFT", -4, 0)
    nextB:SetPoint("RIGHT", fightsB, "LEFT", -8, 0)
    who:SetPoint("RIGHT", nextB, "LEFT", -4, 0) -- cut before the buttons; the hover names everyone

    -- Summary table: label + 3 windows.
    local cells = {}
    for r = 1, 9 do
        cells[r] = {}
        for col = 1, 4 do cells[r][col] = Text(panel, r == 1 and "GameFontNormalSmall" or "GameFontHighlightSmall") end
    end
    local heads = { "", L["24 hours"], L["7 days"], L["All time"] }
    local headTips = { nil, L["The last 24 hours."], L["The last 7 days."], L["Everything logged for this character."] }
    for col = 2, 4 do
        local h = CreateFrame("Frame", nil, panel)
        h:SetAllPoints(cells[1][col]); h:SetHeight(LINE_H)
        Hover(h, { heads[col], headTips[col] })
    end

    local listTitle = Text(panel, "GameFontNormalSmall")
    local empty = Text(panel, "GameFontDisableSmall")
    local rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetHeight(ROW_H)
        row.label = Text(row)
        row.label:SetPoint("LEFT", 2, 0)
        row.label:SetPoint("RIGHT", -2, 0)
        Hover(row, function(selfRow) return selfRow.tip end)
        rows[i] = row
    end
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        state.offset = math.max(0, math.min(state.offset - delta * 3, math.max(0, #state.items - (state.visible or ROWS))))
        panel.Refresh()
    end)

    local function Layout(top)
        local widths = { 0, 0, 0, 0 }
        for r = 1, 9 do for col = 1, 4 do widths[col] = math.max(widths[col], Width(cells[r][col])) end end
        -- Narrow window: the row names give up the room the numbers need (cut, whole on hover).
        local room, gap = (tonumber((panel:GetWidth())) or 504) - 16, 8
        local over = widths[1] + widths[2] + widths[3] + widths[4] + 3 * (gap + 4) - room
        if over > 0 then widths[1] = math.max(60, widths[1] - over) end
        if DufforthTweaksHelper and DufforthTweaksHelper.OneRow then
            for r = 1, 9 do DufforthTweaksHelper.OneRow(cells[r][1], panel, widths[1] + 4) end
            DufforthTweaksHelper.OneRow(listTitle, panel, room)
        end
        local x = 8
        for col = 1, 4 do
            for r = 1, 9 do
                local fs = cells[r][col]
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", x, top - (r - 1) * LINE_H)
                fs:SetWidth(widths[col] + 4)
            end
            x = x + widths[col] + gap
        end
        local y = top - 9 * LINE_H - 8
        listTitle:ClearAllPoints(); listTitle:SetPoint("TOPLEFT", 8, y)
        empty:ClearAllPoints(); empty:SetPoint("TOPLEFT", 12, y - 18); empty:SetPoint("RIGHT", -8, 0)
        for i, row in ipairs(rows) do
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 8, y - 16 - (i - 1) * ROW_H)
            row:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
        end
        -- As many rows as fit the space the Settings tab gives (no rows past the bottom).
        local ok, h = pcall(panel.GetHeight, panel)
        state.visible = ROWS
        if ok and type(h) == "number" and h > 0 then
            state.visible = math.max(1, math.min(ROWS, math.floor((h + y - 16) / ROW_H)))
        end
    end

    function panel.Refresh()
        local chars = GL.Characters()
        if #chars == 0 then
            who:SetText(L["No character logged yet"])
            state.items = {}
        else
            state.index = (state.index - 1) % #chars + 1
            local entry = chars[state.index]
            local c = entry.c
            who:SetText(Who(c))
            local now = GL.game.time()
            local summary = A.Summary(c, now)
            for col = 1, 4 do cells[1][col]:SetText(heads[col]) end
            for r, values in ipairs(summary) do
                for col = 1, 4 do cells[r + 1][col]:SetText(values[col]) end
            end
            if state.mode == "recs" then
                local recs, ctx = A.Recommend(c)
                state.items = {}
                for _, rec in ipairs(recs) do
                    local gain = rec.sim and string.format(L["  |cff60ff60+%.1f%% simulated|r"], rec.gain) or ""
                    local lines = A.RecLines(rec)
                    lines[#lines + 1] = L["|cff909090Simulated from your own logged fights: an estimate, not a promise. Nothing is changed for you.|r"]
                    state.items[#state.items + 1] = { text = rec.title .. gain, tip = lines }
                end
                listTitle:SetText(string.format(L["Recommendations from %d logged fights (hover for the numbers)"], #ctx.fights))
                empty:SetText(#ctx.fights < A.MIN_FIGHTS
                    and string.format(L["Not enough fights logged yet: %d of %d. Play a little and press Recommend again."], #ctx.fights, A.MIN_FIGHTS)
                    or L["Nothing to change: your logs show no clear gain."])
            else
                state.items = {}
                for _, f in ipairs(GL.Recent(c.fights, GL.FIGHTS)) do
                    state.items[#state.items + 1] = { text = A.FightLine(f, now), tip = A.FightTip(f) }
                end
                listTitle:SetText(L["Recent fights, newest first (hover for the opener and rotation)"])
                empty:SetText(L["No fights logged for this character yet: fight something and come back."])
            end
        end
        Layout(-48)
        empty:SetShown(#state.items == 0)
        for i, row in ipairs(rows) do
            local item = i <= state.visible and state.items[i + state.offset] or nil
            row:SetShown(item ~= nil)
            if item then row.label:SetText(item.text); row.tip = item.tip end
        end
    end

    panel:SetScript("OnShow", function() pcall(panel.Refresh) end)
    GL.onChange = function() if panel:IsShown() then pcall(panel.Refresh) end end
    pcall(panel.Refresh)
    return panel
end
