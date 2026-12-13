-- One window with a tab per feature (Disenchant, Professions, Zone, your class), opened from the
-- minimap button, /dufforth, or the game's Options > AddOns. Changes go through the same
-- commands as the slash commands, so the window and the commands always agree.
-- This file: the window itself (frame, tab strip, pages, size, open/close). The pieces are MenuKit.lua (look and
-- widgets), MenuDisenchant.lua, MenuMacros.lua, MenuClass.lua and MenuMinimap.lua.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local DB, Flat, ShowTip, SetOn, C = K.DB, K.Flat, K.ShowTip, DufforthTweaksHelperUI.SetOn, K.C
local RefreshMenu, SkinTree, WHITE = K.RefreshMenu, DufforthTweaksHelperUI.SkinTree, K.WHITE
local refreshers, chrome, pages, tabButtons = K.refreshers, K.chrome, K.pages, K.tabButtons
local classViews, deViews = K.classViews, K.deViews
-- The last tab is your class (named after it): consumables for everyone, the macro for warriors.
-- Disenchant holds the craft-to-disenchant list too, for every gear crafter (user, 2026-11-16). Its
-- Settings are for every character (tooltip advice); the disenchant list part needs Enchanting.
-- Fishing shows only for a character that knows Fishing (user, 2026-11-15).
-- Professions plans profession skill-ups; it was called Leveling until the user said "this is not
-- leveling is profesion leveling" (2026-11-27). Saved "Leveling" and /dth leveling still open it.
-- Alts lists every character's rested XP (user, 2026-11-27: "i want to see all my alts reste experience amount in a tab").
-- Grind, Mining, Money and the hunter's Pets view were removed from the window on 2026-12-06 (user: not used); their
-- files and saved data stay. The order the tabs show in is Settings.lua's (Alts, class, Professions, then the rest).
local TABS = { "Disenchant", "Professions", "Zone", "Fishing", "Alts", "Class", "Settings" }
K.TABS = TABS
local S = DufforthTweaksHelperSettings
local ALIAS = { Leveling = "Professions", Warrior = "Class", Crafting = "Disenchant" } -- saved names from older versions
local function Ordered() return S and S.Order(TABS) or TABS end
-- A flat dark window like the leveling guide, with slim flat tabs, resizable both ways (user, 2026-11-14).
-- 4.37.6 modern look (user: "the interface looks rusty"): slate background with a thin border, a darker
-- tab strip and footer with hairlines, flat bordered buttons (the game's red panel buttons are
-- flattened in every tab by Skin), gold section titles with a faint rule.
local HEIGHT = 520
local MIN_W, MAX_W, MIN_H, MAX_H = 420, 900, 300, 1000
local WIDTH = K.WIDTH

local menu

-- A tab can be hidden in Settings; Fishing also needs the Fishing skill.
local function TabShown(name)
    if S and not S.TabOn(name) then return false end
    if name == "Fishing" then
        if not DufforthTweaksHelperFishing then return false end
        local ok, spell = pcall(DufforthTweaksHelperFishing.Spell)
        return not ok or spell ~= nil
    end
    return true
end

-- The tab to open when the saved one is gone: the first shown one in the tab order.
local function Fallback()
    for _, name in ipairs(Ordered()) do if TabShown(name) and pages[name] then return name end end
    return "Settings"
end

-- ---- Tabs ----
local function ShowTab(name)
    name = ALIAS[name] or name
    if not TabShown(name) or not pages[name] then name = Fallback() end
    for _, tab in ipairs(TABS) do
        if pages[tab] then pages[tab]:SetShown(tab == name) end
    end
    DB().menuTab = name
    RefreshMenu()
end

