-- Your mining log (user, 2026-11-29: "add this in game so we review it frequently"): what you mine and where, how
-- long you stand at each listed spot, and the hostile mobs you meet there. Read only: it never acts for you.
-- It learns Forever's real nodes and mobs from your own play, which no outside source gives.

local Log = {}
DufforthTweaksHelperMiningLog = Log

local REACH = 150   -- yards from a listed spot that count as being there
local TICK = 5      -- seconds between "where am I" checks
local MINES = 2000  -- kept; the oldest go first

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local m = DufforthTweaksHelperDB.mining or {}
    m.mines, m.spots, m.seen = m.mines or {}, m.spots or {}, m.seen or {}
    DufforthTweaksHelperDB.mining = m
    return m
end

local function Now() return time and time() or 0 end

local function Secret(v) return issecretvalue and v ~= nil and issecretvalue(v) end

local function XY(v)
    if not v then return nil end
    if v.GetXY then return v:GetXY() end
    return v.x, v.y
end

-- continent, north, west (yards) of a point on a zone map (x, y from 0 to 1).
function Log.World(map, x, y)
    if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local continent, pos = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
    local n, w = XY(pos)
    if not n then return nil end
    return continent, n, w
end

-- Your map and position (0 to 1), or nil where the game hides it (dungeons).
function Log.Player()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local ok, pos = pcall(function() return map and C_Map.GetPlayerMapPosition(map, "player") end)
    local x, y = XY(ok and pos or nil)
    if not x or Secret(x) then return nil end
    return map, x, y
end

function Log.Key(spot) return spot.map .. ":" .. spot.x .. ":" .. spot.y end

local function Distance(spot, continent, n, w)
    local c, sn, sw = Log.World(spot.map, spot.x / 100, spot.y / 100)
    if not sn or c ~= continent then return nil end
    return math.sqrt((sn - n) ^ 2 + (sw - w) ^ 2)
end

-- The listed spot you're standing at (the nearest within REACH), or nil.
function Log.Here()
    local data = DufforthTweaksHelperMiningData
    local map, x, y = Log.Player()
    if not (data and map) then return nil end
    local continent, n, w = Log.World(map, x, y)
    if not n then return nil end
    local best, near = nil, REACH
    for _, spot in ipairs(data.spots) do
        local d = Distance(spot, continent, n, w)
        if d and d <= near then best, near = spot, d end
    end
    return best
end

local function Record(spot)
    local db, key = DB(), Log.Key(spot)
    db.spots[key] = db.spots[key] or { seconds = 0, nodes = 0, items = {}, mobs = {} }
    return db.spots[key]
end

-- Counts the time since the last check when both ends were at the same spot.
local lastKey, lastAt
function Log.Tick()
    local spot = Log.Here()
    local key, now = spot and Log.Key(spot), Now()
    if spot then
        local r = Record(spot)
        if key == lastKey and now - lastAt <= TICK * 2 then r.seconds = r.seconds + (now - lastAt) end
    end
    lastKey, lastAt = key, now
end

-- A loot window on an ore node: kind, spawn id and object id are in the source's GUID.
function Log.Loot()
    local data = DufforthTweaksHelperMiningData
    if not (data and GetNumLootItems and GetLootSourceInfo) then return end
    local nodes = {} -- guid -> { ore, items }
    for slot = 1, GetNumLootItems() do
        local guid = GetLootSourceInfo(slot)
        if guid and not Secret(guid) then
            local kind, object = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
            local ore = kind == "GameObject" and data.objects[tonumber(object)]
            local link = ore and GetLootSlotLink and GetLootSlotLink(slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            if ore then
                nodes[guid] = nodes[guid] or { ore = ore, object = tonumber(object), items = {} }
                if id then
                    local _, _, count = GetLootSlotInfo(slot)
                    nodes[guid].items[id] = (nodes[guid].items[id] or 0) + (count or 1)
                end
            end
        end
    end
    local db = DB()
    for guid, node in pairs(nodes) do
        if not db.seen[guid] or Now() - db.seen[guid] > 120 then
            local map, x, y = Log.Player()
            db.mines[#db.mines + 1] = { t = Now(), ore = node.ore, object = node.object, items = node.items, map = map,
                x = x and math.floor(x * 1000 + 0.5) / 10, y = y and math.floor(y * 1000 + 0.5) / 10 }
            while #db.mines > MINES do table.remove(db.mines, 1) end
            local spot = Log.Here()
            if spot then
                local r = Record(spot)
                r.nodes = r.nodes + 1
                for id, count in pairs(node.items) do r.items[id] = (r.items[id] or 0) + count end
            end
        end
        db.seen[guid] = Now()
    end
end

-- A unit you target, mouse over or see a nameplate of while at a spot: kept if it's hostile (red).
function Log.Unit(unit)
    if not (UnitExists and UnitExists(unit) and UnitCanAttack("player", unit)) then return end
    if UnitIsDead and UnitIsDead(unit) then return end
    local reaction, guid = UnitReaction(unit, "player"), UnitGUID(unit)
    if not guid or Secret(guid) or Secret(reaction) or not reaction or reaction > 3 then return end
    local npc = tonumber((guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")))
    local spot = npc and Log.Here()
    if not spot then return end
    local class = UnitClassification and UnitClassification(unit)
    local name, level = UnitName(unit), UnitLevel(unit)
    if Secret(name) or Secret(level) or Secret(class) then return end -- hidden in combat: nothing to keep
    Record(spot).mobs[npc] = { name = name, level = level,
        elite = (class == "elite" or class == "rareelite" or class == "worldboss") or nil }
end

-- Your numbers for a spot: seconds and minutes there, nodes mined, items, kinds of hostile mob and their levels.
function Log.Stats(spot)
    local r = DB().spots[Log.Key(spot)] or { seconds = 0, nodes = 0, items = {}, mobs = {} }
    local out = { seconds = r.seconds, minutes = math.floor(r.seconds / 60 + 0.5), nodes = r.nodes, items = r.items,
        mobs = 0, elite = 0, names = {} }
    for _, mob in pairs(r.mobs) do
        out.mobs = out.mobs + 1
        out.names[#out.names + 1] = mob.name
        if mob.elite then out.elite = out.elite + 1 end
        if mob.level and mob.level > 0 then
            out.low = math.min(out.low or mob.level, mob.level)
            out.high = math.max(out.high or mob.level, mob.level)
        end
    end
    return out
end

-- Logging runs only while Mining is a tab of the window (the Menu's own tab list); it was taken out of the window on
-- 2026-12-06, so by default nothing is registered and no timer runs. Without the Menu loaded (tests), it runs.
function Log.Active()
    local kit = DufforthTweaksHelperMenuKit
    if not (kit and kit.TABS) then return true end
    for _, name in ipairs(kit.TABS) do if name == "Mining" then return true end end
    return false
end

local events = CreateFrame("Frame")
Log.events = events
local started
function Log.Sync()
    if started or not Log.Active() then return end
    started = true
    for _, e in ipairs({ "LOOT_OPENED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED" }) do
        pcall(events.RegisterEvent, events, e)
    end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(TICK, function() pcall(Log.Tick) end) end
end
pcall(events.RegisterEvent, events, "PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_LOGIN" then pcall(Log.Sync)
    elseif event == "LOOT_OPENED" then pcall(Log.Loot)
    elseif event == "PLAYER_TARGET_CHANGED" then pcall(Log.Unit, "target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then pcall(Log.Unit, "mouseover")
    else pcall(Log.Unit, unit) end
end)
