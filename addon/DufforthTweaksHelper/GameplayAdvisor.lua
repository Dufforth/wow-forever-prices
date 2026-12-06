-- Gameplay advisor (user, 2026-12-06: "a button in the logs that read logs and recommendme improvements like rotations
-- or things im not doing with simulations results"). Reads one character's gameplay log (GameplayLog.lua) and returns
-- recommendations, each with its evidence (numbers from the logs) and a simulated gain (GameplayAdvisorSim.lua) over the
-- logged fights. It only suggests: it never changes macros, bars or settings (rule: don't retune rotations unless
-- asked). No game calls here, so tools/gameplay_report.py runs the same code on the saved settings.
--
-- A recommendation: { id, title, evidence = { lines }, todo, sim = { kind = "dps"|"xp", ... } or nil, note, gain }.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local A = DufforthTweaksHelperGameplayAdvisor or {}
DufforthTweaksHelperGameplayAdvisor = A
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.GameplayAdvisor = A
local GL = DufforthTweaksHelperGameplayLog
local S = DufforthTweaksHelperGameplaySim

A.MIN_FIGHTS = 8      -- fewer logged fights: no fight advice yet
A.UNDER_USED = 0.6    -- a cooldown cast less than this share of the times it was ready
A.RARE = 0.3          -- a strong spell in less than this share of fights
A.STRONG = 1.2        -- "strong": this many times the filler's damage per cast
A.ZONE_SECONDS = 900  -- a zone needs 15 minutes before its XP per hour counts
A.ZONE_SLOW = 0.7     -- slow: under 70% of your other zones at about the same level
A.IDLE_SHARE = 0.25

-- Swings and shots that cost no global cooldown: never the filler.
A.AUTO = { ["Auto Shot"] = true, ["Attack"] = true, ["Shoot"] = true, ["Melee"] = true, ["Auto Attack"] = true }
A.PET = { HUNTER = true, WARLOCK = true }
-- Cooldowns with no damage of their own, flagged only when your logs show you have them.
A.CDS = {
    WARRIOR = { "Bloodrage", "Berserker Rage", "Death Wish", "Recklessness", "Sweeping Strikes" },
    HUNTER = { "Rapid Fire", "Bestial Wrath" }, ROGUE = { "Adrenaline Rush", "Blade Flurry", "Cold Blood" },
    MAGE = { "Arcane Power", "Combustion", "Presence of Mind" }, SHAMAN = { "Elemental Mastery" },
    PRIEST = { "Inner Focus", "Power Infusion" }, DRUID = { "Tiger's Fury" }, PALADIN = {}, WARLOCK = {},
    RACIAL = { "Blood Fury", "Berserking" },
}
-- Openers to try, only when your logs show the spell: candidates, the logs decide.
A.OPENERS = {
    WARRIOR = { "Charge" }, HUNTER = { "Hunter's Mark", "Serpent Sting", "Aimed Shot" }, ROGUE = { "Cheap Shot", "Ambush", "Garrote" },
    MAGE = { "Frostbolt", "Fireball", "Pyroblast" }, PRIEST = { "Shadow Word: Pain", "Mind Blast" },
    WARLOCK = { "Immolate", "Corruption", "Curse of Agony" }, DRUID = { "Pounce", "Ravage", "Moonfire" },
    SHAMAN = { "Flame Shock", "Lightning Bolt" }, PALADIN = { "Judgement" },
}

-- ---- Formatting ----
function A.Duration(sec)
    sec = math.floor((sec or 0) + 0.5)
    if sec < 60 then return string.format(L["%d s"], sec) end
    if sec < 3600 then return string.format(L["%d min"], math.floor(sec / 60)) end
    return string.format(L["%d h %02d min"], math.floor(sec / 3600), math.floor(sec % 3600 / 60))
end

local function Int(n) return string.format("%d", math.floor((n or 0) + 0.5)) end
A.Int = Int
local function Pct(a, b) return b and b > 0 and math.floor(a * 100 / b + 0.5) or 0 end

-- ---- Context: what every rule reads ----
function A.Context(c)
    local fights = GL.Recent(c.fights, GL.FIGHTS)
    local stats = S.SpellStats(fights, c.spells)
    local cds, exclude, firstLvl = {}, {}, {}
    for spell in pairs(A.AUTO) do exclude[spell] = true end
    for spell in pairs(stats) do
        local cd = S.Cooldown(fights, spell)
        if cd and cd >= S.MIN_CD then cds[spell], exclude[spell] = cd, true end
    end
    for _, f in ipairs(fights) do
        for spell in pairs(f.casts or {}) do
            if f.lvl and (not firstLvl[spell] or f.lvl < firstLvl[spell]) then firstLvl[spell] = f.lvl end
        end
    end
    local filler, fillerPC = S.Filler(stats, exclude)
    local classCds = {}
    for _, list in ipairs({ A.CDS[c.class or ""] or {}, A.CDS.RACIAL }) do
        for _, spell in ipairs(list) do classCds[spell] = true end
    end
    return { c = c, fights = fights, stats = stats, cds = cds, firstLvl = firstLvl, filler = filler,
        fillerPC = fillerPC or 0, classCds = classCds }
end

local function Since(ctx, spell)
    local first = ctx.firstLvl[spell]
    return function(f) return not first or not f.lvl or f.lvl >= first end
end

local function Rec(id, title, evidence, todo, sim, note)
    return { id = id, title = title, evidence = evidence, todo = todo, sim = sim, note = note, gain = sim and sim.gain or 0 }
end

local function DpsSim(run)
    if not run then return nil end
    run.kind = "dps"
    return run
end

local function FillerLine(ctx, spell, perCast)
    return string.format(L["Each %s did about %s damage; your most used spell, %s, about %s."], spell, Int(perCast),
        tostring(ctx.filler), Int(ctx.fillerPC))
end

-- ---- Rules ----
-- Cooldowns ready but not cast.
function A.RuleCooldowns(ctx)
    local out = {}
    for spell, s in pairs(ctx.stats) do
        local cd = ctx.cds[spell]
        local damaging = s.perCast and spell ~= ctx.filler and s.perCast > ctx.fillerPC
        if cd and (damaging or ctx.classCds[spell]) then
            local since = Since(ctx, spell)
            local possible, actual, fights = 0, 0, 0
            for _, f in ipairs(ctx.fights) do
                if since(f) then
                    local p = S.Possible(f.sec, cd)
                    possible, actual, fights = possible + p, actual + math.min(p, (f.casts or {})[spell] or 0), fights + 1
                end
            end
            if possible >= 5 and actual / possible < A.UNDER_USED and possible - actual >= 5 then
                local evidence = { string.format(L["%s: cast %d times in %d fights; it was ready about %d times (cooldown about %s s, the shortest gap in your logs)."],
                    spell, actual, fights, possible, tostring(cd)) }
                local sim, note
                if damaging and ctx.filler then
                    evidence[#evidence + 1] = FillerLine(ctx, spell, s.perCast)
                    sim = DpsSim(S.Run(ctx.fights, function(f)
                        if not since(f) then return 0 end
                        local missed = math.max(0, S.Possible(f.sec, cd) - ((f.casts or {})[spell] or 0))
                        return missed * (s.perCast - ctx.fillerPC)
                    end))
                else
                    note = L["Not simulated: the game's meter gives it no damage of its own."]
                end
                out[#out + 1] = Rec("cooldown:" .. spell, string.format(L["Use %s whenever it is ready"], spell), evidence,
                    string.format(L["Cast %s as soon as it is ready, before your filler."], spell), sim, note)
            end
        end
    end
    return out
end

-- Strong spells you rarely or no longer cast.
function A.RuleRare(ctx)
    local out = {}
    for spell, s in pairs(ctx.stats) do
        if s.perCast and ctx.filler and spell ~= ctx.filler and not ctx.cds[spell] and not A.AUTO[spell]
            and s.perCast >= A.STRONG * ctx.fillerPC then
            local since = Since(ctx, spell)
            local eligible, used = 0, 0
            for _, f in ipairs(ctx.fights) do
                if since(f) then
                    eligible = eligible + 1
                    if (f.casts or {})[spell] then used = used + 1 end
                end
            end
            if eligible >= A.MIN_FIGHTS and used / eligible < A.RARE then
                local sim = DpsSim(S.Run(ctx.fights, function(f)
                    if not since(f) or (f.casts or {})[spell] then return 0 end
                    return s.perCast - ctx.fillerPC
                end))
                local title = used == 0 and string.format(L["You stopped casting %s"], spell)
                    or string.format(L["Cast %s more often"], spell)
                out[#out + 1] = Rec("rare:" .. spell, title, {
                    string.format(L["%s was cast in %d of your last %d fights."], spell, used, eligible),
                    FillerLine(ctx, spell, s.perCast) },
                    string.format(L["Put %s in your rotation at least once a fight (the simulation adds one cast in place of %s)."], spell, ctx.filler),
                    sim)
            end
        end
    end
    return out
end

local function OpenerOf(f) return f.open and string.match(f.open, "^[^>]+") or nil end

-- The opener: the one your logs say kills fastest, or a class opener you have but rarely open with.
function A.RuleOpener(ctx)
    local groups, single = {}, {}
    for _, f in ipairs(ctx.fights) do
        local first = OpenerOf(f)
        if first and S.Usable(f) and (f.enemies or 1) <= 1 then
            groups[first] = groups[first] or {}
            table.insert(groups[first], f)
            single[#single + 1] = f
        end
    end
    local common, best, bestDps, commonDps
    for spell, list in pairs(groups) do
        if #list >= 4 then
            local dps = S.Dps(list)
            if not common or #list > #groups[common] then common, commonDps = spell, dps end
            if not best or dps > bestDps then best, bestDps = spell, dps end
        end
    end
    local function Line(spell)
        local list = groups[spell]
        local sec = 0
        for _, f in ipairs(list) do sec = sec + f.sec end
        return string.format(L["Opened with %s in %d fights: %s damage per second, %.1f s to kill."], spell, #list,
            Int(S.Dps(list)), sec / #list)
    end
    if best and common and best ~= common and bestDps >= 1.08 * commonDps then
        local sim = DpsSim(S.Lift(ctx.fights, function(f)
            return (f.enemies or 1) <= 1 and OpenerOf(f) ~= best
        end, bestDps))
        return { Rec("opener:" .. best, string.format(L["Open with %s"], best), { Line(best), Line(common) },
            string.format(L["Start fights with %s; your logs kill faster that way."], best), sim) }
    end
    for _, spell in ipairs(A.OPENERS[ctx.c.class or ""] or {}) do
        local s = ctx.stats[spell]
        local opened = groups[spell] and #groups[spell] or 0
        if s and s.casts >= 3 and #single >= A.MIN_FIGHTS and opened / #single < 0.2 and spell ~= common then
            local evidence = { string.format(L["You cast %s, but opened only %d of %d fights with it."], spell, opened, #single) }
            if common then evidence[#evidence + 1] = Line(common) end
            return { Rec("opener:" .. spell, string.format(L["Try opening with %s"], spell), evidence,
                string.format(L["Open 5 fights with %s, then press Recommend again to compare."], spell), nil,
                L["Not simulated: fewer than 4 fights opened with it."]) }
        end
    end
    return {}
end

local POWER = { ENERGY = L["energy"], RAGE = L["rage"], FOCUS = L["focus"], mana = L["mana"], rage = L["rage"], energy = L["energy"] }

-- Resource sitting full, and running out.
function A.RuleResource(ctx)
    local out = {}
    local capped, total, kind = 0, 0, nil
    local ran, counted, ranKind = 0, 0, nil
    for _, f in ipairs(ctx.fights) do
        if f.powerSec then capped, total, kind = capped + (f.capped or 0), total + f.powerSec, kind or f.powerType end
        counted = counted + 1
        local err = f.err or {}
        local k = (err.mana and "mana") or (err.rage and "rage") or (err.energy and "energy")
        if k then ran, ranKind = ran + 1, ranKind or k end
    end
    local r = kind and S.RESOURCE[kind]
    if r and total >= 60 and capped >= 20 and capped / total >= 0.1 then
        local sim = ctx.filler and DpsSim(S.Run(ctx.fights, function(f)
            return (f.capped or 0) * r.regen / r.cost * ctx.fillerPC
        end))
        out[#out + 1] = Rec("capped", string.format(L["Your %s sits full"], POWER[kind]), {
            string.format(L["Your %s was full %s of %s in fights (%d%%)."], POWER[kind], A.Duration(capped), A.Duration(total), Pct(capped, total)),
            string.format(L["The simulation assumes %d %s a second and %d for each %s."], r.regen, POWER[kind], r.cost, tostring(ctx.filler)) },
            string.format(L["Spend %s before it is full: cast %s instead of waiting."], POWER[kind], tostring(ctx.filler)), sim)
    end
    if counted >= A.MIN_FIGHTS and ran >= 4 and ran / counted >= 0.25 then
        out[#out + 1] = Rec("ran-out", string.format(L["Running out of %s"], POWER[ranKind]), {
            string.format(L["The game said not enough %s in %d of your last %d fights."], POWER[ranKind], ran, counted) },
            L["Start fights full (drink or eat first) and keep the expensive spells for the end of the fight."], nil,
            L["Not simulated: the game hides mana and rage from addons in fights."])
    end
    return out
end

-- Deaths with several enemies on you.
function A.RuleDeaths(ctx)
    local c = ctx.c
    local deaths = GL.Recent(c.deaths, GL.DEATHS)
    local multi, saved, downs, downN, by = 0, 0, 0, 0, {}
    for _, d in ipairs(deaths) do
        if d.down then downs, downN = downs + d.down, downN + 1 end
        if d.by then by[d.by] = (by[d.by] or 0) + 1 end
    end
    local avgDown = downN > 0 and downs / downN or 0
    for _, d in ipairs(deaths) do
        if (d.enemies or 1) >= 2 then multi, saved = multi + 1, saved + (d.down or avgDown) end
    end
    if #deaths < 2 or multi * 2 < #deaths then return {} end
    local fm, dm, fs, ds = 0, 0, 0, 0
    for _, f in ipairs(ctx.fights) do
        local died = f.result == "died" and 1 or 0
        if (f.enemies or 1) >= 2 then fm, dm = fm + 1, dm + died else fs, ds = fs + 1, ds + died end
    end
    local evidence = {
        string.format(L["%d of your last %d deaths came with 2 or more enemies on you."], multi, #deaths),
        string.format(L["Fights with 2 or more enemies: died in %d of %d. With one enemy: %d of %d."], dm, fm, ds, fs) }
    local killer = GL.Top(by)
    if killer then evidence[#evidence + 1] = string.format(L["Most deaths to: %s."], killer) end
    local sim, note
    local t = c.total
    local played = (t.combat or 0) + (t.active or 0) + (t.idle or 0) + (t.dead or 0)
    if saved > 0 and (t.xp or 0) > 0 then
        evidence[#evidence + 1] = string.format(L["Time lost dead after those deaths: %s."], A.Duration(saved))
        sim = S.SaveTime(t.xp, played, saved)
        sim.kind = "xp"
    else
        note = L["Not simulated: no time back alive or XP logged yet."]
    end
    return { Rec("pulls", L["Pull one enemy at a time"], evidence,
        L["Pull from the edge of a group, wait for the enemy to come to you, and leave when a second one joins."], sim, note) }
end

-- Zones with low XP per hour against your other zones at about the same level.
function A.RuleZones(ctx)
    local c, out = ctx.c, {}
    local t = c.total
    local played = (t.combat or 0) + (t.active or 0) + (t.idle or 0) + (t.dead or 0)
    for name, z in pairs(c.zones) do
        if z.sec >= A.ZONE_SECONDS then
            local lvl = z.lvl / z.sec
            local xp, sec = 0, 0
            for other, o in pairs(c.zones) do
                if other ~= name and o.sec >= A.ZONE_SECONDS and math.abs(o.lvl / o.sec - lvl) <= 3 then xp, sec = xp + o.xp, sec + o.sec end
            end
            local rate, peer = S.XPRate(z.xp, z.sec), S.XPRate(xp, sec)
            if peer > 0 and rate < A.ZONE_SLOW * peer then
                local extra = (peer - rate) * z.sec / 3600
                local before = S.XPRate(t.xp or 0, played)
                local after = S.XPRate((t.xp or 0) + extra, played)
                out[#out + 1] = Rec("zone:" .. name, string.format(L["Low XP per hour in %s"], name), {
                    string.format(L["%s: %s XP per hour over %s (about level %d)."], name, Int(rate), A.Duration(z.sec), math.floor(lvl + 0.5)),
                    string.format(L["Your other zones at about that level: %s XP per hour."], Int(peer)) },
                    L["Check the guide's route for this level, or quest in your faster zone."],
                    { kind = "xp", before = before, after = after, gain = before > 0 and (after / before - 1) * 100 or 0 })
            end
        end
    end
    return out
end

local function Has(f, name) return string.find("," .. f.buffs .. ",", "," .. name .. ",", 1, true) ~= nil end

-- Buffs you sometimes have at the pull, when your fights with them go faster; and your pet.
function A.RuleBuffs(ctx)
    local seen, known, out = {}, 0, {}
    for _, f in ipairs(ctx.fights) do
        if f.buffs then
            known = known + 1
            for name in string.gmatch(f.buffs, "[^,]+") do seen[name] = (seen[name] or 0) + 1 end
        end
    end
    for name, count in pairs(seen) do
        local without = known - count
        if count >= 3 and without >= 3 and without / known >= 0.25 then
            local with = S.Dps(ctx.fights, function(f) return f.buffs and Has(f, name) end)
            local wo = S.Dps(ctx.fights, function(f) return f.buffs and not Has(f, name) end)
            if with and wo and with >= 1.03 * wo then
                local sim = DpsSim(S.Lift(ctx.fights, function(f) return f.buffs and not Has(f, name) end, with))
                out[#out + 1] = Rec("buff:" .. name, string.format(L["Pull with %s up"], name), {
                    string.format(L["%s was up at the pull in %d of %d fights."], name, count, known),
                    string.format(L["With it: %s damage per second. Without: %s."], Int(with), Int(wo)) },
                    string.format(L["Check %s before each pull."], name), sim)
            end
        end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    while #out > 2 do table.remove(out) end
    if A.PET[ctx.c.class or ""] then
        local no, n = 0, 0
        for _, f in ipairs(ctx.fights) do
            if f.pet ~= nil then n = n + 1; if not f.pet then no = no + 1 end end
        end
        if no >= 3 and no / math.max(1, n) >= 0.2 then
            local with = S.Dps(ctx.fights, function(f) return f.pet == true end)
            local wo = S.Dps(ctx.fights, function(f) return f.pet == false end)
            local sim = with and wo and with > wo and DpsSim(S.Lift(ctx.fights, function(f) return f.pet == false end, with)) or nil
            local evidence = { string.format(L["No pet out at the pull in %d of %d fights."], no, n) }
            if with and wo then evidence[#evidence + 1] = string.format(L["With it: %s damage per second. Without: %s."], Int(with), Int(wo)) end
            out[#out + 1] = Rec("pet", L["Fight with your pet out"], evidence, L["Call or revive your pet before the pull."], sim,
                not sim and L["Not simulated: not enough fights with damage on both sides."] or nil)
        end
    end
    return out
end

-- Time idle while logged in.
function A.RuleIdle(ctx)
    local t = ctx.c.total
    local played = (t.combat or 0) + (t.active or 0) + (t.idle or 0)
    if played < 3600 or (t.idle or 0) / played < A.IDLE_SHARE then return {} end
    local saved = t.idle - 0.1 * played
    local sim = (t.xp or 0) > 0 and S.SaveTime(t.xp, played, saved) or nil
    if sim then sim.kind = "xp" end
    return { Rec("idle", L["Much time idle"], {
        string.format(L["Idle %s of %s played (%d%%): no moving, casting, XP or quests for 2 minutes."], A.Duration(t.idle), A.Duration(played), Pct(t.idle, played)) },
        L["Log out in an inn when you stop: idle time earns nothing, logged out you gain rested XP."], sim) }
end

A.RULES = { A.RuleCooldowns, A.RuleRare, A.RuleOpener, A.RuleResource, A.RuleDeaths, A.RuleZones, A.RuleBuffs, A.RuleIdle }

-- Recommendations for one character, biggest simulated gain first. Returns recs, context.
function A.Recommend(c)
    local ctx = A.Context(c)
    local recs = {}
    for _, rule in ipairs(A.RULES) do
        local ok, list = pcall(rule, ctx)
        if ok then for _, r in ipairs(list or {}) do recs[#recs + 1] = r end
        else ctx.errors = (ctx.errors or 0) + 1 end
    end
    table.sort(recs, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.id < b.id
    end)
    return recs, ctx
end

-- The lines a recommendation shows on hover (and the report prints).
function A.RecLines(r)
    local out = { r.title }
    for _, e in ipairs(r.evidence or {}) do out[#out + 1] = e end
    local s = r.sim
    if s and s.kind == "dps" then
        out[#out + 1] = string.format(L["Simulated over %d fights: %s -> %s damage per second (+%.1f%%)."], s.fights, Int(s.dpsBefore), Int(s.dpsAfter), s.gain)
        if s.ttkBefore then out[#out + 1] = string.format(L["Simulated time to kill one enemy: %.1f s -> %.1f s."], s.ttkBefore, s.ttkAfter) end
    elseif s and s.kind == "xp" then
        out[#out + 1] = string.format(L["Simulated XP per hour: %s -> %s (+%.1f%%)."], Int(s.before), Int(s.after), s.gain)
    elseif r.note then
        out[#out + 1] = r.note
    end
    if r.todo then out[#out + 1] = r.todo end
    return out
end
