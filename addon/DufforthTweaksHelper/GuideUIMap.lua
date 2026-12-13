-- Guide view, part 2: the guide log, the route lines and step numbers on the world map and minimap.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- ---- The guide log (user, 2026-11-14): what happens in game and the settings, in the saved file
-- (DufforthTweaksHelperDB.guideLog), so problems can be solved from facts. Read with tools/read_guide_log.py. ----
local function LogBook()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.guideLog = DufforthTweaksHelperDB.guideLog or {}
    return DufforthTweaksHelperDB.guideLog
end
local function Stamp() return date and date("%m-%d %H:%M:%S") or nil end
function UI.Log(kind, message) pcall(DufforthTweaksHelperGuide.LogAdd, LogBook(), kind, message, Stamp()) end
function UI.LogChange(key, kind, message)
    local book = LogBook()
    if book.last and book.last[key] == message then return end -- nothing new: no time stamp to build (the arrow asks 20 times a second)
    pcall(DufforthTweaksHelperGuide.LogChange, book, key, kind, message, Stamp())
end
function Gu.Plain(text) return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")) end
UI.Plain = Gu.Plain

-- Every guide setting with a plain value, sorted: "arrow=true collapsed=false ...".
function UI.SettingsLine()
    local keys = {}
    for k, v in pairs(Gu.DB()) do
        local t = type(v)
        if t == "boolean" or t == "number" or t == "string" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(Gu.DB()[k]) end
    return table.concat(parts, " ")
end

function UI.LogLogin()
    local version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("DufforthTweaksHelper", L["Version"]))
        or (GetAddOnMetadata and GetAddOnMetadata("DufforthTweaksHelper", L["Version"])) or "?"
    local build = GetBuildInfo and select(2, GetBuildInfo()) or "?"
    local race, class
    if UnitRace then race = select(2, UnitRace("player")) end
    if UnitClass then class = select(2, UnitClass("player")) end
    UI.Log("login", string.format(L["addon %s, game build %s, %s %s level %s, zone %s, route %s"], version, tostring(build), tostring(race),
        tostring(class), tostring(UnitLevel and UnitLevel("player")), tostring(GetRealZoneText and GetRealZoneText()), tostring(UI.RouteName())))
    UI.Log("settings", UI.SettingsLine())
    -- Forever's quest log size: the routes are planned for 40 (2026-11-14); this confirms it.
    local okm, max = pcall(function() return C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept() end)
    UI.Log("questlog", "holds " .. tostring(okm and max or "?") .. " quests (routes planned for 40)")
end

