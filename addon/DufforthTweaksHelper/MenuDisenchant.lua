-- The Disenchant tab: its settings, and the gear worth crafting to disenchant (one view each).

local K = DufforthTweaksHelperMenuKit
local L = K.L
local PREFIX, DB, Header, Check, Stepper, Button = K.PREFIX, K.DB, K.Header, K.Check, K.Stepper, K.Button
local Flat, ShowTip, SetOn, RefreshMenu = K.Flat, K.ShowTip, DufforthTweaksHelperUI.SetOn, K.RefreshMenu
local refreshers, deViews = K.refreshers, K.deViews

-- The Disenchant tab only for a character with Enchanting (when professions can't be read, it stays).
local function HasEnchanting()
    local professions = DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    if professions == nil then return true end
    return professions.Enchanting ~= nil
end

-- Craft to disenchant for any character that crafts gear, Enchanting or not: it can send the
-- gear to a disenchanting alt (user, 2026-11-16). When professions can't be read, it stays.
local GEAR_CRAFTS = { "Blacksmithing", "Leatherworking", "Tailoring", "Engineering", "Enchanting" }
local function CraftsGear()
    local professions = DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    if professions == nil then return true end
    for _, name in ipairs(GEAR_CRAFTS) do
        if professions[name] then return true end
    end
    return false
end

local function KeepCount()
    local count = 0
    for _ in pairs((DB().autoDE or {}).keep or {}) do count = count + 1 end
    return count
end

local function BuildDisenchant(page)
    local y = -4
    y = Header(page, y, L["Item tooltips"])
    y = Check(page, y, L["Disenchant advice in item tooltips"], L["Item tooltips start with one line that says what pays most: auction house after its 5% cut (gold), vendor (gray) or disenchant (green), with the price. Works for every character; disenchanting shows only when it's worth knowing. Same as /dufforth de."],
        function() return DB().showDisenchant ~= false end, function(on) DufforthTweaksHelperDE.Toggle(on and "on" or "off") end)
    local tip = DufforthTweaksHelperDE.TooltipOptions
    y = Check(page, y, L["Show the details, not only the verdict"], L["Under the verdict, one line each for the auction house, the vendor and disenchanting, with the prices aligned. Untick for the verdict line alone."],
        function() return tip().details end, function(on) tip().details = on end)
    y = Check(page, y, L["Show the disenchant odds"], L["Each material disenchanting can give, with its chance, amount and price."],
        function() return tip().odds end, function(on) tip().odds = on end)
    y = Check(page, y, L["Details only while holding Shift"], L["Keeps tooltips short: the verdict always, the details while you hold Shift."],
        function() return tip().shift end, function(on) tip().shift = on end)
    y = y - 8
    -- The disenchant list settings, only for a character with Enchanting.
    local bags = CreateFrame("Frame", nil, page)
    bags:SetPoint("TOPLEFT", 0, y); bags:SetPoint("BOTTOMRIGHT", 0, 0)
    refreshers[#refreshers + 1] = function() bags:SetShown(HasEnchanting()) end
    page, y = bags, 0
    y = Header(page, y, L["Disenchant from your bags"])
    local auto = DufforthTweaksHelperAutoDE
    y = Stepper(page, y, L["Disenchant up to"], L["Higher qualities start unticked in the disenchant list. Uncommon (green) is the safe default; epics need a deliberate choice."],
        function() return auto.Options().maxQuality end, function(v) auto.Options().maxQuality = v end, 2, 4, 1, function(v) return auto.QUALITY_NAMES[v] end)
    y = Stepper(page, y, L["Highest item level"], L["Items above this item level start unticked. 0 means any level."],
        function() return auto.Options().maxLevel end, function(v) auto.Options().maxLevel = v end, 0, 100, 5, function(v) return v == 0 and L["any"] or tostring(v) end)
    y = Check(page, y, L["Untick items that sell for more on the auction house"], L["Uses the prices in your download: if the item's auction price, after the 5% cut, beats its disenchant value, it starts unticked."],
        function() return auto.Options().skipWorthMore end, function(on) auto.Options().skipWorthMore = on end)
    y = Check(page, y, L["Untick items a vendor pays more for"], L["If a vendor pays more than the disenchant value, the item starts unticked."],
        function() return auto.Options().skipVendor end, function(on) auto.Options().skipVendor = on end)
    Button(page, y, L["Open disenchant list"], L["Lists everything in your bags that can be disenchanted, with a checkbox each. Its button disenchants the ticked items one by one, one click per item. Same as /dufforth disenchant."], function() auto.Toggle() end)
    local clear = Button(page, y, L["Clear keep list"], L["Items you right-clicked in the disenchant list start unticked. This clears that list."], function()
        auto.Options().keep = {}
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. L["keep list cleared."])
    end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear keep list ("] .. KeepCount() .. ")") end
end

-- The Disenchant tab: its settings and the gear worth crafting to disenchant (the old Crafting tab).
local DE_VIEWS = {
    -- Craft to disenchant first (user, 2026-11-15).
    { key = "craft", label = L["Craft to disenchant"], width = 130, tip = L["Gear worth crafting to disenchant, best profit first."] },
    { key = "settings", label = L["Settings"], width = 70, tip = L["Disenchant advice in tooltips and the disenchant list."] },
}
local function ShowDisenchantView(view)
    if not deViews[view] or (view == "craft" and not CraftsGear()) then view = "settings" end
    for key, frame in pairs(deViews) do frame:SetShown(key == view) end
    DB().deView = view
    RefreshMenu()
end

local function BuildDisenchantTab(page)
    local x = 0
    local buttons = {}
    for _, v in ipairs(DE_VIEWS) do
        local b = Flat(page, v.label, v.width, 20)
        b:SetPoint("TOPLEFT", x, 0)
        b:SetScript("OnClick", function() ShowDisenchantView(v.key) end)
        b:SetScript("OnEnter", function(self) ShowTip(self, v.tip) end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        buttons[v.key] = b
        x = x + v.width + 3
        local frame = CreateFrame("Frame", nil, page)
        frame:SetPoint("TOPLEFT", 0, -26); frame:SetPoint("BOTTOMRIGHT", 0, 0)
        deViews[v.key] = frame
        if v.key == "settings" then BuildDisenchant(frame)
        else DufforthTweaksHelperCrafting.BuildPanel(frame, K.PAGE_WIDTH) end
    end
    refreshers[#refreshers + 1] = function()
        local crafter = CraftsGear()
        if not crafter and DB().deView ~= "settings" then ShowDisenchantView("settings") end
        for key, b in pairs(buttons) do
            b:SetShown(crafter) -- no gear crafting: there is only Settings, so no view buttons
            SetOn(b, DB().deView == key)
        end
        -- Without the view buttons the settings move up.
        deViews.settings:ClearAllPoints()
        deViews.settings:SetPoint("TOPLEFT", 0, crafter and -26 or 0); deViews.settings:SetPoint("BOTTOMRIGHT", 0, 0)
    end
    ShowDisenchantView(DB().deView or "settings")
end

K.HasEnchanting, K.CraftsGear = HasEnchanting, CraftsGear
K.ShowDisenchantView, K.BuildDisenchantTab = ShowDisenchantView, BuildDisenchantTab
