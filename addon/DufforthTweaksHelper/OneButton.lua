-- One-button helper + advisor, the same for every class (user, 2026-12-06: "this should be available for all
-- clasess ... i dont want features for specific class only"). One switch, one macro ("DTH Button", kept up to
-- date for the character you play), one next-spell icon (SpellAdvisorUI.lua) and one picture on the button.
-- Classes with proven rules (Warrior, Druid, Hunter, Paladin, Shaman) register them here as the engine's rules:
-- how to write the macro, what the next press casts, what goes on its own key and the notes under the icon. Every
-- other class gets the generic rule: the best damage spell on your bars (SpellAdvisor.ChooseDamage). It writes the
-- macro between fights and recommends; it never casts.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local OB = {}
DufforthTweaksHelperOneButton = OB
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.OneButton = OB

OB.MACRO_NAME, OB.MACRO_AOE = "DTH Button", "DTH Button AoE"
OB.MACRO_ICON = "INV_MISC_QUESTIONMARK" -- the game's dynamic macro icon; our picture of the next press sits on top
OB.MACRO_LIMIT = 255

-- The old class helpers: their saved options (read once for the move to one switch) and their macro names, renamed
-- in place so a button already on your bar keeps working.
OB.CLASSES = {
    WARRIOR = { key = "warrior", single = "DTH Warrior", aoe = "DTH Warrior AoE" },
    DRUID = { key = "druid", single = "DTH Druid" },
    HUNTER = { key = "hunter", single = "DTH Hunter" },
    PALADIN = { key = "paladin", single = "DTH Paladin" },
    SHAMAN = { key = "shaman", single = "DTH Shaman" },
}

local function Lockdown() return InCombatLockdown and InCombatLockdown() and true or false end
OB.Lockdown = Lockdown

-- ---- The one switch ----
-- On if any class helper was on (and, with no class helper saved yet, if the advisor was on). Also moves the first
-- saved class icon position to the shared icon when it has none.
function OB.Migrate(db, o)
    local seen, on, point = false, false, nil
    for _, token in ipairs({ "WARRIOR", "DRUID", "HUNTER", "PALADIN", "SHAMAN" }) do
        local t = db[OB.CLASSES[token].key]
        if type(t) == "table" then
            seen = true
            if t.enabled ~= false then on = true end
            if not point and type(t.hintPoint) == "table" then point = t.hintPoint end
        end
    end
    local sv = type(db.spellValues) == "table" and db.spellValues or nil
    if not seen then on = not (sv and sv.advisor == false) end
    o.enabled = on
    if point and sv and not sv.advisorPoint then sv.advisorPoint = { point[1], point[2], point[3], point[4] } end
    if point and not sv then db.spellValues = { advisorPoint = { point[1], point[2], point[3], point[4] } } end
    o.migrated = true
end

function OB.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.oneButton = db.oneButton or {}
    local o = db.oneButton
    if not o.migrated then OB.Migrate(db, o) end
    if o.enabled == nil then o.enabled = true end
    if o.buttonIcon == nil then o.buttonIcon = true end
    return o
end

function OB.On() return OB.DB().enabled ~= false end

-- ---- Rules ----
OB.rules = {}
-- rules: { state = { status, lines }, update(), rebuild(), pick() -> spell, ready, note,
--   buttonPicks() -> { single = { spell, ready }, aoe = {...} }, prompt() -> spell, note (its own key),
--   notes(spell, ready, note) -> text, idle() -> show without a target, options = { { label, tip, get, set } },
--   help = text, preview() -> text, aoe = true when it also writes the AoE macro }
function OB.Register(token, rules) OB.rules[token] = rules end

function OB.Token()
    if not UnitClass then return nil end
    local ok, _, token = pcall(UnitClass, "player")
    return ok and token or nil
end

-- The current class's own rules, or nil (then the generic rule runs).
function OB.ClassRules() return OB.rules[OB.Token() or ""] end
function OB.Rules() return OB.ClassRules() or OB.generic end

function OB.SetOn(on)
    OB.DB().enabled = on and true or false
    if on then OB.Rebuild() end
    OB.RefreshButtons()
end

function OB.Update()
    local r = OB.Rules()
    if r and r.update then return r.update() end
end

function OB.Rebuild()
    local r = OB.Rules()
    if r and r.rebuild then return r.rebuild() end
    return OB.Update()
