-- The Mining tab (user, 2026-11-29): places with many ore spawn points close together, valued at today's auction
-- prices for your Mining skill, next to your own results there. Click one for an arrow. Spot list: MiningData.lua, built on this
-- PC by tools/install_addon.py (the download has an empty one and says so); your results: MiningLog.lua.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local M = {}
DufforthTweaksHelperMining = M

local AH_CUT = 0.95
local ROW = 18
local ICON, GAP, STATUS_WIDTH = 14, 10, 16
local COLUMNS = { "name", "level", "ores", "value", "yours" }
local RIGHT = { value = true, yours = true } -- numbers line up on the right
local RATE_AFTER = 600 -- seconds at a spot before its gold per hour means something
local NONE = {}

local function Skill()
    local p = DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    return p and p.Mining
end

-- Copper per item now: your auction searches, Auctionator and the download (the Professions tab's prices), after
-- the cut; or the vendor if better.
local function Prices()
    local market = DufforthTweaksHelper.MarketName()
    local download = DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market] or {}
    local live = download
    local leveling = DufforthTweaksHelperLeveling
    if leveling and leveling.LivePrices then live = leveling.LivePrices(market, download) end
    return function(id)
        local ah = math.floor((live[id] or 0) * AH_CUT + 0.5)
        local vendor = C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id))
        return math.max(ah, vendor or 0)
    end
end

function M.Money(copper)
    if copper >= 10000 then return string.format("%.1fg", copper / 10000) end
    return string.format("%ds", math.floor(copper / 100 + 0.5))
end

local STATUS = "Interface\\RaidFrame\\ReadyCheck-"
local CREST = {
    A = "|TInterface\\TargetingFrame\\UI-PVP-Alliance:14:14:0:0:64:64:0:40:0:40|t",
    H = "|TInterface\\TargetingFrame\\UI-PVP-Horde:14:14:0:0:64:64:0:40:0:40|t",
}
-- Which zones are listed: yours and contested ones, the other faction's side, or all.
M.SIDES = {
    { key = "H", label = L["Horde"], hides = "A", tip = L["Horde and contested zones. Alliance zones are hidden."] },
    { key = "A", label = L["Alliance"], hides = "H", tip = L["Alliance and contested zones. Horde zones are hidden."] },
    { key = "all", label = L["All"], tip = L["Every zone, both factions."] },
}

-- Your pick, else your faction.
function M.Side()
    local saved = DufforthTweaksHelperDB and DufforthTweaksHelperDB.mining and DufforthTweaksHelperDB.mining.side
    if saved then return saved end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Horde" and "H" or faction == "Alliance" and "A" or "all"
end

function M.SetSide(key)
    DufforthTweaksHelperDB.mining = DufforthTweaksHelperDB.mining or {}
    DufforthTweaksHelperDB.mining.side = key
    if M.ResetScroll then M.ResetScroll() end
    M.Refresh()
end

local function Level() return UnitLevel and UnitLevel("player") or nil end

