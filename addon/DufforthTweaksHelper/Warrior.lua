-- The warrior's rules for the One-button helper (OneButton.lua: one switch, the shared DTH Button macro and the one
-- next-spell icon for every class).
--
-- The game lets nothing change what a button casts during combat, so this works in two parts:
--  * Between fights it rewrites the "DTH Button" macro: only spells you know, stance numbers
--    that match your stance bar, Battle Shout only when the buff is missing or about to end, and
--    a second part on a hidden button when it doesn't fit in 255 characters.
--  * During fights an icon shows what the button will cast next, plus how many enemies are on
--    you and whether Battle Shout is gone. You still press the button; the addon never casts.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
DufforthTweaksHelperWarrior = DufforthTweaksHelperWarrior or {}
local W = DufforthTweaksHelperWarrior
local S = {}
DufforthTweaksHelperWarrior._ = S -- private pieces shared by this module's files

local OB = DufforthTweaksHelperOneButton
S.MACRO_NAME = OB.MACRO_NAME
-- Two buttons that never mix (user, 2026-11-21: "1 for aoe and another for single target damage do
-- not mix rotations"): DTH Button hits one enemy, DTH Button AoE hits every enemy around you.
S.MACRO_AOE = OB.MACRO_AOE
S.MACRO_LIMIT = OB.MACRO_LIMIT
S.SHOUT = "Battle Shout"
S.SHOUT_KEEP_SECONDS = 45 -- leave Battle Shout out of the macro while it has this long left
S.VICTORIOUS = L["Victorious"] -- the buff a kill that gives XP or honor puts on you (Victory Rush)
W.MACRO_NAME, W.MACRO_AOE, W.MACRO_LIMIT = S.MACRO_NAME, S.MACRO_AOE, S.MACRO_LIMIT
W.KINDS = { { kind = "single", name = S.MACRO_NAME }, { kind = "aoe", name = S.MACRO_AOE } }
function W.MacroNameFor(kind) return kind == "aoe" and S.MACRO_AOE or S.MACRO_NAME end

-- Stances by spell id; their number on the stance bar depends on which ones you know.
local STANCES = { { id = 2457, name = "Battle Stance" }, { id = 71, name = "Defensive Stance" }, { id = 2458, name = "Berserker Stance" } }
S.BATTLE, S.DEFENSIVE, S.BERSERKER = 1, 2, 3

-- How the macro is built. Rules proven by the press-by-press log (fights 34-37, 11 Nov 2026, and
-- every earlier fight fits them):
--  * on each press the game tries only ONE spell that uses the global cooldown: the first line
--    whose conditions match. If that spell is rejected (Victory Rush without a kill, Revenge without
--    a block, Overpower without a dodge), the other global-cooldown lines are not even tried;
--  * spells off the global cooldown (Shield Block, Heroic Strike, Cleave, Charge) are tried on every
--    press, wherever they are;
--  * "/castsequence ... X,nil" casts X once and then is skipped (Battle Shout);
--  * a macro can't run an addon's button with /click.
-- So each stance gets exactly one global-cooldown line, and when a stance has several such spells
-- they go in one /castsequence that steps to the next spell each time one is cast: Defensive
-- Stance "Revenge, Sunder Armor, Heroic Strike" (Revenge waits for a block; Shield Block makes
-- blocks). Battle Stance: Execute once learned, else Overpower. Execute is refused until the
-- target is under 20%, and while refused it takes the stance's one try, but that try was wasted
-- anyway: in 22 real Battle Stance fights Overpower was refused 129 times and cast once (user:
-- "Execute is not in the rotation", 2026-11-12). With Mortal Strike or Bloodthirst, Execute stays an
-- own-key prompt on the icon, because there it would block the big attack. Rend and Battle Shout go
-- first, once each. Victory Rush can't share the button outside the after-kill line, so the icon
-- tells you when to press it on its own key, like Shield Bash.
S.LINES = {
    { { spell = "Charge" }, { spell = "Intercept" }, { spell = "Battle Shout" }, { spell = "Rend" },
      { spell = "Revenge" }, { spell = "Sunder Armor" }, { spell = "Shield Slam" }, { spell = "Shield Block" },
      { spell = "Overpower" }, { spell = "Execute" }, { spell = "Bloodrage" }, { spell = "Mortal Strike" }, { spell = "Bloodthirst" }, { spell = "Whirlwind" },
      { spell = "Heroic Strike" }, { spell = "Cleave" }, { spell = "Thunder Clap" }, { spell = "Demoralizing Shout" },
      { spell = "Sweeping Strikes" } },
}
W.LINES = S.LINES

-- The best single-target global-cooldown attack for Battle or Berserker Stance, if any. Whirlwind
-- hits everything around you, so it only goes in the AoE button.
function S.BigAttack(known, stance)
    local order = stance == S.BERSERKER and { "Bloodthirst", "Mortal Strike" } or { "Mortal Strike", "Bloodthirst" }
    for _, name in ipairs(order) do if known[name] then return name end end
end

function S.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.warrior = db.warrior or {}
    local o = db.warrior
    if o.charge == nil then o.charge = true end
    if o.log == nil then o.log = true end
    o.debug = o.debug or {}
    o.debug.events = o.debug.events or {}
    o.debug.errors = o.debug.errors or {}
    o.fights = o.fights or {}
    o.cooldowns = o.cooldowns or {} -- spell -> cooldown seconds, learned out of combat
    o.gear = o.gear or {} -- distinct gear and stat sets; fights point at one (fight.gear)
    o.macros = o.macros or {}
    return o
end
W.Options = S.DB

function W.IsWarrior()
    local _, class = UnitClass("player")
    return class == "WARRIOR"
end

function S.Lockdown() return InCombatLockdown and InCombatLockdown() end

-- Newer clients hide some combat values from addons ("secret values"); comparing or doing math
-- on one is an error. Plain() turns those into nil.
function S.Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
W.Plain = S.Plain

-- Errors are kept in DufforthTweaksHelperDB.warrior.debug.errors ("where: message" -> count),
-- because the game hides addon errors by default.
local MAX_ERRORS = 30
function W.RecordError(where, message)
    local errors = S.DB().debug.errors
    local key = where .. ": " .. tostring(message)
    if errors[key] then errors[key] = errors[key] + 1; return end
    local count = 0
    for _ in pairs(errors) do count = count + 1 end
    if count < MAX_ERRORS then errors[key] = 1 end
end

-- Runs fn(...) and records any error instead of stopping.
function W.Guard(where, fn)
    return function(...)
        local args, n = { ... }, select("#", ...)
        local ok, err = pcall(function() return fn(unpack(args, 1, n)) end)
        if not ok then W.RecordError(where, err) end
    end
end

function S.CountEvent(event)
    local events = S.DB().debug.events
    events[event] = (events[event] or 0) + 1
end
W.CountEvent = S.CountEvent

-- Spell functions, from C_Spell / C_SpellBook on newer clients or the old globals.
function S.SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if C_Spell and C_Spell.GetSpellInfo then local info = C_Spell.GetSpellInfo(id); return info and info.name end
    return GetSpellInfo and (GetSpellInfo(id))
end
function S.SpellUsable(name)
    if C_Spell and C_Spell.IsSpellUsable then return C_Spell.IsSpellUsable(name) end
    if IsUsableSpell then return IsUsableSpell(name) end
    return false
end
function S.SpellCooldown(name)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(name)
        if info then return info.startTime, info.duration end
        return 0, 0
    end
    if GetSpellCooldown then return GetSpellCooldown(name) end
    return 0, 0
end
function S.SpellIcon(name)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(name) end
    return GetSpellTexture and GetSpellTexture(name)
end
-- false when the target is out of range; true or nil (can't tell) otherwise.
function S.SpellInRange(name)
    local result
    if C_Spell and C_Spell.IsSpellInRange then result = C_Spell.IsSpellInRange(name, "target")
    elseif IsSpellInRange then result = IsSpellInRange(name, "target") end
    if result == false or result == 0 then return false end
    return true
end
W.SpellName = S.SpellName

-- Registers each event that this client knows; unknown names would stop the whole file.
W.missingEvents = {}
function S.Listen(frame, names)
    for _, name in ipairs(names) do
        local ok, err = pcall(frame.RegisterEvent, frame, name)
        if not ok then W.missingEvents[#W.missingEvents + 1] = name .. " (" .. tostring(err) .. ")" end
    end
end

-- ---- Reading the game ----

-- Names of every spell in your spellbook: { ["Heroic Strike"] = true, ... }.
function W.KnownSpells()
    local known = {}
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemName then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
            local offset, count = info and info.itemIndexOffset or 0, info and info.numSpellBookItems or 0
            for slot = offset + 1, offset + count do
                local name = C_SpellBook.GetSpellBookItemName(slot, bank)
                if name then known[name] = true end
            end
        end
        if next(known) then return known end
    end
    local tabs = GetNumSpellTabs and GetNumSpellTabs() or 0
    for tab = 1, tabs do
        local _, _, offset, count = GetSpellTabInfo(tab)
        for slot = (offset or 0) + 1, (offset or 0) + (count or 0) do
            local name
            if GetSpellBookItemName then name = GetSpellBookItemName(slot, BOOKTYPE_SPELL or "spell")
            elseif GetSpellName then name = GetSpellName(slot, BOOKTYPE_SPELL or "spell") end
            if name then known[name] = true end
        end
    end
    return known
end

-- Stance -> its number on the stance bar ({ [1] = 1, [2] = 2 }), for the stances you know.
function W.StanceNumbers(known)
    local numbers = {}
    local count = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
    for i = 1, count do
        local _, _, _, spellID = GetShapeshiftFormInfo(i)
        for stance, info in ipairs(STANCES) do
            if spellID == info.id then numbers[stance] = i end
        end
    end
    if not next(numbers) then -- can't read the bar: stances come in the order you learn them
        local n = 0
        for stance, info in ipairs(STANCES) do
            if known[info.name] then n = n + 1; numbers[stance] = n end
        end
    end
    return numbers
end

-- The stance you're in now (BATTLE, DEFENSIVE, BERSERKER) or nil.
function W.CurrentStance(numbers)
    local form = GetShapeshiftForm and GetShapeshiftForm() or 0
    for stance, number in pairs(numbers) do
        if number == form then return stance end
    end
end

-- Seconds left on one of your buffs, math.huge if it never ends, nil if you don't have it.
W.auraCache = {}
function W.BuffLeft(name)
    if UnitAffectingCombat and UnitAffectingCombat("player") then
        local expires = W.auraCache[name]
        if not expires then return nil end
        if expires == math.huge then return math.huge end
        local left = expires - GetTime()
        return left > 0 and left or nil
    end
    local left = W.ReadBuff(name)
    W.auraCache[name] = left and (left == math.huge and math.huge or GetTime() + left) or nil
    return left
end

-- One buff read; every call and value is guarded (the game blocks or hides aura data in some situations).
-- Returns the aura's name (nil when hidden), its end time (nil = never ends, false = hidden) and true; or false
-- when the list has ended or cannot be read.
local function EndTime(value)
    if S.Plain(value) == nil and value ~= nil then return false end
    return value
end

local function AuraAt(i)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not aura then return false end
        return S.Plain(aura.name), EndTime(aura.expirationTime), true
    elseif UnitBuff then
        local ok, buffName, _, _, _, _, expiration = pcall(UnitBuff, "player", i)
        if not ok or not buffName then return false end
        return S.Plain(buffName), EndTime(expiration), true
    end
    return false
end

function W.ReadBuff(name)
    for i = 1, 40 do
        local auraName, expires, found = AuraAt(i)
        if not found then return nil end
        if auraName == name then
            if expires == false then return nil end -- the end time is hidden: unknown, never a made-up number
            if not expires or expires == 0 then return math.huge end
            return math.max(0, expires - GetTime())
        end
    end
end
