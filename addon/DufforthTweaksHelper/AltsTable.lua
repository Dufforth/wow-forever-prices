-- The Alts tab: one table, one row per character (rows: AltsData.lua). Columns are as wide as their measured text; when
-- the window is too narrow "Full in" then "Where" go to the hover, then only the name is cut. Level is the first
-- column and always stays (user, 2026-12-20: "level first").
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local T = DufforthTweaksHelperAltsTable or {}
DufforthTweaksHelperAltsTable = T

local ROW_H, TOP, ICON, SLOT_GAP, SLOT_H = 20, -40, 14, 2, 16
local MAIL_ICON = "Interface\\Minimap\\Tracking\\Mailbox"
local MAX_TABLE = 560 -- the table stays about this wide however wide the window is
local ALERT_BAND = { wasted = { 0.36, 0.08, 0.52, 0.40 }, urgent = { 0.55, 0.12, 0.12, 0.35 } } -- by R.State
local ZZZ_W = 16 -- the inn mark at the right end of the Rested bar; measured on each redraw (bigger fonts)
local ME_BAND = { 0.30, 0.55, 0.90, 0.14 }
local DROP_ORDER = { "full", "where", "zzz" } -- zzz: the inn mark (it is in the row hover as Where) -- the columns that go to the hover first when the window is narrow
-- {buff icons, buff times shown}, tried in this order. Every cooldown always shows (user, 2026-12-13: "im only seeing 1
-- cooldown of 2"); the buffs give up their time (in the hover) and then icons.
local TRIES = { { T.MAX_BUFF, true }, { T.MAX_BUFF, false }, { 2, false }, { 1, false } }

local function Columns()
    return {
        { key = "level", min = 18, j = "CENTER", title = L["Lvl"], sort = "level", tip = L["Level now."] },
        { key = "class", min = 18, j = "LEFT", title = "" },
        { key = "name", min = 60, j = "LEFT", title = L["Name"], sort = "name",
            tip = L["When most characters share a first name, only the last name shows. The full name is in the hover."] },
        { key = "cd", min = 40, j = "LEFT", title = L["Cooldowns"], sort = "cd",
            tip = L["Profession cooldowns, soonest first. Green: ready. On your own character, click a ready one to craft it, search for what it needs or use it."] },
        { key = "rested", min = 44, j = "CENTER", title = L["Rested"], sort = "rested",
            tip = L["Rested XP as a part of a level; 150% is the most. zzz: logged out in an inn or city."] .. "\n"
                .. L["Purple: full, rest is wasted. Red: full within 1 day. Gold: a level or more. Green: half a level. Grey: less."] },
        { key = "full", min = 46, j = "RIGHT", title = L["Full in"], tip = L["Time until no more rest fits."] },
        { key = "buff", min = 30, j = "LEFT", title = L["Buffs"],
            tip = L["World buffs and the time left. The timer runs only while the character is logged in."] },
        { key = "auc", min = 24, j = "LEFT", title = L["Mail"], sort = "auc",
            tip = L["A mailbox: auction mail is waiting. Hover it to see what. Right-click it: forget what is waiting (already picked up)."] },
        { key = "where", min = 30, j = "CENTER", title = L["Where"],
            tip = L["Inn: logged out in an inn or city, so rest fills faster. Out: 4x slower."] },
        { key = "del", min = 14, j = "CENTER", title = "" },
    }
end

local function Leave() if GameTooltip then GameTooltip:Hide() end end

-- An icon with a short text beside it: a cooldown, or a buff. `slot.tip` is its hover.
local function NewSlot(parent)
    local R = DufforthTweaksHelperRested
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(40, SLOT_H)
    s.icon = s:CreateTexture(nil, "ARTWORK"); s.icon:SetSize(ICON, ICON); s.icon:SetPoint("TOPLEFT", 0, -1)
    s.fs = R.Line(s, "GameFontHighlight", ICON + 3, -2, 30, "LEFT")
    s.onEnter = function(self) R.Tip(self, rawget(self, "tip")) end
    s:SetScript("OnEnter", function(self) self.onEnter(self) end)
    s:SetScript("OnLeave", Leave)
    s:Hide()
    return s
end

local function NewRow(page, inner, redraw)
    local R, A = DufforthTweaksHelperRested, DufforthTweaksHelperAuctions
    local C = DufforthTweaksHelperCooldowns
    local r = CreateFrame("Button", nil, page)
    r:SetSize(inner + 4, ROW_H - 2)
    r.band = r:CreateTexture(nil, "BACKGROUND"); r.band:SetAllPoints()
    r.accent = r:CreateTexture(nil, "BORDER"); r.accent:SetPoint("TOPLEFT"); r.accent:SetPoint("BOTTOMLEFT"); r.accent:SetWidth(3)
    r.track = r:CreateTexture(nil, "BORDER"); r.track:SetHeight(ROW_H - 6); r.track:SetColorTexture(1, 1, 1, 0.08)
    r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetHeight(ROW_H - 6)
    r.classIcon = r:CreateTexture(nil, "OVERLAY"); r.classIcon:SetSize(16, 16)
    r.zzz = R.Line(r, "GameFontNormalSmall", 0, -4, ZZZ_W, "RIGHT"); r.zzz:SetText("zzz")
    r.cells = {}
    for _, c in ipairs(Columns()) do
        if c.key == "name" or c.key == "level" or c.key == "rested" or c.key == "full" or c.key == "where" then
            r.cells[c.key] = R.Line(r, "GameFontHighlight", 4, -3, c.min, c.j)
        end
    end
    r.cd, r.buff = {}, {}
    for k = 1, T.MAX_CD do
        local s = NewSlot(r)
        s:SetScript("OnClick", function(self)
            local a = rawget(self, "action")
            if a and C then C.Click(a); redraw() end
        end)
        r.cd[k] = s
    end
    for k = 1, T.MAX_BUFF do r.buff[k] = NewSlot(r) end
    r.auc = CreateFrame("Button", nil, r)
    r.auc:SetSize(40, SLOT_H)
    r.auc.icon = r.auc:CreateTexture(nil, "ARTWORK"); r.auc.icon:SetSize(16, 16); r.auc.icon:SetPoint("TOPLEFT")
    r.auc:RegisterForClicks("RightButtonUp")
    r.auc:SetScript("OnEnter", function(self) R.Tip(self, rawget(self, "tip")) end)
    r.auc:SetScript("OnLeave", Leave)
    r.auc:SetScript("OnClick", function(self)
        local key = rawget(self, "key")
        if key and A then A.Forget(key); redraw() end
    end)
    -- Remove: a first click asks, a second one removes (a deleted character stays until then).
    r.del = CreateFrame("Button", nil, r)
    r.del:SetSize(14, SLOT_H)
    r.del.fs = R.Line(r.del, "GameFontDisableSmall", 0, -3, 14, "CENTER")
    r.del:SetScript("OnEnter", function(self) R.Tip(self, L["Remove this character from the addon (a deleted one). Click twice."]) end)
    r.del:SetScript("OnLeave", Leave)
    r.del:SetScript("OnClick", function(self)
        local key = rawget(self, "key")
        if not key then return end
        if T.confirm == key then T.confirm = nil; T.Forget(key) else T.confirm, T.confirmName = key, rawget(self, "name") end
        redraw()
    end)
    r:SetScript("OnEnter", function(self) R.Tip(self, rawget(self, "tip")) end)
    r:SetScript("OnLeave", Leave)
    r:Hide()
    return r
end

-- Fills the slots of one cell; returns the widest slot text and how many slots are used.
local function FillSlots(slots, items, fill, cap)
    local widest, used = 0, math.min(#items, #slots, cap)
    for k, slot in ipairs(slots) do
        if k <= used then
            fill(slot, items[k])
            widest = math.max(widest, DufforthTweaksHelperRested.TextWidth(slot.fs))
        else
            slot:Hide(); slot.fs:SetText("")
        end
    end
    return widest, used
end

local function FillCooldown(row, now)
    local C = DufforthTweaksHelperCooldowns
    local R = DufforthTweaksHelperRested
    return function(slot, cd)
        local a = cd.me and cd.left <= 0 and C.Action(cd) or nil
        slot.action = a and a.kind and a or nil
        slot.icon:SetTexture(C.IconFor(cd.key, cd.spell))
        slot.icon:SetAlpha(cd.left <= 0 and 1 or 0.55)
        slot.fs:SetText(C.SlotText(cd, a))
        slot.tip = C.SlotTip(cd, a)
    end
end

local function FillBuff(slot, b)
    local R = DufforthTweaksHelperRested
    slot.icon:SetTexture(b.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    slot.fs:SetText(R.Brief(b.left))
    slot.tip = b.name .. "\n" .. R.TipRow(L["Left"], R.Paint("good", R.Duration(b.left))) .. "\n"
        .. R.TipNote(L["Paused while logged out"])
end

-- Places the slots of a cell at `x` (row coordinates), each `slotW` wide.
local function PlaceSlots(slots, used, x, slotW)
    for k = used + 1, #slots do slots[k]:Hide() end
    for k = 1, used do
        local s = slots[k]
        s:SetPoint("TOPLEFT", x + (k - 1) * (slotW + SLOT_GAP), -2); s:SetSize(slotW, SLOT_H)
        s.fs:SetWidth(math.max(1, slotW - ICON - 3))
        s:Show()
    end
end

-- Builds the tab on `page`; returns the function that redraws it (the window calls it on every refresh).
function T.Build(page, width)
    local R, A, C = DufforthTweaksHelperRested, DufforthTweaksHelperAuctions, DufforthTweaksHelperCooldowns
    local inner = width - 24
    local allCols = Columns()
    local redraw
    local zzzOn = true
    local function HoverLine(y)
        local box = CreateFrame("Frame", nil, page)
        box:SetPoint("TOPLEFT", 8, y); box:SetSize(inner + 4, 14); box:EnableMouse(true)
        box:SetScript("OnEnter", function(self) R.Tip(self, rawget(self, "tip")) end)
        box:SetScript("OnLeave", Leave)
        return box, R.Line(box, "GameFontHighlightSmall", 4, -1, inner)
    end
    local summaryBox, summary = HoverLine(-4)

    local heads = {}
    for _, c in ipairs(allCols) do
        local btn = CreateFrame("Button", nil, page)
        btn:SetSize(c.min, 14); btn:RegisterForClicks("LeftButtonUp")
        btn:SetFrameLevel((page:GetFrameLevel() or 0) + 5) -- over anything a row may stretch into
        local text = R.Line(btn, "GameFontDisableSmall", 0, 0, c.min, c.j)
        local tip = c.tip and ((c.title ~= "" and (c.title .. "\n") or "") .. c.tip
            .. (c.sort and ("\n" .. R.TipNote(L["Click to sort."])) or ""))
        btn:SetScript("OnEnter", function(self) R.Tip(self, tip) end)
        btn:SetScript("OnLeave", Leave)
        if c.sort then btn:SetScript("OnClick", function() T.SetSort(c.sort); redraw() end) end
        local grip = CreateFrame("Button", nil, page)
        grip:SetSize(7, 14); grip:RegisterForClicks("RightButtonUp")
        grip:SetScript("OnEnter", function(self) R.Tip(self, L["Drag to resize this column. Right-click: back to automatic widths."]) end)
        grip:SetScript("OnLeave", Leave)
        grip:SetScript("OnMouseDown", function(self, button)
            if button == "RightButton" then return end
            self.from, self.w0 = GetCursorPosition and GetCursorPosition() or 0, self.w
            self:SetScript("OnUpdate", function(s)
                if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then s:SetScript("OnUpdate", nil); return end
                local scale = (page.GetEffectiveScale and page:GetEffectiveScale()) or 1
                T.SetColWidth(c.key, math.max(c.min, s.w0 + ((GetCursorPosition and GetCursorPosition() or 0) - s.from) / scale))
                redraw()
            end)
        end)
        grip:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
        grip:SetScript("OnClick", function() T.ResetColWidths(); redraw() end)
        heads[c.key] = { btn = btn, fs = text, grip = grip }
    end
    local rows = {}
    for k = 1, R.MAX_ROWS do rows[k] = NewRow(page, inner, function() redraw() end) end
    local empty = R.Line(page, "GameFontHighlight", 12, TOP - 4, inner)
    if empty.SetWordWrap then empty:SetWordWrap(true) end

    -- The top line: what needs you, in counts (names in the hover).
    local function Summary(list, shown, counts)
        local parts, tips = {}, {}
        if #counts.full > 0 then
            parts[#parts + 1] = R.Paint("full", string.format(L["Rest full: %d"], #counts.full))
            tips[#tips + 1] = string.format(L["Rest full: %s"], table.concat(counts.full, ", "))
        end
        if counts.ready > 0 then
            local names = {}
            for name in pairs(counts.readyNames) do names[#names + 1] = name end
            table.sort(names)
            parts[#parts + 1] = R.Paint("good", string.format(L["Cooldowns ready: %d"], counts.ready))
            tips[#tips + 1] = string.format(L["Cooldowns ready: %s"], table.concat(names, ", "))
        end
        local text = table.concat(parts, "   ")
        if text == "" and #list > shown then text = string.format(L["%d characters; make the window taller to see all."], #list) end
        if T.confirm then
            text = R.Paint("full", string.format(L["Remove %s? Click the red x again."], tostring(T.confirmName)))
            tips = {}
        end
        summary:SetText(text)
        summaryBox.tip = #tips > 0 and table.concat(tips, "\n") or (text ~= "" and text or nil)
    end

    -- Texts and widths of the shown rows; returns the widest text of every column.
    local function Measure(list, shown, now, sortKey, reverse, caps)
        local widths = {}
        for _, c in ipairs(allCols) do
            local mark = c.sort == sortKey and (reverse and " ^" or " v") or ""
            heads[c.key].fs:SetText(c.sort == sortKey and ("|cffffd100" .. c.title .. mark .. "|r") or c.title)
            widths[c.key] = R.TextWidth(heads[c.key].fs)
        end
        local cdW, buffW, cdN, buffN = 0, 0, 0, 0
        local short = T.ShortNames(list)
        for k = 1, shown do
            local row, r = list[k], rows[k]
            local cells = R.Cells(row)
            cells.name = short[row.key] or cells.name
            for key, fs in pairs(r.cells) do
                fs:SetText(cells[key] or "")
                widths[key] = math.max(widths[key] or 0, R.TextWidth(fs))
            end
            local w, n = FillSlots(r.cd, row.cds, FillCooldown(row, now), caps.cd); cdW, cdN = math.max(cdW, w), math.max(cdN, n)
            w, n = FillSlots(r.buff, row.buffs, FillBuff, caps.buff); buffW, buffN = math.max(buffW, w), math.max(buffN, n)
            if not caps.text then for _, s in ipairs(r.buff) do s.fs:SetText("") end end
            if row.auc and A and A.Waiting(row.auc) then r.auc.icon:SetTexture(MAIL_ICON); r.auc.icon:Show() else r.auc.icon:Hide() end
        end
        if shown > 0 then ZZZ_W = math.max(16, math.ceil(R.TextWidth(rows[1].zzz)) + 2) end
        widths.rested = (widths.rested or 0) + ZZZ_W -- room for the inn mark right of the text
        local cdSlot, buffSlot = ICON + 3 + cdW, caps.text and ICON + 3 + buffW or ICON
        widths.cd = math.max(widths.cd, cdN * cdSlot + math.max(0, cdN - 1) * SLOT_GAP)
        widths.buff = math.max(widths.buff, buffN * buffSlot + math.max(0, buffN - 1) * SLOT_GAP)
        return widths, { cd = cdSlot, buff = buffSlot, cdN = cdN, buffN = buffN }
    end

    -- Which columns stay: "Full in", then "Where", go to the hover when the rest does not fit (then only the name is cut).
    local function Active(widths, dropN)
        local dropped, cols = {}, {}
        for i = 1, dropN do dropped[DROP_ORDER[i]] = true end
        local function need()
            local used, n = 0, 0
            for _, c in ipairs(allCols) do
                local w = (widths[c.key] or 0) - (c.key == "rested" and dropped.zzz and ZZZ_W or 0)
                if not dropped[c.key] then used = used + math.max(c.min, w + 3); n = n + 1 end
            end
            return used + 5 * (n - 1)
        end
        for _, c in ipairs(allCols) do if not dropped[c.key] then cols[#cols + 1] = c end end
        return cols, dropped, need() <= inner
    end

    local function PlaceRow(r, row, k, now, cols, byKey, extra, caps)
        local x = function(key) return byKey[key] and byKey[key].x - 8 end
        for key, fs in pairs(r.cells) do
            local c = byKey[key]
            local pad = key == "rested" and zzzOn and ZZZ_W or 0 -- the Rested text keeps clear of the inn mark
            if c then fs:SetPoint("TOPLEFT", c.x - 8, -3); fs:SetWidth(math.max(1, c.w - pad)) else fs:SetText("") end
        end
        r.classIcon:SetPoint("TOPLEFT", x("class"), -2)
        R.SetClassIcon(r.classIcon, row.class)
        local cells = R.Cells(row)
        local bar = byKey.rested
        r.track:SetPoint("TOPLEFT", bar.x - 8, -2); r.track:SetWidth(bar.w)
        r.bar:SetPoint("TOPLEFT", bar.x - 8, -2)
        local color = R.COLORS[cells.state]
        if cells.fill > 0 then -- full rest is a solid bar that reads "Full" (user, 2026-12-20: "showed in a different way that i notice")
            r.bar:SetWidth(math.max(2, cells.fill * bar.w))
            r.bar:SetColorTexture(color[1], color[2], color[3], cells.state == "wasted" and 0.9 or 0.45); r.bar:Show()
        else
            r.bar:Hide()
        end
        r.zzz:SetPoint("TOPLEFT", bar.x - 8 + bar.w - ZZZ_W, -4); r.zzz:SetWidth(ZZZ_W)
        r.zzz:SetShown(zzzOn and cells.resting and not row.maxed or false)
        local band = row.me and ME_BAND or ALERT_BAND[cells.state]
        if band then r.band:SetColorTexture(unpack(band)) else r.band:SetColorTexture(1, 1, 1, k % 2 == 0 and 0.03 or 0) end
        if cells.alert and not row.maxed then r.accent:SetColorTexture(color[1], color[2], color[3], 1); r.accent:Show() else r.accent:Hide() end
        PlaceSlots(r.cd, math.min(#row.cds, caps.cd), x("cd"), extra.cd)
        PlaceSlots(r.buff, math.min(#row.buffs, caps.buff), x("buff"), extra.buff)
        r.auc:SetShown(byKey.auc ~= nil)
        if byKey.auc then r.auc:SetPoint("TOPLEFT", x("auc"), -2); r.auc:SetSize(byKey.auc.w, SLOT_H) end
        r.auc.key = row.auc and row.auc.key or nil
        r.auc.tip = row.auc and DufforthTweaksHelperAuctions.RowTip(row.auc, now) or nil
        r.tip = R.RowTip(row)
        r.del:SetPoint("TOPLEFT", x("del"), -2); r.del:SetShown(not row.me)
        r.del.key, r.del.name = row.key, row.name
        r.del.fs:SetText(T.confirm == row.key and R.Paint("full", "x?") or "x")
        -- what does not fit in the cell is in the hover of its last slot
        if #row.cds > caps.cd then
            local more = {}
            for i = caps.cd + 1, #row.cds do
                local o = row.cds[i]
                more[#more + 1] = R.TipRow(o.label or o.what, o.left <= 0 and R.Paint("good", L["Ready"]) or R.Duration(o.left))
            end
            r.cd[caps.cd].tip = (r.cd[caps.cd].tip or "") .. "\n" .. table.concat(more, "\n")
        end
        if #row.buffs > caps.buff then
            local more = {}
            for i = caps.buff + 1, #row.buffs do more[#more + 1] = R.TipRow(row.buffs[i].name, R.Duration(row.buffs[i].left)) end
            r.buff[caps.buff].tip = (r.buff[caps.buff].tip or "") .. "\n" .. table.concat(more, "\n")
        end
    end

    function redraw()
        local now = time and time() or 0
        local me = R.Key()
        local list = T.Rows(me, now)
        local sortKey, reverse = T.Sort()
        T.Order(list, sortKey, reverse)
        local height = (page.GetHeight and tonumber((page:GetHeight()))) or 420
        local shown = math.max(1, math.min(R.MAX_ROWS, math.floor((height + TOP - 4) / ROW_H)))
        shown = math.min(shown, #list)
        -- as many icons per cell as fit; the rest is in the hover of the last one
        local caps, widths, slotInfo, cols, dropped, fits
        for _, try in ipairs(TRIES) do
            caps = { cd = T.MAX_CD, buff = try[1], text = try[2] }
            widths, slotInfo = Measure(list, shown, now, sortKey, reverse, caps)
            for dropN = 0, #DROP_ORDER do
                cols, dropped, fits = Active(widths, dropN)
                if fits then break end
            end
            if fits then break end
        end
        zzzOn = not dropped.zzz
        if not zzzOn then widths.rested = widths.rested - ZZZ_W end
        local tableW = R.Fit(cols, widths, math.min(inner, MAX_TABLE))
        -- a very narrow window: the name is cut further, never a cooldown or the mailbox
        local over = -inner + 5 * (#cols - 1)
        for _, c in ipairs(cols) do over = over + math.max(c.min, c.key == "cd" and widths.cd or c.w) end
        for _, c in ipairs(cols) do if c.key == "name" and over > 0 then c.w, c.min = math.max(40, c.w - over), 40 end end
        local x = 12
        for _, c in ipairs(cols) do
            c.w = math.max(c.min, T.ColWidth(c.key) or c.w)
            if c.key == "cd" then c.w = math.max(c.w, widths.cd) end -- a dragged width never hides a cooldown
            c.x = x
            x = x + c.w + 5
        end
        tableW = math.max(tableW, x - 5 - 12)
        local byKey = {}
        for _, c in ipairs(cols) do byKey[c.key] = c end
        for _, c in ipairs(allCols) do
            local h = heads[c.key]
            if byKey[c.key] then
                h.btn:SetPoint("TOPLEFT", c.x, TOP + 16); h.btn:SetSize(c.w, 14); h.fs:SetWidth(c.w); h.btn:Show()
                h.grip:SetPoint("TOPLEFT", c.x + c.w - 2, TOP + 16); h.grip.w = c.w; h.grip:Show()
            else
                h.btn:Hide(); h.grip:Hide()
            end
        end
        -- a column dragged narrower holds fewer icons; the rest is in the hover
        local function Room(key, slot, cap)
            local c = byKey[key]
            return math.max(1, math.min(cap, math.floor((c.w + SLOT_GAP) / (slot + SLOT_GAP))))
        end
        local fitCaps = { cd = caps.cd, buff = Room("buff", slotInfo.buff, caps.buff) }
        slotInfo.buff = math.min(slotInfo.buff, byKey.buff.w)
        for k = 1, R.MAX_ROWS do
            local r, row = rows[k], list[k]
            if k <= shown then
                r:SetPoint("TOPLEFT", 8, TOP - (k - 1) * ROW_H); r:SetSize(tableW + 8, ROW_H - 2)
                PlaceRow(r, row, k, now, cols, byKey, slotInfo, fitCaps)
                r:Show()
            else
                r:Hide()
            end
        end
        local salt
        for k = 1, shown do for _, s in ipairs(rows[k].cd) do if s:IsShown() and s.action and s.action.kind == "use" then salt = s end end end
        if C and C.ShowUse then C.ShowUse(salt) end
        if #list == 0 then
            empty:SetPoint("TOPLEFT", 12, TOP - 4)
            empty:SetText(L["No character saved yet. Each one shows here after it logs in once with this version."])
        elseif #list == 1 and list[1].me then
            empty:SetPoint("TOPLEFT", 12, TOP - ROW_H - 6)
            empty:SetText(L["Your alts show here after each one logs in once with this version."])
        else
            empty:SetText("")
        end
        Summary(list, shown, T.Counts(list))
    end
    page:SetScript("OnHide", function() T.confirm = nil end)
    local since = 0
    page:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then since = 0; redraw() end
    end)
    return redraw
end
