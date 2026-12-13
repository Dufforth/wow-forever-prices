-- RestedXP step engine, part 2: points and the arrow, game events, the step list and the box's model calls.

local Guide = DufforthTweaksHelperGuide
local Model = Guide.Model
local Rx = Guide.Rx
local Rs = Rx._

-- ---- Points: reached, walked in order, looped (map.lua) ----
local function Key(n, k) return n .. ":" .. k end

function Rx:RxPointLive(n, k, p)
    if self:RxState().reached[Key(n, k)] then return false end
    if not self:RxApplies(p[Rs.P_TAG]) then return false end
    local parent = p[Rs.P_PARENT]
    if parent and self.steps[parent] and self:RxRowDone(parent) then return false end
    return true
end

-- The arrow's point: the first live point of the active steps in order, low-priority points last; a loop step's
-- points start again once all are reached. Also marks the points you stand on: a stop point anywhere, a walk-through
-- point only when the arrow is on it.
function Rx:RxPoint()
    local active, st, g = self:RxActive(), self:RxState(), self.game
    local function pick(low)
        for _, n in ipairs(active) do
            for k, p in ipairs(self:Rec(n).pt or {}) do
                local kind = p[Rs.P_KIND]
                local arrow = kind ~= Rs.PIN and ((kind == Rs.LOW) == low)
                if arrow and self:RxPointLive(n, k, p) then return n, k, p end
            end
        end
    end
    local n, k, p = pick(false)
    if not n then n, k, p = pick(true) end
    if not n then
        local again = false
        for _, i in ipairs(active) do
            if self:Rec(i).loop then
                for j, q in ipairs(self:Rec(i).pt or {}) do
                    if q[Rs.P_KIND] == Rs.THROUGH or q[Rs.P_KIND] == Rs.WAYPOINT then st.reached[Key(i, j)] = nil; again = true end
                end
            end
        end
        if again then n, k, p = pick(false) end
    end
    return n, k, p
end

function Rx:RxReach()
    local g, st = self.game, self:RxState()
    if not g.yardsTo then return false end
    local moved = false
    local an, ak = self:RxPoint()
    for _, n in ipairs(self:RxActive()) do
        for k, p in ipairs(self:Rec(n).pt or {}) do
            local kind, radius = p[Rs.P_KIND], p[Rs.P_RADIUS]
            local walk = kind == Rs.THROUGH or kind == Rs.WAYPOINT
            if radius and (kind == Rs.STOP or (walk and an == n and ak == k)) and self:RxPointLive(n, k, p) then
                local d = g.yardsTo(p[Rs.P_ZONE], p[Rs.P_X], p[Rs.P_Y])
                if d and d <= radius then
                    st.reached[Key(n, k)] = true
                    if kind == Rs.STOP and p[Rs.P_PARENT] then st.reached[p[Rs.P_PARENT]] = true end
                    moved = true
                end
            end
        end
    end
    if moved then self.rxActive = nil end
    return moved
end

-- Where the arrow points: { zone, x, y, kind = "spirit" | "corpse" | "point", step, row }, or nil.
function Rx:RxArrow()
    local g = self.game
    if g.ghost and g.ghost() then
        local deathskip = false
        for _, n in ipairs(self:RxActive()) do
            if self:Rec(n).dz then deathskip = true end
        end
        if deathskip and g.yardsTo then
            local best, bestD
            for _, h in ipairs(self.data.spirit or {}) do
                local d = g.yardsTo(h[1], h[2], h[3])
                if d and (not bestD or d < bestD) then best, bestD = h, d end
            end
            if best then return { zone = best[1], x = best[2], y = best[3], kind = "spirit", text = best[4] } end
        end
        if not deathskip and g.corpse then
            local z, x, y = g.corpse()
            if z and x then return { zone = z, x = x, y = y, kind = "corpse" } end
        end
    end
    for _ = 1, 8 do if not self:RxReach() then break end end
    local n, k, p = self:RxPoint()
    if not n then return nil end
    return { zone = p[Rs.P_ZONE], x = p[Rs.P_X], y = p[Rs.P_Y], kind = "point", step = n, point = k, row = p[Rs.P_PARENT] or self:Rec(n).a,
             stop = p[Rs.P_KIND] == Rs.STOP, radius = p[Rs.P_RADIUS] }
end

-- ---- Events the game reports: lines done by doing them (hearthstone cast, taxi, a window opened, a spell cast,
-- resurrected at a Spirit Healer, a new flight path) ----
local EVENT_KINDS = { hearth = "hearth", vendor = "vendor", trainer = "trainer", stable = "stable", bank = "bank", cast = "cast",
                      resurrect = "deathskip", taxi = "fly", flightpath = "flight", home = "home" }
