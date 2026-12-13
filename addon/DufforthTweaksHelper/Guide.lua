-- Dufforth Tweaks Helper, leveling guide: the model. Pure: it never calls the game directly.
--
-- The route (GuideData.lua) is a list of steps planned for a new character (catalog/build_route.py).
-- The model decides which step is current for YOU from a small game adapter (level, class, race,
-- completed quests, quest log, finished objectives, zone), so it works from any level: steps for
-- quests you did, gave up, or that are too low and lead nowhere are passed by. A low quest that
-- starts a chain up to your level is kept, with advice. The view (GuideUI.lua) only draws this.
--
-- adapter = { level(), classBit(), raceBit(), done(id), inLog(id), complete(id), zone(), logIds() }
--           optional objectiveDone(id, name): true/false for one objective (the game's line), nil if unknown
--           optional position(): zone, x, y (map %) where you stand: the nearest open objective comes first
--
-- Along the way (user, 2026-11-13): an objective whose monsters are all over the map (raptors, zhevras;
-- "wide" in the data) doesn't hold you up: you kill them while going to other quests. The guide asks
-- for it only when it must be done: before its turn-in or before the next part of the route.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Guide = {}
DufforthTweaksHelperGuide = Guide
local S = {}
DufforthTweaksHelperGuide._ = S -- private pieces shared by this module's files

-- Quest fields: title, level, minLevel, classes, type, prev, nextInChain, giver, {zone,x,y}, turnIn, {zone,x,y}, goals, gear, startItem, races
S.TITLE, S.LEVEL, S.MIN, S.CLASSES, S.KIND, S.PREV, S.NEXT, S.GIVER, S.GIVER_AT, S.TURNIN, S.TURNIN_AT, S.GOALS, S.GEAR, S.ITEM, S.RACES = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
-- 16: drop = { item name, monster, chance % } for a quest started by a dropped item, else 0
S.DROP = 16
-- Step fields: kind, quest, zone, x, y, level, text, objective (do steps)
S.S_KIND, S.S_QUEST, S.S_ZONE, S.S_X, S.S_Y, S.S_LEVEL, S.S_TEXT, S.S_GOAL = 1, 2, 3, 4, 5, 6, 7, 8
S.S_DEST = 9 -- fly / hearth: { zone, x, y } where you arrive
S.S_FARM = 10 -- farm (explorer style): { {item, monster, chance %, x, y}, ... } the addon picks from by price
Guide.STEP = { KIND = S.S_KIND, QUEST = S.S_QUEST, ZONE = S.S_ZONE, X = S.S_X, Y = S.S_Y, LEVEL = S.S_LEVEL, TEXT = S.S_TEXT, GOAL = S.S_GOAL }
-- Objective fields: kind, name, count, zone, x, y, source (who drops it), wide (monsters all over the map),
-- loop (spots to circle where they spawn: {{x, y}...}), monster min and max level, elite (1)
S.G_KIND, S.G_NAME, S.G_COUNT, S.G_X, S.G_Y, S.G_SOURCE, S.G_WIDE = 1, 2, 3, 5, 6, 7, 8
S.G_LOOP, S.G_LMIN, S.G_LMAX, S.G_ELITE = 9, 10, 11, 12
S.G_GUESSED, S.G_INSTANCE = 13, 14 -- no place in the data (put at the giver) / inside this dungeon (map id)
local NEAR_SPOT = 10 -- map % apart: objectives this close are one area, one block (was 4; user, 2026-11-14: "guide is
-- useless if make me do quest 1 by one")

S.LOW = 3          -- a quest this many levels below you (or more) is skipped unless it starts a worthwhile chain
S.GRAY = 6         -- a quest this many levels below you gives little: abandon it
Guide.GRAY = S.GRAY
local CHAIN_HOPS = 4   -- a chain counts if it reaches your level within this many quests
S.CLASS_BELOW = 5  -- class quests shown down to this many levels below you
S.CLASS_ABOVE = 1  -- and up to this many above (user: a level 30 quest at 27 is too early)
S.DUNGEON_BELOW, S.DUNGEON_ABOVE = 2, 5

-- Which route a race starts on (UnitRace's second value).
Guide.ROUTE_FOR_RACE = { Orc = L["Durotar"], Troll = L["Durotar"], Tauren = L["Mulgore"], Scourge = "Tirisfal Glades", Undead = "Tirisfal Glades" }
Guide.RACE_BITS = { Orc = 2, Scourge = 16, Undead = 16, Tauren = 32, Troll = 128 }

local Model = {}
Model.__index = Model

Guide.Model = Model

function Guide.NewModel(data, routeName, game, saved)
    local route = data.routes[routeName]
    saved.skipped = saved.skipped or {}
    -- RestedXP's routes run on its own step engine (GuideRx.lua, user 2026-11-27: "at 100%").
    local class = (route and route.rx and Guide.Rx) or Model
    return setmetatable({ routeName = routeName, data = data, steps = route and route.steps or {}, game = game, saved = saved, route = route,
        questline = route and route.guide and true or false, rxp = route and route.rxp and true or false }, class)
end

function Model:Quest(id) return self.data.quests[id] end

-- The highest level a chain reaches within CHAIN_HOPS quests from q (its own level if none).
function Model:ChainTop(id)
    local top, q, hops = 0, self:Quest(id), 0
    while q and hops <= CHAIN_HOPS do
        top = math.max(top, q[S.LEVEL])
        q, hops = self:Quest(q[S.NEXT]), hops + 1
    end
    return top
end

-- Done or in your log, counting what the steps before an upcoming one will have done (assume).
local function Done(g, id, assume) return g.done(id) or (assume and assume.done[id]) or false end
local function InLog(g, id, assume) return g.inLog(id) or (assume and assume.log[id]) or false end

-- Could you take this quest now (race, earlier quest)? Level is judged separately.
function Model:Open(id, assume)
    local q, g = self:Quest(id), self.game
    if not q then return false end
    if q[S.RACES] ~= 0 and math.floor(q[S.RACES] / g.raceBit()) % 2 ~= 1 then return false end
    if (q[S.CLASSES] or 0) ~= 0 and math.floor(q[S.CLASSES] / g.classBit()) % 2 ~= 1 then return false end -- another class's
    local prev = q[S.PREV]
    if prev > 0 and not Done(g, prev, assume) and not InLog(g, prev, assume) then return false end
    if prev < 0 and not InLog(g, -prev, assume) then return false end
    return true
end

-- Is a quest worth taking at your level? Low quests only when their chain reaches your level.
function Model:Worth(id)
    local q, level = self:Quest(id), self.game.level()
    if not q then return false end
    -- A questline guide you chose (Cozy Sleeping Bag, attunements): every quest counts, whatever your level (user,
    -- 2026-11-15: at level 20 the level-14 chain was skipped and the guide said "Route finished").
    if self.questline then return true end
    if q[S.LEVEL] > level - S.LOW then return true end
    return self:ChainTop(id) >= level - 1
end

-- The next step that isn't settled, from i on, for a travel step's look-ahead. Wide objectives (done along the way
-- until their hand-in) don't count, like in Current: one left open in the Barrens sent the guide back and forth
-- between "Go to The Barrens" and "Go to Dustwallow Marsh" (RestedXP-based route, 2026-11-24).
function Model:NextOpenAfter(i, assume)
    for j = i + 1, #self.steps do
        if self.steps[j][S.S_KIND] ~= "travel" and not self:Wide(j) and not self:Settled(j, assume) then return j end
    end
end

-- True when step i needs nothing from you (done, not for you, or passed by).
function Model:Settled(i, assume)
    if self.saved.skipped[i] then return true end
    local step, g = self.steps[i], self.game
    local kind, id = step[S.S_KIND], step[S.S_QUEST]
    if kind == "grind" then return g.level() > step[S.S_LEVEL] end
    -- RestedXP's route: a hearth, inn or flight behind where you've got to is passed by (2026-11-26).
    if kind == "fly" or kind == "hearth" or kind == "home" then return (self.rxp and i < self:Furthest()) or self:ShortcutSettled(i) end
    if kind == "farm" then return g.level() > step[S.S_LEVEL] + 1 or self:MovedOn(i) end -- optional: done once you move on
    if kind == "flight" then return g.flightKnown ~= nil and g.flightKnown(step[S.S_ZONE], step[S.S_X], step[S.S_Y]) and true or false end
    if kind == "travel" then
        if g.zone() == step[S.S_ZONE] then return true end
        local nextStep = self:NextOpenAfter(i, assume)
        return not nextStep or self.steps[nextStep][S.S_ZONE] ~= step[S.S_ZONE]
    end
    -- A quest you skipped by hand: its later steps go too.
    if self.saved.skippedQuests and self.saved.skippedQuests[id] then return true end
    if Done(g, id, assume) then return true end
    if kind == "accept" then
        if InLog(g, id, assume) then return true end
        -- RestedXP's route (user, 2026-11-26: "follow everything from rested xp"): a low quest is still taken while
        -- you follow the route; only one behind the furthest point you've reached is passed by (a level 14 in the
        -- Barrens isn't sent back to Mulgore).
        return not self:Open(id, assume) or (self.rxp and self:Behind(i)) or (not self.rxp and not self:Worth(id))
    end
    if not InLog(g, id, assume) then return true end -- never taken: nothing to do or turn in
    if kind == "do" then
        if assume and assume.log[id] then return false end
        if g.objectiveDone then
            local goal = self:Goal(i)
            local q = self:Quest(id)
            local finished = goal and g.objectiveDone(id, goal[S.G_NAME], goal, q and q[S.GOALS])
            if finished ~= nil then return finished end
        end
        return g.complete(id)
    end
    return false -- turnin: in your log, not done yet
end

-- A flight, hearthstone or set-home step (user, 2026-11-14: like RestedXP, which flies and hearths to save
-- time): done once you're where it takes you, once you've moved on (a later pick-up or hand-in is done), and a
-- hearthstone on cooldown is passed by (walk instead).
local ARRIVED = 15 -- map %
function Model:ShortcutSettled(i)
    self.saved.shortcuts = self.saved.shortcuts or {}
    if self.saved.shortcuts[i] then return true end -- done once stays done, wherever you walk afterwards
    local done = self:ShortcutNow(i)
    if done then self.saved.shortcuts[i] = true end
    return done
end

-- You've moved past step i: a pick-up or hand-in among the next steps is done.
-- The furthest step whose quest you've taken or turned in (RestedXP's route): where you are on it.
function Model:Furthest()
    if self.furthest then return self.furthest end
    local g, at = self.game, 0
    for j = #self.steps, 1, -1 do
        -- An accept you've taken, or a hand-in you've done (a quest in your log may be handed in far later).
        local kind, id = self.steps[j][S.S_KIND], self.steps[j][S.S_QUEST]
        if id and id ~= 0 and ((kind == "accept" and (Done(g, id) or InLog(g, id))) or (kind == "turnin" and Done(g, id))) then
            at = j; break
        end
    end
    self.furthest = at
    return at
end

-- RestedXP's route: an accept behind the furthest point you've reached is passed by, as RestedXP's own step
-- pointer moves on (a level 14 in the Barrens isn't sent back to Thunder Bluff).
function Model:Behind(i) return i < self:Furthest() end

function Model:MovedOn(i)
    local g = self.game
    for j = i + 1, math.min(#self.steps, i + 8) do
        local s = self.steps[j]
        if (s[S.S_KIND] == "accept" or s[S.S_KIND] == "turnin") and (Done(g, s[S.S_QUEST]) or (s[S.S_KIND] == "accept" and InLog(g, s[S.S_QUEST]))) then
            return true
        end
    end
    return false
end

function Model:ShortcutNow(i)
    local step, g = self.steps[i], self.game
    local kind = step[S.S_KIND]
    if self:MovedOn(i) then return true end
    if kind == "home" then
        local home = g.hearth and g.hearth()
        return home ~= nil and home == step[S.S_ZONE]
    end
    if kind == "hearth" and g.hearth then
        local _, ready = g.hearth()
        if not ready then return true end
    end
    local dest = step[S.S_DEST]
    if type(dest) ~= "table" then return true end
    if g.position then
        local zone, x, y = g.position()
        if zone == dest[1] and x and math.abs(x - dest[2]) <= ARRIVED and math.abs(y - dest[3]) <= ARRIVED then return true end
    end
    return false
end

-- The objective a do step works on, or nil.
function Model:Goal(i)
    local step = self.steps[i]
    if not step or step[S.S_KIND] ~= "do" then return nil end
    local q = self:Quest(step[S.S_QUEST])
    return q and q[S.GOALS] and q[S.GOALS][step[S.S_GOAL] or 1]
end

-- A quest's title as the game shows it (the client's language), else the route data's English title.
function Model:Title(id)
    local g = self.game
    local title = g and g.questTitle and g.questTitle(id)
    if title and title ~= "" then return title end
    local q = self:Quest(id)
    return q and q[S.TITLE] or ("#" .. tostring(id))
end

-- A do step whose monsters are all over the map: done along the way.
function Model:Wide(i)
    local goal = self:Goal(i)
    return goal ~= nil and goal[S.G_WIDE] == 1
end

-- The step by which along-the-way step i must be done: its quest's turn-in or the next part of the route.
function Model:Deadline(i)
    self.deadlines = self.deadlines or {}
    if self.deadlines[i] then return self.deadlines[i] end
    local id, section, at = self.steps[i][S.S_QUEST], self:SectionOf(i), #self.steps + 1
    for j = i + 1, #self.steps do
        local step = self.steps[j]
        if self:SectionOf(j) ~= section or (step[S.S_KIND] == "turnin" and step[S.S_QUEST] == id) then at = j; break end
    end
    self.deadlines[i] = at
    return at
end

-- Where the guide starts looking: a part you picked in the Guides menu or with Best (user, 2026-11-13).
function Model:Start()
    local at = tonumber(self.saved.startAt)
    if not at or at < 1 or at > #self.steps then return 1 end
    return math.floor(at)
end

function Model:SetStart(i) self.saved.startAt = i end

-- The step that fits you best now: the first open step in the first part of the route whose levels
-- still give you experience (it ends at or above your level), going by what you have done. With all
-- of those done, where the guide would be from the start.
function Model:Recommended()
    local level, keep = self.game.level(), self.saved.startAt
    self.saved.startAt = nil
    local pick
    for _, sec in ipairs(self:Sections()) do
        if (sec["to"] or 0) >= level then
            for i = sec.first, #self.steps do
                if not self:Wide(i) and not self:Settled(i) and self.steps[i][S.S_KIND] ~= "flight" then pick = i; break end
            end
            if pick then break end
        end
    end
    local result = pick or self:Current()
    self.saved.startAt = keep
    return result
end

function Model:Current()
    -- A flight path is asked for while you are in its part of the route; one behind you doesn't send you back.
    local first, flights, start = nil, {}, self:Start()
    for i = start, #self.steps do
        if not self:Wide(i) and not self:Settled(i) then
            if self.steps[i][S.S_KIND] == "flight" then
                flights[#flights + 1] = i
            else
                first = i
                for _, f in ipairs(flights) do
                    if self:SectionOf(f) == self:SectionOf(i) then first = f; break end
                end
                break
            end
        end
    end
    first = first or flights[1]
    local limit = first or #self.steps + 1
    for i = start, limit - 1 do
        if self:Wide(i) and not self:Settled(i) and self:Deadline(i) <= limit then return i end -- must be done now
    end
    local pick = self:Nearest(first)
    -- Sticky: an objective you're on stays your step until it's done; walking near another one doesn't switch it (user,
    -- 2026-11-15: "the quest log is changing while I'm moving so I cannot finish any quest").
    local s = self.saved.stickyStep -- in the saved route data: the box builds a new model on every refresh
    if s and s ~= pick and first and self.steps[s] and self.steps[s][S.S_KIND] == "do" and not self:Settled(s)
        and self.game.inLog(self.steps[s][S.S_QUEST]) and self:SectionOf(s) == self:SectionOf(first) then
        return s
    end
    self.saved.stickyStep = pick
    return pick
end

-- Of the objectives of quests in your log in this part of the route, the one nearest to you (user, 2026-11-13:
-- the route's order sent him back to town before a target next to him). Only when the current step is itself
-- such an objective, you stand in its zone, and the game tells where you are.
function Model:Nearest(first)
    local g = self.game
    if not (first and g.position) or self.steps[first][S.S_KIND] ~= "do" then return first end
    local zone, px, py = g.position()
    if not (zone and px) or self.steps[first][S.S_ZONE] ~= zone then return first end
    local section = self:SectionOf(first)
    local best, bestD = first, nil
    for i = first, #self.steps do
        local step = self.steps[i]
        if self:SectionOf(i) ~= section then break end
        if step[S.S_KIND] == "do" and g.inLog(step[S.S_QUEST]) and not self:Wide(i) and not self:Settled(i) then
            -- The real place: Questie's for a step our data only guessed (at its giver); a guess alone never counts as
            -- near (2026-11-15: Ishamuhale, guessed at Camp Taurajo where the user stood, jumped ahead of the route).
            local goal = self:Goal(i)
            local guessed = goal and goal[S.G_GUESSED] == 1 and not self:QuestieFor(i)
            local z, x, y = self:Place(i)
            if not guessed and z == zone and x then
                local d = (x - px) ^ 2 + (y - py) ^ 2
                if not bestD or d < bestD then best, bestD = i, d end
            end
        end
    end
    return best
end

-- Along-the-way steps you have in your log and haven't finished (not the current step).
function Model:Along()
    local out, current = {}, self:Current()
    for i = 1, #self.steps do
        if i ~= current and self:Wide(i) and not self:Settled(i) and self.game.inLog(self.steps[i][S.S_QUEST]) then out[#out + 1] = i end
    end
    return out
end

-- What doing step i will have done, for judging the steps after it.
local function Take(assume, step)
    local kind, id = step[S.S_KIND], step[S.S_QUEST]
    if kind == "accept" then assume.log[id] = true
    elseif kind == "turnin" then assume.done[id] = true; assume.log[id] = nil end
end

-- The current step and the next ones (up to n), as if you do each in turn: a quest picked up a step
-- earlier still has its objectives ahead, and one turned in opens its follow-up.
-- Along-the-way steps wait until their deadline comes.
function Model:Upcoming(n)
    local out, assume, current, waiting = {}, { log = {}, done = {} }, self:Current(), {}
    if not current then return out end
    local function flush(upTo)
        for k = #waiting, 1, -1 do
            if #out < n and self:Deadline(waiting[k]) <= upTo then out[#out + 1] = table.remove(waiting, k) end
        end
    end
    -- The current step first (it may be a nearer objective than the route's next), then the rest in order.
    out[1] = current
    Take(assume, self.steps[current])
    for i = 1, #self.steps do
        if #out >= n then break end
        if i == current then
            -- already first
        elseif i < self:Start() then
            -- before the part you chose to start from
        elseif i < current and not self:Wide(i) and (self.steps[i][S.S_KIND] == "flight" or self:Settled(i)) then
            -- behind you: a flight path you passed by
        elseif not self:Settled(i, assume) then
            if self:Wide(i) and i ~= current then
                waiting[#waiting + 1] = i
            else
                flush(i)
                if #out < n then out[#out + 1] = i; Take(assume, self.steps[i]) end
            end
        end
    end
    flush(#self.steps + 1)
    return out
end

-- Who you talk to for a pick-up or turn-in step (nil for other steps and item-started quests).
function Model:TalkTo(i)
    local step = self.steps[i]
    local q = step and self:Quest(step[S.S_QUEST])
    if not q then return nil end
    if step[S.S_KIND] == "accept" and type(q[S.DROP]) ~= "table" then return q[S.GIVER] end
    if step[S.S_KIND] == "turnin" then return q[S.TURNIN] end
    return nil
end

-- Two steps you can do as one: talking to the same NPC (hand in, pick up: one step per place, user
-- 2026-11-14), the same monsters (kill or drop), or objectives at the same spot.
function Model:Together(i, j)
    local ti, tj = self:TalkTo(i), self:TalkTo(j)
    if ti or tj then
        return ti ~= nil and ti == tj and self.steps[i][S.S_ZONE] == self.steps[j][S.S_ZONE]
    end
    local a, b = self:Goal(i), self:Goal(j)
    if not (a and b) or self.steps[i][S.S_ZONE] ~= self.steps[j][S.S_ZONE] then return false end
    local function mob(goal) return goal[S.G_KIND] == "kill" and goal[S.G_NAME] or (goal[S.G_SOURCE] ~= "" and goal[S.G_SOURCE]) or nil end
    if mob(a) and mob(a) == mob(b) then return true end
    if a[S.G_WIDE] == 1 or b[S.G_WIDE] == 1 then return true end -- all over the zone: done while doing the others
    local si, sj = self.steps[i], self.steps[j]
    return si[S.S_X] and sj[S.S_X] and math.abs(si[S.S_X] - sj[S.S_X]) <= NEAR_SPOT and math.abs(si[S.S_Y] - sj[S.S_Y]) <= NEAR_SPOT or false
end

-- The earlier open step that step i waits on (user, 2026-11-14: a hand-in showed as doable before its objectives
-- were done): a hand-in waits on its quest's objective steps, a pick-up on the quest before it in the chain.
-- Returns that step's index, true when the reason isn't a step of the route, or nil when nothing holds it.
function Model:WaitsFor(i)
    local step = self.steps[i]
    if not step then return nil end
    local kind, id, g = step[S.S_KIND], step[S.S_QUEST], self.game
    local wanted
    if kind == "turnin" then
        if not InLog(g, id) or g.complete(id) then return nil end
        wanted = function(s) return s[S.S_KIND] == "do" and s[S.S_QUEST] == id end
    elseif kind == "accept" then
        local q = self:Quest(id)
        local prev = q and tonumber(q[S.PREV]) or 0
        if prev <= 0 or Done(g, prev) then return nil end
        wanted = function(s) return (s[S.S_KIND] == "do" or s[S.S_KIND] == "turnin") and s[S.S_QUEST] == prev end
    else
        return nil
    end
    for j = 1, i - 1 do
        if wanted(self.steps[j]) and not self:Settled(j) then return j end
    end
    return kind == "turnin" and true or nil
end

-- The next n blocks: upcoming steps, with steps you can do as one put together.
Guide.TRIP_MAX = 8 -- objectives shown together in the first block
Guide.TRIP_SHOW = 6 -- trip cards at most (fits the screen)
-- flat: one block per step (user, 2026-11-15: "do not group the steps, show all of them in different rows"); the result's
-- .trip says how many of the first blocks are this trip (the steps to do before the next hand-in).
function Model:Blocks(n, flat)
    if flat then
        local out, seen = { trip = 0 }, {}
        local grouped = self:Blocks(n)
        local function add(i) if not seen[i] then seen[i] = true; out[#out + 1] = { i } end end
        for _, i in ipairs(grouped[1] or {}) do add(i) end
        if grouped[1] and self.steps[grouped[1][1]][S.S_KIND] == "do" then
            for _, i in ipairs(self:Along()) do add(i) end -- along the way: part of this trip
        end
        -- Only your zone (user, 2026-11-15: Barrens steps showed while in Hillsbrad), and at most TRIP_SHOW cards so it fits
        -- the screen: your step and the nearest ones in route order.
        local current = self:Current()
        local zone = (self.game.zone and self.game.zone()) or (current and self.steps[current][S.S_ZONE])
        local kept = {}
        for _, b in ipairs(out) do
            if b[1] == current or self.steps[b[1]][S.S_ZONE] == zone then kept[#kept + 1] = b end
        end
        if #kept > Guide.TRIP_SHOW then
            table.sort(kept, function(a, b)
                local da, db = math.abs(a[1] - (current or a[1])), math.abs(b[1] - (current or b[1]))
                if da ~= db then return da < db end
                return a[1] < b[1]
            end)
            for k = #kept, Guide.TRIP_SHOW + 1, -1 do seen[kept[k][1]] = nil; table.remove(kept, k) end
        end
        for k = #out, 1, -1 do out[k] = nil end
        for k, b in ipairs(kept) do out[k] = b end
        out.trip = #out
        -- In step order, so the route reads top to bottom (user, 2026-11-15: rows 390, 373, 368 were impossible to follow);
        -- the step the arrow points at is marked by the view, wherever it sits.
        table.sort(out, function(a, b) return a[1] < b[1] end)
        for k = 2, #grouped do for _, i in ipairs(grouped[k]) do add(i) end end
        while #out > out.trip + n do table.remove(out) end
        return out
    end
    local blocks = {}
    for _, i in ipairs(self:Upcoming(n * 4 + Guide.TRIP_MAX)) do
        local last = blocks[#blocks]
        -- The first block is the whole trip: every objective until the next hand-in or pick-up (user, 2026-11-14: "i want
        -- to see all the steps i should be doing before turn in a quest, remember i can do more than one quest at once").
        local trip = last and #blocks == 1 and self.steps[last[1]][S.S_KIND] == "do" and self.steps[i][S.S_KIND] == "do" and #last < Guide.TRIP_MAX
        if last and (trip or self:Together(last[1], i)) then last[#last + 1] = i
        elseif #blocks < n then blocks[#blocks + 1] = { i }
        else break end
    end
    -- Objectives all over the zone you'll do along the way belong to this trip too: in the top block, so even a small box
    -- shows every quest of the trip (user, 2026-11-14: "always display all the quests I need to do simultaneously").
    local top = blocks[1]
    if top and self.steps[top[1]][S.S_KIND] == "do" then
        local have = {}
        for _, b in ipairs(blocks) do for _, i in ipairs(b) do have[i] = true end end
        for _, i in ipairs(self:Along()) do
            if not have[i] and #top < Guide.TRIP_MAX + 4 then top[#top + 1] = i; have[i] = true end
        end
    end
    return blocks
end

-- Each step up to last: "done" (before the current step), "current", "open" (ahead) or "passed" (ahead,
-- but the guide will pass it by: gray, not open to you, skipped).
function Model:States(last)
    local states, current, assume = {}, self:Current(), { log = {}, done = {} }
    for i = 1, math.min(last, #self.steps) do
        if self.saved.skipped[i] then
            states[i] = "done" -- marked done by hand
        elseif not current or i < current then
            local open = not self:Settled(i)
            if not open then states[i] = "done"
            elseif self:Wide(i) then states[i] = "along"
            elseif self.steps[i][S.S_KIND] == "flight" then states[i] = "passed" -- a flight path behind you
            else states[i] = "open" end -- an objective left for later: you went to a nearer one first
        elseif self:Settled(i, assume) then states[i] = "passed"
        elseif i ~= current and self:Wide(i) then states[i] = "along"
        else
            states[i] = i == current and "current" or "open"
            Take(assume, self.steps[i])
        end
    end
    return states
end

-- ---- Sections: the route by zone, with the levels you have there ("12-16 The Barrens") ----
-- A visit shorter than this (a hub over a zone border) stays in the section around it.
local MIN_SECTION = 4

function Model:Sections()
    if self.sections then return self.sections end
    local runs = {}
    for i, step in ipairs(self.steps) do
        local run = runs[#runs]
        if run and run.zone == step[S.S_ZONE] then run.last = i
        else runs[#runs + 1] = { zone = step[S.S_ZONE], first = i, last = i } end
    end
    local out = {}
    for _, run in ipairs(runs) do
        local prev = out[#out]
        if prev and (prev.zone == run.zone or run.last - run.first + 1 < MIN_SECTION) then prev.last = run.last
        else out[#out + 1] = run end
    end
    self.sectionOf = {}
    for k, sec in ipairs(out) do
        sec["from"], sec["to"] = self.steps[sec.first][S.S_LEVEL], self.steps[sec.last][S.S_LEVEL]
        for i = sec.first, sec.last do self.sectionOf[i] = k end
    end
    self.sections = out
    return out
end

function Model:SectionOf(i)
    self:Sections()
    return self.sectionOf[i]
end

-- Steps behind you in section k, and its size (the green bar).
function Model:SectionProgress(k)
    local sec = self:Sections()[k]
    if not sec then return 0, 0 end
    local states, done = self:States(sec.last), 0
    for i = sec.first, sec.last do
        if states[i] == "done" then done = done + 1 end
    end
    return done, sec.last - sec.first + 1
end

-- The NPC you are talking to (vendor, trainer, gossip). UnitGUID("npc") can be a secret value while identities are
-- restricted, and string.match on one is an error; so a secret gives nothing (lint, 2026-12-11).
function Guide.NpcId()
    local guid = UnitGUID and UnitGUID("npc")
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    return tonumber(string.match(tostring(guid), "^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