-- Every spot: { spot, zone, value (of what you can mine; all of it while you can't go), ores = { {name, skill,
-- points, icon, can} }, ready, tooHigh (zone level), noSkill, stats, perHour }. Spots you can use now come first;
-- each group by zone level, then value.
function M.Rows()
    local data, out = DufforthTweaksHelperMiningData, {}
    if not data then return out end
    local price, skill, level = Prices(), Skill(), Level()
    local hidden
    for _, side in ipairs(M.SIDES) do if side.key == M.Side() then hidden = side.hides end end
    local node = {}
    for _, ore in ipairs(data.ores) do
        local copper = 0
        for _, item in ipairs(ore.loot) do copper = copper + item[2] * price(item[1]) end
        node[ore.name] = copper
    end
    for _, spot in ipairs(data.spots) do
        local mine, all, ores, usable = 0, 0, {}, false
        local listed = not (hidden and spot.side == hidden)
        for _, ore in ipairs(data.ores) do
            local here = listed and spot.ores[ore.name]
            if here then
                local can = not skill or ore.skill <= skill
                all = all + here[1] * node[ore.name]
                if can then mine, usable = mine + here[1] * node[ore.name], true end
                ores[#ores + 1] = { name = ore.name, skill = ore.skill, points = here[2], icon = ore.icon, can = can }
            end
        end
        local row = { spot = spot, zone = spot.zone, ores = ores, stats = DufforthTweaksHelperMiningLog.Stats(spot),
            noSkill = not usable, tooHigh = level and spot.low and spot.low > level + 3 or false }
        row.ready = usable and not row.tooHigh
        row.value = math.floor((usable and mine or all) + 0.5)
        if row.stats.seconds >= RATE_AFTER then
            local got = 0
            for id, count in pairs(row.stats.items) do got = got + count * price(id) end
            row.perHour = math.floor(got * 3600 / row.stats.seconds + 0.5)
        end
        if listed then out[#out + 1] = row end
    end
    table.sort(out, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        local al, bl = a.spot.low or 99, b.spot.low or 99
        if al ~= bl then return al < bl end
        if a.value ~= b.value then return a.value > b.value end
        return DufforthTweaksHelperMiningLog.Key(a.spot) < DufforthTweaksHelperMiningLog.Key(b.spot)
    end)
    return out
end

local function Place(spot) return string.format("%s %d, %d", spot.zone, math.floor(spot.x + 0.5), math.floor(spot.y + 0.5)) end

local function Yours(row)
    if row.perHour then return string.format(L["%s/h"], M.Money(row.perHour)) end
    if row.stats.seconds > 0 then return string.format(L["%d min"], row.stats.minutes) end
    return ""
end

-- Zone levels, coloured by your level: red too high, yellow a bit above you, green fine.
local function Levels(spot)
    if not spot.low then return "|cff808080?|r" end
    local level = Level()
    local colour = not level and "ffffff" or spot.low > level + 3 and "ff4040" or spot.low > level and "ffd100" or "40ff40"
    return string.format("|cff%s%d-%d|r", colour, spot.low, spot.high)
end

-- One icon per ore (its item's picture); dimmed when your Mining skill is too low.
local function Icons(row)
    local out = ""
    for _, o in ipairs(row.ores) do
        local icon = o.icon and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(o.icon)
        if icon then
            out = out .. (o.can and string.format("|T%s:14:14|t", icon)
                or string.format("|T%s:14:14:0:0:64:64:0:64:0:64:80:80:80|t", icon))
        end
    end
    return out
end

-- ---- The arrow to the chosen spot ----
local arrow

local function Arrow()
    if arrow then return arrow end
    local a = CreateFrame("Frame", "DufforthTweaksHelperMiningArrow", UIParent)
    a:SetSize(180, 80)
    local p = DufforthTweaksHelperDB.mining and DufforthTweaksHelperDB.mining.arrowPoint
    if p then a:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else a:SetPoint("TOP", UIParent, "TOP", 240, -120) end
    a:SetMovable(true); a:SetClampedToScreen(true); a:EnableMouse(true); a:RegisterForDrag("LeftButton")
    a:SetScript("OnDragStart", function(self) self:StartMoving() end)
    a:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        DufforthTweaksHelperDB.mining.arrowPoint = { point, relative, x, y }
    end)
    a.pointer = a:CreateTexture(nil, "ARTWORK")
    a.pointer:SetTexture("Interface\\Minimap\\MinimapArrow"); a.pointer:SetSize(48, 48); a.pointer:SetPoint("TOP", 0, 0)
    a.dist = a:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    a.dist:SetPoint("TOP", a.pointer, "BOTTOM", 0, -4)
    a:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(M.target and Place(M.target) or "", 1, 1, 1)
        GameTooltip:AddLine(L["Your mining spot. Drag to move; click the spot again in the Mining tab to turn it off."], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    a:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local wait = 0
    a:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - (elapsed or 0)
        if wait <= 0 then wait = 0.05; pcall(M.UpdateArrow) end
    end)
    arrow = a
    return a
end

function M.UpdateArrow()
    local t = M.target
    if not t then
        if arrow then arrow:Hide() end
        return
    end
    local a, Log = Arrow(), DufforthTweaksHelperMiningLog
    local map, x, y = Log.Player()
    local pc, pn, pw
    if map then pc, pn, pw = Log.World(map, x, y) end
    local tc, tn, tw = Log.World(t.map, t.x / 100, t.y / 100)
    if not (pn and tn) or pc ~= tc then
        a.pointer:Hide()
        a.dist:SetText(string.format(L["Go to %s"], t.zone))
    else
        local facing = GetPlayerFacing and GetPlayerFacing()
        local rel, dist = DufforthTweaksHelperGuide.Bearing(pn, pw, tn, tw, facing or 0)
        if dist < 15 then
            a.pointer:Hide()
            a.dist:SetText(L["|cff40ff40You are here|r"])
        else
            a.dist:SetText(string.format(L["%d yd"], math.floor(dist + 0.5)))
            if facing then a.pointer:SetRotation(rel); a.pointer:Show() else a.pointer:Hide() end
        end
    end
    a:Show()
end

-- ---- The mark on the world map (our own picture, never the game's waypoint) ----
local pin, hooked

function M.DrawMark()
    local map = WorldMapFrame
    if not (map and map.GetCanvas and map.GetMapID) then return end
    local t = M.target
    if not (t and map:GetMapID() == t.map) then
        if pin then pin:Hide() end
        return
    end
    local canvas = map:GetCanvas()
    if not pin then
        pin = CreateFrame("Frame", "DufforthTweaksHelperMiningPin", canvas)
        pin:SetFrameStrata("TOOLTIP")
        pin.mark = pin:CreateTexture(nil, "OVERLAY")
        pin.mark:SetAllPoints(pin)
        pin.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_7")
        pin.name = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        pin.name:SetPoint("TOP", pin, "BOTTOM", 0, -2)
    end
    local scale = map.GetCanvasScale and tonumber((map:GetCanvasScale())) or 1
    if scale <= 0 then scale = 1 end
    pin:SetScale(1 / scale)
    pin:SetSize(32, 32)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * t.x / 100 * scale, -canvas:GetHeight() * t.y / 100 * scale)
    pin.name:SetText(L["Mine here"])
    pin:Show()
end

-- Opens the world map on the spot's zone (not in combat: the game may block it).
function M.ShowOnMap()
    local t = M.target
    if not (t and WorldMapFrame) or (InCombatLockdown and InCombatLockdown()) then return end
    if not hooked then
        hooked = true
        local function draw() pcall(M.DrawMark) end
        if WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnShow", draw) end
        if hooksecurefunc and WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", draw) end
        local scroll = WorldMapFrame.ScrollContainer
        if scroll and scroll.HookScript then scroll:HookScript("OnMouseWheel", draw) end
    end
    if OpenWorldMap then OpenWorldMap(t.map)
    else
        if ShowUIPanel then ShowUIPanel(WorldMapFrame) end
        if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(t.map) end
    end
    M.DrawMark()
end

-- Clicking a spot marks it on the world map and points the arrow at it; clicking it again turns both off.
function M.Choose(spot)
    M.target = M.target ~= spot and spot or nil
    M.UpdateArrow()
    if M.target then pcall(M.ShowOnMap) else pcall(M.DrawMark) end
    M.Refresh()
end

-- ---- The tab ----
local panel

local function Tip(line)
    local row = rawget(line, "row")
    if not row then return end
    local spot = row.spot
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Place(spot), 1, 0.82, 0)
    if row.tooHigh then
        GameTooltip:AddLine(string.format(L["Not yet: the zone is for level %d-%d, you are %d."], spot.low, spot.high, Level()), 1, 0.3, 0.3, true)
    end
    if row.noSkill then
        local need
        for _, o in ipairs(row.ores) do need = math.min(need or o.skill, o.skill) end
        GameTooltip:AddLine(string.format(L["Not yet: needs Mining %d, you have %d."], need, Skill() or 0), 1, 0.3, 0.3, true)
    end
    if row.ready then GameTooltip:AddLine(L["You can use this spot now."], 0.4, 1, 0.4) end
    if spot.low then
        GameTooltip:AddDoubleLine(L["Zone levels (RestedXP guides)"], spot.low .. "-" .. spot.high, 0.7, 0.7, 0.7, 1, 1, 1)
    end
    for _, o in ipairs(row.ores) do
        local c = o.can and 1 or 0.5
        GameTooltip:AddDoubleLine(string.format(L["%s (skill %d)"], o.name, o.skill), string.format(L["%d spawn points"], o.points), c, c, c, c, c, c)
    end
    GameTooltip:AddDoubleLine(L["Worth, if every point had a node once"], M.Money(row.value), 0.7, 0.7, 0.7, 1, 1, 1)
    local s = row.stats
    if s.seconds > 0 then
        GameTooltip:AddDoubleLine(L["You were there"], string.format(L["%d min, %d nodes mined"], s.minutes, s.nodes), 0.7, 0.7, 0.7, 1, 1, 1)
        if s.mobs > 0 then
            GameTooltip:AddDoubleLine(L["Hostile mobs you met"], string.format(L["%d kinds, level %s-%s"], s.mobs, tostring(s.low or "?"), tostring(s.high or "?")), 0.7, 0.7, 0.7, 1, 0.4, 0.4)
            if s.elite > 0 then GameTooltip:AddLine(L["Elites among them!"], 1, 0.4, 0.4) end
        end
    else
        GameTooltip:AddLine(L["Mobs: not known until you go."], 0.7, 0.7, 0.7)
    end
    if spot.side == "A" then GameTooltip:AddLine(L["Alliance zone."], 1, 0.4, 0.4) end
    GameTooltip:AddLine(L["Click: mark on the map and arrow (again: off)."], 0.4, 1, 0.4)
    GameTooltip:Show()
end

local function Text(parent, key)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH(RIGHT[key] and "RIGHT" or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Scroll(_, delta)
    panel.offset = math.max(0, (panel.offset or 0) - delta * 3)
    M.Refresh()
end

local function Line(i)
    local line = panel.lines[i]
    if line then return line end
    line = CreateFrame("Button", nil, panel)
    line:SetSize(panel.width - 16, ROW)
    line:SetPoint("TOPLEFT", 8, -(54 + (i - 1) * ROW))
    line.bg = line:CreateTexture(nil, "BACKGROUND"); line.bg:SetAllPoints(line)
    line.status = line:CreateTexture(nil, "ARTWORK"); line.status:SetSize(13, 13); line.status:SetPoint("LEFT", 0, 0)
    for _, key in ipairs(COLUMNS) do line[key] = Text(line, key) end
    line:SetScript("OnEnter", Tip)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    line:SetScript("OnClick", function(self) local row = rawget(self, "row"); if row then M.Choose(row.spot) end end)
    if line.EnableMouseWheel then line:EnableMouseWheel(true) end
    line:SetScript("OnMouseWheel", Scroll)
    panel.lines[i] = line
    return line
end

local function Width(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
    return type(w) == "number" and w or 0
end

-- The rows with a heading before each group.
local function Entries(rows)
    local ready = 0
    for _, row in ipairs(rows) do if row.ready then ready = ready + 1 end end
    local out = {}
    if #rows > 0 then
        out[1] = { head = string.format(L["You can go now (%d), lowest level first"], ready) }
        for i, row in ipairs(rows) do
            if i == ready + 1 then out[#out + 1] = { head = string.format(L["Not yet: level or skill too low (%d)"], #rows - ready) } end
            out[#out + 1] = row
        end
    end
    return out
end

function M.Refresh()
    if not panel then return end
    local entries = Entries(M.Rows())
    local height = panel.GetHeight and panel:GetHeight()
    local fit = math.floor(((type(height) == "number" and height or 440) - 60) / ROW)
    if fit < 1 then fit = 20 end
    panel.offset = math.max(0, math.min(panel.offset or 0, #entries - fit))
    local want = { name = Width(panel.head.name), level = Width(panel.head.level), ores = Width(panel.head.ores),
        value = Width(panel.head.value), yours = Width(panel.head.yours) }
    local shown = {}
    for i = 1, math.max(#panel.lines, math.min(fit, #entries)) do
        local line, row = Line(i), i <= fit and entries[i + panel.offset] or nil
        local spot = row and row.spot
        rawset(line, "row", spot and row or false)
        line:SetShown(row ~= nil)
        if row then
            line.name:SetText(row.head and ("|cffffd100" .. row.head .. "|r") or (CREST[spot.side] or "") .. Place(spot))
            line.level:SetText(spot and Levels(spot) or "")
            line.ores:SetText(spot and Icons(row) or "")
            line.value:SetText(spot and M.Money(row.value) or "")
            line.yours:SetText(spot and Yours(row) or "")
            line.status:SetShown(spot ~= nil)
            if spot then
                line.status:SetTexture(STATUS .. (row.ready and "Ready" or "NotReady"))
                want.name = math.max(want.name, Width(line.name))
                want.level = math.max(want.level, Width(line.level))
                -- Icons are counted, not measured: the game's text width left them over the next column.
                want.ores = math.max(want.ores, #row.ores * ICON)
                want.value = math.max(want.value, Width(line.value))
                want.yours = math.max(want.yours, Width(line.yours))
            end
            line.bg:SetColorTexture(1, 0.82, 0, spot and M.target == spot and 0.18 or 0)
            shown[#shown + 1] = line
        end
    end
    -- One column after another with a small gap; only the place is cut if the window is too narrow.
    for key, w in pairs(want) do want[key] = math.ceil(w) + 2 end
    local rest = STATUS_WIDTH + want.level + want.ores + want.value + want.yours + 4 * GAP
    want.name = math.min(want.name, panel.width - 16 - rest)
    local x, at = STATUS_WIDTH, {}
    for _, key in ipairs(COLUMNS) do
        at[key] = x
        x = x + want[key] + GAP
    end
    local function Place_(fs, parent, key, left, y)
        fs:ClearAllPoints(); fs:SetPoint("LEFT", parent, "LEFT", left, y or 0); fs:SetWidth(want[key])
    end
    for _, line in ipairs(shown) do
        if rawget(line, "row") then
            for _, key in ipairs(COLUMNS) do Place_(line[key], line, key, at[key]) end
        else
            line.name:ClearAllPoints(); line.name:SetPoint("LEFT", line, "LEFT", 0, 0); line.name:SetWidth(panel.width - 16)
        end
    end
    for _, key in ipairs(COLUMNS) do
        local button = panel.headings[key]
        button:ClearAllPoints(); button:SetPoint("TOPLEFT", panel, "TOPLEFT", 8 + at[key], -38); button:SetWidth(want[key])
    end
    for _, b in ipairs(panel.sides) do
        local on = b.side == M.Side()
        b.on = on
        b.bg:SetColorTexture(0.2, 0.22, 0.28, on and 1 or 0)
        b.caption:SetText((on and "|cffffffff" or "|cff909090") .. b.label .. "|r")
    end
    panel.more:SetText(#entries > fit and string.format(L["Scroll for more (%d-%d of %d)"], panel.offset + 1,
        math.min(panel.offset + fit, #entries), #entries) or "")
    local data = DufforthTweaksHelperMiningData
    panel.empty:SetText(data and data.available ~= false and "" or L["No spot data on this PC."])
end

local function Heading(parent, key, text, tip)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(40, 14)
    local fs = button:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetAllPoints(button); fs:SetJustifyH(RIGHT[key] and "RIGHT" or "LEFT"); fs:SetText(text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip, 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.headings[key], panel.head[key] = button, fs
end

function M.BuildPanel(parent, width)
    panel = parent
    panel.width, panel.lines, panel.offset = width, {}, 0
    if parent.EnableMouseWheel then parent:EnableMouseWheel(true) end
    if parent.SetScript then parent:SetScript("OnMouseWheel", Scroll) end
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 8, -4); title:SetText(L["Mining spots"])
    local note = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", 8, -21); note:SetWidth(width - 16); note:SetJustifyH("LEFT")
    if note.SetWordWrap then note:SetWordWrap(false) end
    note:SetText(L["Click a spot: map mark and arrow. Hover for details."])
    panel.more = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.more:SetPoint("BOTTOMRIGHT", -8, 2)
    -- Which side's zones to list.
    panel.sides = {}
    for i, side in ipairs(M.SIDES) do
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(58, 16); b:SetPoint("TOPRIGHT", -8 - (#M.SIDES - i) * 60, -2)
        b.side, b.label = side.key, side.label
        b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(b)
        b.caption = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.caption:SetPoint("CENTER")
        b:SetScript("OnClick", function() M.SetSide(side.key) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(side.tip, 1, 1, 1, 1, true); GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.sides[i] = b
    end
    M.ResetScroll = function() panel.offset = 0 end
    panel.headings, panel.head = {}, {}
    Heading(parent, "name", L["Spot"], L["Zone and map position to stand at. Green check: you can use it now. Red cross: not yet."])
    Heading(parent, "level", L["Level"], L["The zone's levels. Green: fine for you. Red: too high."])
    Heading(parent, "ores", L["Ores"], L["The ores that spawn there, as their item pictures. Dim: your Mining skill is too low."])
    Heading(parent, "value", L["Worth"], L["What the ore points within 100 yards would bring if each had a node once, at current prices. Compares spots; it is not gold per hour."])
    Heading(parent, "yours", L["Yours"], L["Your own gold per hour there, after 10 minutes. Before that, the minutes counted."])
    panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.empty:SetPoint("TOPLEFT", 8, -60); panel.empty:SetWidth(width - 16); panel.empty:SetJustifyH("LEFT")
    if parent.SetScript then parent:SetScript("OnShow", function() pcall(M.Refresh) end) end
    M.Refresh()
    return M.Refresh
end
