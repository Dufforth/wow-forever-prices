-- Guide model, part 3: the leveling tracker, gold farming, errands, directions and auto flight.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Guide = DufforthTweaksHelperGuide
local Model = Guide.Model
local S = Guide._

-- ---- Leveling tracker (user, 2026-11-14): experience per hour, time to the next level, time per level ----
-- saved = { level, cur, active (seconds played this level), times = { [level] = seconds }, gained, played }.
-- Update(saved, now, level, cur, max) on every experience change; gaps over IDLE seconds (away, logged out)
-- don't count as playing time.
local IDLE = 300
Guide.TRACK_IDLE = IDLE

function Guide.TrackXP(saved, now, level, cur, max)
    saved.times = saved.times or {}
    local dt = saved.at and (now - saved.at) or 0
    if dt < 0 or dt > IDLE then dt = 0 end
    saved.at = now
    if saved.level then
        local gained
        if level > saved.level then
            gained = math.max(0, (saved.max or 0) - (saved.cur or 0)) + cur
            saved.times[saved.level] = math.floor((saved.active or 0) + dt + 0.5)
            saved.active = 0
        else
            gained = math.max(0, cur - (saved.cur or 0))
            saved.active = (saved.active or 0) + dt
        end
        saved.gained, saved.played = (saved.gained or 0) + gained, (saved.played or 0) + dt
    end
    saved.level, saved.cur, saved.max = level, cur, max
end

-- { perHour, toLevel (seconds), lastLevel = {level, seconds} } from what was tracked (nil parts when unknown).
function Guide.TrackSummary(saved)
    local out = {}
    if (saved.played or 0) >= 60 and (saved.gained or 0) > 0 then
        out.perHour = math.floor(saved.gained / saved.played * 3600 + 0.5)
        local left = (saved.max or 0) - (saved.cur or 0)
        if left > 0 then out.toLevel = math.floor(left / saved.gained * saved.played + 0.5) end
    end
    local last = saved.level and saved.times and saved.times[saved.level - 1]
    if last then out.lastLevel = { level = saved.level - 1, seconds = last } end
    return out
end

function Guide.Duration(seconds)
    seconds = math.floor(seconds or 0)
    if seconds >= 3600 then return string.format(L["%dh %02dm"], math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)) end
    return string.format("%dm", math.max(1, math.floor(seconds / 60 + 0.5)))
end

-- ---- Gold farming (explorer style, user 2026-11-14) ----
-- candidates = { {item, monster, chance %, x, y} }; price(item) -> copper or nil. Returns the best one and its
-- value per kill (copper), or the first one with value 0 when no price is known.
function Guide.FarmPick(candidates, price)
    local best, bestValue
    for _, c in ipairs(candidates or {}) do
        local value = (price and price(c[1]) or 0) * (c[3] or 0) / 100
        if not bestValue or value > bestValue then best, bestValue = c, value end
    end
    return best, bestValue or 0
end

-- ---- Errands: training, hearthstone, repairs, class quests (user, 2026-11-14) ----
-- state = { zone, level, train = {count, cost, trainer = {name, zone, x, y}}, classQuest = {id, title, giver, zone, x, y},
--           homeZone, sectionZone, sectionLeft, inn = {name, zone, x, y}, freeSlots, durability (0-1),
--           repair = {name, zone, x, y}, skipped = {key = true} }
-- Returns { {key, kind, action, zone, x, y, tip} } in the order to do them; only errands in your zone.
local ERRAND_ICONS = { repair = "Interface\\Icons\\Trade_BlackSmithing", train = "Interface\\Icons\\INV_Misc_Book_09",
    home = "Interface\\Icons\\INV_Misc_Rune_01", food = "Interface\\Icons\\INV_Misc_Food_15", classquest = "Interface\\GossipFrame\\AvailableQuestIcon" }
Guide.ERRAND_ICONS = ERRAND_ICONS
Guide.FOOD_MIN = 5 -- fewer than this many to eat (or drink, for mana users) and an innkeeper is near: buy some
Guide.HOME_MIN_STEPS = 12 -- a part of the route with at least this many steps left is worth setting your hearthstone in

