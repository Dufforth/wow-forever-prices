-- Rested XP in full (user, 2026-11-27): the game's XP bar stops showing rested at the end of the level, so this says
-- how far the whole amount reaches (levels + percent), how many kills it covers, and when it is full, for this
-- character and your alts. Rules are Classic's (user's pick): rested doubles kill XP, fills 5% of a level per 8 hours
-- in an inn or city (a quarter of that outside), caps at 1.5 levels. Shown in the guide's progress bar (GuideUI).
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local R = {}
DufforthTweaksHelperRested = R

-- XP to go from level i to i + 1 (Classic; the same table as catalog/route_score.py).
R.XP_TABLE = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
    17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54100,
    57700, 61000, 64900, 68200, 71900, 75300, 79100, 82800, 86800, 90600, 94500, 98600, 102700, 106800, 111000,
    115200, 119500, 123800, 128200, 132600, 137000, 141600, 146200, 150800, 155500, 160300, 165200 }
R.MAX_LEVEL = 60
R.CAP = 1.5                 -- levels of the current level's XP
R.PER_8_HOURS = 0.05        -- share of a level gained per 8 hours while resting
R.OUTSIDE = 0.25            -- outside an inn or city

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- How far `rested` XP reaches from `cur` of `max` at `level`: {level, pct (0-1 into that level), share, capped}.
function R.Reach(level, cur, max, rested)
    local out = { share = max > 0 and rested / max or 0, capped = false }
    local left, lv, have, need = rested, level, cur, max
    while lv < R.MAX_LEVEL and left >= need - have do
        left = left - (need - have)
        lv, have = lv + 1, 0
        need = R.XP_TABLE[lv] or need
    end
    if lv >= R.MAX_LEVEL then
        out.level, out.pct, out.capped = R.MAX_LEVEL, 0, true
    else
        out.level, out.pct = lv, (have + left) / need
    end
    return out
end

