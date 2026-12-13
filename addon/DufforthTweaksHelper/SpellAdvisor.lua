-- Next spell for any class, the choice only (no frames): the most efficient spell you can cast now, from the values
-- under your action bar buttons (user, 2026-12-06: "recommend the spell that is most efficient like best mana value
-- and dmg to avoid overkill or overhealing ... recommend healing after a fight, not during the fight ... for all
-- class"). It only recommends; it never casts. SpellAdvisorUI.lua shows it and keeps the log.
-- Rules:
--   Damage: the fastest damage while your mana is 40% or more; below that, the most damage per mana. The target's
--   health is hidden in a fight, so there is no "this kills it" pick; HealthHint.lua draws a finisher icon from the
--   game's own health percent instead.
--   Heals: never in a fight. After a fight, with health missing, the heal with the most health per mana that doesn't
--   overheal. Spells only: never eat, drink or an item.
local A = {}
DufforthTweaksHelperSpellAdvisor = A
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.SpellAdvisor = A

A.HEAL_FROM = 0.15        -- heal when at least this much health is missing
A.OVERHEAL_OK = 1.1       -- a heal up to 10% over the missing health counts as fitting

local function Affordable(c, mana)
    return c.ready ~= false and (c.avg or 0) > 0 and (c.cost or 0) <= (mana or math.huge)
end

-- Spells known to be ready beat those whose cooldown is hidden (ready == nil); with none known, the hidden ones stay.
local function KnownReadyFirst(list)
    local known = {}
    for _, c in ipairs(list) do if c.ready == true then known[#known + 1] = c end end
    return #known > 0 and known or list
end

local function Better(a, b, key)
    if not b then return true end
    local x, y = a[key] or math.huge, b[key] or math.huge
    if x ~= y then return x > y end
    return (a.avg or 0) > (b.avg or 0)
end

-- cands: { name, kind, avg, cost, castTime, perMana, perSecond, ready, mana = cost is mana }
-- ctx:   { mana, manaMax }
-- Returns the candidate and why: "fast" or "mana".
function A.ChooseDamage(cands, ctx)
    ctx = ctx or {}
    local usable = {}
    for _, c in ipairs(cands or {}) do
        if c.kind == "damage" and Affordable(c, c.mana ~= false and ctx.mana or nil) then usable[#usable + 1] = c end
    end
    if #usable == 0 then return nil, "none" end
    usable = KnownReadyFirst(usable)
    local fast, thrifty
    for _, c in ipairs(usable) do
        if Better(c, fast, "perSecond") then fast = c end
        if Better(c, thrifty, "perMana") then thrifty = c end
    end
    local mana, manaMax = ctx.mana, ctx.manaMax
    if not mana or not fast.cost or fast.cost <= 0 or fast.mana == false then return fast, "fast" end
    if not manaMax or manaMax <= 0 or mana / manaMax >= 0.4 then return fast, "fast" end
    return thrifty, "mana"
end

-- ctx: { inCombat, health, healthMax, mana (nil = unknown) }
-- Returns a heal spell and why ("heal"), or nil and why. Spells only: never eat, drink or an item (user, 2026-12-08:
-- "i dont want to recomend use items only spells that fit like use this heal since you will not over heal spending
-- much mana"). A heal fits when it doesn't overheal (up to 10% over); among those, the most health per mana. When
-- every heal would overheal, nothing is suggested.
function A.ChooseHeal(cands, ctx)
    ctx = ctx or {}
    if ctx.inCombat then return nil, "combat" end
    local max = ctx.healthMax or 0
    local missing = max - (ctx.health or max)
    if max <= 0 or missing < max * A.HEAL_FROM then return nil, "none" end
    local fit
    for _, c in ipairs(cands or {}) do
        if c.kind == "heal" and Affordable(c, ctx.mana) and c.avg <= missing * A.OVERHEAL_OK
            and Better(c, fit, "perMana") then
            fit = c
        end
    end
    if not fit then return nil, "overheal" end
    return fit, "heal"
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
-- expected = the value the addon shows for that spell at cast time (summed per spell, compared after the fight
-- with what the game's damage meter says the spell really did).
function A.LogCast(spell, now, expected)
    if not fight or not spell then return end
    fight.total = fight.total + 1
    fight.casts[spell] = (fight.casts[spell] or 0) + 1
    fight.exp = fight.exp or {}
    if expected then fight.exp[spell] = (fight.exp[spell] or 0) + expected end
    if spell == fight.lastRec then fight.followed = fight.followed + 1 end
end

-- damage = { [spell] = total damage this fight } from the game's meter (nil when unreadable); melee = your weapon's
-- average hit at the time, kept so a strike's formula can be checked against your own weapon later.
function A.LogEnd(now, at, damage, melee)
    if not fight then return nil end
    local f = fight
    fight = nil
    if f.total == 0 and not next(f.recs) then return nil end
    local entry = { at = at or 0, seconds = math.floor((now or f.start) - f.start + 0.5), recs = f.recs,
        casts = f.casts, followed = f.followed, total = f.total, melee = melee and math.floor(melee + 0.5) or nil }
    local fights = A.LogDB(f.key).fights
    fights[#fights + 1] = entry
    while #fights > A.FIGHTS_KEPT do table.remove(fights, 1) end
    A.AddSeen(f.key, f.casts, f.exp or {}, damage)
    return entry
end

-- ---- Seen in your fights: real damage per cast against the shown value, per spell ----
-- DufforthTweaksHelperDB.spellAdvisor[key].seen[spell] = { n = casts, d = damage, x = expected sum }. Halved when
-- n passes SEEN_CAP, so it follows your current gear.
A.SEEN_CAP = 200
function A.AddSeen(key, casts, exp, damage)
    if type(damage) ~= "table" then return end
    local db = A.LogDB(key)
    db.seen = db.seen or {}
    for spell, n in pairs(casts) do
        local d = tonumber(damage[spell])
        if d and n > 0 and exp[spell] then
            local s = db.seen[spell] or { n = 0, d = 0, x = 0 }
            s.n, s.d, s.x = s.n + n, s.d + d, s.x + exp[spell]
            if s.n > A.SEEN_CAP then s.n, s.d, s.x = s.n / 2, s.d / 2, s.x / 2 end
            db.seen[spell] = s
        end
    end
end

-- { real per cast, shown per cast, casts } for a spell, or nil.
function A.Seen(key, spell)
    local db = DufforthTweaksHelperDB and DufforthTweaksHelperDB.spellAdvisor and DufforthTweaksHelperDB.spellAdvisor[key]
    local s = db and db.seen and db.seen[spell]
    if not s or s.n < 1 then return nil end
    return s.d / s.n, s.x / s.n, math.floor(s.n + 0.5)
end

-- ---- Advice log: every suggestion and what happened (ring buffer, last EVENTS_KEPT rows per character) ----
-- DufforthTweaksHelperDB.spellAdvisor[key].events, one row per change of suggestion:
--   damage (k = "D"): t = seconds into the fight, s = suggested spell, v = its shown value, w = why ("button",
--     "fast", "mana", "alert"), c = what you cast next. (Older rows also have p, e, how, o, kd: target health data.)
--   heal (k = "H"): t = seconds after the fight, m = missing health, s = suggested heal, v = its shown heal,
--     c = what you cast, f = 1 when it was the suggested heal, h = health it really restored, o = overheal
--     (shown heal - missing health, when it filled you up).
A.EVENTS_KEPT = 600
local last -- the newest row, to attach what you cast

function A.LogEvents(key)
    local db = A.LogDB(key)
    db.events = db.events or {}
    return db.events
end

function A.LogSuggest(key, row)
    if not key or not row or not row.s then return nil end
    if last and last.k == row.k and last.s == row.s and last.w == row.w and not last.c then return last end
    local events = A.LogEvents(key)
    events[#events + 1] = row
    while #events > A.EVENTS_KEPT do table.remove(events, 1) end
    last = row
    return row
end

-- The cast after a suggestion. Returns the row it was attached to.
function A.LogSuggestCast(spell)
    if not last or last.c or not spell then return nil end
    last.c = spell
    if last.k == "H" then last.f = spell == last.s and 1 or 0 end
    return last
end

function A.LastEvent() return last end
function A.ForgetLastEvent() last = nil end
