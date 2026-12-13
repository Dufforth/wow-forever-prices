-- Guide view, part 4: the look (sizes, colors, fonts, small widgets) and the guide box itself.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- ---- Look ----
Gu.ACTIVE, Gu.ROWS, Gu.PAD, Gu.LINE, Gu.BAR, Gu.STRIP, Gu.PROGRESS, Gu.BEHIND = 2, 40, 8, 14, 22, 24, 12, 3
Gu.fonts = {} -- every text, so the Text size option can change them all
Gu.ERRAND_H = 20 -- an errand row (train, hearthstone, repair, class quest)
Gu.MENU_ROWS, Gu.MENU_MIN_W, Gu.MENU_MAX_W = 16, 220, 320 -- the Guides menu
local TOOLS_W, MENU_ROW = 220, 19 -- the Menu panel and one of its rows (a dropdown's, as RestedXP's)
-- About RestedXP's box (230 wide): the card, the part line under it, Menu and _ as small icons (no top strip).
local WIDTH, HEIGHT, MIN_W, MIN_H, MAX_W, MAX_H = 230, 440, 190, 50, 800, 1000
Gu.WAIT_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon" -- the game's gray question mark
Gu.DONE_MARK, Gu.WAIT_MARK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t ", "|TInterface\\RaidFrame\\ReadyCheck-Waiting:0|t "
local WHITE = "Interface\\Buttons\\WHITE8x8"
-- What you do, shown as a colored stripe and label beside the text (text stays on a neutral dark
-- background: user, 2026-11-13, colored bands made names hard to read). Colors pass 4.5:1 on the bands.
Gu.KIND = {
    kill = { 1, 0.42, 0.42, "KILL" }, grind = { 1, 0.42, 0.42, "GRIND" }, loot = { 1, 0.66, 0.3, "LOOT" },
    use = { 0.35, 0.85, 0.9, "USE" }, explore = { 0.35, 0.85, 0.9, "EXPLORE" }, accept = { 1, 0.82, 0, L["PICK UP"] },
    turnin = { 0.4, 0.92, 0.45, L["TURN IN"] }, travel = { 0.5, 0.7, 1, "TRAVEL" }, flight = { 0.5, 0.7, 1, L["FLIGHT PATH"] },
}
-- Navy like RestedXP's "RXP Blue" (RXPGuides Themes.lua), darker than its {12,12,27} (user, 2026-11-28: "background
-- should be darker"), with its borders {54,62,109}.
Gu.WINDOW_BG, Gu.CARD_BG = { 4 / 255, 4 / 255, 10 / 255 }, { 8 / 255, 8 / 255, 18 / 255 }
Gu.FOOTER = 30 -- the banner under your step: logo, part and guide, class, settings
Gu.EDGE = { 54 / 255, 62 / 255, 109 / 255 }
Gu.BAND_CURRENT, Gu.BAND_NEXT = Gu.CARD_BG, Gu.CARD_BG
Gu.HEADER, Gu.ICON = 17, 15 -- the window's header: the part's name and the icons
Gu.DONE_COLOR = "|cffa9abc4" -- a finished line: dimmed, still readable on navy
-- A clean narrow font with a shadow (the game's own Arial Narrow).
-- RestedXP's font (the game's own: Friz Quadrata), or the narrow one by choice in the Menu (user, 2026-11-28: "let me
-- choose"). Sizes start near RestedXP's.
Gu.FONT = (GameFontNormal and GameFontNormal.GetFont and (GameFontNormal:GetFont())) or "Fonts\\FRIZQT__.TTF"
local NARROW = "Fonts\\ARIALN.TTF"
function UI.FontFile() return Gu.DB().fontFace == "narrow" and NARROW or Gu.FONT end
function Gu.Font(fs, size)
    Gu.fonts[#Gu.fonts + 1] = { fs, size }
    if fs.SetFont then fs:SetFont(UI.FontFile(), size + (Gu.DB().fontDelta or 0), "") end
    if fs.SetShadowOffset then fs:SetShadowOffset(1, -1); fs:SetShadowColor(0, 0, 0, 1) end
    return fs
end

-- A FontString's height once wrapped (an estimate from its line count when the game can't say yet).
function Gu.Height(fs, text)
    if not text or text == "" then return 0 end
    local h = fs.GetStringHeight and fs:GetStringHeight()
    if type(h) == "number" and h > 0 then return h end
    local _, breaks = string.gsub(text, "\n", "")
    return Gu.LINE * (breaks + 1)
end

-- A flat dark button with text, or with an icon (texture path).
local function Flat(parent, text, width, height, icon)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height or 18)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    -- Light buttons, the text stands out (user, 2026-11-15: "buttons too thick... focus on text, not on the button").
    b.bg:SetAllPoints(); b.bg:SetColorTexture(1, 1, 1, 0.06)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.12)
    if icon then
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("CENTER"); b.icon:SetSize((height or 18) - 2, (height or 18) - 2); b.icon:SetTexture(icon)
    else
        b:SetNormalFontObject("GameFontHighlightSmall")
        b:SetText(text)
    end
    return b
end

Gu.Flat = Flat -- the small flat button, for the other guide files

function Gu.SetOn(b, on)
    local mark = rawget(b, "check") -- a check box row in the Menu
    if mark then mark:SetShown(on and true or false); return end
    if on then b.bg:SetColorTexture(0.12, 0.45, 0.2, 0.7) else b.bg:SetColorTexture(1, 1, 1, 0.06) end
end