-- Tabs side by side as wide as their names: the open one is lighter with white text and a gold line
-- under it; the others sit flat on the strip with grey text.
local function LayoutTabs()
    if not menu then return end
    local open = DB().menuTab
    if open and not TabShown(open) then
        open = Fallback(); DB().menuTab = open
        for _, tab in ipairs(TABS) do if pages[tab] then pages[tab]:SetShown(tab == open) end end
    end
    -- Every tab fits between the left edge and the X, whatever the count and the class name (user, 2026-11-28:
    -- "Paladin" was drawn past the X). Each tab is as wide as its name plus padding; when they don't all fit,
    -- they shrink in proportion and a squeezed name is cut, with the full name on hover.
    local shown = {}
    for _, name in ipairs(Ordered()) do
        local b = tabButtons[name]
        if b then
            local on = TabShown(name)
            b:SetShown(on)
            if on then shown[#shown + 1] = { name = name, b = b } end
        end
    end
    local GAP, PAD = 2, 16
    local avail = (menu:GetWidth() or WIDTH) - 4 - (4 + 20 + 6) -- left margin; X (20) at -4 plus a gap
    local total = GAP * math.max(0, #shown - 1)
    for _, t in ipairs(shown) do
        local on = t.name == open
        t.b:SetNormalFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall") -- before measuring
        local fs = t.b.GetFontString and t.b:GetFontString()
        local w = fs and fs.GetStringWidth and fs:GetStringWidth()
        if type(w) ~= "number" or w <= 0 then w = #(t.b:GetText() or t.name) * 6 end
        t.natural = math.ceil(w) + PAD
        total = total + t.natural
    end
    local scale = 1
    if total > avail and total > 0 then scale = (avail - GAP * math.max(0, #shown - 1)) / (total - GAP * math.max(0, #shown - 1)) end
    local x = 4
    for _, t in ipairs(shown) do
        local b, on = t.b, t.name == open
        local width = math.floor(t.natural * scale)
        b.cut = scale < 1 or nil
        b:SetWidth(width)
        local fs = b.GetFontString and b:GetFontString()
        if fs and fs.SetWidth then fs:SetWidth(width - 4); if fs.SetWordWrap then fs:SetWordWrap(false) end end
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", menu, "TOPLEFT", x, -4)
        x = x + width + GAP
        b.bg:SetColorTexture(0.13, 0.14, 0.17, on and 1 or 0)
        b.mark:SetShown(on)
    end
end
K.LayoutTabs = LayoutTabs

local function Page(name)
    local page = CreateFrame("Frame", nil, menu)
    page:SetPoint("TOPLEFT", 8, -32)
    page:SetPoint("BOTTOMRIGHT", -8, 28)
    page:Hide()
    pages[name] = page
    return page
end

local function Clamp(v, low, high) return math.max(low, math.min(high, tonumber(v) or low)) end

-- Each tab is built on its own: one that fails shows its error, and the others still work.
local function Note(page, text)
    local note = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOPLEFT", 12, -12); note:SetWidth(K.PAGE_WIDTH - 24); note:SetJustifyH("LEFT")
    note:SetText(text)
end
local RESTART = L["|cffffd100Restart the game to use this tab.|r The addon got new files, and the game only loads new files on a full restart, not a /reload."]
local builders = {
    Disenchant = function(page) K.BuildDisenchantTab(page) end,
    Professions = function(page)
        -- New files only load after a full game restart, not a /reload: say so instead of failing.
        if not DufforthTweaksHelperLeveling then Note(page, RESTART); return end
        DufforthTweaksHelperLeveling.BuildPanel(page, K.PAGE_WIDTH)
    end,
    Zone = function(page)
        if not DufforthTweaksHelperZone then Note(page, RESTART); return end
        DufforthTweaksHelperZone.BuildPanel(page, K.PAGE_WIDTH)
    end,
    Fishing = function(page)
        if not DufforthTweaksHelperFishing then Note(page, RESTART); return end
        DufforthTweaksHelperFishing.BuildPanel(page, K.PAGE_WIDTH)
    end,
    Alts = function(page)
        if not DufforthTweaksHelperRested then Note(page, RESTART); return end
        refreshers[#refreshers + 1] = DufforthTweaksHelperRested.BuildPanel(page, K.PAGE_WIDTH)
    end,
    Class = function(page) K.BuildClass(page) end,
    Settings = function(page) K.BuildSettings(page) end,
}

-- (Re)builds every page for the current width: the panels lay out their rows from it.
local function BuildPages()
    for _, page in pairs(pages) do page:Hide() end
    for k in pairs(pages) do pages[k] = nil end
    for i = #refreshers, 1, -1 do refreshers[i] = nil end
    for k in pairs(classViews) do classViews[k] = nil end
    for k in pairs(deViews) do deViews[k] = nil end
    for _, name in ipairs(TABS) do
        local page = Page(name)
        local ok, err = pcall(builders[name], page)
        if not ok then
            Note(page, L["|cffff5555This tab hit an error while opening. Please send this text:|r\n"] .. tostring(err))
            -- The error shows on the tab itself; no chat message (the user can't follow chat).
        end
    end
    if K.ApplyVisual then pcall(K.ApplyVisual) end -- text size for the pages just built
end

-- A new size from the corner: remembered, and the pages are rebuilt when the width changed.
local function ApplySize(w, h)
    w, h = math.floor(Clamp(w, MIN_W, MAX_W) + 0.5), math.floor(Clamp(h, MIN_H, MAX_H) + 0.5)
    menu:SetSize(w, h)
    DB().menuSize = { w, h }
    if w - 16 ~= K.PAGE_WIDTH then
        K.PAGE_WIDTH = w - 16
        BuildPages()
    end
    ShowTab(DB().menuTab or Fallback())
    if DufforthTweaksHelperLeveling and DufforthTweaksHelperLeveling.Refresh then pcall(DufforthTweaksHelperLeveling.Refresh) end
end

local TAB_NAMES = { disenchant = "Disenchant", crafting = "Disenchant", leveling = "Professions", professions = "Professions",
    profession = "Professions", prof = "Professions", zone = "Zone",
    fishing = "Fishing", fish = "Fishing", warrior = "Class", druid = "Class", paladin = "Class", shaman = "Class", class = "Class", consumables = "Class", gear = "Class", levellog = "Settings", log = "Settings", settings = "Settings", rested = "Alts", alts = "Alts" }

local function BuildFrame()
    menu = CreateFrame("Frame", "DufforthTweaksHelperMenu", UIParent, "BackdropTemplate")
    K.menu = menu
    local size = DB().menuSize or { WIDTH, DB().menuHeight or HEIGHT }
    local w, h = math.floor(Clamp(size[1], MIN_W, MAX_W)), math.floor(Clamp(size[2], MIN_H, MAX_H))
    menu:SetSize(w, h)
    K.PAGE_WIDTH = w - 16
    if menu.SetBackdrop then
        menu:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        menu:SetBackdropColor(unpack(C.bg)); menu:SetBackdropBorderColor(unpack(C.edge))
    end
    menu:SetPoint("CENTER")
    menu:SetMovable(true); menu:EnableMouse(true); menu:RegisterForDrag("LeftButton")
    menu:SetScript("OnDragStart", menu.StartMoving)
    menu:SetScript("OnDragStop", menu.StopMovingOrSizing)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:Hide()
    tinsert(UISpecialFrames, "DufforthTweaksHelperMenu") -- Escape closes it
    menu:SetScript("OnShow", RefreshMenu)
    -- Rows a panel adds on its own (not through RefreshMenu) get the flat look within a second.
    local sinceSkin = 0
    menu:SetScript("OnUpdate", function(_, elapsed)
        sinceSkin = sinceSkin + (elapsed or 0)
        if sinceSkin >= 1 then sinceSkin = 0; pcall(SkinTree, menu) end
    end)
end

-- The strips, the X and the tab buttons.
local function BuildChrome()
    -- Top strip: the tabs, and X to close.
    local strip = menu:CreateTexture(nil, "BORDER")
    strip:SetPoint("TOPLEFT", 1, -1); strip:SetPoint("TOPRIGHT", -1, -1); strip:SetHeight(26)
    strip:SetColorTexture(unpack(C.strip))
    menu.dthHeaderLine = menu:CreateTexture(nil, "BORDER")
    menu.dthHeaderLine:SetPoint("TOPLEFT", strip, "BOTTOMLEFT"); menu.dthHeaderLine:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT")
    menu.dthHeaderLine:SetHeight(1); menu.dthHeaderLine:SetColorTexture(unpack(C.edge))
    -- Bottom strip for the window's own buttons, with a hairline above it.
    local footer = menu:CreateTexture(nil, "BORDER")
    footer:SetPoint("BOTTOMLEFT", 1, 1); footer:SetPoint("BOTTOMRIGHT", -1, 1); footer:SetHeight(26)
    footer:SetColorTexture(unpack(C.strip))
    menu.dthFooterLine = menu:CreateTexture(nil, "BORDER")
    menu.dthFooterLine:SetPoint("BOTTOMLEFT", footer, "TOPLEFT"); menu.dthFooterLine:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT")
    menu.dthFooterLine:SetHeight(1); menu.dthFooterLine:SetColorTexture(unpack(C.edge))
    local close = Flat(menu, "X", 20, 18)
    close.hl:SetColorTexture(0.85, 0.2, 0.2, 0.45) -- red on hover: it closes
    close:SetPoint("TOPRIGHT", -4, -5)
    close:SetScript("OnClick", function() menu:Hide() end)
    close:SetScript("OnEnter", function(self) ShowTip(self, L["Close (Esc). /dth opens it again."]) end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    for _, name in ipairs(TABS) do
        local tab = Flat(menu, K.TabName(name), 70, 20)
        tab.isTab = true
        tab.classTab = name == "Class" or nil
        for _, t in ipairs(tab.edges) do t:Hide() end -- tabs sit flat on the strip, no box
        -- A tab squeezed below its name's width shows the full name on hover.
        tab:SetScript("OnEnter", function(self) if rawget(self, "cut") then ShowTip(self, self:GetText()) end end)
        tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
        tab.mark = tab:CreateTexture(nil, "ARTWORK")
        tab.mark:SetPoint("BOTTOMLEFT"); tab.mark:SetPoint("BOTTOMRIGHT"); tab.mark:SetHeight(2)
        tab.mark:SetColorTexture(1, 0.82, 0, 1)
        tab:SetScript("OnClick", function() ShowTab(name) end)
        tabButtons[name] = tab
    end
end

-- Bottom row, on every tab: the minimap button and Edit mode.
local function BuildFooter()
    local mini = Flat(menu, L["Minimap button"], 100, 18)
    mini:SetPoint("BOTTOMLEFT", 6, 6)
    mini:SetScript("OnClick", function()
        K.SetMinimapShown(not K.MinimapShown())
        RefreshMenu()
    end)
    mini:SetScript("OnEnter", function(self) ShowTip(self, L["Shows or hides the minimap button (green: shown). Left-click on it opens this window, right-click the disenchant list, drag moves it. If hidden, type /dufforth."]) end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chrome[#chrome + 1] = function() SetOn(mini, not (DB().minimap or {}).hide) end
    -- Edit mode: every on-screen piece shows with a green frame to drag, then lock them in one click.
    local move = Flat(menu, L["Move pieces"], 90, 18)
    move:SetPoint("LEFT", mini, "RIGHT", 4, 0)
    move:SetScript("OnClick", function()
        if not DufforthTweaksHelper.SetEditMode(not DufforthTweaksHelper.EditMode()) then
            ShowTip(move, L["Not in combat: some pieces are locked by the game during fights."])
        end
        RefreshMenu()
    end)
    move:SetScript("OnEnter", function(self) ShowTip(self, L["Shows the warrior icon, the eat button and the spell notice with a green frame so you can drag them where you like. Click again to lock them. /dth move does the same."]) end)
    move:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chrome[#chrome + 1] = function()
        local on = DufforthTweaksHelper.EditMode()
        move:SetText(on and L["Lock pieces"] or L["Move pieces"]); SetOn(move, on)
    end
end

-- Any size: drag the corner. Lists show as many rows as fit; the size is remembered.
local function BuildGrip()
    menu:SetResizable(true)
    if menu.SetResizeBounds then menu:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif menu.SetMinResize then menu:SetMinResize(MIN_W, MIN_H); menu:SetMaxResize(MAX_W, MAX_H) end
    local grip = CreateFrame("Button", nil, menu)
    grip:SetSize(16, 16); grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() menu:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        menu:StopMovingOrSizing()
        ApplySize(menu:GetWidth(), menu:GetHeight())
    end)
    grip:SetScript("OnEnter", function(self) ShowTip(self, L["Drag to make the window bigger or smaller."]) end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Saved tab names from older versions.
local function MigrateSavedTab()
    if DB().menuTab == "Warrior" then DB().menuTab = "Class" end -- the Warrior tab became your class's tab
    if DB().menuTab == "Crafting" then DB().menuTab = "Disenchant"; DB().deView = "craft" end -- merged
    if DB().menuTab == "Gather" then DB().menuTab = nil end -- removed
    if DB().menuTab == "Leveling" then DB().menuTab = "Professions" end -- renamed (user, 2026-11-27)
    if DB().classView == "rested" then DB().classView = nil end -- moved to the Alts tab
    if DB().classView == "log" then DB().classView = nil end -- the leveling log moved to Settings (2026-12-06)
end

local function Build()
    BuildFrame()
    BuildChrome()
    BuildPages()
    pcall(SkinTree, menu)
    BuildFooter()
    BuildGrip()
    MigrateSavedTab()
    pcall(K.ApplyVisual)
    ShowTab(DB().menuTab or Fallback())
end

local function ToggleMenu(tab)
    if not menu then Build() end
    if tab and TAB_NAMES[tab] then
        if (tab == "warrior" or tab == "druid" or tab == "paladin" or tab == "shaman") and classViews.macro then K.ShowClassView("macro")
        elseif (tab == "consumables" or tab == "gear") and classViews[tab] then K.ShowClassView(tab)
        elseif tab == "levellog" then DB().settingsView = "levellog"
        elseif tab == "log" then DB().settingsView = "logs"
        elseif tab == "crafting" then K.ShowDisenchantView("craft")
        elseif tab == "disenchant" then K.ShowDisenchantView("settings") end
        ShowTab(TAB_NAMES[tab])
        menu:Show()
        return
    end
    menu:SetShown(not menu:IsShown())
end
K.ToggleMenu = ToggleMenu

DufforthTweaksHelperMenu_Toggle = ToggleMenu
DufforthTweaksHelperMenu_ApplySize = function(w, h) if not menu then Build() end; ApplySize(w, h) end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
pcall(loader.RegisterEvent, loader, "SKILL_LINES_CHANGED")
loader:SetScript("OnEvent", function(_, event)
    if event == "SKILL_LINES_CHANGED" then
        if menu and menu:IsShown() then LayoutTabs() end
        return
    end
    K.BuildMinimapButton()
    K.RegisterOptions()
end)
