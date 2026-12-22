-- The Alts tab's rows (user, 2026-12-10: "we have to many names repeated ... only a list of all alts with all the
-- details of each ... sort by cd or rested exp"): ONE row per character with its rested XP, profession cooldowns, world
-- buffs and auctions, and how the rows are sorted. AltsTable.lua draws them. Pure data: no frames here.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local T = DufforthTweaksHelperAltsTable or {}
DufforthTweaksHelperAltsTable = T

T.MAX_CD, T.MAX_BUFF = 3, 3 -- icons shown per cell; the rest is in the hover
T.DEFAULT_SORT = "cd"

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    return DufforthTweaksHelperDB
end

-- ---- Sorting: click a column title; again to reverse. Remembered in DufforthTweaksHelperDB.altsSort. ----
T.SORTS = { level = true, name = true, cd = true, rested = true, auc = true }

function T.Sort()
    local s = DB().altsSort
    if type(s) ~= "table" or not T.SORTS[s.key] then return T.DEFAULT_SORT, false end
    return s.key, s.reverse and true or false
end

-- Column widths the user dragged: { key = width }. Nothing saved = as wide as the text.
function T.ColWidth(key)
    local saved = DB().altsCols
    return saved and tonumber(saved[key]) or nil
end

function T.SetColWidth(key, w)
    local db = DB()
    db.altsCols = db.altsCols or {}
    db.altsCols[key] = w and math.floor(w) or nil
end

function T.ResetColWidths() DB().altsCols = nil end

function T.SetSort(key)
    local current, reverse = T.Sort()
    DB().altsSort = { key = key, reverse = current == key and not reverse or false }
end

-- Smaller sorts first; nil (nothing to sort by) is always last, in either direction.
local function Value(row, key)
    local R = DufforthTweaksHelperRested
    if key == "name" then return (row.name or ""):lower() end
    if key == "level" then return -(row.level or 0) end -- highest first
    if key == "cd" then
        local soonest
        for _, cd in ipairs(row.cds or {}) do soonest = math.min(soonest or cd.left, cd.left) end
        return soonest
    end
    if key == "rested" then return (not row.maxed) and -R.Fill(row) or nil end
    if key == "auc" then
        local a, A = row.auc, DufforthTweaksHelperAuctions
        if not a or not a.known or not A then return nil end
        local rank = (A.Waiting(a) and 1) or (a.soon > 0 and A.AlertsOn() and 2) or (a.up > 0 and 3) or 4
        return rank * 1e9 + (a.next or 1e8)
    end
end

function T.Order(rows, key, reverse)
    local value = {}
    for _, row in ipairs(rows) do value[row] = Value(row, key) end
    table.sort(rows, function(a, b)
        local va, vb = value[a], value[b]
        if va ~= vb then
            if va == nil then return false end
            if vb == nil then return true end
            if reverse then return va > vb end
            return va < vb
        end
        if a.name ~= b.name then return a.name < b.name end
        return tostring(a.key) < tostring(b.key)
    end)
end

-- ---- One row per character ----
-- { key, name, level, class, me, maxed (level 60: nothing to rest), rested..., cds = {cooldown rows soonest first},
--   buffs = {world buffs}, auc = {auction summary} }
function T.Rows(me, now)
    local R, C, A, W = DufforthTweaksHelperRested, DufforthTweaksHelperCooldowns, DufforthTweaksHelperAuctions,
        DufforthTweaksHelperWorldBuffs
    local rows = R.TableRows(R.Store(), me, now)
    local byKey = {}
    for _, row in ipairs(rows) do byKey[row.key] = row end
    local auc, cds, saved = {}, {}, R.Store().chars
    for _, a in ipairs(A and A.Rows(me, now) or {}) do auc[a.key] = a end
    for _, cd in ipairs(C and C.Rows(me, now) or {}) do
        local list = cds[cd.guid] or {}
        cds[cd.guid] = list
        list[#list + 1] = cd
    end
    local function add(key, name, class)
        if byKey[key] then return end
        local rec = saved[key]
        local row = { key = key, name = name or (rec and rec.name) or key, level = rec and rec.level or R.MAX_LEVEL,
            class = class or (rec and rec["class"]), rested = 0, pct = 0, left = 1e9, me = key == me, maxed = true }
        rows[#rows + 1], byKey[key] = row, row
    end
    for key, rec in pairs(saved) do add(key, rec.name, rec["class"]) end
    for key, a in pairs(auc) do add(key, a.char, a.class) end
    for key, list in pairs(cds) do add(key, list[1].char, list[1].class) end
    for _, row in ipairs(rows) do
        row.cds, row.auc = cds[row.key] or {}, auc[row.key]
        row.buffs = W and W.For(row.key, now) or {}
        row.seen = saved[row.key] and saved[row.key].at
    end
    return rows
end

-- Drops everything the addon saved about one character for the Alts tab and the crafting lists. The game has no list
-- of the account's characters, so a deleted one stays until it is removed here; nothing is ever removed by itself.
-- Its leveling and fight logs are kept.
function T.Forget(key)
    local R, A, C, W = DufforthTweaksHelperRested, DufforthTweaksHelperAuctions, DufforthTweaksHelperCooldowns,
        DufforthTweaksHelperWorldBuffs
    if not key or key == R.Key() then return false end
    R.Store().chars[key] = nil
    if A then A.Store()[key] = nil end
    if C then C.Store()[key] = nil end
    if W then W.Store().chars[key] = nil end
    local craft = DufforthTweaksHelperCrafting
    if craft and craft.Options then
        local o = craft.Options()
        for _, field in ipairs({ "chars", "known", "stock" }) do
            if o[field] then o[field][key] = nil end
        end
    end
    return true
end

-- What the top line counts: names with rest full, cooldowns ready (and whose). Mail has its own column.
function T.Counts(rows)
    local R = DufforthTweaksHelperRested
    local out = { full = {}, ready = 0, readyNames = {} }
    for _, row in ipairs(rows) do
        if not row.me and not row.maxed and R.Alert(row.left) then out.full[#out.full + 1] = row.name end
        for _, cd in ipairs(row.cds) do
            if cd.left <= 0 then out.ready = out.ready + 1; out.readyNames[row.name] = true end
        end
    end
    return out
end

-- Names for the table (user, 2026-12-20: "names is to wider"): when more than half of the characters share a first
-- name, those rows show only the rest ("Dufforth Trader" -> "Trader"). Returns key -> short name; others stay whole.
function T.ShortNames(rows)
    local count, out = {}, {}
    for _, row in ipairs(rows) do
        local first = tostring(row.name or ""):match("^(%S+)%s+%S")
        if first then count[first] = (count[first] or 0) + 1 end
    end
    for _, row in ipairs(rows) do
        local first, rest = tostring(row.name or ""):match("^(%S+)%s+(.+)$")
        if first and count[first] >= 2 and count[first] * 2 > #rows then out[row.key] = rest end
    end
    return out
end