end

function OB.Status()
    local r = OB.Rules()
    return r and r.state and r.state.status or ""
end

function OB.MacroName(kind) return kind == "aoe" and OB.MACRO_AOE or OB.MACRO_NAME end

-- Creates or rewrites one character macro. A macro of the old class helper is renamed in place (same slot, so
-- the bar keeps it). Returns ok, error.
function OB.SaveMacro(name, body)
    if not (GetMacroIndexByName and EditMacro and CreateMacro) then return false, "no macro API" end
    local index = GetMacroIndexByName(name) or 0
    local old = OB.CLASSES[OB.Token() or ""]
    local oldName = old and (name == OB.MACRO_AOE and old.aoe or name == OB.MACRO_NAME and old.single) or nil
    if index == 0 and oldName then index = GetMacroIndexByName(oldName) or 0 end
    local ok, err
    if index > 0 then
        ok, err = pcall(EditMacro, index, name, OB.MACRO_ICON, body)
    else
        ok, err = pcall(CreateMacro, name, OB.MACRO_ICON, body, true)
        if ok and (not err or err == 0) then ok, err = false, L["no free character macro slot"] end
    end
    return ok, err
end

function OB.PickUp(kind)
    if Lockdown() then return end
    OB.Update()
    if PickupMacro then PickupMacro(OB.MacroName(kind)) end
end

function OB.SpellIcon(name)
    if not name then return nil end
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, texture = pcall(C_Spell.GetSpellTexture, name)
        if ok and texture then return texture end
    end
    if GetSpellTexture then
        local ok, texture = pcall(GetSpellTexture, name)
        if ok then return texture end
    end
end

-- ---- Bar buttons ----
local BAR_BUTTONS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
    "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }

function OB.ButtonSlot(button)
    local slot = button.action
    if type(slot) ~= "number" and button.GetAttribute then slot = button:GetAttribute("action") end
    if type(slot) ~= "number" and button.GetPagedID then slot = button:GetPagedID() end
    return type(slot) == "number" and slot or nil
end

