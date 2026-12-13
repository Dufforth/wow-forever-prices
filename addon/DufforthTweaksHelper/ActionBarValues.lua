-- A number on each spell on your action bars: what one cast is expected to do (average with crit, with your
-- bonuses and talents), damage in white-gold, heals in green (user, 2026-12-06). Blizzard bars, plus Bartender4 and
-- ElvUI bars when they are loaded. The number sits inside the button, bottom centre, with a thick outline, a shadow
-- and a faint dark band so it reads on any icon (user, 2026-12-06: "inside the spell icon mid buttom part"); its
-- size is clamped to the button so it never spills over the XP bar. Hover a button for the details. Options live in
-- DufforthTweaksHelperDB.spellValues (account-wide); SpellValuesSettings.lua draws them.
-- Updates are throttled: a change marks the bars dirty, a small ticker redraws at most 4 times a second (once a second
-- in combat), and the bonuses are read once per change, not per button.
local C = DufforthTweaksHelperSpellCalc
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local V = {}
DufforthTweaksHelperSpellValues = V
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.SpellValues = V

V.SIZE_MIN, V.SIZE_MAX = 7, 16
-- Where the number goes; "next" is the order of the settings button.
V.POSITIONS = {
    inside = { next = "top", label = L["Place: inside, bottom"] },
    top = { next = "under", label = L["Place: inside, top"] },
    under = { next = "inside", label = L["Place: under the button"] },
}
V.DEFAULTS = {
    show = true, size = 10, position = "inside",
    damage = { 1, 0.86, 0.45 }, heal = { 0.35, 1, 0.35 },
}

function V.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.spellValues = db.spellValues or {}
    local o = db.spellValues
    for k, v in pairs(V.DEFAULTS) do
        if o[k] == nil then
            if type(v) == "table" then o[k] = { v[1], v[2], v[3] } else o[k] = v end
        end
    end
    -- 4.38.0 put the number under the button (over the XP bar); move everyone inside once.
    if not o.insideV2 then
        if o.position == "under" or o.position == "over" then o.position = "inside" end
        o.insideV2 = true
    end
    if not V.POSITIONS[o.position] then o.position = "inside" end
    -- The advisor's own switch and per-class choice are now the One-button helper's one switch (OneButton.lua);
    -- it reads the old value once (its migration) before they go.
    if (o.advisor ~= nil or o.takeover ~= nil) and DufforthTweaksHelperOneButton then DufforthTweaksHelperOneButton.DB() end
    o.takeover, o.advisor = nil, nil
    return o
end

local function Lockdown() return InCombatLockdown and InCombatLockdown() or false end

