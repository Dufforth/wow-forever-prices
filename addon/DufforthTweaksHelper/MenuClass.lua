-- The class tab: the macro (MenuMacros.lua), consumables and gear, with buttons between the views. The pet guide and the
-- leveling log views left it on 2026-12-06 (the log is in Settings now).

local K = DufforthTweaksHelperMenuKit
local L = K.L
local DB, Header, Check, Button, RefreshMenu = K.DB, K.Header, K.Check, K.Button, K.RefreshMenu
local refreshers, classViews = K.refreshers, K.classViews

-- Your class's tab: the One-button macro, consumables and gear, the same for every class.
local function ShowClassView(view)
    for key, frame in pairs(classViews) do frame:SetShown(key == view) end
    DB().classView = view
    RefreshMenu()
end

-- Views of the class tab, in button order. Every view gets small buttons (top right) to the others.
local CLASS_VIEWS = {
    { key = "macro", label = L["Macro"], tip = L["The one-button DTH Button macro and the next-spell icon."] },
    { key = "consumables", label = L["Consumables"], tip = L["Food, elixirs and potions worth buying for your class, with AH prices."] },
    { key = "gear", label = L["Gear"], tip = L["Upgrades for what you wear, from the auction house and from quests you can do now."] },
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
                K.BuildOneButton(frame)
            elseif v.key == "consumables" then
                if DufforthTweaksHelperConsumables then DufforthTweaksHelperConsumables.BuildPanel(frame, K.PAGE_WIDTH) else RestartNote(frame, "consumables") end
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
