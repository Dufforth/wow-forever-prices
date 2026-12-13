-- Warrior: fight log, gear snapshot, the game's damage meter and the event frames.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local S = W._

-- ---- Fight log ----
-- Each fight is saved in DufforthTweaksHelperDB.warrior.fights (the game writes the file on
-- /reload or logout), so the macro and the icon can be checked against real fights later.

local FIGHTS_KEPT = 300 -- about 1.7 KB each; tools/archive_warrior_fights.py copies them to a history file that keeps all
local RAGE_CAP = 90 -- rage this high for a while means rage was wasted
W.FIGHTS_KEPT = FIGHTS_KEPT
local fight

local function Rage()
    if UnitPower then return S.Plain(UnitPower("player", 1)) or 0 end
    return UnitMana and UnitMana("player") or 0
end

local function TargetHealth()
    if not UnitExists("target") then return -1 end
    local most, now = S.Plain(UnitHealthMax("target")), S.Plain(UnitHealth("target"))
    if not most or not now or most <= 0 then return -1 end -- hidden or unknown
    return math.floor(now * 100 / most + 0.5)
end

-- The macro's text is stored once; fights point to it by number.
local function MacroId(body)
    local macros = S.DB().macros
    for i, text in ipairs(macros) do if text == body then return i end end
    macros[#macros + 1] = body
    return #macros
end

-- ---- Gear, weapon and stats (for gear and stat advice later) ----
-- Read out of combat (values can be hidden in combat) whenever the macro is checked or gear
-- changes, kept once per distinct set in DufforthTweaksHelperDB.warrior.gear, and each fight
-- points at the set it was fought with (fight.gear).
local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local results = { pcall(fn, ...) }
    if not results[1] then return nil end
    for i = 2, #results do results[i] = S.Plain(results[i]) end
    return unpack(results, 2)
end

local SLOT_NAMES = { [1] = "head", [2] = "neck", [3] = "shoulder", [5] = "chest", [6] = "waist", [7] = "legs",
    [8] = "feet", [9] = "wrist", [10] = "hands", [11] = "finger1", [12] = "finger2", [13] = "trinket1",
    [14] = "trinket2", [15] = "back", [16] = "mainhand", [17] = "offhand", [18] = "ranged" }
local STAT_NAMES = { "strength", "agility", "stamina", "intellect", "spirit" }

function W.Snapshot()
    local s = { level = Read(UnitLevel, "player") or 0, items = {}, stats = {} }
    for slot, name in pairs(SLOT_NAMES) do
        local link = Read(GetInventoryItemLink, "player", slot)
        if type(link) == "string" then
            local id, enchant = string.match(link, "item:(%d+):?(%d*)")
            s.items[name] = { id = tonumber(id), enchant = tonumber(enchant) or 0, name = string.match(link, "%[(.-)%]") }
        end
    end
    for i, name in ipairs(STAT_NAMES) do
        local _, effective = Read(UnitStat, "player", i)
        s.stats[name] = effective
    end
    local _, armor = Read(UnitArmor, "player")
    s.stats.armor = armor
    local base, plus, minus = Read(UnitAttackPower, "player")
    s.stats.attackPower = base and (base + (plus or 0) + (minus or 0)) or nil
    s.stats.crit = Read(GetCritChance)
    s.stats.dodge = Read(GetDodgeChance)
    s.stats.parry = Read(GetParryChance)
    s.stats.block = Read(GetBlockChance)
    s.stats.blockValue = Read(GetShieldBlock)
    s.stats.health = Read(UnitHealthMax, "player")
    local speed = Read(UnitAttackSpeed, "player")
    local low, high = Read(UnitDamage, "player")
    s.weapon = { speed = speed, low = low, high = high,
        dps = (speed and low and high and speed > 0) and math.floor((low + high) / 2 / speed * 10 + 0.5) / 10 or nil }
    return s
end

local function SnapshotKey(s)
    local parts = { tostring(s.level) }
    local names = {}
    for name in pairs(s.items) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do parts[#parts + 1] = name .. "=" .. s.items[name].id .. ":" .. s.items[name].enchant end
    return table.concat(parts, ",")
end

-- Buffs raise stats for a while, so a set keeps the lowest value seen for each stat (about the
-- unbuffed value) and the highest seen as statsBuffed.
local function MergeStats(saved, now)
    saved.statsBuffed = saved.statsBuffed or {}
    for name, value in pairs(now.stats) do
        if type(value) == "number" then
            if type(saved.stats[name]) ~= "number" or value < saved.stats[name] then saved.stats[name] = value end
            if type(saved.statsBuffed[name]) ~= "number" or value > saved.statsBuffed[name] then saved.statsBuffed[name] = value end
        end
    end
    if not saved.weapon.dps and now.weapon.dps then saved.weapon = now.weapon end
end

-- Saves the current set if it's new; W.gearId is the set the next fight uses.
function W.TrackGear()
    if S.Lockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) then return end
    local s = W.Snapshot()
    s.key = SnapshotKey(s)
    local gear = S.DB().gear
    for i, saved in ipairs(gear) do
        if saved.key == s.key then MergeStats(saved, s); W.gearId = i; return i end
    end
    s.at = time and time() or 0
    s.statsBuffed = {}
    for name, value in pairs(s.stats) do s.statsBuffed[name] = value end
    gear[#gear + 1] = s
    W.gearId = #gear
    return W.gearId
end

-- Talent points per tree, "Arms 10 / Fury 0 / Protection 7" (every class's fight log uses this). The points come from the
-- shared reader Grind.ReadTalents (C_SpecializationInfo.GetSpecializationInfo, the call Forever's own talent window makes)
-- and the tree names from the same call; "?" only when the game gives no talent data. The old GetTalentTabInfo path stays
-- for clients that still have it (Classic returns (name, icon, points, ...), newer ones (id, name, description, icon, points, ...)).
local function TreeName(tab)
    local info = C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo
    if type(info) ~= "function" then return nil end
    local ok, _, name = pcall(info, tab, false, false)
    name = ok and S.Plain(name) or nil
    return type(name) == "string" and name or nil
end

function W.TalentText()
    local Grind = DufforthTweaksHelperGrind
    local ok, points, exact = pcall(function() if Grind and Grind.ReadTalents then return Grind.ReadTalents() end end)
    if ok and type(points) == "table" and exact then
        local parts = {}
        for tab = 1, #points do parts[#parts + 1] = (TreeName(tab) or (L["Tree "] .. tab)) .. " " .. points[tab] end
        return table.concat(parts, " / ")
    end
    if not (GetNumTalentTabs and GetTalentTabInfo) then return "?" end
    local parts = {}
    for tab = 1, GetNumTalentTabs() or 0 do
        local values = { GetTalentTabInfo(tab) }
        local name, pts
        for i = 1, #values do
            local v = S.Plain(values[i])
            if not name and type(v) == "string" then name = v
            elseif name and not pts and type(v) == "number" and v >= 0 and v <= 61 then pts = v end
        end
        parts[#parts + 1] = (name or (L["Tree "] .. tab)) .. " " .. (pts or "?")
    end
    return #parts > 0 and table.concat(parts, " / ") or "?"
end

-- "2H", "1H+shield", "dual wield", "1H" or "none" from what's in your hands.
function W.WeaponSetup()
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local function loc(slot)
        local id = GetInventoryItemID and GetInventoryItemID("player", slot)
        if not id or not getInfo then return nil end
        local _, _, _, equipLoc = getInfo(id)
        return equipLoc
    end
    local main, off = loc(16), loc(17)
    if main == "INVTYPE_2HWEAPON" then return "2H" end
    if off == "INVTYPE_SHIELD" then return "1H+shield" end
    if off == "INVTYPE_WEAPON" or off == "INVTYPE_WEAPONOFFHAND" then return L["dual wield"] end
    return main and "1H" or "none"
end

local function AddEnemy(unit)
    if not fight or not UnitExists(unit) or not UnitCanAttack("player", unit) then return end
    local key = tostring(S.Plain(UnitName(unit)) or "?") .. ":" .. tostring(S.Plain(UnitLevel(unit)) or 0)
    if not fight.seen[key] then
        fight.seen[key] = true
        fight.enemies[#fight.enemies + 1] = key
    end
end

function W.FightStart()
    if not S.DB().log or not W.IsWarrior() then return end
    local body = W.state.body
    fight = {
        at = time and time() or 0, start = GetTime(),
        character = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?",
        zone = GetRealZoneText and GetRealZoneText() or "?", level = UnitLevel("player") or 0,
        group = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0) or false,
        macro = body and MacroId(body) or 0, stance = W.CurrentStance(W.state.numbers or {}) or 0,
        rage = Rage(), casts = {}, errors = {}, enemies = {}, seen = {}, hitBy = {}, mostEnemies = 0,
        rageCapped = 0, shoutUp = 0, ticked = 0, result = "won", tries = {}, tried = {},
        gear = W.gearId or 0, manual = {}, -- manual: spells cast that the macro doesn't have (own keys)
    }
    -- Spec and weapons, to compare Prot or Arms and shield or two-hander from real fights.
    local okTalents, talents = pcall(W.TalentText)
    fight.talents = okTalents and talents or "?"
    local okSetup, setup = pcall(W.WeaponSetup)
    fight.setup = okSetup and setup or "?"
    -- The pull: what was tried in the 6 seconds before combat started (Charge, first presses).
    for _, try in ipairs(W.preTries) do
        if fight.start - try.at <= 6 then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", try.at - fight.start, try.kind, try.name)
        end
    end
    W.preTries = {}
    AddEnemy("target")
end

function W.FightEnd()
    if not fight then return end
    local f = fight
    fight = nil
    f.seconds = math.floor((GetTime() - f.start) * 10 + 0.5) / 10
    f.start, f.seen = nil, nil
    f.rageCapped = math.floor(f.rageCapped * 10 + 0.5) / 10
    f.shoutUp = f.ticked > 0 and math.floor(f.shoutUp * 100 / f.ticked + 0.5) or 0 -- percent of the fight
    f.ticked = nil
    if #f.casts == 0 and f.seconds < 3 then return end -- a tap of combat, nothing to learn from
    local fights = S.DB().fights
    fights[#fights + 1] = f
    while #fights > FIGHTS_KEPT do table.remove(fights, 1) end
    -- The combat log is closed on Forever; the game's own damage meter may still be readable once
    -- the fight is over. Give it a moment to finish, then try.
    if C_Timer then C_Timer.After(1.5, W.Guard(L["damage meter"], function() W.AfterFight(f) end)) else W.AfterFight(f) end
end

-- ---- The game's damage meter (discovery) ----
-- Forever closes COMBAT_LOG_EVENT_* to addons and hides health in combat, so per-spell damage can
-- only come from the built-in damage meter (C_DamageMeter on this engine), if it lets addons read
-- it. Its shape here isn't known yet, so this records what it offers (debug.damageMeter) and keeps
-- whatever readable numbers a call returns on the fight (fight.damage). Secret values are dropped.
local function Dump(value, depth, budget)
    budget.left = budget.left - 1
    if budget.left < 0 then return "..." end
    value = S.Plain(value)
    local kind = type(value)
    if kind == "nil" then return L["<hidden or nil>"] end
    if kind ~= "table" then return kind == "function" and "<function>" or value end
    if depth <= 0 then return "<table>" end
    local out = {}
    for key, item in pairs(value) do
        key = S.Plain(key)
        if key ~= nil then out[tostring(key)] = Dump(item, depth - 1, budget) end
    end
    return out
end
W.DumpForLog = Dump

function W.ProbeDamageMeter(fight)
    local meter = C_DamageMeter
    local debug = S.DB().debug
    if type(meter) ~= "table" then
        debug.damageMeter = { available = false }
        return
    end
    local api = {}
    for name, item in pairs(meter) do
        if type(item) == "function" then api[#api + 1] = name end
    end
    table.sort(api)
    local enums = {}
    if Enum then
        for name, values in pairs(Enum) do
            if type(name) == "string" and string.find(name, "DamageMeter", 1, true) and type(values) == "table" then
                enums[name] = Dump(values, 1, { left = 60 })
            end
        end
    end
    -- Only no-argument getters, and the session getters with every enum pair: reading, never changing.
    local results, budget = {}, { left = 600 }
    for _, name in ipairs(api) do
        if string.find(name, "^Get") or string.find(name, "^Is") or string.find(name, "^Has") then
            local ok, a, b = pcall(meter[name])
            results[name .. "()"] = ok and { Dump(a, 4, budget), Dump(b, 2, budget) } or ("error: " .. tostring(a))
        end
    end
    local sessionTypes = Enum and Enum.DamageMeterSessionType
    local meterTypes = Enum and Enum.DamageMeterType
    if type(sessionTypes) == "table" and type(meterTypes) == "table" then
        for _, getter in ipairs({ L["GetCombatSessionFromType"], L["GetCombatSessionSourceFromType"] }) do
            if type(meter[getter]) == "function" then
                for sessionName, sessionValue in pairs(sessionTypes) do
                    for meterName, meterValue in pairs(meterTypes) do
                        if meterName == "DamageDone" or meterName == "Dps" then
                            local ok, a = pcall(meter[getter], sessionValue, meterValue, UnitGUID and UnitGUID("player"))
                            results[getter .. "(" .. tostring(sessionName) .. "," .. tostring(meterName) .. ")"] =
                                ok and Dump(a, 5, budget) or ("error: " .. tostring(a))
                        end
                    end
                end
            end
        end
    end
    debug.damageMeter = { available = true, api = table.concat(api, ", "), enums = enums, results = results,
        at = time and time() or 0 }
end

-- Proven on Forever (2026-11-11): right after a fight, C_DamageMeter's "Current" session is that
-- fight, and GetCombatSessionSourceFromType(Current, DamageDone, <your GUID>).combatSpells lists
-- { spellID, totalAmount, amountPerSecond } per spell. Saved on the fight as
-- spellDamage = { ["Rend"] = 40, ["Auto Attack"] = 290, ... }, damageTotal and damageSeconds.
function W.ReadFightDamage(fight)
    local meter = C_DamageMeter
    local sessions, types = Enum and Enum.DamageMeterSessionType, Enum and Enum.DamageMeterType
    if type(meter) ~= "table" or type(sessions) ~= "table" or type(types) ~= "table" then return false end
    if type(meter.GetCombatSessionSourceFromType) ~= "function" then return false end
    local ok, source = pcall(meter.GetCombatSessionSourceFromType, sessions.Current, types.DamageDone,
        UnitGUID and UnitGUID("player"))
    if not ok or type(source) ~= "table" or type(source.combatSpells) ~= "table" then return false end
    local spells = {}
    for _, row in pairs(source.combatSpells) do
        local id, amount = S.Plain(row.spellID), S.Plain(row.totalAmount)
        if id and type(amount) == "number" then
            local name = S.SpellName(id) or ("spell " .. tostring(id))
            spells[name] = (spells[name] or 0) + amount
        end
    end
    fight.spellDamage = spells
    fight.damageTotal = S.Plain(source.totalAmount)
    if type(meter.GetCombatSessionFromType) == "function" then
        local okSession, session = pcall(meter.GetCombatSessionFromType, sessions.Current, types.DamageDone)
        if okSession and type(session) == "table" then fight.damageSeconds = S.Plain(session.durationSeconds) end
    end
    W.ReadDamageTaken(fight, meter, sessions, types)
    return true
end

-- Damage you took this fight (Enum.DamageMeterType.DamageTaken = 7 on Forever): rage from being hit
-- is 2.5 x damage / c(level), most of a tank's rage. Saved as damageTaken and takenBy = { name = amount }
-- (enemy or its spell, whichever the meter names). The meter's row shape for this type isn't known
-- yet, so the first one each session is also kept raw in debug.damageTakenSample.
function W.ReadDamageTaken(fight, meter, sessions, types)
    if not types.DamageTaken then return false end
    local ok, source = pcall(meter.GetCombatSessionSourceFromType, sessions.Current, types.DamageTaken,
        UnitGUID and UnitGUID("player"))
    if not ok or type(source) ~= "table" then return false end
    if not W.takenSampled then
        W.takenSampled = true
        S.DB().debug.damageTakenSample = Dump(source, 4, { left = 120 })
    end
    fight.damageTaken = S.Plain(source.totalAmount)
    local by = {}
    for _, row in pairs(type(source.combatSpells) == "table" and source.combatSpells or {}) do
        local amount = S.Plain(row.totalAmount)
        if type(amount) == "number" then
            local details = type(row.combatSpellDetails) == "table" and row.combatSpellDetails or {}
            local name = S.Plain(row.creatureName) or S.Plain(details.unitName)
            if name == "" then name = nil end
            local id = S.Plain(row.spellID)
            name = name or (id and (S.SpellName(id) or ("spell " .. tostring(id)))) or "?"
            by[name] = (by[name] or 0) + amount
        end
    end
    fight.takenBy = by
    return true
end

function W.AfterFight(fight)
    W.ReadFightDamage(fight)
    -- The full meter dump runs once a session: it only checks the meter still looks the same.
    if not W.meterProbed then W.meterProbed = true; W.ProbeDamageMeter() end
end

-- Every attempt: "seconds S name" sent to the server, "F name" failed, "Q name" failed quietly,
-- "I name" interrupted, "E message" an error on screen, "C name" cast. Kept per fight (up to 400),
-- plus the last few seconds before the fight (the pull) with negative times.
local MAX_TRIES = 400
W.preTries = {}
function W.LogTry(kind, name)
    if not name then return end
    if fight then
        if #fight.tries < MAX_TRIES then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", GetTime() - fight.start, kind, name)
        end
        local tried = fight.tried[name] or {}
        tried[kind] = (tried[kind] or 0) + 1
        fight.tried[name] = tried
    elseif S.DB().log and W.IsWarrior() then
        table.insert(W.preTries, { at = GetTime(), kind = kind, name = name })
        while #W.preTries > 30 do table.remove(W.preTries, 1) end
    end
end

function W.LogCast(spell)
    if spell then W.lastCastAt[spell] = GetTime() end
    if spell == "Rend" and UnitGUID then
        local guid = S.Plain(UnitGUID("target"))
        if guid then W.rendAt[guid] = GetTime() end
    end
    if not fight or not spell then return end
    -- Play style: spells pressed on their own keys (not in the button's macro).
    local body = W.state.body
    if fight.manual and body and not string.find(body, spell, 1, true) then
        fight.manual[spell] = (fight.manual[spell] or 0) + 1
    end
    -- "seconds spell r<rage> h<target health %> n<enemies> p:<what the icon showed>"
    fight.casts[#fight.casts + 1] = string.format("%.1f %s r%d h%d n%d p:%s", GetTime() - fight.start, spell,
        Rage(), TargetHealth(), W.EnemyCount(), W.lastPrediction or "-")
end

function W.LogError(message)
    if not fight or not message then return end
    fight.errors[message] = (fight.errors[message] or 0) + 1
end

function W.LogDied() if fight then fight.result = "died" end end

-- Damage taken per enemy name, from the combat log.
function W.LogHit(name, amount)
    if not fight then return end
    name = name or "?"
    fight.hitBy[name] = (fight.hitBy[name] or 0) + (tonumber(S.Plain(amount)) or 0)
end

local tickFacts = {} -- refilled each tick: building a new facts table 10 times a second was about 1.9 KB a call
function W.LogTick(seconds)
    if not fight then return end
    fight.ticked = fight.ticked + seconds
    if Rage() >= RAGE_CAP then fight.rageCapped = fight.rageCapped + seconds end
    if W.BuffLeft(S.SHOUT) then fight.shoutUp = fight.shoutUp + seconds end
    local enemies = W.EnemyCount()
    if enemies > fight.mostEnemies then fight.mostEnemies = enemies end
    W.lastPrediction = (W.Pick(S.HintFacts(tickFacts), W.HintKind(enemies)))
end

-- Keeps the icon's copy of the castsequence steps in line with the game (see SequenceNext).
-- The game doesn't say which button was pressed, so a cast moves the sequences of each button whose
-- next press would have tried that spell (the game keeps one place per sequence text, shared by both).
function W.FollowTry(kind, name)
    if not W.IsWarrior() then return end
    local facts, now = S.HintFacts(), GetTime()
    local moved = {}
    for _, entry in ipairs(W.KINDS) do
        local lines = W.MacroLines(entry.kind)
        if #lines > 0 then
            if (kind == "C" or kind == "S") and W.WouldTry(lines, facts, name, now) then
                local fresh = {}
                for _, line in ipairs(lines) do
                    local action = W.LineAction(line.args, facts)
                    if line.kind == "castsequence" and action and not moved[action] then fresh[#fresh + 1] = line; moved[action] = true end
                end
                W.SequenceCast(fresh, facts, name, kind, now)
            end
            W.SequencePressed(lines, facts, now)
        end
    end
end

-- Whether a press of these lines would try the spell (as its global-cooldown try or any off-GCD line).
function W.WouldTry(lines, facts, name, now)
    local gcd = W.MacroNext(lines, facts, function() return true end, now)
    if gcd == name then return true end
    for _, line in ipairs(lines) do
        local action = W.LineAction(line.args, facts)
        local spell = action
        if action and line.kind == "castsequence" then spell = W.SequenceNext(action, now) end
        if spell == name and S.OFF_GCD[name] then return true end
    end
    return false
end

function W.FightCount() return #S.DB().fights end
function W.ClearLog() S.DB().fights = {}; S.DB().macros = {} end

local logEvents = CreateFrame("Frame")
S.Listen(logEvents, { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SUCCEEDED",
    "UI_ERROR_MESSAGE", "PLAYER_DEAD", "PLAYER_TARGET_CHANGED",
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" })
logEvents:SetScript("OnEvent", W.Guard(L["fight log"], function(_, event, a, b, c, ...)
    S.CountEvent(event)
    -- No combat log: Forever forbids addons to register it, and trying shows the game's "blocked from an
    -- action" popup (user, 2026-11-13). W.CombatLog stays for clients that allow it.
    if event == "PLAYER_REGEN_DISABLED" then W.FightStart()
    elseif event == "PLAYER_REGEN_ENABLED" then W.FightEnd(); W.recent = {}; W.SequenceCombatEnded()
    elseif event == "PLAYER_DEAD" then W.LogDied()
    elseif event == "PLAYER_TARGET_CHANGED" then AddEnemy("target")
    elseif event == "UI_ERROR_MESSAGE" then
        local message = type(a) == "string" and a or b -- (type, message) or (message)
        W.LogError(message)
        W.LogTry("E", message and tostring(S.Plain(message) or "?"))
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and a == "player" then
        local name = c and S.SpellName(c) -- (unit, castGUID, spellID)
        if not name and type(b) == "string" and not string.find(b, "-", 1, true) then name = b end -- old (unit, spellName)
        W.LogCast(name)
        W.LogTry("C", name)
        W.FollowTry("C", name)
    elseif event == "UNIT_SPELLCAST_SENT" and a == "player" then
        local spellID = ...  -- (unit, target, castGUID, spellID): a, b, c are the first three
        local name = spellID and S.SpellName(spellID) or tostring(c)
        W.LogTry("S", name)
        W.FollowTry("S", name)
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" or event == "UNIT_SPELLCAST_INTERRUPTED") and a == "player" then
        local kind = event == "UNIT_SPELLCAST_FAILED" and "F" or (event == "UNIT_SPELLCAST_FAILED_QUIET" and "Q" or "I")
        W.LogTry(kind, c and S.SpellName(c) or "?") -- (unit, castGUID, spellID)
        W.FollowTry(kind)
    end
end))

-- ---- Events ----

local events = CreateFrame("Frame")
S.Listen(events, { "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
    "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "UPDATE_SHAPESHIFT_FORMS", "UNIT_AURA",
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_BONUS_ACTIONBAR",
    "PLAYER_EQUIPMENT_CHANGED", "GROUP_ROSTER_UPDATE" })
events:SetScript("OnEvent", W.Guard(L["macro events"], function(_, event, unit, updateInfo)
    if event ~= "UNIT_AURA" then S.CountEvent(event) end
    if event == "PLAYER_LOGIN" then
        -- Errors start fresh each session, so the saved file shows only the current version's.
        S.DB().debug.errors = {}
        if W.IsWarrior() then S.StartClock() end
        return
    end
    if not W.IsWarrior() then return end
    if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_SHAPESHIFT_FORM"
        or event == "UPDATE_BONUS_ACTIONBAR" then
        -- A new stance out of combat: also check where Charge works and rewrite if needed.
        if event == "UPDATE_SHAPESHIFT_FORM" and not S.Lockdown() then W.SafeUpdate() end
        W.RefreshButtons()
        return
    end
    if event == "UNIT_AURA" then
        if unit ~= "player" then return end
        pcall(W.TrackCurse, updateInfo)
        local now = GetTime()
        if W.lastAura and now - W.lastAura < 1 then return end -- buffs change often; once a second is plenty
        W.lastAura = now
    end
    if event == "PLAYER_REGEN_ENABLED" or not S.Lockdown() then
        W.SafeUpdate(); W.RefreshButtons()
        W.Guard("gear", W.TrackGear)()
    end
end))
