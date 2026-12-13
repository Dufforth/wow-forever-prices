-- Druid one-button macro for the Balance spec (user, 2026-12-11: "where is the 1 button macro for balance druid").
-- Druid.lua writes the Feral macro; when the shared spec (Gear / Grind spec buttons, or Auto from talents) is
-- Balance, D.Update asks this file for the macro instead. Every other choice keeps the Feral macro as it was.
--
-- The macro (caster form or Moonkin Form, never switches form, only spells you know, 255 characters):
--   pull    the long cast (Starfire, else Wrath) once per target
--   dots    Moonfire, then Insect Swarm, once per target (reset=target/combat, "nil" ends the sequence)
--   filler  Wrath or Starfire, chosen when the macro is written from the LIVE spell values of this client
--           (SpellCalcLive: damage per second of cast and damage per mana), never from remembered numbers.
-- Re-applying the dots when they end is chosen by a comparison (B.RefreshEvery, simulated in
-- tests/addon/druid_balance_sim.py) on the same live values; with no values the macro applies them once.
--
-- NOT tuned from fight logs: the logs hold no Balance fight yet. Fights record the spec so a later review can.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local B = {}
DufforthTweaksHelperDruidBalance = B

local MACRO_LIMIT = 255
local GCD = 1.5
local DPS_LEAD_KEEP = 0.75 -- the faster filler is only taken when its damage per mana is at least this share of the other's
local REFRESH_GAIN = 1.08 -- re-applying must beat the plain filler by 8% (the simulated fights gain about 5 points less than the steady rate) damage per second, and not waste mana
local REFRESH_MANA = 0.9 -- ... with damage per mana at least this share of the filler's
local MAX_FILLERS = 8
B.PULL = { "Starfire", "Wrath" } -- the longest cast you know opens the fight
B.DOTS = { "Moonfire", "Insect Swarm" }
B.FILLERS = { "Wrath", "Starfire" }

-- Is the shared spec Balance (your choice, or Auto from talents)?
function B.Wanted()
    local GS = DufforthTweaksHelperGearSpec
    if not (GS and GS.Current) then return false end
    local ok, spec = pcall(GS.Current, "DRUID")
    return ok and spec ~= nil and spec.key == "balance"
end

-- ---- Live spell values (read from the game by SpellCalcLive) ----
-- name -> { avg, perSecond, perMana, cost, castTime, dot, hit, duration } for the spells you know; {} when unreadable.
function B.Values(known)
    local out = {}
    local C = DufforthTweaksHelperSpellCalc
    if not (C and C.Value and C_Spell and C_Spell.GetSpellInfo) then return out end
    local function read(name)
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        local id = ok and type(info) == "table" and info.spellID or nil
        local okv, v = pcall(C.Value, id)
        if okv and type(v) == "table" and type(v.avg) == "number" then
            out[name] = { avg = v.avg, perSecond = v.perSecond, perMana = v.perMana, cost = v.cost or 0, castTime = v.castTime or 0,
                dot = v.dot or 0, hit = v.hit or 0, duration = v.info and v.info.duration or nil }
        end
    end
    for _, list in ipairs({ B.FILLERS, B.DOTS }) do
        for _, name in ipairs(list) do if known[name] then read(name) end end
    end
    return out
end

