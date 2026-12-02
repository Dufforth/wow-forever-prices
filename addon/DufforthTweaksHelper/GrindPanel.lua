-- Grind: the panel and the Grind tab.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Grind = DufforthTweaksHelperGrind
local Gx = Grind._

-- ---- The panel ---------------------------------------------------------------------------------
local panel
local lines, rows, offset = {}, {}, 0
local ROW_HEIGHT, TOP = 34, -70
Grind.choosing = false

local function Shown()
    local h = panel and panel.GetHeight and panel:GetHeight() or 0
    if not h or h <= 0 then return 10 end
    return math.max(3, math.min(#lines, math.floor((h + TOP - 24) / ROW_HEIGHT)))
end

-- Pictures: the monster's own model, else an icon for its family or type.
local ICONS = "Interface\\Icons\\"
local FAMILY_ICONS = { [1] = "Ability_Hunter_Pet_Wolf", [2] = "Ability_Hunter_Pet_Cat", [3] = "Ability_Hunter_Pet_Spider",
    [4] = "Ability_Hunter_Pet_Bear", [5] = "Ability_Hunter_Pet_Boar", [6] = "Ability_Hunter_Pet_Crocolisk",
    [7] = "Ability_Hunter_Pet_Vulture", [8] = "Ability_Hunter_Pet_Crab", [9] = "Ability_Hunter_Pet_Gorilla",
    [11] = "Ability_Hunter_Pet_Raptor", [12] = "Ability_Hunter_Pet_TallStrider", [20] = "Ability_Hunter_Pet_Scorpid",
    [21] = "Ability_Hunter_Pet_Turtle", [24] = "Ability_Hunter_Pet_Bat", [25] = "Ability_Hunter_Pet_Hyena",
    [26] = "Ability_Hunter_Pet_Owl", [27] = "Ability_Hunter_Pet_WindSerpent" }
local TYPE_ICONS = { [1] = "Ability_Hunter_BeastTaming", [2] = "INV_Misc_Head_Dragon_01", [3] = "Spell_Shadow_SummonImp",
    [4] = "Spell_Nature_StrengthOfEarthTotem02", [5] = "Ability_Warrior_Revenge", [6] = "Spell_Shadow_RaiseDead",
    [7] = "INV_Misc_Head_Human_01", [9] = "INV_Misc_Gear_01" }

function Grind.MobIcon(m)
    if not m then return ICONS .. "Ability_DualWield" end
    return ICONS .. (FAMILY_ICONS[m[6] or 0] or TYPE_ICONS[m[5] or 0] or "Ability_DualWield")
end

local function SetPicture(line, mobIndex)
    local m = Grind.Mob(mobIndex)
    line.icon:SetTexture(Grind.MobIcon(m))
    line.icon:Show()
    local model = rawget(line, "model")
    if not model then return end
    local display = m and m[4] or 0
    if display > 0 then
        local ok = pcall(function()
            if model.dthDisplay ~= display then
                model:ClearModel()
                model:SetDisplayInfo(display)
                if model.SetPortraitZoom then model:SetPortraitZoom(1) end
                model.dthDisplay = display
            end
        end)
        if ok then
            model:ClearAllPoints(); model:SetAllPoints(line.icon)
            model:Show(); line.icon:SetAlpha(0.25)
            return
        end
    end
    model:Hide(); line.icon:SetAlpha(1)
end

local function ItemIcon(id)
    local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
    return icon or (ICONS .. "INV_Misc_QuestionMark")
end

local QUALITY = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000" }

local function ItemName(id)
    local info = DufforthTweaksHelperGrindItems and DufforthTweaksHelperGrindItems[id]
    local name = (GetItemInfo and GetItemInfo(id)) or (info and info[1]) or ("item " .. id)
    return "|cff" .. (QUALITY[info and info[2] or 1] or "ffffff") .. name .. "|r"
end

local function DrawLine(line, r, mode, level)
    local hideModel = function() local m = rawget(line, "model"); if m then m:Hide() end; line.icon:SetAlpha(1) end
    line.cost:SetText(""); line.detail:SetText(""); line.sub:SetText("")
    if r.header then
        DufforthTweaksHelper.StyleRow(line, "header", r.closed)
        hideModel()
        line.name:SetText("|cffffd100" .. r.title .. "|r")
        line.cost:SetText(r.closed and string.format(L["%d hidden"], r.count) or "")
        line.detail:SetText(r.note or "")
        return
    end
    DufforthTweaksHelper.StyleRow(line, "child")
    if r.kind == "best" then
        local x = r.r
        SetPicture(line, x.spot[11] and x.spot[11][1])
        line.name:SetText(r.tags .. "  |cffffffff" .. Grind.MobNames(x.spot, 2) .. "|r  " .. Grind.Levels(level, x.spot[4], x.spot[5]))
        line.sub:SetText(Gx.ShownZone(Gx.ZoneOf(x.spot)) .. " " .. Gx.XY(x.spot) .. "   " .. string.format(L["%d xp a kill"], math.floor(x.xp + 0.5)))
        line.cost:SetText(Gx.Short(x.xph) .. L[" xp/h"]); line.detail:SetText(Gx.Money(x.gph) .. L["/h"])
    elseif r.kind == "spot" then
        SetPicture(line, r.r.spot[11] and r.r.spot[11][1])
        local name, sub, right, detail = Grind.RowText(r.r, mode, level)
        line.name:SetText(name); line.sub:SetText(sub); line.cost:SetText(right); line.detail:SetText(detail)
    elseif r.kind == "mob" then
        local e = r.e
        SetPicture(line, e.index)
        local open = r.open and "|cffaaaaaa" .. L["drops below"] .. "|r" or ""
        line.name:SetText("|cffffffff" .. e.mob[1] .. "|r  " .. Grind.Levels(level, e.mob[2], e.mob[3]))
        local parts = { string.format(L["%d xp a kill"], math.floor(e.xp + 0.5)), string.format(L["%d camps"], #e.camps) }
        local flags = e.flags
        if Gx.Has(flags, Gx.CASTER) then parts[#parts + 1] = "|cffff7777" .. L["caster"] .. "|r" end
        if Gx.Has(flags, Gx.HEALER) then parts[#parts + 1] = L["heals"] end
        if Gx.Has(flags, Gx.FLEES) then parts[#parts + 1] = L["runs away"] end
        if Gx.Has(flags, Gx.ELITE) then parts[#parts + 1] = "|cffff7777" .. L["elite"] .. "|r" end
        line.sub:SetText(table.concat(parts, "   "))
        line.cost:SetText(Gx.Money(e.value) .. L[" a kill"]); line.detail:SetText(open)
    elseif r.kind == "drop" then
        hideModel()
        line.icon:SetTexture(ItemIcon(r.item)); line.icon:Show()
        line.name:SetText("    " .. ItemName(r.item))
        line.sub:SetText("    " .. string.format(L["%.1f per 100 kills"], r.per * 100) .. "   " .. (r.source == "auction" and L["AH"] or r.source == "vendor" and L["vendor"] or ""))
        line.cost:SetText(Gx.Money(r.value)); line.detail:SetText(L["each"])
    end
end

local function Draw()
    if not panel then return end
    local mode = Gx.DB().mode or Grind.DEFAULT_MODE
    local level = UnitLevel and UnitLevel("player") or 1
    local shown = Shown()
    for i, line in ipairs(lines) do
        local r = rows[offset + i]
        if r and i <= shown then
            line.row = r
            local ok, err = pcall(DrawLine, line, r, mode, level)
            if not ok then line.name:SetText("|cffff5555" .. tostring(err) .. "|r") end
            line:Show()
        else
            line.row = nil
            line:Hide()
        end
    end
    if panel.pageText then
        panel.pageText:SetText(#rows > shown and string.format(L["%d-%d of %d"], offset + 1, math.min(#rows, offset + shown), #rows) or "")
    end
    if panel.status then
        panel.status:SetText(Grind.status or string.format(L["Your kills make these estimates better: %d saved."], Grind.KillCount and Grind.KillCount() or 0))
    end
end

local function Scroll(delta)
    offset = math.max(0, math.min(offset + delta, #rows - Shown()))
    Draw()
end

local function Collapsed()
    local g = Gx.DB()
    g.collapsed = g.collapsed or {}
    return g.collapsed
end

local function OpenMobs()
    local g = Gx.DB()
    g.openMobs = g.openMobs or {}
    return g.openMobs
end

function Grind.Toggle(key, default)
    local c = Collapsed()
    local closed = c[key]
    if closed == nil then closed = default or false end
    c[key] = not closed
    Grind.Refresh()
end

local function Closed(key, default)
    local v = Collapsed()[key]
    if v == nil then return default or false end
    return v
end

-- The rows for the chosen view: "Best right now" first, then zones with spots or with monsters and drops.
function Grind.BuildRows(view, p, spots, items, prices, mode)
    local out = {}
    local function Section(key, title, count, note, default)
        local closed = Closed(key, default)
        out[#out + 1] = { header = true, key = key, title = title, count = count, note = note, closed = closed }
        return not closed
    end
    -- Best right now, for each mode (one row per spot; a spot best for two modes shows both tags).
    local best = Grind.BestNow(spots, p, items, prices)
    local picks, seen = {}, {}
    for _, m in ipairs({ "balance", "xp", "gold" }) do
        local r = best[m]
        if r then
            if seen[r.spot] then seen[r.spot].tags = seen[r.spot].tags .. ", " .. Gx.MODE_TAG[m]
            else
                local row = { kind = "best", r = r, tags = Gx.MODE_TAG[m] }
                seen[r.spot] = row
                picks[#picks + 1] = row
            end
        end
    end
    if #picks > 0 and Section("grind:best", L["Best right now"], #picks, nil) then
        for _, row in ipairs(picks) do out[#out + 1] = row end
    end
    if view == "monsters" then
        for _, g in ipairs(Grind.Monsters(spots, p, items, prices)) do
            local zone = DufforthTweaksHelperGrindZones and DufforthTweaksHelperGrindZones[g.zone] or "?"
            if Section("grind:m:" .. zone, Gx.ShownZone(zone), #g.mobs, string.format(L["%d monsters"], #g.mobs)) then
                for _, e in ipairs(g.mobs) do
                    local key = zone .. ":" .. e.index
                    local open = OpenMobs()[key] and true or false
                    out[#out + 1] = { kind = "mob", e = e, key = key, open = open }
                    if open then
                        for _, d in ipairs(e.mob[9] or {}) do
                            local value, source = Grind.DropValue(d[1], items, prices)
                            out[#out + 1] = { kind = "drop", item = d[1], per = d[2], value = value, source = source, mob = e }
                        end
                    end
                end
            end
        end
    else
        for _, g in ipairs(Grind.Group(Grind.List(spots, p, items, prices, mode))) do
            local zone = DufforthTweaksHelperGrindZones and DufforthTweaksHelperGrindZones[g.zone] or "?"
            local top = g.rows[1]
            local note = top and (Gx.Short(top.xph) .. L[" xp/h"]) or nil
            if Section("grind:z:" .. zone, Gx.ShownZone(zone), #g.rows, note, top and top.tier > 0) then
                for _, r in ipairs(g.rows) do out[#out + 1] = { kind = "spot", r = r } end
            end
        end
    end
    return out
end

local function DrawSpecs(class, spec, source)
    local specs = Grind.SPECS[class] or {}
    local asking = Grind.choosing or not spec
    for i, b in ipairs(panel.specButtons) do
        local s = specs[i]
        if asking and s then
            b.key = s.key
            b:SetText(s.name)
            b:SetWidth(math.max(70, (b:GetFontString() and b:GetFontString():GetStringWidth() or 60) + 20))
            b:Show()
        else
            b:Hide()
        end
    end
    if asking then
        panel.question:SetText(L["Which spec do you play? It changes what's easy for you (saved for this character):"])
        panel.question:Show()
    else
        panel.question:Hide()
    end
    panel.specButton:SetText(spec and (L["Spec: "] .. spec.name) or L["Choose spec"])
    panel.specSource = source
end

function Grind.Refresh()
    if not panel then return end
    local ok, err = pcall(function()
        local p = Grind.Player()
        local spec, source = Grind.CurrentSpec()
        local class = p.class
        local className = UnitClass and UnitClass("player") or class
        panel.title:SetText(string.format(L["Grind spots for level %d %s"], p.level, className or ""))
        DrawSpecs(class, spec, source)
        local mode = Gx.DB().mode or Grind.DEFAULT_MODE
        local view = Gx.DB().view or "spots"
        panel.balanceButton:SetEnabled(mode ~= "balance")
        panel.xpButton:SetEnabled(mode ~= "xp"); panel.goldButton:SetEnabled(mode ~= "gold")
        panel.spotsButton:SetEnabled(view ~= "spots"); panel.monstersButton:SetEnabled(view ~= "monsters")
        Grind.DrawBoosts(p.boosts)
        local asking = Grind.choosing or not spec
        rows = asking and {} or Grind.BuildRows(view, p, DufforthTweaksHelperGrindSpots, DufforthTweaksHelperGrindItems, Gx.Prices(), mode)
        panel.empty:SetText(asking and "" or (#rows == 0 and L["No grind spots known for your level. Classic data covers levels 1-62 in the open world."] or ""))
        offset = math.min(offset, math.max(0, #rows - Shown()))
    end)
    if not ok then panel.empty:SetText("|cffff5555" .. L["Grind tab error: "] .. tostring(err) .. "|r") end
    Draw()
end

function Grind.DrawBoosts(state)
    if not (panel and panel.boosts) then return end
    local boosts = Grind.Boosts(state, Gx.Money)
    Grind.lastBoosts = boosts
    local missing = Grind.Missing(boosts)
    local on = {}
    for _, b in ipairs(boosts) do if b.ready and b.key ~= "rested" then on[#on + 1] = b.key end end
    local text
    if missing > 0 then
        for _, b in ipairs(boosts) do if not b.ready and b.key ~= "rested" then text = "|cffffd100" .. (b.short or b.text) .. "|r"; break end end
    elseif #on > 0 then
        text = "|cff33ff33" .. string.format(L["Boosts on: +%d%% experience."], math.floor(((state and Grind.XPBonus(state) or 1) - 1) * 100 + 0.5)) .. "|r"
    else
        text = "|cffaaaaaa" .. L["No experience boosts in your bags. Hover for what helps."] .. "|r"
    end
    panel.boosts.label:SetText(text)
end

-- The reminder when you pick a spot: what to use before you start, with a button for the elixir.
local notice
local function Notice()
    if notice then return notice end
    local f = CreateFrame("Frame", "DufforthTweaksHelperGrindNotice", UIParent, "BackdropTemplate")
    f:SetSize(320, 96)
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.05, 0.05, 0.95); f:SetBackdropBorderColor(1, 0.82, 0, 0.8)
    end
    local point = Gx.DB().noticePoint
    if point then f:SetPoint(point[1], UIParent, point[1], point[2], point[3]) else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, _, x, y = self:GetPoint()
        Gx.DB().noticePoint = { a, x, y }
    end)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 10, -8); f.title:SetText(L["Before you grind"])
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.body:SetPoint("TOPLEFT", 10, -26); f.body:SetWidth(300); f.body:SetJustifyH("LEFT")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", 2, 2)
    -- A secure button: using an item needs your click. Built and changed only out of combat.
    f.use = CreateFrame("Button", "DufforthTweaksHelperGrindElixir", f, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    f.use:SetSize(150, 22); f.use:SetPoint("BOTTOMLEFT", 10, 8)
    f.use:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    f.use:SetAttribute("type", "item"); f.use:SetAttribute("item", "item:" .. Grind.ELIXIR_ITEM)
    f.use:SetText(L["Use the elixir"])
    f.use:SetScript("PostClick", function() if C_Timer then C_Timer.After(1, function() pcall(Grind.ShowNotice, true) end) end end)
    if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
        DufforthTweaksHelper.RegisterMovable({ label = L["Grind reminder"], get = function() return f end,
            enter = function(frame) frame:Show() end, leave = function(frame) frame:Hide() end })
    end
    notice = f
    return f
end

-- Shown when you pick a spot and something could still boost you. refresh = only redraw if open.
function Grind.ShowNotice(refresh)
    if InCombatLockdown and InCombatLockdown() then return end
    local f = Notice()
    if refresh and not f:IsShown() then return end
    local state = Grind.ReadBoosts()
    local boosts = Grind.Boosts(state, Gx.Money)
    if Grind.Missing(boosts) == 0 and not refresh then return end
    local lines = {}
    for _, b in ipairs(boosts) do lines[#lines + 1] = (b.ready and "|cff33ff33" or "|cffffd100") .. b.text .. "|r" end
    f.body:SetText(table.concat(lines, "\n"))
    local showUse = state.elixirInBags and not state.elixirActive
    f.use:SetShown(showUse and true or false)
    local h = (f.body.GetStringHeight and f.body:GetStringHeight() or 14 * #lines)
    f:SetHeight(math.max(60, 34 + h + (showUse and 32 or 8)))
    f:Show()
    if C_Timer and not refresh then C_Timer.After(45, function() if f:IsShown() and not (f.IsMouseOver and f:IsMouseOver()) then f:Hide() end end) end
end

-- A fight starts: the notice goes (it holds a secure button, which can't hide later in combat).
local noticeWatcher = CreateFrame("Frame")
pcall(noticeWatcher.RegisterEvent, noticeWatcher, "PLAYER_REGEN_DISABLED")
pcall(noticeWatcher.RegisterEvent, noticeWatcher, "UNIT_AURA")
noticeWatcher:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        if notice and notice:IsShown() then notice:Hide() end
    elseif unit == "player" and notice and notice:IsShown() then
        pcall(Grind.ShowNotice, true)
    end
end)

-- A click: the guide's arrow and the game's map pin on a camp. Clicking the same row again goes to
-- its next camp.
function Grind.PinSpot(r)
    if not r then return end
    local camps = r.camps or { r.spot }
    r.campIndex = ((r.campIndex or 0) % #camps) + 1
    local s = camps[r.campIndex]
    local zone = Gx.ZoneOf(s)
    local GD = DufforthTweaksHelperGuideData
    local map = GD and GD.uiMaps and GD.uiMaps[zone]
    if not map and C_Map and C_Map.GetBestMapForUnit then map = C_Map.GetBestMapForUnit("player") end
    local text = string.format(L["Grind: %s"], Grind.MobNames(s, 2))
    local UI = DufforthTweaksHelperGuideUI
    if UI and map then
        UI.override = { map = map, x = s[2], y = s[3], zone = zone, text = text }
        if UI.Refresh then pcall(UI.Refresh) end
    end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, s[2] / 100, s[3] / 100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end)
    pcall(Grind.ShowNotice)
    local camp = #camps > 1 and string.format(L[" (camp %d of %d: click again for the next)"], r.campIndex, #camps) or ""
    Grind.status = (ok and string.format(L["Arrow and map pin on %s %s."], Gx.ShownZone(zone), Gx.XY(s))
        or string.format(L["The spot is at %s %s."], Gx.ShownZone(zone), Gx.XY(s))) .. camp
    Draw()
end

local function Row(label, value) GameTooltip:AddDoubleLine(label, value, 0.75, 0.75, 0.75, 1, 1, 1) end

-- Hover on a spot: every number behind the row.
function Grind.Tooltip(owner, r)
    local s, p = r.spot, Grind.Player()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Grind.MobNames(s, 3), 1, 1, 1)
    GameTooltip:AddLine(string.format(L["Level %s, %d spawns about %d yards apart, back after %s."],
        Grind.Levels(p.level, s[4], s[5]), s[6], s[7], Grind.Duration(s[8])), 0.75, 0.75, 0.75, true)
    if r.best then GameTooltip:AddLine(L["Best: easy for you, close together and among the most experience per hour."], 0.2, 1, 0.2, true) end
    for _, w in ipairs(r.warnings) do
        local why = (w.key == "caster" and p.spec and p.spec.why ~= "") and (" (" .. p.spec.why .. ")") or ""
        if w.severe then GameTooltip:AddLine(w.text .. why, 1, 0.4, 0.4, true) else GameTooltip:AddLine(w.text, 1, 0.82, 0, true) end
    end
    GameTooltip:AddLine(" ")
    Row(L["Experience a kill"], tostring(math.floor(r.xp + 0.5)))
    Row(L["Time a kill (fight, rest, walk)"], string.format("%d s", math.floor(r.perKill + 0.5)))
    Row(L["Kills an hour"], tostring(math.floor(r.kph + 0.5)) .. (r.limited and L[" (respawn limits it)"] or ""))
    Row(L["Experience an hour"], Gx.Short(r.xph))
    if r.toLevel then Row(L["Next level"], string.format(L["%d kills, %s"], r.kills or 0, Grind.Duration(r.toLevel))) end
    Row(L["Gold an hour"], Gx.Money(r.gph))
    if r.camps and #r.camps > 1 then
        local where = {}
        for k, c in ipairs(r.camps) do if k <= 6 then where[#where + 1] = Gx.XY(c) end end
        Row(string.format(L["%d camps"], #r.camps), table.concat(where, "; "))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Click for the arrow and a map pin. Classic estimates; Forever may differ."], 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
end

-- Hover on a monster: how it fights and what it drops.
function Grind.MobTooltip(owner, e)
    local m, p = e.mob, Grind.Player()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(m[1], 1, 1, 1)
    GameTooltip:AddLine(string.format(L["Level %s, %d camps in this zone."], Grind.Levels(p.level, m[2], m[3]), #e.camps), 0.75, 0.75, 0.75, true)
    Row(L["Experience a kill"], tostring(math.floor(e.xp + 0.5)))
    Row(L["Coins and vendor trash a kill"], Gx.Money(m[8] or 0))
    for _, d in ipairs(m[9] or {}) do
        local v, source = Grind.DropValue(d[1], DufforthTweaksHelperGrindItems, Gx.Prices())
        GameTooltip:AddDoubleLine(string.format(L["    %s (%.1f per 100 kills)"], ItemName(d[1]), d[2] * 100),
            Gx.Money(v) .. " " .. (source == "auction" and L["AH"] or source == "vendor" and L["vendor"] or ""), 0.75, 0.75, 0.75, 1, 1, 1)
    end
    Row(L["Worth a kill"], Gx.Money(e.value))
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Click to show or hide its drops. Right-click for the arrow to its camp."], 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
end

local function OnRowEnter(line)
    local r = line.row
    if not r then return end
    if r.kind == "spot" then Grind.Tooltip(line, r.r)
    elseif r.kind == "best" then Grind.Tooltip(line, r.r)
    elseif r.kind == "mob" then Grind.MobTooltip(line, r.e)
    elseif r.kind == "drop" then
        GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(r.item) else GameTooltip:AddLine(ItemName(r.item)) end
        GameTooltip:Show()
    end
end

local function OnRowClick(line, button)
    local r = line.row
    if not r then return end
    if r.header then Collapsed()[r.key] = not r.closed; Grind.Refresh(); return end
    if r.kind == "spot" or r.kind == "best" then Grind.PinSpot(r.r); return end
    if r.kind == "mob" then
        if button == "RightButton" then
            local e = r.e
            Grind.PinSpot({ spot = e.camps[1], camps = e.camps })
        else
            local open = OpenMobs()
            open[r.key] = not open[r.key] or nil
            Grind.Refresh()
        end
    elseif r.kind == "drop" then
        local LV = DufforthTweaksHelperLeveling
        if LV and LV.SearchAuctionHouse and LV.Where and LV.Where().auction then pcall(LV.SearchAuctionHouse, r.item) end
    end
end

local function Flat(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 60, 20)
    b:SetText(text)
    return b
end

function Grind.BuildPanel(parent, width)
    panel = parent
    panel.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 8, -4)
    panel.status = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.status:SetPoint("BOTTOMLEFT", 8, 6); panel.status:SetWidth(width - 120); panel.status:SetJustifyH("LEFT")
    if panel.status.SetWordWrap then panel.status:SetWordWrap(false) end
    local function Mode(button, mode, tip)
        button:SetScript("OnClick", function() Gx.DB().mode = mode; offset = 0; Grind.Refresh() end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT"); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    panel.balanceButton = Flat(parent, L["Balanced"], 72)
    panel.balanceButton:SetPoint("TOPLEFT", 8, -22)
    Mode(panel.balanceButton, "balance", L["Balanced: the best mix of experience and gold. Experience or Gold puts one first."])
    panel.xpButton = Flat(parent, L["Experience"], 80)
    panel.xpButton:SetPoint("LEFT", panel.balanceButton, "RIGHT", 4, 0)
    Mode(panel.xpButton, "xp", L["Most experience an hour first."])
    panel.goldButton = Flat(parent, L["Gold"], 50)
    panel.goldButton:SetPoint("LEFT", panel.xpButton, "RIGHT", 4, 0)
    Mode(panel.goldButton, "gold", L["Most gold an hour first (coins, vendor trash and drops at their auction price)."])
    panel.specButton = Flat(parent, L["Choose spec"], 150)
    panel.specButton:SetPoint("TOPRIGHT", -8, -22)
    panel.specButton:SetScript("OnClick", function() Grind.choosing = not Grind.choosing; Grind.Refresh() end)
    panel.specButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(L["Your spec"], 1, 1, 1)
        GameTooltip:AddLine(panel.specSource == "talents" and L["Read from your talents. Click to choose another."]
            or panel.specSource == "chosen" and L["You chose it. Click to change."]
            or L["The game doesn't tell the addon your spec here: click and pick it once."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    panel.specButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Second row: the view (spots or monsters) and the experience boosts.
    panel.spotsButton = Flat(parent, L["Spots"], 56)
    panel.spotsButton:SetPoint("TOPLEFT", 8, -46)
    panel.spotsButton:SetScript("OnClick", function() Gx.DB().view = "spots"; offset = 0; Grind.Refresh() end)
    panel.monstersButton = Flat(parent, L["Monsters"], 72)
    panel.monstersButton:SetPoint("LEFT", panel.spotsButton, "RIGHT", 4, 0)
    panel.monstersButton:SetScript("OnClick", function() Gx.DB().view = "monsters"; offset = 0; Grind.Refresh() end)
    panel.boosts = CreateFrame("Button", nil, parent)
    panel.boosts:SetPoint("LEFT", panel.monstersButton, "RIGHT", 8, 0); panel.boosts:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    panel.boosts:SetHeight(18)
    panel.boosts.label = panel.boosts:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.boosts.label:SetAllPoints(); panel.boosts.label:SetJustifyH("LEFT")
    if panel.boosts.label.SetWordWrap then panel.boosts.label:SetWordWrap(false) end
    panel.boosts:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(L["Experience boosts"], 1, 1, 1)
        for _, b in ipairs(Grind.lastBoosts or {}) do
            GameTooltip:AddLine((b.ready and "|cff33ff33" or "|cffffd100") .. b.text .. "|r", 1, 1, 1, true)
        end
        GameTooltip:AddLine(L["Rates in the list already count the boosts you have on."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    panel.boosts:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.question = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.question:SetPoint("TOPLEFT", 12, TOP - 4); panel.question:SetWidth(width - 24); panel.question:SetJustifyH("LEFT")
    panel.specButtons = {}
    for i = 1, 4 do
        local b = Flat(parent, "", 110)
        b:SetPoint("TOPLEFT", 12, TOP - 44 - (i - 1) * 26)
        b:SetScript("OnClick", function(self) if self.key then Grind.ChooseSpec(self.key) end end)
        b:Hide()
        panel.specButtons[i] = b
    end
    panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.empty:SetPoint("TOPLEFT", 12, TOP - 8); panel.empty:SetWidth(width - 24); panel.empty:SetJustifyH("LEFT")
    for i = 1, 24 do
        local line = CreateFrame("Button", nil, parent)
        line:SetSize(width - 8, ROW_HEIGHT)
        line:SetPoint("TOPLEFT", 4, TOP - (i - 1) * ROW_HEIGHT)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(24, 24); line.icon:SetPoint("LEFT", 16, 0)
        local okModel, model = pcall(CreateFrame, "PlayerModel", nil, line)
        if okModel and model then
            model:SetSize(26, 26)
            model:Hide()
            rawset(line, "model", model)
        end
        line.cost = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        line.cost:SetPoint("TOPRIGHT", -6, -3); line.cost:SetJustifyH("RIGHT")
        line.detail = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line.detail:SetPoint("BOTTOMRIGHT", -6, 4); line.detail:SetJustifyH("RIGHT")
        line.name = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        line.name:SetPoint("TOPLEFT", 46, -3); line.name:SetPoint("RIGHT", line.cost, "LEFT", -6, 0); line.name:SetJustifyH("LEFT")
        line.sub = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        line.sub:SetPoint("BOTTOMLEFT", 46, 4); line.sub:SetPoint("RIGHT", line.detail, "LEFT", -6, 0); line.sub:SetJustifyH("LEFT")
        for _, f in ipairs({ line.name, line.sub }) do if f.SetWordWrap then f:SetWordWrap(false) end end
        local thisLine = line
        line:SetScript("OnEnter", function() pcall(OnRowEnter, thisLine) end)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line:SetScript("OnClick", function(_, button) pcall(OnRowClick, thisLine, button) end)
        line:Hide()
        lines[i] = line
    end
    panel.up = DufforthTweaksHelper.ArrowButton(parent, "up", function() Scroll(-Shown()) end)
    panel.up:SetPoint("BOTTOMRIGHT", -30, 2)
    panel.down = DufforthTweaksHelper.ArrowButton(parent, "down", function() Scroll(Shown()) end)
    panel.down:SetPoint("LEFT", panel.up, "RIGHT", 4, 0)
    panel.pageText = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.pageText:SetPoint("RIGHT", panel.up, "LEFT", -6, 0); panel.pageText:SetJustifyH("RIGHT")
    parent:EnableMouseWheel(true)
    parent:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta * 2) end)
    parent:HookScript("OnShow", Grind.Refresh)
end

-- New level, new experience, auction house open or closed (prices shown don't change, but the
-- tab is often open then): redraw while the tab shows.
local watcher = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE" }) do
    pcall(watcher.RegisterEvent, watcher, event)
end
local pending = false
watcher:SetScript("OnEvent", function()
    if pending or not (panel and panel.IsVisible and panel:IsVisible()) then return end
    pending = true
    local function go() pending = false; Grind.Refresh() end
    if C_Timer then C_Timer.After(0.5, go) else go() end
end)
