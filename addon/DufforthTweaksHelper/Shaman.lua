-- The shaman's rules for the One-button helper (OneButton.lua: one switch, the shared DTH Button macro and the one
-- next-spell icon for every class), built like the Paladin and Druid ones on the same proven macro rules:
--  * on each press the game tries only the FIRST matching spell that uses the global cooldown;
--  * "/castsequence ... X,nil" casts X once and then is skipped; reset=combat starts it over;
--  * a castsequence step moves only when its spell is cast (a refused one stays).
-- Two buttons, chosen per character (P.Melee: your weapon and Earth Shock against Lightning Bolt):
--  * melee: Lightning Bolt opens, then your swings and Earth Shock whenever it is ready;
--  * caster: Flame Shock once a fight, then Lightning Bolt on every press; Shift is Earth Shock (the interrupt).
-- In both Ctrl heals you and Alt puts Lightning Shield back up; totems and Ancestral Spirit stay on their
-- own keys. Out of combat the first press puts up Lightning Shield.
-- The addon never casts. The fight log (DufforthTweaksHelperDB.shaman.fights) is the Paladin one:
-- every cast, each error, mana, how long the shield and the Flame Shock were up (not yet checked in game).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
DufforthTweaksHelperShaman = DufforthTweaksHelperShaman or {}
local P = DufforthTweaksHelperShaman
local W = DufforthTweaksHelperWarrior
local OB = DufforthTweaksHelperOneButton

local MACRO_NAME = OB.MACRO_NAME -- the shared One-button macro (OneButton.lua)
local MACRO_LIMIT = OB.MACRO_LIMIT
P.MACRO_NAME, P.MACRO_LIMIT = MACRO_NAME, MACRO_LIMIT

local HEALS = { "Lesser Healing Wave", "Healing Wave" }
local SHIELDS = { "Lightning Shield" }
local HEAL_BELOW = 35 -- percent of your health
local SHOCK_CD = 6 -- seconds; the shortest gap between two Earth Shocks in the fight log is 5.9
local SWITCH = 1.15 -- the other button must be 15% better before the macro changes (no flipping)
P.OFF_GCD = {} -- nothing in the button is off the global cooldown
local ON_SWING = {}

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.shaman = db.shaman or {}
    local o = db.shaman
    if o.log == nil then o.log = true end
    if o.shock == nil then o.shock = true end -- Flame Shock once a fight
    o.debug = o.debug or {}
    o.debug.errors = o.debug.errors or {}
    o.fights = o.fights or {}
    o.macros = o.macros or {}
    return o
end
P.Options = DB

function P.IsShaman()
    local _, class = UnitClass("player")
    return class == "SHAMAN"
end

local function Lockdown() return InCombatLockdown and InCombatLockdown() end
local Plain = W.Plain
local SpellName = W.SpellName

function P.RecordError(where, message)
    local errors = DB().debug.errors
    local key = where .. ": " .. tostring(message)
    if errors[key] then errors[key] = errors[key] + 1; return end
    local count = 0
    for _ in pairs(errors) do count = count + 1 end
    if count < 30 then errors[key] = 1 end
end

function P.Guard(where, fn)
    return function(...)
        local args, n = { ... }, select("#", ...)
        local ok, err = pcall(function() return fn(unpack(args, 1, n)) end)
        if not ok then P.RecordError(where, err) end
    end
end

local function SpellUsable(name)
    if C_Spell and C_Spell.IsSpellUsable then return C_Spell.IsSpellUsable(name) end
    if IsUsableSpell then return IsUsableSpell(name) end
    return false
end
local function SpellInRange(name)
    local result
    if C_Spell and C_Spell.IsSpellInRange then result = C_Spell.IsSpellInRange(name, "target")
    elseif IsSpellInRange then result = IsSpellInRange(name, "target") end
    return not (result == false or result == 0)
end

local function Listen(frame, names)
    for _, name in ipairs(names) do pcall(frame.RegisterEvent, frame, name) end
end

-- ---- Building the macro (pure: no game calls) ----

local function FirstKnown(known, names, skip)
    for _, name in ipairs(names) do if known[name] and not (skip and skip[name]) then return name end end
end