-- A kill of your level (Classic, solo, before Forever's cut for lower monsters).
function R.KillXP(level) return level * 5 + 45 end

-- Rested doubles kill XP: each kill uses up as much rested as it gives.
function R.Kills(rested, killXP)
    if not rested or rested <= 0 or killXP <= 0 then return 0 end
    return math.ceil(rested / killXP)
end

function R.Cap(max) return math.floor(max * R.CAP) end

function R.PerHour(max, resting)
    return max * R.PER_8_HOURS / 8 * (resting and 1 or R.OUTSIDE)
end

function R.SecondsToCap(rested, max, resting)
    local room = R.Cap(max) - rested
    if room <= 0 or max <= 0 then return 0 end
    return math.floor(room / R.PerHour(max, resting) * 3600 + 0.5)
end

-- An alt's rested now, from what was saved when it logged out.
function R.Estimate(snap, now)
    local hours = math.max(0, (now - (snap.at or now)) / 3600)
    return math.min(R.Cap(snap.max or 0), (snap.rested or 0) + R.PerHour(snap.max or 0, snap.resting) * hours)
end

function R.Duration(s)
    s = math.floor(s)
    local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm", m)
end

-- A running countdown: "1d 17:51:09", "1:05:09".
function R.Clock(s)
    s = math.max(0, math.floor(s))
    local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
    local clock = string.format("%d:%02d:%02d", h, m, s % 60)
    if d > 0 then return string.format("%dd %02d:%02d:%02d", d, h, m, s % 60) end
    return clock
end

-- This character now, or nil at level 60 or when the game hides the numbers.
function R.Current()
    local level = UnitLevel and Plain(UnitLevel("player"))
    local cur = UnitXP and Plain(UnitXP("player"))
    local max = UnitXPMax and Plain(UnitXPMax("player"))
    if not level or not cur or not max or max <= 0 or level >= R.MAX_LEVEL then return nil end
    local rested = (GetXPExhaustion and Plain(GetXPExhaustion())) or 0
    local resting = IsResting and Plain(IsResting()) and true or false
    return { level = level, cur = cur, max = max, rested = rested, resting = resting }
end

-- Forever's UnitName gives first and last name and GetRealmName is "", so "Name-Realm" made two characters with the
-- same first name share one entry. The key is the character's unique id; the old first-name key is dropped on save.
local function FullName()
    local first, last
    if UnitName then first, last = UnitName("player") end
    first = first or "?"
    if type(last) == "string" and last ~= "" then return first .. " " .. last, first end
    return first, first
end

function R.Key()
    local name, first = FullName()
    local realm = GetRealmName and GetRealmName() or ""
    local guid = UnitGUID and UnitGUID("player")
    if type(guid) == "string" and guid ~= "" then return guid, name, first .. "-" .. realm end
    return name .. "-" .. realm, name, first .. "-" .. realm
end
local Key = R.Key

local function Store()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.rested = DufforthTweaksHelperDB.rested or {}
    local s = DufforthTweaksHelperDB.rested
    s.chars = s.chars or {}
    return s
end

function R.Save()
    local c = R.Current()
    local key, name, legacy = Key()
    local chars = Store().chars
    if legacy ~= key then chars[legacy] = nil end
    if not c then
        if UnitLevel and Plain(UnitLevel("player")) == R.MAX_LEVEL then chars[key] = nil end
        return
    end
    local class -- "x and f()" would keep only f's first value
    if UnitClass then class = select(2, UnitClass("player")) end
    chars[key] = { name = name, level = c.level, cur = c.cur, max = c.max, rested = c.rested, resting = c.resting,
        at = time and time() or 0, class = class }
end

-- Alts with rested to gain: full ones first, then the soonest to fill. {name, level, pct, left (seconds)}.
function R.Alts(store, me, now)
    local list = {}
    for key, snap in pairs(store.chars or {}) do
        if key ~= me and (snap.level or 0) < R.MAX_LEVEL and (snap.max or 0) > 0 then
            local rested = R.Estimate(snap, now)
            list[#list + 1] = { key = key, name = snap.name or key, level = snap.level, pct = rested / snap.max,
                left = R.SecondsToCap(rested, snap.max, snap.resting), rested = rested, max = snap.max,
                cur = snap.cur, resting = snap.resting and true or false, at = snap.at, class = snap["class"] }
        end
    end
    table.sort(list, function(a, b)
        if a.left ~= b.left then return a.left < b.left end
        return a.name < b.name
    end)
    return list
end

-- Rows for the main window's Rested XP view: you first (when below 60), then the alts like R.Alts.
function R.Rows(store, me, now)
    local rows = {}
    local c = R.Current()
    if c then
        rows[1] = { key = me, name = FullName(), level = c.level, pct = c.rested / c.max, rested = c.rested, max = c.max,
            cur = c.cur, left = R.SecondsToCap(c.rested, c.max, c.resting), me = true, resting = c.resting,
            class = UnitClass and select(2, UnitClass("player")) or nil }
    end
    for _, a in ipairs(R.Alts(store, me, now)) do rows[#rows + 1] = a end
    return rows
end

function R.RowText(row)
    if row.left <= 0 then
        return string.format(L["%s (%d): %d%% rested, full"], row.name, row.level, math.floor(row.pct * 100))
    end
    return string.format(L["%s (%d): %d%% rested, full in %s"], row.name, row.level, math.floor(row.pct * 100),
        R.Duration(row.left))
end

function R.Store() return Store() end

-- One short piece for the progress bar: "Rested to 23 + 83%", or "" with nothing to say.
function R.ShortText()
    local c = R.Current()
    if not c or c.rested <= 0 then return "" end
    local r = R.Reach(c.level, c.cur, c.max, c.rested)
    if r.capped then return L["Rested to level 60"] end
    return string.format(L["Rested to %d + %d%%"], r.level, math.floor(r.pct * 100))
end

function R.HoverText()
    local lines = {}
    local c = R.Current()
    if c then
        if c.rested > 0 then
            local r = R.Reach(c.level, c.cur, c.max, c.rested)
            lines[#lines + 1] = string.format(L["Rested XP: %d (%d%% of this level)"], math.floor(c.rested),
                math.floor(r.share * 100 + 0.5))
            if r.capped then
                lines[#lines + 1] = L["Reaches level 60"]
            else
                lines[#lines + 1] = string.format(L["Reaches level %d + %d%%"], r.level, math.floor(r.pct * 100))
            end
            lines[#lines + 1] = string.format(L["About %d kills of your level (rested doubles kill XP)"],
                R.Kills(c.rested, R.KillXP(c.level)))
        else
            lines[#lines + 1] = L["No rested XP"]
        end
        local left = R.SecondsToCap(c.rested, c.max, c.resting)
        if left <= 0 then
            lines[#lines + 1] = L["Rested XP is full: rest no longer adds more"]
        elseif c.resting then
            lines[#lines + 1] = string.format(L["Full in %s while you rest here"], R.Duration(left))
        else
            lines[#lines + 1] = string.format(L["Full in %s out here (4x slower than in an inn or city)"], R.Duration(left))
        end
    end
    local store = Store()
    local alts = R.Alts(store, Key(), time and time() or 0)
    if #alts > 0 then
        lines[#lines + 1] = L["Alts"]
        for k = 1, math.min(8, #alts) do
            local a = alts[k]
            if a.left <= 0 then
                lines[#lines + 1] = string.format(L["%s (%d): full"], a.name, a.level)
            else
                lines[#lines + 1] = string.format(L["%s (%d): %d%% rested, full in %s"], a.name, a.level,
                    math.floor(a.pct * 100), R.Duration(a.left))
            end
        end
    end
    if #lines == 0 then return "" end
    lines[#lines + 1] = L["Estimates with Classic rules: 5% of a level per 8 hours rested, 1.5 levels at most."]
    return table.concat(lines, "\n")
end

-- ---- Alts tab (user: "i want to see all my alts reste experience amount in a tab") ----
-- One row per character: name, level, rested XP now, the level it reaches, resting or not, time to full.
-- Alts full now (rest wasted) or full within a day are marked (user: "mark the ones that are about to reach
-- the rested limit so i can notice and login and consume it").
R.SOON_SECONDS = 24 * 3600

function R.Alert(left)
    if left <= 0 then return "full" end
    if left <= R.SOON_SECONDS then return "soon" end
    return nil
end

function R.Thousands(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- R.Rows plus how far each one's rested reaches (nil when the XP into the level wasn't saved yet).
function R.TableRows(store, me, now)
    local rows = R.Rows(store, me, now)
    table.sort(rows, function(a, b) -- what fills first on top
        if a.left ~= b.left then return a.left < b.left end
        return a.name < b.name
    end)
    for _, row in ipairs(rows) do
        if row.cur and row.max and row.max > 0 then
            row.reach = R.Reach(row.level, row.cur, row.max, row.rested or 0)
        end
    end
    return rows
end

function R.MarkedCount(store, me, now)
    local n = 0
    for _, a in ipairs(R.Alts(store, me, now)) do if R.Alert(a.left) then n = n + 1 end end
    return n
end

local function ReachText(reach)
    if not reach then return "?" end
    if reach.capped then return "60" end
    return string.format("%d (%d%%)", reach.level, math.floor(reach.pct * 100))
end

-- Class icons (user, 2026-12-02: "on the left side of the name put the class icon to be easy to identify").
R.CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
R.CLASS_COORDS = { WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 }, ROGUE = { 0.5, 0.75, 0, 0.25 },
    DRUID = { 0.75, 1, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.5, 0.25, 0.5 },
    PRIEST = { 0.5, 0.75, 0.25, 0.5 }, WARLOCK = { 0.75, 1, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
    DEATHKNIGHT = { 0.25, 0.5, 0.5, 0.75 } }

-- Puts the class's icon on `tex`; hides it when the class is not known yet (an alt saved by an older version).
function R.SetClassIcon(tex, class)
    local c = class and R.CLASS_COORDS[class]
    local S = DufforthTweaksHelperSettings
    if not c or (S and not S.On("icons")) then tex:Hide(); return end -- Settings: icons can be off
    tex:SetTexture(R.CLASS_ICONS); tex:SetTexCoord(c[1], c[2], c[3], c[4]); tex:Show()
end

-- How much a row asks for attention: full (wasted), soon (a day), good (a third of the cap or more), low.
R.GOOD_FILL = 1 / 3
R.COLORS = { full = { 1, 0.38, 0.38 }, soon = { 1, 0.82, 0 }, good = { 0.25, 0.82, 0.32 }, low = { 0.6, 0.6, 0.6 } }

function R.Fill(row)
    local cap = R.Cap(row.max or 0)
    if cap <= 0 then return 0 end
    return math.max(0, math.min(1, (row.rested or 0) / cap))
end

function R.State(row)
    return R.Alert(row.left) or (R.Fill(row) >= R.GOOD_FILL and "good" or "low")
end

-- "10", "2.2k", "162k": the exact amount is in the row's hover.
function R.Short(n)
    n = math.floor((n or 0) + 0.5)
    if n < 1000 then return tostring(n) end
    if n < 100000 then return string.format("%.1fk", n / 1000) end
    return string.format("%dk", math.floor(n / 1000 + 0.5))
end

function R.Paint(state, text)
    local c = R.COLORS[state]
    return string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), text)
end

-- How much of a level the rested XP is worth: "0.84 lvl" (over 1 it spills into the next level). 1.5 is the most.
function R.Worth(row)
    local v = string.format("%.2f", row.pct or 0):gsub("0+$", ""):gsub("%.$", "")
    return string.format(L["%s lvl"], v)
end

function R.Cells(row)
    local state = R.State(row)
    return {
        class = "", name = row.name, level = tostring(row.level),
        rested = R.Short(row.rested),
        worth = R.Worth(row),
        where = row.resting and R.Paint("good", L["Inn"]) or R.Paint("low", L["Out"]),
        full = R.Paint(state, row.left <= 0 and L["Full"] or R.Duration(row.left)),
        fill = R.Fill(row), state = state, alert = R.Alert(row.left),
    }
end

function R.RowTip(row)
    local lines = { string.format(L["%s, level %d"], row.name, row.level) }
    if row.me then lines[#lines + 1] = L["The character you are playing."] end
    lines[#lines + 1] = string.format(L["Rested XP: %s (%d%% of a level)"], R.Thousands(row.rested or 0),
        math.floor((row.pct or 0) * 100 + 0.5))
    if not row.reach then
        lines[#lines + 1] = L["Reach unknown: log in once with this version to save where you are in the level."]
    elseif row.reach.capped then
        lines[#lines + 1] = L["Rest lasts until level 60"]
    else
        lines[#lines + 1] = string.format(L["Rest lasts until level %d, %d%% into it"], row.reach.level,
            math.floor(row.reach.pct * 100))
    end
    lines[#lines + 1] = row.resting and L["Resting in an inn or city."]
        or L["Outside an inn or city: rest fills 4x slower."]
    local alert = R.Alert(row.left)
    if alert == "full" then
        lines[#lines + 1] = L["|cffff6060Full: rest is being wasted. Log in and use it.|r"]
    elseif alert == "soon" then
        lines[#lines + 1] = string.format(L["|cffffd100Full in %s: log in soon and use it.|r"], R.Duration(row.left))
    else
        lines[#lines + 1] = string.format(L["Full in %s"], R.Duration(row.left))
    end
    if not row.me and row.at and time then
        lines[#lines + 1] = string.format(L["Saved %s ago, when it logged out."], R.Duration(math.max(0, time() - row.at)))
    end
    lines[#lines + 1] = L["Estimates with Classic rules: 5% of a level per 8 hours rested, 1.5 levels at most."]
    return table.concat(lines, "\n")
end

-- Builds the tab on `page`; returns the function that redraws it (the window calls it on every refresh).
R.MAX_ROWS = 20
local ROW_H, TOP = 20, -56
local ALERT_BAND = { full = { 0.55, 0.12, 0.12, 0.35 }, soon = { 0.45, 0.36, 0.05, 0.30 } }
local ME_BAND = { 0.30, 0.55, 0.90, 0.14 }
-- Columns are as wide as their text, measured by the game, so no font or UI scale cuts them (user, 2026-11-29: "i
-- canot read the content why i cannot rezie columns"). If the window is too narrow only the name is cut (full in the
-- hover); extra width goes to the rested bar, up to BAR_MAX, so the columns stay together.
local GAP, PAD, NAME_MIN, BAR_MAX = 5, 3, 80, 220

local function Columns()
    return { { key = "class", min = 18, j = "LEFT", title = "" },
        { key = "name", min = NAME_MIN, j = "LEFT", title = L["Character"], tip = L["Character name."] },
        { key = "level", min = 20, j = "CENTER", title = L["Lvl"], tip = L["Level now."] },
        { key = "rested", min = 44, j = "CENTER", title = L["Rested"],
            tip = L["Rested XP saved up. The bar is full when no more fits."] },
        { key = "worth", min = 50, j = "CENTER", title = L["Worth"],
            tip = L["Rested XP is worth this much of a level of extra XP: kills give double XP until it is used up. Over 1 it spills into the next level; 1.5 is the most."] },
        { key = "where", min = 36, j = "CENTER", title = L["Where"],
            tip = L["Inn: logged out in an inn or city, so rest fills faster. Out: 4x slower."] },
        { key = "full", min = 46, j = "RIGHT", title = L["Full in"], tip = L["Time until no more rest fits."] } }
end

local function TextWidth(fs)
    fs:SetWidth(0)
    local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
    return math.ceil(measure and tonumber((measure(fs))) or 0)
end

-- `widths`: the widest text of each column. Sets each column's x and w; returns the table's width.
function R.Fit(cols, widths, inner)
    local used = GAP * (#cols - 1)
    local name
    for _, c in ipairs(cols) do
        c.w = math.max(c.min, (widths[c.key] or 0) + PAD)
        used = used + c.w
        if c.key == "name" or c.key == "char" then name = c end
    end
    if used > inner then
        local cut = math.min(used - inner, name.w - NAME_MIN)
        name.w, used = name.w - cut, used - cut
    end
    local x = 12
    for _, c in ipairs(cols) do
        if c.key == "rested" then
            local grow = math.max(0, math.min(BAR_MAX - c.w, inner - used))
            c.w, used = c.w + grow, used + grow
        end
        c.x = x
        x = x + c.w + GAP
    end
    return x - GAP - 12
end

local function Line(parent, font, x, y, w, justify)
    local t = parent:CreateFontString(nil, "OVERLAY", font)
    t:SetPoint("TOPLEFT", x, y); t:SetWidth(w); t:SetJustifyH(justify or "LEFT")
    if t.SetWordWrap then t:SetWordWrap(false) end
    return t
end

local function Tip(owner, text)
    if not text or not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

R.Line, R.Tip, R.TextWidth = Line, Tip, TextWidth -- shared with the cooldown section (Cooldowns.lua)

function R.BuildPanel(page, width)
    local inner = width - 24
    local cols = Columns()

    -- One line saying what to do and one saying what the colours mean; each cut, with the full text on hover.
    local function HoverLine(y)
        local box = CreateFrame("Frame", nil, page)
        box:SetPoint("TOPLEFT", 8, y); box:SetSize(inner + 4, 14); box:EnableMouse(true)
        box:SetScript("OnEnter", function(self) Tip(self, rawget(self, "tip")) end)
        box:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        return box, Line(box, "GameFontHighlightSmall", 4, -1, inner)
    end
    local summaryBox, summary = HoverLine(-4)
    local legendBox, legend = HoverLine(-20)
    legend:SetText(table.concat({ R.Paint("full", L["Red: full"]), R.Paint("soon", L["Gold: 1 day"]),
        R.Paint("good", L["Green: use it"]), R.Paint("low", L["Grey: little"]) }, "   "))
    legendBox.tip = L["The bar is full when rest is full: rest is then wasted until you log in and use it. Blue row: this character. Hover a row for details."]
        .. "\n" .. L["An alt shows here after it logs in once with this version. Estimates with Classic rules: 5% of a level per 8 hours rested, 1.5 levels at most."]

    local heads = {}
    for _, c in ipairs(cols) do
        local h = { text = Line(page, "GameFontDisableSmall", 12, TOP + 16, c.min, c.j) }
        h.text:SetText(c.title)
        h.box = CreateFrame("Frame", nil, page); h.box:SetSize(c.min, 14); h.box:EnableMouse(true)
        h.box:SetScript("OnEnter", function(self) Tip(self, c.tip) end)
        h.box:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        heads[c.key] = h
    end

    local rows = {}
    for k = 1, R.MAX_ROWS do
        local r = CreateFrame("Button", nil, page)
        r:SetPoint("TOPLEFT", 8, TOP - (k - 1) * ROW_H); r:SetSize(inner + 4, ROW_H - 2)
        r.band = r:CreateTexture(nil, "BACKGROUND"); r.band:SetAllPoints()
        r.accent = r:CreateTexture(nil, "BORDER"); r.accent:SetPoint("TOPLEFT"); r.accent:SetPoint("BOTTOMLEFT"); r.accent:SetWidth(3)
        r.track = r:CreateTexture(nil, "BORDER"); r.track:SetHeight(ROW_H - 6); r.track:SetColorTexture(1, 1, 1, 0.08)
        r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetHeight(ROW_H - 6)
        r.classIcon = r:CreateTexture(nil, "OVERLAY"); r.classIcon:SetSize(16, 16)
        r.cells = {}
        for _, c in ipairs(cols) do r.cells[c.key] = Line(r, "GameFontHighlight", 4, -3, c.min, c.j) end
        r:SetScript("OnEnter", function(self) Tip(self, rawget(self, "tip")) end)
        r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        r:Hide()
        rows[k] = r
    end
    local cooldowns = DufforthTweaksHelperCooldowns and DufforthTweaksHelperCooldowns.BuildSection(page, inner)
    local redraw
    local A = DufforthTweaksHelperAuctions
    local auctions = A and A.BuildSection(page, inner, function() redraw() end)
    local empty = Line(page, "GameFontHighlight", 12, TOP - 4, inner)
    if empty.SetWordWrap then empty:SetWordWrap(true) end

    function redraw()
        local key = R.Key()
        local now = time and time() or 0
        local list = R.TableRows(Store(), key, now)
        local repost, repostKeys = {}, {}
        if A then repost, repostKeys = A.ToRepost(key, now) end
        if #repost > 0 and A.OnTop() then -- the ones to repost on top, otherwise in the same order
            local first, rest = {}, {}
            for _, row in ipairs(list) do
                local to = repostKeys[row.key] and first or rest
                to[#to + 1] = row
            end
            for _, row in ipairs(rest) do first[#first + 1] = row end
            list = first
        end
        local height = (page.GetHeight and tonumber((page:GetHeight()))) or 420
        -- the cooldown section keeps room for its title, column titles and at least five rows
        local reserve = cooldowns and 36 + 18 * math.min(5, #DufforthTweaksHelperCooldowns.Rows(key, now)) or 0
        local sellers = A and #A.Rows(key, now) or 0
        if auctions then reserve = reserve + A.Height(math.min(4, sellers)) + 10 end
        local room = math.floor(height + TOP - 4 - reserve) / ROW_H
        local shown = math.max(1, math.min(R.MAX_ROWS, math.floor(room)))
        local marked, nextFull = {}, nil
        local all, widths = {}, {}
        for _, c in ipairs(cols) do widths[c.key] = TextWidth(heads[c.key].text) end
        for k = 1, math.min(#list, shown) do
            all[k] = R.Cells(list[k])
            for _, c in ipairs(cols) do
                local fs = rows[k].cells[c.key]
                fs:SetText(all[k][c.key])
                widths[c.key] = math.max(widths[c.key], TextWidth(fs))
            end
        end
        local tableW = R.Fit(cols, widths, inner)
        local barCol
        for _, c in ipairs(cols) do
            local h = heads[c.key]
            h.text:SetPoint("TOPLEFT", c.x, TOP + 16); h.text:SetWidth(c.w)
            h.box:SetPoint("TOPLEFT", c.x, TOP + 16); h.box:SetSize(c.w, 14)
            if c.key == "rested" then barCol = c end
        end
        for k = 1, R.MAX_ROWS do
            local r, row = rows[k], list[k]
            for _, c in ipairs(cols) do
                r.cells[c.key]:SetPoint("TOPLEFT", c.x - 8, -3); r.cells[c.key]:SetWidth(c.w)
            end
            r:SetSize(tableW + 8, ROW_H - 2)
            r.classIcon:SetPoint("TOPLEFT", 4, -2)
            r.track:SetPoint("TOPLEFT", barCol.x - 8, -2); r.track:SetWidth(barCol.w)
            r.bar:SetPoint("TOPLEFT", barCol.x - 8, -2)
            if row and k <= shown then
                local cells = all[k]
                R.SetClassIcon(r.classIcon, row.class)
                local color = R.COLORS[cells.state]
                if cells.fill > 0 then
                    r.bar:SetWidth(math.max(2, cells.fill * barCol.w))
                    r.bar:SetColorTexture(color[1], color[2], color[3], 0.45)
                    r.bar:Show()
                else
                    r.bar:Hide()
                end
                local band = row.me and ME_BAND or ALERT_BAND[cells.alert]
                if band then
                    r.band:SetColorTexture(unpack(band))
                else
                    r.band:SetColorTexture(1, 1, 1, k % 2 == 0 and 0.03 or 0)
                end
                if cells.alert then
                    r.accent:SetColorTexture(color[1], color[2], color[3], 1); r.accent:Show()
                else
                    r.accent:Hide()
                end
                r.tip = R.RowTip(row)
                r:Show()
            else
                r:Hide()
            end
        end
        for _, row in ipairs(list) do
            if not row.me then
                if R.Alert(row.left) then marked[#marked + 1] = row.name else nextFull = nextFull or row end
            end
        end
        if #list == 0 then
            empty:SetText(L["No character below 60 saved yet. Each alt shows here after it logs in once with this version."])
        elseif #list == 1 and list[1].me then
            empty:SetPoint("TOPLEFT", 12, TOP - ROW_H - 6)
            empty:SetText(L["Your alts show here after each one logs in once with this version."])
        else
            empty:SetText("")
        end
        -- One short line of counts (the sections below list who); names in the hover.
        local ready, readyNames = 0, {}
        local C = DufforthTweaksHelperCooldowns
        if C then
            for _, cd in ipairs(C.Rows(key, now)) do
                if cd.left <= 0 then ready = ready + 1; readyNames[cd.char] = true end
            end
        end
        local parts, tips = {}, {}
        if #marked > 0 then
            parts[#parts + 1] = R.Paint("full", string.format(L["Rest full: %d"], #marked))
            tips[#tips + 1] = string.format(L["Rest full: %s"], table.concat(marked, ", "))
        end
        if #repost > 0 then
            parts[#parts + 1] = R.Paint("full", string.format(L["Check mail: %d"], #repost))
            tips[#tips + 1] = string.format(L["Check mail: %s"], table.concat(repost, ", "))
        end
        if ready > 0 then
            local names = {}
            for name in pairs(readyNames) do names[#names + 1] = name end
            table.sort(names)
            parts[#parts + 1] = R.Paint("good", string.format(L["Cooldowns ready: %d"], ready))
            tips[#tips + 1] = string.format(L["Cooldowns ready: %s"], table.concat(names, ", "))
        end
        local text
        if #parts > 0 then
            text = table.concat(parts, "   ")
        elseif #list > shown then
            text = string.format(L["%d characters; make the window taller to see all."], #list)
        elseif nextFull then
            text = string.format(L["No login needed. Next full: %s, %s"], nextFull.name, R.Duration(nextFull.left))
        else
            text = ""
        end
        summary:SetText(text)
        summaryBox.tip = #tips > 0 and table.concat(tips, "\n") or (text ~= "" and text or nil)
        local used = math.max(math.min(#list, shown), 1)
        if #list == 1 and list[1].me then used = 3 end -- the "your alts show here" note
        local y = TOP - used * ROW_H - 10
        -- cooldowns first (user, 2026-12-02), then auctions; each keeps room for the other's title and a few rows
        if cooldowns then
            local keep = auctions and A.Height(math.min(3, sellers)) + 10 or 0
            y = y - cooldowns(y, -height + keep) - 10
        end
        if auctions then auctions(y, math.floor((height + y - 34) / 18)) end
    end
    -- The open tab counts down by itself (the game only runs OnUpdate while the page is visible).
    local since = 0
    page:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then since = 0; redraw() end
    end)
    return redraw
end

function R.OnEvent(_, event)
    pcall(R.Save)
end

if CreateFrame then
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", R.OnEvent)
end