-- ---- Buttons ----
local EXTRA = {}
local function AddRange(list, seen, prefix, count)
    for i = 1, count do
        local b = _G[prefix .. i]
        if b and not seen[b] then seen[b] = true; list[#list + 1] = b end
    end
end

function V.Buttons()
    local OB = DufforthTweaksHelperOneButton
    local list, seen = {}, {}
    if OB and OB.AllBarButtons then
        for _, b in ipairs(OB.AllBarButtons()) do if not seen[b] then seen[b] = true; list[#list + 1] = b end end
    else
        for _, p in ipairs({ "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
            "MultiBarRightButton", "MultiBarLeftButton" }) do AddRange(list, seen, p, 12) end
    end
    if _G.Bartender4 or _G.BT4Button1 then AddRange(list, seen, "BT4Button", 180) end
    if _G.ElvUI or _G.ElvUI_Bar1Button1 then
        for bar = 1, 15 do AddRange(list, seen, "ElvUI_Bar" .. bar .. "Button", 12) end
    end
    for _, b in ipairs(EXTRA) do if not seen[b] then seen[b] = true; list[#list + 1] = b end end
    return list
end

local function Slot(button)
    local OB = DufforthTweaksHelperOneButton
    if OB and OB.ButtonSlot then return OB.ButtonSlot(button) end
    local slot = button.action
    if type(slot) ~= "number" and button.GetAttribute then slot = button:GetAttribute("action") end
    return type(slot) == "number" and slot or nil
end
V.Slot = Slot

-- The spell rank on an action slot (a spell, or the spell a macro casts).
function V.SpellOnSlot(slot)
    if not (slot and GetActionInfo) then return nil end
    local ok, kind, id = pcall(GetActionInfo, slot)
    if not ok then return nil end
    if kind == "spell" then return tonumber(id) end
    if kind == "macro" and GetMacroSpell then
        local ok2, spell = pcall(GetMacroSpell, id)
        if ok2 then return tonumber(spell) end
    end
end

-- ---- The label ----
local labels = {}
V.labels = labels

-- The font size that fits the button: never taller than a third of it (Blizzard 36 px, Bartender4 36, ElvUI 32).
function V.FitSize(size, height)
    height = tonumber(height) or 36
    if height <= 0 then height = 36 end
    return math.max(6, math.min(size, math.floor(height / 3)))
end

local function Style(fs, button)
    local o = V.DB()
    local font = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    local width = button.GetWidth and button:GetWidth() or 36
    local height = button.GetHeight and button:GetHeight() or 36
    if fs.SetFont then pcall(fs.SetFont, fs, font, V.FitSize(o.size, height), "THICKOUTLINE") end
    if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 1) end
    if fs.SetShadowOffset then fs:SetShadowOffset(1, -1) end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetWidth and (tonumber(width) or 0) > 4 then fs:SetWidth(width - 2) end
    if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
    fs:ClearAllPoints()
    if o.position == "under" then
        fs:SetPoint("TOP", button, "BOTTOM", 0, -1)
    elseif o.position == "top" then
        fs:SetPoint("TOP", button, "TOP", 0, -2)
    else
        fs:SetPoint("BOTTOM", button, "BOTTOM", 0, 2)
    end
    local band = rawget(fs, "dthBand")
    if band then
        band:ClearAllPoints()
        band:SetPoint("TOPLEFT", fs, "TOPLEFT", 0, 1)
        band:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 0, -1)
        band:SetShown(o.position ~= "under" and fs:IsShown())
    end
end
V.Style = Style

local function Label(button)
    local fs = labels[button]
    if fs or Lockdown() then return fs end
    local holder = CreateFrame("Frame", nil, button)
    holder:SetAllPoints(button)
    holder:SetFrameLevel((button.GetFrameLevel and button:GetFrameLevel() or 1) + 3)
    if holder.EnableMouse then holder:EnableMouse(false) end
    -- A faint dark band behind the number, so it reads on bright icons too.
    local band = holder:CreateTexture(nil, "ARTWORK")
    band:SetColorTexture(0, 0, 0, 0.45)
    fs = holder:CreateFontString(nil, "OVERLAY")
    rawset(fs, "dthBand", band)
    Style(fs, button)
    labels[button] = fs
    return fs
end

function V.Text(value)
    if not value or (value.avg or 0) <= 0 then return nil end
    return C.Short(value.avg)
end

function V.Restyle()
    for button, fs in pairs(labels) do Style(fs, button) end
    V.MarkDirty()
end

function V.Refresh()
    local o = V.DB()
    for _, button in ipairs(V.Buttons()) do
        local fs = Label(button)
        if fs then
            local value = o.show and C.Value(V.SpellOnSlot(Slot(button))) or nil
            local text = V.Text(value)
            if text and (not button.IsShown or button:IsShown()) then
                local c = value.kind == "heal" and o.heal or o.damage
                fs:SetText(text)
                fs:SetTextColor(c[1], c[2], c[3])
                fs:Show()
            else
                fs:Hide()
            end
            local band = rawget(fs, "dthBand")
            if band then band:SetShown(fs:IsShown() and o.position ~= "under") end
        end
    end
end

-- ---- Hover: the details under the game's own tooltip ----
function V.AddHover(tip, slot)
    if not V.DB().show then return end
    local v = C.Value(V.SpellOnSlot(slot))
    if not (v and tip and tip.AddDoubleLine) then return end
    tip:AddLine(" ")
    for _, pair in ipairs(C.HoverLines(v)) do tip:AddDoubleLine(pair[1], pair[2], 0.8, 0.8, 0.8, 1, 1, 1) end
    tip:AddLine(L["Coefficients follow the generic rule; no Forever source."], 0.6, 0.6, 0.6, true)
    if tip.Show then tip:Show() end
end

-- ---- Throttled updates ----
local dirty, since = true, 0
V.version = 0 -- counts changes of bars, spells, stats and buffs: the advisor's spell list is rebuilt only when it moves
function V.MarkDirty() dirty = true; V.version = V.version + 1 end

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, delta)
    since = since + (delta or 0)
    if not dirty then return end
    if since < (Lockdown() and 1 or 0.25) then return end
    since, dirty = 0, false
    local ok, err = pcall(V.Refresh)
    if not ok then V.lastError = err end
end)

local BONUS = { UNIT_INVENTORY_CHANGED = true, PLAYER_EQUIPMENT_CHANGED = true, UNIT_AURA = true, UNIT_STATS = true,
    UNIT_ATTACK_POWER = true, UNIT_RANGED_ATTACK_POWER = true, UNIT_DAMAGE = true, UNIT_RANGEDDAMAGE = true,
    PLAYER_DAMAGE_DONE_MODS = true, COMBAT_RATING_UPDATE = true, UPDATE_SHAPESHIFT_FORM = true }
local TALENTS = { CHARACTER_POINTS_CHANGED = true, PLAYER_TALENT_UPDATE = true }
local SPELLS = { SPELLS_CHANGED = true, LEARNED_SPELL_IN_TAB = true, PLAYER_ENTERING_WORLD = true, PLAYER_LEVEL_UP = true }

local events = CreateFrame("Frame")
for _, list in ipairs({ BONUS, TALENTS, SPELLS }) do
    for e in pairs(list) do pcall(events.RegisterEvent, events, e) end
end
for _, e in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "PLAYER_LOGIN" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, unit)
    if BONUS[event] then
        if unit and unit ~= "player" and event ~= "PLAYER_EQUIPMENT_CHANGED" then return end
        C.Invalidate(false)
    elseif TALENTS[event] then
        C.Invalidate(true)
    elseif SPELLS[event] then
        C.Forget()
    end
    if event == "PLAYER_LOGIN" and hooksecurefunc and GameTooltip then
        pcall(hooksecurefunc, GameTooltip, "SetAction", function(tip, slot) pcall(V.AddHover, tip, slot) end)
    end
    V.MarkDirty()
end)

-- Other files (or another bar addon) can add buttons.
function V.AddButton(button) EXTRA[#EXTRA + 1] = button; V.MarkDirty() end
