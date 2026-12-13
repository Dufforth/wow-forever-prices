-- Crafting tab: gear your professions can make that is worth crafting to disenchant.
--
-- Recipes come from the Forever Prices page's game data (Crafts.lua) and prices from the
-- download (Prices.lua). A material a vendor sells is always priced at the vendor's price;
-- otherwise the auction price, otherwise the cost of crafting it from its own materials.
-- The game only lists your recipes while a profession window is open, so open each
-- profession once and the tab marks which recipes you know.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Crafting = {}
DufforthTweaksHelperCrafting = Crafting

local GEAR_PROFESSIONS = L["Blacksmithing, Engineering, Leatherworking and Tailoring"]
local ROW_HEIGHT, MAX_ROWS, ROWS_TOP = 32, 16, 112
-- Rows that fit the panel (the window can be short or tall); 9 when the height is unknown.
local panel
local function VisibleRows()
    local h = panel and panel.GetHeight and tonumber(panel:GetHeight()) or 0
    if h <= 0 then return 9 end
    return math.max(2, math.min(MAX_ROWS, math.floor((h - ROWS_TOP - 22) / ROW_HEIGHT)))
end

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local c = DufforthTweaksHelperDB.crafting or {}
    DufforthTweaksHelperDB.crafting = c
    c.known = c.known or {}
    if c.onlyKnown == nil then c.onlyKnown = true end
    if c.onlyProfit == nil then c.onlyProfit = true end
    if c.showHigher == nil then c.showHigher = false end
    c.chars = c.chars or {} -- every character seen: { name, class, professions = { Tailoring = 150 } }, by GUID
    c.crafter, c.profession = c.crafter or "", c.profession or ""
    c.minProfit = c.minProfit or 0
    c.stock = c.stock or {}        -- what each character holds: { [guid] = { bags, bank, mail } } (CraftingStock.lua)
    c.collapsed = c.collapsed or {} -- profession sections the user folded
    c.sortKey = c.sortKey or "profit"
    if c.sortDesc == nil then c.sortDesc = true end
    if c.showAll == nil then c.showAll = false end
    -- 4.38.1: the list shows what is achievable now (known or buyable recipe, obtainable materials) by default, so
    -- "Only recipes I know" starts off once, and recipes bought on the auction house show up.
    if c.achievableV ~= 1 then c.achievableV = 1; c.onlyKnown = false end
    return c
end
Crafting.Options = DB

local function Market()
    return DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
end

