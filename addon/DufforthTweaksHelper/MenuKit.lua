-- Shared look and building blocks of the window (Menu.lua and the Menu*.lua pieces): the flat style,
-- buttons, section headers, checkboxes and steppers, and the list of refreshers. One place, so a tab never
-- carries its own copy. Loaded first; the others read it from DufforthTweaksHelperMenuKit.

local K = {}
DufforthTweaksHelperMenuKit = K

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
K.L = L
K.PREFIX = L["|cff66ccffDufforth Tweaks Helper:|r "]
local ROW = 26
local WHITE = "Interface\\Buttons\\WHITE8x8"
K.WHITE = WHITE
K.WIDTH = 520
K.PAGE_WIDTH = K.WIDTH - 16 -- changes with the window's width; pages are rebuilt for it

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    return DufforthTweaksHelperDB
end
K.DB = DB

K.menu = nil -- the window, once built (Menu.lua)
local refreshers = {} -- the pages' controls (rebuilt with the pages)
local chrome = {} -- the window's own buttons
K.refreshers, K.chrome = refreshers, chrome
K.pages, K.tabButtons, K.classViews, K.deViews = {}, {}, {}, {}
K.LayoutTabs = nil -- set by Menu.lua

local function RefreshMenu()
    if K.LayoutTabs then K.LayoutTabs() end
    for _, refresh in ipairs(chrome) do refresh() end
    for _, refresh in ipairs(refreshers) do refresh() end
    if DufforthTweaksHelperAutoDE and DufforthTweaksHelperAutoDE.Refresh then DufforthTweaksHelperAutoDE.Refresh() end
    if DufforthTweaksHelperCrafting and DufforthTweaksHelperCrafting.Refresh then DufforthTweaksHelperCrafting.Refresh() end
    if DufforthTweaksHelperConsumables and DufforthTweaksHelperConsumables.Refresh then DufforthTweaksHelperConsumables.Refresh() end
    if DufforthTweaksHelperZone and DufforthTweaksHelperZone.Refresh then DufforthTweaksHelperZone.Refresh() end
    if DufforthTweaksHelperGrind and DufforthTweaksHelperGrind.Refresh then pcall(DufforthTweaksHelperGrind.Refresh) end
    if DufforthTweaksHelperGear and DufforthTweaksHelperGear.Refresh then pcall(DufforthTweaksHelperGear.Refresh) end
    if DufforthTweaksHelperFishing and DufforthTweaksHelperFishing.Refresh then pcall(DufforthTweaksHelperFishing.Refresh) end
    if K.menu then pcall(SkinTree, K.menu) end -- (SkinTree is declared below, so this reads a global) rows the panels made just now get the flat look too
end
K.RefreshMenu = RefreshMenu

local function ShowTip(owner, text)
    if not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end
K.ShowTip = ShowTip

-- ---- Style ----
local C = {
    bg = { 0.067, 0.071, 0.086, 0.97 }, edge = { 0.20, 0.22, 0.27, 1 }, strip = { 0.035, 0.039, 0.047, 1 },
    btn = { 0.13, 0.14, 0.17, 1 }, btnEdge = { 0.25, 0.27, 0.32, 1 },
    on = { 0.10, 0.34, 0.19, 1 }, onEdge = { 0.22, 0.58, 0.32, 1 },
    sel = { 0.20, 0.22, 0.28, 1 }, selEdge = { 1, 0.82, 0, 0.85 },
}

-- A 1-pixel border from four textures (works on any frame, no template needed).
local function Edges(frame)
    local e = {}
    for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetPoint(side[1]); t:SetPoint(side[2])
        if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
        e[i] = t
    end
    return e
end

-- Colors a flat button for its state: on (green), selected (gold edge) or plain.
local function Paint(b)
    if not rawget(b, "bg") then return end
    local fill, edge = C.btn, C.btnEdge
    if rawget(b, "dthOn") then fill, edge = C.on, C.onEdge elseif rawget(b, "dthSelected") then fill, edge = C.sel, C.selEdge end
    b.bg:SetColorTexture(unpack(fill))
    for _, t in ipairs(rawget(b, "edges") or {}) do t:SetColorTexture(unpack(edge)) end
end

-- Gives any button the flat look: dark fill, thin border, soft hover, white text (grey when disabled).
local function Dress(b)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.edges = Edges(b)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.08)
    b:SetNormalFontObject("GameFontHighlightSmall")
    if b.SetHighlightFontObject then b:SetHighlightFontObject("GameFontHighlightSmall") end
    if b.SetDisabledFontObject then b:SetDisabledFontObject("GameFontDisableSmall") end
    Paint(b)