-- options: melee (the melee button), shock (caster: Flame Shock once a fight), skip = { [spell] = true } (left out to fit), compact
-- (no space after "]").
function P.BuildLines(known, options)
    options = options or {}
    local skip = options.skip or {}
    local melee = options.melee and known["Earth Shock"]
    local out = { "/targetenemy [noharm][dead]" } -- the first press picks the nearest enemy
    if melee then out[2] = "/startattack" end
    local shield = FirstKnown(known, SHIELDS, skip)

    -- Modifier keys, one line: Shift interrupts (caster only), Ctrl heals you, Alt puts the shield back up by hand.
    local keys = {}
    if known["Earth Shock"] and not melee and not skip["Earth Shock"] then keys[#keys + 1] = "[mod:shift] Earth Shock" end
    local heal = FirstKnown(known, HEALS, skip)
    if heal then keys[#keys + 1] = "[mod:ctrl,target=player] " .. heal end
    if shield and not skip["Shield key"] then keys[#keys + 1] = "[mod:alt] " .. shield end
    if #keys > 0 then out[#out + 1] = "/cast " .. table.concat(keys, ";") end

    -- Out of combat only: the shield on yourself, again after 5 minutes without a press.
    if shield then
        out[#out + 1] = "/castsequence [nocombat,target=player] reset=300 " .. shield .. ",nil"
    end

    if melee then
        -- The fight: one bolt to open, then swings and Earth Shock. A bolt in melee stops your swings while it casts.
        if known["Lightning Bolt"] then out[#out + 1] = "/castsequence reset=combat Lightning Bolt,nil" end
        out[#out + 1] = "/cast Earth Shock"
    else
        -- The fight: Flame Shock once, then Lightning Bolt on every press.
        if known["Flame Shock"] and options.shock and not skip["Flame Shock"] then
            out[#out + 1] = "/castsequence reset=combat Flame Shock,nil"
        end
        if known["Lightning Bolt"] then out[#out + 1] = "/cast Lightning Bolt" end
    end
    if #out == 1 then out[2] = "/cast Lightning Bolt" end

    if options.compact then
        for i, line in ipairs(out) do out[i] = (string.gsub(line, "%] ", "]")) end
    end
    return out
end

-- Least important parts go first when the macro is too long.
P.DROP_FIRST = { "Flame Shock", "Lightning Shield", "Lesser Healing Wave", "Healing Wave", "Earth Shock", "Shield key" }

-- Lines that fit in 255 characters, and the names left out.
function P.Fit(known, options)
    options = options or {}
    local skip, dropped = {}, {}
    local function try(compact)
        local lines = P.BuildLines(known, { melee = options.melee, shock = options.shock, skip = skip, compact = compact })
        return lines, #table.concat(lines, "\n")
    end
    local lines, size = try(false)
    if size <= MACRO_LIMIT then return lines, dropped end
    lines, size = try(true)
    if size <= MACRO_LIMIT then return lines, dropped end
    for _, name in ipairs(P.DROP_FIRST) do
        if size <= MACRO_LIMIT then break end
        if known[name] or name == "Shield key" then
            skip[name] = true
            dropped[#dropped + 1] = name
            lines, size = try(true)
        end
    end
    while size > MACRO_LIMIT and #lines > 1 do table.remove(lines, #lines - 1); size = #table.concat(lines, "\n") end
    return lines, dropped
end

-- ---- Melee or caster ----

local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    a, b = Plain(a), Plain(b)
    return type(a) == "number" and a or nil, type(b) == "number" and b or nil
end

-- A spell's average damage and cast time, from its own text (SpellCalcLive.lua).
function P.SpellNumbers(name)
    local C = DufforthTweaksHelperSpellCalc
    local info = C and C.Value and C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name)
    local id = type(info) == "table" and info.spellID or (GetSpellInfo and select(7, GetSpellInfo(name)))
    local v = id and C and C.Value and C.Value(id)
    if v then return v.avg, v.castTime end
end

-- Damage per second of each button in melee range: swings + Earth Shock, and Lightning Bolt. nil = can't be read.
function P.Compare()
    local low, high = Read(UnitDamage, "player")
    local speed = Read(UnitAttackSpeed, "player")
    local okB, bolt, cast = pcall(P.SpellNumbers, "Lightning Bolt")
    local okS, shock = pcall(P.SpellNumbers, "Earth Shock")
    bolt, shock = okB and bolt, okS and shock
    if not (low and high and speed and speed > 0 and bolt and bolt > 0) then return nil end
    return (low + high) / 2 / speed + (shock or 0) / SHOCK_CD, bolt / math.max(cast or 0, 1.5)
end

-- True for the melee button. The choice is saved per character (by GUID: two shamans can share a name key) and
-- changes only when the other one is clearly better. The fight log is not used to choose: the caster button
-- itself keeps the melee share low, so it would never change back.
function P.Melee(known)
    local options = DB()
    if not known["Earth Shock"] then return false end
    if options.force then return options.force == "melee" end
    options.style = options.style or {}
    local who = UnitGUID and Plain(UnitGUID("player")) or "?"
    local saved = options.style[who]
    local melee, caster = P.Compare()
    P.state.meleeDps, P.state.casterDps = melee, caster
    if not melee then return saved ~= "caster" end
    local need = saved == "melee" and 1 / SWITCH or saved == "caster" and SWITCH or 1
    local pick = melee >= caster * need
    options.style[who] = pick and "melee" or "caster"
    return pick
end

-- ---- Writing the macro ----

P.state = { status = L["Not built yet."] }

function P.Update()
    local state = P.state
    if not P.IsShaman() then state.status = L["Only for shamans."]; return false end
    local options = DB()
    if not OB.On() then state.status = L["Off."]; return false end
    if Lockdown() then state.pending = true; return false end
    state.pending = false
    local known = W.KnownSpells()
    local melee = P.Melee(known)
    local lines, dropped = P.Fit(known, { melee = melee, shock = options.shock })
    state.melee = melee
    local body = table.concat(lines, "\n")
    state.known, state.lines, state.dropped = known, lines, dropped
    if body == state.body then return false end -- unchanged: don't reset the sequences
    local ok, err = OB.SaveMacro(MACRO_NAME, body)
    if not ok then
        state.status = L["|cffff5555Couldn't save the macro: "] .. tostring(err) .. "|r"
        return false
    end
    state.body = body
    state.status = string.format(L["Macro %s: %d lines, %d characters%s."], MACRO_NAME, #lines, #body,
        #dropped > 0 and (L[", left out to fit: "] .. table.concat(dropped, ", ")) or "")
    return true
end

function P.SafeUpdate()
    local ok, result = pcall(P.Update)
    if not ok then
        P.state.status = L["|cffff5555Error: "] .. tostring(result) .. "|r"
        P.RecordError("update", result)
    end
    DB().debug.status = P.state.status
    return ok and result
end

function P.PickUp() OB.PickUp() end

-- ---- Reading auras: the shield on you, the Flame Shock on your target ----

local function AuraNames(unit, filter)
    local names = {}
    for i = 1, 40 do
        local name
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            name = ok and data and data.name
        elseif UnitAura then
            local ok, n = pcall(UnitAura, unit, i, filter)
            name = ok and n
        end
        name = Plain(name)
        if type(name) ~= "string" then break end
        names[#names + 1] = name
    end
    return names
end

function P.ShieldUp()
    for _, name in ipairs(AuraNames("player", "HELPFUL")) do
        if string.find(name, "^Lightning Shield") or string.find(name, "^Water Shield") then return true end
    end
    return false
end

function P.FlameShockUp()
    if not (UnitExists and UnitExists("target")) then return false end
    for _, name in ipairs(AuraNames("target", "HARMFUL")) do
        if string.find(name, "^Flame Shock") then return true end
    end
    return false
end

local function ManaPercent()
    local now, most = Plain(UnitPower and UnitPower("player", 0)), Plain(UnitPowerMax and UnitPowerMax("player", 0))
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then return nil end
    return now * 100 / most
end

local function HealthPercent()
    local now, most = Plain(UnitHealth("player")), Plain(UnitHealthMax("player"))
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then return nil end
    return now * 100 / most
end

-- ---- What the button does next (the icon) ----

-- Earth Shock went off: the game hides cooldowns in combat, so its 6 seconds are counted from here.
function P.NoteCast(name)
    if name == "Earth Shock" then P.shockAt = GetTime() end
end

local function SpellReady(name)
    local usable, noMana = SpellUsable(name)
    usable, noMana = Plain(usable), Plain(noMana)
    if usable == false or noMana then return false end
    if name == "Earth Shock" and P.shockAt and GetTime() - P.shockAt < SHOCK_CD then return false end
    if UnitExists("target") and not SpellInRange(name) then return false end
    return true
end
P.SpellReady = SpellReady

local WHY_NOT_READY = {
    ["Flame Shock"] = L["needs mana"], ["Lightning Bolt"] = L["needs mana"], ["Lightning Shield"] = L["needs mana"],
}

function P.MacroLines()
    local body
    if GetMacroInfo and GetMacroIndexByName and (GetMacroIndexByName(MACRO_NAME) or 0) > 0 then
        local ok, _, _, text = pcall(GetMacroInfo, MACRO_NAME)
        if ok and type(text) == "string" then body = text end
    end
    if not body and P.state.lines then body = table.concat(P.state.lines, "\n") end
    return W.ParseMacro(body)
end

function P.Facts()
    local known = P.state.known or W.KnownSpells()
    return { known = known, form = "none", stance = 0,
        inCombat = UnitAffectingCombat("player") and true or false, inGroup = (IsInGroup and IsInGroup()) or false }
end

-- The button's next spell: spell, ready, note.
function P.Pick(facts, ready, now)
    ready = ready or SpellReady
    local lines = P.MacroLines()
    if #lines == 0 then return nil end
    return W.ButtonPick(lines, facts, ready, now or GetTime(), P.OFF_GCD, WHY_NOT_READY)
end

-- Whether the macro as built uses a modifier key ("shift", "alt").
local function HasKey(key)
    for _, line in ipairs(P.state.lines or {}) do
        if string.find(line, "[mod:" .. key, 1, true) then return true end
    end
    return false
end

-- A spell for a modifier: a heal when you're low (Ctrl), the interrupt when the target casts (Shift, caster
-- button only: the melee one casts Earth Shock by itself), the shield when it fell off in a fight (Alt).
function P.OwnKeyPrompt(facts, ready, casting, health, shieldUp)
    local known = facts.known
    if health and health < HEAL_BELOW then
        for _, name in ipairs(HEALS) do
            if known[name] and ready(name) then return name, L["|cffff3030Low health: hold Ctrl and press|r"] end
        end
    end
    if casting and HasKey("shift") and known["Earth Shock"] and ready("Earth Shock") then
        return "Earth Shock", L["|cffff3030Enemy casting: hold Shift and press|r"]
    end
    if facts.inCombat and shieldUp == false and HasKey("alt") then
        local shield = FirstKnown(known, SHIELDS)
        if shield and ready(shield) then return shield, L["|cffff3030Shield is down: hold Alt and press|r"] end
    end
end

function P.FollowTry(kind, name)
    local lines = P.MacroLines()
    if #lines == 0 then return end
    local facts, now = P.Facts(), GetTime()
    if kind == "C" or kind == "S" then W.SequenceCast(lines, facts, name, kind, now, ON_SWING) end
    W.SequencePressed(lines, facts, now)
end

-- ---- The shaman's rules for the one icon and the picture on the button (OneButton.lua draws them) ----

P.RefreshButtons = function() OB.RefreshButtons() end

function P.IconPick()
    local spell, ready, note = P.Pick(P.Facts())
    P.currentPick = spell
    return spell, ready, note
end

function P.IconPrompt()
    local facts = P.Facts()
    return P.OwnKeyPrompt(facts, SpellReady, W.TargetCasting(), HealthPercent(), facts.inCombat and P.ShieldUp() or nil)
end

function P.IconNotes(_, _, note)
    local notes = {}
    if note then notes[#notes + 1] = note end
    local mana = ManaPercent()
    if mana and mana < 20 then notes[#notes + 1] = L["|cff5599ffLow mana|r"] end
    local enemies = W.EnemyCount()
    if enemies >= 2 then notes[#notes + 1] = enemies .. L[" enemies"] end
    return table.concat(notes, "\n")
end

-- ---- Fight log (DufforthTweaksHelperDB.shaman.fights, written on /reload or logout) ----

local FIGHTS_KEPT, MAX_TRIES = 300, 400
P.FIGHTS_KEPT = FIGHTS_KEPT
local fight
P.preTries = {}

local function MacroId(body)
    local macros = DB().macros
    for i, text in ipairs(macros) do if text == body then return i end end
    macros[#macros + 1] = body
    return #macros
end

function P.FightStart()
    if not DB().log or not P.IsShaman() then return end
    local body = P.state.body
    local facts = P.Facts()
    fight = {
        at = time and time() or 0, start = GetTime(),
        character = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?",
        zone = GetRealZoneText and GetRealZoneText() or "?", level = UnitLevel("player") or 0,
        group = facts.inGroup, macro = body and MacroId(body) or 0,
        shock = DB().shock and true or false, style = P.state.melee and "melee" or "caster",
        casts = {}, errors = {}, tries = {}, tried = {}, result = "won", manual = {},
        seconds_seen = 0, shield_seconds = 0, flame_seconds = 0, enemies = 0,
        mana_start = ManaPercent() or -1,
    }
    local ok, talents = pcall(W.TalentText)
    fight.talents = ok and talents or "?"
    for _, try in ipairs(P.preTries) do
        if fight.start - try.at <= 6 then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", try.at - fight.start, try.kind, try.name)
        end
    end
    P.preTries = {}
end

-- Called every 0.1 s: how long the shield was on you and the Flame Shock on the target.
function P.Sample(delta)
    if not fight then return end
    fight.seconds_seen = fight.seconds_seen + delta
    if P.ShieldUp() then fight.shield_seconds = fight.shield_seconds + delta end
    if P.FlameShockUp() then fight.flame_seconds = fight.flame_seconds + delta end
    local n = W.EnemyCount()
    if n > fight.enemies then fight.enemies = n end
    local mana = ManaPercent()
    if mana and (not fight.mana_low or mana < fight.mana_low) then fight.mana_low = math.floor(mana + 0.5) end
end

function P.FightEnd()
    if not fight then return end
    local f = fight
    fight = nil
    f.seconds = math.floor((GetTime() - f.start) * 10 + 0.5) / 10
    f.start = nil
    f.mana_end = ManaPercent() or -1
    if f.seconds_seen > 0 then
        f.shield_up = math.floor(f.shield_seconds * 1000 / f.seconds_seen + 0.5) / 10 -- percent of the fight
        f.flame_up = math.floor(f.flame_seconds * 1000 / f.seconds_seen + 0.5) / 10
    end
    f.shield_seconds, f.flame_seconds, f.seconds_seen = nil, nil, nil
    if #f.casts == 0 and f.seconds < 3 then return end
    local fights = DB().fights
    fights[#fights + 1] = f
    while #fights > FIGHTS_KEPT do table.remove(fights, 1) end
    local read = P.Guard("damage meter", function() W.ReadFightDamage(f) end)
    if C_Timer then C_Timer.After(1.5, read) else read() end
end

function P.LogTry(kind, name)
    if not name then return end
    if fight then
        if #fight.tries < MAX_TRIES then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", GetTime() - fight.start, kind, name)
        end
        local tried = fight.tried[name] or {}
        tried[kind] = (tried[kind] or 0) + 1
        fight.tried[name] = tried
    elseif DB().log and P.IsShaman() then
        table.insert(P.preTries, { at = GetTime(), kind = kind, name = name })
        while #P.preTries > 30 do table.remove(P.preTries, 1) end
    end
end

-- "seconds spell s:<shield up> f:<flame shock on target> m:<mana %> p:<what the icon showed>"
function P.LogCast(spell)
    if not fight or not spell then return end
    local body = P.state.body
    if body and not string.find(body, spell, 1, true) then fight.manual[spell] = (fight.manual[spell] or 0) + 1 end
    fight.casts[#fight.casts + 1] = string.format("%.1f %s s:%d f:%d m:%d p:%s", GetTime() - fight.start, spell,
        P.ShieldUp() and 1 or 0, P.FlameShockUp() and 1 or 0, math.floor(ManaPercent() or -1), P.currentPick or "-")
end

function P.LogError(message)
    if fight and message then fight.errors[message] = (fight.errors[message] or 0) + 1 end
end

function P.FightCount() return #DB().fights end
function P.ClearLog() DB().fights = {}; DB().macros = {} end

-- ---- Rules and the small clock (the fight log's samples) ----

-- The two boxes exclude each other; both off is automatic.
local function Force(style)
    return function(on)
        if on then DB().force = style elseif DB().force == style then DB().force = nil end
        P.state.body = nil
        P.SafeUpdate()
    end
end

-- Which button this is and why, above the macro text.
function P.Preview()
    local state = P.state
    if not state.lines then return "" end
    local head = state.melee and L["Melee button"] or L["Caster button"]
    if state.meleeDps and not DB().force and state.known and state.known["Earth Shock"] then
        head = head .. string.format(L[" (weapon and Earth Shock %d damage per second, Lightning Bolt %d)"],
            math.floor(state.meleeDps + 0.5), math.floor(state.casterDps + 0.5))
    end
    return head .. "\n" .. L["The macro:\n"] .. table.concat(state.lines, "\n")
end

OB.Register("SHAMAN", {
    state = P.state, update = P.SafeUpdate,
    rebuild = function() P.state.body = nil; return P.SafeUpdate() end,
    pick = P.IconPick, prompt = P.IconPrompt, notes = P.IconNotes,
    options = {
        { label = L["Always the melee button"],
            tip = L["Lightning Bolt opens, then your swings and Earth Shock. Both boxes off: the addon compares your weapon and Earth Shock with Lightning Bolt and picks the stronger button for this character. Needs Earth Shock."],
            get = function() return DB().force == "melee" end, set = Force("melee") },
        { label = L["Always the caster button"],
            tip = L["Lightning Bolt on every press. Both boxes off: the addon picks the stronger button for this character."],
            get = function() return DB().force == "caster" end, set = Force("caster") },
        { label = L["Cast Flame Shock once a fight"],
            tip = L["Only in the caster button. Flame Shock costs mana and only pays off in longer fights. Turn it off to cast only Lightning Bolt. Your fight log shows how long fights last."],
            get = function() return DB().shock end,
            set = function(on) DB().shock = on; P.state.body = nil; P.SafeUpdate() end },
    },
    help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights. |cffffd100Melee button:|r Lightning Bolt opens, then your swings and Earth Shock. |cffffd100Caster button:|r Lightning Bolt on every press, hold |cffffd100Shift|r for Earth Shock (interrupt). The addon picks the stronger one for your weapon.\nHold |cffffd100Ctrl|r to heal yourself, |cffffd100Alt|r to put Lightning Shield back up. Totems and Ancestral Spirit stay on their own keys."],
    preview = P.Preview,
})

local function StartClock()
    local elapsed = 0
    local ticker = CreateFrame("Frame")
    local sample = P.Guard("sample", P.Sample)
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        local step = elapsed
        elapsed = 0
        sample(step)
    end)
end

-- ---- Events ----

local events = CreateFrame("Frame")
Listen(events, { "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED",
    "UPDATE_BONUS_ACTIONBAR", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_DEAD", "UI_ERROR_MESSAGE", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" })
events:SetScript("OnEvent", P.Guard("events", function(_, event, a, b, c, ...)
    if event == "PLAYER_LOGIN" then
        DB().debug.errors = {}
        if P.IsShaman() then StartClock() end
        return
    end
    if not P.IsShaman() then return end
    if event == "PLAYER_REGEN_DISABLED" then P.FightStart(); return end
    if event == "PLAYER_REGEN_ENABLED" then P.FightEnd(); P.SafeUpdate(); P.RefreshButtons(); return end
    if event == "PLAYER_DEAD" then if fight then fight.result = "died" end; return end
    if event == "UI_ERROR_MESSAGE" then
        local message = type(a) == "string" and a or b
        P.LogError(message)
        P.LogTry("E", message and tostring(Plain(message) or "?"))
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a ~= "player" then return end
        local name = c and SpellName(c)
        P.NoteCast(name)
        P.LogCast(name)
        P.LogTry("C", name)
        P.FollowTry("C", name)
        return
    end
    if event == "UNIT_SPELLCAST_SENT" then
        if a ~= "player" then return end
        local spellID = ...
        local name = spellID and SpellName(spellID) or tostring(c)
        P.LogTry("S", name)
        P.FollowTry("S", name)
        return
    end
    if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if a ~= "player" then return end
        local kind = event == "UNIT_SPELLCAST_FAILED" and "F" or (event == "UNIT_SPELLCAST_FAILED_QUIET" and "Q" or "I")
        P.LogTry(kind, c and SpellName(c) or "?")
        P.FollowTry(kind)
        return
    end
    if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" then
        P.RefreshButtons()
        return
    end
    if not Lockdown() then P.SafeUpdate(); P.RefreshButtons() end
end))