-- Recipes this character knows: { spells = { [spell] = true }, scanned = { Tailoring = true } }.
-- The character's unique id. Forever's UnitName is the first name only and GetRealmName is "", so the old
-- "Name-Realm" key gave two characters with the same first name one shared recipe list (and an alt's
-- first visit showed the main's recipes as "you know it").
function Crafting.Key()
    local guid = UnitGUID and UnitGUID("player")
    if type(guid) == "string" and guid ~= "" and guid ~= "nil " then return guid end
    return DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?"
end

function Crafting.Known(key)
    local db = DB()
    local all = db.known
    -- Lists saved under the old first-name keys can't be told apart per character: dropped once, rescanned
    -- the next time that profession window is opened.
    if db.knownById ~= true then
        for k in pairs(all) do
            if type(k) ~= "string" or not string.find(k, "^Player%-") then all[k] = nil end
        end
        db.knownById = true
    end
    key = key or Crafting.Key()
    local mine = all[key] or { spells = {}, scanned = {} }
    all[key] = mine
    return mine
end

-- Price of one material and where it comes from: "vendor" (always first), "auction", "crafted", or nil.
function Crafting.MaterialCost(id, prices, seen)
    local vendor = DufforthTweaksHelperVendor or {}
    if vendor[id] then return vendor[id], "vendor" end
    if prices and prices[id] then return prices[id], "auction" end
    local craft = (DufforthTweaksHelperMaterialCrafts or {})[id]
    seen = seen or {}
    if craft and not seen[id] then
        seen[id] = true
        local total, list = 0, craft[2]
        for i = 1, #list, 2 do
            local each = Crafting.MaterialCost(list[i], prices, seen)
            if not each then
                seen[id] = nil
                return nil
            end
            total = total + each * list[i + 1]
        end
        seen[id] = nil
        return total / craft[1], "crafted"
    end
    return nil
end

-- One recipe row from Crafts.lua, with its cost, disenchant value and profit.
function Crafting.Evaluate(row, market, shipped)
    local prices = shipped and shipped[market] or {}
    local spell, profession, skill, product, count, quality, level, class, learn, name, materials =
        row[1], row[2], row[3], row[4], row[5], row[6], row[7], row[8], row[9], row[10], row[11]
    local parts, cost = {}, 0
    for i = 1, #materials, 2 do
        local each, source = Crafting.MaterialCost(materials[i], prices)
        parts[#parts + 1] = { id = materials[i], count = materials[i + 1], each = each, source = source }
        if each and cost then cost = cost + each * materials[i + 1] else cost = nil end
    end
    local value = DufforthTweaksHelperDE.ValueFor({ id = product, quality = quality, level = level, classID = class }, market, shipped)
    value = value and value * count
    return {
        spell = spell, profession = (DufforthTweaksHelperProfessions or {})[profession], skill = skill, product = product,
        count = count, quality = quality, level = level, class = class, learn = learn, name = name, parts = parts,
        cost = cost, value = value, profit = (value and cost) and (value - cost) or nil, ah = prices[product],
    }
end

-- Who can disenchant the crafted item: "self", "mail" (an enchanter you send it to), or nil when nobody you can
-- reach can: it binds when picked up and this character lacks the Enchanting skill.
function Crafting.Disenchanter(result, professions)
    local skill = professions and professions.Enchanting
    -- Any Enchanting may try it; only an item level the game refused at this skill is out (Forever has no Classic brackets).
    local need = type(skill) == "number" and DufforthTweaksHelperDE.SkillNeeded({ id = result.product, quality = result.quality, level = result.level, classID = result.class }, skill)
    if type(skill) == "number" and skill >= (need or 1) then return "self" end
    if not (DufforthTweaksHelperBoP or {})[result.product] then return "mail" end
end

-- Recipes for your professions, best profit first. out.hidden counts the ones nobody you can reach could disenchant.
-- professions: { Tailoring = 150 }; known: Crafting.Known(); options: onlyKnown, onlyProfit, showHigher.
function Crafting.Recommend(professions, known, options, market, shipped)
    local names = DufforthTweaksHelperProfessions or {}
    local out, hidden = {}, 0
    for _, row in ipairs(DufforthTweaksHelperCrafts or {}) do
        local profession = names[row[2]]
        local rank = professions and professions[profession]
        if rank then
            local isKnown = known.spells[row[1]] == true
            local scanned = known.scanned[profession] == true
            local allowed = not (options.onlyKnown and scanned and not isKnown)
            if allowed and not options.showHigher and row[3] > rank then allowed = false end
            if allowed then
                local result = Crafting.Evaluate(row, market, shipped)
                result.known, result.scanned, result.rank = isKnown, scanned, rank
                if result.profit and (result.profit > 0 or not options.onlyProfit) then
                    result.who = Crafting.Disenchanter(result, professions)
                    if result.who then out[#out + 1] = result else hidden = hidden + 1 end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.spell < b.spell
    end)
    out.hidden = hidden
    return out
end

-- ---- Every saved character (user, 2026-12-06: "make this tab not restricted by professions i own so i can use
-- this as main DE tab no matter the alt im logged") ----
local function Rested()
    local db = DufforthTweaksHelperDB
    return db and db.rested and db.rested.chars or {}
end

-- "|cffRRGGBB" for a class file name, white when unknown.
function Crafting.ClassHex(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return "|cffffffff" end
    return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

-- Saves this character's name, class and professions, so every other character can plan with them.
function Crafting.SaveSelf()
    local professions = DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    if not professions then return end
    local key = Crafting.Key()
    local saved = DB().chars[key] or {}
    DB().chars[key] = saved
    -- An empty list is the skill list not loaded yet: keep what was saved.
    if next(professions) == nil and saved.professions and next(saved.professions) then return end
    local name
    if DufforthTweaksHelperRested and DufforthTweaksHelperRested.Key then name = select(2, DufforthTweaksHelperRested.Key()) end
    saved.name = name or (UnitName and UnitName("player")) or saved.name
    if UnitClass then saved.class = select(2, UnitClass("player")) or saved.class end
    saved.professions = {}
    for p, rank in pairs(professions) do saved.professions[p] = rank end
    saved.at = time and time() or 0
end

-- Every character the addon has seen, name order: { key, name, class, professions, known, guessed }.
-- A character that has not logged in since this version has no saved skill: its professions are taken from
-- the windows it opened (skill unknown, shown as "?").
function Crafting.Characters()
    local db = DB()
    Crafting.Known() -- migrates old lists once
    local me = Crafting.Key()
    local live = DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    local keys = {}
    for k in pairs(db.chars) do keys[k] = true end
    for k in pairs(db.known) do keys[k] = true end
    if live and next(live) then keys[me] = true end
    local out, rested, cool = {}, Rested(), DufforthTweaksHelperDB.cooldowns or {}
    for key in pairs(keys) do
        local s, known = db.chars[key] or {}, db.known[key] or { spells = {}, scanned = {} }
        local professions, guessed = (key == me and live) or s.professions, false
        if not professions then
            professions, guessed = {}, true
            for p in pairs(known.scanned) do professions[p] = true end
        end
        local r = rested[key] or {}
        local name = s.name or r.name or (cool[key] or {}).name or ("..." .. string.sub(tostring(key), -4))
        if next(professions) then out[#out + 1] = { key = key, name = name, class = s.class or r["class"], professions = professions,
            known = known, guessed = guessed, me = key == me } end
    end
    table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.key < b.key end)
    return out
end

-- How well a character can make a recipe: "known", "unread" (that profession's window was never opened) or "needs recipe".
local function CrafterStatus(c, row, profession)
    if c.known.spells[row[1]] == true then return "known" end
    return c.known.scanned[profession] == true and "needs recipe" or "unread"
end
local STATUS_RANK = { known = 3, unread = 2, ["needs recipe"] = 1 }

-- The best character to make a recipe under these filters, or nil. Second value: how many others could too.
local function BestCrafter(chars, row, profession, options)
    local best, others = nil, 0
    for _, c in ipairs(chars) do
        local rank = c.professions[profession]
        if rank and (options.crafter == "" or options.crafter == c.key) then
            local status = CrafterStatus(c, row, profession)
            local number = type(rank) == "number" and rank or nil
            local skillOK = not number or number >= row[3]
            local ok = skillOK or options.showHigher
            if status == "needs recipe" and options.onlyKnown then ok = false end
            if options.canMake and not (status == "known" and skillOK) then ok = false end
            if ok then
                local cand = { char = c, key = c.key, name = c.name, class = c.class, status = status, rank = number, skillOK = skillOK }
                if best then others = others + 1 end
                local a, b = best, cand
                if not a or (STATUS_RANK[b.status] * 2 + (b.skillOK and 1 or 0)) > (STATUS_RANK[a.status] * 2 + (a.skillOK and 1 or 0))
                    or (b.status == a.status and b.skillOK == a.skillOK and (b.rank or 0) > (a.rank or 0)) then best = cand end
            end
        end
    end
    return best, others
end

-- Who disenchants it: "self" (the crafter's own Enchanting is high enough), "mail" (another character, or nobody
-- yet when it can be traded) or nil (Bind on Pickup and nobody that can reach it has the skill).
-- Second value: the disenchanting character; third: the skill needed.
local function PickDisenchanter(chars, crafter, result)
    local item = { id = result.product, quality = result.quality, level = result.level, classID = result.class }
    -- Any character with Enchanting may try it; one the game refused at that character's skill is out.
    local function can(c)
        local r = c.professions.Enchanting
        return type(r) == "number" and r >= (DufforthTweaksHelperDE.SkillNeeded(item, r) or 1)
    end
    local need = 1
    if can(crafter.char) then return "self", crafter.char, need end
    if (DufforthTweaksHelperBoP or {})[result.product] then return nil, nil, need end
    local best
    for _, c in ipairs(chars) do
        if c ~= crafter.char and can(c) and (not best or c.professions.Enchanting > best.professions.Enchanting) then best = c end
    end
    return "mail", best, need
end

local FALLBACK_ROWS = 5

-- The Disenchant tab's list: every saved character's professions and recipes.
-- options: onlyKnown, onlyProfit, showHigher, canMake, showAll (also the recipes that are not achievable), crafter (key
-- or ""), profession (name or ""), minProfit (copper), sortKey (profit|level|skill), sortDesc.
-- A recipe is achievable when someone knows it or its recipe is bought on the auction house, and every material is held,
-- sold by a vendor or listed on the auction house (CraftingStock.lua); the recipe's price comes off the profit.
-- out.hidden: Bind on Pickup recipes nobody can disenchant. out.hiddenHard: recipes hidden for a recipe or material
-- that is hard to get. out.fallback: nothing met the profit filters, so these are the closest to break-even.
-- out.why: when empty, "nochars" | "noprices" | "bop" | "hard" | "nomatch".
function Crafting.Plan(chars, options, market, shipped)
    local names = DufforthTweaksHelperProfessions or {}
    local candidates, hidden, hiddenHard, crafters, found = {}, 0, 0, 0, false
    local gear = {}
    for _, n in pairs(names) do gear[n] = true end
    for _, c in ipairs(chars) do
        for p in pairs(c.professions) do if gear[p] then crafters = crafters + 1; break end end
    end
    local Stock = DufforthTweaksHelperCraftingStock
    local have = Stock and Stock.Totals() or {}
    for _, row in ipairs(DufforthTweaksHelperCrafts or {}) do
        local profession = names[row[2]]
        if profession and (options.profession == "" or options.profession == profession) then
            local crafter, others = BestCrafter(chars, row, profession, options)
            if crafter then
                found = true
                local result = Crafting.Evaluate(row, market, shipped)
                if not result.profit and result.value then
                    -- A material with no price at all: no listing, no vendor. Hidden as hard to get; with Show
                    -- everything the profit counts only the priced materials (the tab tags it red).
                    local cost = 0
                    for _, p in ipairs(result.parts) do if p.each then cost = cost + p.each * p.count end end
                    result.cost, result.profit, result.partial = cost, result.value - cost, true
                end
                if result.profit then
                    result.crafter, result.others, result.rank = crafter, others, crafter.rank
                    result.known, result.status = crafter.status == "known", crafter.status
                    result.unverified = crafter.status == "needs recipe" and (not result.learn or result.learn < 0)
                    result.who, result.de, result.need = PickDisenchanter(chars, crafter, result)
                    if Stock then Stock.Assess(result, have, market, shipped) else result.achievable, result.hardParts = true, {} end
                    result.tags = Stock and Stock.Tags(result) or {}
                    if not result.who then hidden = hidden + 1
                    elseif result.achievable or options.showAll then candidates[#candidates + 1] = result
                    else hiddenHard = hiddenHard + 1 end
                end
            end
        end
    end
    local View = DufforthTweaksHelperCraftingView
    View.Sort(candidates, "profit", true)
    local out = {}
    for _, r in ipairs(candidates) do
        if r.profit >= (options.minProfit or 0) and (r.profit > 0 or not options.onlyProfit) then out[#out + 1] = r end
    end
    if #out == 0 and #candidates > 0 then
        out.fallback = true
        for i = 1, math.min(FALLBACK_ROWS, #candidates) do out[i] = candidates[i] end
    end
    View.Sort(out, options.sortKey or "profit", options.sortDesc ~= false)
    out.hidden, out.hiddenHard, out.candidates = hidden, hiddenHard, #candidates
    if #out == 0 then
        if crafters == 0 then out.why = "nochars"
        elseif not found then out.why = "nomatch"
        elseif hiddenHard > 0 then out.why = "hard"
        elseif hidden > 0 then out.why = "bop"
        else out.why = "noprices" end
    end
    return out
end

-- Steps for a filter button: the next (or previous) value in a list, wrapping.
function Crafting.Cycle(list, current, step)
    local at = 1
    for i, v in ipairs(list) do if v == current then at = i end end
    return list[(at - 1 + (step or 1)) % #list + 1]
end

local PROFIT_STEPS = { 0, 5000, 10000, 50000, 100000 }
Crafting.ProfitSteps = PROFIT_STEPS

-- The second line of a row, longest version first (the tab takes the first that fits, then cuts with "..."): the
-- coloured problem tags, who crafts it and who disenchants it.
function Crafting.RowText(r)
    local hex = Crafting.ClassHex
    local prof = DufforthTweaksHelperLocale and DufforthTweaksHelperLocale.Prof and DufforthTweaksHelperLocale.Prof(r.profession) or r.profession
    local c = r.crafter
    local who = hex(c.class) .. c.name .. "|r"
    local skill = c.rank and (" " .. c.rank) or " ?"
    local tags = ""
    for _, t in ipairs(r.tags or {}) do tags = tags .. "|cff" .. t.hex .. t.text .. "|r  " end
    local de
    if r.who == "self" then de = L["itself"]
    elseif r.de then de = hex(r.de.class) .. r.de.name .. "|r " .. r.de.professions.Enchanting
    else de = string.format(L["nobody (skill %d)"], r.need or 0) end
    local dePart = L["DE: "] .. de
    local full = tags .. L["Craft: "] .. who .. " " .. prof .. skill .. "  " .. dePart
    local mid = tags .. L["Craft: "] .. who .. skill .. "  " .. dePart
    local short = tags .. who .. "  " .. de
    return { full, mid, short }
end

-- ---- Remember which recipes you know, while a profession window is open ----
local function SpellFromLink(link)
    return link and tonumber(string.match(link, "enchant:(%d+)") or string.match(link, "spell:(%d+)"))
end

function Crafting.ScanOpenProfession()
    local known = Crafting.Known()
    local profession = GetTradeSkillLine and GetTradeSkillLine()
    local found = 0
    if GetNumTradeSkills and GetTradeSkillInfo then
        for i = 1, GetNumTradeSkills() do
            local _, kind = GetTradeSkillInfo(i)
            if kind ~= "header" and GetTradeSkillRecipeLink then
                local spell = SpellFromLink(GetTradeSkillRecipeLink(i))
                if spell then known.spells[spell] = true; found = found + 1 end
            end
        end
    end
    if found == 0 and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
        for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
            local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(id)
            if not info or info.learned then known.spells[id] = true; found = found + 1 end
        end
        if not profession and C_TradeSkillUI.GetBaseProfessionInfo then
            -- Forever: the open window's profession (C_TradeSkillUI.GetTradeSkillLine does not exist).
            local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
            local name = ok and type(info) == "table" and info.professionName or nil
            if type(name) == "string" and not (issecretvalue and issecretvalue(name)) and name ~= "" then profession = name end
        end
    end
    -- Enchanting uses the older Craft window on Classic clients.
    if found == 0 and GetNumCrafts and (GetCraftRecipeLink or GetCraftItemLink) then
        for i = 1, GetNumCrafts() do
            local _, _, kind = GetCraftInfo(i)
            if kind ~= "header" then
                local spell = SpellFromLink((GetCraftRecipeLink and GetCraftRecipeLink(i)) or GetCraftItemLink(i))
                if spell then known.spells[spell] = true; found = found + 1 end
            end
        end
        if found > 0 and GetCraftDisplaySkillLine then profession = GetCraftDisplaySkillLine() end
    end
    if (not profession or profession == "UNKNOWN") and DufforthTweaksHelperLeveling and DufforthTweaksHelperLeveling.OpenProfessionName then
        profession = DufforthTweaksHelperLeveling.OpenProfessionName() -- Forever doesn't always name the window
    end
    if profession and found > 0 then known.scanned[profession] = true end
    pcall(Crafting.SaveSelf)
    if Crafting.Refresh then Crafting.Refresh() end
    return found
end

local watcher = CreateFrame("Frame")
-- An event this game version doesn't have is an error when registered (Forever has no
-- CRAFT_* events), and it would stop this file before the tab is defined. Try each one.
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED" }) do
    pcall(watcher.RegisterEvent, watcher, event)
end
watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" or event == "SKILL_LINES_CHANGED" then
        pcall(Crafting.SaveSelf) -- every character keeps its professions for the others' lists
        return
    end
    pcall(Crafting.SaveSelf)
    if C_Timer then C_Timer.After(0.2, Crafting.ScanOpenProfession) else Crafting.ScanOpenProfession() end
end)

-- ---- The tab ----
local lines, rows, offset, panelWidth = {}, {}, 0, 500

-- The rows to show: each recipe, then each of its materials under it (user, 2026-11-15: "i dont see the mats needed under
-- each item"). { {result = r} or {part = p, of = r} }.
function Crafting.DisplayRows(results)
    local out = {}
    for _, r in ipairs(results or {}) do
        out[#out + 1] = { result = r }
        for _, p in ipairs(r.parts or {}) do out[#out + 1] = { part = p, of = r } end
    end
    return out
end

-- What a row's Search looks for: the item (one) or the material (the count for one craft).
function Crafting.SearchItem(row)
    if not row then return nil end
    if row.part then return row.part.id, row.part.count end
    if row.result then return row.result.product, 1 end
end

-- "(have 5)": green when it's enough for one craft, red when it's short (user, 2026-11-15).
function Crafting.HaveText(have, need)
    return string.format(L["%s(have %d)|r"], (have or 0) >= (need or 0) and "|cff40ff40" or "|cffff5555", have or 0)
end

-- The recipe in the open profession window ({ available, craft(n) }), or nil.
function Crafting.CraftFor(result)
    local lv = DufforthTweaksHelperLeveling
    if not (result and lv and lv.FindOpenRecipe) then return nil end
    local ok, found = pcall(lv.FindOpenRecipe, result.spell, result.name)
    return ok and found or nil
end