-- ---- The filler: Wrath or Starfire ----
-- Returns the spell and how it was chosen: "only" (one known), "both" (it wins damage per second AND per mana),
-- "dps" (faster, and its damage per mana is at least 75% of the other's), "mana" (the other is much cheaper per damage),
-- "default" (no readable values for both: Wrath, as the macro always had).
function B.Filler(known, values)
    local have = {}
    for _, name in ipairs(B.FILLERS) do if known[name] then have[#have + 1] = name end end
    if #have == 0 then return nil end
    if #have == 1 then return have[1], "only" end
    local a, b = values[have[1]], values[have[2]]
    if not (a and b and a.perSecond and b.perSecond and a.perMana and b.perMana) then return "Wrath", "default" end
    local fast, slow = have[1], have[2]
    if b.perSecond > a.perSecond then fast, slow = have[2], have[1] end
    local f, s = values[fast], values[slow]
    if f.perMana >= s.perMana then return fast, "both" end
    if f.perMana >= s.perMana * DPS_LEAD_KEEP then return fast, "dps" end
    return slow, "mana"
end

-- ---- Re-applying the damage over time when it ends ----
-- dots: { { avg, hit, dot, duration, cost, castTime } } (each is cast on a global cooldown), filler: same shape.
-- One cycle = the dots, then k fillers, then the dots again. A dot cast again before it ends loses the unused part,
-- so its damage in the cycle is hit + dot x min(1, cycle time / duration). Returns the best k and the numbers, or
-- nil when the plain filler is as good (not worth the global cooldowns, or too poor per mana).
function B.CycleRate(dots, filler, k)
    local time, damage, mana, shortest = 0, 0, 0, nil
    for _, d in ipairs(dots) do
        time = time + math.max(d.castTime or 0, GCD)
        mana = mana + (d.cost or 0)
        shortest = math.min(shortest or math.huge, d.duration or 0)
    end
    local cast = math.max(filler.castTime or 0, GCD)
    time = time + k * cast
    mana = mana + k * (filler.cost or 0)
    local live = shortest and shortest > 0 and math.min(1, time / shortest) or 1
    for _, d in ipairs(dots) do damage = damage + (d.hit or 0) + (d.dot or 0) * live end
    damage = damage + k * filler.avg
    return damage / time, damage / math.max(mana, 1), time, damage
end

function B.RefreshEvery(dots, filler)
    if #dots == 0 or not filler or not filler.avg then return nil end
    local plain = filler.avg / math.max(filler.castTime or 0, GCD)
    local best, bestRate
    for k = 0, MAX_FILLERS do
        local rate, perMana = B.CycleRate(dots, filler, k)
        if rate > plain * REFRESH_GAIN and (not filler.perMana or perMana >= filler.perMana * REFRESH_MANA)
            and (not bestRate or rate > bestRate) then
            best, bestRate = k, rate
        end
    end
    return best, bestRate and bestRate / plain or nil
end

-- A fight of `seconds` with the plan, step by step on the global cooldown (cross-check for the comparison above).
-- plan = { dotsOnce = bool, every = k or nil }. Returns damage, mana. Damage over time counts for the time it runs.
function B.Simulate(dots, filler, plan, seconds)
    local t, damage, mana = 0, 0, 0
    local expires = {}
    local fillers = 0
    local function cast(spell, time)
        damage = damage + (spell.hit or spell.avg or 0)
        mana = mana + (spell.cost or 0)
        t = t + time
    end
    local function applyDots()
        for i, d in ipairs(dots) do
            local start = t
            cast(d, math.max(d.castTime or 0, GCD))
            local old = expires[i]
            if old and old > start then damage = damage - (d.dot or 0) * (old - start) / (d.duration or 1) end -- the unused part is lost
            expires[i] = start + (d.duration or 0)
            damage = damage + (d.dot or 0)
        end
    end
    applyDots()
    while t < seconds do
        if plan.every and fillers >= plan.every then
            applyDots(); fillers = 0
        else
            damage = damage + filler.avg
            mana = mana + (filler.cost or 0)
            t = t + math.max(filler.castTime or 0, GCD)
            fillers = fillers + 1
        end
    end
    -- The part of a dot that has not run when the fight ends is not damage dealt.
    for i, d in ipairs(dots) do
        if expires[i] and expires[i] > seconds then damage = damage - (d.dot or 0) * (expires[i] - seconds) / (d.duration or 1) end
    end
    return damage, mana
end

-- ---- Building the macro (pure) ----
-- known: { [spell] = true }, numbers: form key -> stance number (moonkin counts as the caster form).
-- options.values: B.Values result, options.refresh: false to forbid re-applying. Returns lines, info or nil when
-- neither Wrath nor Starfire is known.
local function Condition(numbers)
    local c = "[harm,nodead,noform]"
    if numbers.moonkin then c = c .. "[harm,nodead,form:" .. numbers.moonkin .. "]" end
    return c
end

function B.Lines(known, numbers, options)
    options = options or {}
    local values = options.values or {}
    local filler, how = B.Filler(known, values)
    if not filler then return nil end
    local skip = options.skip or {}
    local pull
    for _, name in ipairs(B.PULL) do if known[name] and not skip[name] then pull = name; break end end
    local dots, dotNames = {}, {}
    for _, name in ipairs(B.DOTS) do
        if known[name] and not skip[name] then dotNames[#dotNames + 1] = name; if values[name] then dots[#dots + 1] = values[name] end end
    end
    local cond = Condition(numbers)
    local info = { filler = filler, how = how, pull = pull, dots = dotNames }
    local lines = { "/startattack" }
    local k
    if options.refresh ~= false and #dotNames > 0 and #dots == #dotNames and values[filler] then
        k = B.RefreshEvery(dots, values[filler])
        if options.maxFillers and k and k > options.maxFillers then k = options.maxFillers end
    end
    info.every = k
    local once = "/castsequence " .. cond .. " reset=target/combat "
    if k then
        if pull then lines[#lines + 1] = once .. pull .. ",nil" end
        local seq = {}
        for _, name in ipairs(dotNames) do seq[#seq + 1] = name end
        for _ = 1, k do seq[#seq + 1] = filler end
        lines[#lines + 1] = once .. table.concat(seq, ",")
    else
        local seq = {}
        if pull then seq[#seq + 1] = pull end
        for _, name in ipairs(dotNames) do seq[#seq + 1] = name end
        if #seq > 0 then lines[#lines + 1] = once .. table.concat(seq, ",") .. ",nil" end
        lines[#lines + 1] = "/cast " .. cond .. " " .. filler
    end
    return lines, info
end

-- The first version that fits in 255 characters: fewer fillers between re-applications, then once per target,
-- then without Insect Swarm, then without the separate pull.
function B.Fit(known, numbers, options)
    options = options or {}
    local attempts = {
        { }, { maxFillers = 4 }, { maxFillers = 2 }, { refresh = false },
        { refresh = false, skip = { ["Insect Swarm"] = true } },
        { refresh = false, skip = { ["Insect Swarm"] = true, Starfire = known.Wrath and true or nil } },
    }
    local lines, info, dropped
    for _, a in ipairs(attempts) do
        local o = { values = options.values, refresh = a.refresh, maxFillers = a.maxFillers, skip = a.skip }
        lines, info = B.Lines(known, numbers, o)
        if not lines then return nil end
        if #table.concat(lines, "\n") <= MACRO_LIMIT then
            dropped = {}
            for name in pairs(a.skip or {}) do if known[name] and name ~= info.filler then dropped[#dropped + 1] = name end end
            table.sort(dropped)
            return lines, dropped, info
        end
    end
    while #lines > 1 and #table.concat(lines, "\n") > MACRO_LIMIT do table.remove(lines) end
    return lines, {}, info
end

-- A new target starts the "reset=target" sequences over (the shared copy of each step lives in Warrior.sequences).
function B.TargetChanged()
    local W = DufforthTweaksHelperWarrior
    for text, entry in pairs(W and W.sequences or {}) do
        local reset = string.match(text, "reset=(%S+)")
        if reset and string.find(reset, "target", 1, true) then entry.index = 1 end
    end
end

-- One plain sentence about how the macro was built, for the button's preview.
function B.Describe(info)
    if not info then return "" end
    local parts = {}
    if info.pull then parts[#parts + 1] = string.format(L["pull with %s"], L[info.pull]) end
    if #info.dots > 0 then
        local names = {}
        for i, n in ipairs(info.dots) do names[i] = L[n] end
        parts[#parts + 1] = string.format(L["then %s once per target"], table.concat(names, " + "))
    end
    parts[#parts + 1] = string.format(L["filler %s"], L[info.filler])
    local how = ({ both = L["(better damage per second and per mana)"], dps = L["(more damage per second, similar per mana)"],
        mana = L["(much better damage per mana)"], only = "", default = L["(spell values not readable yet: Wrath)"] })[info.how] or ""
    local text = table.concat(parts, ", ") .. (how ~= "" and (" " .. how) or "") .. "."
    if info.every then text = text .. " " .. string.format(L["The dots are cast again after every %d fillers."], info.every) end
    return text
end
