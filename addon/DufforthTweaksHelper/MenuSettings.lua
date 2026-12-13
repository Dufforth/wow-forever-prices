-- The Settings tab (user, 2026-12-06): four views behind small buttons, like the class tab.
--   Features: an on/off switch for each feature that is still there.
--   Look: window scale, transparency, font size, icons.
--   Tabs: show or hide each tab, move it up or down, reset the order.
--   Logs: the leveling log (moved here from the class tab), the fight log, and a host for the new gameplay log.
-- The values and rules are in Settings.lua; this file only draws them and applies the look.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local DB, Header, Check, Button, Stepper, RefreshMenu = K.DB, K.Header, K.Check, K.Button, K.Stepper, K.RefreshMenu
local refreshers = K.refreshers
local S = DufforthTweaksHelperSettings

local settingsViews = {}
K.settingsViews = settingsViews

-- The tab's name on its button: the class tab carries your class's name.
function K.TabName(name)
    if name == "Class" then return (UnitClass and UnitClass("player")) or L["Class"] end
    return L[name]
end

-- ---- The look: scale, transparency, font size ----
-- Every font string under `root` is resized by `delta` points from its own first size, so a later change
-- starts from the same base and never adds up.
local function ApplyFont(root, delta)
    local function walk(frame, depth)
        if type(frame) ~= "table" or depth > 12 then return end
        if type(frame.GetRegions) == "function" then
            for _, r in ipairs({ frame:GetRegions() }) do
                if type(r) == "table" and type(r.GetFont) == "function" and type(r.SetFont) == "function" then
                    local font, size, flags = r:GetFont()
                    if font and type(size) == "number" then
                        if rawget(r, "dthLast") ~= size then rawset(r, "dthBase", size) end
                        local base = rawget(r, "dthBase")
                        local want = math.max(6, base + delta)
                        if want ~= size then r:SetFont(font, want, flags) end
                        rawset(r, "dthLast", want)
                    end
                end
            end
        end
        if type(frame.GetChildren) == "function" then
            for _, c in ipairs({ frame:GetChildren() }) do walk(c, depth + 1) end
        end
    end
    walk(root, 0)
end
K.ApplyFont = ApplyFont

function K.ApplyVisual()
    local menu = K.menu
    if not (menu and S) then return end
    if menu.SetScale then menu:SetScale(S.Scale()) end
    if menu.SetBackdropColor then
        local c = K.C.bg
        menu:SetBackdropColor(c[1], c[2], c[3], S.Alpha())
    end
    local delta = S.FontDelta()
    if delta ~= 0 or rawget(menu, "dthFontApplied") then
        ApplyFont(menu, delta)
        rawset(menu, "dthFontApplied", delta ~= 0 or nil)
    end
end

-- What a change does at once: the guide redraws; the window's own look is applied.
local function Changed()
    K.ApplyVisual()
    local ui = DufforthTweaksHelperGuideUI
    if ui and ui.Refresh then pcall(ui.Refresh) end
end

