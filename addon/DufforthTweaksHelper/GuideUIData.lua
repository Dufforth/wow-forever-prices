-- Guide view, part 3: Forever's quests and Questie's data, route and guide choice, the map pin.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- ---- Forever's own quests, from your quest log (user, 2026-11-14) ----
-- Forever's public data has only their numbers, so their names, progress and places come from the game.
-- ---- Questie's data (user, 2026-11-14: "use the current information that questie is providing") ----
-- Questie (12.8, with a Forever edition) knows where each quest's monsters, objects and item drops are. Read through
-- its loader, every call in pcall: if Questie is missing or changes, the guide just has no answer.
local function QuestieModules()
    if not (QuestieLoader and QuestieLoader.ImportModule) then return nil end
    local ok, db = pcall(QuestieLoader.ImportModule, QuestieLoader, L["QuestieDB"])
    local okz, zones = pcall(QuestieLoader.ImportModule, QuestieLoader, L["ZoneDB"])
    if not (ok and type(db) == "table" and db.GetQuest and okz and type(zones) == "table" and zones.GetUiMapIdByAreaId) then return nil end
    return db, zones
end

local function ZoneNameOf(uiMap)
    for name, id in pairs(DufforthTweaksHelperGuideData and DufforthTweaksHelperGuideData.uiMaps or {}) do
        if id == uiMap then return name end
    end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(uiMap)
    return info and info.name
end

-- Questie spawns { [areaId] = { {x, y}, ... } } -> the spot nearest you (on your map first): { zone, x, y, d }.
local function NearestSpawn(zones, spawns, best)
    if type(spawns) ~= "table" then return best end
    local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = here and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(here, "player")
    local px, py
    if pos then if pos.GetXY then px, py = pos:GetXY() else px, py = pos.x, pos.y end end
    for areaId, list in pairs(spawns) do
        local okm, ui = pcall(zones.GetUiMapIdByAreaId, zones, areaId)
        local zone = okm and ui and ZoneNameOf(ui)
        if zone and type(list) == "table" then
            for _, p in ipairs(list) do
                if type(p) == "table" and p[1] and p[2] then
                    local d = (ui == here and px) and ((p[1] - px * 100) ^ 2 + (p[2] - py * 100) ^ 2) or 1e6
                    if not best or d < best.d then best = { zone = zone, x = p[1], y = p[2], d = d } end
                end
            end
        end
    end
    return best
end

