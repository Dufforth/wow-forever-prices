-- Leveling (Professions tab): buying and crafting rules, reading your professions, current prices and the next rank.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

-- ---- Buying and crafting (pure; the game calls are below the tab) ----
-- have(id) is how many you carry.
function Leveling.Missing(item, have)
    return math.max(0, item.count - (have(item.id) or 0))
end

-- What to buy from an open vendor. merchant: { [itemID] = { index, price (one purchase),
-- bundle (items per purchase), available (-1 = no limit) } }. Buys only what you're missing,
-- and only when the vendor is no dearer than the list's cheapest price.
function Leveling.VendorPlan(list, have, merchant)
    local buys, total = {}, 0
    for _, t in ipairs(list) do
        local m, missing = merchant[t.id], Leveling.Missing(t, have)
        if m and missing > 0 then
            local bundle = math.max(1, m.bundle or 1)
            if t.source == "vendor" or not t.each or m.price / bundle <= t.each then
                local purchases = math.ceil(missing / bundle)
                if m.available and m.available >= 0 then purchases = math.min(purchases, m.available) end
                if purchases > 0 then
                    local cost = purchases * m.price
                    buys[#buys + 1] = { id = t.id, index = m.index, purchases = purchases, bundle = bundle, units = purchases * bundle, price = m.price, cost = cost }
                    total = total + cost
                end
            end
        end
    end
    return buys, total
end

-- How many crafts your bags can take: free slots hold `stack` each, plus the room left in your
-- stacks of the item already. perCraft: items one craft makes. Materials used up can free more,
-- so this is the least that fits.
function Leveling.CraftsThatFit(freeSlots, stack, have, perCraft)
    stack, have, perCraft = math.max(1, stack or 1), have or 0, math.max(1, perCraft or 1)
    local room = (have % stack == 0) and 0 or (stack - have % stack)
    return math.floor((freeSlots * stack + room) / perCraft)
end

-- How many times the Craft button crafts the current step: what the step needs, or what your
-- materials allow if that's fewer.
function Leveling.CraftCount(step, available)
    return math.max(0, math.min(step.crafts, available or 0))
end

Lv.GATHERING_NAMES = { Mining = true }

-- Skill line numbers the game uses, so a renamed or translated profession still matches.
local SKILL_LINES = {
    [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [165] = "Leatherworking",
    [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid", [186] = "Mining",
}

-- Your crafting professions: { name = { rank, max } }.
function Leveling.ReadProfessions()
    local out, wanted = {}, {}
    for _, name in ipairs(Lv.Professions()) do wanted[name] = true end
    if GetProfessions and GetProfessionInfo then
        -- Fixed slots (first, second, archaeology, fishing, cooking, first aid); empty ones are nil.
        local slots = { GetProfessions() }
        for i = 1, 6 do
            if slots[i] then
                local name, _, rank, max, _, _, line, modifier = GetProfessionInfo(slots[i])
                name = SKILL_LINES[line] or name
                if name and wanted[name] and rank then out[name] = { rank = rank + (modifier or 0), max = (max and max > 0) and max or 300 } end
            end
        end
    end
    if not next(out) and GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local name, header, _, rank, _, modifier, max = GetSkillLineInfo(i)
            if not header and name and wanted[name] and rank then out[name] = { rank = rank + (modifier or 0), max = max or 300 } end
        end
    end
    return out
end

-- The spells of the recipes in the open profession window.
local function OpenWindowSpells()
    local out = {}
    if GetNumTradeSkills and GetTradeSkillRecipeLink then
        for i = 1, GetNumTradeSkills() or 0 do
            local link = GetTradeSkillRecipeLink(i)
            local id = link and tonumber(string.match(link, "enchant:(%d+)") or string.match(link, "spell:(%d+)"))
            if id then out[#out + 1] = id end
        end
    end
    if #out == 0 and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
        for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do out[#out + 1] = id end
    end
    if #out == 0 and GetNumCrafts and (GetCraftRecipeLink or GetCraftItemLink) then
        for i = 1, GetNumCrafts() or 0 do
            local link = (GetCraftRecipeLink and GetCraftRecipeLink(i)) or (GetCraftItemLink and GetCraftItemLink(i))
            local id = link and tonumber(string.match(link, "enchant:(%d+)") or string.match(link, "spell:(%d+)"))
            if id then out[#out + 1] = id end
        end
    end
    return out
end

local professionOfSpell
-- The profession most of these recipe spells belong to, from the recipe data.
function Leveling.ProfessionOfSpells(spells)
    if not professionOfSpell then
        professionOfSpell = {}
        for _, recipe in ipairs(DufforthTweaksHelperLevelRecipes or {}) do professionOfSpell[recipe[Lv.SPELL]] = recipe[Lv.PROF] end
    end
    local votes, best = {}, nil
    for _, spell in ipairs(spells) do
        local prof = professionOfSpell[spell]
        if prof then
            votes[prof] = (votes[prof] or 0) + 1
            if not best or votes[prof] > votes[best] then best = prof end
        end
    end
    return best and Lv.Professions()[best] or nil
end

local function Usable(name)
    return type(name) == "string" and name ~= "" and name ~= "UNKNOWN" and name or nil
end

-- The name of the open profession window. Forever doesn't always say (GetTradeSkillLine can be
-- empty there), so when the game's answer isn't a profession the tab knows, it's told by the
-- recipes in the window.
function Leveling.OpenProfessionName()
    local name
    if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        name = ok and type(info) == "table" and Usable(info.professionName) or nil
    end
    if not name and GetTradeSkillLine then name = Usable((GetTradeSkillLine())) end
    if not name and C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillLine then
        local id, lineName = C_TradeSkillUI.GetTradeSkillLine()
        name = Usable(lineName) or SKILL_LINES[id]
    end
    if not name and GetCraftDisplaySkillLine then name = Usable((GetCraftDisplaySkillLine())) end
    local listed = false
    for _, known in ipairs(Lv.Professions()) do if known == name then listed = true end end
    if not listed and not (name and Lv.GATHERING_NAMES[name]) then
        name = Leveling.ProfessionOfSpells(OpenWindowSpells()) or name
    end
    return name
end

function Leveling.Side()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
end

-- ---- Current prices (user, 2026-11-29): your own auction searches and Auctionator's scans over the download ----

local DAY = 86400
local function Clock() return time and time() or 0 end

-- Lowest unit price the auction house just showed you for an item (read only: the addon searches nothing by itself).
function Leveling.SawPrice(market, id, copper)
    if not (id and copper and copper > 0) then return false end
    local db = Lv.DB()
    db.seenPrices = db.seenPrices or {}
    db.seenPrices[market] = db.seenPrices[market] or {}
    db.seenPrices[market][id] = { copper, Clock() }
    return true
end

local function AuctionatorPrice(id)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local ok, copper = pcall(api.GetAuctionPriceByItemID, "DufforthTweaksHelper", id)
    if not (ok and copper and copper > 0) then return nil end
    local aged, days = pcall(api.GetAuctionAgeByItemID or error, "DufforthTweaksHelper", id)
    if not (aged and days) then return copper, 0 end -- older than Auctionator tells: any other price is newer
    return copper, Clock() - days * DAY
end

-- The price table the plan reads: per item the newest of your own search (it wins over Auctionator's same-day
-- figure), Auctionator's last scan and the downloaded price. The second value counts where they came from.
function Leveling.LivePrices(market, download)
    local count = { search = 0, auctionator = 0, download = 0 }
    local seen = (Lv.DB().seenPrices or {})[market] or {}
    local downloadedAt = DufforthTweaksHelperPrices and DufforthTweaksHelperPrices.at or 0
    local prices = setmetatable({}, { __index = function(t, id)
        local best, at, from = nil, -1, nil
        if download and download[id] then best, at, from = download[id], downloadedAt, "download" end
        local scanned, scannedAt = AuctionatorPrice(id)
        if scanned and (not best or scannedAt >= at) then best, at, from = scanned, scannedAt, "auctionator" end
        local mine = seen[id]
        if mine and (not best or mine[2] >= at - DAY) then best, from = mine[1], "search" end
        if from then count[from] = count[from] + 1 end
        rawset(t, id, best or false)
        return best or false
    end })
    return prices, count
end

-- The auction house answered a search: keep the lowest unit price, and say whether one was kept.
function Leveling.ReadSearch(market, event, subject)
    local ah = C_AuctionHouse
    if not (ah and subject) then return false end
    local id, best
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        id = subject
        local first = ah.GetCommoditySearchResultInfo and ah.GetCommoditySearchResultInfo(id, 1)
        best = first and first.unitPrice
    else
        id = type(subject) == "table" and subject.itemID
        local n = id and ah.GetNumItemSearchResults and ah.GetNumItemSearchResults(subject) or 0
        for i = 1, math.min(n, 50) do
            local r = ah.GetItemSearchResultInfo(subject, i)
            local each = r and r.buyoutAmount and math.floor(r.buyoutAmount / math.max(1, r.quantity or 1))
            if each and (not best or each < best) then best = each end
        end
    end
    return Leveling.SawPrice(market, id, best)
end

-- ---- The next rank: who gives it (LevelingData.lua, built from catalog/rank_trainers.json) ----

-- The rank that lifts `cap`: { cap, to, name, how (t trainer, b book, q quest), level, skill, item, places },
-- your side's places only, the ones in your zone first, then capital cities, then cheapest.
function Leveling.NextRank(profession, cap, side, here)
    local name = Lv.RANK_NAMES[cap]
    if not name then return nil end
    local data = ((DufforthTweaksHelperLevelRanks or {})[profession] or {})[cap] or { "t", 0, 0, "" }
    local places = {}
    for i = 5, #data do
        local p = data[i]
        -- Not a master who won't talk to you at this skill (Rogvar below 200).
        if (p[2] == "" or p[2] == side or not side) and ((DufforthTweaksHelperLevelTalk or {})[p[1]] or 0) <= cap then
            places[#places + 1] = { npc = { p[1], "", p[2], p[3], p[4], p[5] }, map = p[6], cost = p[7] }
        end
    end
    local function order(p)
        if here and p.npc[4] == here then return 0 end
        if not p.npc[5] then return 3 end -- inside a dungeon: no map spot
        return Lv.CITIES[p.npc[4]] and 1 or 2
    end
    table.sort(places, function(a, b)
        local oa, ob = order(a), order(b)
        if oa ~= ob then return oa < ob end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.npc[1] < b.npc[1]
    end)
    return { profession = profession, cap = cap, to = cap + 75, name = name, how = data[1], level = data[2], skill = data[3],
        item = data[4], places = places }
end

-- What the rank trainer teaches that you can learn on that same visit (user, 2026-11-29: "when i need to travel or
-- go to a trainer make me fnish everything in there"): { [spell] = true }. Nothing that needs a later return.
function Leveling.Visit(professionIndex, rank, skill)
    local out, place = {}, rank and rank.how == "t" and rank.places[1]
    if not place then return out end
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        local taught = (DufforthTweaksHelperLevelTrainers or {})[r[Lv.SPELL]]
        if r[Lv.PROF] == professionIndex and r[Lv.HOW] == "t" and r[Lv.LEARN] <= skill and taught then
            for i = 1, #taught, 3 do
                local npc = (DufforthTweaksHelperLevelNPCs or {})[taught[i]]
                if npc and npc[1] == place.npc[1] then out[r[Lv.SPELL]] = true end
            end
        end
    end
    return out
end

Lv.TONS = 100000 -- a trip outside the two rank trainers is worth mentioning only when it saves this much (10g)

-- Points the guide's arrow at a trainer. Never the game's map waypoint (user, 2026-11-28). Returns what happened.
function Leveling.PointAt(place)
    local npc = place and place.npc
    if not npc then return nil end
    local name, zone = npc[1], npc[4]
    local at = npc[5] and string.format("%s %d, %d", zone, math.floor(npc[5] + 0.5), math.floor(npc[6] + 0.5)) or zone
    local UI = DufforthTweaksHelperGuideUI
    if not (UI and npc[5] and (place.map or 0) > 0) then
        return string.format(L["No map spot for %s: go to %s."], name, at)
    end
    local guide = DufforthTweaksHelperDB and DufforthTweaksHelperDB.guide or {}
    UI.override = { map = place.map, x = npc[5], y = npc[6], zone = npc[4], text = string.format("%s, %s", name, at) }
    if UI.Refresh then pcall(UI.Refresh) end
    if guide.shown == false or guide.arrow == false then
        return string.format(L["Turn on the guide and its arrow to be led there: %s, %s."], name, at)
    end
    return string.format(L["The arrow points to %s, %s."], name, at)
end
