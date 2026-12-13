-- Guide view, part 7: the waypoint arrow, refresh, the round icon, the step menu and the events.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- ---- The waypoint arrow ----
local arrow

local function Arrow()
    if arrow then return arrow end
    local a = CreateFrame("Frame", "DufforthTweaksHelperGuideArrow", UIParent)
    if a.SetDontSavePosition then a:SetDontSavePosition(true) end
    a:SetSize(220, 92)
    a:SetPoint("TOP", UIParent, "TOP", 0, -120)
    local p = Gu.DB().arrowPoint
    if p then a:ClearAllPoints(); a:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end
    a:SetMovable(true); a:SetClampedToScreen(true); a:EnableMouse(true)
    a:RegisterForDrag("LeftButton")
    a:SetScript("OnDragStart", function(self) self:StartMoving() end)
    a:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        Gu.DB().arrowPoint = { point, relative, x, y }
    end)
    -- No right-click to hide: it turned the arrow off by accident and the guide looked like it had no waypoint
    -- (user, 2026-11-14). Menu > Waypoint arrow turns it off on purpose.
    a.pointer = a:CreateTexture(nil, "ARTWORK")
    a.pointer:SetTexture("Interface\\Minimap\\MinimapArrow"); a.pointer:SetSize(52, 52); a.pointer:SetPoint("TOP", 0, 0)
    if a.pointer.SetDesaturated then a.pointer:SetDesaturated(true) end
    a.check = a:CreateTexture(nil, "ARTWORK")
    a.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready"); a.check:SetSize(34, 34); a.check:SetPoint("TOP", 0, -8)
    -- Up or down to an NPC on another floor: still a waypoint, not just text (user, 2026-11-14: "there is no waypoint").
    a.climb = a:CreateTexture(nil, "ARTWORK"); a.climb:SetSize(40, 40); a.climb:SetPoint("TOP", 0, -4)
    a.climb:SetVertexColor(1, 0.63, 0.25); a.climb:Hide()
    -- The step text stays in the guide window (user, 2026-11-13: the arrow repeated it); the arrow shows only
    -- the distance and time, outlined so it reads over any ground (no plate: it looked bad). Step in the tooltip.
    a.label = a:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    a.label:Hide()
    a.dist = a:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    a.dist:SetPoint("TOP", a.pointer, "BOTTOM", 0, -4)
    if a.dist.SetFont then a.dist:SetFont(Gu.FONT, 14, "OUTLINE") end
    a.angle = 0
    a:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(self.label:GetText() or L["Your guide step"], 1, 1, 1, 1, true)
        GameTooltip:AddLine(L["Points at your guide step. Drag to move. Menu > Waypoint arrow turns it off."], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    a:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local wait = 0
    a:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - (elapsed or 0)
        if wait > 0 then return end
        wait = 0.05
        pcall(UI.UpdateArrow)
    end)
    arrow = a
    if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
        DufforthTweaksHelper.RegisterMovable({ label = L["Guide arrow"], get = function() return arrow end,
            enter = function(f) f:Show() end, leave = function() UI.UpdateArrow() end })
    end
    return a
end

local function XY(v)
    if not v then return nil end
    if v.GetXY then return v:GetXY() end
    return v.x, v.y
end

-- One map point reused by every call (the arrow asks 20 times a second; a new one each time was a lot of garbage).
local mapPoint
local function Point(x, y)
    if mapPoint and mapPoint.SetXY then mapPoint:SetXY(x, y); return mapPoint end
    local v = CreateVector2D(x, y)
    mapPoint = v
    return v
end

-- Where you are, in world yards (north, west) and the continent, or nil.
local function WorldPos(map, x, y)
    if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local continent, pos = C_Map.GetWorldPosFromMapPos(map, Point(x, y))
    local n, w = XY(pos)
    if not n then return nil end
    return continent, n, w
end

local function IsNpc(unit, npc) -- a hidden (secret) name is never compared
    local name = UnitName(unit)
    return not (issecretvalue and issecretvalue(name)) and name == npc
end

