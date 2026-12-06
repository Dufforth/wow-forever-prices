-- Gameplay simulation: deterministic "what if" estimates over your own logged fights (GameplayLog.lua), for the
-- advisor (GameplayAdvisor.lua) and tools/gameplay_report.py. No game calls here, so it runs outside the game too.
--
-- The model: a logged fight did D damage in T seconds and the target died, so its health was about D. A change adds
-- (or removes) damage d in the same time: damage per second becomes (D + d) / T and the time to kill T * D / (D + d).
-- Damage per cast comes from the game's damage meter per spell; a cast added replaces one cast of your filler (the
-- spell you cast most), so its gain is (damage per cast of the spell - damage per cast of the filler).

local S = DufforthTweaksHelperGameplaySim or {}
DufforthTweaksHelperGameplaySim = S
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.GameplaySim = S

S.GCD = 1.5
S.MIN_CD = 6          -- a spell whose casts are never closer than this has a cooldown
S.MAX_GAIN = 1.3      -- a damage ratio taken from other fights is capped at +30%
-- Resource sitting full: what it would have paid for (assumptions, said in the advice).
S.RESOURCE = { ENERGY = { regen = 10, cost = 40 }, RAGE = { regen = 3, cost = 15 }, FOCUS = { regen = 5, cost = 25 } }

-- A fight the damage model can use: damage known, long enough, the target died.
function S.Usable(f)
    return type(f.dmg) == "number" and f.dmg > 0 and (f.sec or 0) >= 3 and f.result ~= "died"
end

function S.Times(f, spell)
    local out = {}
    local text = f.times and f.times[spell]
    if not text then return out end
    for t in string.gmatch(text, "[^,]+") do out[#out + 1] = tonumber(t) end
    return out
end

-- Per spell over these fights: casts, fights with it, damage and the casts in fights whose damage is known.
function S.SpellStats(fights, allTime)
    local stats = {}
    local function Get(spell)
        local s = stats[spell]
        if not s then s = { casts = 0, fights = 0, dmg = 0, dmgCasts = 0 }; stats[spell] = s end
        return s
    end
    for _, f in ipairs(fights) do
        for spell, n in pairs(f.casts or {}) do
            local s = Get(spell)
            s.casts, s.fights = s.casts + n, s.fights + 1
            local d = f.dmgBy and f.dmgBy[spell]
            if d and d > 0 then s.dmg, s.dmgCasts = s.dmg + d, s.dmgCasts + n end
        end
    end
    -- All-time totals know more damage per cast (the ring buffer only keeps the last fights).
    for spell, a in pairs(allTime or {}) do
        local s = Get(spell)
        if (a.dmgCasts or 0) > s.dmgCasts then s.dmg, s.dmgCasts = a.dmg, a.dmgCasts end
        s.allCasts = a.casts
    end
    for _, s in pairs(stats) do s.perCast = s.dmgCasts > 0 and s.dmg / s.dmgCasts or nil end
    return stats
end

-- The shortest time between two casts of a spell in one fight (needs 3 gaps), rounded to half a second.
function S.Cooldown(fights, spell)
    local best, gaps = nil, 0
    for _, f in ipairs(fights) do
        local t = S.Times(f, spell)
        for i = 2, #t do
            local gap = t[i] - t[i - 1]
            gaps = gaps + 1
            if not best or gap < best then best = gap end
        end
    end
    if gaps < 3 or not best then return nil end
    return math.floor(best * 2 + 0.5) / 2
end

-- How many casts fit in T seconds with this cooldown, the first at the pull.
function S.Possible(seconds, cd)
    if not seconds or seconds < S.GCD then return 0 end
    return 1 + math.floor((seconds - S.GCD) / cd)
end

-- The spell you cast most that has damage of its own and no cooldown.
function S.Filler(stats, cooldowns)
    local best, most = nil, 0
    for spell, s in pairs(stats) do
        if s.perCast and s.casts > most and not (cooldowns and cooldowns[spell]) then best, most = spell, s.casts end
    end
    return best, best and stats[best].perCast or 0
end

-- Runs a change over the usable fights. delta(f) -> extra damage in that fight (may be negative, nil = 0).
function S.Run(fights, delta)
    local D, D2, T, n, tb, ta, count = 0, 0, 0, 0, 0, 0, 0
    for _, f in ipairs(fights) do
        if S.Usable(f) then
            local d = delta and delta(f) or 0
            local after = math.max(f.dmg + d, f.dmg * 0.5)
            count = count + 1
            D, D2, T = D + f.dmg, D2 + after, T + f.sec
            if (f.enemies or 1) <= 1 then n, tb, ta = n + 1, tb + f.sec, ta + f.sec * f.dmg / after end
        end
    end
    if count == 0 or T <= 0 then return nil end
    return { fights = count, dpsBefore = D / T, dpsAfter = D2 / T, single = n,
        ttkBefore = n > 0 and tb / n or nil, ttkAfter = n > 0 and ta / n or nil, gain = (D2 / D - 1) * 100 }
end

-- Damage per second of a set of fights (damage over time, not the average of each fight's rate).
function S.Dps(fights, keep)
    local D, T, n = 0, 0, 0
    for _, f in ipairs(fights) do
        if S.Usable(f) and (not keep or keep(f)) then D, T, n = D + f.dmg, T + f.sec, n + 1 end
    end
    return T > 0 and D / T or nil, n
end

-- The fights in `slow` brought up to the damage rate of the `fast` group (ratio capped at S.MAX_GAIN).
function S.Lift(fights, isSlow, fastDps)
    return S.Run(fights, function(f)
        if not isSlow(f) then return 0 end
        local ratio = math.min(S.MAX_GAIN, math.max(1, fastDps * f.sec / f.dmg))
        return f.dmg * (ratio - 1)
    end)
end

function S.XPRate(xp, seconds) return seconds and seconds > 0 and xp * 3600 / seconds or 0 end

-- XP per hour before and after `saved` seconds of the time are no longer lost.
function S.SaveTime(xp, seconds, saved)
    local before = S.XPRate(xp, seconds)
    local after = S.XPRate(xp, math.max(1, seconds - saved))
    return { before = before, after = after, gain = before > 0 and (after / before - 1) * 100 or 0 }
end
