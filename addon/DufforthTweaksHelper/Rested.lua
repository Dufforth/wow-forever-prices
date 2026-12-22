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

-- The short form for table cells (user, 2026-12-10): minutes up to 99, then only hours, then days with one decimal,
-- rounded down ("1.5d", "2d") so the cooldown column stays narrow (user, 2026-12-20: "if is more than 24 hours use
-- 1.5d and swap to hours when reach 24hours left").
function R.Brief(s)
    s = math.max(0, math.floor(s))
    local m, h = math.floor(s / 60), math.floor(s / 3600)
    if m < 100 then return string.format("%dm", m) end
    if h < 24 then return string.format("%dh", h) end
    local tenths = math.floor(s / 8640)
    if tenths % 10 == 0 then return string.format("%dd", tenths / 10) end
    return string.format("%d.%dd", math.floor(tenths / 10), tenths % 10)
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
    local class -- "x and f()" would keep only f's first value
    if UnitClass then class = select(2, UnitClass("player")) end
    if not c then
        -- level 60: no rested XP to track, but the Alts table still lists the character (cooldowns, buffs, auctions)
        if UnitLevel and Plain(UnitLevel("player")) == R.MAX_LEVEL then
            chars[key] = { name = name, level = R.MAX_LEVEL, max = 0, at = time and time() or 0, class = class }
        end
        return
    end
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
    -- World buffs (WorldBuffs.lua): a count on each row; a character with no rested row (level 60) gets one while it has buffs.
    local W = DufforthTweaksHelperWorldBuffs
    if W then
        local seen = {}
        for _, row in ipairs(rows) do
            seen[row.key or ""] = true
            row.buffs = row.key and W.For(row.key, now) or nil
        end
        local extra = {}
        for key, rec in pairs(W.All(now)) do
            if not seen[key] then
                extra[#extra + 1] = { key = key, name = rec.name or key, level = rec.level or R.MAX_LEVEL, class = rec["class"],
                    rested = 0, pct = 0, left = 1e9, me = key == me, maxed = true, buffs = rec.buffs }
            end
        end
        table.sort(extra, function(a, b) return a.name < b.name end)
        for _, row in ipairs(extra) do rows[#rows + 1] = row end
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

-- How much a row asks for attention (user, 2026-12-20: "have to be red when is 1 day left and at max showed in a
-- different way that i notice"): wasted (purple, full: rest is lost), urgent (red, full within a day), level (gold, a
-- level or more saved), good (green, half a level or more), low (grey). full/soon/good/low stay for other tabs' text.
R.GOOD_PCT = 0.5
R.COLORS = { full = { 1, 0.38, 0.38 }, soon = { 1, 0.82, 0 }, good = { 0.25, 0.82, 0.32 }, low = { 0.6, 0.6, 0.6 },
    wasted = { 0.64, 0.21, 0.93 }, urgent = { 1, 0.38, 0.38 }, level = { 1, 0.82, 0 } }

function R.Fill(row)
    local cap = R.Cap(row.max or 0)
    if cap <= 0 then return 0 end
    return math.max(0, math.min(1, (row.rested or 0) / cap))
end

function R.State(row)
    local alert = R.Alert(row.left)
    if alert == "full" then return "wasted" end
    if alert == "soon" then return "urgent" end
    local pct = row.pct or 0
    return (pct >= 1 and "level") or (pct >= R.GOOD_PCT and "good") or "low"
end

-- "87%": the rested XP as a part of the current level; 150% is the most (user, 2026-12-20: "i do prefer see
-- percentage not numbers like 100% of a level").
function R.Percent(row)
    return string.format("%d%%", math.floor((row.pct or 0) * 100 + 0.5))
end

-- "10", "2.2k", "162k".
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
    if row.maxed then -- level 60: nothing to rest
        return { class = "", name = row.name, level = tostring(row.level), rested = R.Paint("low", L["max"]), worth = "", where = "",
            full = "", fill = 0, state = "low" }
    end
    return {
        class = "", name = row.name, level = tostring(row.level),
        rested = state == "wasted" and L["Full"] or R.Percent(row),
        worth = R.Worth(row),
        where = row.resting and R.Paint("good", L["Inn"]) or R.Paint("low", L["Out"]),
        full = R.Paint(state, row.left <= 0 and L["Full"] or R.Brief(row.left)),
        fill = state == "wasted" and 1 or R.Fill(row), state = state, alert = R.Alert(row.left), resting = row.resting,
    }
end

-- A character's name in its class colour.
function R.ClassName(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and c.colorStr and ("|c" .. c.colorStr .. name .. "|r") or name
end

-- The row's hover: a title and a few labelled lines (user, 2026-12-20: "tooltips doesnt have any format color ... some
-- of them are showing to much information"). Buffs have their own hover; the rules note is gone.
function R.RowTip(row)
    local lines = { R.TipRow(R.ClassName(row.name, row["class"]), string.format(L["Level %d"], row.level or 0)) }
    if row.maxed then
        lines[#lines + 1] = R.TipRow(L["Rested"], R.Paint("low", L["none at max level"]))
        return table.concat(lines, "\n")
    end
    local state = R.State(row)
    lines[#lines + 1] = R.TipRow(L["Rested"], R.Paint(state, R.Percent(row)) .. " " .. L["of a level"])
    if state == "wasted" then
        lines[#lines + 1] = R.TipRow(L["Full in"], R.Paint("wasted", L["full now, rest is wasted"]))
    elseif state == "urgent" then
        lines[#lines + 1] = R.TipRow(L["Full in"], R.Paint("urgent", string.format(L["%s - log in soon"], R.Duration(row.left))))
    else
        lines[#lines + 1] = R.TipRow(L["Full in"], R.Duration(row.left))
    end
    local reach = not row.reach and R.Paint("low", L["log in once to know"])
        or row.reach.capped and string.format(L["level %d"], R.MAX_LEVEL)
        or string.format(L["level %d (%d%%)"], row.reach.level, math.floor(row.reach.pct * 100))
    lines[#lines + 1] = R.TipRow(L["Lasts until"], reach)
    lines[#lines + 1] = R.TipRow(L["Where"], row.resting and R.Paint("good", L["Inn (fills fast)"])
        or R.Paint("low", L["Outside (4x slower)"]))
    if row.me then
        lines[#lines + 1] = R.TipRow(L["Last seen"], L["playing now"])
    elseif row.at and time then
        lines[#lines + 1] = R.TipRow(L["Last seen"], string.format(L["%s ago"], R.Duration(math.max(0, time() - row.at))))
    end
    return table.concat(lines, "\n")
end

-- Builds the tab on `page`; returns the function that redraws it (the window calls it on every refresh).
R.MAX_ROWS = 20
-- Columns are as wide as their text, measured by the game, so no font or UI scale cuts them (user, 2026-11-29: "i
-- canot read the content why i cannot rezie columns"). If the window is too narrow only the name is cut (full in the
-- hover); extra width goes to the rested bar, up to BAR_MAX, so the columns stay together.
local GAP, PAD, NAME_MIN, BAR_MAX = 5, 3, 80, 220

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

-- One formatted hover for the Alts tab (user, 2026-12-20: "tooltips doesnt have any format color"). The text stays a
-- plain string: line 1 is the gold title, a line "label<TAB>value" is a grey label with a white value on the right,
-- any other line is white text. Colour codes inside a value or a title win over these colours.
local SEP = "\t"
function R.TipRow(label, value) return label .. SEP .. (value or "") end
function R.TipNote(text) return R.Paint("low", text) end

local function Tip(owner, text)
    if not text or text == "" or not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local n = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
        n = n + 1
        local left, right = line:match("^(.-)" .. SEP .. "(.*)$")
        if n == 1 then
            if left then GameTooltip:AddDoubleLine(left, right, 1, 0.82, 0, 0.6, 0.6, 0.6)
            else GameTooltip:AddLine(line, 1, 0.82, 0, true) end
        elseif left then
            GameTooltip:AddDoubleLine(left, right, 0.6, 0.6, 0.6, 1, 1, 1)
        else
            GameTooltip:AddLine(line, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end

R.Line, R.Tip, R.TextWidth = Line, Tip, TextWidth -- shared with the Alts table

-- The tab itself is AltsData.lua (one row per character) and AltsTable.lua (the drawing).
function R.BuildPanel(page, width)
    return DufforthTweaksHelperAltsTable.Build(page, width)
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
