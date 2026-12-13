-- Dufforth Tweaks Helper, leveling guide: RestedXP's step engine for RestedXP's routes (user, 2026-11-27: the guide
-- follows RestedXP "at 100%", including how it moves you through the steps). Pure, like Guide.lua: the game comes in
-- through the adapter. Rules as in RestedXP's own engine (RXPGuides, CC BY-NC-SA 4.0):
--   * one saved pointer that only moves forward (GuideWindow.lua SetStep / UpdateStepCompletion);
--   * side steps: #sticky and #completewith steps stay active next to the pointer's step until done, or until the
--     pointer passes their label; a step marked #requires waits while the step it needs is open;
--   * a step is done when every line of it is done; a skip condition (.isOnQuest, .xp <N,1, .zoneskip...) ends it;
--   * the arrow walks the active steps' points in order (functions.lua goto, map.lua updateArrowData), a ghost is
--     sent to the corpse, or to the nearest Spirit Healer on a death-skip step.
-- Route data (catalog/rxp_rows.py): rows as in Guide.lua plus [11] RestedXP step and [12] arg; route.rx = step
-- records { p part, t tag, lv level gate, s sticky, cw completewith, req requires, loop, a/b first/last row,
-- c conditions, pt points, tg targets, mob monsters, gs gossip skip, dz death skip }.

local Guide = DufforthTweaksHelperGuide
local Model = Guide.Model
local Rx = setmetatable({}, { __index = Model })
Rx.__index = Rx
Guide.Rx = Rx
local Rs = {}
DufforthTweaksHelperGuide.Rx._ = Rs -- private pieces shared by this module's files

Rs.S_KIND, Rs.S_QUEST, Rs.S_ZONE, Rs.S_X, Rs.S_Y, Rs.S_GOAL, Rs.S_STEP, Rs.S_ARG = 1, 2, 3, 4, 5, 8, 11, 12
Rs.P_ZONE, Rs.P_X, Rs.P_Y, Rs.P_RADIUS, Rs.P_KIND, Rs.P_TAG, Rs.P_PARENT = 1, 2, 3, 4, 5, 6, 7
Rs.STOP, Rs.THROUGH, Rs.LOW, Rs.ARROW, Rs.PIN, Rs.WAYPOINT = 0, 1, 2, 3, 4, 5
Rx.MAX_MOVES = 400 -- steps the pointer may move in one refresh (a long jump goes on at the next refresh)

-- ---- State: in the route's saved table (the box builds a new model on every refresh) ----
function Rx:RxState()
    local s = self.saved.rx
    if not s then
        s = { skip = {}, marks = {}, reached = {}, back = {} }
        self.saved.rx = s
    end
    s.skip, s.marks, s.reached, s.back = s.skip or {}, s.marks or {}, s.reached or {}, s.back or {}
    return s
end

function Rx:Rec(n) return self.route.rx[n] end
function Rx:Arg(r) return self.steps[r] and self.steps[r][Rs.S_ARG] or {} end

-- ---- RestedXP's applies (GuideLoader.lua): "/" alternatives, "!" not, class (upper), race (Undead = Scourge),
-- faction, a number = your level or above, the game ("FOREVER") ----
-- The box builds a new model on every refresh, and what a tag says only changes with your class, race, faction or
-- level: the answers (and each step's rows) are kept per route and dropped when one of those changes.
local ctxOf = setmetatable({}, { __mode = "k" })
function Rx:RxCtx()
    local route, g = self.route, self.game
    local who = self.whoNow
    if not who then who = (g.who and g.who()) or {}; self.whoNow = who end
    local level = g.level()
    local c = ctxOf[route]
    if not (c and c.class == who.class and c.race == who.race and c.faction == who.faction and c.level == level) then
        c = { class = who.class, race = who.race, faction = who.faction, level = level, applies = {}, rows = {} }
        ctxOf[route] = c
    end
    return c
end

function Rx:RxApplies(tag)
    if not tag or tag == "" then return true end
    local c = self:RxCtx()
    local known = c.applies[tag]
    if known == nil then known = self:RxAppliesNow(tag, c); c.applies[tag] = known end
    return known
end

function Rx:RxAppliesNow(tag, c)
    local class, race, faction = string.upper(c.class or ""), c.race or "", c.faction or "Horde"
    local level = c.level
    local function one(alt)
        for word in string.gmatch(alt, "!?[%w]+") do
            local negate = string.sub(word, 1, 1) == "!"
            if negate then word = string.sub(word, 2) end
            if word == "Undead" then word = "Scourge" end
            local up = string.upper(word)
            local n = tonumber(word)
            local yes = up == class or word == race or word == faction or up == "FOREVER" or (n ~= nil and level >= n)
            if yes == negate then return false end
        end
        return true
    end
    for alt in string.gmatch(tag, "[^/]+") do
        if one(alt) then return true end
    end
    return false
end

-- RestedXP's "group quests" setting (stepLogic.GroupCheck): a group quest step (rec.g = 1, or the classes it is one
-- for) is shown only with it on. The game reads RestedXP's own setting; off without RestedXP (its default).
function Rx:RxGroupOn()
    local g = self.game
    return (g.groupQuests and g.groupQuests()) and true or false