-- ---- Features ----
local function BuildFeatures(page)
    local y = -4
    y = Header(page, y, L["Features: on or off"])
    for _, f in ipairs(S.Features()) do
        local item = f
        local box
        y, box = Check(page, y, item.label, item.tip, item.get, function(on) item.set(on); Changed() end)
        if item.parent and box then -- a child option: indented, greyed out while its parent is off
            local parent = item.parent
            box:ClearAllPoints(); box:SetPoint("TOPLEFT", 30, y + 26)
            refreshers[#refreshers + 1] = function()
                local on = S.On(parent)
                if box.SetEnabled then box:SetEnabled(on) end
                if box.SetAlpha then box:SetAlpha(on and 1 or 0.45) end
            end
        end
    end
    y = Check(page, y, L["Minimap button"], L["Shows or hides the minimap button. If hidden, type /dufforth."],
        function() return K.MinimapShown() end, function(on) K.SetMinimapShown(on) end)
    local hh = DufforthTweaksHelperHealthHint
    if hh and hh.TIPS then -- the two limits of the health hints (HealthHint.lua)
        local function percent(v) return v .. "%" end
        y = Stepper(page, y, L["Heal hint: your health under"], hh.TIPS.heal, hh.HealLimit,
            function(v) S.Set("healHintLimit", v); hh.Limits() end, hh.LIMIT_MIN, hh.LIMIT_MAX, 5, percent)
        y = Stepper(page, y, L["Finisher hint: enemy health under"], hh.TIPS.finish, hh.FinishLimit,
            function(v) S.Set("finishHintLimit", v); hh.Limits() end, hh.LIMIT_MIN, hh.LIMIT_MAX, 5, percent)
    end
end

-- ---- Look ----
local function BuildLook(page)
    local y = -4
    y = Header(page, y, L["Look"])
    local function percent(v) return v .. "%" end
    y = Stepper(page, y, L["Window size"], L["Makes the whole window bigger or smaller."],
        function() return math.floor(S.Scale() * 100 + 0.5) end,
        function(v) S.Set("scale", v / 100); Changed() end, math.floor(S.SCALE_MIN * 100), math.floor(S.SCALE_MAX * 100), 5, percent)
    y = Stepper(page, y, L["Window opacity"], L["How solid the window's background is. Lower shows more of the game behind it."],
        function() return math.floor(S.Alpha() * 100 + 0.5) end,
        function(v) S.Set("alpha", v / 100); Changed() end, math.floor(S.ALPHA_MIN * 100), math.floor(S.ALPHA_MAX * 100), 5, percent)
    y = Stepper(page, y, L["Text size"], L["Makes the window's text larger or smaller than normal. 0 is normal."],
        function() return S.FontDelta() end,
        function(v) S.Set("fontDelta", v); Changed() end, S.FONT_MIN, S.FONT_MAX, 1,
        function(v) return v > 0 and ("+" .. v) or tostring(v) end)
    y = Check(page, y, L["Show icons"], L["Class icons next to each character in the Alts tab. Off: names only."],
        function() return S.On("icons") end, function(on) S.SetOn("icons", on); Changed() end)
    local note = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 12, y - 6); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
    note:SetText(L["Saved for the whole account. The guide box keeps its own size and look."])
end

