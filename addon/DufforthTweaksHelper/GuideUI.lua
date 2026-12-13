-- Dufforth Tweaks Helper, leveling guide: the view and controller.
--
-- GameAdapter reads the real game for the model (Guide.lua). The guide box (dark, like Zygor) shows:
--   a top strip with < step number > (Back / Skip), a map pin and close button; the active steps as
--   blocks (Step N and where, an action icon, what to do with names highlighted, the game's own
--   progress lines, advice), the current one colored by what you do (kill red, loot amber...); a green
--   bar with your progress through this part of the route; class or dungeon quests to pick up; a bar
--   named by levels and zone ("12-16 The Barrens") with Done / Next toggles and < > to browse parts;
--   that part's steps as a list that scrolls with the mouse wheel.
-- The box moves (drag, or Move pieces) and resizes from its corner. A waypoint arrow points at the
-- current step with distance and time. Each new step gets a map pin. Quest, level and zone events
-- refresh it.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = {}
DufforthTweaksHelperGuideUI = UI
local Gu = {}
DufforthTweaksHelperGuideUI._ = Gu -- private pieces shared by this module's files

function Gu.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local g = DufforthTweaksHelperDB.guide or {}
    DufforthTweaksHelperDB.guide = g
    if g.shown == nil then g.shown = true end
    if g.showDone == nil then g.showDone = true end
    if g.listV ~= 2 then g.showDone, g.listV = true, 2 end -- 4.28: the list shows the steps behind you (user)
    -- 4.37.4: a right-click on the arrow used to hide it, often by accident ("no waypoint"); turn it back on once.
    if g.arrowV ~= 1 then g.arrow, g.arrowV = nil, 1 end
    if g.showNext == nil then g.showNext = true end
    if g.arrow == nil then g.arrow = true end
    -- 4.22.0 saved the size the game restored from an older, smaller box: start fresh once.
    -- 4.37.6: RestedXP's size (user, 2026-11-28: "the windows is using to much spaces"): start the new width once.
    if (tonumber(g.sizeV) or 0) < 3 then g.size, g.sizeV = nil, 3 end
    g.routes = g.routes or {}
    return g
end
UI.DB = Gu.DB

-- Your place in each route, per character (2026-11-27: two characters of the same start shared one pointer, so the
-- Orc Hunter's guide showed the warrior's place). The old shared places stay unused under DB().routes.
function UI.CharData()
    local db = Gu.DB()
    local key = UnitGUID and UnitGUID("player")
    if not key or key == "" then
        local n, last
        if UnitName then n, last = UnitName("player") end
        key = tostring(n) .. " " .. tostring(last or "")
    end
    db.chars = db.chars or {}
    local c = db.chars[key] or {}
    db.chars[key] = c
    return c
end

function UI.Saved(name)
    local c = UI.CharData()
    c.routes = c.routes or {}
    local saved = c.routes[name] or {}
    c.routes[name] = saved
    return saved
end

-- ---- The game, as the model needs it ----
-- (declared in the shared table: Gu.logCache)

-- How many of an item you carry (Forever has only C_Item.GetItemCount; the old global is gone). 0 when it can't be read.
local function ItemCount(id)
    local get = C_Item and C_Item.GetItemCount
    local ok, n = pcall(get or error, id)
    if not ok or (issecretvalue and issecretvalue(n)) then return 0 end
    return tonumber(n) or 0
end