end

function Rx:RxShown(n)
    local rec = self:Rec(n)
    if rec == nil or not self:RxApplies(rec.t) then return false end
    if rec.g and (rec.g == 1 or self:RxApplies(rec.g)) and not self:RxGroupOn() then return false end
    return true
end

-- The rows of step n that are yours (line tags).
function Rx:RxRows(n)
    local cache = self:RxCtx().rows
    if cache[n] then return cache[n] end
    local out, rec = {}, self:Rec(n)
    if rec and rec.a then
        for r = rec.a, rec.b do
            if self:RxApplies(self:Arg(r).lt) then out[#out + 1] = r end
        end
    end
    cache[n] = out
    return out
end

-- ---- When a line is done (functions.lua element handlers) ----
local function XpMet(g, a)
    local level, cur, max = g.level(), 0, 1
    if g.xp then cur, max = g.xp() end
    local x, L = a.x or 0, a.l or 0
    if x < 0 then return level >= L or (level == L - 1 and cur >= max + x) end
    if x >= 1 then return level > L or (level == L and cur >= x) end
    return level > L or (level == L and cur >= max * x)
end

function Rx:RxRowDone(r)
    local st = self:RxState()
    if st.marks[r] or self.saved.skipped[r] then return true end
    return self:RxRowGame(r)
end

-- A line as its check box shows it (RestedXP's element check box): "game" = the game says it's done (ticked, locked),
-- "hand" = ticked by you or by an event (click to untick), "open".
function Rx:RxLineState(r)
    if self:RxRowGame(r) then return "game" end
    local st = self:RxState()
    if st.marks[r] or self.saved.skipped[r] then return "hand" end
    return "open"
end

-- Done by what the game says (quest log, level, items, spells, places reached), not by a tick.
function Rx:RxRowGame(r)
    local st = self:RxState()
    local row, g = self.steps[r], self.game
    local kind, id, a = row[Rs.S_KIND], row[Rs.S_QUEST], row[Rs.S_ARG] or {}
    if kind == "accept" then return g.done(id) or g.inLog(id) end
    if kind == "turnin" then
        if g.done(id) then return true end
        if a.m == 1 and a.i == 1 then return not (g.inLog(id) and g.complete(id)) end
        if a.m == 1 then return not g.inLog(id) end
        return false
    end
    if kind == "do" then
        if a.t == 1 then return true end -- text only
        if g.done(id) then return true end
        if not g.inLog(id) then return a.m == 1 end
        local k = row[Rs.S_GOAL] or 0
        if k > 0 and g.objectiveIndexDone then
            local d = g.objectiveIndexDone(id, k)
            if d ~= nil then return d end
        end
        if k > 0 and g.objectiveDone then
            local q = self:Quest(id)
            local goal = q and q[12] and q[12][k]
            local d = g.objectiveDone(id, goal and goal[2], goal, q and q[12])
            if d ~= nil then return d end
        end
        return g.complete(id)
    end
    if kind == "goto" then return st.reached[r] == true end
    if kind == "grind" then
        local met = XpMet(g, a)
        if a.rv == 1 then met = not met end
        return met
    end
    if kind == "fly" then return g.onTaxi ~= nil and g.onTaxi() end
    if kind == "home" then return a.ai ~= nil and g.bindIs ~= nil and g.bindIs(a.ai, a.a) or false end -- else marked when you bind
    if kind == "flight" then
        return row[Rs.S_X] ~= nil and g.flightKnown ~= nil and g.flightKnown(row[Rs.S_ZONE], row[Rs.S_X], row[Rs.S_Y]) and true or false
    end
    if kind == "collect" then
        if (a.q or 0) > 0 and (g.done(a.q) or (g.inLog(a.q) and g.complete(a.q))) then return true end
        return g.itemCount ~= nil and g.itemCount(a.i) >= (a.n or 1)
    end
    if kind == "train" then
        local known = g.spellKnown ~= nil and g.spellKnown(a.s) or false
        if a.rv == 1 then return not known end
        return known
    end
    if kind == "use" then return a.t == 1 end
    if kind == "abandon" then
        for _, q in ipairs(a.q or { id }) do if g.inLog(q) then return false end end
        return true
    end
    if kind == "destroy" then return g.itemCount ~= nil and g.itemCount(a.i) == 0 end
    if kind == "zone" then return g.zone() == a.z end
    if kind == "subzone" then return g.inArea ~= nil and g.inArea(a.id, a.z) or false end
    if kind == "equip" or kind == "aura" then return g.has ~= nil and g.has(kind, a.v) or false end
    return false -- hearth, vendor, trainer, stable, bank, cast, deathskip, note: marked by events or by hand (RxMark)
end

-- ---- Skip conditions (functions.lua: a true condition completes the step) ----
local function Ids(v)
    local out = {}
    for _, x in ipairs(v or {}) do
        local n = tonumber(x)
        if n then out[#out + 1] = math.abs(n) end
    end
    return out
end

function Rx:RxCondition(c)
    local kind, a, g = c[1], c[2] or {}, self.game
    local v = a.v or {}
    if kind == "xp" then
        local met = XpMet(g, a)
        if a.rv == 1 then met = not met end
        return met
    elseif kind == "isOnQuest" or kind == "isNotOnQuest" then
        local on = false
        for _, id in ipairs(Ids(v)) do on = on or g.inLog(id) end
        if kind == "isOnQuest" then return not on end
        return on
    elseif kind == "isQuestTurnedIn" or kind == "isQuestAvailable" then
        local any = false
        for _, id in ipairs(Ids(v)) do
            if kind == "isQuestTurnedIn" then any = any or g.done(id) else any = any or not g.done(id) end
        end
        return not any
    elseif kind == "isQuestComplete" or kind == "isQuestNotComplete" then
        local id = Ids(v)[1]
        local done = id ~= nil and g.inLog(id) and g.complete(id)
        if kind == "isQuestComplete" then return not done end
        return done
    elseif kind == "zoneskip" then
        local here, pass = g.zone(), false
        for _, z in ipairs(a.z or {}) do pass = pass or z == here end
        local reverse = (tonumber(v[2]) or 0) % 2 == 1
        return pass == not reverse
    elseif kind == "subzoneskip" then
        if not g.inArea then return false end
        local reverse = (tonumber(v[2]) or 0) % 2 == 1
        return (g.inArea(tonumber(v[1]), a.z and a.z[1]) and true or false) == not reverse
    elseif kind == "money" then
        local s = tostring(v[1] or "")
        local want = (tonumber(string.match(s, "(%d+%.?%d*)")) or 0) * 1e4
        local more = string.sub(s, 1, 1) == ">"
        local have = g.money and g.money() or 0
        if have >= want then return more end
        return not more
    elseif kind == "maxlevel" then
        return g.level() > (tonumber(string.match(tostring(v[1] or ""), "(%d+)")) or 99)
    elseif kind == "bindlocation" then
        if not g.bindIs then return false end
        return (g.bindIs(a.ai, a.a) and true or false) == not (a.rv == 1)
    elseif kind == "itemcount" then
        if not g.itemCount then return false end
        local count = 0
        for id in string.gmatch(tostring(v[1] or ""), "%d+") do count = count + g.itemCount(tonumber(id)) end
        local op, eq, total = string.match(tostring(v[2] or ""), "([<>]?)(=?)%s*(%d+)")
        total = tonumber(total)
        if not total then return false end
        local o = op == "<" and -1 or op == ">" and 1 or 0
        local ok = (eq == "=" and count == total) or (count * o > total * o) or (eq ~= "=" and o == 0 and count >= total)
        return not ok
    elseif kind == "train" then
        local known = g.spellKnown ~= nil and g.spellKnown(a.s) or false
        return known == not (a.rv == 1)
    elseif kind == "skill" then
        if not g.skill then return false end
        local lvl = g.skill(tostring(v[1] or ""))
        if not lvl then return false end
        local s = tostring(v[2] or "1")
        local reverse = string.sub(s, 1, 1) == "<"
        local need = tonumber(string.match(s, "(%d+)")) or 1
        local skip = tonumber(v[3])
        if skip and skip < 0 then reverse = not reverse end
        return (lvl >= need) == not reverse
    elseif kind == "cooldown" then
        if not g.cooldownLeft then return false end
        local left = g.cooldownLeft(v[1], tonumber(v[2]))
        if not left then return false end
        local op, cd, unit = string.match(tostring(v[3] or ""), "([<>]?)%s*(%d+%.?%d*)%s*([ms]?)")
        cd = tonumber(cd) or 0
        if unit == "m" then cd = cd * 60 end
        if cd < 2 then cd = 2 end
        if op == "<" then return left < cd end
        return left > cd
    elseif kind == "itemStat" then
        if not g.slotStat then return false end
        local stat = g.slotStat(tonumber(v[1]), v[2])
        if stat == nil then return false end
        local op, total = string.match(tostring(v[3] or ""), "^([<>]?)(.*)$")
        local ok
        if type(stat) == "number" then
            total = tonumber(total) or 0
            stat = math.floor(stat * 10 + 0.5) / 10
            ok = (op == ">" and total < stat) or (op == "<" and total > stat) or (op == "" and total == stat)
        else
            ok = total == stat
        end
        return not ok
    end
    return false
end

-- Does a condition of step n end it now?
function Rx:RxSkipped(n)
    for _, c in ipairs(self:Rec(n).c or {}) do
        if self:RxApplies(c[3]) and self:RxCondition(c) then return true end
    end
    return false
end

-- Step n done: every line of yours done, or a condition ends it.
function Rx:RxStepDone(n)
    if self:RxSkipped(n) then return true end
    for _, r in ipairs(self:RxRows(n)) do
        if not self:RxRowDone(r) then return false end
    end
    return true
end

-- ---- The pointer (GuideWindow.lua SetStep and UpdateStepCompletion) ----
-- Sticky steps of each part, in order (kept on the route: the data doesn't change).
function Rx:RxStickies(p)
    local route = self.route
    if not route.rxStickies then
        route.rxStickies = {}
        for n, rec in ipairs(route.rx) do
            if rec.s then
                local list = route.rxStickies[rec.p] or {}
                list[#list + 1] = n
                route.rxStickies[rec.p] = list
            end
        end
    end
    return route.rxStickies[p] or {}
end

-- The first step of each part, and where the pointer starts for your level: the first part whose levels end above
-- yours ("1-6 Durotar" at level 7 is passed).
function Rx:RxPartStart(p)
    for n, rec in ipairs(self.route.rx) do if rec.p == p then return n end end
end

function Rx:RxJoin()
    local level = self.game.level()
    for p, name in ipairs(self.route.parts or {}) do
        local hi = tonumber(string.match(name, "^%d+%-(%d+)"))
        if hi and hi > level then return self:RxPartStart(p - 1) or 1 end
    end
    return 1
end

-- The active steps with the pointer at n: open side steps of the part before n, then step n. Returns the list and
-- whether step n is in it.
function Rx:RxCollect(n)
    local st, level = self:RxState(), self.game.level()
    local rec = self:Rec(n)
    local active, isActive = {}, {}
    for _, i in ipairs(self:RxStickies(rec.p)) do
        if i >= n then break end
        local r = self:Rec(i)
        -- At a part's end (held), a "completewith" side step whose step is behind the pointer closes as the pointer
        -- passes it, so it doesn't hold the part (2026-11-27: the guide stuck on "24-26" while RestedXP was in Ashenvale).
        -- (A chain of "completewith next" side steps closes with the plain step at its end.)
        local target, hops = r.cw, 0
        while target and hops < 50 and (self:Rec(target) or {}).s and self:Rec(target).cw do
            target, hops = self:Rec(target).cw, hops + 1
        end
        local passing = st.held and target and not (self:Rec(target) or {}).s and target <= n
        if not st.skip[i] and not passing and self:RxShown(i) and level >= (r.lv or 0) then
            local req = r.req and self:Rec(r.req)
            local blocked = req and (isActive[r.req] or (req.s and not st.skip[r.req]))
            if not blocked then active[#active + 1] = i; isActive[i] = true end
        end
    end
    local inIt = false
    local req = rec.req and self:Rec(rec.req)
    local blocked = req and #active > 0 and (isActive[rec.req] or (req.s and not st.skip[rec.req]))
    if not rec.s and not blocked and level >= (rec.lv or 0) and not st.held then
        active[#active + 1] = n; isActive[n] = true; inIt = true
    end
    return active, inIt
end

-- Move the pointer until it rests: RestedXP's SetStep (stickies pass on, nothing active passes on, the end of a part
-- waits for its open side steps) and UpdateStepCompletion (done side steps drop, a done step moves the pointer).
function Rx:RxSettle()
    if self.rxActive then return self.rxActive end
    local st, recs = self:RxState(), self.route.rx
    if not st.at then st.at = self:RxJoin() end
    local n, moves = st.at, 0
    local from = n -- a pointer put at a part's first step (joined, picked, RestedXP's place) doesn't go back to wait
    local active = {}
    while moves < Rx.MAX_MOVES do
        moves = moves + 1
        if n > #recs then
            st.at, st.finished = #recs + 1, true
            active = {}
            break
        end
        st.finished = nil
        local rec = self:Rec(n)
        -- Into the next part only once the last part's side steps are closed (SetStep past a guide's end).
        local prev = self:Rec(n - 1)
        if n > 1 and n ~= from and prev and prev.p ~= rec.p and not st.held then
            st.at = n - 1
            st.held = true
            local open = self:RxCollect(n - 1)
            st.held = nil
            if #open > 0 then
                st.at, st.held, n = n - 1, true, n - 1
            end
        end
        if st.held and st.at ~= n then st.held = nil end
        if not st.held then st.at = n end
        local inIt
        if not st.held and (not self:RxShown(n) or rec.s) then
            n = n + 1
        else
            active, inIt = self:RxCollect(n)
            if #active == 0 then
                st.held = nil
                n = n + 1
            else
                -- Completion: a done side step (or one whose label the pointer passed) drops; a done step moves on.
                local changed = false
                for _, i in ipairs(active) do
                    local r = self:Rec(i)
                    if r.s then
                        local done = self:RxStepDone(i)
                        if not done and r.cw then
                            local target = self:Rec(r.cw)
                            if target and target.s then done = st.skip[r.cw] == true
                            else done = n > r.cw end
                        end
                        if done then st.skip[i] = true; changed = true end
                    end
                end
                if inIt and st.look ~= n and self:RxStepDone(n) then
                    n = n + 1
                    changed = true
                elseif not changed then
                    break
                end
            end
        end
    end
    self.rxActive = active
    return active
end

function Rx:RxActive() return self:RxSettle() end
function Rx:RxAt() self:RxSettle(); return self:RxState().at end
function Rx:RxFinished() self:RxSettle(); return self:RxState().finished == true end

-- Rows of step n still to do.
function Rx:RxOpenRows(n)
    local out = {}
    for _, r in ipairs(self:RxRows(n)) do
        if not self:RxRowDone(r) then out[#out + 1] = r end
    end
    return out
end
