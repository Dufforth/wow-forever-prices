-- Money tab (user, 2026-11-25: "is there any way to make easy money" / "Yes, add a Money tab"). Shows the best money
-- ideas for your realm and faction at the latest auction prices (MoneyData.lua, built by tools/build_addon_money.py
-- with tools/money_finder.py): vendor flips, underpriced listings, crafts that pay, and farming spots. At the auction
-- house, Search opens the item there; you buy with the game's own buttons. The addon never buys or sells.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
DufforthTweaksHelperMoney = DufforthTweaksHelperMoney or {}
local M = DufforthTweaksHelperMoney

M.VIEWS = {
    { key = "cheap", label = L["Underpriced"], tip = L["Listings well under their usual price, on items that sell every day: buy and post again."] },
    { key = "crafts", label = L["Crafts"], tip = L["Trainer and vendor recipes that sell for more than their materials cost."] },
    { key = "flips", label = L["Vendor flips"], tip = L["Listings cheaper than what a vendor pays: buy and sell to any vendor."] },
    { key = "farm", label = L["Farming"], tip = L["Open-world monsters whose drops are worth the most, at today's prices (30 s a kill)."] },
}
M.ROWS = 12

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.money = DufforthTweaksHelperDB.money or {}
    return DufforthTweaksHelperDB.money
end

function M.Gold(copper)
    copper = math.floor(copper or 0)
    if copper >= 10000 then return string.format("%.1fg", copper / 10000) end
    if copper >= 100 then return string.format("%ds", math.floor(copper / 100)) end
    return string.format("%dc", copper)
end

function M.Market()
    local name = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName()
    local data = DufforthTweaksHelperMoneyData
    return name, data and data.markets and data.markets[name]
end

-- "3 hours ago" for the prices' time.
function M.Age(at, now)
    if not at or at == 0 then return L["unknown time"] end
    local hours = math.floor(((now or (time and time()) or at) - at) / 3600)
    if hours < 1 then return L["less than an hour ago"] end
    if hours < 48 then return string.format(L["%d hours ago"], hours) end
    return string.format(L["%d days ago"], math.floor(hours / 24))
end

