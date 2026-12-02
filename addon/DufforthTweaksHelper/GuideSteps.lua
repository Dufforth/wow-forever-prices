-- Guide model, part 2: the arrow, skipping, class and dungeon quests, your quest log, how a step reads (presenter, tips, Describe).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Guide = DufforthTweaksHelperGuide
local Model = Guide.Model
local S = Guide._

-- ---- The arrow ----
-- Which way to turn and how far: positions as world (north, west) yards; facing in radians from north,
-- turning left is +. Returns the angle to turn (left +, -pi..pi) and the distance.
function Guide.Bearing(pn, pw, tn, tw, facing)
    local dn, dw = tn - pn, tw - pw
    local rel = math.atan2(dw, dn) - (facing or 0)
    while rel > math.pi do rel = rel - 2 * math.pi end
    while rel <= -math.pi do rel = rel + 2 * math.pi end
    return rel, math.sqrt(dn * dn + dw * dw)
end

-- Time to cover a distance at a speed (yards a second; standing still counts as running, 7).
function Guide.Eta(distance, speed)
    -- The game may hand addons a hidden ("secret") speed: comparing it errors and stopped the box refreshing (log,
    -- 2026-11-14). Checked before any comparison.
    if type(speed) ~= "number" or (issecretvalue and issecretvalue(speed)) or speed <= 0 then speed = 7 end
    local seconds = math.floor(distance / speed + 0.5)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local CITIES = { Orgrimmar = true, ["Thunder Bluff"] = true, Undercity = true }

