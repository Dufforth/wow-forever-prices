-- Disenchant tab: pure layout helpers (no frames), so the tests can check positions and widths at any window size.
-- Sorting, grouping by profession with collapsible sections, flowing controls onto rows, and cutting text to a width
-- with "..." (plain ASCII: the game's fonts have no Unicode ellipsis).
local View = {}
DufforthTweaksHelperCraftingView = View

View.SORTS = { "profit", "level", "skill" }
View.GROUP_ORDER = { "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }

local FIELD = { profit = "profit", level = "level", skill = "skill" }

-- Sorts in place by profit, item level or required skill; ties fall back to profit, then spell, so the order is stable.
function View.Sort(list, key, desc)
    local field = FIELD[key] or "profit"
    table.sort(list, function(a, b)
        local x, y = a[field] or 0, b[field] or 0
        if x ~= y then
            if desc then return x > y end
            return x < y
        end
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.spell < b.spell
    end)
    return list
end

-- Sections by profession: { { profession, items, count, best, collapsed } }, in the fixed profession order. Items
-- keep the order they have in `results` (already sorted).
function View.Groups(results, collapsed)
    local by, order = {}, {}
    for _, r in ipairs(results) do
        local g = by[r.profession]
        if not g then
            g = { profession = r.profession, items = {}, count = 0, collapsed = collapsed and collapsed[r.profession] == true }
            by[r.profession] = g
            order[#order + 1] = g
        end
        g.items[#g.items + 1] = r
        g.count = g.count + 1
        if not g.best or r.profit > g.best then g.best = r.profit end
    end
    local rank = {}
    for i, p in ipairs(View.GROUP_ORDER) do rank[p] = i end
    table.sort(order, function(a, b)
        local x, y = rank[a.profession] or 99, rank[b.profession] or 99
        if x ~= y then return x < y end
        return tostring(a.profession) < tostring(b.profession)
    end)
    return order
end

-- The rows to draw: { header = group } then (unless collapsed) each recipe and its materials.
function View.Rows(results, collapsed, expandRecipe)
    local out = {}
    for _, g in ipairs(View.Groups(results, collapsed)) do
        out[#out + 1] = { header = g }
        if not g.collapsed then
            for _, row in ipairs(expandRecipe(g.items)) do out[#out + 1] = row end
        end
    end
    return out
end

-- Puts controls of the given widths on rows no wider than `avail`: returns { { x, row } ... } and the row count.
-- A control wider than the row sits alone on its own row.
function View.Flow(widths, avail, gap)
    gap = gap or 4
    local out, x, row = {}, 0, 1
    for i, w in ipairs(widths) do
        if x > 0 and x + w > avail then row, x = row + 1, 0 end
        out[i] = { x = x, row = row }
        x = x + w + gap
    end
    return out, #widths > 0 and row or 0
end

-- Cuts text so it is no wider than `avail` by measure(text), ending with "..." when something was cut. Colour
-- codes (|cAARRGGBB ... |r) are kept whole and closed again. Returns the text and whether it was cut.
function View.Truncate(text, avail, measure)
    if measure(text) <= avail then return text, false end
    local tokens, i = {}, 1
    while i <= #text do
        local color = text:match("^|c%x%x%x%x%x%x%x%x", i)
        if color then tokens[#tokens + 1] = color; i = i + #color
        elseif text:sub(i, i + 1) == "|r" then tokens[#tokens + 1] = "|r"; i = i + 2
        else tokens[#tokens + 1] = text:sub(i, i); i = i + 1 end
    end
    local function build(n)
        local s = table.concat(tokens, "", 1, n)
        return s .. "|r..."
    end
    local lo, hi = 0, #tokens
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if measure(build(mid)) <= avail then lo = mid else hi = mid - 1 end
    end
    return build(lo), true
end

-- Columns for a row of the list: the money column takes its measured width, the text gets the rest.
function View.Columns(panelWidth, left, moneyWidth)
    local text = math.max(40, panelWidth - 8 - left - moneyWidth - 8)
    return { text = text, money = moneyWidth }
end