-- Exact coins, "1g 23s 45c": a few copper matter when the whole gain is a few copper (user, 2026-11-27).
function M.Coins(copper)
    copper = math.floor(copper or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- Short money for a column: "1.2k g", "489g", "3.9g"; silver and copper only under 1g. The hover has the exact coins.
function M.Short(copper)
    copper = math.floor(copper or 0)
    if copper >= 10000000 then return string.format("%.1fk g", math.floor(copper / 1000000) / 10) end
    if copper >= 100000 then return math.floor(copper / 10000) .. "g" end
    if copper >= 10000 then return (string.format("%.1f", math.floor(copper / 1000) / 10):gsub("%.0$", "")) .. "g" end
    return M.Coins(copper)
end

M.MIN_FLIP_EACH = 100 -- a vendor flip must make at least 1s an item (older price files had copper flips)

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
function M.Icon(id)
    return (id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or QUESTION
end

-- 1 recipe, 2 gear, 3 the rest: the order when sorted by item.
local KINDS = { L["Recipe"], L["Gear"], L["Other"] }
local function Kind(id)
    if not (id and C_Item and C_Item.GetItemInfoInstant) then return 3 end
    local class = select(6, C_Item.GetItemInfoInstant(id))
    if class == 9 then return 1 end
    if class == 2 or class == 4 then return 2 end
    return 3
end

local PROF_ICONS = { Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving",
    Engineering = "Trade_Engineering", Leatherworking = "Trade_LeatherWorking", Tailoring = "Trade_Tailoring",
    Cooking = "INV_Misc_Food_15", Mining = "Trade_Mining", ["First Aid"] = "Spell_Holy_SealOfSacrifice" }

-- What each view is, in one line (user: "i dont understand this").
M.LEGENDS = {
    flips = L["Buy on the AH, sell to any vendor. Profit is per item."],
    cheap = L["Buy cheap, post again. Profit per item, after the 5% cut."],
    crafts = L["Buy materials, craft, post. Profit per craft, after the cut."],
    farm = L["Kill these and sell the drops. An hour is at 30 s a kill."],
}

-- Why a list is empty.
M.EMPTY = {
    cheap = L["No listing is under 60% of its usual price on an item that sells daily. Check after the next price update."],
    crafts = L["No trainer or vendor recipe sells for more than its materials right now. Check after the next price update."],
    flips = L["No listing is at least 1s under what a vendor pays. Check after the next price update."],
    farm = L["No monster data for these prices. Check after the next price update."],
}

-- The columns after the item's name: title and its hover. flex = text that takes part of the spare room.
local SOLD = { L["Sold/7d"], L["How many sold on the auction house in the last 7 days."] }
M.COLUMNS = {
    cheap = { { L["Buy at"], L["The cheapest listing now."] }, { L["Usual"], L["Its average price over the last 7 days."] },
        { L["Profit"], L["What you keep per item if you post it at the usual price, after the 5% cut."] }, SOLD },
    crafts = { { L["Skill"], L["The profession (icon) and skill the recipe needs."] }, { L["Materials"], L["What the materials of one craft cost."] },
        { L["Sells"], L["What it sells for, after the 5% auction cut."] }, { L["Profit"], L["Sale minus materials, per craft."] }, SOLD },
    flips = { { L["Buy at"], L["The cheapest listing now."] }, { L["Vendor"], L["What any vendor pays you for it."] },
        { L["Profit"], L["Vendor price minus buy price, per item."] }, { L["Listed"], L["How many are listed. Only the cheapest price is known."] } },
    farm = { { L["Zone"], L["Where the monster lives."], flex = true }, { L["Level"], L["The monster's level."] },
        { L["Per kill"], L["What its drops are worth on average, per kill."] }, { L["Per hour"], L["Gold an hour at 30 seconds a kill."] } },
}
local NAMES = { cheap = L["Item"], crafts = L["Item"], flips = L["Item"], farm = L["Monster"] }
local PROFIT = { cheap = 3, crafts = 4, flips = 3, farm = 4 } -- the green column, and the first sort

local function Cell(text, sort) return { text = text, sort = sort } end
local function Line(label, value) return label .. ": " .. value end

-- One view's rows as { id (item to search, or nil), iconId, name, cells (one per column), value (profit), each
-- (copper), kind, tip (labelled "Label: value" lines, then what to do) }.
function M.Rows(view, market)
    local out = {}
    local C, S = M.Coins, M.Short
    local function Add(row)
        row.kind = Kind(row.iconId)
        row.value = row.cells[PROFIT[view]].text
        row.each = row.cells[PROFIT[view]].sort
        out[#out + 1] = row
    end
    for _, r in ipairs((market or {})[view] or {}) do
        if view == "flips" then
            local each = r[4] - r[3]
            if each >= M.MIN_FLIP_EACH then
                Add({ id = r[1], iconId = r[1], name = r[2],
                    cells = { Cell(S(r[3]), r[3]), Cell(S(r[4]), r[4]), Cell("+" .. S(each), each), Cell(tostring(r[5]), r[5]) },
                    tip = { Line(L["Buy at"], C(r[3])), Line(L["A vendor pays"], C(r[4])), Line(L["Profit each"], "+" .. C(each)),
                        Line(L["Listed"], r[5]), Line(string.format(L["All %d, at the cheapest price"], r[5]), "+" .. C(each * r[5])),
                        L["Buy them on the auction house, then sell them to any vendor."] } })
            end
        elseif view == "cheap" then
            local each = math.floor(r[4] * 0.95 - r[3])
            local row = { id = r[1], iconId = r[1], name = r[2],
                cells = { Cell(S(r[3]), r[3]), Cell(S(r[4]), r[4]), Cell("+" .. S(each), each), Cell(tostring(r[5]), r[5]) } }
            row.tip = { Line(L["Type"], KINDS[Kind(r[1])]), Line(L["Buy at"], C(r[3])), Line(L["Usual"], C(r[4])),
                Line(L["Profit each"], "+" .. C(each)), Line(L["Sold in 7 days"], r[5]),
                string.format(L["Buy it, then post it again near %s."], C(r[4])) }
            Add(row)
        elseif view == "crafts" then
            local each = r[6] - r[5]
            local prof = DufforthTweaksHelperLocale and DufforthTweaksHelperLocale.Prof and DufforthTweaksHelperLocale.Prof(r[3]) or r[3]
            local icon = PROF_ICONS[r[3]] and ("|TInterface\\Icons\\" .. PROF_ICONS[r[3]] .. ":12|t ") or ""
            Add({ id = r[1], iconId = r[1], name = r[2],
                cells = { Cell(icon .. r[4], r[4]), Cell(S(r[5]), r[5]), Cell(S(r[6]), r[6]), Cell("+" .. S(each), each), Cell(tostring(r[7]), r[7]) },
                tip = { Line(L["Needs"], prof .. " " .. r[4]), Line(L["Materials"], C(r[5])), Line(L["Sells, after the cut"], C(r[6])),
                    Line(L["Profit a craft"], "+" .. C(each)), Line(L["Sold in 7 days"], r[7]),
                    L["Buy the materials, craft it and post it on the auction house."] } })
        elseif view == "farm" then
            Add({ iconId = r[7], name = r[1],
                cells = { Cell(r[3], r[3]), Cell(r[2], tonumber(tostring(r[2]):match("^%d+")) or 0), Cell(S(r[4]), r[4]), Cell(S(r[5]), r[5]) },
                tip = { Line(L["Zone"], r[3]), Line(L["Level"], r[2]), Line(L["Per kill"], C(r[4])), Line(L["Per hour"], C(r[5])),
                    Line(L["Best drop (the icon)"], r[6]), string.format(L["Kill %s and sell the drops on the auction house."], r[1]) } })
        end
    end
    return out
end

-- Sorted by column number (0 = the item: recipes, gear, the rest, then name).
function M.Sort(rows, col, asc)
    local function Key(r) if col == 0 then return r.kind end return r.cells[col].sort end
    table.sort(rows, function(a, b)
        local x, y = Key(a), Key(b)
        if x ~= y then
            if asc then return x < y end
            return x > y
        end
        return a.name < b.name
    end)
    return rows
end

-- ---- The tab ----

local ROW_H, TOP = 22, 80
local ICON_X, NAME_X, GAP, SEARCH_W = 2, 26, 8, 22
local panel

local function AtAuction()
    local lv = DufforthTweaksHelperLeveling
    local where = lv and lv.where
    return type(where) == "table" and where.auction and true or false
end

local function SortOf(view)
    local db = DB()
    local s = db.sort and db.sort[view]
    if s then return s.col, s.asc end
    return PROFIT[view], false
end

-- A click on a column title: sort by it, again for the other way. Text starts A to Z, numbers biggest first.
local function SortBy(col)
    local db = DB()
    local view = db.view or M.VIEWS[1].key
    local now, asc = SortOf(view)
    db.sort = db.sort or {}
    local column = M.COLUMNS[view][col]
    if now == col then asc = not asc else asc = col == 0 or (column and column.flex) or false end
    db.sort[view] = { col = col, asc = asc }
    M.Refresh()
end

-- Tooltips open towards the side with room, so they stay on screen.
local function Anchor(owner)
    local right = tonumber((owner.GetRight and owner:GetRight()))
    local screen = UIParent and tonumber((UIParent.GetWidth and UIParent:GetWidth()))
    GameTooltip:SetOwner(owner, right and screen and right + 330 > screen and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
end

local function Tip(owner, text)
    Anchor(owner)
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function Width(fs, text)
    fs:SetText(text)
    local w = tonumber((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()))
    return w and math.ceil(w) or #tostring(text) * 6
end

-- Name colour by quality. An item the game hasn't loaded is asked for; the list redraws when it arrives.
local loader, queued
local function Colored(id, name)
    local quality = id and C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    if id and not quality and C_Item and C_Item.RequestLoadItemDataByID then
        if not loader then
            loader = CreateFrame("Frame")
            loader:RegisterEvent("GET_ITEM_INFO_RECEIVED")
            loader:SetScript("OnEvent", function()
                local shown = panel and (not panel.IsVisible or panel:IsVisible())
                if queued or not shown or not (C_Timer and C_Timer.After) then return end
                queued = true
                C_Timer.After(0.3, function() queued = false; M.Refresh() end)
            end)
        end
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return (c and c.hex or "|cffffffff") .. name .. "|r"
end

-- Columns as wide as their longest text; the name gets what is left.
local function Layout(view, rows, search)
    local columns = M.COLUMNS[view]
    local ruler = panel.ruler
    local widths, flex = {}, nil
    for i, column in ipairs(columns) do
        local w = Width(ruler, column[1])
        for _, r in ipairs(rows) do w = math.max(w, Width(ruler, r.cells[i].text)) end
        widths[i] = w + 2
        if column.flex then flex = i end
    end
    ruler:SetText("")
    local lineWidth = panel.width - 8
    local right = lineWidth - 2 - (search and SEARCH_W or 0)
    local space = right - NAME_X
    for i, w in ipairs(widths) do if i ~= flex then space = space - w - GAP end end
    if flex then
        widths[flex] = math.min(widths[flex], math.floor(space * 0.45))
        space = space - widths[flex] - GAP
    end
    local x = {}
    for i = #columns, 1, -1 do
        x[i] = right - widths[i]
        right = x[i] - GAP
    end
    return x, widths, math.max(40, space)
end

local function Place(fs, x, w, justify)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(w)
    fs:SetJustifyH(justify)
end

function M.Refresh()
    if not panel then return end
    local db = DB()
    local view = db.view or M.VIEWS[1].key
    local name, market = M.Market()
    local data = DufforthTweaksHelperMoneyData
    -- Plain tabs: the open view is lighter with white text and a gold line, the others grey.
    for _, b in ipairs(panel.views) do
        local on = b.key == view
        b.on = on
        b.bg:SetColorTexture(0.2, 0.22, 0.28, on and 1 or 0)
        b.mark:SetShown(on)
        if b.SetNormalFontObject then b:SetNormalFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall") end
    end
    panel.legend:SetText(M.LEGENDS[view] or "")
    panel.age:SetText(market and string.format(L["Prices from %s"], M.Age(data.at)) or "")
    panel.market = name

    local col, asc = SortOf(view)
    local rows = M.Sort(M.Rows(view, market), col, asc)
    local columns = M.COLUMNS[view]
    local search = AtAuction() and view ~= "farm"
    local x, widths, nameWidth = Layout(view, rows, search)
    -- Only the rows that fit the window's height.
    local height = tonumber((panel.GetHeight and panel:GetHeight()))
    local fit = height and height > TOP and math.floor((height - TOP) / ROW_H) or M.ROWS

    for i, head in ipairs(panel.heads) do
        local c = i - 1
        local column = columns[c]
        local shown = #rows > 0 and (c == 0 or column ~= nil)
        head:SetShown(shown)
        if shown then
            local left, w = NAME_X, nameWidth
            if c > 0 then left, w = x[c], widths[c] end
            head.col = c
            head.tip = c == 0 and (view == "farm" and L["The monster. Click to sort."] or L["Click to sort: recipes, then gear, then the rest."])
                or (column[2] .. " " .. L["Click to sort."])
            head:ClearAllPoints(); head:SetPoint("TOPLEFT", 4 + left, -62); head:SetSize(w, 16)
            head.label:SetWidth(w)
            head.label:SetJustifyH((c == 0 or column.flex) and "LEFT" or "RIGHT")
            local title = c == 0 and NAMES[view] or column[1]
            head.label:SetText((c == col and "|cffffd100" or "|cff999999") .. title .. "|r")
        end
    end

    for i, line in ipairs(panel.lines) do
        local r = i <= fit and rows[i] or nil
        line.row = r
        line:SetShown(r ~= nil)
        if r then
            line.icon:SetTexture(M.Icon(r.iconId))
            Place(line.name, NAME_X, nameWidth, "LEFT")
            line.name:SetText(view == "farm" and r.name or Colored(r.iconId, r.name))
            for c, fs in ipairs(line.cells) do
                local cell = r.cells[c]
                fs:SetShown(cell ~= nil)
                if cell then
                    Place(fs, x[c], widths[c], columns[c].flex and "LEFT" or "RIGHT")
                    fs:SetText(c == PROFIT[view] and ("|cff40ff40" .. cell.text .. "|r") or cell.text)
                end
            end
            line.search:SetShown(search and r.id ~= nil)
        end
    end

    if not market then
        panel.empty:SetText(string.format(L["|cffff5555No money ideas for %s yet.|r Download the addon again from the Forever Prices page: it carries the latest prices."], tostring(name)))
    else
        panel.empty:SetText(M.EMPTY[view] or "")
    end
    panel.empty:SetShown(#rows == 0)
end

function M.ShowView(key)
    DB().view = key
    M.Refresh()
end

local function NoWrap(fs) if fs.SetWordWrap then fs:SetWordWrap(false) end end

local function BuildLine(parent, i, width)
    local line = CreateFrame("Button", nil, parent)
    line:SetSize(width - 8, ROW_H)
    line:SetPoint("TOPLEFT", 4, -TOP - (i - 1) * ROW_H)
    if i % 2 == 0 then
        line.shade = line:CreateTexture(nil, "BACKGROUND"); line.shade:SetAllPoints(); line.shade:SetColorTexture(1, 1, 1, 0.03)
    end
    local hl = line:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(18, 18); line.icon:SetPoint("LEFT", ICON_X, 0)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    NoWrap(line.name)
    line.cells = {}
    for c = 1, 5 do
        line.cells[c] = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        NoWrap(line.cells[c])
    end
    line.search = CreateFrame("Button", nil, line)
    line.search:SetSize(18, 18); line.search:SetPoint("RIGHT", -2, 0)
    local glass = line.search:CreateTexture(nil, "ARTWORK")
    glass:SetPoint("CENTER"); glass:SetSize(14, 14); glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    local shine = line.search:CreateTexture(nil, "HIGHLIGHT"); shine:SetAllPoints(); shine:SetColorTexture(1, 0.82, 0, 0.25)
    line.search:SetScript("OnClick", function()
        local lv = DufforthTweaksHelperLeveling
        if line.row and line.row.id and lv and lv.SearchAuctionHouse then pcall(lv.SearchAuctionHouse, line.row.id) end
    end)
    line.search:SetScript("OnEnter", function(self) Tip(self, L["Search it at the auction house."]) end)
    line.search:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Hover: the item's own tooltip (what it is), each number labelled and exact, then what to do (green).
    line:SetScript("OnEnter", function(self)
        local r = self.row
        if not r then return end
        Anchor(self)
        -- The game's item tooltip shows what the row's icon is; farm rows also name their monster.
        local item = r.iconId and GameTooltip.SetHyperlink
        if item then
            GameTooltip:SetHyperlink("item:" .. r.iconId)
            GameTooltip:AddLine(" ")
        end
        if not item or not r.id then GameTooltip:AddLine(r.name, 1, 0.82, 0) end
        for n, text in ipairs(r.tip) do
            local label, value = text:match("^(.-): (.*)$")
            if n == #r.tip then
                GameTooltip:AddLine(text, 0.4, 1, 0.4, true)
            else
                GameTooltip:AddDoubleLine(label, value, 0.7, 0.7, 0.7, 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return line
end

function M.BuildPanel(parent, width)
    panel = parent
    panel.width = width
    panel.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 8, -4)
    panel.title:SetText(L["Money ideas"])
    -- How old the prices are, small; the market and the warning are in its hover.
    panel.info = CreateFrame("Button", nil, parent)
    panel.info:SetSize(200, 16); panel.info:SetPoint("TOPRIGHT", -8, -3)
    panel.age = panel.info:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.age:SetPoint("RIGHT"); panel.age:SetJustifyH("RIGHT")
    panel.info:SetScript("OnEnter", function(self)
        Anchor(self)
        GameTooltip:AddLine(L["Auction prices"], 1, 0.82, 0)
        GameTooltip:AddDoubleLine(L["Your market"], tostring(panel.market), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddLine(L["Prices move: check the auction house before you buy."], 0.4, 1, 0.4, true)
        GameTooltip:Show()
    end)
    panel.info:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- What the open view is, in one line.
    panel.legend = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.legend:SetPoint("TOPLEFT", 8, -21); panel.legend:SetWidth(width - 16); panel.legend:SetJustifyH("LEFT")
    NoWrap(panel.legend)
    panel.views = {}
    local x, each = 8, math.floor((width - 16) / #M.VIEWS)
    for _, v in ipairs(M.VIEWS) do
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(each - 4, 20); b:SetPoint("TOPLEFT", x, -37); b:SetText(v.label)
        b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints()
        b.mark = b:CreateTexture(nil, "ARTWORK")
        b.mark:SetPoint("BOTTOMLEFT"); b.mark:SetPoint("BOTTOMRIGHT"); b.mark:SetHeight(2); b.mark:SetColorTexture(1, 0.82, 0, 1)
        local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
        b.key = v.key
        b:SetScript("OnClick", function() M.ShowView(v.key) end)
        b:SetScript("OnEnter", function(self) Tip(self, v.tip) end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.views[#panel.views + 1] = b
        x = x + each
    end
    -- Column titles: click to sort, hover to read what they are.
    panel.heads = {}
    for i = 1, 6 do
        local head = CreateFrame("Button", nil, parent)
        head.label = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        head.label:SetPoint("LEFT")
        NoWrap(head.label)
        head:SetScript("OnClick", function(self) SortBy(self.col) end)
        head:SetScript("OnEnter", function(self) Tip(self, self.tip) end)
        head:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.heads[i] = head
    end
    panel.ruler = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- measures texts, shows nothing
    panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.empty:SetPoint("TOPLEFT", 12, -TOP); panel.empty:SetWidth(width - 24); panel.empty:SetJustifyH("LEFT")
    panel.lines = {}
    for i = 1, M.ROWS do panel.lines[i] = BuildLine(parent, i, width) end
    if parent.HookScript then
        parent:HookScript("OnShow", function() M.Refresh() end)
        parent:HookScript("OnSizeChanged", function() M.Refresh() end)
    end
    M.Refresh()
end
