-- Next spell for any class, the choice only (no frames): the most efficient spell you can cast now, from the values
-- under your action bar buttons (user, 2026-12-06: "recommend the spell that is most efficient like best mana value
-- and dmg to avoid overkill or overhealing ... recommend healing after a fight, not during the fight ... for all
-- class"). It only recommends; it never casts. SpellAdvisorUI.lua shows it and keeps the log.
-- Rules:
--   Damage: a spell that kills the target now wins, the cheapest one (no overkill). Otherwise, when your mana covers
--   the casts the target still needs, the fastest damage; when it doesn't, the most damage per mana.
--   Heals: never in a fight. After a fight, with health missing, the heal with the most health per mana that doesn't
--   overheal (or the smallest one if all do); eat instead when there's no heal, it would cost most of your mana, or
--   you are low on mana and it would cover less than half of what's missing.
local A = {}
DufforthTweaksHelperSpellAdvisor = A
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.SpellAdvisor = A

A.HEAL_FROM = 0.15        -- heal when at least this much health is missing
A.OVERHEAL_OK = 1.1       -- a heal up to 10% over the missing health counts as fitting
A.EAT_MANA_SHARE = 0.5    -- a heal that costs more than half your mana: eat instead
A.DRINK_BELOW = 0.5       -- out of combat with full health: drink under this mana share

local function Affordable(c, mana)
    return c.ready ~= false and (c.avg or 0) > 0 and (c.cost or 0) <= (mana or math.huge)
end

local function Better(a, b, key)
    if not b then return true end
    local x, y = a[key] or math.huge, b[key] or math.huge
    if x ~= y then return x > y end
    return (a.avg or 0) > (b.avg or 0)
end

-- cands: { name, kind, avg, cost, castTime, perMana, perSecond, ready, mana = cost is mana }
-- ctx:   { targetHealth (nil = unknown), mana, manaMax }
-- Returns the candidate and why: "finish", "fast" or "mana".
function A.ChooseDamage(cands, ctx)
    ctx = ctx or {}
    local usable = {}
    for _, c in ipairs(cands or {}) do
        if c.kind == "damage" and Affordable(c, c.mana ~= false and ctx.mana or nil) then usable[#usable + 1] = c end
    end
    if #usable == 0 then return nil, "none" end
    local hp = ctx.targetHealth
    if hp and hp > 0 then
        local kill
        for _, c in ipairs(usable) do
            if c.avg >= hp then
                local better = not kill or (c.cost or 0) < (kill.cost or 0)
                    or ((c.cost or 0) == (kill.cost or 0) and (c.castTime or 0) < (kill.castTime or 0))
                    or ((c.cost or 0) == (kill.cost or 0) and (c.castTime or 0) == (kill.castTime or 0) and c.avg < kill.avg)
                if better then kill = c end
            end
        end
        if kill then return kill, "finish" end
    end
    local fast, thrifty
    for _, c in ipairs(usable) do
        if Better(c, fast, "perSecond") then fast = c end
        if Better(c, thrifty, "perMana") then thrifty = c end
    end
    local mana, manaMax = ctx.mana, ctx.manaMax
    if not mana or not fast.cost or fast.cost <= 0 or fast.mana == false then return fast, "fast" end
    local enough
    if hp and hp > 0 then
        enough = math.ceil(hp / fast.avg) * fast.cost <= mana
    else
        enough = not manaMax or manaMax <= 0 or mana / manaMax >= 0.4
    end
    if enough then return fast, "fast" end
    return thrifty, "mana"
end

-- ctx: { inCombat, health, healthMax, mana, manaMax }
-- Returns a candidate, or { eat = true } / { drink = true }, and why.
function A.ChooseHeal(cands, ctx)
    ctx = ctx or {}
    if ctx.inCombat then return nil, "combat" end
    local max = ctx.healthMax or 0
    local missing = max - (ctx.health or max)
    local manaShare = (ctx.manaMax or 0) > 0 and (ctx.mana or 0) / ctx.manaMax or 1
    if max <= 0 or missing < max * A.HEAL_FROM then
        if (ctx.manaMax or 0) > 0 and manaShare < A.DRINK_BELOW then return { drink = true }, "drink" end
        return nil, "none"
    end
    local fit, smallest
    for _, c in ipairs(cands or {}) do
        if c.kind == "heal" and Affordable(c, ctx.mana) then
            if c.avg <= missing * A.OVERHEAL_OK then
                if Better(c, fit, "perMana") then fit = c end
            elseif not smallest or c.avg < smallest.avg then
                smallest = c
            end
        end
    end
    local pick = fit or smallest
    if not pick then return { eat = true }, "eat" end
    -- Low on mana: eat when the heal costs most of what's left, or covers less than half of the missing health.
    if (pick.cost or 0) > (ctx.mana or 0) * A.EAT_MANA_SHARE and manaShare < 0.6 then return { eat = true }, "eat" end
    if manaShare < 0.3 and pick.avg < missing * 0.5 then return { eat = true }, "eat" end
    return pick, fit and "heal" or "small"
end

-- ---- Fight log: what was recommended and what you cast, per character (last 100 fights) ----
A.FIGHTS_KEPT = 100

function A.LogDB(key)
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.spellAdvisor = db.spellAdvisor or {}
    db.spellAdvisor[key] = db.spellAdvisor[key] or { fights = {} }
    return db.spellAdvisor[key]
end

local fight
function A.LogStart(key, now)
    fight = { key = key, start = now or 0, recs = {}, casts = {}, followed = 0, total = 0, lastRec = nil, lastAt = 0 }
end

function A.LogRec(spell, now)
    if not fight or not spell or spell == fight.lastRec then return end
    fight.recs[spell] = (fight.recs[spell] or 0) + 1
    fight.lastRec, fight.lastAt = spell, now or 0
end

-- A cast counts as following the advice when it is the spell recommended at that moment.
function A.LogCast(spell, now)
    if not fight or not spell then return end
    fight.total = fight.total + 1
    fight.casts[spell] = (fight.casts[spell] or 0) + 1
    if spell == fight.lastRec then fight.followed = fight.followed + 1 end
end

function A.LogEnd(now, at)
    if not fight then return nil end
    local f = fight
    fight = nil
    if f.total == 0 and not next(f.recs) then return nil end
    local entry = { at = at or 0, seconds = math.floor((now or f.start) - f.start + 0.5), recs = f.recs,
        casts = f.casts, followed = f.followed, total = f.total }
    local fights = A.LogDB(f.key).fights
    fights[#fights + 1] = entry
    while #fights > A.FIGHTS_KEPT do table.remove(fights, 1) end
    return entry
end
