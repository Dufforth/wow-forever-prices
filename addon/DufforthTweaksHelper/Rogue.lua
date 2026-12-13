-- Rogue one-button macro (user, 2026-12-11: "Build them" for Rogue, Priest and Warlock). The shared work (spec, live
-- values, fitting, logging, the icon) is in ClassButton.lua; this file says what the macro is:
--   auto-attack   /startattack on every press
--   builders      one castsequence that loops: the builder N times, then the finisher (reset=target/combat, no "nil").
--                 A step only moves when its spell is cast, so a press without energy waits. The macro cannot see
--                 combo points: N comes from a simulation (R.Simulate) on the LIVE spell values and stated inputs.
--   builder       Sinister Strike, or Hemorrhage when its damage per energy is higher. Backstab only with a dagger in
--                 your main hand and a live damage per energy at least as good (no values: only for the dagger
--                 specs Assassination and Subtlety); it needs you BEHIND the target, so Alt is the builder that works
--                 from any side.
--   stealth       one line that only runs while you are already stealthed ([stealth]): Ambush (dagger, behind) or
--                 Cheap Shot. The macro never enters stealth.
--   Slice and Dice only when R.Simulate shows it pays at the stated fight length (it does not in a ten second fight).
--   keys          Shift = the finisher now (the icon shows combo points when the game lets it read them).
-- On their own keys: Stealth, Vanish, Gouge, Kick, Evasion, Sap, Kidney Shot, Blind, poisons. NOT tuned from fight
-- logs: none exist; fights are logged with the spec, the combo points and the energy when readable.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local K = DufforthTweaksHelperClassButton
local R = {}
DufforthTweaksHelperRogue = R

R.BUILDERS = { "Sinister Strike", "Hemorrhage" } -- work from any side
R.BACKSTAB = "Backstab"
R.FINISHER = "Eviscerate"
R.SND = "Slice and Dice"
R.ALL = { "Sinister Strike", "Hemorrhage", "Backstab", "Eviscerate", "Slice and Dice", "Ambush", "Cheap Shot" }
R.DAGGER_SPECS = { assassination = true, subtlety = true }
R.SND_MIN_GAIN = 1.08 -- Slice and Dice must add 8% or more damage in the fight
-- STATED INPUTS of the simulation (estimates, not Forever data; the spell numbers themselves are read live):
R.INPUT = { energy = 100, regen = 10, gcd = 1.0, maxPoints = 5, builderCost = 45, finisherCost = 35, sndCost = 25,
    sndBase = 6, sndPerPoint = 3, sndSpeed = 0.3 }

local function PerEnergy(v) return v and v.cost and v.cost > 0 and v.avg / v.cost or nil end

-- A fight of `seconds` with `n` builders before the finisher. opts: { builder = damage, builderCost, finisher = damage
-- at ONE point (the finisher is taken to grow with the points: an estimate), finisherCost, swing = auto-attack
-- damage per second, snd = true to make the first finisher Slice and Dice }. Returns the damage done and the number
-- of finishers cast.
function R.Simulate(n, seconds, opts)
    local I = R.INPUT
    local t, energy, points, damage, finishers = 0, I.energy, 0, 0, 0
    local sndUntil, sndOn = 0, opts.snd and true or false
    local swing = opts.swing or 0
    local function advance(dt)
        local from = t
        t = math.min(seconds, t + dt)
        energy = math.min(100, energy + I.regen * (t - from))
        local gap = t - from
        damage = damage + swing * gap
        local boosted = math.max(0, math.min(t, sndUntil) - from)
        damage = damage + swing * I.sndSpeed * boosted
    end
    while t < seconds do
        local finisher = points >= n
        local cost = finisher and ((sndOn and opts.sndCost) or opts.finisherCost) or opts.builderCost
        if energy < cost then advance((cost - energy) / I.regen) end
        if t >= seconds then break end
        energy = energy - cost
        if finisher then
            if sndOn then
                sndUntil = t + I.sndBase + I.sndPerPoint * points
                sndOn = false
            else
                damage = damage + opts.finisher * points
                finishers = finishers + 1
            end
            points = 0
        else
            damage = damage + opts.builder
            points = math.min(I.maxPoints, points + 1)
        end
        advance(I.gcd)
    end
    return damage, finishers