function Rx:RxMark(event, arg)
    local kind = EVENT_KINDS[event]
    if not kind then return false end
    local st, marked = self:RxState(), false
    for _, n in ipairs(self:RxActive()) do
        for _, r in ipairs(self:RxOpenRows(n)) do
            local row = self.steps[r]
            local a = row[Rs.S_ARG] or {}
            local fits = row[Rs.S_KIND] == kind
            if fits and kind == "cast" and arg then
                fits = false
                for _, s in ipairs(a.s or {}) do fits = fits or s == arg end
            end
            if fits and (kind == "vendor" or kind == "trainer") and arg and (a.npc or 0) > 0 then fits = a.npc == arg end
            if fits then st.marks[r] = true; marked = true end
        end
    end
    if marked then self.rxActive, self.rowsOf = nil, nil end
    return marked
end

-- The active steps' NPCs and monsters for the target macro (RestedXP's .target / .mob / .unitscan).
function Rx:RxTargets()
    local out, seen = {}, {}
    for _, n in ipairs(self:RxActive()) do
        local rec = self:Rec(n)
        for _, list in ipairs({ rec.mob or {}, rec.us or {}, rec.tg or {} }) do
            for _, name in ipairs(list) do
                if not seen[name] then seen[name] = true; out[#out + 1] = name end
            end
        end
    end
    return out
end

-- Names the nameplate scan looks for: name -> "mob" (.mob), "us" (.unitscan: rare, with a sound), "tg" (.target).
function Rx:RxScanNames()
    local out = {}
    for _, n in ipairs(self:RxActive()) do
        local rec = self:Rec(n)
        for _, kind in ipairs({ "us", "mob", "tg" }) do
            for _, name in ipairs(rec[kind] or {}) do out[name] = out[name] or kind end
        end
    end
    return out
end

-- Map and minimap pins (RestedXP's map.lua): every live point of the active steps, in order, with its step number;
-- .arrow on the one the arrow points at. Points of kind PIN (map only) are included, reached ones are not.
-- Walk-through points (".goto x,y,25,0") and ".waypoint" lead the arrow but get no pin, as RestedXP's hidePin
-- (functions.lua); `all` gives them too, for the route lines.
function Rx:RxPins(all)
    local an, ak = self:RxPoint()
    local out = {}
    for _, n in ipairs(self:RxActive()) do
        local rec = self:Rec(n)
        for k, p in ipairs(rec.pt or {}) do
            local hidden = p[Rs.P_KIND] == Rs.THROUGH or p[Rs.P_KIND] == Rs.WAYPOINT
            if p[Rs.P_X] and (all or not hidden) and self:RxPointLive(n, k, p) then
                out[#out + 1] = { n = n, k = k, zone = p[Rs.P_ZONE], x = p[Rs.P_X], y = p[Rs.P_Y], kind = p[Rs.P_KIND],
                                  row = p[Rs.P_PARENT] or rec.a, arrow = n == an and k == ak }
            end
        end
    end
    return out
end

-- Lines between the points of one step, in order (RestedXP draws a step's path on the map).
function Rx:RxPinLines(pins)
    local out = {}
    for k = 2, #(pins or {}) do
        local a, b = pins[k - 1], pins[k]
        if a.n == b.n and a.zone == b.zone then out[#out + 1] = { a, b } end
    end
    return out
end

-- ---- The step list: one row per RestedXP step ----
-- "current" (the pointer's step), "along" (an active side step), "done", "open", "passed" (not for you).
function Rx:RxStepState(n)
    local rec = self:Rec(n)
    if not rec or not self:RxShown(n) or #self:RxRows(n) == 0 then return "passed" end
    local st = self:RxState()
    for _, s in ipairs(self:RxActive()) do
        if s == n then return n == st.at and "current" or "along" end
    end
    if rec.s then
        if st.skip[n] or self:RxStepDone(n) then return "done" end
        return "open"
    end
    if n < (st.at or 1) then return "done" end
    return self:RxStepTicked(n) and "done" or "open" -- a step ahead: its conditions count once the pointer gets there
end

-- Every line of step n done (by the game or ticked)?
function Rx:RxStepTicked(n)
    local rows = self:RxRows(n)
    if #rows == 0 then return false end
    for _, r in ipairs(rows) do
        if not self:RxRowDone(r) then return false end
    end
    return true
end

-- The list row's check box: ticks every open line of the step; when all are done, unticks the ones you ticked.
function Rx:RxToggleWhole(n)
    local st = self:RxState()
    local rows = self:RxRows(n)
    if self:RxStepTicked(n) then
        for _, r in ipairs(rows) do st.marks[r] = nil; self.saved.skipped[r] = nil end
    else
        for _, r in ipairs(rows) do if not self:RxRowDone(r) then st.marks[r] = true end end
    end
    self.rxActive = nil
end

-- At login, drop the other starts' RestedXP routes from memory (GuideData holds all six as text and builds a route's
-- tables the first time it is read: tools/build_addon_guide.py; about 57 MB if all six were built). Their part names stay in data.pruned for the Guides menu; picking one needs a /reload.
-- Questline guides (not RestedXP routes) stay. Returns how many routes this call dropped.
function Guide.PruneRoutes(data, keep)
    local routes = data and data.routes
    if not routes then return 0 end
    data.pruned = data.pruned or {}
    local drop = {}
    for name, route in pairs(routes) do
        if route.rxp and not keep[name] then drop[#drop + 1] = name end
    end
    for _, name in ipairs(drop) do
        local route = routes[name]
        data.pruned[name] = { parts = route.parts or {}, races = route.races }
        routes[name] = nil
        if data.text then data.text[name] = nil end -- a route not yet built: its text goes too
    end
    return #drop
end

-- Auto accept / turn-in: only the quests of the active steps (RestedXP's questAccept / questTurnIn lists).
function Rx:RxAutoQuest(id, kind)
    for _, n in ipairs(self:RxActive()) do
        for _, r in ipairs(self:RxOpenRows(n)) do
            local row = self.steps[r]
            if row[Rs.S_QUEST] == id and row[Rs.S_KIND] == kind then return true end
        end
    end
    return false
end

-- Gossip skip (RestedXP's .skipgossip): true, or its arguments { npc id, option, option... }, of the first active step.
function Rx:RxGossip()
    for _, n in ipairs(self:RxActive()) do
        local gs = self:Rec(n).gs
        if gs then return type(gs) == "table" and gs or true end
    end
    return false
end

-- ---- The box's model calls, from the engine ----
function Rx:Current()
    local active = self:RxActive()
    local at = self:RxState().at
    for _, n in ipairs(active) do
        if n == at then
            local open = self:RxOpenRows(n)
            if open[1] then return open[1] end
        end
    end
    for _, n in ipairs(active) do
        local open = self:RxOpenRows(n)
        if open[1] then return open[1] end
    end
    local st = self:RxState()
    if st.look and st.look == st.at then return self:RxRows(st.at)[1] end
    return nil
end

-- Rows: the active steps' open lines (side steps first, as RestedXP lists them), then the next steps' lines.
function Rx:Upcoming(n)
    local out = {}
    for _, s in ipairs(self:RxActive()) do
        for _, r in ipairs(self:RxOpenRows(s)) do if #out < n then out[#out + 1] = r end end
    end
    local at, recs = self:RxState().at, self.route.rx
    for s = at + 1, #recs do
        if #out >= n then break end
        if self:RxShown(s) and not self:Rec(s).s then
            for _, r in ipairs(self:RxRows(s)) do if #out < n then out[#out + 1] = r end end
        end
    end
    return out
end

-- One card per RestedXP step, as its own window lists them: the active steps' open lines (side steps first), then the
-- next steps (n more cards); .trip = how many cards are active steps.
function Rx:Blocks()
    -- Only the active steps, like RestedXP's current steps frame (2026-11-27 screenshot: our next-step cards made the
    -- box look different); the steps ahead are in the list below.
    local out = { trip = 0 }
    for _, s in ipairs(self:RxActive()) do
        if (self:RxOpenRows(s)[1] or s == self:RxState().look) and not self:Rec(s).hw then out[#out + 1] = self:RxRows(s) end
    end
    out.trip = #out
    return out
end

-- The RestedXP step number of row i (the box's cards and list show it).
function Rx:RxStepOf(i) return self.steps[i] and self.steps[i][Rs.S_STEP] end

-- Items to use for the active steps (RestedXP's active item frame: .use lines), first first.
function Rx:RxItems()
    local out, seen = {}, {}
    for _, n in ipairs(self:RxActive()) do
        for _, r in ipairs(self:RxOpenRows(n)) do
            local row = self.steps[r]
            local id = row[Rs.S_KIND] == "use" and (row[Rs.S_ARG] or {}).i
            if id and id > 0 and not seen[id] then seen[id] = true; out[#out + 1] = id end
        end
    end
    return out
end

function Rx:States(last)
    local states, st = {}, self:RxState()
    local active, current = {}, {}
    for _, n in ipairs(self:RxActive()) do active[n] = true end
    current[st.at or 0] = true
    for i = 1, math.min(last, #self.steps) do
        local n = self.steps[i][Rs.S_STEP]
        local mine = self:RxShown(n) and self:RxApplies(self:Arg(i).lt)
        if not mine then states[i] = "passed"
        elseif self:RxRowDone(i) then states[i] = "done"
        elseif active[n] then states[i] = current[n] and "current" or "along"
        elseif n < (st.at or 1) then states[i] = "done"
        else states[i] = "open" end
    end
    return states
end

function Rx:Settled(i)
    local n = self.steps[i] and self.steps[i][Rs.S_STEP]
    if not n then return true end
    if not (self:RxShown(n) and self:RxApplies(self:Arg(i).lt)) then return true end
    if self:RxRowDone(i) then return true end
    local active = false
    for _, s in ipairs(self:RxActive()) do active = active or s == n end
    return not active and n < (self:RxState().at or 1)
end

function Rx:WaitsFor() return nil end
function Rx:Along() return {} end
function Rx:AlsoHere() return {} end
function Rx:OffRoute() return {} end

-- Skip: the pointer one step on (RestedXP: click the next step); Back: where it was.
-- A step you chose by hand (previous, next, a part picked) stays until RestedXP itself moves (st.manual); one that
-- is already done stays on screen (st.look). User, 2026-11-28: "the buttons to go next and back does not work": each
-- redraw snapped back to RestedXP's step, and a done step moved on at once.
function Rx:Skip()
    local st = self:RxState()
    self:RxSettle()
    st.back[#st.back + 1] = st.at
    st.at, st.held, st.finished = (st.at or 1) + 1, nil, nil
    st.manual, st.look = true, nil
    self.rxActive = nil
end

function Rx:Back()
    local st = self:RxState()
    self:RxSettle()
    local n = table.remove(st.back)
    if not n or n >= (st.at or 1) then -- nothing to return to: the step before
        n = (st.at or 1) - 1
        while n >= 1 and (not self:RxShown(n) or self:Rec(n).s) do n = n - 1 end
        if n < 1 then return end
    end
    st.at, st.held, st.finished = n, nil, nil
    st.manual = true
    st.look = self:RxStepDone(n) and n or nil
    -- Its side steps come back too.
    for i = n, #self.route.rx do if st.skip[i] then st.skip[i] = nil end end
    self.rxActive = nil
end

-- A row picked in the list (or a part in the Guides menu): the pointer goes to its step.
function Rx:SetStart(i)
    local n = self.steps[i] and self.steps[i][Rs.S_STEP]
    if n then self:RxGoTo(n) end
end

-- The pointer to step n (a part picked in the Guides menu, a step in the list); its later side steps open again.
function Rx:RxGoTo(n)
    local st = self:RxState()
    if not self:Rec(n) then return end
    st.back[#st.back + 1] = st.at
    st.at, st.held, st.finished = n, nil, nil
    st.manual, st.look = true, nil
    for j = n, #self.route.rx do st.skip[j] = nil end
    self.rxActive = nil
end

function Rx:Start() return 1 end

-- Where a new character of your level joins: the first row of that step.
function Rx:Recommended()
    local n = self:RxJoin()
    local rec = self:Rec(n)
    while rec and not rec.a do n = n + 1; rec = self:Rec(n) end
    return rec and rec.a or 1
end

-- A line ticked by hand ("+" lines, or one you did without the guide), or unticked.
function Rx:ToggleStep(i)
    if not self.steps[i] then return end
    local st = self:RxState()
    if st.marks[i] or self.saved.skipped[i] then st.marks[i] = nil; self.saved.skipped[i] = nil else st.marks[i] = true end
    self.rxActive = nil
end

-- Sections: RestedXP's parts ("1-6 Durotar"), their first and last rows.
local sectionsOf = setmetatable({}, { __mode = "k" }) -- per route: parts never change, models are rebuilt on every refresh
function Rx:Sections()
    if self.sections then return self.sections end
    local kept = sectionsOf[self.route]
    if kept and kept.rx == self.route.rx and kept.parts == self.route.parts and kept.steps == #self.steps then
        self.sections, self.sectionOf = kept.out, kept.of
        return kept.out
    end
    local out, byPart = {}, {}
    for n, rec in ipairs(self.route.rx) do
        if rec.a then
            local sec = byPart[rec.p]
            if not sec then
                local name = (self.route.parts or {})[rec.p + 1] or ""
                local lo, hi, zone = string.match(name, "^(%d+)%-(%d+)%s+(.+)$")
                sec = { first = rec.a, last = rec.b, ["from"] = tonumber(lo) or 1, ["to"] = tonumber(hi) or 60, zone = zone or name, part = rec.p }
                byPart[rec.p] = sec
                out[#out + 1] = sec
            end
            sec.last = rec.b
        end
    end
    self.sectionOf = {}
    for k, sec in ipairs(out) do
        for i = sec.first, sec.last do self.sectionOf[i] = k end
    end
    self.sections = out
    sectionsOf[self.route] = { rx = self.route.rx, parts = self.route.parts, steps = #self.steps, out = out, of = self.sectionOf }
    return out
end
