-- Two small icons beside the next-spell icon (SpellAdvisorUI.lua), the same for every class:
--   heal hint:     your class's own heal spell, shown when YOUR health is under a limit (Druid, Paladin, Shaman).
--   finisher hint: a finishing spell, shown when the TARGET's health is under a limit (Warrior Execute, Paladin Hammer
--                  of Wrath, and a plain reminder spell for the other classes).
-- Forever hides health numbers in a fight ("secret values"): our code cannot read or compare them. So the only health
-- number used is the game's own percent, run through a curve straight into the icon's transparency
-- (UnitHealthPercent(unit, true, curve) -> SetAlpha). Proven in the real game on 2026-12-11 (0-1 scale, step curve:
-- 1 under the limit, 0 above it). Plain facts (spell known, in combat, a living enemy target, spell usable) decide
-- whether the icon exists at all. It only shows a picture: no sound, no cast, the next-spell suggestion is untouched,
-- the icon takes no mouse input, and without the game functions the hint is simply absent.
-- Updates come only from the events of its own unit (UNIT_HEALTH, UNIT_MAXHEALTH, PLAYER_TARGET_CHANGED) and a few
-- plain ones (combat start and end, spells changed); no per-frame work, and no tables made while playing.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local HH = {}
DufforthTweaksHelperHealthHint = HH

HH.HEAL_DEFAULT, HH.FINISH_DEFAULT = 35, 20 -- percent; the heal one is the limit the class files already used
HH.LIMIT_MIN, HH.LIMIT_MAX = 5, 95
local SIZE, GAP = 26, 6

-- Spells per class, first one you know wins. `rule` spells carry their own health limit in the game's text.
local CLASSES = {
    DRUID = { heal = { "Regrowth", "Healing Touch", "Rejuvenation" }, finish = { "Ferocious Bite" } },
    PALADIN = { heal = { "Flash of Light", "Holy Light" }, finish = { "Hammer of Wrath" } },
    SHAMAN = { heal = { "Lesser Healing Wave", "Healing Wave" }, finish = { "Earth Shock" } },
    WARRIOR = { finish = { "Execute" } },
    HUNTER = { finish = { "Arcane Shot" } },
}
local RULE = { ["Execute"] = true, ["Hammer of Wrath"] = true }
HH.CLASSES = CLASSES

-- ---- Settings (the switch and the two limits live in the Settings tab) ----
local function Store()
    local S = DufforthTweaksHelperSettings
    return S and S.DB and S.DB() or {}
end

function HH.On()
    local S = DufforthTweaksHelperSettings
    return not (S and S.On) or S.On("healthHint")
end

local function Clamp(v, default)
    v = tonumber(v)
    if not v then return default end
    return math.max(HH.LIMIT_MIN, math.min(HH.LIMIT_MAX, math.floor(v + 0.5)))
end
function HH.HealLimit() return Clamp(Store().healHintLimit, HH.HEAL_DEFAULT) end
function HH.FinishLimit() return Clamp(Store().finishHintLimit, HH.FINISH_DEFAULT) end

-- The game's own limit for a spell, read from its text ("... enemies below 20% health"); nil when unreadable.
local ruleCache = {}
function HH.RuleLimit(name)
    if not RULE[name] then return nil end
    if ruleCache[name] ~= nil then return ruleCache[name] or nil end
    local text
    local info = C_Spell and C_Spell.GetSpellInfo and select(2, pcall(C_Spell.GetSpellInfo, name))
    local id = type(info) == "table" and info.spellID or nil
    if id and C_Spell.GetSpellDescription then text = select(2, pcall(C_Spell.GetSpellDescription, id)) end
    if type(text) ~= "string" and id and GetSpellDescription then text = select(2, pcall(GetSpellDescription, id)) end
    local found
    if type(text) == "string" then
        found = tonumber(text:match("below (%d+)%%") or text:match("under (%d+)%%") or text:match("less than (%d+)%%"))
    end
    ruleCache[name] = found and Clamp(found, nil) or false
    return ruleCache[name] or nil
end

-- ---- The curve: 1 under the limit, 0 from the limit up, on the game's 0-1 percent scale. One per limit. ----
local curves = {}
function HH.Supported()
    return type(UnitHealthPercent) == "function" and type(C_CurveUtil) == "table"
        and type(C_CurveUtil.CreateCurve) == "function"
end

function HH.Curve(limit)
    local curve = curves[limit]
    if curve then return curve end
    if not HH.Supported() then return nil end
    local ok, made = pcall(C_CurveUtil.CreateCurve)
    if not ok or not made then return nil end
    local types = Enum and Enum.LuaCurveType
    if types and types.Step then pcall(made.SetType, made, types.Step) end
    pcall(made.AddPoint, made, 0, 1)
    pcall(made.AddPoint, made, limit / 100, 0)
    curves[limit] = made
    return made
end

-- ---- Plain facts ----
local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Usable(name)
    local f = IsUsableSpell or (C_Spell and C_Spell.IsSpellUsable)
    if not f then return true end
    local ok, usable, noMana = pcall(f, name)
    if not ok then return true end
    usable, noMana = Plain(usable), Plain(noMana)
    return not (usable == false or noMana == true)