local function LogIds()
    if Gu.logCache then return Gu.logCache end
    local ids = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then ids[#ids + 1] = info.questID end
        end
    end
    Gu.logCache = ids
    return ids
end

function UI.GameAdapter()
    local inLog = {}
    for _, id in ipairs(LogIds()) do inLog[id] = true end
    local race
    if UnitRace then _, race = UnitRace("player") end
    local classID
    if UnitClass then classID = select(3, UnitClass("player")) end
    local a = {
        level = function() return UnitLevel and UnitLevel("player") or 1 end,
        classBit = function() return classID and 2 ^ (classID - 1) or 1 end,
        raceBit = function() return DufforthTweaksHelperGuide.RACE_BITS[race] or 2 end,
        done = function(id) return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end,
        inLog = function(id) return inLog[id] == true end,
        complete = function(id) return C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(id) and true or false end,
        zone = function() return DufforthTweaksHelperLocale.ZoneName() end,
        -- The game's progress lines for a quest in your log: { {text, finished} }.
        objectives = function(id)
            if not inLog[id] or not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
            local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
            return ok and type(list) == "table" and #list > 0 and list or nil
        end,
        -- One objective by its name in the game's line ("6/12 Raptor Head"): true/false, nil if not found.
        -- Matched by name, or on a Spanish client by kind, order and count (Guide.MatchObjective).
        objectiveDone = function(id, name, goal, goals)
            if not inLog[id] or not name or not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
            local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
            if not ok or type(list) ~= "table" then return nil end
            local k = DufforthTweaksHelperGuide.MatchObjective(list, goal or { [2] = name }, goals)
            if k then return list[k].finished and true or false end
            return nil
        end,
        -- The quest's title in the client's language (Spanish clients only; English uses the route data).
        questTitle = function(id)
            local loc = DufforthTweaksHelperLocale
            if not (loc and loc.spanish and C_QuestLog) then return nil end
            local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
            if (not title or title == "") and C_QuestLog.GetQuestInfo then title = C_QuestLog.GetQuestInfo(id) end
            return type(title) == "string" and title ~= "" and title or nil
        end,
        -- A flight path you have: you talked to that flight master, or you know as many paths in its zone
        -- as it has Horde flight masters (the flight map names a path's zone, not its flight master).
        flightKnown = function(zone, x, y)
            local known = Gu.DB().flights
            if not known then return false end
            for _, spot in ipairs(known.spots or {}) do
                if spot[1] == zone and math.abs(spot[2] - x) <= 8 and math.abs(spot[3] - y) <= 8 then return true end
            end
            local have, total = 0, 0
            for name in pairs(known.names or {}) do
                if string.match(name, ",%s*(.-)%s*$") == zone then have = have + 1 end
            end
            local travel = DufforthTweaksHelperGuideData and DufforthTweaksHelperGuideData.travel
            for _, f in ipairs(travel and travel.flights or {}) do
                if f[2] == zone then total = total + 1 end
            end
            return total > 0 and have >= total
        end,
        hasItem = function(id) return ItemCount(id) > 0 end,
        price = function(id)
            local market = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName()
            local p = market and DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market]
            return p and p[id] or nil
        end,
        itemName = function(id)
            local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
            return getInfo and getInfo(id) or nil
        end,
        money = function(c) return DufforthTweaksHelperDE and DufforthTweaksHelperDE.Money and DufforthTweaksHelperDE.Money(c) or (c .. "c") end,
        xp = function()
            return tonumber(UnitXP and UnitXP("player")) or 0, tonumber(UnitXPMax and UnitXPMax("player")) or 0
        end,
        -- Your hearthstone: the zone it takes you to, and whether it's ready.
        hearth = function() return UI.Hearth() end,
        -- Questie's place for a quest our data can't place (user, 2026-11-14).
        questieSpot = function(id) return UI.QuestieSpot(id) end,
        -- Yards from you to a zone spot, nil if unknown or on another continent.
        yardsTo = function(zone, x, y) return UI.YardsTo and UI.YardsTo(zone, x, y) or nil end,
        -- Yards between two zone spots on the same continent (nil otherwise): picks the right boat or zeppelin.
        worldDistance = function(z1, x1, y1, z2, x2, y2) return UI.WorldDistance and UI.WorldDistance(z1, x1, y1, z2, x2, y2) or nil end,
        -- Where you stand: zone name and map % (the nearest open objective comes first).
        position = function()
            local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
            local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
            if not (pos and info and info.name) then return nil end
            local x, y
            if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
            if not x then return nil end
            return DufforthTweaksHelperLocale.MapZone(map) or DufforthTweaksHelperLocale.EnglishZone(info.name), x * 100, y * 100
        end,
        logIds = LogIds,
    }
    -- RestedXP's step engine reads more of the game (GuideRxUI.lua).
    local rx = DufforthTweaksHelperGuideRxUI
    if rx and rx.Extend then rx.Extend(a) end
    return a
end

-- The zone your hearthstone takes you to (saved when you set it; a capital also from its name) and ready or not.
local HEARTHSTONE = 6948
local CAPITALS = { Orgrimmar = true, ["Thunder Bluff"] = true, Undercity = true }
function UI.Hearth()
    local home = Gu.DB().homeZone
    if not home and GetBindLocation then
        local bind = GetBindLocation()
        bind = DufforthTweaksHelperLocale.EnglishZone(bind)
        if CAPITALS[bind] then home = bind end
    end
    if not home then return nil end
    if ItemCount(HEARTHSTONE) == 0 then return home, false end
    local start, duration = 0, 0
    if C_Container and C_Container.GetItemCooldown then start, duration = C_Container.GetItemCooldown(HEARTHSTONE) end
    return home, (tonumber(start) or 0) == 0 or (tonumber(duration) or 0) == 0
end

-- Free slots in your normal bags, and your most worn item (0-1), for the repair errand.
local function FreeSlots()
    if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
    local free = 0
    for bag = 0, 4 do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then free = free + (n or 0) end
    end
    return free
end
local function Durability()
    if not GetInventoryItemDurability then return nil end
    local worst
    for slot = 1, 18 do
        local cur, max = GetInventoryItemDurability(slot)
        cur, max = tonumber(cur), tonumber(max)
        if cur and max and max > 0 then worst = math.min(worst or 1, cur / max) end
    end
    return worst
end

local function Nearest(list, zone, x, y)
    local best, bestD
    for _, n in ipairs(list or {}) do
        if n[2] == zone then
            local d = (x and n[3]) and ((n[3] - x) ^ 2 + (n[4] - y) ^ 2) or 0
            if not bestD or d < bestD then best, bestD = n, d end
        end
    end
    return best and { name = best[1], zone = best[2], x = best[3], y = best[4] } or nil
end

-- Food and drink in your bags you can use now (by the item's use: Food or Drink), and whether you use mana.
local function FoodInBags(level)
    local out = { food = 0, drink = 0, mana = UnitPowerType and UnitPowerType("player") == 0 or false }
    if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
    local spellOf = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and instant and select(6, instant(id)) == 0 and select(7, instant(id)) == 5 then
                local need = getInfo and select(5, getInfo(id)) or 0
                local use = spellOf and spellOf(id)
                if (need or 0) <= level and use then
                    local kind = string.find(use, "Drink") and "drink" or "food"
                    out[kind] = out[kind] + (info.stackCount or 1)
                end
            end
        end
    end
    return out
end

-- Training, hearthstone, repairs and a class quest where you are (user, 2026-11-14).
function UI.Errands(model, adapter, current)
    local here = adapter.zone()
    local _, px, py
    if adapter.position then _, px, py = adapter.position() end
    local state = { zone = here, level = adapter.level(), homeZone = Gu.DB().homeZone, skipped = Gu.DB().errandSkip or {},
        freeSlots = FreeSlots(), durability = Durability() }
    local travel = model.data.travel or {}
    state.repair = Nearest(travel.repairs, here, px, py)
    state.innHere = Nearest(travel.inns, here, px, py)
    state.food = FoodInBags(state.level)
    local Z = DufforthTweaksHelperZone
    if Z and Z.TrainNow then
        local ok, t = pcall(Z.TrainNow)
        if ok and t and t.rows and #t.rows > 0 then
            local tr = t.trainers and t.trainers[1]
            local money = DufforthTweaksHelperDE and DufforthTweaksHelperDE.Money
            state.train = { count = #t.rows, cost = money and t.total and money(t.total) or nil,
                trainer = tr and { name = tr[1], zone = tr[3], x = tr[4], y = tr[5] } or nil }
        end
    end
    local cq = model:ClassQuests()[1]
    if cq then state.classQuest = cq end
    if current then
        local k = model:SectionOf(current)
        local sec = k and model:Sections()[k]
        if sec then
            local zone, x, y = model:Place(current)
            state.sectionZone, state.sectionLeft = sec.zone, sec.last - current
        end
    end
    return DufforthTweaksHelperGuide.Errands(state)
end

-- At a flight master with Auto on: fly to the one nearest your next step (user, 2026-11-14). Shift skips it.
local function WorldOf(map, x, y)
    if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not ok or not pos then return nil end
    local a, b
    if pos.GetXY then a, b = pos:GetXY() else a, b = pos.x, pos.y end
    return a and { a, b, continent } or nil
end

function UI.WorldDistance(z1, x1, y1, z2, x2, y2)
    local maps = UI.model and UI.model.data and UI.model.data.uiMaps
    if not (maps and maps[z1] and maps[z2]) then return nil end
    local a = WorldOf(maps[z1], (x1 or 50) / 100, (y1 or 50) / 100)
    local b = WorldOf(maps[z2], (x2 or 50) / 100, (y2 or 50) / 100)
    if not (a and b) or a[3] ~= b[3] then return nil end
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
end

-- Yards from you to a spot (zone, map %), nil when unknown or on another continent.
function UI.YardsTo(zone, x, y)
    local maps = UI.model and UI.model.data and UI.model.data.uiMaps
    if not (maps and maps[zone] and x and y and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local here = C_Map.GetBestMapForUnit("player")
    local pos = here and C_Map.GetPlayerMapPosition(here, "player")
    if not pos then return nil end
    local px, py
    if pos.GetXY then px, py = pos:GetXY() else px, py = pos.x, pos.y end
    local a, b = px and WorldOf(here, px, py), WorldOf(maps[zone], x / 100, y / 100)
    if not (a and b) or a[3] ~= b[3] then return nil end
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
end

function UI.AutoFly()
    local auto = DufforthTweaksHelperQuestAuto
    if not (auto and auto.Enabled and auto.Enabled()) or (IsShiftKeyDown and IsShiftKeyDown()) then return end
    if not (NumTaxiNodes and TaxiNodeName and TaxiNodeGetType and TakeTaxiNode) then return end
    local model = UI.model
    local current = model and model:Current()
    local fm = current and model:FlightTo(current)
    if not fm then return end
    local want = WorldOf(model.data.uiMaps[fm[2]], fm[3] / 100, fm[4] / 100)
    local taxiMap = GetTaxiMapID and GetTaxiMapID()
    local nodes = {}
    for i = 1, NumTaxiNodes() do
        local n = { index = i, name = DufforthTweaksHelperLocale.EnglishNode(TaxiNodeName(i)), type = TaxiNodeGetType(i) }
        if want and taxiMap and TaxiNodePosition then
            local x, y = TaxiNodePosition(i)
            local w = x and WorldOf(taxiMap, x, y)
            if w then n.dist = (w[1] - want[1]) ^ 2 + (w[2] - want[2]) ^ 2 end
        end
        nodes[#nodes + 1] = n
    end
    local pick = DufforthTweaksHelperGuide.PickTaxiNode(nodes, fm[2])
    if pick then UI.OfferFlight(pick, TaxiNodeName(pick)) end
end

-- Ask before flying (user, 2026-11-15: "make me confirm if i want to fly when you are auto using the fly path"): a
-- Yes/No window on screen; Yes takes the flight (a click, so the game allows it).
function UI.OfferFlight(index, name)
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    StaticPopupDialogs.DUFFORTH_GUIDE_FLY = StaticPopupDialogs.DUFFORTH_GUIDE_FLY or {
        text = L["Guide: fly to %s?"], button1 = YES or L["Yes"], button2 = NO or L["No"],
        OnAccept = function(_, data) if data and TakeTaxiNode then TakeTaxiNode(data) end end,
        timeout = 0, whileDead = false, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("DUFFORTH_GUIDE_FLY", name or "?", nil, index)
end

-- ---- Flight time left (user, 2026-11-15) ----
-- TakeTaxiNode (yours or the guide's) starts a timer; while you're on the flight path the box says when you land, and
-- each real flight's time is kept per route (DB().flightTimes["from|to"]) for the next estimate.
function UI.FlightStarted(from, to, estimate)
    UI.flight = { from = from, to = to, total = estimate or 60, startedAt = GetTime and GetTime() or 0, seenOnTaxi = false }
    if C_Timer and C_Timer.NewTicker and not UI.flightTicker then
        UI.flightTicker = C_Timer.NewTicker(1, function() pcall(UI.FlightCheck) end)
    end
end

-- short = true: only the time ("Landing in 1:40"), for a narrow box.
function UI.FlightText(short)
    local fl = UI.flight
    if not fl then return nil end
    local left = DufforthTweaksHelperGuide.FlightLeft(fl.startedAt, fl.total, GetTime and GetTime() or 0)
    if short then return string.format(L["Landing in %d:%02d"], math.floor(left / 60), left % 60) end
    return string.format(L["Flying to %s: landing in %d:%02d"], fl.to or "?", math.floor(left / 60), left % 60)
end

function UI.FlightCheck()
    local fl = UI.flight
    if not fl then return end
    local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
    local now = GetTime and GetTime() or 0
    if onTaxi then fl.seenOnTaxi = true
    elseif fl.seenOnTaxi or now - fl.startedAt > 15 then
        -- Landed (or the flight never started): keep the real time of a full flight.
        if fl.seenOnTaxi and fl.from and fl.to then
            Gu.DB().flightTimes = Gu.DB().flightTimes or {}
            Gu.DB().flightTimes[fl.from .. "|" .. fl.to] = math.floor(now - fl.startedAt + 0.5)
        end
        UI.flight = nil
        if UI.flightTicker and UI.flightTicker.Cancel then UI.flightTicker:Cancel() end
        UI.flightTicker = nil
    end
    -- Refit the whole bar each second: setting only the right-hand text let a long flight text run
    -- over the zone title (user screenshot, 2026-11-21).
    local f = DufforthTweaksHelperGuideBox -- (the box's local is declared further down)
    if f and f.progress and f.progress.pace then UI.FitProgress(f) end
end

-- Every flight you take: from the node you stand at to the one you picked, with the best estimate.
if hooksecurefunc and TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function(index)
        pcall(function()
            local from
            for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
                if TaxiNodeGetType(i) == "CURRENT" then from = TaxiNodeName(i) end
            end
            local to = TaxiNodeName(index)
            local yards
            local map = GetTaxiMapID and GetTaxiMapID()
            if map and TaxiNodePosition then
                local here
                for i = 1, NumTaxiNodes() do if TaxiNodeGetType(i) == "CURRENT" then here = i end end
                local ax, ay = TaxiNodePosition(here or index)
                local bx, by = TaxiNodePosition(index)
                local a, b = ax and WorldOf(map, ax, ay), bx and WorldOf(map, bx, by)
                if a and b then yards = math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end
            end
            UI.FlightStarted(from, to, DufforthTweaksHelperGuide.FlightEstimate(Gu.DB().flightTimes, from, to, yards))
        end)
    end)
end
