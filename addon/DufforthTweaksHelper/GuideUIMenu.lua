-- Guide view, part 6: the guides menu, the progress bar and the step list.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local Gu = UI._

-- Is the mouse over this frame (shown)? frame:IsMouseOver() where it exists, else MouseIsOver (1/nil on old clients).
function UI.MouseOver(frame)
    if not (frame and frame.IsShown and frame:IsShown()) then return false end
    if frame.IsMouseOver then return frame:IsMouseOver() and true or false end
    return MouseIsOver and MouseIsOver(frame) and true or false
end

-- The guide list as a fly-out beside the Menu's "Guides and zones" row (hover opens it).
function UI.OpenGuideMenu()
    local f = Gu.Box()
    if f.guideMenu:IsShown() then return end
    UI.FillGuideMenu() -- first: its width depends on the names
    UI.PlaceGuideMenu()
end

-- Beside the Menu on the side with room, never over it (user, 2026-11-14: with the box near the left edge the
-- list was pushed back on top of the Menu): left, else right, else below.
function UI.SideFor(menuLeft, menuRight, screenRight, width)
    if menuLeft and menuLeft - width - 8 >= 0 then return "left" end
    if menuRight and screenRight and menuRight + width + 8 <= screenRight then return "right" end
    return "below"
end

function UI.PlaceGuideMenu()
    local f = Gu.Box()
    local m = f.guideMenu
    local scale = f.tools.GetEffectiveScale and (f.tools:GetEffectiveScale()) or 1
    local uiScale = UIParent.GetEffectiveScale and (UIParent:GetEffectiveScale()) or 1
    local function screen(v) v = tonumber(v); return v and v * (tonumber(scale) or 1) / (tonumber(uiScale) or 1) or nil end
    local width = (tonumber((m:GetWidth())) or 230) * (tonumber(scale) or 1) / (tonumber(uiScale) or 1)
    local side = UI.SideFor(screen((f.tools:GetLeft())), screen((f.tools:GetRight())), tonumber((UIParent:GetRight())), width)
    m:ClearAllPoints()
    if side == "left" then m:SetPoint("TOPRIGHT", f.tools, "TOPLEFT", -4, 0)
    elseif side == "right" then m:SetPoint("TOPLEFT", f.tools, "TOPRIGHT", 4, 0)
    else m:SetPoint("TOPLEFT", f.tools, "BOTTOMLEFT", 0, -4) end
    m.side = side
    if m.SetFrameLevel and f.tools.GetFrameLevel then m:SetFrameLevel((f.tools:GetFrameLevel() or 0) + 10) end
end

function UI.ToggleGuideMenu()
    local f = Gu.Box()
    if f.guideMenu:IsShown() then f.guideMenu:Hide(); return end
    UI.FillGuideMenu()
end

