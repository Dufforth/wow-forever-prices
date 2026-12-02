-- Grind: experience boosts, learning from your kills (the tracker) and what the log taught.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Grind = DufforthTweaksHelperGrind
local Gx = Grind._

-- ---- Experience boosts (user, 2026-11-15: "a reminder for exp buffs available before a grinding session") ----
-- Forever: Elixir of Endless Experience (item 289334, buff 1328127) +200% experience for 1 hour and
-- reusable (client data: charges -1); Nutritious Food's Well Fed +5% kill experience for 15 min.
-- How they stack is unconfirmed: added here.
Grind.ELIXIR_ITEM, Grind.ELIXIR_SPELL, Grind.ELIXIR_BONUS = 289334, 1328127, 2.0
Grind.FOOD_BONUS = 0.05

-- state = { elixirActive, elixirInBags, wellFed, food = name in bags, buy = {name, price}, rested, level, maxLevel }
function Grind.XPBonus(state)
    if not state then return 1 end
    return 1 + (state.elixirActive and Grind.ELIXIR_BONUS or 0) + (state.wellFed and Grind.FOOD_BONUS or 0)
end

-- What to do before you start: { {key, text, ready (true = already on)} }.
function Grind.Boosts(state, money)
    local out = {}
    if not state or (state.level or 0) >= (state.maxLevel or 60) then return out end
    if state.elixirActive then
        out[#out + 1] = { key = "elixir", ready = true, text = L["Elixir of Endless Experience is on: +200% experience."] }
    elseif state.elixirInBags then
        out[#out + 1] = { key = "elixir", text = L["Use Elixir of Endless Experience: +200% experience for 1 hour."],
            short = L["Use your Elixir of Endless Experience (+200% XP)"] }
    end
    if state.wellFed then
        out[#out + 1] = { key = "food", ready = true, text = L["Well Fed: +5% kill experience."] }
    elseif state.food then
        out[#out + 1] = { key = "food", text = string.format(L["Eat %s: +5%% kill experience for 15 min."], state.food),
            short = string.format(L["Eat %s (+5%% XP)"], state.food) }
    elseif state.buy then
        out[#out + 1] = { key = "food", text = string.format(L["Buy %s (%s at the AH) for +5%% kill experience."], state.buy[1],
            money and money(state.buy[2]) or tostring(state.buy[2])), short = string.format(L["Buy %s (+5%% XP)"], state.buy[1]) }
    end
    if (state.rested or 0) > 0 then
        out[#out + 1] = { key = "rested", ready = true, text = string.format(L["Rested: your next %d experience from kills is doubled."], math.floor(state.rested)) }
    else
        out[#out + 1] = { key = "rested", text = L["No rested experience: log out in an inn or a city to earn some."] }
    end
    return out
end

-- Boosts still to use (not ready, not just information).
function Grind.Missing(boosts)
    local n = 0
    for _, b in ipairs(boosts or {}) do if not b.ready and b.key ~= "rested" then n = n + 1 end end
    return n
end

function Gx.Short(n)
    n = math.floor(n + 0.5)
    if n >= 10000 then return string.format("%dk", math.floor(n / 1000 + 0.5)) end
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return tostring(n)
end
Grind.Short = Gx.Short

-- ---- Learning from your kills (user, 2026-11-15: "add a log so you can review kill time, exp gained, mob type") ----
-- Every kill that gives experience is saved in DufforthTweaksHelperDB.grind.kills (newest last, up to
-- Grind.KILL_MAX). tools/tune_grind.py reads them after a /reload, fits the model's numbers (Forever's
-- lower-level experience, each spec's kill time and rest, which monsters really cast) and writes
-- DufforthTweaksHelperGrindTune into GrindData.lua, which Grind.ApplyTune uses.
Grind.KILL_MAX = 3000
Grind.CYCLE_MAX = 600      -- seconds: a longer gap since the last kill is a break, not resting
Grind.SPOT_NEAR = 6        -- map %: a kill this close to a known spot counts for that spot

function Gx.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
Grind.Plain = Gx.Plain

-- A Lua pattern from a game format string ("%s dies, you gain %d experience.").
function Grind.XPPattern(fmt)
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
    return "^" .. p
end

-- name, total experience, rested bonus from the game's kill line, or nil. The total includes the
-- bonus; the bonus is the first "+N" after the experience.
function Grind.ParseXP(msg, fmt)
    if type(msg) ~= "string" then return nil end
    fmt = fmt or COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."
    local cut = fmt:find("%d", 1, true)
    if not cut then return nil end
    local head = Grind.XPPattern(fmt:sub(1, cut + 1))
    local name, xp = msg:match(head)
    if not name or not xp then return nil end
    local after = select(3, msg:match(head .. "(.*)$"))
    local bonus = after and after:match("%+(%d+)") or nil
    return name, tonumber(xp), tonumber(bonus) or 0
end

function Grind.NearestSpot(zone, x, y, spots, zones)
    if not (zone and x and y and spots and zones) then return nil end
    local best, bestD
    for i, s in ipairs(spots) do
        if zones[s[1]] == zone then
            local d = math.sqrt((s[2] - x) ^ 2 + (s[3] - y) ^ 2)
            if d <= Grind.SPOT_NEAR and (not bestD or d < bestD) then best, bestD = i, d end
        end
    end
    return best
end

-- The tracker. game = { now(), target() -> {guid, name, level, rank, kind} or nil, casting() -> bool,
-- player() -> {level, zone, x, y, group, class, spec} }; log = the saved list.
Grind.AFTER_COMBAT = 5     -- seconds the last fight's targets are kept (the kill line can come after the fight ends)
Grind.XP_WAIT = 0.6        -- seconds to wait for the kill line after the experience bar moves

-- debug = counters saved for tools/tune_grind.py, so "no kills saved" can be explained.
function Grind.NewTracker(game, log, debug)
    local t = { game = game, log = log, seen = {}, fightStart = nil, lastKill = nil, combatEnd = nil,
        debug = debug or {}, lastChatKill = -1000, pending = nil }
    local function Count(key) t.debug[key] = (t.debug[key] or 0) + 1 end

    function t:OnTarget()
        local info = self.game.target()
        if not (info and info.guid) then return end
        local old = self.seen[info.guid]
        if old then
            old.level = old.level or info.level
            if self.fightStart and not old.engaged then old.engaged = self.game.now() end
            return
        end
        info.engaged = self.fightStart and self.game.now() or nil
        self.seen[info.guid] = info
    end

    function t:OnCombat(started)
        local now = self.game.now()
        if started then
            Count("combats")
            -- Forget older fights' targets, so the table doesn't grow.
            for guid, info in pairs(self.seen) do
                if info.dead or (info.left and now - info.left > Grind.AFTER_COMBAT) then self.seen[guid] = nil end
            end
            self.fightStart = now
            self:OnTarget()
            local info = self:Current()
            if info and not info.engaged then info.engaged = self.fightStart end
        else
            self.fightStart, self.combatEnd = nil, now
            for _, info in pairs(self.seen) do info.left = info.left or now end
        end
    end

    function t:Current()
        local info = self.game.target()
        return info and info.guid and self.seen[info.guid] or nil
    end

    -- Called every half second in a fight: was the target casting?
    function t:OnTick()
        local info = self:Current()
        if info and self.game.casting() then info.cast = true end
    end

    function t:OnXP(msg)
        Count("chat")
        if type(msg) == "string" then self.debug.lastChat = msg:sub(1, 120) end
        local name, xp, bonus = Grind.ParseXP(msg, self.game.format)
        if not name then return nil end
        Count("parsed")
        self.lastChatKill = self.game.now()
        self.pending = nil
        return self:AddKill(name, xp, bonus, nil)
    end

    -- Backup when the kill line never comes: the experience bar moved in or just after a fight.
    function t:OnXPUpdate(current, max, level)
        Count("xpUpdates")
        local last = self.lastXP
        self.lastXP = { current, max, level }
        if not (last and current) then return end
        local gained = current - last[1]
        if level and last[3] and level > last[3] then gained = (last[2] - last[1]) + current end
        if gained <= 0 then return end
        local now = self.game.now()
        local fighting = self.fightStart or (self.combatEnd and now - self.combatEnd <= Grind.AFTER_COMBAT)
        if fighting and now - self.lastChatKill > 1 then self.pending = { at = now, xp = gained } end
    end

    function t:Flush()
        local pending = self.pending
        if not pending or self.game.now() - pending.at < Grind.XP_WAIT then return nil end
        self.pending = nil
        if self.lastChatKill >= pending.at - 1 then return nil end
        local info
        for _, i in pairs(self.seen) do
            if not i.dead and (not info or (i.engaged or 0) > (info.engaged or 0)) then info = i end
        end
        Count("fallback")
        return self:AddKill(info and info.name or "?", pending.xp, nil, "bar")
    end

    function t:AddKill(name, xp, bonus, source)
        local now = self.game.now()
        local info
        for _, i in pairs(self.seen) do
            if i.name == name and not i.dead and (not info or (i.engaged or 0) > (info.engaged or 0)) then info = i end
        end
        local p = self.game.player()
        local e = { at = self.game.time and self.game.time() or now, mob = name, pl = p.level, xp = xp, rested = bonus,
            zone = p.zone, x = p.x, y = p.y, class = p.class, spec = p.spec, group = p.group or nil, source = source }
        if info then
            info.dead = true
            e.ml, e.rank, e.kind, e.cast = info.level, info.rank, info.kind, info.cast or false
            local from = info.engaged or self.fightStart
            if from then e.fight = math.floor((now - from) * 10 + 0.5) / 10 end
        end
        if self.lastKill and now - self.lastKill <= Grind.CYCLE_MAX then
            e.cycle = math.floor((now - self.lastKill) * 10 + 0.5) / 10
        end
        self.lastKill = now
        e.spot = Grind.NearestSpot(e.zone, e.x, e.y, DufforthTweaksHelperGrindSpots, DufforthTweaksHelperGrindZones)
        self.log[#self.log + 1] = e
        while #self.log > Grind.KILL_MAX do table.remove(self.log, 1) end
        return e
    end
    return t
end

-- ---- What the log taught (DufforthTweaksHelperGrindTune, written by tools/tune_grind.py) ----
-- tune = { below = {step, max}, killSeconds, specs = {["CLASS:spec"] = {speed, rest}}, casters = {name = true},
--          noCast = {name = true}, kills = n, at = "date" }
function Grind.ApplyTune(tune)
    Grind.tune = tune
    if type(tune) ~= "table" then return end
    if tune.below then Grind.BELOW_STEP, Grind.BELOW_MAX = tune.below[1] or Grind.BELOW_STEP, tune.below[2] or Grind.BELOW_MAX end
    if tune.killSeconds then Grind.KILL_SECONDS = tune.killSeconds end
    for key, v in pairs(tune.specs or {}) do
        local class, spec = key:match("^(%u+):(%w+)$")
        local s = class and Grind.SpecInfo(class, spec)
        if s then s.speed, s.rest = v[1] or s.speed, v[2] or s.rest end
    end
end

-- The spot's flags, corrected by what your kills showed: a monster seen casting makes it a caster
-- spot; monsters killed often and never seen casting clear it.
function Grind.SpotFlags(spot)
    local flags = spot[9] or 0
    local tune = Grind.tune
    if not tune then return flags end
    local seenCast, allQuiet, any = false, true, false
    for _, i in ipairs(spot[11] or {}) do
        local name = Grind.MobName(i)
        any = true
        if tune.casters and tune.casters[name] then seenCast = true end
        if not (tune.noCast and tune.noCast[name]) then allQuiet = false end
    end
    if seenCast and not Gx.Has(flags, Gx.CASTER) then flags = flags + Gx.CASTER end
    if any and allQuiet and not seenCast and Gx.Has(flags, Gx.CASTER) then flags = flags - Gx.CASTER end
    return flags
end