-- ---- Route lines and step numbers on the world map (user, 2026-11-14) ----
-- Each place of the steps ahead gets a round pin with the guide's own step number ("188-189" when several steps
-- are at one spot; user: "see in the map the step number in each specific place"). The current step is gold. Hover:
-- what to do there; click: shows that step in the box. Lines join the first places in route order.
UI.MAP_STEPS = 10 -- steps ahead with pins (user, 2026-11-14: "only the next 10 steps at max")
UI.PIN_PX = 26 -- pins closer than this on screen become one
UI.MAP_LINES = 10 -- pins joined by the route line
local mapLines
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local function MapPin(frame, k, pool)
    pool = pool or mapLines.dots
    local pin = pool[k]
    if pin then return pin end
    pin = CreateFrame("Button", nil, frame)
    pin.ring = pin:CreateTexture(nil, "BACKGROUND"); pin.ring:SetAllPoints()
    pin.fill = pin:CreateTexture(nil, "ARTWORK")
    pin.fill:SetPoint("TOPLEFT", 2, -2); pin.fill:SetPoint("BOTTOMRIGHT", -2, 2)
    pin.num = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); pin.num:SetPoint("CENTER", 0, 0)
    -- Only the number, with a dark outline so it reads on any map; no circle behind it (user, 2026-11-14: "putting the
    -- number in a black circle is too much, I cannot see what is behind").
    local font, size = pin.num:GetFont()
    if font then pin.num:SetFont(font, (size or 12) + 2, "OUTLINE") end
    rawset(pin.num, "fontFlags", "OUTLINE")
    pin:SetScript("OnEnter", function(self)
        local model = UI.model
        if not (model and GameTooltip and self.steps) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText((#self.steps > 1 and L["Steps "] or L["Step "]) .. (self.title or self.label or ""), 1, 0.82, 0)
        for n, i in ipairs(self.steps) do
            if n > 5 then GameTooltip:AddLine(string.format(L["and %d more"], #self.steps - 5), 0.7, 0.7, 0.7); break end
            local d = DufforthTweaksHelperGuide.Describe(model, self.rowOf and self.rowOf[i] or i)
            local number = model.rxp and model.RxNumber and model:RxNumber(i) or i
            GameTooltip:AddLine(string.format("%d. %s", number, d and d.action or "?"), 1, 1, 1, true)
        end
        GameTooltip:AddLine(L["Click: show this step in the guide"], 0.5, 0.8, 1)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pin:SetScript("OnClick", function(self)
        if self.steps then UI.ViewStep(self.rowOf and self.rowOf[self.steps[1]] or self.steps[1]) end
    end)
    pool[k] = pin
    return pin
end

-- RestedXP's pins (RXPGuides map.lua elementIsCloseToOtherPins and its pin's render): a point close to any point
-- already in a pin joins it (world map: 60 yards or 0.7% of the zone; minimap: 25 yards), and a pin holding several
-- shows the first one's step number with "+" (user, 2026-11-28: "why im seeing same steps several times").
local WORLD_MERGE, WORLD_MERGE_REL, MINI_MERGE = 60, 5e-5, 25
function UI.RxMergePins(model, points, world)
    local function close(a, b)
        local d = UI.WorldDistance(a.zone, a.x, a.y, b.zone, b.x, b.y)
        if d and d < (world and WORLD_MERGE or MINI_MERGE) then return true end
        return world and a.zone == b.zone and ((a.x - b.x) / 100) ^ 2 + ((a.y - b.y) / 100) ^ 2 < WORLD_MERGE_REL
    end
    local pins = {}
    for _, p in ipairs(points) do
        local pin
        for _, candidate in ipairs(pins) do
            for _, q in ipairs(candidate.points) do
                if close(p, q) then pin = candidate; break end
            end
            if pin then break end
        end
        if not pin then
            pin = { x = p.x, y = p.y, zone = p.zone, points = {}, steps = {}, seen = {}, rowOf = {} }
            pins[#pins + 1] = pin
        end
        pin.points[#pin.points + 1] = p
        pin.arrow = pin.arrow or p.arrow or false
        if not pin.seen[p.n] then
            pin.seen[p.n] = true
            pin.steps[#pin.steps + 1] = p.n
            pin.rowOf[p.n] = p.row
        end
    end
    for _, pin in ipairs(pins) do
        local numbers = {}
        for k, n in ipairs(pin.steps) do numbers[k] = model.RxNumber and model:RxNumber(n) or n end
        pin.label = tostring(numbers[1]) .. (#pin.points > 1 and "+" or "")
        pin.title = DufforthTweaksHelperGuide.StepLabel(numbers)
    end
    return pins
end

local function Shape(pin, wide, current)
    pin.current = current and true or false
    -- Just the number: gold for your current step, white for the others (no circle: it hid the map).
    pin.ring:Hide(); pin.fill:Hide()
    pin.num:SetTextColor(current and 1 or 1, current and 0.82 or 1, current and 0 or 1)
end

function UI.DrawMapLines()
    if not (WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame.GetCanvas) then return end
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end
    if not mapLines then
        local frame = CreateFrame("Frame", nil, canvas)
        frame:SetAllPoints(canvas)
        mapLines = { frame = frame, lines = {}, dots = {} }
    end
    local frame = mapLines.frame
    -- Above the map's own layers (the zone highlight drew over the pins and dimmed them; user screenshot).
    -- Capped: the game allows levels up to 10000, and with 4.37.4's +1000 the pins vanished (user, 2026-11-14).
    local base = tonumber(canvas.GetFrameLevel and (canvas:GetFrameLevel())) or 0
    local level = math.min(base + 500, 9000)
    frame:SetFrameLevel(level)
    for _, l in ipairs(mapLines.lines) do l:Hide() end
    for _, d in ipairs(mapLines.dots) do d:Hide() end
    mapLines.hbdDots = mapLines.hbdDots or {}
    for _, d in ipairs(mapLines.hbdDots) do d:Hide() end
    -- Pins through HereBeDragons when it's loaded (Questie ships it, and Questie's map icons show for the user while our
    -- own layer's pins did not; user, 2026-11-14: "why im not seeing the quest number steps in the map").
    local hbd = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    if hbd then pcall(hbd.RemoveAllWorldMapIcons, hbd, UI) end
    UI.mapPinsVia = hbd and "HereBeDragons" or "own layer"
    UI.mapPins = {}
    local model = UI.model
    if not model or not UI.MapOption("worldNumbers") and not UI.MapOption("routeLines") or not Gu.DB().shown then return end
    if not UI.MapOption("worldNumbers") then return end -- the world map off: nothing of ours on it
    local mapID, entries = WorldMapFrame:GetMapID(), {}
    local current = model:Current()
    -- RestedXP's route: the active steps' points, merged as RestedXP merges them, and a line along each step's points.
    local rxPins = model.rxp and model.RxPins and model:RxPins() or nil
    local onMap, segments = {}, {}
    if rxPins then
        for _, p in ipairs(rxPins) do
            if model.data.uiMaps[p.zone] == mapID then onMap[#onMap + 1] = p end
        end
        entries = onMap
        if UI.MapOption("routeLines") then
            local path = {}
            for _, p in ipairs(model:RxPins(true)) do
                if model.data.uiMaps[p.zone] == mapID then path[#path + 1] = p end
            end
            segments = model:RxPinLines(path)
        end
    else
        for _, i in ipairs(model:Upcoming(UI.MAP_STEPS)) do
            local _, x, y, map = model:Place(i)
            if map == mapID and x and y then entries[#entries + 1] = { i, x, y } end
        end
    end
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    -- Same size on screen at any zoom.
    local scale = WorldMapFrame.GetCanvasScale and tonumber((WorldMapFrame:GetCanvasScale())) or 1
    scale = (scale and scale > 0) and 1 / scale or 1
    -- Pins that would touch on screen become one (at Ratchet two sat on each other).
    local near = UI.PIN_PX * scale
    local pins = rxPins and UI.RxMergePins(model, onMap, true)
        or DufforthTweaksHelperGuide.MapPins(entries, w > 0 and near / w * 100 or nil, h > 0 and near / h * 100 or nil)
    UI.mapPins = pins
    -- What was drawn, saved for reading the file after /reload when pins don't show.
    Gu.DB().mapDebug = { map = mapID, steps = #entries, pins = #pins, w = w, h = h, scale = scale, level = level,
        canvasLevel = base, at = date and date("%H:%M:%S") or nil }
    UI.mapCheckDue = true
    for k, p in ipairs(pins) do
        local pin = hbd and MapPin(UIParent, k, mapLines.hbdDots) or MapPin(frame, k)
        local isCurrent = p.arrow or false
        if not rxPins then
            for _, i in ipairs(p.steps) do if i == current then isCurrent = true end end
        end
        pin.steps, pin.label, pin.title, pin.rowOf = p.steps, p.label, p.title, p.rowOf
        pin.num:SetText(p.label)
        local textW = tonumber(pin.num.GetStringWidth and (pin.num:GetStringWidth())) or 0
        pin:SetSize(math.max(16, textW + 4), 18) -- as big as the number: hover and click on it
        Shape(pin, false, isCurrent)
        if hbd then
            -- HereBeDragons places, scales and shows it on this map (the map's own pin system).
            if pin.SetScale then pin:SetScale(1) end
            local ok = pcall(hbd.AddWorldMapIconMap, hbd, UI, pin, mapID, p.x / 100, p.y / 100)
            if ok then pin:Show() end
        else
            if pin.SetScale then pin:SetScale(scale) end
            pin:SetFrameLevel((tonumber((frame:GetFrameLevel())) or 0) + (isCurrent and 20 or 10))
            pin:ClearAllPoints(); pin:SetPoint("CENTER", frame, "TOPLEFT", p.x / 100 * w / scale, -p.y / 100 * h / scale)
            pin:Show()
        end
        if not rxPins and UI.MapOption("routeLines") and k > 1 and k <= UI.MAP_LINES then UI.MapLine(frame, k - 1, pins[k - 1], p, w, h) end
    end
    for s, seg in ipairs(segments) do UI.MapLine(frame, s, seg[1], seg[2], w, h) end
end

-- Line k of the route on the map, from a to b (map %).
function UI.MapLine(frame, k, a, b, w, h)
    if not frame.CreateLine then return end
    local line = mapLines.lines[k]
    if not line then
        line = frame:CreateLine(nil, "OVERLAY")
        if line then line:SetThickness(3); line:SetColorTexture(1, 0.82, 0, 0.8) end
        mapLines.lines[k] = line
    end
    if line then
        line:SetStartPoint("TOPLEFT", frame, a.x / 100 * w, -a.y / 100 * h)
        line:SetEndPoint("TOPLEFT", frame, b.x / 100 * w, -b.y / 100 * h)
        line:Show()
    end
end

-- Minimap pins (RestedXP shows the active steps' points there too): through HereBeDragons, which Questie ships;
-- without it there are none (the arrow still points).
UI.miniDots, UI.MINIMAP_REF = {}, {}
function UI.DrawMinimapPins(model)
    local hbd = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    if not hbd then return end
    pcall(hbd.RemoveAllMinimapIcons, hbd, UI.MINIMAP_REF)
    for _, d in ipairs(UI.miniDots) do d:Hide() end
    if not (model and model.rxp and model.RxPins) or not UI.MapOption("miniNumbers") or not Gu.DB().shown then return end
    local maps = model.data.uiMaps
    local k = 0
    local points = {}
    for _, p in ipairs(model:RxPins()) do
        if maps[p.zone] then points[#points + 1] = p end
    end
    for _, p in ipairs(UI.RxMergePins(model, points, false)) do
        local map = maps[p.zone]
        if map then
            k = k + 1
            local pin = MapPin(Minimap or UIParent, k, UI.miniDots)
            pin.steps, pin.label, pin.title, pin.rowOf = p.steps, p.label, p.title, p.rowOf
            pin.num:SetText(p.label)
            pin:SetSize(18, 14)
            Shape(pin, false, p.arrow)
            if pcall(hbd.AddMinimapIconMap, hbd, UI.MINIMAP_REF, pin, map, p.x / 100, p.y / 100, true, false) then pin:Show() end
        end
    end
end
-- Is what we drew really on screen? Logged a moment after drawing (user, 2026-11-14: "I dont see any step number in
-- the map": the file said 4 pins were drawn).
function UI.MapCheckLine()
    local function S(v) return tostring(v) end -- tostring with no value errors (a method returning nothing)
    local f = mapLines and mapLines.frame
    if not f then return L["no pin layer"] end
    local function num(v) v = tonumber(v); return v and string.format("%.0f", v) or "nil" end
    local function vis(o) return o and o.IsVisible and S(o:IsVisible()) or "?" end
    local parts = { string.format(L["layer visible=%s shown=%s size=%sx%s scale=%s level=%s alpha=%s"], vis(f), S(f.IsShown and f:IsShown()),
        num(f.GetWidth and f:GetWidth()), num(f.GetHeight and f:GetHeight()), S(f.GetEffectiveScale and f:GetEffectiveScale()),
        S(f.GetFrameLevel and f:GetFrameLevel()), S(f.GetEffectiveAlpha and f:GetEffectiveAlpha())) }
    local canvas = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
    if canvas then
        parts[#parts + 1] = string.format(L["canvas visible=%s size=%sx%s strata=%s"], vis(canvas), num(canvas:GetWidth()), num(canvas:GetHeight()),
            S(canvas.GetFrameStrata and canvas:GetFrameStrata()))
    end
    parts[#parts + 1] = "pins via " .. S(UI.mapPinsVia)
    local pin = (UI.mapPinsVia == "HereBeDragons" and mapLines.hbdDots and mapLines.hbdDots[1]) or mapLines.dots[1]
    if pin then
        local x, y
        if pin.GetCenter then x, y = pin:GetCenter() end
        parts[#parts + 1] = string.format(L["pin1 \"%s\" visible=%s shown=%s center=%s,%s size=%sx%s scale=%s strata=%s"], S(pin.num and pin.num.GetText and pin.num:GetText()),
            vis(pin), S(pin.IsShown and pin:IsShown()), num(x), num(y), num(pin.GetWidth and pin:GetWidth()), num(pin.GetHeight and pin:GetHeight()),
            S(pin.GetEffectiveScale and pin:GetEffectiveScale()), S(pin.GetFrameStrata and pin:GetFrameStrata()))
    end
    local d = Gu.DB().mapDebug or {}
    return string.format(L["map %s: %s steps, %s pins; "], S(d.map), S(d.steps), S(d.pins)) .. table.concat(parts, "; ")
end

-- Drawing errors are kept (DB().mapError and the log), not lost in a silent pcall.
function UI.SafeDrawMap()
    local ok, err = pcall(UI.DrawMapLines)
    if not ok then Gu.DB().mapError = tostring(err); UI.Log("error", "map: " .. tostring(err)) elseif Gu.DB().mapError then Gu.DB().mapError = nil end
    if UI.mapCheckDue then
        UI.mapCheckDue = false
        local function check() local okc, line = pcall(UI.MapCheckLine); UI.LogChange("map", "map", okc and line or (L["check failed: "] .. tostring(line))) end
        if C_Timer then C_Timer.After(0.5, check) else check() end
    end
end
if WorldMapFrame then
    if WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnShow", function() UI.SafeDrawMap() end) end
    local scroll = WorldMapFrame.ScrollContainer
    if scroll and scroll.HookScript and C_Timer then -- zooming changes which pins touch
        scroll:HookScript("OnMouseWheel", function() C_Timer.After(0.15, function() UI.SafeDrawMap() end) end)
    end
    if hooksecurefunc and WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() UI.SafeDrawMap() end) end
end
