-- Disenchant tab: what every saved character holds (bags, bank, mail) and whether a recipe is achievable now
-- (user, 2026-12-06: "i should only displays recipes achivables that i can buy recipe in AH and mats aswell so i
-- can do it right away"). Read-only: it never buys, sells or mails anything.
--
-- A recipe is achievable when (a) some saved character knows it, or its recipe item is for sale on the auction house
-- (or already in a bag, bank or mailbox) and (b) every material is held by the alts, sold by a vendor, or on the
-- auction house in enough quantity. A material with no listing is "hard to get" and hides the recipe.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Crafting = DufforthTweaksHelperCrafting
local Stock = {}
DufforthTweaksHelperCraftingStock = Stock

local function Store()
    local c = Crafting.Options()
    c.stock = c.stock or {}
    return c.stock
end

-- Every item id the tab cares about: recipe materials (and what they are crafted from) and recipe items.
local wanted
function Stock.WantedIds()
    if wanted then return wanted end
    wanted = {}
    for _, row in ipairs(DufforthTweaksHelperCrafts or {}) do
        local mats = row[11] or {}
        for i = 1, #mats, 2 do wanted[mats[i]] = true end
        if type(row[9]) == "number" and row[9] > 0 then wanted[row[9]] = true end
    end
    return wanted
end

-- Counts in bags and in the bank (the game remembers the bank's last visit); the mailbox counts only when opened.
function Stock.Snapshot()
    local key = Crafting.Key()
    local store = Store()
    local mine = store[key] or { bags = {}, bank = {}, mail = {} }
    store[key] = mine
    mine.bags, mine.bank = {}, {}
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    if count then
        for id in pairs(Stock.WantedIds()) do
            local inBags = tonumber(count(id)) or 0
            local withBank = tonumber(count(id, true)) or inBags
            if inBags > 0 then mine.bags[id] = inBags end
            if withBank > inBags then mine.bank[id] = withBank - inBags end
        end
    end
    mine.at = time and time() or 0
    return mine
end

-- The open mailbox's attachments.
function Stock.SnapshotMail()
    if not (GetInboxNumItems and GetInboxItem) then return end
    local key = Crafting.Key()
    local store = Store()
    local mine = store[key] or { bags = {}, bank = {}, mail = {} }
    store[key] = mine
    local want, mail = Stock.WantedIds(), {}
    for i = 1, (GetInboxNumItems() or 0) do
        for j = 1, 12 do
            local ok, _, id, _, n = pcall(GetInboxItem, i, j)
            if ok and type(id) == "number" and want[id] then mail[id] = (mail[id] or 0) + (tonumber(n) or 1) end
        end
    end
    mine.mail = mail
end

-- Everything the saved characters hold, by item: { [id] = total }, and per character in out.by[key].
function Stock.Totals()
    local total, by = {}, {}
    for key, s in pairs(Store()) do
        local mine = {}
        for _, where in ipairs({ s.bags or {}, s.bank or {}, s.mail or {} }) do
            for id, n in pairs(where) do mine[id] = (mine[id] or 0) + n end
        end
        by[key] = mine
        for id, n in pairs(mine) do total[id] = (total[id] or 0) + n end
    end
    total.by = by
    return total
end

-- The auction house's quantity for an item from the download, or nil when the download does not say.
local function Quantity(market, id)
    local stock = DufforthTweaksHelperStock
    local q = stock and stock[market] and stock[market][id]
    return q and tonumber(q) or nil
end

-- One material: status "have" (alts hold enough), "vendor", "auction", "crafted", "short" (listed, but fewer than
-- needed) or "none" (no listing at all: hard to get).
function Stock.PartStatus(part, have, market, prices)
    local held = have[part.id] or 0
    part.have = held
    if held >= part.count then part.status, part.ok = "have", true
    elseif part.source == "vendor" then part.status, part.ok = "vendor", true
    elseif part.source == "crafted" then part.status, part.ok = "crafted", true
    elseif part.source == "auction" and prices[part.id] then
        local q = Quantity(market, part.id)
        if q == nil or q >= part.count - held then part.status, part.ok = "auction", true
        else part.status, part.ok = "short", false end
    else part.status, part.ok = "none", false end
    return part.ok
end

-- Fills in result.matsOK, result.hardParts, result.recipeOK, result.recipeFrom and result.recipeCost, and takes the
-- recipe's price off result.profit when it has to be bought. result.profitBase is the profit before that.
function Stock.Assess(result, have, market, shipped)
    local prices = shipped and shipped[market] or {}
    result.matsOK, result.hardParts = true, {}
    for _, part in ipairs(result.parts) do
        if not Stock.PartStatus(part, have, market, prices) then
            result.matsOK = false
            result.hardParts[#result.hardParts + 1] = part
        end
    end
    result.profitBase = result.profit
    result.recipeCost, result.recipeFrom = 0, nil
    if result.known then
        result.recipeOK = true
    elseif result.learn and result.learn > 0 then
        local price, q = prices[result.learn], Quantity(market, result.learn)
        if (have[result.learn] or 0) > 0 then result.recipeOK, result.recipeFrom = true, "bags"
        elseif price and (q == nil or q >= 1) then
            result.recipeOK, result.recipeFrom, result.recipeCost = true, "ah", price
            result.profit = result.profit - price
        else result.recipeOK = false end
    else
        result.recipeOK = false
    end
    result.achievable = result.recipeOK and result.matsOK
    return result.achievable
end

-- Short coloured tags for what is a problem or worth knowing: { { key, text, hex, tip } }. Plain ASCII.
function Stock.Tags(r)
    local Money = DufforthTweaksHelperDE.Money
    local out = {}
    local function add(key, text, hex, tip) out[#out + 1] = { key = key, text = text, hex = hex, tip = tip } end
    if r.recipeFrom == "ah" then
        add("recipe", L["Buy recipe"], "ffd100", string.format(L["Its recipe is on the auction house for %s. That price is already taken off the profit."], Money(r.recipeCost)))
    elseif r.recipeFrom == "bags" then
        add("recipe", L["Recipe held"], "40ff40", L["A saved character already holds the recipe item (bags, bank or mail): learn it with that character."])
    elseif not r.known and not r.recipeOK then
        local why = r.status == "unread" and L["That profession's window was never opened on its character, so its recipes are unknown. Open it once."]
            or (r.learn == 0 and L["Only a trainer teaches this recipe, and it is not on the auction house."] or L["No known source for this recipe: nobody knows it and it is not on the auction house."])
        add("norecipe", r.status == "unread" and L["Not read"] or L["No recipe"], "ff5555", why)
    end
    if #r.hardParts > 0 then
        local names = {}
        for _, p in ipairs(r.hardParts) do names[#names + 1] = DufforthTweaksHelperDE.MaterialName(p.id) .. (p.status == "short" and L[" (not enough listed)"] or L[" (no listings)"]) end
        add("hard", L["Hard mats"], "ff5555", L["Hard to get: "] .. table.concat(names, ", "))
    end
    local c = r.crafter
    if c and c.rank and r.skill and c.rank < r.skill then
        add("skill", string.format(L["Skill %d/%d"], c.rank, r.skill), "ff9933", L["The crafter's skill is below what the recipe needs."])
    end
    if r.who == "mail" and not r.de then
        add("noDE", L["No enchanter"], "ff5555", string.format(L["No saved character has Enchanting %d yet, so nobody can disenchant it."], r.need or 0))
    end
    return out
end

-- Remembers what the characters hold: after login and whenever bags, bank or mail change (throttled).
local watcher, pending = CreateFrame("Frame"), false
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED", "MAIL_INBOX_UPDATE" }) do
    pcall(watcher.RegisterEvent, watcher, event)
end
watcher:SetScript("OnEvent", function(_, event)
    if pending then return end
    local function run()
        pending = false
        pcall(Stock.Snapshot)
        if event == "MAIL_INBOX_UPDATE" then pcall(Stock.SnapshotMail) end
        if Crafting.Refresh then pcall(Crafting.Refresh) end
    end
    if C_Timer and C_Timer.After then pending = true; C_Timer.After(2, run) else run() end
end)