end

-- A flat button like the leveling guide's.
local function Flat(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height or 20)
    Dress(b)
    b:SetText(text)
    return b
end

local function SetOn(b, on) b.dthOn = on and true or nil; Paint(b) end
local function Select(b, on) b.dthSelected = on and true or nil; Paint(b) end

-- Flattens a button made with the game's UIPanelButtonTemplate (the red, beveled one).
local function Skin(b)
    if rawget(b, "dthSkin") then return end
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        local t = b[key]
        if type(t) == "table" and t.Hide then t:Hide(); if t.SetAlpha then t:SetAlpha(0) end end
    end
    for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        if type(b[get]) == "function" then
            local ok, t = pcall(b[get], b)
            if ok and type(t) == "table" and t.SetAlpha then t:SetAlpha(0) end
        end
    end
    b.dthSkin = true
    Dress(b)
end

-- Walks a frame's children and flattens every panel button not done yet (cheap when nothing is new).
local function IsPanelButton(f)
    return type(f.Left) == "table" and type(f.Middle) == "table" and type(f.Right) == "table" and type(f.SetText) == "function"
end
local function SkinTree(frame)
    if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        if type(child) == "table" then
            if not rawget(child, "dthSkin") and IsPanelButton(child) then Skin(child) end
            SkinTree(child)
        end
    end
end

-- Other files (the Professions tab's view toggle) use the same look.
DufforthTweaksHelperUI = { Skin = Skin, SkinTree = SkinTree, Select = Select, SetOn = SetOn, Paint = Paint }
K.C, K.Edges, K.Dress, K.Flat = C, Edges, Dress, Flat

local function Header(parent, y, text)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 8, y)
    label:SetText(text)
    -- A faint gold rule after the title separates the sections.
    local rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1); rule:SetColorTexture(1, 0.82, 0, 0.22)
    rule:SetPoint("LEFT", label, "RIGHT", 8, 0); rule:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    return y - 22
end

local function Check(parent, y, text, tip, get, set)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    box:SetPoint("TOPLEFT", 10, y)
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", box, "RIGHT", 4, 0)
    label:SetText(text)
    label:SetJustifyH("LEFT")
    label:SetWidth(K.PAGE_WIDTH - 46); if label.SetWordWrap then label:SetWordWrap(false) end -- the box's hover says it all
    box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); RefreshMenu() end)
    box:SetScript("OnEnter", function(self) ShowTip(self, tip) end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    refreshers[#refreshers + 1] = function() box:SetChecked(get() and true or false) end
    return y - ROW, box
end

-- A number with - and + buttons; sturdier than a slider across game versions.
local function Stepper(parent, y, text, tip, get, set, low, high, step, show)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 16, y - 5)
    label:SetText(text)
    label:SetJustifyH("LEFT")
    DufforthTweaksHelper.OneRow(label, parent, K.PAGE_WIDTH - 164) -- left of the - value + controls
    local plus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    plus:SetSize(24, 20); plus:SetPoint("TOPRIGHT", -10, y - 1); plus:SetText("+")
    local value = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    value:SetPoint("RIGHT", plus, "LEFT", -6, 0); value:SetWidth(70); value:SetJustifyH("CENTER")
    local minus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    minus:SetSize(24, 20); minus:SetPoint("RIGHT", value, "LEFT", -6, 0); minus:SetText("-")
    local function change(delta)
        local next = math.max(low, math.min(high, (get() or low) + delta))
        if next ~= get() then set(next); RefreshMenu() end
    end
    minus:SetScript("OnClick", function() change(-step) end)
    plus:SetScript("OnClick", function() change(step) end)
    for _, control in ipairs({ minus, plus }) do
        control:SetScript("OnEnter", function(self) ShowTip(self, tip) end)
        control:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    refreshers[#refreshers + 1] = function() value:SetText(show and show(get()) or tostring(get())) end
    return y - ROW
end

local function Button(parent, y, text, tip, onClick, x, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 150, 22)
    button:SetPoint("TOPLEFT", x or 14, y)
    button:SetText(text)
    button:SetScript("OnClick", function() onClick(button); RefreshMenu() end)
    button:SetScript("OnEnter", function(self) ShowTip(self, tip) end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end
K.Header, K.Check, K.Stepper, K.Button = Header, Check, Stepper, Button
