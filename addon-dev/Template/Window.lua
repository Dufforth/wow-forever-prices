-- The one window: a title, a slim row of tabs, one line that explains the open tab, and that tab's page.
-- A feature is built the first time its tab opens and runs only while its tab is visible.
local _, ns = ...
local L = ns.L
local W = {}
ns.Window = W

local WIDTH, HEIGHT, PAD = 340, 170, 10
local frame, note
local tabs, pages = {}, {}
local running

local function Run(feature)
    if running == feature then return end
    if running then ns.Try(running.Stop) end
    running = feature
    if feature then ns.Try(feature.Start) end
end

local function Selected()
    for _, feature in ipairs(ns.features) do
        if feature.key == ns.db.settings.tab then return feature end
    end
    return ns.features[1]
end

function W.Select(feature)
    ns.db.settings.tab = feature.key
    for key, page in pairs(pages) do page:SetShown(key == feature.key) end
    if not pages[feature.key] then
        local page = CreateFrame("Frame", nil, frame)
        page:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -PAD)
        page:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD)
        pages[feature.key] = page
        ns.Try(feature.Build, page)
    end
    for key, tab in pairs(tabs) do tab:SetEnabled(key ~= feature.key) end
    note:SetText(ns.dbError and L["Saved settings could not be updated. They are kept as they were."] or feature.note)
    Run(feature)
end

local function BuildTabs()
    local x = PAD
    for _, feature in ipairs(ns.features) do
        local tab = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        tab:SetText(feature.title)
        local width = tab:GetFontString():GetUnboundedStringWidth() + 20 -- measured, so a longer language still fits
        tab:SetSize(width, 20)
        tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -28)
        tab:SetScript("OnClick", function() W.Select(feature) end)
        tabs[feature.key] = tab
        x = x + width + 4
    end
end

local function SavePlace(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    local midX, midY = UIParent:GetCenter()
    ns.db.window.x, ns.db.window.y = x - midX, y - midY
end

local function Build()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:Hide()
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", UIParent, "CENTER", ns.db.window.x or 0, ns.db.window.y or 0)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", SavePlace)
    frame:SetScript("OnShow", function() W.Select(Selected()) end)
    frame:SetScript("OnHide", function() Run(nil) end)
    local back = frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.04, 0.06, 0.14, 0.94)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -8)
    title:SetText(L["Template"])
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() frame:Hide() end)
    note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -54)
    note:SetWidth(WIDTH - 2 * PAD)
    note:SetJustifyH("LEFT")
    BuildTabs()
end

function W.Toggle()
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

SLASH_TEMPLATE1 = "/template"
SlashCmdList["TEMPLATE"] = W.Toggle