function UI.FillGuideMenu()
    local f = Gu.Box()
    local data, picked = DufforthTweaksHelperGuideData, Gu.DB().guideName
    -- Guides first (always in view), then the leveling route by zone: a click shows that part in the list.
    local entries = { { nil, L["Leveling 1-60: "] .. L["RestedXP"] .. (Gu.DB().withDungeons and L[" + dungeons"] or ""),
        UI.ROUTE_TIP .. L[" Include dungeons in the Menu switches to RestedXP's dungeon guide."] } }
    for _, g in ipairs(data.guides or {}) do entries[#entries + 1] = { g.name or g[1], g.name or g[1], g.note or g[2] } end
    local race = data.routes[UI.RaceRoute()]
    if race and race.rxp then
        -- RestedXP's guide menu: every route (start, with or without dungeons) and its parts, guide by guide.
        for _, e in ipairs(UI.RouteMenuEntries()) do entries[#entries + 1] = e end
    else
        entries[#entries + 1] = { nil, L["|cffffd100Leveling by zone|r"], "", nil, true }
        local leveling = DufforthTweaksHelperGuide.NewModel(data, UI.RaceRoute(), UI.adapter or UI.GameAdapter(), { skipped = {} })
        for _, p in ipairs(leveling:ZoneParts()) do
            entries[#entries + 1] = { nil, "    |cffcccccc" .. p.title .. "|r", L["Show this part of the leveling route in the list. Your current step still follows what you have done."], p.first }
        end
    end
    f.guideMenu.entries, f.guideMenu.offset = entries, 0
    UI.DrawGuideMenu()
    f.guideMenu:Show()
end

-- Menu rows for RestedXP's routes: a header per route, then its parts; your route first, then the loaded ones, then
-- the other starts (dropped from memory at login: picking one needs a /reload).
-- Row: { guide, title, tip, bracket, header, route, part (0-based, as the steps' p), pruned }.
function UI.RouteMenuEntries()
    local data = DufforthTweaksHelperGuideData
    local list = {}
    for name, r in pairs(data.routes or {}) do if r.rxp then list[#list + 1] = { name, r.parts or {}, false } end end
    for name, r in pairs(data.pruned or {}) do list[#list + 1] = { name, r.parts or {}, true } end
    local current = UI.RouteName()
    table.sort(list, function(a, b)
        if (a[1] == current) ~= (b[1] == current) then return a[1] == current end
        if a[3] ~= b[3] then return not a[3] end
        return a[1] < b[1]
    end)
    local out = {}
    for _, e in ipairs(list) do
        local name, parts, pruned = e[1], e[2], e[3]
        out[#out + 1] = { nil, "|cffffd100" .. name .. "|r" .. (pruned and L[" |cff888888(needs /reload)|r"] or ""), "", nil, true }
        for p, part in ipairs(parts) do
            out[#out + 1] = { nil, "    |cffcccccc" .. part .. "|r" .. (pruned and L[" |cff888888(/reload)|r"] or ""),
                pruned and L["Another start: picked now, loaded after you type /reload (only your start's routes stay in memory)."]
                    or L["Go to this part: the guide continues from its first step."], nil, false, name, p - 1, pruned }
        end
    end
    return out
end

-- A part picked in the Guides menu: that route, from the part's first step. Another start waits for a /reload.
function UI.SelectPart(name, p, pruned)
    local data, db = DufforthTweaksHelperGuideData, Gu.DB()
    local base = string.gsub(name, " %(dungeons%)$", "")
    local raceBase = string.gsub(UI.RaceRoute(), " %(dungeons%)$", "")
    if base == raceBase then db.guideName = nil; db.withDungeons = name ~= base else db.guideName = name end
    if Gu.box and Gu.box.guideMenu then Gu.box.guideMenu:Hide() end
    UI.follow, UI.scrolled, UI.section, UI.override, UI.lastCurrent = true, false, nil, nil, nil
    Gu.pinned = nil
    if pruned or not data.routes[name] then
        db.pendingPart = { route = name, part = p }
        UI.switchNote = { text = string.format(L["|cffffd100%s|r is picked. Type /reload to load it: only your start's routes stay in memory."], name),
            ["until"] = (GetTime and GetTime() or 0) + 30 }
        UI.Refresh()
        return
    end
    local saved = UI.Saved(name)
    local model = DufforthTweaksHelperGuide.NewModel(data, name, UI.adapter or UI.GameAdapter(), saved)
    local n = model.RxPartStart and model:RxPartStart(p)
    if n then model:RxGoTo(n) end
    UI.Refresh()
end

function UI.ScrollGuideMenu(by)
    local m = Gu.Box().guideMenu
    local most = math.max(0, #(m.entries or {}) - Gu.MENU_ROWS)
    m.offset = math.max(0, math.min(most, (m.offset or 0) + by))
    UI.DrawGuideMenu()
end

function UI.DrawGuideMenu()
    local f = Gu.Box()
    local m, data, picked = f.guideMenu, DufforthTweaksHelperGuideData, Gu.DB().guideName
    local entries, offset, widest = m.entries or {}, m.offset or 0, 0
    for k, r in ipairs(f.guideRows) do
        local e = entries[offset + k]
        if e then
            r.guide, r.title, r.note, r.bracket, r.isHeader = e[1], e[2], e[3], e[4] or false, e[5] or false
            r.route, r.part, r.pruned = e[6] or false, e[7] or false, e[8] or false
            local on = not e[4] and not e[5] and not e[6] and ((e[1] == picked) or (e[1] == nil and not (picked and data.routes[picked])))
            r.label:SetText((on and L["|cff40ff40> |r"] or "   ") .. e[2]); r:Show()
            local sw = tonumber(r.label.GetStringWidth and r.label:GetStringWidth()) or 0
            widest = math.max(widest, sw)
        else
            r:Hide()
        end
    end
    -- As wide as the longest name (within limits), so text stays inside the menu and every row is clickable.
    local w = math.max(Gu.MENU_MIN_W, math.min(Gu.MENU_MAX_W, widest + 24))
    for _, r in ipairs(f.guideRows) do r:SetWidth(w - 4) end
    local shown = math.min(#entries - offset, Gu.MENU_ROWS)
    local below = #entries - offset - shown
    if offset > 0 or below > 0 then
        m.more:SetText(string.format(L["Scroll for more: %d above, %d below"], offset, below)); m.more:Show()
    else
        m.more:SetText(""); m.more:Hide()
    end
    m:SetWidth(w)
    m:SetHeight(4 + shown * 20 + ((offset > 0 or below > 0) and 16 or 0))
end

-- A click on an extra: open or close a list, or point the arrow (and a map pin) at a quest's giver.
function UI.ExtraClicked(item)
    if not item then return end
    if item.forever then
        local q = item.forever
        if q.x and q.map then UI.override = { id = q.id, map = q.map, x = q.x, y = q.y, zone = q.zone, text = L["Forever quest: "] .. q.title } end
        UI.Refresh()
        return
    end
    if item.toggle then
        Gu.DB()[item.toggle] = not Gu.DB()[item.toggle]
    elseif item.entry then
        local e = item.entry
        if UI.override and UI.override.id == e.id then
            UI.override = nil
        else
            local map = DufforthTweaksHelperGuideData.uiMaps[e.zone]
            UI.override = { id = e.id, map = map, x = e.x, y = e.y, zone = e.zone, text = item.kind .. ": " .. e.title .. " - " .. (e.giver or "") }
        end
        Gu.pinned = nil
    end
    UI.Refresh()
end

-- Along the way: map-wide objectives in your log, with the game's progress.
function Gu.AlongText(model, adapter)
    local parts = {}
    for _, i in ipairs(model:Along()) do
        local here = adapter and adapter.zone and adapter.zone()
        if (UI.inTopBlock and UI.inTopBlock[i]) or (here and here ~= "" and model.steps[i][3] ~= here) then -- shown, or another zone
            -- already in the top block (the whole trip)
        else
            local action, lines = Gu.StepText(model, i, adapter)
            parts[#parts + 1] = action .. (lines ~= "" and ("\n      " .. string.gsub(lines, "\n", "\n      ")) or "")
        end
    end
    local text = #parts > 0 and (L["|cff80b3ffAlong the way|r |cff888888(kill them as you go)|r\n"] .. table.concat(parts, "\n")) or ""
    -- Other quests in your log you can do right here (user, 2026-11-14), with the game's progress.
    local current = model:Current()
    local also = (current and not model.rxp) and model:AlsoHere(current) or {} -- not on RestedXP's route (user, 2026-11-26)
    if #also > 0 then
        local lines = {}
        for _, a in ipairs(also) do
            local progress, name = "", a.name
            local list = adapter and adapter.objectives and adapter.objectives(a.quest) or {}
            local k = DufforthTweaksHelperGuide.MatchObjective(list, a.goal or { [2] = a.name }, a.goals)
            if k and list[k].text then
                progress = " |cffaaaaaa" .. list[k].text .. "|r"
                if not string.find(list[k].text, a.name, 1, true) then name = DufforthTweaksHelperGuide.ObjectiveName(list[k].text) or a.name end
            end
            lines[#lines + 1] = string.format(L["  |cffd0d0d0%s|r%s |cff888888for %s|r"], name, progress, a.title)
        end
        text = text .. (text ~= "" and "\n" or "") .. L["|cff80b3ffAlso here|r |cff888888(other quests in your log)|r\n"] .. table.concat(lines, "\n")
    end
    return text
end

function Gu.DrawProgress(f, model, current, w, top)
    local k = current and model:SectionOf(current)
    local done, total = 0, 0
    if k then done, total = model:SectionProgress(k) else done, total = 1, 1 end
    local pct = total > 0 and done / total or 1
    f.progress:ClearAllPoints(); f.progress:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top); f.progress:SetSize(w - 4 * Gu.ICON - 18, Gu.PROGRESS)
    f.progress:SetValue(pct)
    local title = k and DufforthTweaksHelperGuide.SectionTitle(model:Sections()[k]) or L["Route finished"]
    local route = current and math.floor((current - 1) / math.max(1, #model.steps) * 100) or 100
    f.progress.routeText = string.format(L["Whole route: %d%% done"], route)
    -- Side by side, never on top of each other (user, 2026-11-14): with little room the zone %, then the guide name,
    -- then "Level up in" go first; whatever is left is cut with "...".
    f.progress.title, f.progress.pct, f.progress.barW = title, pct, w - 4 * Gu.ICON - 18
    UI.FitProgress(f)
    return top - Gu.PROGRESS - 2
end

-- The bar's two texts side by side, never on top of each other (user, 2026-11-14 and 2026-11-21):
-- with little room the zone %, then the guide name, then the long pace or flight text go first;
-- whatever is left is cut with "...". Runs on each redraw and each second of a flight.
-- What the bottom line means: its part, how much of it and of the route is done, your experience an hour.
function UI.ProgressTip(bar)
    local lines = {}
    if bar.title then lines[1] = bar.title end
    if UI.GuideLabel() ~= L["Leveling"] then lines[#lines + 1] = L["Guide: "] .. UI.GuideLabel() end
    lines[#lines + 1] = string.format(L["This part of the route: %d%% done"], math.floor((bar.pct or 0) * 100 + 0.5))
    lines[#lines + 1] = bar.routeText
    local summary = DufforthTweaksHelperGuide.TrackSummary(Gu.DB().tracker or {})
    if summary.perHour then lines[#lines + 1] = string.format(L["Experience an hour: %d"], summary.perHour) end
    return table.concat(lines, "\n")
end

function UI.FitProgress(f)
    local bar = f.progress
    if not bar.title or not bar.barW then return end
    local title, barW = bar.title, bar.barW
    -- The plain guide's name is only in the hover (user, 2026-11-28: "Leveling 12-17 The Barrens" took room); a guide
    -- you switched to still says its name (user, 2026-11-14: they all looked the same).
    local zonePct = string.format(L["zone %d%%"], math.floor((bar.pct or 0) * 100 + 0.5))
    local pace, shortPace
    if UI.flight then -- flying: when you land
        pace, shortPace = UI.FlightText(), UI.FlightText(true)
    else
        pace = UI.PaceText(false) or ""
        shortPace = string.gsub(pace, "^Level up in ", "")
    end
    local tries = {
        { title .. "   " .. zonePct, pace }, { title, pace }, { title, shortPace }, { title, "" },
    }
    local label = UI.GuideLabel()
    if label ~= L["Leveling"] then
        local named = "|cffffd100" .. label .. "|r   " .. title
        for k, t in ipairs({ { named .. "   " .. zonePct, pace }, { named, pace }, { named, shortPace } }) do
            table.insert(tries, k, t)
        end
    end
    UI.barWidth = barW
    local measure = UI.TextWidth or UI.MeasureText
    local pick = tries[#tries]
    for _, t in ipairs(tries) do
        local paceW = t[2] ~= "" and measure(bar.pace, t[2]) + 14 or 0
        if measure(bar.label, t[1]) + paceW + 8 <= barW then pick = t; break end
    end
    bar.pace:SetText(pick[2])
    local paceW = pick[2] ~= "" and measure(bar.pace, pick[2]) + 14 or 0
    bar.label:SetWidth(math.max(20, barW - paceW - 8))
    bar.label:SetText(pick[1])
    UI.progressPick = pick
end

-- The part RestedXP's guide list shows (the pointer's), or nil off RestedXP's route.
function UI.RxListPart(model)
    local rec = model.rxp and model.RxAt and model.RxStepState and model:Rec(model:RxAt())
    return rec and rec.p or nil
end

-- The bar over the list. RestedXP's route: its guide label, always under the cards like RestedXP's frame (the part's
-- name and group); other guides: the section, Done / Next and < >.
-- Your class: its localized name in its colour, and its token for the icon.
function UI.ClassTag()
    if not UnitClass then return "", nil end
    local name, token = UnitClass("player")
    local color = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    local hex = color and color.colorStr or "ffffd100"
    return "|c" .. hex .. tostring(name or "") .. "|r", token
end

function UI.DrawListBar(f, model, current, w, top)
    local sections = model:Sections()
    if UI.follow or not UI.section then UI.section = current and model:SectionOf(current) or #sections end
    if UI.jump then UI.section, UI.follow, UI.scrolled = UI.jump, false, true end -- browsed to a part or bracket
    local sec = sections[UI.section]
    local rxPart = UI.RxListPart(model)
    local width = w - (rxPart and 2 or 2 * Gu.PAD - 8)
    f.bar:ClearAllPoints(); f.bar:SetPoint("TOPLEFT", f, "TOPLEFT", rxPart and 1 or Gu.PAD - 4, top)
    f.bar:SetSize(width, rxPart and Gu.FOOTER or Gu.BAR)
    for _, b in ipairs({ f.doneToggle, f.nextToggle, f.prevSection, f.nextSection }) do b:SetShown(rxPart == nil) end
    f.bar.logo:SetShown(rxPart ~= nil); f.bar.sub:SetShown(rxPart ~= nil); f.bar.classIcon:SetShown(rxPart ~= nil)
    f.bar.label:ClearAllPoints()
    if rxPart then
        -- RestedXP's banner: the part's name over the guide's; nothing else (user, 2026-11-28: no "12/37", Done, Next).
        local sub = model:RxSubName(rxPart)
        local class, token = UI.ClassTag()
        local text = Gu.FOOTER + 2
        local room = width - text - 2 * Gu.ICON - 8 - 22 -- left of the class icon and the 2 x 2 buttons
        f.bar.label:SetPoint("TOPLEFT", f.bar, "TOPLEFT", text, -5); f.bar.label:SetWidth(room)
        f.bar.label:SetText("|cffffd100" .. model:RxPartName(rxPart) .. "|r")
        f.bar.sub:ClearAllPoints(); f.bar.sub:SetPoint("BOTTOMLEFT", f.bar, "BOTTOMLEFT", text, 5); f.bar.sub:SetWidth(room)
        local short = sub:gsub("^Speedrun Guide ", "Guide ")
        f.bar.sub:SetText(class .. "  |cffc0c0d0" .. short .. "|r")
        local coords = token and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
        if coords then
            f.bar.classIcon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            f.bar.classIcon:SetTexCoord(unpack(coords))
        end
        f.bar.classIcon:SetShown(coords ~= nil)
        f.bar.partTip = model:RxPartName(rxPart) .. "\n" .. sub .. "\n" .. class
    else
        f.bar.partTip = nil
        f.bar.label:SetPoint("LEFT", 6, 0); f.bar.label:SetPoint("RIGHT", f.doneToggle, "LEFT", -4, 0)
        f.bar.label:SetText(string.format(L["%s  |cff888888%d/%d|r"], DufforthTweaksHelperGuide.SectionTitle(sec), UI.section, #sections))
    end
    -- On RestedXP's route there is no header (user, 2026-11-28): previous and next over menu and minimize, in the
    -- footer. A questline guide keeps them in its header.
    for _, b in ipairs({ f.back, f.skip, f.menuButton, f.hide }) do b:ClearAllPoints() end
    f.strip:SetShown(rxPart == nil)
    if rxPart then
        f.skip:SetPoint("TOPRIGHT", f.bar, "TOPRIGHT", -2, 0)
        f.back:SetPoint("TOPRIGHT", f.bar, "TOPRIGHT", -2 - Gu.ICON, 0)
        f.hide:SetPoint("BOTTOMRIGHT", f.bar, "BOTTOMRIGHT", -2, 0)
        f.menuButton:SetPoint("BOTTOMRIGHT", f.bar, "BOTTOMRIGHT", -2 - Gu.ICON, 0)
    else
        f.hide:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
        f.menuButton:SetPoint("RIGHT", f.hide, "LEFT", -2, 0)
        f.skip:SetPoint("RIGHT", f.menuButton, "LEFT", -4, 0)
        f.back:SetPoint("RIGHT", f.skip, "LEFT", -2, 0)
    end
    for _, b in ipairs({ f.back, f.skip, f.menuButton, f.hide }) do b:SetFrameLevel((f.bar:GetFrameLevel() or 1) + 20) end
    Gu.SetOn(f.doneToggle, Gu.DB().showDone); Gu.SetOn(f.nextToggle, Gu.DB().showNext)
    f.bar:Show()
    return top - (rxPart and Gu.FOOTER or Gu.BAR) - 2
end

function Gu.DrawList(f, model, adapter, current, w, top, bottom)
    local rxPart = UI.RxListPart(model)
    if not rxPart then top = UI.DrawListBar(f, model, current, w, top) end -- RestedXP's route: drawn under the cards
    local sections = model:Sections()
    local sec = rxPart or sections[UI.section]
    local room = top - bottom
    f.list:ClearAllPoints(); f.list:SetPoint("TOPLEFT", f, "TOPLEFT", Gu.PAD - 4, top); f.list:SetSize(w - 2 * Gu.PAD + 8, math.max(10, room))
    for _, r in ipairs(f.rows) do r:Hide() end
    if not sec then f.empty:SetText(""); return top end
    local states = (model.rxp and model.RxStepState) and {} or model:States(#model.steps)
    local items = rxPart and UI.RxPartItems(model, rxPart) or Gu.ListItems(model, states)
    if UI.jump then
        -- Browsed to a part: start at its header.
        for k, item in ipairs(items) do if item.header == UI.jump then UI.offset = k; break end end
        UI.jump = nil
    elseif UI.follow and not UI.scrolled then
        -- Following: the current step with the steps behind you above it (more of them in a taller box).
        -- RestedXP's list starts at your step (2026-11-28 screenshot: 76, 77, 78, 79); scroll up for the ones behind.
        local behind = rxPart and 0 or math.floor(math.max(1, room / 24) * 0.4)
        UI.offset = 1
        local at = current and model.RxStepOf and model:RxStepOf(current)
        for k, item in ipairs(items) do
            if (item.rx and item.rx == at) or (not item.rx and item.step and item.step == current) then UI.offset = math.max(1, k - behind); break end
        end
    end
    UI.offset = math.max(1, math.min(UI.offset or 1, math.max(1, #items)))
    f.empty:SetText(#items == 0 and L["No steps to show: Done and Next choose which ones."] or "")
    local inner, y, n = w - 2 * Gu.PAD, 0, 0
    for k = UI.offset, #items do
        if n >= Gu.ROWS then break end
        local item, r = items[k], f.rows[n + 1]
        local text, state
        if item.header then
            r.isHeader, r.step, r.rx = true, nil, false
            text = "|cffffd100" .. DufforthTweaksHelperGuide.SectionTitle(sections[item.header]) .. "|r"
            local sec = sections[item.header]
            if model.rxp and sec and sec.part then
                -- RestedXP's guide title: the part's name, then its group ("26-28 Ashenvale" / "Speedrun Guide 22-30").
                local sub = model:RxSubName(sec.part)
                text = "|cffffd100" .. model:RxPartName(sec.part) .. "|r" .. (sub ~= "" and ("\n|cffd0d0d0" .. sub .. "|r") or "")
            end
            r.num:SetText(""); r.check:Hide()
        elseif item.rx then
            local n = item.rx
            state = item.state
            r.isHeader, r.step, r.rx = false, item.step, n
            local parts = {}
            for _, line in ipairs(model:RxDisplay(n)) do
                parts[#parts + 1] = line.row and UI.RxLineText(model, line.row, adapter, line.said) or line.text
            end
            text = table.concat(parts, "\n")
            if state == "done" then text = Gu.DONE_MARK .. text
            elseif state == "along" then text = L["|cff80b3ff(along the way)|r "] .. text end
            r.num:SetText(model.RxNumber and model:RxNumber(n) or n)
            r.check:Show()
            r.check.mark:SetShown(model:RxStepTicked(n))
        else
            r.rx = false
            local i = item.step
            local action, lines = Gu.StepText(model, i, adapter)
            state = states[i]
            r.isHeader, r.step = false, i
            text = action .. (lines ~= "" and ("\n" .. lines) or "")
            if state == "done" then text = Gu.DONE_MARK .. text
            elseif state == "passed" then text = L["|cff9d9d9d(passed by)|r "] .. text
            elseif state == "along" then text = L["|cff80b3ff(along the way)|r "] .. text end
            r.num:SetText(i)
            r.check:Show()
            r.check.mark:SetShown(model.saved.skipped[i] and true or false)
        end
        r.label:SetWidth(inner - 56)
        r.label:SetText(text)
        local h = math.max(item.header and 18 or 20, Gu.Height(r.label, text) + 6)
        if -y + h > room and n > 0 then break end -- no half rows over the edge
        n = n + 1
        r:SetAlpha((state == "done" or state == "passed") and 0.55 or 1)
        if item.header then r.band:SetColorTexture(Gu.EDGE[1], Gu.EDGE[2], Gu.EDGE[3], 1)
        else r.band:SetColorTexture(1, 1, 1, state == "current" and 0.08 or 0) end
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, y); r:SetSize(w - 2 * Gu.PAD + 8, h); r:Show()
        y = y - h - 2
    end
    if n == 0 and f.empty:GetText() ~= "" then y = y - 20 end
    return top + y -- the lowest point drawn
end