-- The route by zone, for the Guides menu: one part per stay in a zone, "11-14 The Barrens"
-- (user, 2026-11-13: 10-level brackets were too big). City visits fold into the part before them,
-- and back-to-back parts in the same zone merge. { {from, to, zone, first = first section, title} }
function Model:ZoneParts()
    local out = {}
    for k, sec in ipairs(self:Sections()) do
        local p = out[#out]
        if p and (CITIES[sec.zone] or p.zone == sec.zone) then
            p["to"] = math.max(p["to"], sec["to"])
        else
            out[#out + 1] = { ["from"] = sec["from"], ["to"] = sec["to"], zone = sec.zone, first = k }
        end
    end
    for _, p in ipairs(out) do p.title = Guide.SectionTitle(p) end
    return out
end

function Guide.SectionTitle(sec)
    if not sec then return "" end
    if sec["from"] == sec["to"] then return string.format("%d %s", sec["from"], sec.zone) end
    return string.format("%d-%d %s", sec["from"], sec["to"], sec.zone)
end

-- Advice for a step: a chain worth starting, a level to reach first.
function Model:Note(i)
    local step = self.steps[i]
    if not step or step[S.S_KIND] ~= "accept" then return nil end
    local q, level = self:Quest(step[S.S_QUEST]), self.game.level()
    if not q then return nil end
    if q[S.MIN] > level then return string.format(L["Needs level %d: do other quests or grind first."], q[S.MIN]) end
    if q[S.LEVEL] <= level - S.LOW then
        return string.format(L["Low, but it starts a chain up to level %d: worth doing."], self:ChainTop(step[S.S_QUEST]))
    end
end

function Model:Skip()
    local i = self:Current()
    if not i then return end
    self.saved.skipped[i] = true
    local id = self.steps[i][S.S_QUEST]
    if id and id > 0 and self.steps[i][S.S_KIND] == "accept" then
        self.saved.skippedQuests = self.saved.skippedQuests or {}
        self.saved.skippedQuests[id] = true
    end
    self.saved.lastSkipped = i
end

-- Mark one step done by hand (you did it without the guide), or undo that.
function Model:ToggleStep(i)
    if not self.steps[i] then return end
    if self.saved.skipped[i] then self.saved.skipped[i] = nil else self.saved.skipped[i] = true end
end

function Model:Back()
    local i = self.saved.lastSkipped
    if not i then return end
    self.saved.skipped[i] = nil
    local id = self.steps[i][S.S_QUEST]
    if id and self.saved.skippedQuests then self.saved.skippedQuests[id] = nil end
    self.saved.lastSkipped = nil
end

local function Entry(id, q, data)
    local at = q[S.GIVER_AT] or {}
    return { id = id, title = q[S.TITLE], level = q[S.LEVEL], giver = q[S.GIVER], at = at, zone = at[1], x = at[2], y = at[3],
             dungeon = data and data.extras and data.extras.dungeonOf and data.extras.dungeonOf[id] }
end

-- Class quests for your class you can take now, lowest first (at most 3).
function Model:ClassQuests()
    local out, g, level = {}, self.game, self.game.level()
    for _, id in ipairs(self.data.extras.class or {}) do
        local q = self:Quest(id)
        if q and math.floor(q[S.CLASSES] / g.classBit()) % 2 == 1 and q[S.MIN] <= level and q[S.LEVEL] >= level - S.CLASS_BELOW
            and q[S.LEVEL] <= level + S.CLASS_ABOVE
            and not g.done(id) and not g.inLog(id) and self:Open(id) then
            out[#out + 1] = Entry(id, q, self.data)
        end
    end
    table.sort(out, function(a, b) return a.level < b.level end)
    while #out > 3 do table.remove(out) end
    return out
end

-- Dungeon quests near your level you can pick up.
function Model:DungeonQuests()
    local out, g, level = {}, self.game, self.game.level()
    for _, id in ipairs(self.data.extras.dungeon or {}) do
        local q = self:Quest(id)
        if q and q[S.MIN] <= level and q[S.LEVEL] >= level - S.DUNGEON_BELOW and q[S.LEVEL] <= level + S.DUNGEON_ABOVE
            and not g.done(id) and not g.inLog(id) and self:Open(id) then
            out[#out + 1] = Entry(id, q, self.data)
        end
    end
    table.sort(out, function(a, b) return a.level < b.level end)
    return out
end

-- ---- Your quest log, not just the route (user, 2026-11-14: Chen's Empty Keg starts from a random drop, so the route
-- can't plan it; its Savannah Lion Tusks could be done with Prowlers of the Barrens) ----
Guide.ALSO_NEAR = 8 -- map %: another quest's objective this close to your step is "also here"

local function Unfinished(g, id, goal, goals)
    if g.complete(id) then return false end
    if g.objectiveDone then
        local done = g.objectiveDone(id, goal[S.G_NAME], goal, goals)
        if done ~= nil then return not done end
    end
    return true
end

-- Other quests in your log with an objective at step i's spot, on the same monsters, or all over the zone:
-- { {quest, title, name, kind, source} }.
function Model:AlsoHere(i)
    local step, g = self.steps[i], self.game
    if not (step and g.logIds) then return {} end
    local zone, x, y, own = step[S.S_ZONE], step[S.S_X], step[S.S_Y], step[S.S_QUEST]
    local mine = self:Goal(i)
    local mob = mine and (mine[S.G_KIND] == "kill" and mine[S.G_NAME] or mine[S.G_SOURCE]) or nil
    local along = {}
    for _, k in ipairs(self:Along()) do along[self.steps[k][S.S_QUEST]] = true end -- already listed "along the way"
    local out = {}
    for _, id in ipairs(g.logIds()) do
        local q = self:Quest(id)
        if id ~= own and q and type(q[S.GOALS]) == "table" then
            for _, goal in ipairs(q[S.GOALS]) do
                if goal[4] == zone and Unfinished(g, id, goal, q[S.GOALS]) then
                    local near = x and goal[S.G_X] and math.abs(goal[S.G_X] - x) <= Guide.ALSO_NEAR and math.abs(goal[S.G_Y] - y) <= Guide.ALSO_NEAR
                    local same = mob and mob ~= "" and (goal[S.G_SOURCE] == mob or (goal[S.G_KIND] == "kill" and goal[S.G_NAME] == mob))
                    local wide = goal[S.G_WIDE] == 1 and not along[id]
                    if near or same or wide then
                        out[#out + 1] = { quest = id, title = self:Title(id), name = goal[S.G_NAME], kind = goal[S.G_KIND], source = goal[S.G_SOURCE], goal = goal, goals = q[S.GOALS] }
                    end
                end
            end
        end
    end
    return out
end

-- Quests in your log this route never plans: { {id, title, level, zone, x, y, giver = what to do there} }, the
-- place being the first open objective, or the hand-in once it's complete.
function Model:OffRoute()
    local g = self.game
    if not g.logIds then return {} end
    if not self.routeQuests then
        self.routeQuests = {}
        for _, st in ipairs(self.steps) do self.routeQuests[st[S.S_QUEST]] = true end
    end
    local out = {}
    for _, id in ipairs(g.logIds()) do
        local q = self:Quest(id)
        if q and not self.routeQuests[id] and not (q[S.CLASSES] and q[S.CLASSES] > 0) then
            local e = { id = id, title = q[S.TITLE], level = q[S.LEVEL] }
            if g.complete(id) then
                local at = q[S.TURNIN_AT] or {}
                e.zone, e.x, e.y, e.giver = at[1], at[2], at[3], L["Turn in to "] .. tostring(q[S.TURNIN])
            else
                for _, goal in ipairs(type(q[S.GOALS]) == "table" and q[S.GOALS] or {}) do
                    if goal[S.G_X] and Unfinished(g, id, goal, q[S.GOALS]) then
                        e.zone, e.x, e.y = goal[4], goal[S.G_X], goal[S.G_Y]
                        e.giver = goal[S.G_NAME] .. ((goal[S.G_SOURCE] or "") ~= "" and (L[" from "] .. goal[S.G_SOURCE]) or "")
                        break
                    end
                end
            end
            if not e.zone and g.questieSpot then -- no place in our data: Questie's (user, 2026-11-14)
                e.zone, e.x, e.y, e.giver = g.questieSpot(id)
            end
            out[#out + 1] = e
        end
    end
    return out
end

-- Quests in your log that went gray (little experience left): worth abandoning.
function Model:GrayInLog()
    local out, level = {}, self.game.level()
    for _, id in ipairs(self.game.logIds()) do
        local q = self:Quest(id)
        if q and q[S.LEVEL] <= level - S.GRAY then out[#out + 1] = Entry(id, q, self.data) end
    end
    return out
end

-- ---- Presenter: how a step reads (no frames, so it's tested like the model) ----
-- User (2026-11-13): show whether a step is kill, loot, use an object or talk to an NPC, names
-- highlighted, with the game's own progress lines, several steps at a time.
local ICONS = {
    accept = "Interface\\GossipFrame\\AvailableQuestIcon", turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
    -- Swords to kill, a bag to loot, a gear to use (like Questie). Centered game icons, not the mouse cursors: the cursor
    -- art sits in a corner of its square, so it never lined up with the text (user, 2026-11-14).
    kill = "Interface\\Icons\\Ability_DualWield", loot = "Interface\\Icons\\INV_Misc_Bag_10",
    use = "Interface\\Icons\\INV_Misc_Gear_01", explore = "Interface\\Icons\\INV_Misc_Map_01",
    travel = "Interface\\Icons\\Ability_Rogue_Sprint", grind = "Interface\\Icons\\Ability_DualWield",
    flight = "Interface\\Icons\\Ability_Mount_Wyvern_01",
    hearth = "Interface\\Icons\\INV_Misc_Rune_01", home = "Interface\\Icons\\INV_Misc_Rune_01",
}
Guide.ICONS = ICONS

-- With Questie installed, its yellow objective icons, so the box matches Questie's map (user, 2026-11-14: "use same
-- icons as questie, that should be the yellow one"); without it, the game's own.
local OWN_ICONS = { kill = ICONS.kill, loot = ICONS.loot, use = ICONS.use, grind = ICONS.grind }
local QUESTIE_ICONS = { kill = "Interface\\AddOns\\Questie\\Icons\\slay", loot = "Interface\\AddOns\\Questie\\Icons\\loot",
    use = "Interface\\AddOns\\Questie\\Icons\\object", grind = "Interface\\AddOns\\Questie\\Icons\\slay" }
function Guide.UseQuestieIcons(on)
    for kind, path in pairs(on and QUESTIE_ICONS or OWN_ICONS) do ICONS[kind] = path end
end

-- An icon inside a line of text: as tall as the text and centred on it; game icons are cropped to their art.
function Guide.Inline(path)
    if not path then return "" end
    -- The game's square icons are cropped to hide their border; an addon's own (Questie's round ones) are not.
    if string.find(path, "\\Icons\\", 1, true) and not string.find(path, "\\AddOns\\", 1, true) then
        return "|T" .. path .. ":0:0:0:0:64:64:5:59:5:59|t"
    end
    return "|T" .. path .. ":0|t"
end
function S.Quest(text) return "|cffffd100" .. text .. "|r" end

-- ---- Objectives in any client language (user, 2026-11-14: Spanish clients) ----
-- The game's objective lines are in the client's language, the route data is English. First by name (English
-- clients); then, when loose (a non-English client), by kind and order among the quest's objectives, then by count.
local GAME_KIND = { monster = "kill", item = "collect", object = "use", event = "explore" }
local function Loose()
    local loc = DufforthTweaksHelperLocale
    return loc ~= nil and loc.spanish == true
end
Guide.Loose = Loose

-- The index in list (the game's {text, type, numRequired, finished}) of data objective goal, or nil.
function Guide.MatchObjective(list, goal, goals, loose)
    if type(list) ~= "table" or type(goal) ~= "table" then return nil end
    local name = goal[S.G_NAME]
    if name and name ~= "" then
        for k, o in ipairs(list) do
            if o.text and string.find(o.text, name, 1, true) then return k end
        end
    end
    if loose == nil then loose = Loose() end
    if not loose then return nil end
    local rank, same = 0, 0
    for _, g in ipairs(type(goals) == "table" and goals or {}) do
        if g[S.G_KIND] == goal[S.G_KIND] then
            same = same + 1
            if g == goal then rank = same end
        end
    end
    local candidates = {}
    for k, o in ipairs(list) do
        if GAME_KIND[o.type] == goal[S.G_KIND] then candidates[#candidates + 1] = k end
    end
    if rank > 0 and #candidates == same then return candidates[rank] end
    local hit
    for k, o in ipairs(list) do
        if o.numRequired and o.numRequired == goal[S.G_COUNT] and (o.type == nil or GAME_KIND[o.type] == goal[S.G_KIND]) then
            if hit then hit = nil; break end
            hit = k
        end
    end
    if hit then return hit end
    if type(goals) == "table" and #list == #goals then
        for k, g in ipairs(goals) do if g == goal then return k end end
    end
    return nil
end

-- The name in a game objective line ("Raptor Head: 3/8", "3/8 Raptor Head", "Cabeza de raptor: 3/8").
function Guide.ObjectiveName(text)
    local s = tostring(text or "")
    s = s:gsub("%s*%d+%s*/%s*%d+%s*", " "):gsub("%s*:%s*$", ""):gsub("^%s*:%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s or nil
end
function S.Npc(text) return "|cff40ff40" .. text .. "|r" end
local function Thing(text) return "|cffff8040" .. text .. "|r" end

-- ---- Tips (user, 2026-11-14: one short line on what to expect, from the data) ----
-- How far above (+) or below (-) the ground the NPC of step i stands, in yards, or nil (user, 2026-11-14: Darsok
-- Swiftdagger on top of the Crossroads tower; under him the arrow said "You are here" and no NPC was in sight).
function Model:Lift(i)
    local step = self.steps[i]
    if not step then return nil end
    local kind = step[S.S_KIND]
    local q = (kind == "accept" or kind == "turnin") and self:Quest(step[S.S_QUEST])
    local at = q and q[kind == "accept" and S.GIVER_AT or S.TURNIN_AT]
    local lift = type(at) == "table" and tonumber(at[4]) or nil
    if not lift or lift == 0 then return nil end
    return lift, q[kind == "accept" and S.GIVER or S.TURNIN] -- and the NPC's name
end

function Guide.LiftText(lift)
    if not lift then return nil end
    if lift > 0 then
        return string.format(L["Up high: %d yd above the ground (a tower or upper floor): take the ramp or stairs up"], lift)
    end
    return string.format(L["Down low: %d yd below the ground (a cave, cellar or underground): find the way down"], -lift)
end

function Guide.Tip(model, i)
    local step = model.steps[i]
    if not step then return nil end
    local kind = step[S.S_KIND]
    local lift = Guide.LiftText(model:Lift(i))
    if lift then
        local rest = Guide.TipOf(model, i, step, kind)
        return rest and (lift .. ". " .. rest) or lift
    end
    return Guide.TipOf(model, i, step, kind)
end

function Guide.TipOf(model, i, step, kind)
    if kind == "do" then
        local g = model:Goal(i)
        if not g then return nil end
        local parts = {}
        local lo, hi = tonumber(g[S.G_LMIN]) or 0, tonumber(g[S.G_LMAX]) or 0
        if lo > 0 then parts[#parts + 1] = lo == hi and (L["lvl "] .. lo) or string.format(L["lvl %d-%d"], lo, hi) end
        if g[S.G_ELITE] == 1 then parts[#parts + 1] = L["elite: bring friends"] end
        if g[S.G_KIND] == "collect" and g[S.G_SOURCE] and g[S.G_SOURCE] ~= "" and (g[S.G_COUNT] or 0) > 1 then
            parts[#parts + 1] = string.format(L["~%d kills"], g[S.G_COUNT])
        end
        local loop = model:Loop(i)
        if loop then parts[#parts + 1] = string.format(L["%d spots on the map"], #loop) end
        if g[S.G_INSTANCE] and g[S.G_INSTANCE] ~= 0 then
            local dungeon = model.data.extras and model.data.extras.dungeonOf and model.data.extras.dungeonOf[step[S.S_QUEST]]
            parts[#parts + 1] = "inside " .. (dungeon or L["the dungeon"]) .. L[": bring a group"]
        end
        if g[S.G_GUESSED] == 1 then
            local q = model:QuestieFor(i)
            parts[#parts + 1] = q and L["spot from Questie"] or L["spot unknown: read the quest"]
        end
        if g[S.G_WIDE] == 1 then parts[#parts + 1] = L["all over the zone"] end
        if #parts == 0 then return nil end
        local text = table.concat(parts, ", ")
        return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
    elseif kind == "flight" then
        return L["Talk to the flight master once, so you can fly here later"]
    elseif kind == "fly" then
        return L["Faster than walking there"]
    elseif kind == "hearth" then
        return L["Saves the walk back; on cooldown, just walk"]
    elseif kind == "farm" then
        return L["Gold, not experience: stay as long as you like, then tick it or just move on"]
    elseif kind == "home" then
        return L["You'll come back here: the hearthstone brings you"]
    elseif kind == "accept" then
        local q = model:Quest(step[S.S_QUEST])
        if q and q[S.LEVEL] and q[S.LEVEL] >= model.game.level() + 3 then
            return string.format(L["Level %d quest: hard for you now"], q[S.LEVEL])
        end
    end
    return nil
end

-- The spots to circle for a kill or loot step ({{x, y}...}), or nil.
function Model:Loop(i)
    local g = self:Goal(i)
    local loop = g and g[S.G_LOOP]
    if type(loop) == "table" and #loop >= 2 then return loop end
    return nil
end

-- ---- Flight time (user, 2026-11-15: "add the fly time remaining when im flying in the guide") ----
-- The game doesn't say how long a flight takes: a time you flew on that route before, else the distance at 25 yards a
-- second, paths bending (x1.2), plus 20 s to take off and land.
function Guide.FlightEstimate(saved, from, to, yards)
    local known = saved and from and to and saved[from .. "|" .. to]
    if known then return known end
    return math.floor((yards or 0) * 1.2 / 25 + 20 + 0.5)
end

function Guide.FlightLeft(startedAt, total, now)
    return math.max(0, math.floor(startedAt + total - now + 0.5))
end

-- ---- The guide log (user, 2026-11-14: "save logs of whats happening in the game and with the app configuration so
-- you can understand how to solve issues"): lines "time kind: message" in the saved file, newest last. ----
Guide.LOG_MAX = 500

function Guide.LogAdd(log, kind, message, stamp)
    log.entries = log.entries or {}
    local e = log.entries
    e[#e + 1] = (stamp and (stamp .. " ") or "") .. kind .. ": " .. tostring(message)
    while #e > Guide.LOG_MAX do table.remove(e, 1) end
end

-- A state (the arrow, the step, the settings): written only when it changes. True when written.
function Guide.LogChange(log, key, kind, message, stamp)
    log.last = log.last or {}
    if log.last[key] == message then return false end
    log.last[key] = message
    Guide.LogAdd(log, kind, message, stamp)
    return true
end

-- ---- Step numbers on the world map (user, 2026-11-14) ----
-- "188-189, 192" for the steps at one spot; long lists end with "+".
function Guide.StepLabel(steps)
    local sorted = {}
    for _, i in ipairs(steps) do sorted[#sorted + 1] = i end
    table.sort(sorted)
    local parts, k = {}, 1
    while k <= #sorted do
        local j = k
        while j < #sorted and sorted[j + 1] == sorted[j] + 1 do j = j + 1 end
        parts[#parts + 1] = j > k and (sorted[k] .. "-" .. sorted[j]) or tostring(sorted[k])
        k = j + 1
    end
    if #parts > 3 then return table.concat(parts, ", ", 1, 3) .. "+" end
    return table.concat(parts, ", ")
end

Guide.PIN_NEAR = 1.5 -- map %: steps this close share one pin (the map passes how far pins would touch on screen)
-- entries = { {step, x, y} } in route order -> { {x, y, steps = {...}, label, title, more} }, one pin per spot.
-- label: the first step there only (user, 2026-11-14: "249-250+" on the map was unreadable); title: all of them, for the
-- hover; more: how many other steps are at that pin.
function Guide.MapPins(entries, nearX, nearY)
    nearX, nearY = nearX or Guide.PIN_NEAR, nearY or nearX or Guide.PIN_NEAR
    local pins = {}
    for _, e in ipairs(entries) do
        local pin
        for _, p in ipairs(pins) do
            if math.abs(p.x - e[2]) <= nearX and math.abs(p.y - e[3]) <= nearY then pin = p; break end
        end
        if pin then pin.steps[#pin.steps + 1] = e[1] else pins[#pins + 1] = { x = e[2], y = e[3], steps = { e[1] } } end
    end
    for _, p in ipairs(pins) do
        local first = p.steps[1]
        for _, i in ipairs(p.steps) do if i < first then first = i end end
        p.label, p.title, p.more = tostring(first), Guide.StepLabel(p.steps), #p.steps - 1
    end
    return pins
end

local LOOP_NEAR = 3 -- map %: this close to a loop spot, the arrow moves on to the next one
-- The loop spot to head for: k (1-based) until you reach it, then the next one (round and round).
function Guide.NextLoopSpot(loop, k, x, y)
    k = (k and k >= 1 and k <= #loop) and k or 1
    local spot = loop[k]
    if x and spot and math.abs(spot[1] - x) <= LOOP_NEAR and math.abs(spot[2] - y) <= LOOP_NEAR then
        k = k % #loop + 1
    end
    return k
end

-- Experience a same-level monster gives (Classic: level x 5 + 45) and the kills to fill `left` experience.
function Guide.KillsFor(level, left)
    if not (level and left) or left <= 0 then return 0 end
    return math.ceil(left / (level * 5 + 45))
end

-- A part of the route planned for a higher level than yours: "planned for level N" with the kills it takes
-- (user, 2026-11-14: level checkpoints). nil when you're on track.
function Model:Checkpoint(i)
    local step, g = self.steps[i], self.game
    if not step or step[S.S_KIND] == "grind" then return nil end
    local level, planned = g.level(), step[S.S_LEVEL] or 0
    if planned <= level + 1 then return nil end
    local cur, max = 0, 0
    if g.xp then cur, max = g.xp() end
    local left = (max or 0) - (cur or 0)
    for l = level + 1, planned - 2 do left = left + (l * 100 + 300) end -- rough: the levels after this one
    return { level = planned - 1, kills = Guide.KillsFor(level, left) }
end

-- { kind, icon, action, lines = { {text, finished} }, note } for step i. objectives: the game's list for
-- the step's quest ({text, finished}), or nil.
function Guide.Describe(model, i, objectives)
    local step = model.steps[i]
    if not step then return nil end
    local kind, id = step[S.S_KIND], step[S.S_QUEST]
    local q = model:Quest(id)
    local d = { kind = kind, lines = {}, note = model:Note(i) }
    local drop = q and type(q[S.DROP]) == "table" and q[S.DROP]
    if kind == "accept" and drop then
        -- Started by a dropped item: loot it, then right-click it (the view offers a button for that).
        if model.game.hasItem and model.game.hasItem(q[S.ITEM]) then
            d.kind, d.useItem = "use", q[S.ITEM]
            d.action = string.format(L["Right-click %s in your bags: starts %s"], Thing(drop[1]), S.Quest(model:Title(id)))
        else
            d.kind = "loot"
            local chance = drop[3] < 100 and string.format(L[" |cffaaaaaa(%d%% drop)|r"], math.floor(drop[3] + 0.5)) or ""
            d.action = string.format(L["Loot %s from %s%s: starts %s"], Thing(drop[1]), Thing(drop[2]), chance, S.Quest(model:Title(id)))
        end
    elseif kind == "accept" and q then
        d.action = string.format(L["Talk to %s: accept %s"], S.Npc(q[S.GIVER]), S.Quest(model:Title(id)))
    elseif kind == "turnin" and q then
        d.action = string.format(L["Turn in %s to %s"], S.Quest(model:Title(id)), S.Npc(q[S.TURNIN]))
    elseif kind == "do" and q then
        local index = step[S.S_GOAL] or 1
        local goal = q[S.GOALS] and q[S.GOALS][index]
        local goalKind = goal and goal[S.G_KIND] or "kill"
        -- The game's line for this objective: its count goes into the action ("Loot Notched Rib 3/5 from ..."),
        -- not a second line that repeats the name (user, 2026-11-13). Green when done.
        local count, shownName = "", nil
        if objectives then
            local own = Guide.MatchObjective(objectives, goal, q[S.GOALS])
            -- Not found by its English name: show the game's own name for it (a Spanish client).
            if own and goal and objectives[own].text and not string.find(objectives[own].text, goal[S.G_NAME] or "", 1, true) then
                shownName = Guide.ObjectiveName(objectives[own].text)
            end
            own = own or (objectives[index] and index)
            for k, o in ipairs(objectives) do
                if not own or k == own then
                    local have, need = string.match(o.text or "", "(%d+)%s*/%s*(%d+)")
                    if own and have then
                        count = string.format(o.finished and " |cff40ff40%s/%s|r" or " |cffffffff%s/%s|r", have, need)
                    else
                        d.lines[#d.lines + 1] = { text = o.text, finished = o.finished and true or false }
                    end
                end
            end
        end
        if goalKind == "collect" then
            d.kind = "loot"
            local from = goal[S.G_SOURCE] and goal[S.G_SOURCE] ~= "" and (L[" from "] .. Thing(goal[S.G_SOURCE])) or ""
            d.action = string.format(L["Loot %s%s%s"], Thing(shownName or goal[S.G_NAME]), count, from)
        elseif goalKind == "use" then
            d.kind = "use"
            d.action = L["Use "] .. Thing(shownName or goal[S.G_NAME]) .. count
        elseif goalKind == "explore" then
            d.kind = "explore"
            d.action = L["Explore the marked area"] .. count
        else
            d.kind = "kill"
            if goal then
                d.action = count ~= "" and (L["Kill "] .. Thing(shownName or goal[S.G_NAME]) .. count) or string.format(L["Kill %d %s"], goal[S.G_COUNT], Thing(goal[S.G_NAME]))
            else
                d.action = (step[S.S_TEXT] or "") .. count
            end
        end
        d.quest = model:Title(id) -- shown in the block's header
        if goal and goal[S.G_WIDE] == 1 then d.wide = true end
    elseif kind == "travel" then
        d.action = L["Go to "] .. S.Npc(step[S.S_ZONE])
    elseif kind == "flight" then
        local who = string.match(step[S.S_TEXT] or "", "from (.+)$") or L["the flight master"]
        d.action = string.format(L["Talk to %s: get the flight path"], S.Npc(who))
    elseif kind == "fly" then
        local from, to = string.match(step[S.S_TEXT] or "", "^Fly from (.+) to (.+)$")
        d.kind = "flight"
        d.action = string.format(L["Talk to %s: fly to %s"], S.Npc(from or L["the flight master"]), S.Npc(to or "?"))
    elseif kind == "hearth" then
        local dest = step[S.S_DEST]
        d.kind, d.useItem, d.useLabel = "hearth", 6948, L["Hearthstone"]
        d.action = L["Use your Hearthstone"] .. (type(dest) == "table" and (L[": back to "] .. S.Npc(dest[1])) or "")
    elseif kind == "farm" then
        local g = model.game
        local pick, value = Guide.FarmPick(step[S.S_FARM], g.price)
        d.kind, d.farm = "loot", pick
        if pick then
            local item = g.itemName and g.itemName(pick[1]) or "loot"
            local worth = value > 0 and g.money and string.format(L[" |cffaaaaaa(about %s a kill at auction prices)|r"], g.money(math.floor(value))) or ""
            d.action = string.format(L["Optional: farm %s from %s%s"], Thing(item), Thing(pick[2]), worth)
        else
            d.action = L["Optional: farm here for gold"]
        end
    elseif kind == "home" then
        local who = string.match(step[S.S_TEXT] or "", "at (.+)$") or L["the innkeeper"]
        d.kind = "home"
        d.action = string.format(L["Talk to %s: make this inn your home"], S.Npc(who))
    else
        d.action = step[S.S_TEXT]
    end
    if kind == "grind" and model.game.xp then
        local cur, max = model.game.xp()
        local target = tonumber(string.match(step[S.S_TEXT] or "", "level (%d+)")) or step[S.S_LEVEL]
        if cur and max and max > 0 then
            d.action = string.format(L["Grind here to level %d |cffaaaaaa(%d%% into %d, about %d kills to go)|r"], target,
                math.floor(cur / max * 100), model.game.level(), Guide.KillsFor(model.game.level(), max - cur))
        end
    end
    d.tip = Guide.Tip(model, i)
    local check = Model.Checkpoint(model, i)
    if check then
        d.checkpoint = string.format("Planned for level %d+: kill monsters on the way (about %d kills)", check.level, check.kills)
    end
    d.icon = ICONS[d.kind] or ICONS.kill
    return d
end
