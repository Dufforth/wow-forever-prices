-- The minimap button (left-click opens the window, right-click the disenchant list, drag moves it) and the
-- game's Options > AddOns page, a pointer to the window.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local DB = K.DB
local ICON = "Interface\\AddOns\\DufforthTweaksHelper\\Media\\GuideIcon" -- the round guide icon (user, 2026-11-14)

-- ---- Minimap button ----
local function PlaceButton(button)
    local angle = math.rad((DB().minimap or {}).angle or 200)
    local radius = (Minimap:GetWidth() / 2) + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate(button)
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = Minimap:GetCenter()
    DB().minimap = DB().minimap or {}
    DB().minimap.angle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
    PlaceButton(button)
end

local function State(on) return on and "|cff40ff40on|r" or "|cff999999off|r" end

local function ButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Dufforth Tweaks Helper")
    GameTooltip:AddLine(L["Disenchanting, crafting, leveling and class help"], 0.7, 0.7, 0.7)
    GameTooltip:AddDoubleLine(L["Disenchant advice"], State(DB().showDisenchant ~= false), 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Left-click: open the window   Right-click: disenchant list"], 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L["Minimized guide: click its round guide icon on your screen"], 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L["Drag: move this button"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function BuildMinimapButton()
    local button = CreateFrame("Button", "DufforthTweaksHelperMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20); background:SetPoint("TOPLEFT", 7, -5)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17); icon:SetPoint("TOPLEFT", 7, -6)
    if icon:SetTexture(ICON) == false then icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end -- the icon file loads after a full game restart
    -- While the guide is minimized, the current step's icon rides on the button (dynamic, like the guide's icon).
    local badge = button:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetSize(12, 12); badge:SetPoint("BOTTOMRIGHT", -6, 7); badge:Hide()
    if badge.SetMask then badge:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask") end -- round, like the button
    DufforthTweaksHelperMinimap_SetBadge = function(texture)
        badge:SetTexture(texture); badge:SetShown(texture ~= nil)
    end
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    button:SetScript("OnClick", function(_, mouse)
        -- Left-click always opens the window (user, 2026-11-27); the minimized guide opens from its round icon.
        if mouse == "RightButton" then DufforthTweaksHelperAutoDE.Toggle() else K.ToggleMenu() end
    end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", ButtonTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceButton(button)
    button:SetShown(not (DB().minimap or {}).hide)
end

-- ---- Game options page: a pointer to the window ----
local function RegisterOptions()
    local panel = CreateFrame("Frame")
    panel.name = "Dufforth Tweaks Helper"
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText(L["Everything is in the Dufforth Tweaks Helper window: Disenchant (with Enchanting), Professions, Zone and a tab for your class (consumables, and the macro for warriors)."])
    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(160, 24); open:SetPoint("TOPLEFT", 16, -40); open:SetText(L["Open the window"])
    open:SetScript("OnClick", function() if not K.menu or not K.menu:IsShown() then K.ToggleMenu() end end)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, panel.name))
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

K.BuildMinimapButton, K.RegisterOptions = BuildMinimapButton, RegisterOptions