function UI.UpdateArrow()
    if not DufforthTweaksHelperGuide then return end
    local a, t = Arrow(), UI.target
    if not UI.GuideOn() then UI.target = nil; a:Hide(); return end
    if not Gu.DB().arrow or not t or (DufforthTweaksHelper.EditMode and DufforthTweaksHelper.EditMode()) then
        UI.LogChange("arrow", "arrow", not Gu.DB().arrow and "hidden: turned off (Menu > Waypoint arrow)" or (not t and L["hidden: no target"]) or "edit mode")
        if not (DufforthTweaksHelper.EditMode and DufforthTweaksHelper.EditMode()) then a:Hide() end
        return
    end
    a.climb:Hide()
    local pmap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local ppos = pmap and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(pmap, "player")
    local px, py = XY(ppos)
    local pc, pn, pw
    if px then pc, pn, pw = WorldPos(pmap, px, py) end
    -- The target never moves while it is the same table: its world point is asked once.
    if not t.worldN then
        local c, n, w = WorldPos(t.map, t.x / 100, t.y / 100)
        if n then t.worldC, t.worldN, t.worldW = c, n, w end
    end
    local tc, tn, tw = t.worldC, t.worldN, t.worldW
    if not (pn and tn) then
        UI.LogChange("arrow", "arrow", string.format(L["hidden: no world position (you: map %s %s; target: map %s %s)"], tostring(pmap), tostring(pn ~= nil), tostring(t.map), tostring(tn ~= nil)))
        a:Hide(); return
    end
    a.label:SetText(t.text)
    if pc ~= tc then
        UI.LogChange("arrow", "arrow", "shown: go to " .. tostring(t.zone) .. " (another continent)")
        a.pointer:Hide(); a.check:Hide()
        a.shownYd = nil
        a.dist:SetText(L["|cff73bfffGo to "] .. t.zone .. "|r")
        a:Show()
        return
    end
    local facing = GetPlayerFacing and GetPlayerFacing()
    local rel, dist = DufforthTweaksHelperGuide.Bearing(pn, pw, tn, tw, facing or 0)
    if t.loop and dist < 25 and not UI.loopPending then
        UI.loopPending = true -- next spot of the loop
        local function go() UI.loopPending = false; pcall(UI.Refresh) end
        if C_Timer then C_Timer.After(0.2, go) else go() end
    end
    -- The game gives addons no height, so on the right floor you know it by the NPC: targeted or talking to you.
    local withNpc = t.npc and UnitName and (IsNpc("target", t.npc) or IsNpc("npc", t.npc))
    UI.LogChange("arrow", "arrow", dist < 10 and (t.lift and not withNpc and (L["shown: go "] .. (t.lift > 0 and "up " or "down ") .. math.abs(t.lift) .. " yd") or L["shown: you are here"])
        or L["shown: pointing"])
    if dist < 10 and t.lift and not withNpc then
        -- Right under (or over) an NPC on another floor: the map spot is the same, the NPC isn't here (user, 2026-11-14).
        a.pointer:Hide(); a.check:Hide()
        local tex = t.lift > 0 and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up"
        a.climb:SetTexture(tex); rawset(a.climb, "tex", tex); a.climb:Show()
        a.shownYd = nil
        a.dist:SetText(string.format(t.lift > 0 and L["|cffffa040Go up: %d yd above you|r"] or L["|cffffa040Go down: %d yd below you|r"], math.abs(t.lift)))
    elseif dist < 10 then
        a.pointer:Hide(); a.check:Show()
        a.shownYd = nil
        a.dist:SetText(L["|cff40ff40You are here|r"])
    else
        a.check:Hide()
        local speed = GetUnitSpeed and GetUnitSpeed("player") or 0
        local yd = math.floor(dist + 0.5)
        if a.shownYd ~= yd or a.shownSpeed ~= speed then -- the text only changes with the yards or your speed
            a.shownYd, a.shownSpeed = yd, speed
            a.dist:SetText(string.format(L["%d yd  |cffffd100%s|r"], yd, DufforthTweaksHelperGuide.Eta(yd, speed)))
        end
        if facing then
            a.angle = rel
            a.pointer:SetRotation(rel)
            local off = math.abs(rel)
            if off < 0.35 then a.pointer:SetVertexColor(0.2, 1, 0.2)
            elseif off < 1.3 then a.pointer:SetVertexColor(1, 0.85, 0.1)
            else a.pointer:SetVertexColor(1, 0.25, 0.2) end
            a.pointer:Show()
        else
            a.pointer:Hide() -- no facing (instances): distance only
        end
    end
    a:Show()
end

function UI.SetArrowShown(on)
    Gu.DB().arrow = on and true or false
    if on then UI.UpdateArrow() elseif arrow then arrow:Hide() end
    if Gu.box and Gu.box.arrowToggle then Gu.SetOn(Gu.box.arrowToggle, Gu.DB().arrow) end -- the Menu's check box at once
end

