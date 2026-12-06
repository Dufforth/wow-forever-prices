-- Gameplay log (user, 2026-12-06: "save logs for all characters how im playing what im doing rotation kills quest
-- anything you can use to improve my gameplay"). Every character, keyed by UnitGUID, in the saved settings:
--
-- DufforthTweaksHelperDB.gameplay = { on (true), chars[guid] = { name, realm, class, level,
--   fights = ring buffer of the last GL.FIGHTS fights { n, items },
--   total = bucket, hours[hour since 1970] = bucket (the last GL.HOURS hours),
--   zones[zone] = { sec, xp, kills, deaths, lvl (level x seconds) }, spells[name] = { casts, fights, dmg, dmgCasts },
--   mobs[name] = { k, n, ttk, lvl }, deaths = ring of the last GL.DEATHS deaths, migrated = { hunter, paladin } } }
-- A bucket counts fights, won, died, kills, deaths, combat/active/idle/dead seconds, xp, quests (qa accepted, qc turned
-- in, qx abandoned), dmg and dmgSec (fights whose damage the game's meter gave), taken, capped and powerSec.
-- A fight: at, sec, lvl, zone, mob, mobLvl, enemies, result, dmg, taken, open ("A>B>C"), seq ("A,B,..."), casts,
-- times (cast times per spell), dmgBy, kills, xp, buffs (at the pull), pet, powerType, capped, err.
-- Forever closes the combat log and hides auras and power in fights, so damage comes from the game's meter after the
-- fight (W.ReadFightDamage), buffs and pet are read out of combat just before the pull, and power only when readable.
-- Never prints to chat; nothing here acts in the game. The class fight logs (Hunter, Paladin, ...) keep their
-- detailed per-cast traces for the macros; this keeps the compact summary for every class.
-- Parts: GameplayLogGame.lua (the game's API, GL.game), GameplayLogEvents.lua (class log import, events).

local GL = DufforthTweaksHelperGameplayLog or {}
DufforthTweaksHelperGameplayLog = GL
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.GameplayLog = GL

GL.FIGHTS = 60       -- fights kept per character (ring buffer)
GL.HOURS = 168       -- hourly buckets kept: 7 days
GL.DEATHS = 20       -- deaths kept per character
GL.MOBS = 150        -- mob names kept per character (fewest kills dropped)
GL.SEQ = 24          -- casts kept in a fight's sequence
GL.TIMES = 12        -- cast times kept per spell per fight
GL.IDLE_AFTER = 120  -- seconds without moving, XP, casts or quests
GL.TICK = 5          -- seconds between time samples
GL.PRE_PULL = 3      -- a cast this many seconds before combat is the opener
GL.SETTLE = 1.6      -- seconds after a fight before it is saved (the meter and the kill XP come late)

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
GL.Plain = Plain


-- ---- Saved data ----
function GL.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.gameplay = db.gameplay or {}
    local g = db.gameplay
    if g.on == nil then g.on = true end
    g.chars = g.chars or {}
    return g
end

local BUCKET = { "fights", "won", "died", "kills", "deaths", "combat", "active", "idle", "dead", "xp", "qa", "qc", "qx",
    "dmg", "dmgSec", "taken", "capped", "powerSec" }
GL.BUCKET = BUCKET

function GL.NewBucket()
    local b = {}
    for _, k in ipairs(BUCKET) do b[k] = 0 end
    return b
end

-- The character's record (made on first use).
function GL.Char(guid)
    if not guid then return nil end
    local chars = GL.DB().chars
    local c = chars[guid]
    if not c then
        c = { fights = { n = 0, items = {} }, total = GL.NewBucket(), hours = {}, zones = {}, spells = {}, mobs = {},
            deaths = { n = 0, items = {} }, migrated = {} }
        chars[guid] = c
    end
    return c
end

function GL.Current()
    local guid = GL.game.guid()
    if not guid then return nil end
    local c = GL.Char(guid)
    c.name = GL.game.name() or c.name
    c.realm = GL.game.realm() or c.realm
    c.class = GL.game.class() or c.class
    c.level = GL.game.level() or c.level
    return c, guid
end

-- ---- Ring buffer ----
function GL.Push(ring, item, size)
    ring.n = (ring.n or 0) + 1
    ring.items = ring.items or {}
    ring.items[(ring.n - 1) % size + 1] = item
end

-- Newest first.
function GL.Recent(ring, size, limit)
    local out, n = {}, ring and ring.n or 0
    local last = math.max(1, n - size + 1)
    for i = n, last, -1 do
        out[#out + 1] = ring.items[(i - 1) % size + 1]
        if limit and #out >= limit then break end
    end
    return out
end

-- ---- Counters: all time and per hour ----
function GL.Add(c, field, amount, at)
    if not amount or amount == 0 then return end
    c.total[field] = (c.total[field] or 0) + amount
    at = at or GL.game.time()
    local hour = math.floor(at / 3600)
    local nowHour = math.floor(GL.game.time() / 3600)
    if nowHour - hour >= GL.HOURS then return end
    local b = c.hours[hour]
    if not b then
        b = GL.NewBucket()
        c.hours[hour] = b
        for h in pairs(c.hours) do if nowHour - h >= GL.HOURS then c.hours[h] = nil end end
    end
    b[field] = (b[field] or 0) + amount
end

-- Sum of the buckets in the last `hours` hours (nil = all time).
function GL.Window(c, hours, now)
    if not hours then return c.total end
    local out = GL.NewBucket()
    local nowHour = math.floor((now or GL.game.time()) / 3600)
    for h, b in pairs(c.hours) do
        if nowHour - h < hours then for k, v in pairs(b) do out[k] = (out[k] or 0) + v end end
    end
    return out
end

local function Zone(c, name)
    name = name or "?"
    local z = c.zones[name]
    if not z then z = { sec = 0, xp = 0, kills = 0, deaths = 0, lvl = 0 }; c.zones[name] = z end
    return z
end
GL.Zone = Zone

-- ---- Saving one finished fight (also used to bring in the class fight logs) ----
local function Top(t)
    local best, amount = nil, 0
    for k, v in pairs(t or {}) do if type(v) == "number" and v > amount then best, amount = k, v end end
    return best, amount
end
GL.Top = Top

function GL.Record(c, f)
    GL.Push(c.fights, f, GL.FIGHTS)
    local at = f.at
    GL.Add(c, "fights", 1, at)
    GL.Add(c, f.result == "died" and "died" or "won", 1, at)
    GL.Add(c, "kills", f.kills or 0, at)
    if f.dmg and f.dmg > 0 then GL.Add(c, "dmg", f.dmg, at); GL.Add(c, "dmgSec", f.sec, at) end
    GL.Add(c, "taken", f.taken or 0, at)
    if f.powerSec then GL.Add(c, "capped", f.capped or 0, at); GL.Add(c, "powerSec", f.powerSec, at) end
    local z = Zone(c, f.zone)
    z.kills = z.kills + (f.kills or 0)
    local seen = {}
    for spell, n in pairs(f.casts or {}) do
        local s = c.spells[spell] or { casts = 0, fights = 0, dmg = 0, dmgCasts = 0 }
        c.spells[spell] = s
        s.casts, s.fights = s.casts + n, s.fights + 1
        seen[spell] = true
        local d = f.dmgBy and f.dmgBy[spell]
        if d and d > 0 then s.dmg, s.dmgCasts = s.dmg + d, s.dmgCasts + n end
    end
    -- Damage without a cast of its own (Auto Shot, melee swings, procs).
    for spell, d in pairs(f.dmgBy or {}) do
        if not seen[spell] and d > 0 then
            local s = c.spells[spell] or { casts = 0, fights = 0, dmg = 0, dmgCasts = 0 }
            c.spells[spell] = s
            s.dmg, s.fights = s.dmg + d, s.fights + 1
        end
    end
    if f.mob then
        local m = c.mobs[f.mob] or { k = 0, n = 0, ttk = 0 }
        c.mobs[f.mob] = m
        m.k, m.lvl = m.k + math.max(f.kills or 0, f.result == "won" and 1 or 0), f.mobLvl or m.lvl
        if f.result ~= "died" and (f.enemies or 1) <= 1 then m.n, m.ttk = m.n + 1, m.ttk + f.sec end
        GL.PruneMobs(c)
    end
    if f.result == "died" then
        GL.Add(c, "deaths", 1, at)
        z.deaths = z.deaths + 1
        local by = Top(f.takenBy) or f.mob
        GL.Push(c.deaths, { at = at, zone = f.zone, lvl = f.lvl, mob = f.mob, mobLvl = f.mobLvl, enemies = f.enemies,
            by = by, taken = f.taken, sec = f.sec }, GL.DEATHS)
    end
end

function GL.PruneMobs(c)
    local names = {}
    for name in pairs(c.mobs) do names[#names + 1] = name end
    if #names <= GL.MOBS then return end
    table.sort(names, function(a, b) return c.mobs[a].k > c.mobs[b].k end)
    for i = GL.MOBS + 1, #names do c.mobs[names[i]] = nil end
end

-- ---- The fight being recorded ----
local fight, pending
GL.state = { buffs = nil, pet = nil, lastActive = 0, lastTick = nil, pre = {}, turned = {} }

function GL.Fight() return fight end

function GL.FightStart()
    if not GL.DB().on or fight then return end
    local g, st = GL.game, GL.state
    local mob, mobLvl = g.target()
    local _, _, powerType = g.power()
    fight = { at = g.time(), t0 = g.now(), lvl = g.level(), zone = g.zone(), mob = mob, mobLvl = mobLvl,
        enemies = math.max(1, g.enemies() or 0), result = "won", casts = {}, seq = {}, times = {}, kills = 0, xp = 0,
        buffs = st.buffs, pet = st.pet, powerType = powerType, err = {} }
    for _, p in ipairs(st.pre) do
        if fight.t0 - p.at <= GL.PRE_PULL then GL.Cast(p.spell, p.at) end
    end
    st.pre = {}
end

function GL.Cast(spell, at)
    if not spell then return end
    local st = GL.state
    local now = GL.game.now()
    st.lastActive = now
    if not fight then
        st.pre[#st.pre + 1] = { spell = spell, at = now }
        while #st.pre > 5 do table.remove(st.pre, 1) end
        return
    end
    local t = math.max(0, (at or now) - fight.t0)
    local n = (fight.casts[spell] or 0) + 1
    fight.casts[spell] = n
    if #fight.seq < GL.SEQ then fight.seq[#fight.seq + 1] = spell end
    if n <= GL.TIMES then
        fight.times[spell] = (fight.times[spell] and fight.times[spell] .. "," or "") .. string.format("%.1f", t)
    end
end

-- Every half second in a fight: enemies and how long a capped resource sat full.
function GL.Sample(delta)
    if not fight then return end
    fight.enemies = math.max(fight.enemies, GL.game.enemies() or 0)
    local power, max, token = GL.game.power()
    if power and max and max > 0 and (token == "ENERGY" or token == "RAGE" or token == "FOCUS") then
        fight.powerSec = (fight.powerSec or 0) + delta
        if power >= max then fight.capped = (fight.capped or 0) + delta end
    end
end

function GL.Error(message)
    local f = fight or pending
    if not (f and type(message) == "string") then return end
    local m = string.lower(message)
    local kind = (m:find("mana") and "mana") or (m:find("rage") and "rage") or (m:find("energy") and "energy")
        or (m:find("range") and "range") or (m:find("not ready") and "notReady") or nil
    if kind then f.err[kind] = (f.err[kind] or 0) + 1 end
end

function GL.FightEnd()
    if not fight then return end
    local f = fight
    fight = nil
    f.sec = math.floor((GL.game.now() - f.t0) * 10 + 0.5) / 10
    f.t0 = nil
    local casts = 0
    for _, n in pairs(f.casts) do casts = casts + n end
    if casts == 0 and f.sec < 3 then return end
    if pending then GL.Finish() end
    pending = f
    GL.game.after(GL.SETTLE, function() if pending == f then GL.Finish() end end)
end

-- Saves the pending fight: the meter's damage, the kills and XP that came after combat.
function GL.Finish()
    local f = pending
    pending = nil
    if not f then return end
    GL.game.readDamage(f)
    local c = GL.Current()
    if not c then return end
    f.dmg, f.taken = Plain(f.damageTotal), Plain(f.damageTaken)
    local by = {}
    for k, v in pairs(f.spellDamage or {}) do if type(v) == "number" then by[k] = math.floor(v + 0.5) end end
    f.dmgBy = next(by) and by or nil
    f.damageTotal, f.damageTaken, f.spellDamage, f.damageSeconds = nil, nil, nil, nil
    f.open = table.concat({ f.seq[1], f.seq[2], f.seq[3] }, ">")
    f.seq = table.concat(f.seq, ",")
    if f.capped then f.capped = math.floor(f.capped * 10 + 0.5) / 10 end
    if f.powerSec then f.powerSec = math.floor(f.powerSec * 10 + 0.5) / 10 end
    if not next(f.err) then f.err = nil end
    GL.Record(c, f)
    if GL.onChange then pcall(GL.onChange) end
end

function GL.Died()
    local f = fight or pending
    if f then f.result = "died" end
    GL.state.deathAt = GL.game.now()
end

function GL.Alive()
    local st = GL.state
    if not st.deathAt or GL.game.dead() then return end
    local down = GL.game.now() - st.deathAt
    st.deathAt = nil
    local c = GL.Current()
    if not c then return end
    local last = GL.Recent(c.deaths, GL.DEATHS, 1)[1]
    if last and not last.down then last.down = math.floor(down + 0.5) end
end

-- ---- XP and quests ----
function GL.XP()
    local g, st = GL.game, GL.state
    local xp, max, level = g.xp(), g.xpMax(), g.level()
    if not xp then return end
    local gain = 0
    if st.xp then
        if level == st.level then gain = xp - st.xp
        elseif level > (st.level or level) then gain = (st.xpMax or 0) - st.xp + xp end
    end
    st.xp, st.xpMax, st.level = xp, max, level
    if gain <= 0 then return end
    st.lastActive = g.now()
    local c = GL.Current()
    if not c then return end
    GL.Add(c, "xp", gain)
    local z = Zone(c, g.zone())
    z.xp = z.xp + gain
    local f = fight or pending
    if f then f.xp = f.xp + gain end
end

-- "Bristleback dies, you gain 120 experience." -> a kill for the fight.
function GL.KillMessage(message)
    local f = fight or pending
    if not f then return end
    local Grind = DufforthTweaksHelperGrind
    local name = Grind and Grind.ParseXP and Grind.ParseXP(message) or nil
    if not name then return end
    f.kills = f.kills + 1
    f.mob = f.mob or name
end

function GL.Quest(kind, id)
    local c = GL.Current()
    if not c then return end
    local st = GL.state
    st.lastActive = GL.game.now()
    if kind == "accepted" then GL.Add(c, "qa", 1)
    elseif kind == "turned" then
        GL.Add(c, "qc", 1)
        if id then st.turned[id] = GL.game.now() end
    elseif kind == "removed" then
        -- QUEST_REMOVED comes after a turn-in too: wait a moment, then it is an abandon only if not turned in.
        GL.game.after(1, function()
            local t = id and st.turned[id]
            if t and GL.game.now() - t < 5 then return end
            local again = GL.Current()
            if again then GL.Add(again, "qx", 1) end
        end)
    end
end

-- ---- Time: zone, combat, active, idle, dead (every GL.TICK seconds) ----
function GL.Tick()
    local g, st = GL.game, GL.state
    local now = g.now()
    local delta = st.lastTick and (now - st.lastTick) or 0
    st.lastTick = now
    if not GL.DB().on then return end
    local c = GL.Current()
    if not c then return end
    local combat = g.combat()
    if not combat and not fight then
        st.buffs = table.concat(g.buffs() or {}, ",")
        st.pet = g.pet()
    end
    local x, y = g.pos()
    if x and (x ~= st.x or y ~= st.y) then st.x, st.y, st.lastActive = x, y, now end
    if delta <= 0 then return end
    delta = math.min(delta, 30) -- loading screens and alt-tab pauses
    local state
    if g.dead() then state = "dead"
    elseif combat or fight then state = "combat"
    elseif g.afk() or now - (st.lastActive or now) >= GL.IDLE_AFTER then state = "idle"
    else state = "active" end
    GL.Add(c, state, delta)
    local z = Zone(c, g.zone())
    z.sec = z.sec + delta
    z.lvl = z.lvl + delta * (g.level() or 0)
end