function Guide.Errands(state)
    local out, skipped = {}, state.skipped or {}
    local function add(e) if not skipped[e.key] then e.icon = ERRAND_ICONS[e.kind]; out[#out + 1] = e end end
    local r = state.repair
    if r and r.zone == state.zone and ((state.freeSlots and state.freeSlots <= 2) or (state.durability and state.durability <= 0.3)) then
        add({ key = "repair:" .. r.name, kind = "repair", zone = r.zone, x = r.x, y = r.y,
              action = L["Sell junk and repair at "] .. S.Npc(r.name), tip = L["Your bags are full or your gear is worn"] })
    end
    local t = state.train
    if t and (t.count or 0) > 0 and t.trainer and t.trainer.zone == state.zone then
        add({ key = "train:" .. (state.level or 0), kind = "train", zone = t.trainer.zone, x = t.trainer.x, y = t.trainer.y,
              action = string.format(L["Train %d new spell%s at %s"], t.count, t.count == 1 and "" or "s", S.Npc(t.trainer.name)),
              tip = t.cost and (L["Costs "] .. t.cost) or nil })
    end
    local food, innHere = state.food, state.innHere
    if food and innHere and innHere.zone == state.zone then
        local lowFood, lowDrink = (food.food or 0) < Guide.FOOD_MIN, food.mana and (food.drink or 0) < Guide.FOOD_MIN
        if lowFood or lowDrink then
            local what = lowFood and lowDrink and L["food and water"] or (lowFood and "food" or "water")
            add({ key = "food:" .. innHere.name .. ":" .. (state.level or 0), kind = "food", zone = innHere.zone, x = innHere.x, y = innHere.y,
                  action = string.format(L["Buy %s at %s"], what, S.Npc(innHere.name)), tip = L["You're running low: the innkeeper sells some for your level"] })
        end
    end
    local inn = state.inn
    if inn and inn.zone == state.sectionZone and state.homeZone ~= state.sectionZone and (state.sectionLeft or 0) >= Guide.HOME_MIN_STEPS then
        add({ key = "home:" .. inn.zone, kind = "home", zone = inn.zone, x = inn.x, y = inn.y,
              action = L["Set your Hearthstone at "] .. S.Npc(inn.name), tip = L["You'll come back here: the Hearthstone saves the walk"] })
    end
    local cq = state.classQuest
    if cq and cq.zone == state.zone then
        add({ key = "cq:" .. cq.id, kind = "classquest", zone = cq.zone, x = cq.x, y = cq.y,
              action = string.format(L["Talk to %s: accept %s"], S.Npc(cq.giver or "?"), S.Quest(cq.title or "?")), tip = L["Class quest"] })
    end
    return out
end

-- ---- Directions: how to reach a step in another zone (user, 2026-11-13) ----
-- data.travel = { flights = {{name, zone, x, y, continent}}, continents = {zone = 0|1}, transports = {{kind, from, to}} }
-- The flight master for a zone that has none of its own (you arrive by zeppelin outside the city).
local CITY_FOR = { Durotar = "Orgrimmar", ["Tirisfal Glades"] = "Undercity", Mulgore = "Thunder Bluff" }

local function Near(points, x, y)
    local best, bestD
    for _, p in ipairs(points) do
        local d = (x and p[3]) and ((p[3] - x) ^ 2 + (p[4] - y) ^ 2) or 0
        if not bestD or d < bestD then best, bestD = p, d end
    end
    return best
end

local function FlightsIn(travel, zone)
    local out = {}
    for _, f in ipairs(travel.flights or {}) do
        if f[2] == zone or f[2] == CITY_FOR[zone] then out[#out + 1] = f end
    end
    return out
end

local function Leg(text, zone, x, y) return { text = text, zone = zone, x = x, y = y } end
local function At(zone, x, y) return string.format("(%s %d, %d)", zone, math.floor(x + 0.5), math.floor(y + 0.5)) end

Guide.NEAR_YARDS = 1500 -- closer than this (about 3.5 minutes on foot), no flight or ship: just run there

-- The legs to step i from where you are: { {text, zone, x, y} }, or nil when you're in its zone.
function Model:Directions(i)
    local travel, step = self.data.travel, self.steps[i]
    if not (travel and travel.continents and step) then return nil end
    local target, here = step[S.S_ZONE], self.game.zone()
    if not here or here == "" or here == target then return nil end
    -- Just across a zone border (user, 2026-11-14: harpies in sight, but "Fly from Devrak"): run, the arrow shows it.
    local sameLand = travel.continents[target] == nil or travel.continents[here] == nil or travel.continents[target] == travel.continents[here]
    local yards = sameLand and self.game.yardsTo and self.game.yardsTo(target, step[S.S_X], step[S.S_Y])
    if yards and yards <= Guide.NEAR_YARDS then return nil end
    local legs, from, fromX, fromY = {}, here, nil, nil
    if self.game.hearth then
        local home, ready = self.game.hearth()
        if ready and home == target then
            return { Leg(string.format(L["Hearthstone to %s"], home), nil, nil, nil) }
        end
    end
    local tc, pc = travel.continents[target], travel.continents[here]
    if tc and pc and tc ~= pc then
        local pick
        for _, t in ipairs(travel.transports or {}) do
            for _, way in ipairs({ { t[2], t[3] }, { t[3], t[2] } }) do
                local a, b = way[1], way[2]
                if a[5] == pc and b[5] == tc then
                    local score
                    local wd = self.game.worldDistance
                    local hz, hx, hy
                    if self.game.position then hz, hx, hy = self.game.position() end
                    local toDock = wd and wd(hz or here, hx, hy, a[2], a[3], a[4])
                    local fromDock = wd and wd(b[2], b[3], b[4], target, step[S.S_X], step[S.S_Y])
                    if toDock and fromDock then
                        -- By real distance: walk to the dock plus from the landing to the step (user, 2026-11-15: the
                        -- Ratchet boat to Booty Bay, then a run up the continent to Hillsbrad).
                        score = -(toDock + fromDock)
                    else
                        score = (b[2] == target and 3 or 0) + (a[2] == here and 2 or 0) + (t[1] == "zeppelin" and 1 or 0)
                    end
                    if not pick or score > pick.score then pick = { kind = t[1], a = a, b = b, score = score } end
                end
            end
        end
        if not pick then return nil end
        -- Short (user, 2026-11-15: "reduce the amount of text, like go to the Ratchet dock: go to Ratchet"); the arrow
        -- points at each leg, so no coordinates in the text.
        local function town(name) return (string.gsub(string.gsub(name or "?", " zeppelin tower$", ""), " dock$", "")) end
        -- Which zeppelin (guide log, 2026-11-16: "Go to Orgrimmar (zeppelin)" and the user boarded the Grom'gol one).
        legs[#legs + 1] = Leg(string.format(pick.kind == "boat" and L["Go to %s: %s boat"] or L["Go to %s: %s zeppelin"], town(pick.a[1]), town(pick.b[1])), pick.a[2], pick.a[3], pick.a[4])
        legs[#legs + 1] = Leg(string.format(pick.kind == "boat" and L["Boat to %s"] or L["Zeppelin to %s"], town(pick.b[1])), pick.b[2], pick.b[3], pick.b[4])
        from, fromX, fromY = pick.b[2], pick.b[3], pick.b[4]
    end
    if from ~= target then
        local to = Near(FlightsIn(travel, target), step[S.S_X], step[S.S_Y])
        local start = Near(FlightsIn(travel, from), fromX, fromY)
        local g = self.game
        if to and g.flightKnown and not g.flightKnown(to[2], to[3], to[4]) then
            to = nil -- you can't fly to a flight path you don't have yet
        end
        if not to then
            legs[#legs + 1] = Leg(string.format(L["Run to %s"], target),
                target, step[S.S_X], step[S.S_Y])
        elseif to and start and start ~= to then
            legs[#legs + 1] = Leg(string.format(L["Fly to %s"], to[2]),
                start[2], start[3], start[4])
        elseif to then
            legs[#legs + 1] = Leg(string.format(L["Fly to %s"], to[2]), to[2], to[3], to[4])
        end
    end
    return #legs > 0 and legs or nil
end

-- ---- Auto flight (user, 2026-11-14) ----
-- The flight master to fly to for step i: the one you have nearest the step, in its zone; nil when the step is
-- in the zone you're in or no flight path you have is there.
function Model:FlightTo(i)
    local travel, step, g = self.data.travel, self.steps[i], self.game
    if not (travel and step) then return nil end
    local target = step[S.S_ZONE]
    if target == g.zone() then return nil end
    local known = {}
    for _, f in ipairs(FlightsIn(travel, target)) do
        if not g.flightKnown or g.flightKnown(f[2], f[3], f[4]) then known[#known + 1] = f end
    end
    return Near(known, step[S.S_X], step[S.S_Y])
end

-- Which node of the flight map: nodes = { {index, name ("Crossroads, The Barrens"), type, dist (to the flight
-- master, if known)} }. A reachable node in the flight master's zone; with several, the nearest. nil if unsure.
function Guide.PickTaxiNode(nodes, zone)
    local options = {}
    for _, n in ipairs(nodes) do
        local place, region = string.match(n.name or "", "^(.-),%s*(.+)$")
        if n.type == "REACHABLE" and (region == zone or place == zone or n.name == zone) then options[#options + 1] = n end
    end
    if #options == 1 then return options[1].index end
    local best
    for _, n in ipairs(options) do
        if not n.dist then return nil end
        if not best or n.dist < best.dist then best = n end
    end
    return best and best.index or nil
end

-- A step at one specific place (an NPC, a flight master, an object, one named monster, an item lying in one
-- spot): the guide pins it and points the arrow there. Killing or looting across an area, or grinding, has no
-- single spot, so no pin (user, 2026-11-13: one pin for an area to kill in was confusing).
function Model:Pinpoint(i)
    local step = self.steps[i]
    if not step then return false end
    local kind = step[S.S_KIND]
    if kind == "accept" or kind == "turnin" or kind == "flight" or kind == "travel" or kind == "fly" or kind == "home" or kind == "farm" then return true end
    if kind ~= "do" then return false end
    local goal = self:Goal(i)
    if not goal then return false end
    local gk = goal[S.G_KIND]
    if goal[S.G_GUESSED] == 1 then return self:QuestieFor(i) ~= nil end -- no real place to point at, unless Questie has one
    if gk == "use" or gk == "explore" then return true end
    if (gk == "kill" or gk == "collect") and self:Loop(i) then return true end -- the arrow circles the loop
    if gk == "kill" then return (goal[S.G_COUNT] or 0) <= 1 end
    if gk == "collect" then return goal[S.G_SOURCE] == nil or goal[S.G_SOURCE] == "" or (goal[S.G_COUNT] or 0) <= 1 end -- one drop from one monster
    return false
end

-- Where a step is: zone, x, y and the map ID for a pin.
function Model:Place(i)
    local step = self.steps[i]
    if not step then return nil end
    local q = self:QuestieFor(i)
    if q then return q[1], q[2], q[3], self.data.uiMaps[q[1]] end
    return step[S.S_ZONE], step[S.S_X], step[S.S_Y], self.data.uiMaps[step[S.S_ZONE]]
end

-- A step whose place isn't in our data (a summoned monster like Echeyakee, an object with no spawn): Questie's place
-- for it, { zone, x, y, what }, or nil (user, 2026-11-14: "echeyakee does not have place i said use questie").
-- Asked once per quest (saved in self.questie).
function Model:QuestieFor(i)
    local step = self.steps[i]
    if not (step and step[S.S_KIND] == "do" and self.game.questieSpot) then return nil end
    local goal = self:Goal(i)
    if not (goal and goal[S.G_GUESSED] == 1) then return nil end
    self.questie = self.questie or {}
    local id = step[S.S_QUEST]
    if self.questie[id] == nil then
        local zone, x, y, what = self.game.questieSpot(id)
        self.questie[id] = (zone and x and y and self.data.uiMaps[zone]) and { zone, x, y, what } or false
    end
    return self.questie[id] or nil
end