end

-- The number of builders (1 to 5) that does the most damage in the fight; ties go to the larger number.
function R.BestN(seconds, opts)
    local best, bestDamage, all = nil, -1, {}
    for n = 1, R.INPUT.maxPoints do
        local d = R.Simulate(n, seconds, opts)
        all[n] = d
        if d >= bestDamage - 1e-9 then best, bestDamage = n, d end
    end
    return best, bestDamage, all
end

-- Slice and Dice pays when it adds R.SND_MIN_GAIN or more over the best plan without it. Returns pays, ratio, with.
function R.SndPays(seconds, opts)
    local _, plain = R.BestN(seconds, opts)
    local withOpts = {}
    for k, v in pairs(opts) do withOpts[k] = v end
    withOpts.snd = true
    local _, with = R.BestN(seconds, withOpts)
    local ratio = with / math.max(plain, 1)
    return ratio >= R.SND_MIN_GAIN, ratio, with, plain
end

-- ctx: { known, spec, dagger (true/false/nil), seconds, values (optional), swing (optional damage per second) }.
function R.Build(ctx)
    local known = ctx.known
    local values = ctx.values or K.Values(known, R.ALL)
    local seconds = ctx.seconds or K.FIGHT_SECONDS
    local I = R.INPUT
    -- The builder that works from any side: the best damage per energy of the ones you know (Sinister Strike without values).
    local any
    for _, name in ipairs(R.BUILDERS) do
        if known[name] then
            if not any then any = name
            elseif PerEnergy(values[name]) and PerEnergy(values[any]) and PerEnergy(values[name]) > PerEnergy(values[any]) then any = name end
        end
    end
    if not any then return nil end
    local builder, backstab = any, false
    if known[R.BACKSTAB] and ctx.dagger == true then
        local bs, ref = PerEnergy(values[R.BACKSTAB]), PerEnergy(values[any])
        if (bs and ref and bs >= ref) or ((not bs or not ref) and R.DAGGER_SPECS[ctx.spec or ""]) then builder, backstab = R.BACKSTAB, true end
    end
    local finisher = known[R.FINISHER] and R.FINISHER or nil
    local info = { builder = builder, backstab = backstab, alt = backstab and any or nil, finisher = finisher, seconds = seconds }
    -- Opener while stealthed: Ambush (behind, dagger) or Cheap Shot (any side). Nothing when neither is known.
    if known["Ambush"] and ctx.dagger == true then info.opener = "Ambush"
    elseif known["Cheap Shot"] then info.opener = "Cheap Shot" end
    if info.opener == "Ambush" then info.alt = info.alt or any end
    -- Builders before the finisher, and Slice and Dice, from the live numbers.
    local n = 3
    if finisher then
        local b, f = values[builder], values[finisher]
        if b and f then
            local opts = { builder = b.avg, builderCost = b.cost > 0 and b.cost or I.builderCost, finisher = f.avg,
                finisherCost = f.cost > 0 and f.cost or I.finisherCost, swing = ctx.swing or 0, sndCost = I.sndCost }
            local best, damage, all = R.BestN(seconds, opts)
            n = best
            info.sim = { n = n, damage = damage, all = all }
            if known[R.SND] and ctx.swing then
                local pays, ratio = R.SndPays(seconds, opts)
                info.snd, info.sndRatio = pays, ratio
            end
        else
            info.simUnread = true
        end
    end
    info.n = n
    local function build(skip)
        local lines = {}
        if not skip.tooltip then lines[#lines + 1] = "#showtooltip" end
        lines[#lines + 1] = "/startattack [harm,nodead]"
        local keys = {}
        if finisher and not skip.shift then keys[#keys + 1] = { "mod:shift", finisher } end
        if info.alt and not skip.alt then keys[#keys + 1] = { "mod:alt", info.alt } end
        local line = K.CastLine(keys)
        if line then lines[#lines + 1] = line end
        if info.opener and not skip.opener then lines[#lines + 1] = "/cast [stealth,harm,nodead] " .. info.opener end
        local list = {}
        for _ = 1, n do list[#list + 1] = builder end
        if finisher then
            if info.snd and not skip.snd then
                local first = {}
                for _, name in ipairs(list) do first[#first + 1] = name end
                first[#first + 1] = R.SND
                lines[#lines + 1] = K.Sequence("harm,nodead", first, false)
            end
            list[#list + 1] = finisher
            lines[#lines + 1] = K.Sequence("harm,nodead", list, true)
        else
            lines[#lines + 1] = "/cast [harm,nodead] " .. builder
        end
        return lines, info
    end
    local attempts = { {}, { tooltip = true }, { tooltip = true, snd = true }, { tooltip = true, snd = true, alt = true },
        { tooltip = true, snd = true, alt = true, opener = true }, { tooltip = true, snd = true, alt = true, opener = true, shift = true } }
    if info.snd then -- Slice and Dice pays here: the keys and the opener go before it does
        attempts = { {}, { tooltip = true }, { tooltip = true, opener = true }, { tooltip = true, opener = true, alt = true },
            { tooltip = true, opener = true, alt = true, shift = true }, { tooltip = true, snd = true, alt = true },
            { tooltip = true, snd = true, alt = true, opener = true }, { tooltip = true, snd = true, alt = true, opener = true, shift = true } }
    end
    return K.Fit(build, attempts)
end

function R.Describe(info)
    local parts = {}
    if info.finisher then
        parts[#parts + 1] = string.format(L["%s %d times, then %s, again and again"], L[info.builder], info.n, L[info.finisher])
    else
        parts[#parts + 1] = string.format(L["%s on every press"], L[info.builder])
    end
    if info.snd then parts[#parts + 1] = L[R.SND] .. " " .. L["once, first"] end
    local text = table.concat(parts, "; ") .. "."
    if info.opener then text = text .. " " .. string.format(L["Only if you are already stealthed, the first press opens with %s."], L[info.opener]) end
    local keys = {}
    if info.finisher then keys[#keys + 1] = string.format(L["Shift: %s now."], L[info.finisher]) end
    if info.alt then keys[#keys + 1] = string.format(L["Alt: %s (works from any side)."], L[info.alt]) end
    if info.backstab or info.opener == "Ambush" then text = text .. " " .. L["Backstab and Ambush only work from behind the target: hold Alt when you are in front."] end
    if info.sim then text = text .. " " .. L["The number of builders comes from a simulation with stated inputs (estimates)."] end
    return text .. (#keys > 0 and ("\n" .. table.concat(keys, " ")) or "")
end

R.OWN_KEYS = function() return L["On their own keys: Stealth, Vanish, Gouge, Kick, Evasion, Sap, Kidney Shot, Blind and poisons. The macro never enters stealth."] end

R.help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: it builds combo points with your builder and spends them with the finisher, again and again. Hold |cffffd100Shift|r to finish now. If your builder is Backstab and you are in front of the target, hold |cffffd100Alt|r. Gouge, Kick, Evasion and stealth stay on their own keys."]

-- ---- What the icon and the log can read: combo points and energy (only when the game does not hide them) ----
function R.ComboPoints()
    if not GetComboPoints then return nil end
    local ok, v = pcall(GetComboPoints, "player", "target")
    v = ok and W.Plain(v) or nil
    return type(v) == "number" and v or nil
end

function R.Energy()
    if not UnitPower then return nil end
    local ok, v = pcall(UnitPower, "player", 3)
    v = ok and W.Plain(v) or nil
    return type(v) == "number" and v or nil
end

function R.CastExtra()
    local cp, energy = R.ComboPoints(), R.Energy()
    return string.format("cp%d e%d", cp or -1, energy or -1)
end

function R.Notes(obj, spell)
    local info = obj.state.info
    local notes = {}
    local cp = R.ComboPoints()
    if cp then notes[#notes + 1] = string.format(L["Combo points: %d"], cp) end
    if info and spell and (spell == R.BACKSTAB or spell == "Ambush") then notes[#notes + 1] = L["Needs you behind the target: hold Alt if not"] end
    return table.concat(notes, "\n")
end

R.object = K.New({
    token = "ROGUE", key = "rogue", class = "ROGUE", build = R.Build, describe = R.Describe, ownKeys = R.OWN_KEYS,
    help = R.help, notes = R.Notes, castExtra = R.CastExtra,
})