-- Where quest id's first unfinished objective is, by Questie: zone, x, y, what; nil when Questie can't tell.
function UI.QuestieSpot(id)
    local db, zones = QuestieModules()
    if not db then return nil end
    local ok, quest = pcall(db.GetQuest, id)
    if not ok or type(quest) ~= "table" then return nil end
    local log = {}
    local okl, lines = pcall(C_QuestLog.GetQuestObjectives, id)
    for _, o in ipairs(okl and type(lines) == "table" and lines or {}) do log[#log + 1] = o end
    local function finished(text)
        for _, o in ipairs(log) do
            if text and o.text and string.find(o.text, text, 1, true) then return o.finished end
        end
        return false
    end
    local function query(f, key, objId)
        local okq, v = pcall(f, objId, key)
        return okq and v or nil
    end
    for _, o in ipairs(quest.ObjectiveData or {}) do
        if not finished(o.Text) then
            local best
            if o.Type == "monster" then
                best = NearestSpawn(zones, query(db.QueryNPCSingle, "spawns", o.Id))
            elseif o.Type == "object" then
                best = NearestSpawn(zones, query(db.QueryObjectSingle, "spawns", o.Id))
            elseif o.Type == "item" then
                for n, npc in ipairs(query(db.QueryItemSingle, "npcDrops", o.Id) or {}) do
                    if n > 6 then break end
                    best = NearestSpawn(zones, query(db.QueryNPCSingle, "spawns", npc), best)
                end
                for n, obj in ipairs(query(db.QueryItemSingle, "objectDrops", o.Id) or {}) do
                    if n > 6 then break end
                    best = NearestSpawn(zones, query(db.QueryObjectSingle, "spawns", obj), best)
                end
            end
            if best then return best.zone, best.x, best.y, (o.Text or L["its objective"]) .. " (Questie)" end
        end
    end
    return nil
end

function UI.ForeverQuests(model)
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local spots = {}
    if map and C_QuestLog.GetQuestsOnMap then
        local ok, list = pcall(C_QuestLog.GetQuestsOnMap, map)
        for _, q in ipairs(ok and list or {}) do if q.questID then spots[q.questID] = q end end
    end
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
        local q = C_QuestLog.GetInfo(i)
        if q and not q.isHeader and q.questID and not model.data.quests[q.questID] then
            local progress = {}
            local ok, list = pcall(C_QuestLog.GetQuestObjectives, q.questID)
            for _, o in ipairs(ok and type(list) == "table" and list or {}) do
                local have, need = string.match(o.text or "", "(%d+)%s*/%s*(%d+)")
                if have then progress[#progress + 1] = have .. "/" .. need end
            end
            local spot = spots[q.questID]
            local entry = { id = q.questID, title = q.title or (L["Quest "] .. q.questID), progress = table.concat(progress, " "),
                map = spot and map, x = spot and spot.x and spot.x * 100, y = spot and spot.y and spot.y * 100, zone = info and info.name }
            if not entry.x then -- not on your map: Questie may know where it is
                local zone, x, y = UI.QuestieSpot(q.questID)
                local uiMap = zone and model.data.uiMaps[zone]
                if uiMap then entry.map, entry.x, entry.y, entry.zone = uiMap, x, y, zone end
            end
            out[#out + 1] = entry
        end
    end
    return out
end

-- The leveling tracker: experience per hour and time to level (short on the bar, long in its hover).
function UI.TrackXP()
    if not (UnitLevel and UnitXP and UnitXPMax) then return end
    local t = Gu.DB().tracker or {}
    Gu.DB().tracker = t
    DufforthTweaksHelperGuide.TrackXP(t, GetTime and GetTime() or 0, UnitLevel("player"), tonumber(UnitXP("player")) or 0, tonumber(UnitXPMax("player")) or 0)
end

-- How wide a text draws in this font string (its own width set aside for the measure).
function UI.MeasureText(fs, text)
    if not (fs and fs.GetStringWidth) then return 0 end
    local old = fs.GetText and fs:GetText()
    if fs.SetWidth then fs:SetWidth(0) end
    fs:SetText(text)
    local w = tonumber((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or (fs:GetStringWidth())) or 0
    fs:SetText(old or "")
    return w
end

function UI.PaceText(long)
    local G = DufforthTweaksHelperGuide
    local s = G.TrackSummary(Gu.DB().tracker or {})
    if not long then
        return s.toLevel and (L["Level up in "] .. G.Duration(s.toLevel)) or ""
    end
    local lines = {}
    if s.perHour then lines[#lines + 1] = string.format(L["Experience: %d an hour."], s.perHour) end
    if s.toLevel then lines[#lines + 1] = L["Next level in about "] .. G.Duration(s.toLevel) .. L[" at this pace."] end
    if s.lastLevel then lines[#lines + 1] = string.format(L["Level %d took %s of play."], s.lastLevel.level, G.Duration(s.lastLevel.seconds)) end
    if #lines == 0 then return L["Your leveling pace shows after a few minutes of play."] end
    return table.concat(lines, "\n")
end

-- Talking to a flight master: remember the paths you have and where you stand.
function UI.LearnFlights()
    local known = Gu.DB().flights or { spots = {}, names = {} }
    Gu.DB().flights = known
    known.spots, known.names = known.spots or {}, known.names or {}
    if NumTaxiNodes and TaxiNodeName then
        for i = 1, NumTaxiNodes() or 0 do
            local kind = TaxiNodeGetType and TaxiNodeGetType(i)
            if kind == "CURRENT" or kind == "REACHABLE" then known.names[DufforthTweaksHelperLocale.EnglishNode(TaxiNodeName(i))] = true end
        end
    end
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local x, y
    if pos then if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end end
    if x and info and info.name then known.spots[#known.spots + 1] = { DufforthTweaksHelperLocale.MapZone(map) or DufforthTweaksHelperLocale.EnglishZone(info.name), x * 100, y * 100 } end
end

-- The route you follow: a questline guide you picked, or the leveling route for your race.
function UI.RouteName()
    local picked = Gu.DB().guideName
    local data = DufforthTweaksHelperGuideData
    if picked and data and data.routes and data.routes[picked] then return picked end
    return UI.RaceRoute()
end

-- The leveling route for your race.
function UI.RaceRoute()
    local race
    if UnitRace then _, race = UnitRace("player") end
    local name = DufforthTweaksHelperGuide.ROUTE_FOR_RACE[race] or L["Durotar"]
    local data = DufforthTweaksHelperGuideData
    local routes = data and data.routes or {}
    -- One route per start, exactly RestedXP's, with or without its dungeon chain (user, 2026-11-26: the Safe and
    -- Explorer styles are gone).
    if Gu.DB().withDungeons and routes[name .. " (dungeons)"] then
        return name .. " (dungeons)" -- also takes dungeon quests, for players who group
    end
    return name
end

-- (declared in the shared table: Gu.pinned) -- the step the map pin is on (declared before the menu functions that clear it)
UI.ROUTE_TIP = L["RestedXP's Forever guide, step by step."]

-- The guide's name as shown: "Speed", "Safe + dungeons", or a questline's name.
function UI.GuideLabel()
    local picked = Gu.DB().guideName
    local data = DufforthTweaksHelperGuideData
    if picked and data and data.routes and data.routes[picked] then return picked end
    return L["Leveling"] .. (Gu.DB().withDungeons and L[" + dungeons"] or "")
end

-- After switching guides: what's different, and from which level the routes part (user, 2026-11-14: "when I
-- change nothing changes": the styles share their first levels).
function UI.FirstDifference(a, b)
    local ra, rb = a and a.steps or {}, b and b.steps or {}
    local seen = {}
    for k = 1, math.max(#ra, #rb) do
        local x, y = ra[k], rb[k]
        if not (x and y and x[1] == y[1] and x[2] == y[2] and x[3] == y[3]) then
            local s = y or x
            return s and s[6], s and s[3]
        end
    end
    return nil
end

function UI.NoteSwitch(before, after)
    local routes = DufforthTweaksHelperGuideData and DufforthTweaksHelperGuideData.routes or {}
    local level, zone = UI.FirstDifference(routes[before], routes[after])
    local tip = UI.ROUTE_TIP
    local diff = level and string.format(L["Same steps as before until level %d (%s); from there it differs."], level, zone or "?")
        or L["Same route as before."]
    UI.switchNote = { text = "|cffffd100" .. UI.GuideLabel() .. L[" guide.|r "] .. tip .. " " .. diff, ["until"] = (GetTime and GetTime() or 0) + 12 }
    if C_Timer then C_Timer.After(12.1, function() pcall(UI.Refresh) end) end
end

-- A zone part from the Guides menu: back to the leveling guide, which now starts from that part
-- (the current step, the arrow and the list go there; user, 2026-11-13: only the list moved before).
function UI.SelectBracket(section)
    Gu.DB().guideName = nil
    local name = UI.RaceRoute()
    local saved = UI.Saved(name)
    local model = DufforthTweaksHelperGuide.NewModel(DufforthTweaksHelperGuideData, name, UI.adapter or UI.GameAdapter(), saved)
    local sec = model:Sections()[section]
    if sec then model:SetStart(sec.first) end
    UI.follow, UI.scrolled, UI.section, UI.override, UI.lastCurrent = true, false, nil, nil, nil
    Gu.pinned = nil
    if Gu.box and Gu.box.guideMenu then Gu.box.guideMenu:Hide() end
    UI.Refresh()
end

-- Best: the step that fits your level and what you have done.
function UI.GoRecommended()
    if not UI.model then UI.Refresh() end
    local model = UI.model
    if not model then return end
    model:SetStart(model:Recommended())
    UI.follow, UI.scrolled, UI.section, UI.override, UI.lastCurrent = true, false, nil, nil, nil
    Gu.pinned = nil
    UI.Refresh()
end

function UI.SelectGuide(name)
    Gu.DB().guideName = name
    UI.follow, UI.scrolled, UI.section, UI.override, UI.lastCurrent = true, false, nil, nil, nil
    Gu.pinned = nil
    if Gu.box and Gu.box.guideMenu then Gu.box.guideMenu:Hide() end
    UI.Refresh()
end

function Gu.Model(adapter)
    local name = UI.RouteName()
    return DufforthTweaksHelperGuide.NewModel(DufforthTweaksHelperGuideData, name, adapter, UI.Saved(name))
end

-- ---- Map pin ----

-- What is drawn on the maps, chosen in the Menu and kept per character (user, 2026-11-28: "i want to have the option to
-- hide all the numbers or steps in the map"). Defaults as RestedXP: numbers on both maps, no lines joining the points
-- (RestedXP draws lines only for a guide's .line / .loop paths, which the data here doesn't carry).
-- The "Leveling guide" switch (Settings > Features): off hides every piece of the guide and stops its updates.
function UI.GuideOn()
    local S = DufforthTweaksHelperSettings
    return not (S and S.On and not S.On("guideBox"))
end

function UI.MapOption(key)
    local S = DufforthTweaksHelperSettings
    if not UI.GuideOn() then return false end -- the guide is off: its pins and lines go with it
    if S and not S.On("mapPins") then return false end -- Settings: no pins or lines at all (2026-12-06)
    local value = UI.CharData()[key]
    if value == nil then
        if Gu.DB().mapLines == false then return false end -- the old single switch, turned off
        return key ~= "routeLines"
    end
    return value
end

local function ClearPin()
    if Gu.pinned == "none" then return end
    Gu.pinned = "none"
    pcall(function()
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(false) end
        if C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
    end)
end

-- No game waypoint (user, 2026-11-28: "do not use pin map anymore is very intrusive and block the view of other things
-- in the map use same as rested exp"): the small numbers and the arrow only. One set by an older version is cleared
-- once.
function Gu.Pin()
    if Gu.DB().waypointCleared then return end
    Gu.DB().waypointCleared = true
    ClearPin()
end
