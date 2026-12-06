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

-- The usage lines, shown the same way on the plain button and on a LibDBIcon button (user, 2026-12-06: "how do i know
-- how to use it": the tooltip lists the real bindings).
local function FillTooltip(tip)
    tip:AddLine("Dufforth Tweaks Helper")
    tip:AddLine(L["Disenchanting, crafting, leveling and class help"], 0.7, 0.7, 0.7)
    tip:AddDoubleLine(L["Disenchant advice"], State(DB().showDisenchant ~= false), 1, 1, 1)
    tip:AddLine(" ")
    tip:AddLine(L["Left-click: open the window"], 0.7, 0.7, 0.7)
    tip:AddLine(L["Right-click: disenchant list"], 0.7, 0.7, 0.7)
    tip:AddLine(L["Drag: move this button"], 0.7, 0.7, 0.7)
    tip:AddLine(L["Minimized guide: click its round guide icon on your screen"], 0.7, 0.7, 0.7)
end

local function ButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    FillTooltip(GameTooltip)
    GameTooltip:Show()
end

-- Left-click always opens the window (user, 2026-11-27); the minimized guide opens from its round icon.
local function Clicked(mouse)
    if mouse == "RightButton" then DufforthTweaksHelperAutoDE.Toggle() else K.ToggleMenu() end
end

-- LibDataBroker + LibDBIcon when another addon provides them: other addons (minimap button collectors) then
-- recognise the button as a proper one. Not embedded: no copy of the libraries is shipped with this addon.
local BROKER_NAME = "Dufforth Tweaks Helper"
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_Gear_01" -- a game icon, not the question mark
local function BuildBrokerButton()
    local stub = LibStub
    if type(stub) ~= "table" and type(stub) ~= "function" then return false end
    local ldb = stub("LibDataBroker-1.1", true)
    local dbi = stub("LibDBIcon-1.0", true)
    if not (ldb and dbi) then return false end
    local saved = DB().minimap or {}
    DB().minimap = saved
    if saved.minimapPos == nil then saved.minimapPos = saved.angle or 200 end -- the angle the plain button used
    local object = ldb:NewDataObject(BROKER_NAME, {
        type = "launcher", text = BROKER_NAME, label = BROKER_NAME, icon = FALLBACK_ICON,
        OnClick = function(_, mouse) Clicked(mouse) end,
        OnTooltipShow = FillTooltip,
    })
    if not object then return false end
    dbi:Register(BROKER_NAME, object, saved)
    K.broker = { object = object, lib = dbi }
    return true
end

local function BuildPlainButton()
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
    if icon:SetTexture(ICON) == false then icon:SetTexture(FALLBACK_ICON) end -- the icon file loads after a full game restart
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
    button:SetScript("OnClick", function(_, mouse) Clicked(mouse) end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", ButtonTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceButton(button)
    button:SetShown(not (DB().minimap or {}).hide)
end

local function BuildMinimapButton()
    local ok, done = pcall(BuildBrokerButton)
    if not (ok and done) then BuildPlainButton() end
end

-- Shows or hides the button (the footer button and Settings call this); saved in DB().minimap.hide.
local function SetMinimapShown(on)
    DB().minimap = DB().minimap or {}
    DB().minimap.hide = not on
    if K.broker then
        pcall(function() if on then K.broker.lib:Show(BROKER_NAME) else K.broker.lib:Hide(BROKER_NAME) end end)
    elseif DufforthTweaksHelperMinimapButton then
        DufforthTweaksHelperMinimapButton:SetShown(on)
    end
end
K.SetMinimapShown = SetMinimapShown
K.MinimapShown = function() return not (DB().minimap or {}).hide end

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