local function Tip(b, text)
    b:SetScript("OnEnter", function(self)
        local inMenu = Gu.box and Gu.box.tools and self:GetParent() == Gu.box.tools
        if Gu.box and self == Gu.box.menuButton and Gu.box.tools:IsShown() then return end
        GameTooltip:SetOwner(self, inMenu and "ANCHOR_LEFT" or "ANCHOR_TOP") -- a menu row's tip beside the menu, not over it
        GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- What a step says: icon and action, the game's progress lines with a check or waiting mark, advice, kind.
function Gu.StepText(model, i, adapter)
    local step = model.steps[i]
    local S = DufforthTweaksHelperGuide.STEP
    local objectives = step[S.KIND] == "do" and adapter.objectives(step[S.QUEST]) or nil
    local d = DufforthTweaksHelperGuide.Describe(model, i, objectives)
    local lines = {}
    for _, line in ipairs(d.lines) do
        lines[#lines + 1] = line.finished and (Gu.DONE_MARK .. "|cff80ff80" .. line.text .. "|r") or (Gu.WAIT_MARK .. line.text)
    end
    if d.tip then lines[#lines + 1] = "|cffaaaaaa" .. d.tip .. "|r" end
    local note = d.checkpoint and ((d.note and (d.note .. "\n") or "") .. d.checkpoint) or d.note
    return DufforthTweaksHelperGuide.Inline(d.icon) .. " " .. (d.action or ""), table.concat(lines, "\n"), note, d.kind -- centred on the text (user)
end

-- A block of steps done as one: their actions and lines together, the first one's kind and advice.
function Gu.GroupText(model, group, adapter)
    local actions, all, note, kind = {}, {}, nil, nil
    for k, i in ipairs(group) do
        local action, lines, n, kd = Gu.StepText(model, i, adapter)
        actions[#actions + 1] = action
        if lines ~= "" then all[#all + 1] = lines end
        if k == 1 then note, kind = n, kd end
    end
    return table.concat(actions, "\n"), table.concat(all, "\n"), note, kind
end

local function Where(model, i)
    local zone, x, y = model:Place(i)
    return string.format("|cffaaaaaa%s%s|r", zone or "?", x and string.format(" %d, %d", math.floor(x + 0.5), math.floor(y + 0.5)) or "")
end

-- ---- The box ----
-- (declared in the shared table: Gu.box)

-- The cards, the list and the bottom line cover the box and take the mouse: a drag on them moves the box (user,
-- 2026-11-28: "i cannot drag the window anymore click on anywhere").
local function MoveBox()
    if not Gu.box then return end
    Gu.box.dragged = true
    Gu.box:StartMoving()
end

local function DropBox()
    if not Gu.box then return end
    Gu.box:StopMovingOrSizing()
    local point, _, relative, x, y = Gu.box:GetPoint()
    Gu.DB().point = { point, relative, x, y }
    if UI.PlaceSecure then UI.PlaceSecure(Gu.box) end -- the bars follow
end

local function Drags(frame)
    if frame.EnableMouse then frame:EnableMouse(true) end
    if frame.RegisterForDrag then frame:RegisterForDrag("LeftButton") end
    frame:SetScript("OnDragStart", MoveBox)
    frame:SetScript("OnDragStop", DropBox)
    frame:SetScript("OnMouseDown", function() if Gu.box then Gu.box.dragged = false end end)
end

-- One active step: header (Step N, where), action, progress lines, advice.
function Gu.Block(parent)
    local b = CreateFrame("Frame", nil, parent)
    b.band = b:CreateTexture(nil, "BACKGROUND")
    b.band:SetAllPoints(); b.band:SetColorTexture(Gu.BAND_NEXT[1], Gu.BAND_NEXT[2], Gu.BAND_NEXT[3], 1)
    -- No coloured stripe on the left (user, 2026-11-28: "i have no idea what tha means"): a thin border, as RestedXP.
    b.edges = {}
    for k, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local e = b:CreateTexture(nil, "BORDER")
        e:SetPoint(side[1]); e:SetPoint(side[2]); e:SetColorTexture(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
        if k <= 2 then e:SetHeight(1) else e:SetWidth(1) end
        b.edges[k] = e
    end
    b.header = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 10)
    b.header:SetPoint("TOPLEFT", 8, -4); b.header:SetJustifyH("LEFT")
    b.action = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), 12)
    b.action:SetPoint("TOPLEFT", b.header, "BOTTOMLEFT", 0, -3); b.action:SetJustifyH("LEFT")
    if b.action.SetSpacing then b.action:SetSpacing(2) end
    b.lines = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
    b.lines:SetPoint("TOPLEFT", b.action, "BOTTOMLEFT", 20, -3); b.lines:SetJustifyH("LEFT")
    b.advice = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
    b.advice:SetPoint("TOPLEFT", b.lines, "BOTTOMLEFT", -20, -3); b.advice:SetJustifyH("LEFT")
    -- Mark this block's steps done (you did them without the guide), like the list's check boxes (user, 2026-11-13).
    b.check = CreateFrame("Button", nil, b)
    b.check:SetSize(16, 16); b.check:SetPoint("TOPRIGHT", -3, -2)
    b.check.box = b.check:CreateTexture(nil, "ARTWORK"); b.check.box:SetAllPoints(); b.check.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    b.check:SetScript("OnClick", function()
        for _, i in ipairs(b.group or {}) do if UI.model then UI.model:ToggleStep(i) end end
        UI.Refresh()
    end)
    b.check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:SetText(L["Mark this step done (you did it already). Undo it with its check box in the list."], 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    b.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.items = {} -- RestedXP's route: one line per line of the step, each with its own check box
    b.tab, b.tabEdge = false, false -- made when the card first shows "Step N"
    -- The advice is one row there; the whole of it on hover (user, 2026-11-28: "still using to much space").
    b:SetScript("OnEnter", function(self)
        if not self.fullAdvice then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.fullAdvice, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Click: the pin and the arrow on this step; right-click: its options (user, 2026-11-15).
    Drags(b)
    b:SetScript("OnMouseUp", function(self, button)
        local i = self.group and self.group[1]
        if not i or (Gu.box and Gu.box.dragged) then return end
        if button == "RightButton" then UI.StepMenu(i, self) else UI.PinStep(i) end
    end)
    return b
end

-- One list row: the step's text and its number on the right.
local function Row(parent)
    local r = CreateFrame("Frame", nil, parent)
    r.band = r:CreateTexture(nil, "BACKGROUND")
    r.band:SetAllPoints(); r.band:SetColorTexture(1, 1, 1, 0)
    r.num = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 11)
    r.num:SetPoint("TOPRIGHT", -4, -3); r.num:SetJustifyH("RIGHT"); r.num:SetTextColor(0.6, 0.6, 0.6)
    r.label = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
    r.label:SetPoint("TOPLEFT", 24, -3); r.label:SetJustifyH("LEFT")
    -- Mark the step done (you did it without the guide), or undo it.
    r.check = CreateFrame("Button", nil, r)
    r.check:SetSize(16, 16); r.check:SetPoint("TOPLEFT", 3, -2)
    r.check.box = r.check:CreateTexture(nil, "ARTWORK"); r.check.box:SetAllPoints(); r.check.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    r.check.mark = r.check:CreateTexture(nil, "OVERLAY"); r.check.mark:SetAllPoints(); r.check.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    r.check:SetScript("OnClick", function()
        if r.rx then UI.ToggleWhole(r.rx) elseif r.step then UI.ToggleStep(r.step) end
    end)
    r.check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:SetText(L["Mark this step done (you did it already), or click again to undo."], 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    r.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Click a step: the box shows it (back or ahead), with the arrow on it (user, 2026-11-14).
    r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.07)
    Drags(r)
    r:SetScript("OnMouseUp", function(self) if self.step and not self.isHeader and not (Gu.box and Gu.box.dragged) then UI.ViewStep(self.step) end end)
    r:SetScript("OnEnter", function(self)
        if not self.step or self.isHeader then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Step "] .. (self.rx or self.step), 1, 0.82, 0)
        GameTooltip:AddLine(L["Click: show this step in the guide, with the arrow on it. From there you can go back to your step or continue from this one."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.isHeader, r.rx = false, false
    return r
end

-- Your size (width, and the most height the box takes).
function Gu.Size(f)
    return f.w or WIDTH, f.h or HEIGHT
end

function Gu.Box()
    if Gu.box then return Gu.box end
    local f = CreateFrame("Frame", "DufforthTweaksHelperGuideBox", UIParent, "BackdropTemplate")
    -- The game would restore an older box's size and place over ours: we keep them ourselves.
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    local size = Gu.DB().size
    f.w, f.h = size and size[1] or WIDTH, size and size[2] or HEIGHT
    f:SetSize(f.w, f.h)
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -180)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f:SetBackdropColor(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.97) -- nearly solid: the world doesn't show through
        f:SetBackdropBorderColor(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
    end
    f:SetMovable(true); f:SetClampedToScreen(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f.dragged = false
    f:SetScript("OnDragStart", MoveBox)
    f:SetScript("OnDragStop", DropBox)
    local p = Gu.DB().point
    if p then f:ClearAllPoints(); f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end

    -- Resize from the bottom-right corner; only a size you drag is remembered.
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H); if f.SetMaxResize then f:SetMaxResize(MAX_W, MAX_H) end end
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(11, 11); f.grip:SetPoint("BOTTOMRIGHT", -1, 1); f.grip:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
    f.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    f.grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    f.grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    -- Your size is the most the box takes; it shrinks to fit what it shows (user, 2026-11-13: the frame
    -- went past the content). While you drag, it is redrawn so you see what fits.
    f.grip:SetScript("OnMouseDown", function()
        f.sizing = true
        f:SetHeight(f.h) -- drag from your size, not the fitted one
        f:StartSizing("BOTTOMRIGHT")
    end)
    f.grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        f.sizing = false
        Gu.DB().size = { math.floor(f.w + 0.5), math.floor(f.h + 0.5) }
        UI.Refresh()
    end)
    local lastDraw = 0
    f:SetScript("OnSizeChanged", function(self, w, h)
        if not self.sizing or type(w) ~= "number" or type(h) ~= "number" then return end -- only a size you drag
        self.w, self.h = w, h
        local now = GetTime and GetTime() or 0
        if now - lastDraw >= 0.05 or now == 0 then lastDraw = now; UI.Refresh() end
    end)

    -- The window's header (user, 2026-11-28: previous and next "should be only icons in the header"): the part's name
    -- (the section bar, or the progress bar on a questline guide) and previous, next, menu and minimize icons.
    f.strip = f:CreateTexture(nil, "BORDER")
    f.strip:SetPoint("TOPLEFT", 1, -1); f.strip:SetPoint("TOPRIGHT", -1, -1); f.strip:SetHeight(Gu.HEADER)
    f.strip:SetColorTexture(Gu.CARD_BG[1], Gu.CARD_BG[2], Gu.CARD_BG[3], 1)
    f.stepNum = Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), 14)
    f.hide = Flat(f, nil, Gu.ICON, Gu.ICON, "Interface\\Buttons\\UI-MinusButton-Up")
    f.menuButton = Flat(f, nil, Gu.ICON, Gu.ICON, "Interface\\Buttons\\UI-OptionsButton")
    f.skip = Flat(f, nil, Gu.ICON, Gu.ICON, "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    f.back = Flat(f, nil, Gu.ICON, Gu.ICON, "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    f.hide:SetPoint("TOPRIGHT", -2, -2)
    f.menuButton:SetPoint("RIGHT", f.hide, "LEFT", -2, 0)
    f.skip:SetPoint("RIGHT", f.menuButton, "LEFT", -4, 0)
    f.back:SetPoint("RIGHT", f.skip, "LEFT", -2, 0)
    f.best = Flat(f, L["Best"], 36, 18)
    f.stepNum:Hide(); f.best:Hide()
    for _, o in ipairs({ f.hide, f.menuButton, f.skip, f.back }) do o:SetFrameLevel((f:GetFrameLevel() or 1) + 20) end
    -- Viewing a step other than yours: back to yours, or carry on from the one shown.
    f.viewBar = CreateFrame("Frame", nil, f)
    f.viewBar:SetHeight(22)
    f.viewBar.bg = f.viewBar:CreateTexture(nil, "BACKGROUND"); f.viewBar.bg:SetAllPoints(); f.viewBar.bg:SetColorTexture(0.12, 0.2, 0.32, 1)
    f.viewBar.label = Gu.Font(f.viewBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
    f.viewBar.label:SetPoint("LEFT", 6, 0)
    f.viewBar.back = Flat(f.viewBar, L["Back to my step"], 96, 18); f.viewBar.back:SetPoint("RIGHT", -2, 0)
    f.viewBar.go = Flat(f.viewBar, L["Continue from here"], 116, 18); f.viewBar.go:SetPoint("RIGHT", f.viewBar.back, "LEFT", -4, 0)
    f.viewBar.back:SetScript("OnClick", function() UI.BackToStep() end)
    f.viewBar.go:SetScript("OnClick", function() UI.ContinueFrom(UI.viewing) end)
    f.viewBar:Hide()
    -- The Menu panel (user, 2026-11-14: "menu is really bad"): three titled sections, plain rows, check boxes
    -- for on/off, < value > for sizes, so each row says what it is and whether it's on.
    f.tools = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.tools:SetPoint("TOPRIGHT", f.menuButton, "BOTTOMRIGHT", 0, -2); f.tools:SetWidth(TOOLS_W)
    f.tools:SetFrameStrata("FULLSCREEN_DIALOG") -- unit frames drew through it
    if f.tools.SetClampedToScreen then f.tools:SetClampedToScreen(true) end
    if f.tools.SetBackdrop then
        f.tools:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f.tools:SetBackdropColor(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.98)
        f.tools:SetBackdropBorderColor(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
    end
    f.tools:Hide()
    local y = -6
    local function Section(title)
        if y < -6 then
            local line = f.tools:CreateTexture(nil, "BORDER")
            line:SetColorTexture(1, 1, 1, 0.1); line:SetHeight(1)
            line:SetPoint("TOPLEFT", 8, y - 2); line:SetPoint("TOPRIGHT", -8, y - 2)
            y = y - 6
        end
        local fs = Gu.Font(f.tools:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 10)
        fs:SetPoint("TOPLEFT", 10, y); fs:SetTextColor(1, 0.82, 0); fs:SetText(title)
        y = y - 15
    end
    local function MenuRow(kind, text)
        local b = CreateFrame("Button", nil, f.tools)
        b:SetHeight(MENU_ROW); b:SetPoint("TOPLEFT", 4, y); b:SetPoint("TOPRIGHT", -4, y)
        b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 0.7)
        local x = 8
        if kind == "toggle" then
            b.box = b:CreateTexture(nil, "ARTWORK"); b.box:SetSize(18, 18); b.box:SetPoint("LEFT", 3, 0)
            b.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
            b.check = b:CreateTexture(nil, "OVERLAY"); b.check:SetSize(18, 18); b.check:SetPoint("LEFT", 3, 0)
            b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check"); b.check:Hide()
            x = 25
        end
        b.label = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
        b.label:SetPoint("LEFT", x, 0); b.label:SetJustifyH("LEFT"); b.label:SetText(text)
        b.text = text
        if kind == "action" then
            b.more = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 12)
            b.more:SetPoint("RIGHT", -6, 0); b.more:SetText(">")
        elseif kind == "value" then
            b.up = Flat(b, ">", 18, 16); b.up:SetPoint("RIGHT", -4, 0)
            b.value = Gu.Font(b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
            b.value:SetPoint("RIGHT", b.up, "LEFT", -2, 0); b.value:SetWidth(42); b.value:SetJustifyH("CENTER")
            b.value:SetTextColor(1, 0.82, 0)
            b.down = Flat(b, "<", 18, 16); b.down:SetPoint("RIGHT", b.value, "LEFT", -2, 0)
        end
        y = y - MENU_ROW
        return b
    end

    Section(L["Guide"])
    -- Guides: the leveling route or a questline guide (attunements, Cozy Sleeping Bag).
    f.guides = MenuRow("action", L["Guides and zones"])
    -- Every step of this part of the route: what you did, where you are, what's next (user, 2026-11-14).
    f.stepsButton = MenuRow("toggle", L["Show step list"])
    f.stepsButton:SetScript("OnClick", function()
        Gu.DB().listOpen = not Gu.DB().listOpen
        UI.follow, UI.scrolled = true, false
        UI.Refresh()
    end)
    Tip(f.stepsButton, L["Opens every step of this part of the route under the cards: done, yours and next."])
    -- The arrow and the map pin back on your step, after looking at another step or quest.
    f.pin = MenuRow("plain", L["Back to my step"])
    -- Were the strip's < > and Best buttons.
    f.bestRow = MenuRow("plain", L["Best step for my level"])
    f.bestRow:SetScript("OnClick", function() f.tools:Hide(); UI.GoRecommended() end)
    -- Where you left off, from the quests you did (GuideFind.lua); runs only when pressed.
    f.findRow = MenuRow("plain", L["Find my step"])
    f.findRow:SetScript("OnClick", function() f.tools:Hide(); if UI.FindOpen then UI.FindOpen() end end)
    Tip(f.findRow, L["Looks at the quests you have done and finds where you left off in the route. It shows the part and step first and moves nothing until you press Continue."])
    f.arrowToggle = MenuRow("toggle", L["Waypoint arrow"])
    f.worldToggle = MenuRow("toggle", L["Show step numbers on world map"])
    f.miniToggle = MenuRow("toggle", L["Show step numbers on minimap"])
    f.linesToggle = MenuRow("toggle", L["Show route lines"])
    f.dungeonRoute = MenuRow("toggle", L["Include dungeons"])
    f.dungeonRoute:SetScript("OnClick", function()
        local before = UI.RouteName()
        Gu.DB().withDungeons = not Gu.DB().withDungeons
        UI.follow, UI.scrolled, UI.section, UI.lastCurrent = true, false, nil, nil
        UI.NoteSwitch(before, UI.RouteName())
        UI.Refresh()
    end)
    Tip(f.dungeonRoute, L["Follow RestedXP's dungeon guide instead: the same leveling with its dungeon runs and dungeon quests."])
    Section(L["Automation"])
    f.autoToggle = MenuRow("toggle", L["Auto accept and hand in"])
    f.vendorToggle = MenuRow("toggle", L["Sell junk and repair"])
    f.vendorToggle:SetScript("OnClick", function()
        local q = DufforthTweaksHelperQuestAuto
        if q then q.SetVendorEnabled(not q.VendorEnabled()) end
        Gu.SetOn(f.vendorToggle, q and q.VendorEnabled())
    end)
    f.scanToggle = MenuRow("toggle", L["Sound for rare monsters"])
    f.scanToggle:SetScript("OnClick", function() Gu.DB().scanSound = Gu.DB().scanSound == false; Gu.SetOn(f.scanToggle, Gu.DB().scanSound ~= false) end)
    Tip(f.scanToggle, L["Plays a sound and flashes the game's icon when a rare monster of your current steps shows on a nameplate (once a minute)."])
    -- Look of the box (user, 2026-11-14): size, opacity, text size, hidden in combat or dungeons.
    Section(L["Look"])
    f.scaleButton = MenuRow("value", L["Size"])
    f.alphaButton = MenuRow("value", L["Opacity"])
    f.fontButton = MenuRow("value", L["Text size"])
    f.narrowToggle = MenuRow("toggle", L["Narrow font"])
    f.combatToggle = MenuRow("toggle", L["Hide in combat"])
    f.dungeonToggle = MenuRow("toggle", L["Hide in dungeons"])
    f.tools:SetHeight(-y + 6)
    local widest = 0
    for _, child in ipairs({ f.tools:GetChildren() }) do
        local label = rawget(child, "label")
        if label then widest = math.max(widest, tonumber((label:GetUnboundedStringWidth())) or 0) end
    end
    f.tools:SetWidth(math.max(TOOLS_W, math.ceil(widest) + 44))
    local function Stepper(b, key, list, default, after)
        local function go(dir)
            Gu.DB()[key] = UI.StepIn(list, Gu.DB()[key] or default, dir)
            UI.ApplyLook()
            if after then after() end
        end
        b.down:SetScript("OnClick", function() go(-1) end)
        b.up:SetScript("OnClick", function() go(1) end)
        b:SetScript("OnClick", function() go(1) end)
    end
    Stepper(f.scaleButton, "scale", UI.SCALES, 1)
    Stepper(f.alphaButton, "opacity", UI.OPACITIES, 1)
    Stepper(f.fontButton, "fontDelta", UI.FONT_DELTAS, 0, function() UI.Refresh() end)
    f.narrowToggle:SetScript("OnClick", function()
        Gu.DB().fontFace = Gu.DB().fontFace ~= "narrow" and "narrow" or nil
        UI.ApplyLook()
        UI.Refresh()
    end)
    Tip(f.narrowToggle, L["Narrower letters, so more fits on a line. Off: the game's own font, as RestedXP."])
    f.combatToggle:SetScript("OnClick", function() Gu.DB().hideInCombat = not Gu.DB().hideInCombat; UI.ApplyLook() end)
    f.dungeonToggle:SetScript("OnClick", function() Gu.DB().hideInDungeons = not Gu.DB().hideInDungeons; UI.ApplyLook() end)
    for key, row in pairs({ worldNumbers = f.worldToggle, miniNumbers = f.miniToggle, routeLines = f.linesToggle }) do
        row:SetScript("OnClick", function()
            UI.CharData()[key] = not UI.MapOption(key)
            Gu.pinned, UI.miniKey, UI.mapDrawnFor = nil, nil, nil
            UI.Refresh()
            UI.ApplyLook()
            UI.SafeDrawMap()
            if UI.model then pcall(UI.DrawMinimapPins, UI.model) end
        end)
    end
    Tip(f.scaleButton, L["The size of the guide box and its bar."])
    Tip(f.alphaButton, L["How see-through the guide box is."])
    Tip(f.fontButton, L["The size of the text in the guide box."])
    Tip(f.combatToggle, L["Fades the guide box out while you fight."])
    Tip(f.dungeonToggle, L["Fades the guide box out inside dungeons and raids."])
    Tip(f.worldToggle, L["Your current steps' numbers on the world map. Off: nothing of the guide is drawn there; the arrow stays."])
    Tip(f.miniToggle, L["Your current steps' numbers on the minimap. Off: nothing of the guide is drawn there; the arrow stays."])
    Tip(f.linesToggle, L["Lines on the world map joining your step's points, in walking order (needs the world map numbers on)."])
    Tip(f.vendorToggle, L["At a vendor: sells your gray items and repairs your gear by itself. Hold Shift while opening the vendor to skip it once."])
    f.menuButton:SetScript("OnClick", function()
        GameTooltip:Hide() -- it covered the Menu
        if f.tools:IsShown() then f.tools:Hide() else f.guideMenu:Hide(); f.tools:Show() end
    end)
    Tip(f.menuButton, L["Guides, best step, auto quests, arrow and map numbers."])
    f.guideMenu = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.guideMenu:SetPoint("TOPRIGHT", f.menuButton, "BOTTOMRIGHT", 0, -2); f.guideMenu:SetSize(230, 20) -- re-anchored as a fly-out
    f.guideMenu:SetFrameStrata("FULLSCREEN_DIALOG")
    if f.guideMenu.SetBackdrop then
        f.guideMenu:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f.guideMenu:SetBackdropColor(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.98); f.guideMenu:SetBackdropBorderColor(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
    end
    f.guideMenu:Hide()
    if f.guideMenu.SetClampedToScreen then f.guideMenu:SetClampedToScreen(true) end
    -- Many zone parts: the menu scrolls with the mouse wheel instead of running off its frame (user, 2026-11-13).
    if f.guideMenu.EnableMouseWheel then f.guideMenu:EnableMouseWheel(true) end
    f.guideMenu:SetScript("OnMouseWheel", function(_, delta) UI.ScrollGuideMenu(delta > 0 and -3 or 3) end)
    f.guideMenu.more = Gu.Font(f.guideMenu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 11)
    f.guideMenu.more:SetPoint("BOTTOMLEFT", 8, 4); f.guideMenu.more:SetTextColor(0.65, 0.65, 0.65)
    f.guideRows = {}
    for k = 1, Gu.MENU_ROWS do
        local r = CreateFrame("Button", nil, f.guideMenu)
        r:SetSize(226, 20); r:SetPoint("TOPLEFT", 2, -2 - (k - 1) * 20)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.1)
        r.label = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
        r.label:SetPoint("LEFT", 6, 0); r.label:SetPoint("RIGHT", -4, 0); r.label:SetJustifyH("LEFT")
        if r.label.SetWordWrap then r.label:SetWordWrap(false) end
        if r.EnableMouseWheel then r:EnableMouseWheel(true) end
        r:SetScript("OnMouseWheel", function(_, delta) UI.ScrollGuideMenu(delta > 0 and -3 or 3) end)
        r:SetScript("OnClick", function(self)
            if self.isHeader then return end
            if self.route then UI.SelectPart(self.route, self.part, self.pruned)
            elseif self.bracket then UI.SelectBracket(self.bracket) else UI.SelectGuide(self.guide) end
        end)
        r:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.title or "", 1, 0.82, 0); GameTooltip:AddLine(self.note or "", 1, 1, 1, true); GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:Hide()
        f.guideRows[k] = r
    end
    -- Hover (or click) "Guides and zones": its list flies out to the left of the Menu and stays while the mouse is
    -- on the row or the list; it closes a moment after the mouse leaves both, or with the Menu.
    f.guides:SetScript("OnClick", function() UI.OpenGuideMenu() end)
    f.guides:SetScript("OnEnter", function() UI.OpenGuideMenu() end)
    f.tools:SetScript("OnHide", function() f.guideMenu:Hide() end)
    local listAway, menuAway = 0, 0
    f.tools:SetScript("OnUpdate", function(_, elapsed)
        elapsed = elapsed or 0
        local onList = UI.MouseOver(f.guideMenu) or UI.MouseOver(f.guides)
        -- The guide list: only while you're on it or its row (user, 2026-11-14: it stayed open).
        if f.guideMenu:IsShown() and not onList then
            listAway = listAway + elapsed
            if listAway > 0.3 then f.guideMenu:Hide(); listAway = 0 end
        else
            listAway = 0
        end
        -- The Menu itself: closes a moment after the mouse leaves it, its button and the list.
        if not (onList or UI.MouseOver(f.tools) or UI.MouseOver(f.menuButton)) then
            menuAway = menuAway + elapsed
            if menuAway > 0.8 then f.tools:Hide(); menuAway = 0 end
        else
            menuAway = 0
        end
    end)
    f.best:SetScript("OnClick", function() f.tools:Hide(); UI.GoRecommended() end)
    Tip(f.best, L["Go to the best step for you now: the first open step in the part of the route that still gives you experience at your level, going by the quests you have done."])
    f.routePct = Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 11); f.routePct:SetTextColor(0.65, 0.65, 0.65)
    f.routePct:SetPoint("LEFT", f.skip, "RIGHT", 8, 0)

    -- Errands (train, hearthstone, repair, class quest): a row each, click to point the arrow, X to skip.
    f.errandRows = {}
    for k = 1, 3 do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(Gu.ERRAND_H)
        r.band = r:CreateTexture(nil, "BACKGROUND"); r.band:SetAllPoints(); r.band:SetColorTexture(0.1, 0.14, 0.2, 1)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(14, 14); r.icon:SetPoint("LEFT", 6, 0)
        r.label = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
        r.label:SetPoint("LEFT", r.icon, "RIGHT", 5, 0); r.label:SetPoint("RIGHT", -26, 0); r.label:SetJustifyH("LEFT")
        if r.label.SetWordWrap then r.label:SetWordWrap(false) end
        r.skip = Flat(r, "X", 18, 16); r.skip:SetPoint("RIGHT", -3, 0)
        r.skip:SetScript("OnClick", function()
            if r.errand then Gu.DB().errandSkip = Gu.DB().errandSkip or {}; Gu.DB().errandSkip[r.errand.key] = true end
            UI.override = nil
            UI.Refresh()
        end)
        Tip(r.skip, L["Done or not needed: hide this errand."])
        r:SetScript("OnClick", function() UI.ErrandClicked(r.errand) end)
        r:SetScript("OnEnter", function(self)
            if not self.errand then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.errand.action, 1, 1, 1, 1, true)
            if self.errand.tip then GameTooltip:AddLine(self.errand.tip, 0.7, 0.7, 0.7, true) end
            GameTooltip:AddLine(L["Click: point the arrow there."], 0.5, 0.8, 1, true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:Hide()
        f.errandRows[k] = r
    end
    UI.BuildBar(f)

    -- Active steps, the progress bar, then the extras line.
    f.blocks = {}
    for k = 1, Gu.ACTIVE do f.blocks[k] = Gu.Block(f) end
    f.title, f.step = f.blocks[1].header, f.blocks[1].action -- the current step
    f.blocks[1].band:SetColorTexture(Gu.BAND_CURRENT[1], Gu.BAND_CURRENT[2], Gu.BAND_CURRENT[3], 1)
    f.along = Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12) -- along the way
    f.along:SetJustifyH("LEFT")
    f.progress = CreateFrame("StatusBar", nil, f)
    f.progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    f.progress:SetStatusBarColor(0.11, 0.5, 0.2); f.progress:SetMinMaxValues(0, 1) -- dark enough for white text
    f.progress.bg = f.progress:CreateTexture(nil, "BACKGROUND")
    f.progress.bg:SetAllPoints(); f.progress.bg:SetColorTexture(0, 0, 0, 0.6)
    f.progress.label = Gu.Font(f.progress:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
    f.progress.label:SetPoint("LEFT", 4, 0); f.progress.label:SetJustifyH("LEFT")
    if f.progress.label.SetWordWrap then f.progress.label:SetWordWrap(false) end
    Drags(f.progress)
    -- The whole-route percent only in the hover: always on screen it was noise (user, 2026-11-13).
    f.progress.pace = Gu.Font(f.progress:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 10)
    f.progress.pace:SetPoint("RIGHT", -10, 0) -- clear of the resize corner
    f.progress.pace:SetJustifyH("RIGHT")
    -- Short and labelled, with nothing the line already says (user, 2026-11-28: "a lot of information no idea what it
    -- is ... i dont want to see reseted"; rested XP has the Alts tab). Under the line, so it doesn't cover the steps.
    f.progress:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(UI.ProgressTip(self), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.progress:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.note = Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12) -- (unused since 4.27: extra rows)
    -- Class, dungeon and gray quests as rows you can hover and click (user, 2026-11-13).
    f.extraRows = {}
    for k = 1, 16 do
        local r = CreateFrame("Button", nil, f)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
        r.label = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
        r.label:SetPoint("TOPLEFT", 2, -1); r.label:SetJustifyH("LEFT")
        r:SetScript("OnClick", function(self) UI.ExtraClicked(self.item) end)
        r:SetScript("OnEnter", function(self)
            local item = self.item
            if not item then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(item.tipTitle or "", 1, 0.82, 0)
            for _, line in ipairs(item.tip or {}) do GameTooltip:AddLine(line, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:Hide()
        f.extraRows[k] = r
    end
    f.note:SetJustifyH("LEFT")

    -- Section bar: levels and zone, Done / Next toggles, < > to browse.
    f.bar = CreateFrame("Frame", nil, f)
    f.bar.band = f.bar:CreateTexture(nil, "BACKGROUND")
    f.bar.band:SetAllPoints(); f.bar.band:SetColorTexture(Gu.CARD_BG[1], Gu.CARD_BG[2], Gu.CARD_BG[3], 1)
    f.bar:SetScript("OnEnter", function(self) -- the whole name and the guide's, cut from the header
        if not self.partTip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(self.partTip, 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    f.bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.bar.label = Gu.Font(f.bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 12)
    f.bar.label:SetPoint("LEFT", 6, 0); f.bar.label:SetJustifyH("LEFT")
    if f.bar.label.SetWordWrap then f.bar.label:SetWordWrap(false) end
    -- The footer on RestedXP's route (user, 2026-11-28: "like rested xp ... using my logo ... show the class im playing
    -- since the guide is choosed acording the class"): logo, part and guide, your class, settings.
    f.bar.logo = f.bar:CreateTexture(nil, "ARTWORK"); f.bar.logo:SetSize(Gu.FOOTER - 6, Gu.FOOTER - 6)
    f.bar.logo:SetPoint("LEFT", 3, 0); f.bar.logo:SetTexture(UI.ICON)
    f.bar.sub = Gu.Font(f.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 10)
    f.bar.sub:SetJustifyH("LEFT")
    if f.bar.sub.SetWordWrap then f.bar.sub:SetWordWrap(false) end
    f.bar.classIcon = f.bar:CreateTexture(nil, "ARTWORK"); f.bar.classIcon:SetSize(18, 18)
    f.bar.classIcon:SetPoint("RIGHT", -(2 * Gu.ICON + 8), 0)
    f.bar.top = f.bar:CreateTexture(nil, "BORDER")
    f.bar.top:SetPoint("TOPLEFT"); f.bar.top:SetPoint("TOPRIGHT"); f.bar.top:SetHeight(1)
    f.bar.top:SetColorTexture(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
    f.nextSection = Flat(f.bar, nil, 18, 18, "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"); f.nextSection:SetPoint("RIGHT", -2, 0)
    f.prevSection = Flat(f.bar, nil, 18, 18, "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"); f.prevSection:SetPoint("RIGHT", f.nextSection, "LEFT", -2, 0)
    f.nextToggle = Flat(f.bar, L["Next"], 34, 18); f.nextToggle:SetPoint("RIGHT", f.prevSection, "LEFT", -5, 0)
    f.doneToggle = Flat(f.bar, L["Done"], 34, 18); f.doneToggle:SetPoint("RIGHT", f.nextToggle, "LEFT", -2, 0)
    f.bar.label:SetPoint("RIGHT", f.doneToggle, "LEFT", -4, 0)

    -- The section's steps.
    f.list = CreateFrame("Frame", nil, f)
    Drags(f.list); Drags(f.bar)
    f.list:EnableMouseWheel(true)
    f.rows = {}
    for k = 1, Gu.ROWS do f.rows[k] = Row(f.list) end
    f.empty = f.list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.empty:SetPoint("TOPLEFT", 4, -4); f.empty:SetJustifyH("LEFT")

    local function Follow() UI.follow, UI.scrolled = true, false; UI.Refresh() end
    -- Every click about your step leaves a quest you clicked (user, 2026-11-14: the map pin button moved the game's
    -- pin, but the arrow stayed on the class quest).
    f.skip:SetScript("OnClick", function() UI.model:Skip(); UI.override = nil; Gu.pinned = nil; UI.Refresh() end)
    f.back:SetScript("OnClick", function() UI.model:Back(); UI.override = nil; Gu.pinned = nil; UI.Refresh() end)
    f.pin:SetScript("OnClick", function() f.tools:Hide(); UI.BackToStep() end)
    f.hide:SetScript("OnClick", function() UI.SetCollapsed(true) end)
    f.arrowToggle:SetScript("OnClick", function() UI.SetArrowShown(not Gu.DB().arrow) end)
    f.autoToggle:SetScript("OnClick", function()
        local auto = DufforthTweaksHelperQuestAuto
        if auto then auto.SetEnabled(not auto.Enabled()) end
        UI.Refresh()
    end)
    f.doneToggle:SetScript("OnClick", function() Gu.DB().showDone = not Gu.DB().showDone; Follow() end)
    f.nextToggle:SetScript("OnClick", function() Gu.DB().showNext = not Gu.DB().showNext; Follow() end)
    f.prevSection:SetScript("OnClick", function() UI.override = nil; UI.Browse(-1) end)
    f.nextSection:SetScript("OnClick", function() UI.override = nil; UI.Browse(1) end)
    f.list:SetScript("OnMouseWheel", function(_, delta) UI.Scroll(-delta) end)

    Tip(f.back, L["Back: bring back the step you skipped last."])
    Tip(f.skip, L["Skip this step (and, for a pick-up, that quest's steps)."])
    Tip(f.pin, L["Put the arrow back on your current step."])
    Tip(f.arrowToggle, function() return Gu.DB().arrow and L["Hide the waypoint arrow."] or L["Show the waypoint arrow."] end)
    Tip(f.hide, L["Minimize: the guide shrinks to its round icon. Click the icon to open it again."])
    Tip(f.autoToggle, function()
        local on = DufforthTweaksHelperQuestAuto and DufforthTweaksHelperQuestAuto.Enabled()
        return (on and L["Auto quests on: "] or L["Auto quests off: "]) .. L["accepts quests that fit and hands in finished ones; a choice of rewards waits for you. Hold Shift to do one yourself."]
    end)
    Tip(f.doneToggle, function() return Gu.DB().showDone and L["Hide the steps behind you."] or L["Show the steps behind you (checked)."] end)
    -- Rows: a check box marks a step done by hand.
    Tip(f.nextToggle, function() return Gu.DB().showNext and L["Hide the steps ahead (keep only the current one)."] or L["Show the steps ahead."] end)
    Tip(f.prevSection, L["Previous part of the route. A new step brings you back to yours."])
    Tip(f.nextSection, L["Next part of the route. A new step brings you back to yours."])
    Tip(f.grip, L["Drag to resize."])

    Gu.box = f
    if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
        DufforthTweaksHelper.RegisterMovable({ label = L["Leveling guide"], get = function() return Gu.box end,
            enter = function(b) b:Show() end, leave = function() UI.Refresh() end })
    end
    return f
end

-- Extra lines: class quests, dungeon quests, gray quests to abandon.
local function Extras(model)
    local parts = {}
    local class = model:ClassQuests()[1]
    if class then parts[#parts + 1] = string.format(L["|cffc080ffClass quest:|r %s (%s)"], class.title, class.giver) end
    local dungeons = model:DungeonQuests()
    if #dungeons > 0 then parts[#parts + 1] = string.format(L["|cff73bfff%d dungeon quest%s to pick up|r"], #dungeons, #dungeons == 1 and "" or "s") end
    local gray = model:GrayInLog()
    if #gray > 0 then parts[#parts + 1] = string.format(L["|cff9d9d9dAbandon %d gray quest%s|r"], #gray, #gray == 1 and "" or "s") end
    return table.concat(parts, "  ")
end