end

local function GateHeal(h)
    return Plain(UnitAffectingCombat and UnitAffectingCombat("player")) == true and Usable(h.spell)
end

local function GateFinish(h)
    if not (UnitExists and Plain(UnitExists("target")) == true) then return false end
    if not (UnitCanAttack and Plain(UnitCanAttack("player", "target")) == true) then return false end
    if UnitIsDead and Plain(UnitIsDead("target")) ~= false then return false end
    return Usable(h.spell)
end

-- ---- The icons ----
local hints = {}
HH.hints = hints

local function Anchor(h)
    if h.anchored then return end
    local A = DufforthTweaksHelperSpellAdvisor
    local base = A and A.frame
    if not base then return end
    h.frame:ClearAllPoints()
    if h.side == "left" then h.frame:SetPoint("RIGHT", base, "LEFT", -GAP, 0)
    else h.frame:SetPoint("LEFT", base, "RIGHT", GAP, 0) end
    h.anchored = true
end

local function Hide(h)
    if h.shown then h.frame:Hide(); h.shown = false end
end

local function Refresh(h)
    if not (h.spell and h.tex and h.limit and HH.On()) or not HH.Supported() or not h.gate(h) then return Hide(h) end
    local curve = HH.Curve(h.limit)
    if not curve then return Hide(h) end
    Anchor(h)
    if not h.shown then h.frame:Show(); h.shown = true end
    -- The percent is a secret: it goes into the icon's transparency and nowhere else.
    local ok, pct = pcall(UnitHealthPercent, h.unit, true, curve)
    if ok then pcall(h.icon.SetAlpha, h.icon, pct) else pcall(h.icon.SetAlpha, h.icon, 0) end -- no and/or on a secret
end

local function Make(kind, unit, side, gate)
    local h = { kind = kind, unit = unit, side = side, gate = gate }
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(SIZE, SIZE)
    f:EnableMouse(false)
    f:Hide()
    h.frame = f
    h.icon = CreateFrame("Frame", nil, f)
    h.icon:SetAllPoints()
    h.icon:EnableMouse(false)
    h.tex = nil
    h.pic = h.icon:CreateTexture(nil, "ARTWORK")
    h.pic:SetAllPoints()
    h.icon:SetAlpha(0)
    local ev = CreateFrame("Frame")
    h.events = ev
    local filtered = ev.RegisterUnitEvent
    for _, e in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH" }) do
        if filtered then pcall(ev.RegisterUnitEvent, ev, e, unit) else pcall(ev.RegisterEvent, ev, e) end
    end
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD",
        kind == "finish" and "PLAYER_TARGET_CHANGED" or nil }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, a)
        if event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then HH.Rescan() end
        if (event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH") and a ~= nil and a ~= unit then return end
        Refresh(h)
    end)
    hints[kind] = h
    return h
end

local function Known()
    local W = DufforthTweaksHelperWarrior
    local ok, known = pcall(W and W.KnownSpells or function() return {} end)
    return ok and type(known) == "table" and known or {}
end

local function Token()
    local OB = DufforthTweaksHelperOneButton
    return OB and OB.Token and OB.Token() or (UnitClass and select(2, UnitClass("player")))
end

-- Which spell each hint shows, from what you know. Runs at login and when your spells change.
function HH.Rescan()
    ruleCache = {} -- a new rank may word its limit differently
    local cls = CLASSES[Token() or ""]
    local known = Known()
    local OB = DufforthTweaksHelperOneButton
    for kind, h in pairs(hints) do
        h.spell, h.tex = nil, nil
        for _, name in ipairs(cls and cls[kind] or {}) do
            if known[name] then h.spell = name; break end
        end
        local tex = h.spell and OB and OB.SpellIcon(h.spell)
        if tex then h.tex = tex; h.pic:SetTexture(tex) else h.spell = nil end
        h.limit = nil
    end
    HH.Limits()
end

-- Re-reads the limits (after a change in Settings or a rescan) and redraws.
function HH.Limits()
    local heal, finish = hints.heal, hints.finish
    if heal then heal.limit = HH.HealLimit() end
    if finish then finish.limit = finish.spell and HH.RuleLimit(finish.spell) or HH.FinishLimit() end
    HH.Refresh()
end

function HH.Refresh()
    for _, h in pairs(hints) do Refresh(h) end
end

function HH.Build()
    if hints.heal or not CreateFrame then return end
    Make("heal", "player", "left", GateHeal)
    Make("finish", "target", "right", GateFinish)
    HH.Rescan()
end

local boot = CreateFrame and CreateFrame("Frame")
if boot then
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function() pcall(HH.Build) end)
end

HH.TIPS = {
    switch = L["Two small icons beside the next-spell icon: your class's heal when your health is low, and a finishing spell when the enemy is nearly dead. They only show a picture: no sound, nothing is cast, and the next-spell suggestion does not change. The game hides exact health in a fight, so the icon fades by the game's own percent."],
    heal = L["Shows your heal spell when your health is under this percent (in a fight, Druid, Paladin and Shaman)."],
    finish = L["Shows the finishing spell when the enemy's health is under this percent. Execute and Hammer of Wrath use the limit the game gives them; this one is for the other classes."],
}