-- ---- Refresh ----
-- ---- Look of the box (user, 2026-11-14) ----
UI.SCALES, UI.OPACITIES, UI.FONT_DELTAS = { 0.8, 0.9, 1, 1.1, 1.25 }, { 0.5, 0.7, 0.85, 1 }, { -2, -1, 0, 1, 2, 3 }
-- One step along an ordered list, stopping at both ends.
function UI.StepIn(list, value, dir)
    local at = 1
    for k, v in ipairs(list) do if math.abs(v - value) < 0.001 then at = k end end
    return list[math.max(1, math.min(#list, at + dir))]
end
local FONT_NAMES = { [-2] = "9", [-1] = "10", [0] = "11", [1] = "12", [2] = "13", [3] = "14" } -- the step text's size
function UI.NextIn(list, value)
    for k, v in ipairs(list) do if math.abs(v - value) < 0.001 then return list[k % #list + 1] end end
    return list[1]
end

local function InDungeon()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return inside and (kind == "party" or kind == "raid") or false
end

-- Size and opacity are always allowed; hiding uses opacity 0 because the box holds secure buttons, which the
-- game doesn't let addons hide during a fight.
-- In a fight: from the events (PLAYER_REGEN_DISABLED comes just before the game's lockdown starts, so
-- InCombatLockdown() still says no there: that's why "Hide in combat" didn't work).
function UI.InCombat()
    if UI.inCombat ~= nil then return UI.inCombat end
    return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
end

-- The box is out of sight: minimized to the icon, or in a fight / dungeon with those options on, unless you
-- opened it from the icon there (UI.peek).
function UI.Hidden()
    local db = Gu.DB()
    if db.collapsed then return true end
    if UI.peek then return false end
    return (db.hideInCombat and UI.InCombat()) or (db.hideInDungeons and InDungeon()) or false
end

function UI.SetCollapsed(on)
    Gu.DB().collapsed = on and true or false
    UI.peek = (not on) and (UI.InCombat() or InDungeon()) or nil
    UI.ApplyLook()
    if not on then UI.Refresh() end
end

function UI.ApplyLook()
    local f = Gu.box
    if not f then return end
    if not UI.GuideOn() then return end
    local db = Gu.DB()
    local scale, alpha = db.scale or 1, db.opacity or 1
    local hidden = UI.Hidden()
    f:SetScale(scale); f:SetAlpha(alpha)
    f:SetShown(Gu.DB().shown and not hidden)
    -- Secure bars can't be hidden or scaled in a fight: they fade out instead.
    for _, bar in ipairs({ f.questBar, f.itemBar }) do
        if not (InCombatLockdown and InCombatLockdown()) then bar:SetScale(scale) end
        bar:SetAlpha(hidden and 0 or 1)
    end
    UI.ShowBars()
    UI.UpdateIcon()
    for _, entry in ipairs(Gu.fonts) do
        if entry[1].SetFont then entry[1]:SetFont(UI.FontFile(), entry[2] + (db.fontDelta or 0), "") end
    end
    if f.scaleButton then
        f.scaleButton.value:SetText(string.format("%d%%", math.floor(scale * 100 + 0.5)))
        f.alphaButton.value:SetText(string.format("%d%%", math.floor(alpha * 100 + 0.5)))
        f.fontButton.value:SetText(FONT_NAMES[db.fontDelta or 0] or "11")
        Gu.SetOn(f.narrowToggle, db.fontFace == "narrow")
        Gu.SetOn(f.combatToggle, db.hideInCombat); Gu.SetOn(f.dungeonToggle, db.hideInDungeons); Gu.SetOn(f.worldToggle, UI.MapOption("worldNumbers")); Gu.SetOn(f.miniToggle, UI.MapOption("miniNumbers"))
        Gu.SetOn(f.linesToggle, UI.MapOption("routeLines"))
        Gu.SetOn(f.scanToggle, db.scanSound ~= false)
    end
end

-- Guide off: the box, the targets and item bars, the arrow, the round icon and the map and minimap pins all go away.
function UI.GuideTeardown()
    UI.wasOff = true
    if Gu.box then Gu.box:Hide() end
    if UI.FindHideIfOff then UI.FindHideIfOff() end -- "Find my step" goes with the rest
    UI.ShowBars(); UI.target, UI.model = nil, nil
    if arrow then arrow:Hide() end
    pcall(UI.UpdateIcon)
    UI.miniKey, UI.mapDrawnFor = nil, nil
    pcall(UI.DrawMinimapPins, nil)
    if UI.DrawMapLines then pcall(UI.DrawMapLines) end
end

function UI.Refresh()
    if not DufforthTweaksHelperGuideData or not DufforthTweaksHelperGuide then return end
    local f = Gu.Box()
    if not UI.GuideOn() then UI.GuideTeardown(); return end -- Settings switch: nothing of the guide shows or updates
    if UI.wasOff then UI.wasOff, UI.miniKey, UI.mapDrawnFor = nil, nil, nil end -- turned back on: draw everything again
    if not Gu.DB().shown then f:Hide(); UI.ShowBars(); UI.target = nil; if arrow then arrow:Hide() end; return end
    if DufforthTweaksHelper.EditMode and DufforthTweaksHelper.EditMode() then return end
    if not f.sized then f:SetWidth(f.w); f.sized = true end -- over any size the game restored
    Gu.logCache = nil
    UI.adapter = UI.GameAdapter()
    UI.model = Gu.Model(UI.adapter)
    -- RestedXP running too: the same part and step as it (its saved place, when it changes).
    if UI.model.rxp and DufforthTweaksHelperGuideRxUI and DufforthTweaksHelperGuideRxUI.Follow(UI.model) then
        UI.model = Gu.Model(UI.adapter)
    end
    local model, adapter = UI.model, UI.adapter
    local blocks = model:Blocks(Gu.ACTIVE, true) -- one row per step (user, 2026-11-15: "do not group the steps")
    UI.inTopBlock = {} -- steps the trip's cards already show (the "Along the way" lines skip them)
    for k = 1, math.max(1, blocks.trip or 1) do for _, i in ipairs(blocks[k] or {}) do UI.inTopBlock[i] = true end end
    local current = blocks[1] and blocks[1][1]
    -- RestedXP's route: side steps are listed first, the pointer's step is yours (GuideRx.lua).
    if model.rxp and model.RxActive then current = model:Current() end
    if UI.viewing and (model.rxp or not model.steps[UI.viewing]) then UI.viewing = nil end -- RestedXP: always your step
    if UI.viewing then blocks = { { UI.viewing } } end -- a step you picked in the list
    if current ~= UI.lastCurrent then UI.follow, UI.scrolled, UI.lastCurrent, UI.override = true, false, current, nil end
    f:SetShown(not UI.Hidden())
    local w, h = Gu.Size(f)
    f.stepNum:SetText(current or "-")
    f.routePct:SetText("")
    Gu.SetOn(f.arrowToggle, Gu.DB().arrow)
    if f.dungeonRoute then Gu.SetOn(f.dungeonRoute, Gu.DB().withDungeons) end
    Gu.SetOn(f.autoToggle, DufforthTweaksHelperQuestAuto and DufforthTweaksHelperQuestAuto.Enabled())
    Gu.SetOn(f.vendorToggle, DufforthTweaksHelperQuestAuto and DufforthTweaksHelperQuestAuto.VendorEnabled and DufforthTweaksHelperQuestAuto.VendorEnabled())
    local bottom = -(h - 6)
    -- Level, zone and progress (user, 2026-11-13); not on RestedXP's route, which has no such bar (user, 2026-11-28).
    f.progress:SetShown(not model.rxp)
    UI.ApplyLook()
    -- No errand rows (buy water, repair, train, class quest) on RestedXP's route (user, 2026-11-26).
    UI.errands = model.rxp and {} or UI.Errands(model, adapter, current)
    -- The header (previous, next, minimize icons); a questline guide's progress bar sits in it. On RestedXP's route
    -- the part's name is in the footer under your step (user, 2026-11-28: "to many letters in the heager").
    local headerTop = model.rxp and -2 or -(Gu.HEADER + 2)
    if not model.rxp then Gu.DrawProgress(f, model, current, w, -4) end
    local top0 = Gu.DrawErrands(f, UI.errands, w, headerTop)
    local note = UI.switchNote
    if note and (GetTime and GetTime() or 0) < note["until"] then
        if not rawget(f, "switchNote") then rawset(f, "switchNote", Gu.Font(f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)) end
        f.switchNote:ClearAllPoints(); f.switchNote:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD, top0 - 2)
        f.switchNote:SetWidth(w - 2 * Gu.PAD); f.switchNote:SetJustifyH("LEFT"); f.switchNote:SetText(note.text); f.switchNote:Show()
        top0 = top0 - Gu.Height(f.switchNote, note.text) - 6
    elseif rawget(f, "switchNote") then
        f.switchNote:Hide(); UI.switchNote = nil
    end
    if (UI.override or UI.viewing) and not model.rxp then
        -- Ends left of the "=" and "_" icons in the corner (2026-11-28: "Back to my step" sat over the Menu icon).
        f.viewBar:ClearAllPoints(); f.viewBar:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top0); f.viewBar:SetWidth(w - 2 * Gu.PAD + 8)
        if UI.override then
            -- The arrow is on a class, dungeon or Forever quest you clicked (user, 2026-11-14: no way back to the step).
            f.viewBar.label:SetText(L["Arrow on: "] .. (UI.override.text or L["a quest"]))
            f.viewBar.label:SetPoint("RIGHT", f.viewBar.back, "LEFT", -4, 0)
            f.viewBar.go:Hide()
        else
            f.viewBar.label:SetText(string.format(L["Viewing step %d (yours: %s)"], UI.viewing, current or "-"))
            f.viewBar.label:SetPoint("RIGHT", f.viewBar.go, "LEFT", -4, 0)
            f.viewBar.go:Show()
        end
        if f.viewBar.label.SetWordWrap then f.viewBar.label:SetWordWrap(false) end
        f.viewBar:Show()
        top0 = top0 - 24
    else
        f.viewBar:Hide()
    end
    Gu.SetOn(f.stepsButton, Gu.DB().listOpen)
    if Gu.DB().listOpen then h = math.max(h, -top0 + 420); bottom = -(h - 6) end -- room for the part's steps
    local top, fits = Gu.DrawBlocks(f, model, adapter, blocks, w, top0, bottom)
    if model.rxp then top = UI.DrawListBar(f, model, current, w, top - 1) end -- the footer, never hidden
    UI.UpdateBar(f, model, current)
    UI.PlaceSecure(f)
    -- The current block is always shown whole: with 2 or 3 steps at the same place the box grows for them, and
    -- shrinks back with fewer (user, 2026-11-13). Your size limits only what comes after it.
    local mustH = math.floor(-top + 3) -- down to the blocks drawn (block 2 only when it fits your size)
    -- Then, like RestedXP (user, 2026-11-14 screenshots: "on top things I need to do, below only if I resize bigger I can
    -- see all steps"): what to do along the way, then the part's numbered steps filling the room you give the box, and
    -- the class, dungeon and your own quests at the very bottom.
    local along = Gu.AlongText(model, adapter)
    f.along:SetWidth(w - 2 * Gu.PAD); f.along:SetText(along)
    local alongH = along ~= "" and Gu.Height(f.along, along) + 4 or 0
    fits = fits and top - alongH >= bottom
    f.along:SetShown(fits and along ~= "")
    if fits and along ~= "" then f.along:ClearAllPoints(); f.along:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD, top); top = top - alongH end
    f.note:SetText(""); f.note:Hide()
    local extrasH = Gu.ExtrasHeight(f, model, w)
    local listFits = fits and top - (model.rxp and 0 or Gu.BAR) - 40 - extrasH >= bottom
    f.bar:SetShown(listFits or model.rxp); f.list:SetShown(listFits)
    local used = top
    if listFits then
        used = Gu.DrawList(f, model, adapter, current, w, top, bottom + extrasH)
        used = math.min(used, bottom + extrasH)
    else
        for _, r in ipairs(f.rows) do r:Hide() end
    end
    used, fits = Gu.DrawExtras(f, model, w, used, bottom, fits)
    -- Fit the box to what it shows (not while you drag the corner).
    f.fitH = math.max(math.min(h, math.floor(-used + 3)), mustH)
    if not f.sizing then f:SetHeight(f.fitH) end
    UI.target = nil
    current = UI.viewing or current -- the arrow and pin follow the step you're looking at
    if current then
        Gu.Pin()
        local zone, x, y, map = model:Place(current)
        local legs = model:Directions(current)
        local first = legs and legs[1]
        if first and first.x and model.data.uiMaps[first.zone] then
            -- Far away: the arrow points at the first leg (the zeppelin tower, the flight master).
            UI.target = { map = model.data.uiMaps[first.zone], x = first.x, y = first.y, zone = first.zone, text = "1. " .. first.text }
        elseif map and model:Loop(current) then
            -- Kill or loot across an area: the arrow circles the spots where they spawn (user, 2026-11-14).
            local loop = model:Loop(current)
            local here, px, py
            if adapter.position then here, px, py = adapter.position() end
            if here ~= zone then px, py = nil, nil end
            UI.loopAt = UI.loopAt or {}
            local k = DufforthTweaksHelperGuide.NextLoopSpot(loop, UI.loopAt[current], px, py)
            UI.loopAt[current] = k
            UI.target = { map = map, x = loop[k][1], y = loop[k][2], zone = zone,
                          text = string.format(L["Spot %d of %d: "], k, #loop) .. UI.ArrowText(model, blocks[1], adapter), loop = true }
        elseif map and x and y and model:Pinpoint(current) then
            UI.target = { map = map, x = x, y = y, zone = zone, text = UI.ArrowText(model, blocks[1], adapter) }
            UI.target.lift, UI.target.npc = model:Lift(current)
        end
    end
    -- Errands (water, training, repairs) never take the arrow: waypoints are for quests (user, 2026-11-15: "do not put
    -- waypoints to buy water, only for quests"). Their rows stay in the box; a click on one points the arrow there.
    -- RestedXP's route: the arrow walks the active steps' points in order, a ghost goes to the corpse or Spirit Healer.
    local rxui = DufforthTweaksHelperGuideRxUI
    if model.rxp and model.RxArrow and rxui and not UI.viewing then
        UI.target = rxui.Target(model)
        rxui.UpdateMacro(model)
    end
    if UI.override and UI.override.map then UI.target = UI.override end -- you clicked a class or dungeon quest
    if current then
        local st = model.steps[current]
        UI.LogChange("step", "step", string.format(L["%d %s quest %s at %s %s, %s (route %s)"], current, tostring(st and st[1]), tostring(st and st[2]),
            tostring(st and st[3]), tostring(st and st[4]), tostring(st and st[5]), tostring(UI.RouteName())))
    end
    local tg = UI.target
    UI.LogChange("target", "target", tg and string.format("%s %s, %s: %s%s", tostring(tg.zone), tostring(tg.x), tostring(tg.y), Gu.Plain(tg.text),
        UI.override and L[" (a quest you clicked)"] or (tg.lift and (" (lift " .. tg.lift .. ")") or "")) or "none")
    UI.LogChange("settings", "settings", UI.SettingsLine())
    UI.UpdateArrow()
    local mapKey = current
    if model.rxp and model.RxPins then
        -- RestedXP's route: the pins follow the active steps' points (a point reached goes away).
        local ok, pins = pcall(model.RxPins, model)
        local keys = { tostring(Gu.DB().shown) .. tostring(UI.MapOption("miniNumbers")) }
        for _, p in ipairs(ok and pins or {}) do keys[#keys + 1] = p.n .. ":" .. p.k .. (p.arrow and "*" or "") end
        mapKey = table.concat(keys, ",")
        if mapKey ~= UI.miniKey then
            UI.miniKey = mapKey
            local okm, err = pcall(UI.DrawMinimapPins, model)
            if not okm then UI.Log("error", "minimap: " .. tostring(err)) end
        end
    end
    if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() and UI.mapDrawnFor ~= mapKey then
        UI.mapDrawnFor = mapKey
        UI.SafeDrawMap()
    end
end

-- ---- The round icon (user, 2026-11-14): shown while the box is out of sight; a click opens or minimizes the
-- box. Dynamic: it carries the current step's action icon and number, and its tooltip says the step. ----
UI.ICON = "Interface\\AddOns\\DufforthTweaksHelper\\Media\\GuideIcon"
local guideIcon
local function GuideIcon()
    if guideIcon then return guideIcon end
    local b = CreateFrame("Button", "DufforthTweaksHelperGuideIcon", UIParent)
    b:SetSize(40, 40); b:SetFrameStrata("MEDIUM"); b:SetMovable(true); b:EnableMouse(true)
    b:SetClampedToScreen(true); b:RegisterForDrag("LeftButton")
    local p = Gu.DB().iconPoint
    if p then b:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else b:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -260, -200) end
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints()
    if b.icon:SetTexture(UI.ICON) == false then b.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end -- new file: needs a full restart
    -- Hover: the icon itself glows (a round glow, user 2026-11-14: the minimap button's highlight sat off-centre
    -- and looked square).
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetTexture(UI.ICON)
    b.hl:SetBlendMode("ADD"); b.hl:SetAlpha(0.35)
    -- The current step's icon as a round badge on a dark ring (it was a square).
    b.ring = b:CreateTexture(nil, "OVERLAY", nil, 1); b.ring:SetSize(20, 20); b.ring:SetPoint("BOTTOMRIGHT", 5, -5)
    b.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask"); b.ring:SetVertexColor(0.05, 0.05, 0.05, 1)
    b.badge = b:CreateTexture(nil, "OVERLAY", nil, 2); b.badge:SetSize(16, 16); b.badge:SetPoint("CENTER", b.ring, "CENTER")
    if b.badge.SetMask then b.badge:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask") end
    b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.num:SetPoint("TOP", b, "BOTTOM", 0, -1)
    b:SetScript("OnDragStart", function(self) self:StartMoving() end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        Gu.DB().iconPoint = { point, relative, x, y }
    end)
    b:SetScript("OnClick", function() UI.SetCollapsed(not UI.Hidden() and true or false) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Leveling guide"], 1, 0.82, 0)
        if self.text then GameTooltip:AddLine(self.text, 1, 1, 1, true) end
        GameTooltip:AddLine(UI.Hidden() and L["Click: open the guide. Drag: move."] or L["Click: minimize the guide. Drag: move."], 0.6, 0.8, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    guideIcon = b
    return b
end

-- The icon (and the minimap button's badge) show the current step.
function UI.UpdateIcon()
    if not DufforthTweaksHelperGuide then return end
    local b = GuideIcon()
    local model, current = UI.model, UI.lastCurrent
    local d = model and current and DufforthTweaksHelperGuide.Describe(model, current)
    b.badge:SetTexture(d and d.icon or nil); b.badge:SetShown(d ~= nil); b.ring:SetShown(d ~= nil)
    local number = current
    if model and model.rxp and model.RxNumber and model.RxStepOf and current then number = model:RxNumber(model:RxStepOf(current)) or current end
    b.num:SetText(number and (L["Step "] .. number) or "")
    b.text = d and string.gsub(d.action or "", "|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or nil
    local show = UI.GuideOn() and Gu.DB().shown and UI.Hidden()
    b:SetShown(show and true or false)
    if DufforthTweaksHelperMinimap_SetBadge then DufforthTweaksHelperMinimap_SetBadge(show and d and d.icon or nil) end
end

-- Back to your step: the arrow and the game's map pin leave the quest you clicked, and the box shows your step.
function UI.BackToStep()
    UI.override, UI.viewing = nil, nil
    Gu.pinned = nil
    UI.Refresh()
end

-- The arrow and the game's map pin on step i (a click on its card), until you go back to your step.
function UI.PinStep(i)
    local model = UI.model
    if not (model and i) then return end
    local number = i
    if model.rxp and model.RxStepOf then
        -- RestedXP's route: every card is an active step and the arrow already walks them (user, 2026-11-28: an
        -- "Arrow on: Step 806" bar for the step you're on, "fix"). Only a step that isn't active takes the arrow.
        local n = model:RxStepOf(i)
        for _, s in ipairs(model:RxActive()) do
            if s == n then
                if UI.override then UI.override = nil; Gu.pinned = nil; UI.Refresh() end
                return
            end
        end
        number = model.RxNumber and model:RxNumber(n) or i
    end
    local zone, x, y, map = model:Place(i)
    if not (map and x and y) then return end
    local d = DufforthTweaksHelperGuide.Describe(model, i)
    UI.override = { step = i, map = map, x = x, y = y, zone = zone,
                    text = string.format(L["Step %d: %s"], number, Gu.Plain(d and d.action or "")) }
    Gu.pinned = nil
    UI.Refresh()
end

-- Right-click on a step card: its options in a small menu by the mouse.
function UI.StepMenu(i, anchor)
    local model = UI.model
    if not (model and i) then return end
    local m = UI.stepMenu
    if not m then
        m = CreateFrame("Frame", "DufforthTweaksHelperStepMenu", UIParent)
        m:SetFrameStrata("DIALOG"); m:SetSize(190, 10)
        m.bg = m:CreateTexture(nil, "BACKGROUND"); m.bg:SetAllPoints(); m.bg:SetColorTexture(Gu.WINDOW_BG[1], Gu.WINDOW_BG[2], Gu.WINDOW_BG[3], 0.98)
        m.rows = {}
        m.idle = 0
        -- Closes like the main Menu: a moment after the mouse leaves it, or on a click anywhere else (user, 2026-11-15:
        -- "right click on the steps is persistent").
        m:SetScript("OnUpdate", function(self, elapsed)
            if UI.MouseOver(self) then self.idle = 0 else self.idle = self.idle + (elapsed or 0) end
            if self.idle > 0.8 then self:Hide() end
        end)
        pcall(m.RegisterEvent, m, "GLOBAL_MOUSE_DOWN")
        m:SetScript("OnEvent", function(self) if not UI.MouseOver(self) then self:Hide() end end)
        UI.stepMenu = m
    end
    local done = model.saved.skipped[i]
    local options = {
        { L["Put the pin and arrow here"], function() UI.PinStep(i) end },
        { done and L["Undo done"] or L["Mark done"], function() model:ToggleStep(i); UI.Refresh() end },
        { L["Continue from this step"], function() UI.ContinueFrom(i) end },
        { L["Back to my step"], function() UI.BackToStep() end },
    }
    for k, o in ipairs(options) do
        local r = m.rows[k]
        if not r then
            -- A slim text row with a light hover, like the main Menu (user: "focus on text, not on the button").
            r = CreateFrame("Button", nil, m)
            r:SetSize(182, 18); r:SetPoint("TOPLEFT", 4, -4 - (k - 1) * 18)
            r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
            r.label = Gu.Font(r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12)
            r.label:SetPoint("LEFT", 6, 0); r.label:SetJustifyH("LEFT")
            m.rows[k] = r
        end
        r.label:SetText(o[1]); rawset(r, "text", o[1])
        r:SetScript("OnClick", function() m:Hide(); o[2]() end)
        r:Show()
    end
    for k = #options + 1, #m.rows do m.rows[k]:Hide() end
    m:SetHeight(8 + #options * 18)
    m:ClearAllPoints()
    local x, y
    if GetCursorPosition then x, y = GetCursorPosition() end
    local scale = UIParent.GetEffectiveScale and tonumber((UIParent:GetEffectiveScale())) or 1
    if x and y then m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    else m:SetPoint("TOPLEFT", anchor or UIParent, "TOPRIGHT", 4, 0) end
    m.idle = 0
    m:Show()
end

-- Show one step from the list (nil: back to yours).
function UI.ViewStep(i)
    UI.viewing = i
    UI.override = nil
    UI.Refresh()
end

-- Carry on from the step shown: the guide starts there (earlier open steps are left behind).
function UI.ContinueFrom(i)
    if not (i and UI.model) then return end
    UI.model:SetStart(i)
    UI.viewing, UI.follow, UI.scrolled, UI.lastCurrent = nil, true, false, nil
    UI.Refresh()
end

function UI.SetShown(on)
    Gu.DB().shown = on and true or false
    if Gu.box and not on then Gu.box:Hide(); UI.ShowBars(); if arrow then arrow:Hide() end end
    if on then UI.Refresh() end
end

function UI.Toggle() UI.SetShown(not Gu.DB().shown) end

-- Quest and level changes: refresh a moment later (the quest log updates after these events).
local watcher = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
    "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA", "TAXIMAP_OPENED", "HEARTHSTONE_BOUND", "BAG_UPDATE_DELAYED",
    "PLAYER_REGEN_ENABLED", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_XP_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD" }) do pcall(watcher.RegisterEvent, watcher, event) end
local soon = false
watcher:SetScript("OnEvent", function(_, event, a1)
    if not UI.GuideOn() and event ~= "PLAYER_LOGIN" then return end -- guide off: no logging, no redraws
    if event == "PLAYER_LOGIN" then
        pcall(UI.LogLogin)
        -- Questie's yellow objective icons when it's installed (user, 2026-11-14).
        local questie = QuestieLoader ~= nil or (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie"))
        DufforthTweaksHelperGuide.UseQuestieIcons(questie and true or false)
    end
    if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
        -- QUEST_ACCEPTED gives the log index first on older clients, the quest id on newer: log what came.
        UI.Log("quest", event:lower():gsub("quest_", "") .. " " .. tostring(a1))
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        UI.Log("zone", tostring(GetRealZoneText and GetRealZoneText()))
    elseif event == "PLAYER_LEVEL_UP" then
        UI.Log("level", tostring(a1))
    end
    if event == "TAXIMAP_OPENED" then pcall(UI.LearnFlights); pcall(UI.AutoFly) end
    if event == "HEARTHSTONE_BOUND" and GetRealZoneText then Gu.DB().homeZone = DufforthTweaksHelperLocale.ZoneName() end
    if event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" or event == "PLAYER_LOGIN" then pcall(UI.TrackXP) end
    if event == "PLAYER_REGEN_DISABLED" then UI.inCombat = true; pcall(UI.StopBars) end
    if event == "PLAYER_REGEN_ENABLED" then UI.inCombat = false; UI.peek = nil end
    if event == "PLAYER_ENTERING_WORLD" then UI.peek = nil end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then pcall(UI.ApplyLook) end
    if event == "PLAYER_REGEN_DISABLED" then return end -- fading out needs no redraw
    if soon then return end
    soon = true
    local function go()
        soon = false
        local ok, err = pcall(UI.Refresh)
        if not ok then UI.Log("error", "refresh: " .. tostring(err)) end
    end
    if C_Timer then C_Timer.After(0.5, go) else go() end
end)