function OB.AllBarButtons()
    local list, seen = {}, {}
    local function add(button) if button and not seen[button] then seen[button] = true; list[#list + 1] = button end end
    for _, prefix in ipairs(BAR_BUTTONS) do
        for i = 1, 12 do add(_G[prefix .. i]) end
    end
    -- Newer clients keep every action button in this list.
    if ActionBarButtonEventsFrame and type(ActionBarButtonEventsFrame.frames) == "table" then
        for _, button in pairs(ActionBarButtonEventsFrame.frames) do add(button) end
    end
    return list
end

-- ---- The picture of the next press on the DTH Button (the game's macro icon shows the first match) ----
local overlays = {}
OB.overlays = overlays

-- Which of our macros a bar slot holds: "single", "aoe" or nil.
local function Which(slot, index, aoeIndex)
    local kind, id = GetActionInfo(slot)
    if kind ~= "macro" then return nil end
    local name = GetActionText and GetActionText(slot)
    if name == OB.MACRO_AOE or (aoeIndex > 0 and id == aoeIndex) then return "aoe" end
    if name == OB.MACRO_NAME or (index > 0 and id == index) then return "single" end
end

-- Finds the buttons with the macro and puts an overlay on each. New overlays only out of combat.
function OB.RefreshButtons()
    if not (GetActionInfo and CreateFrame) then return end
    local index = GetMacroIndexByName and GetMacroIndexByName(OB.MACRO_NAME) or 0
    local aoeIndex = GetMacroIndexByName and GetMacroIndexByName(OB.MACRO_AOE) or 0
    for _, overlay in pairs(overlays) do overlay.active = false end
    if index > 0 or aoeIndex > 0 then
        for _, button in ipairs(OB.AllBarButtons()) do
            local slot = OB.ButtonSlot(button)
            local which = slot and Which(slot, index, aoeIndex)
            if which then
                local overlay = overlays[button]
                if not overlay and not Lockdown() then
                    overlay = CreateFrame("Frame", nil, button)
                    overlay:SetAllPoints(button)
                    overlay:SetFrameLevel((button:GetFrameLevel() or 1) + 2)
                    overlay:EnableMouse(false)
                    overlay.icon = overlay:CreateTexture(nil, "OVERLAY")
                    overlay.icon:SetPoint("TOPLEFT", 2, -2)
                    overlay.icon:SetPoint("BOTTOMRIGHT", -2, 2)
                    overlays[button] = overlay
                end
                if overlay then overlay.active, overlay.kind = true, which end
            end
        end
    end
    for _, overlay in pairs(overlays) do if not overlay.active then overlay:Hide() end end
end

-- What each of our macros casts on its next press: { single = { spell, ready }, aoe = {...} }.
function OB.Picks()
    local r = OB.Rules()
    if not r then return {} end
    if r.buttonPicks then return r.buttonPicks() or {} end
    if r.pick then return { single = { r.pick() } } end
    return {}
end

function OB.ShowOnButtons(picks)
    local on = OB.On() and OB.DB().buttonIcon
    for _, overlay in pairs(overlays) do
        local pick = picks and picks[overlay.kind or "single"] or {}
        local texture = on and overlay.active and OB.SpellIcon(pick[1]) or nil
        overlay:SetShown(texture ~= nil)
        if texture then
            overlay.icon:SetTexture(texture)
            overlay.icon:SetDesaturated(not pick[2])
        end
    end
end

-- ---- The generic rule (every class without its own) ----
-- The macro casts the damage spell with the most damage per second on your bars (at full mana); melee classes
-- also start their attack. Rewritten between fights when your bars or spells change.
local G = { state = { status = L["Not built yet."] } }
OB.generic = G

function G.Choose(cands)
    local A = DufforthTweaksHelperSpellAdvisor
    if not (A and A.ChooseDamage) then return nil end
    local list = {}
    for _, c in ipairs(cands or {}) do
        local copy = {}
        for k, v in pairs(c) do copy[k] = v end
        copy.ready = nil -- out of combat the cooldown or range doesn't matter for the macro
        list[#list + 1] = copy
    end
    return (A.ChooseDamage(list, {}))
end

function G.BuildLines(pick)
    local lines = { "#showtooltip" }
    if pick.mana == false then lines[#lines + 1] = "/startattack [harm,nodead]" end
    lines[#lines + 1] = "/cast [harm,nodead] " .. pick.name
    return lines
end

function G.update()
    local st = G.state
    if not OB.On() then st.status = L["Off."]; return false end
    if Lockdown() then st.pending = true; return false end
    st.pending = false
    local A = DufforthTweaksHelperSpellAdvisor
    local pick = G.Choose(A and A.Candidates and A.Candidates() or {})
    if not pick then
        st.status = L["Put your damage spells on your action bars: the button casts the best one."]
        return false
    end
    local lines = G.BuildLines(pick)
    local body = table.concat(lines, "\n")
    st.lines, st.spell = lines, pick.name
    if body == st.body then return false end
    local ok, err = OB.SaveMacro(OB.MACRO_NAME, body)
    if not ok then st.status = L["|cffff5555Couldn't save the macro: "] .. tostring(err) .. "|r"; return false end
    st.body = body
    st.status = string.format(L["Macro %s: %d lines, %d characters%s."], OB.MACRO_NAME, #lines, #body, "")
    return true
end

function G.rebuild() G.state.body = nil; return G.update() end
function G.buttonPicks() return { single = { G.state.spell, true } } end
G.help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press it in fights. The |cffffd100DTH Button|r macro casts the damage spell with the most damage per second on your bars; the icon shows the most efficient spell for each moment, and after a fight the heal (or eat or drink)."]
function G.preview() return G.state.lines and (L["The macro:\n"] .. table.concat(G.state.lines, "\n")) or "" end

-- ---- Ticker and events ----
local function Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then OB.lastError = err end
end

if CreateFrame then
    local elapsed = 0
    local frame = CreateFrame("Frame")
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + (delta or 0)
        if elapsed < 0.1 then return end
        elapsed = 0
        if next(overlays) then Safe(function() OB.ShowOnButtons(OB.Picks()) end) end
    end)
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
        "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_MACROS" }) do
        pcall(frame.RegisterEvent, frame, e)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event ~= "PLAYER_REGEN_ENABLED" and Lockdown() then Safe(OB.RefreshButtons); return end
        -- Classes with their own rules rewrite their macro from their own events; the generic one does it here.
        if not OB.ClassRules() and event ~= "UPDATE_MACROS" then Safe(G.update) end
        Safe(OB.RefreshButtons)
    end)
end
