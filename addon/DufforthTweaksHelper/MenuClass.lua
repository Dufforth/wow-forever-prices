-- The class tab: the macro (MenuMacros.lua), pets, consumables, gear and the leveling log, with buttons between the views.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local DB, Header, Check, Button, RefreshMenu = K.DB, K.Header, K.Check, K.Button, K.RefreshMenu
local refreshers, classViews = K.refreshers, K.classViews

-- The leveling log (LevelLog.lua): on/off, what it kept, how to read it, Clear. Shown for every class.
local function BuildLevelLog(page)
    local log = DufforthTweaksHelperLevelLog
    local y = -4
    y = Header(page, y, L["Leveling log"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not log then
        Text(60):SetText(L["|cffff5555The leveling log didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(84):SetText(L["Saves what you do while leveling, for this character: quests, level ups, hearth, flights, deaths, vendors and trainers, zones, the guide's steps (done, skipped, back), idle and AFK time, and XP from kills, quests and rested. It never shows in chat.\nThe game writes it on /reload or logout. To read it, run |cffffd100tools/analyze_leveling_log.py|r on your game folder: it shows where the guide loses time and what to fix."])
    local summary = Text(44)
    refreshers[#refreshers + 1] = function()
        local s = log.Summary()
        summary:SetText(string.format(L["%d of %d events kept, covering %.1f hours.\nDeaths %d, steps skipped by hand %d, quests taken off the guide %d."],
            s.rows, s.max, (s.seconds or 0) / 3600, s.deaths, s.skips, s.offGuide))
    end
    y = Check(page, y, L["Log my leveling"], L["Keeps the last 5,000 events of this character; the oldest go first. Turn it off to stop logging; what's saved stays until you clear it."],
        function() return log.Options().on ~= false end, function(on) log.Options().on = on end)
    local clear = Button(page, y, L["Clear leveling log"], L["Deletes this character's leveling log. Other characters keep theirs."], function() log.Clear() end, 14, 190)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear leveling log ("] .. log.Count() .. ")") end
end

-- Your class's tab: consumables for every class; warriors and druids also get the macro, with a switch between them.
local function ShowClassView(view)
    for key, frame in pairs(classViews) do frame:SetShown(key == view) end
    DB().classView = view
    RefreshMenu()
end

-- Views of the class tab, in button order. Every view gets small buttons (top right) to the others.
local CLASS_VIEWS = {
    { key = "macro", label = L["Macro"], tip = L["The one-button DTH Warrior macro."],
      classes = { WARRIOR = L["The one-button DTH Warrior macro."], DRUID = L["The one-button DTH Druid macro."],
                  HUNTER = L["The one-button DTH Hunter macro and your fight log."],
                  PALADIN = L["The one-button DTH Paladin macro and your fight log."],
                  SHAMAN = L["The one-button DTH Shaman macro and your fight log."] } },
    { key = "pets", label = L["Pets"], classes = { HUNTER = L["Which pet to tame, its skills and where to learn new ranks."] } },
    { key = "consumables", label = L["Consumables"], tip = L["Food, elixirs and potions worth buying for your class, with AH prices."] },
    { key = "gear", label = L["Gear"], tip = L["Upgrades for what you wear, from the auction house and from quests you can do now."] },
    { key = "log", label = L["Log"], tip = L["Your leveling log: what you do while leveling, to improve the guide."] },
}

local function RestartNote(frame, what)
    local note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOPLEFT", 12, -30); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
    note:SetText(L["|cffffd100Restart the game to see "] .. what .. L[".|r The addon got new files, and the game only loads new files on a full restart, not a /reload."])
end

local function BuildClass(page)
    local token -- "x and f()" would keep only f's first value
    if UnitClass then token = select(2, UnitClass("player")) end
    local views = {}
    for _, v in ipairs(CLASS_VIEWS) do
        if not v.classes or v.classes[token] then
            local frame = CreateFrame("Frame", nil, page)
            frame:SetAllPoints(page)
            classViews[v.key] = frame
            if v.classes then v = { key = v.key, label = v.label, tip = v.classes[token] } end
            views[#views + 1] = v
            if v.key == "macro" then
                if token == "DRUID" then K.BuildDruid(frame) elseif token == "PALADIN" then K.BuildPaladin(frame) elseif token == "SHAMAN" then K.BuildShaman(frame) elseif token == "HUNTER" then K.BuildHunter(frame) else K.BuildWarrior(frame) end
            elseif v.key == "pets" then
                if DufforthTweaksHelperPets then DufforthTweaksHelperPets.BuildPanel(frame, K.PAGE_WIDTH) else RestartNote(frame, "the pet guide") end
            elseif v.key == "consumables" then
                if DufforthTweaksHelperConsumables then DufforthTweaksHelperConsumables.BuildPanel(frame, K.PAGE_WIDTH) else RestartNote(frame, "consumables") end
            elseif v.key == "log" then
                BuildLevelLog(frame)
            elseif v.key == "gear" then
                if DufforthTweaksHelperGear then DufforthTweaksHelperGear.BuildPanel(frame, K.PAGE_WIDTH) else RestartNote(frame, L["gear advice"]) end
            end
        end
    end
    -- Buttons to the other views, right-aligned on the title line.
    for _, v in ipairs(views) do
        local x = K.PAGE_WIDTH
        for i = #views, 1, -1 do
            local other = views[i]
            if other.key ~= v.key then
                local width = other.key == "consumables" and 96 or 64
                x = x - width - 4
                local b = Button(classViews[v.key], -2, other.label, other.tip, function() ShowClassView(other.key) end, x, width)
                b:SetHeight(20)
            end
        end
    end
    local wanted = DB().classView
    if not classViews[wanted] then wanted = classViews.macro and "macro" or "consumables" end
    ShowClassView(wanted)
end

K.ShowClassView, K.BuildClass = ShowClassView, BuildClass
