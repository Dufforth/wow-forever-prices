-- The paladin's rules for the One-button helper (OneButton.lua: one switch, the shared DTH Button macro and the one
-- next-spell icon for every class), built like the Druid ones (Druid.lua) on the same proven macro rules:
--  * on each press the game tries only the FIRST matching spell that uses the global cooldown;
--  * "/castsequence ... X,nil" casts X once and then is skipped; reset=combat starts it over;
--  * a castsequence step moves only when its spell is cast (a refused one stays).
-- Judgement does NOT use up the Seal on Forever (user, 2026-12-02), and a Seal lasts 30 seconds. A macro
-- can't see buffs or time, so Holy Strike (10 s cooldown) is the clock: the sequence casts the Seal again
-- after the 3rd Holy Strike (about 23-27 s later, just before it fades). The addon rewrites the macro out of combat to match the
-- time your Seal has left: fewer Holy Strikes before the next Seal, none once it has faded. Judgement
-- (8 s, talent) is off the global cooldown, so one press casts both when both are ready.
-- Hammer of Justice, a self heal and Consecration sit on modifiers (Shift, Ctrl, Alt; the icon asks for
-- Alt when 2+ enemies fight, a macro can't count them); Lay on Hands
-- stays on its own key (the icon asks for it). Out of combat the first presses put up your Aura and
-- Blessing. The addon never casts. The fight log (DufforthTweaksHelperDB.paladin.fights) comes from
-- the Hunter/Druid one: every cast, each error, mana, how long the Seal and the Judgement were up.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
DufforthTweaksHelperPaladin = DufforthTweaksHelperPaladin or {}
local P = DufforthTweaksHelperPaladin
local W = DufforthTweaksHelperWarrior
local OB = DufforthTweaksHelperOneButton

local MACRO_NAME = OB.MACRO_NAME -- the shared One-button macro (OneButton.lua)
local MACRO_LIMIT = OB.MACRO_LIMIT
P.MACRO_NAME, P.MACRO_LIMIT = MACRO_NAME, MACRO_LIMIT

local HEALS = { "Flash of Light", "Holy Light" }
local AURAS = { "Retribution Aura" } -- damage button: never Devotion (user, 2026-12-04)
local BLESSINGS = { "Blessing of Might" }
local HEAL_BELOW, LAY_BELOW = 35, 15 -- percent of your health
local SEAL_SECONDS, SEAL_MARGIN, JUDGEMENT_SECONDS = 30, 2, 8 -- a Seal lasts 30 seconds; Judgement debuff (estimate)
-- Logs (2026-12-08): the 3rd Holy Strike of a long fight lands at a median 27 s, the 4th at 42 s.
local STRIKE_SECONDS, SEAL_STRIKES = 10, 3 -- the Seal comes back after this many Holy Strikes
P.OFF_GCD = { ["Judgement"] = true } -- cast 0.9 s after a Seal in the logs: not on the global cooldown
local ON_SWING = {}

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.paladin = db.paladin or {}
    local o = db.paladin
    if o.log == nil then o.log = true end
    if o.righteous == nil then o.righteous = false end -- Seal of Righteousness instead of Command (cheaper)
    o.debug = o.debug or {}
    o.debug.errors = o.debug.errors or {}
    o.fights = o.fights or {}
    o.macros = o.macros or {}
    return o
end
P.Options = DB

function P.IsPaladin()
    local _, class = UnitClass("player")
    return class == "PALADIN"
end

local SEAL_WARN = 3 -- seconds before the end the warning comes: one global cooldown plus reaction
local SEAL_REFRESH = 8 -- seconds left under which the next fight starts with a new Seal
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

-- The Seal the button uses: Command (what you cast in the logs) unless you chose Righteousness, else
-- whichever you know.
function P.SealName(known, preferRighteous)
    if preferRighteous and known["Seal of Righteousness"] then return "Seal of Righteousness" end
    if known["Seal of Command"] then return "Seal of Command" end
    if known["Seal of Righteousness"] then return "Seal of Righteousness" end
    return nil
end

local function FirstKnown(known, names, skip)
    for _, name in ipairs(names) do if known[name] and not (skip and skip[name]) then return name end end
end

-- options: righteous (prefer Righteousness), strikes (Holy Strikes left before the Seal is due; 0 or nil:
-- cast it now), skip = { [spell] = true } (left out to fit), compact
-- (no space after "]").
function P.BuildLines(known, options)
    options = options or {}
    local skip = options.skip or {}
    local out = { "/targetenemy [noharm][dead]", "/startattack" } -- the first press picks the nearest enemy
    local seal = P.SealName(known, options.righteous)
    local prep = {}
    local aura, blessing = FirstKnown(known, AURAS, skip), FirstKnown(known, BLESSINGS, skip)
    if aura then prep[#prep + 1] = aura end
    if blessing then prep[#prep + 1] = blessing end

    -- Modifier keys, one line: Shift stuns, Ctrl heals you, Alt is Consecration (2+ enemies: the icon says so).
    local keys = {}
    if known["Hammer of Justice"] and not skip["Hammer of Justice"] then keys[#keys + 1] = "[mod:shift] Hammer of Justice" end
    local heal = FirstKnown(known, HEALS, skip)
    if heal then keys[#keys + 1] = "[mod:ctrl,target=player] " .. heal end
    if known["Consecration"] and not skip["Consecration key"] then keys[#keys + 1] = "[mod:alt] Consecration" end
    if #keys > 0 then out[#out + 1] = "/cast " .. table.concat(keys, ";") end

    -- Out of combat only: Aura then Blessing on yourself, again after 5 minutes without a press.
    if #prep > 0 then
        out[#out + 1] = "/castsequence [nocombat,target=player] reset=300 " .. table.concat(prep, ",") .. ",nil"
    end

    -- The fight. With Holy Strike: a loop of one Seal and three strikes, starting where your Seal is now.
    local strikes = math.min(options.strikes or 0, SEAL_STRIKES)
    local fight
    if seal and known["Holy Strike"] then
        local steps = {}
        for _ = 1, strikes do steps[#steps + 1] = "Holy Strike" end
        steps[#steps + 1] = seal
        for _ = 1, SEAL_STRIKES - strikes do steps[#steps + 1] = "Holy Strike" end
        fight = "/castsequence reset=combat " .. table.concat(steps, ",")
    elseif seal and strikes == 0 then
        fight = "/castsequence reset=combat " .. seal .. ",nil"
    elseif known["Holy Strike"] then
        fight = "/cast Holy Strike"
    end
    -- Judgement first: off the global cooldown, so one press casts it and the strike (or Seal) together;
    -- a refused line doesn't stop the next one (logs).
    if known["Judgement"] then out[#out + 1] = "/cast Judgement" end
    if fight then out[#out + 1] = fight end

    if options.compact then
        for i, line in ipairs(out) do out[i] = (string.gsub(line, "%] ", "]")) end
    end
    return out
end

-- Least important parts go first when the macro is too long.
P.DROP_FIRST = { "Blessing of Might", "Retribution Aura", "Flash of Light", "Holy Light", "Consecration key" }

-- Lines that fit in 255 characters, and the names left out.
function P.Fit(known, options)
    options = options or {}
    local skip, dropped = {}, {}
    local function try(compact)
        local lines = P.BuildLines(known, { righteous = options.righteous, strikes = options.strikes, skip = skip, compact = compact })
        return lines, #table.concat(lines, "\n")
    end
    local lines, size = try(false)
    if size <= MACRO_LIMIT then return lines, dropped end
    lines, size = try(true)
    if size <= MACRO_LIMIT then return lines, dropped end
    for _, name in ipairs(P.DROP_FIRST) do
        if size <= MACRO_LIMIT then break end
        if known[name] or name == "Consecration key" then
            skip[name] = true
            dropped[#dropped + 1] = name
            lines, size = try(true)
        end
    end
    while size > MACRO_LIMIT and #lines > 1 do table.remove(lines, #lines - 1); size = #table.concat(lines, "\n") end
    return lines, dropped
end

-- ---- Writing the macro ----

P.state = { status = L["Not built yet."] }

function P.Update()
    local state = P.state
    if not P.IsPaladin() then state.status = L["Only for paladins."]; return false end
    local options = DB()
    if not OB.On() then state.status = L["Off."]; return false end
    if Lockdown() then state.pending = true; return false end
    state.pending = false
    local known = W.KnownSpells()
    local strikes = P.SealStrikes()
    local lines, dropped = P.Fit(known, { righteous = options.righteous, strikes = strikes })
    local body = table.concat(lines, "\n")
    state.known, state.lines, state.dropped, state.strikes = known, lines, dropped, strikes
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

-- ---- Reading auras: the Seal on you, the Judgement on your target ----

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

-- When you last cast a Seal / Judgement yourself (GetTime). Procs of Seal of Command have the same name
-- but no "sent" event, so only a cast the addon saw being sent counts.
P.sealAt, P.judgeAt = nil, nil
local sealSent

function P.HasAura(wanted)
    for _, name in ipairs(AuraNames("player", "HELPFUL")) do
        if name == wanted then return true end
    end
    return false
end

function P.SealUp(margin)
    for _, name in ipairs(AuraNames("player", "HELPFUL")) do
        if string.find(name, "^Seal of") then return true end
    end
    -- in a fight the game hides auras from addons: go by the cast time
    return P.sealAt ~= nil and GetTime() - P.sealAt < SEAL_SECONDS - (margin or SEAL_MARGIN)
end

function P.JudgementUp()
    if not (UnitExists and UnitExists("target")) then return false end
    for _, name in ipairs(AuraNames("target", "HARMFUL")) do
        if string.find(name, "^Judg") then return true end
    end
    return P.judgeAt ~= nil and GetTime() - P.judgeAt < JUDGEMENT_SECONDS
end

-- Out of combat the Seal's aura is readable with its end time: more exact than the last cast, and the only
-- source after a /reload with a Seal already up.
function P.ReadSealTime()
    if Lockdown() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
    for i = 1, 40 do
        local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        local name = ok and data and Plain(data.name)
        if type(name) ~= "string" then return end
        local ends = Plain(data.expirationTime)
        if string.find(name, "^Seal of") and type(ends) == "number" and ends > 0 then
            P.sealAt = ends - SEAL_SECONDS
            return
        end
    end
end

-- Holy Strikes before the Seal is due, on the safe side: Holy Strike is often still cooling at the pull and
-- comes later than every 10 s, so a Seal with little time left is cast again right away.
function P.SealStrikes()
    P.ReadSealTime()
    if not P.SealUp() then return 0 end
    if not P.sealAt then return SEAL_STRIKES end
    local left = SEAL_SECONDS - (GetTime() - P.sealAt)
    if left < SEAL_REFRESH then return 0 end
    return math.max(1, math.min(SEAL_STRIKES, math.ceil((left - SEAL_REFRESH) / STRIKE_SECONDS) + 1))
end

-- Out of combat, once a second: the Seal has less time left, so the macro needs rewriting.
function P.CheckSealState()
    if Lockdown() or not OB.On() or not P.IsPaladin() then return end
    if P.state.strikes and P.SealStrikes() ~= P.state.strikes then P.SafeUpdate() end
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

local function SpellReady(name)
    local usable, noMana = SpellUsable(name)
    usable, noMana = Plain(usable), Plain(noMana)
    if usable == false or noMana then return false end
    if UnitExists("target") and not SpellInRange(name) then return false end
    return true
end
P.SpellReady = SpellReady

local WHY_NOT_READY = {
    ["Judgement"] = L["cooling down (8 seconds)"], ["Holy Strike"] = L["cooling down (10 seconds)"],
    ["Seal of Righteousness"] = L["needs mana"], ["Seal of Command"] = L["needs mana"],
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

-- A spell for a modifier or its own key: the stun when the target casts, a heal when you're low,
-- Lay on Hands when you're about to die, the Seal when it fell off in a fight.
function P.OwnKeyPrompt(facts, ready, casting, health, enemies, sealGone, noAura)
    local known = facts.known
    if health and health < LAY_BELOW and known["Lay on Hands"] and ready("Lay on Hands") then
        return "Lay on Hands", L["|cffff3030Almost dead: Lay on Hands on its own key|r"]
    end
    if health and health < HEAL_BELOW then
        for _, name in ipairs(HEALS) do
            if known[name] and ready(name) then return name, L["|cffff3030Low health: hold Ctrl and press|r"] end
        end
    end
    if casting and known["Hammer of Justice"] and ready("Hammer of Justice") then
        return "Hammer of Justice", L["|cffff3030Enemy casting: hold Shift and press|r"]
    end
    -- The button has no room for the aura at higher levels: ask for it before the pull.
    if noAura and not facts.inCombat and known["Retribution Aura"] then
        return "Retribution Aura", L["|cffff3030Put up Retribution Aura|r"]
    end
    -- It faded in a fight and the macro (locked in combat) has not reached its Seal step: Judgement stops without it.
    if facts.inCombat and sealGone then
        local seal = P.SealName(known, DB().righteous)
        if seal and ready(seal) then
            return seal, sealGone == "fading" and L["|cffff3030Seal is fading: cast it|r"] or L["|cffff3030Seal is down: cast it|r"]
        end
    end
    if facts.inCombat and (enemies or 0) >= 2 and known["Consecration"] and ready("Consecration") then
        return "Consecration", L["|cffff3030Two or more enemies: hold Alt and press|r"]
    end
end

function P.FollowTry(kind, name)
    local lines = P.MacroLines()
    if #lines == 0 then return end
    local facts, now = P.Facts(), GetTime()
    if kind == "C" or kind == "S" then W.SequenceCast(lines, facts, name, kind, now, ON_SWING) end
    W.SequencePressed(lines, facts, now)
end

-- ---- The paladin's rules for the one icon and the picture on the button (OneButton.lua draws them) ----

P.RefreshButtons = function() OB.RefreshButtons() end

function P.IconPick()
    local spell, ready, note = P.Pick(P.Facts())
    P.currentPick = spell
    return spell, ready, note
end

-- false: fine. "fading": under 3 seconds left. true: gone. In a fight the game hides auras from addons, so
-- the time comes from your last Seal cast (out of combat the buff's own end time, P.ReadSealTime).
function P.SealState()
    if P.SealUp(SEAL_WARN) then return false end
    return P.SealUp(0) and "fading" or true
end

-- A sound once per Seal, in a fight, when it is about to end or is missing. The addon cannot cast it: a macro
-- can't be changed in combat and has no buff or time condition.
local warnedFor
function P.SealWarn()
    if not (OB.On() and P.IsPaladin() and UnitAffectingCombat("player")) then return false end
    if not P.SealName((P.state.known or {}), DB().righteous) or P.SealUp(SEAL_WARN) then return false end
    local key = P.sealAt or 0
    if warnedFor == key then return false end
    warnedFor = key
    if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
    return true
end

function P.IconPrompt()
    return P.OwnKeyPrompt(P.Facts(), SpellReady, W.TargetCasting(), HealthPercent(), W.EnemyCount(),
        P.SealState(),
        UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target") and not P.HasAura("Retribution Aura"))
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

-- ---- Fight log (DufforthTweaksHelperDB.paladin.fights, written on /reload or logout) ----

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
    if not DB().log or not P.IsPaladin() then return end
    local body = P.state.body
    local facts = P.Facts()
    fight = {
        at = time and time() or 0, start = GetTime(),
        character = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?",
        zone = GetRealZoneText and GetRealZoneText() or "?", level = UnitLevel("player") or 0,
        group = facts.inGroup, macro = body and MacroId(body) or 0,
        righteous = DB().righteous and true or false,
        casts = {}, errors = {}, tries = {}, tried = {}, result = "won", manual = {},
        seconds_seen = 0, seal_seconds = 0, judgement_seconds = 0, enemies = 0,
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

-- Called every 0.1 s: how long the Seal was on you and the Judgement on the target.
function P.Sample(delta)
    if not fight then return end
    fight.seconds_seen = fight.seconds_seen + delta
    if P.SealUp() then fight.seal_seconds = fight.seal_seconds + delta end
    if P.JudgementUp() then fight.judgement_seconds = fight.judgement_seconds + delta end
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
        f.seal_up = math.floor(f.seal_seconds * 1000 / f.seconds_seen + 0.5) / 10 -- percent of the fight
        f.judgement_up = math.floor(f.judgement_seconds * 1000 / f.seconds_seen + 0.5) / 10
    end
    f.seal_seconds, f.judgement_seconds, f.seconds_seen = nil, nil, nil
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
    elseif DB().log and P.IsPaladin() then
        table.insert(P.preTries, { at = GetTime(), kind = kind, name = name })
        while #P.preTries > 30 do table.remove(P.preTries, 1) end
    end
end

-- "seconds spell s:<seal up> j:<judgement on target> m:<mana %> p:<what the icon showed>"
function P.LogCast(spell)
    if not fight or not spell then return end
    local body = P.state.body
    if body and not string.find(body, spell, 1, true) then fight.manual[spell] = (fight.manual[spell] or 0) + 1 end
    fight.casts[#fight.casts + 1] = string.format("%.1f %s s:%d j:%d m:%d p:%s", GetTime() - fight.start, spell,
        P.SealUp() and 1 or 0, P.JudgementUp() and 1 or 0, math.floor(ManaPercent() or -1), P.currentPick or "-")
end

function P.LogError(message)
    if fight and message then fight.errors[message] = (fight.errors[message] or 0) + 1 end
end

function P.FightCount() return #DB().fights end
function P.ClearLog() DB().fights = {}; DB().macros = {} end

-- ---- Rules and the small clock (the Seal check and the fight log's samples) ----

OB.Register("PALADIN", {
    state = P.state, update = P.SafeUpdate,
    rebuild = function() P.state.body = nil; return P.SafeUpdate() end,
    pick = P.IconPick, prompt = P.IconPrompt, notes = P.IconNotes,
    options = { { label = L["Use Seal of Righteousness instead of Command"],
        tip = L["Seal of Command hits harder and costs more mana; Righteousness is cheaper. Off: the button uses Seal of Command once you know it."],
        get = function() return DB().righteous end,
        set = function(on) DB().righteous = on; P.state.body = nil; P.SafeUpdate() end } },
    help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: each press casts Judgement (8 s) and Holy Strike (10 s) together when ready, and the Seal again after the 3rd Holy Strike (about 25 s), just before it fades.\nHold |cffffd100Shift|r for Hammer of Justice, |cffffd100Ctrl|r to heal yourself, |cffffd100Alt|r for Consecration (the icon asks for it with 2 or more enemies). Lay on Hands stays on its own key. Retribution Aura and your Blessing go up out of combat when they fit in the macro, else the icon asks for the aura."],
    preview = function() return P.state.lines and (L["The macro:\n"] .. table.concat(P.state.lines, "\n")) or "" end,
})

local function StartClock()
    local elapsed, sinceCheck = 0, 0
    local ticker = CreateFrame("Frame")
    local sample = P.Guard("sample", P.Sample)
    local checkSeal = P.Guard("seal state", function() P.CheckSealState(); P.SealWarn() end)
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        sinceCheck = sinceCheck + delta
        if sinceCheck >= 1 then sinceCheck = 0; checkSeal() end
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
    "UPDATE_BONUS_ACTIONBAR", "PLAYER_DEAD", "UI_ERROR_MESSAGE", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" })
events:SetScript("OnEvent", P.Guard("events", function(_, event, a, b, c, ...)
    if event == "PLAYER_LOGIN" then
        DB().debug.errors = {}
        if P.IsPaladin() then StartClock() end
        return
    end
    if not P.IsPaladin() then return end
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
        if name and string.find(name, "^Seal of") and sealSent and GetTime() - sealSent < 3 then P.sealAt, sealSent = GetTime(), nil end
        if name == "Judgement" then P.judgeAt = GetTime() end
        P.LogCast(name)
        P.LogTry("C", name)
        P.FollowTry("C", name)
        return
    end
    if event == "UNIT_SPELLCAST_SENT" then
        if a ~= "player" then return end
        local spellID = ...
        local name = spellID and SpellName(spellID) or tostring(c)
        if name and string.find(name, "^Seal of") then sealSent = GetTime() end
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