-- ---- Tabs ----
local function BuildTabs(page)
    local y = -4
    y = Header(page, y, L["Tabs: show, hide and order"])
    local rows = {}
    local ROW = 26
    local order = {}
    local function Reload() order = S.Order(K.TABS) end
    for i = 1, #K.TABS do
        local r = {}
        r.box = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        r.box:SetSize(24, 24); r.box:SetPoint("TOPLEFT", 10, y - (i - 1) * ROW)
        r.label = r.box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.label:SetPoint("LEFT", r.box, "RIGHT", 4, 0)
        r.down = K.Flat(page, L["Down"], 48, 18)
        r.down:SetPoint("TOPRIGHT", -10, y - (i - 1) * ROW - 3)
        r.up = K.Flat(page, L["Up"], 40, 18)
        r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
        local row = i
        r.up:SetScript("OnClick", function() local n = order[row]; if n and S.Move(n, -1, K.TABS) then RefreshMenu() end end)
        r.down:SetScript("OnClick", function() local n = order[row]; if n and S.Move(n, 1, K.TABS) then RefreshMenu() end end)
        r.box:SetScript("OnClick", function(self)
            local n = order[row]
            if n and n ~= S.LAST then S.SetOn("tab:" .. n, self:GetChecked() and true or false); RefreshMenu() end
        end)
        r.box:SetScript("OnEnter", function(self) K.ShowTip(self, L["Ticked: the tab shows. Settings always shows, so you can bring a tab back."]) end)
        r.box:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = r
    end
    refreshers[#refreshers + 1] = function()
        Reload()
        for i, r in ipairs(rows) do
            local n = order[i]
            local last = n == S.LAST
            r.box:SetShown(n ~= nil); r.up:SetShown(n ~= nil and not last); r.down:SetShown(n ~= nil and not last)
            if n then
                r.label:SetText(K.TabName(n) .. (last and L[" (always last)"] or ""))
                r.box:SetChecked(S.TabOn(n))
                if last then r.box:Disable() else r.box:Enable() end
                r.up:SetEnabled(i > 1); r.down:SetEnabled(i < #order - 1)
            end
        end
    end
    local reset = Button(page, y - #K.TABS * ROW - 6, L["Reset order"],
        L["Puts the tabs back in the default order: Alts, your class, Professions, then the rest, with Settings last."],
        function() S.Reset() end, 14, 150)
    K.resetOrderButton = reset
end

-- ---- Logs ----
-- The leveling log (LevelLog.lua): on/off, what it kept, how to read it, Clear. Moved here from the class tab.
local function BuildLevelLog(page, y)
    local log = DufforthTweaksHelperLevelLog
    y = Header(page, y, L["Leveling log"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not log then
        Text(60):SetText(L["|cffff5555The leveling log didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return y
    end
    local about = Text(34)
    about:SetText(L["Saves what you do while leveling, for this character: quests, level ups, hearth, flights, deaths, vendors and trainers, zones, the guide's steps (done, skipped, back), idle and AFK time, and XP from kills, quests and rested. It never shows in chat.\nThe game writes it on /reload or logout. To read it, run |cffffd100tools/analyze_leveling_log.py|r on your game folder: it shows where the guide loses time and what to fix."])
    DufforthTweaksHelper.OneRow(about, page, K.PAGE_WIDTH - 34)
    local summary = Text(34)
    DufforthTweaksHelper.OneRow(summary, page, K.PAGE_WIDTH - 34)
    refreshers[#refreshers + 1] = function()
        local s = log.Summary()
        summary:SetText(string.format(L["%d of %d events kept, covering %.1f hours.\nDeaths %d, steps skipped by hand %d, quests taken off the guide %d."],
            s.rows, s.max, (s.seconds or 0) / 3600, s.deaths, s.skips, s.offGuide))
    end
    y = Check(page, y, L["Log my leveling"], L["Keeps the last 5,000 events of this character; the oldest go first. Turn it off to stop logging; what's saved stays until you clear it."],
        function() return log.Options().on ~= false end, function(on) log.Options().on = on end)
    local clear = Button(page, y, L["Clear leveling log"], L["Deletes this character's leveling log. Other characters keep theirs."], function() log.Clear() end, 14, 190)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear leveling log ("] .. log.Count() .. ")") end
    return y - 28
end

local function GameplayLog()
    local ns = DufforthTweaksHelper
    return (ns and ns.GameplayLog) or DufforthTweaksHelperGameplayLog
end

local function BuildLeveling(page) BuildLevelLog(page, -4) end

local function BuildLogs(page)
    local y = 0
    local gl = GameplayLog()
    local hasNew = gl and type(gl.BuildPanel) == "function"
    -- A container for the gameplay log panel (every class's fights).
    local host = CreateFrame("Frame", nil, page)
    host:SetPoint("TOPLEFT", 0, y); host:SetPoint("BOTTOMRIGHT", 0, 0)
    K.logHost = host
    if hasNew then
        local ok, err = pcall(function() gl:BuildPanel(host) end)
        if not ok then
            local note = host:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", 12, -4); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
            note:SetText(L["|cffff5555The gameplay log hit an error while opening. Please send this text:|r\n"] .. tostring(err))
        end
    end
end

-- ---- The tab ----
local VIEWS = {
    { key = "features", label = L["Features"], build = BuildFeatures, tip = L["On or off for each feature."] },
    { key = "look", label = L["Look"], build = BuildLook, tip = L["Window size, opacity, text size and icons."] },
    { key = "tabs", label = L["Tabs"], build = BuildTabs, tip = L["Show, hide and reorder the tabs."] },
    { key = "levellog", label = L["Leveling log"], build = BuildLeveling, tip = L["What was saved while leveling."] },
    { key = "logs", label = L["Logs"], build = BuildLogs, tip = L["The fight or gameplay log of every character."] },
}

-- Sections other modules registered (Settings.lua), plus the ones that announce themselves with a BuildSettings
-- function (Spell values), each only if it exists. They come after the built-in views.
local function ExtraViews()
    local out = {}
    for _, sec in ipairs(S.sections) do
        local build = sec.build
        out[#out + 1] = { key = "x:" .. sec.name, label = sec.name, tip = sec.name, build = function(frame) build(frame, K) end }
    end
    local ns = DufforthTweaksHelper
    local sv = (ns and ns.SpellValues) or DufforthTweaksHelperSpellValues
    if sv and type(sv.BuildSettings) == "function" then
        out[#out + 1] = { key = "spellValues", label = L["Spell values"], tip = L["Damage numbers on the action bar and the next-spell advisor."],
            build = function(frame) sv:BuildSettings(frame) end }
    end
    return out
end

local function ShowView(key)
    if not settingsViews[key] then key = "features" end
    for k, frame in pairs(settingsViews) do frame:SetShown(k == key) end
    DB().settingsView = key
    RefreshMenu()
end

function K.BuildSettings(page)
    for k in pairs(settingsViews) do settingsViews[k] = nil end
    if not S then
        local note = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        note:SetPoint("TOPLEFT", 12, -12); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
        note:SetText(L["|cffffd100Restart the game to use this tab.|r The addon got new files, and the game only loads new files on a full restart, not a /reload."])
        return
    end
    local views = {}
    for _, v in ipairs(VIEWS) do views[#views + 1] = v end
    for _, v in ipairs(ExtraViews()) do views[#views + 1] = v end
    -- Buttons share the strip: narrower when sections were added, so they stay inside the window.
    -- As wide as their names; when they don't all fit they shrink together and a cut name shows whole on hover.
    local made, total = {}, 0
    for i, v in ipairs(views) do
        local b = K.Flat(page, v.label, 60, 20)
        local fs = b:GetFontString()
        local w = fs and fs.GetUnboundedStringWidth and tonumber((fs:GetUnboundedStringWidth())) or #v.label * 6
        made[i] = { b = b, natural = math.ceil(w) + 14 }
        total = total + made[i].natural
    end
    local avail = K.PAGE_WIDTH - 12 - 4 * (#views - 1)
    local scale = total > avail and avail / total or 1
    local buttons, x = {}, 6
    for i, v in ipairs(views) do
        local b, width = made[i].b, math.floor(made[i].natural * scale)
        local fs = b:GetFontString()
        if fs and scale < 1 then fs:SetWidth(width - 4); if fs.SetWordWrap then fs:SetWordWrap(false) end end
        b:SetWidth(width)
        b:SetPoint("TOPLEFT", x, -2); x = x + width + 4
        b:SetScript("OnClick", function() ShowView(v.key) end)
        b:SetScript("OnEnter", function(self) K.ShowTip(self, v.label .. "\n" .. v.tip) end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        buttons[v.key] = b
        local frame = CreateFrame("Frame", nil, page)
        frame:SetPoint("TOPLEFT", 0, -28); frame:SetPoint("BOTTOMRIGHT", 0, 0)
        settingsViews[v.key] = frame
        local ok, err = pcall(v.build, frame)
        if not ok then
            local note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            note:SetPoint("TOPLEFT", 12, -12); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
            note:SetText(L["|cffff5555This tab hit an error while opening. Please send this text:|r\n"] .. tostring(err))
        end
    end
    refreshers[#refreshers + 1] = function()
        for k, b in pairs(buttons) do DufforthTweaksHelperUI.Select(b, DB().settingsView == k or (not DB().settingsView and k == "features")) end
    end
    ShowView(DB().settingsView)
end

K.ShowSettingsView = ShowView
