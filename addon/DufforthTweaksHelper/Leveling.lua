-- Leveling tab: the cheapest way to level a profession from your skill to your current cap.
--
-- For every skill point it picks the recipe with the lowest expected cost per point:
--   (materials - what you get back selling what you made: a vendor, or fast auction sales only) / chance of a skill point
-- plus, the first time a recipe you don't know is used, what learning it costs (trainer fee,
-- or the recipe item from a vendor or the auction house), spread over the points it can give.
-- Skill-up chance uses the game's colors: orange 100%, yellow and green
-- (gray - skill) / (gray - yellow), gray none.
--
-- Recipes and skill colors come from the game data (LevelingData.lua), prices from the
-- download (Prices.lua; vendor materials always at the vendor's price), and trainers and
-- recipe vendors from Classic data (CMaNGOS), so their places are estimates.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = {}
DufforthTweaksHelperLeveling = Leveling
local Lv = {}
DufforthTweaksHelperLeveling._ = Lv -- private pieces shared by this module's files

Lv.SPELL, Lv.PROF, Lv.LEARN, Lv.YELLOW, Lv.GRAY, Lv.PRODUCT, Lv.COUNT, Lv.SELL, Lv.NAME, Lv.HOW, Lv.RECIPE_ITEM, Lv.MATS = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12
local CUT = 0.95
local CHANGE_POINTS = 10 -- changing recipes is only worth about this many points' materials saved (measured on every profession)
-- Staying with a recipe is the default (user, 2026-12-06: "if there is a recipe good enough to craft more times why i should
-- be changing?"): a new recipe must cost this much less than its own span, plus a flat floor, to be worth the change.
local SWITCH_PCT = 0.10
local SWITCH_FLOOR = 100 -- copper (1 silver)
Leveling.SWITCH_PCT, Leveling.SWITCH_FLOOR = SWITCH_PCT, SWITCH_FLOOR
-- The auction house only counts as resale when the craft really profits: the net price must beat the materials by this.
local MIN_PROFIT = 0.15
Lv.ROW_HEIGHT, Lv.VISIBLE_ROWS = 32, 8
local CAPS = { 75, 150, 225, 300 }
Lv.RANK_NAMES = { [75] = L["Journeyman"], [150] = L["Expert"], [225] = L["Artisan"] }

function Lv.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local l = DufforthTweaksHelperDB.leveling or {}
    DufforthTweaksHelperDB.leveling = l
    if l.unlearned == nil then l.unlearned = true end
    if l.resale == nil then l.resale = true end
    if l.openWithProfession == nil then l.openWithProfession = true end
    return l
end
Leveling.Options = Lv.DB

function Lv.Professions()
    return DufforthTweaksHelperProfessions or {}
end

-- ---- Pure logic (tested in tests/addon/leveling_sim.py) ----

function Leveling.Green(recipe)
    return math.floor((recipe[Lv.YELLOW] + recipe[Lv.GRAY]) / 2)
end

-- Chance that one craft at this skill gives a point.
function Leveling.Chance(recipe, skill)
    if skill < recipe[Lv.LEARN] or skill >= recipe[Lv.GRAY] then return 0 end
    if skill < recipe[Lv.YELLOW] then return 1 end
    return (recipe[Lv.GRAY] - skill) / (recipe[Lv.GRAY] - recipe[Lv.YELLOW])
end

function Leveling.Color(recipe, skill)
    if skill >= recipe[Lv.GRAY] then return "gray" end
    if skill >= Leveling.Green(recipe) then return "green" end
    if skill >= recipe[Lv.YELLOW] then return "yellow" end
    return "orange"
end

-- Materials for one craft: total cost (nil if any has no price) and the parts.
function Leveling.MaterialsCost(recipe, prices)
    local cost, parts, mats = 0, {}, recipe[Lv.MATS]
    for i = 1, #mats, 2 do
        local each, source = DufforthTweaksHelperCrafting.MaterialCost(mats[i], prices)
        parts[#parts + 1] = { id = mats[i], count = mats[i + 1], each = each, source = source }
        if each and cost then cost = cost + each * mats[i + 1] else cost = nil end
    end
    return cost, parts
end

-- Crafts with a cooldown (the transmutes, Mooncloth): the cooldown is worth more than a skill point, so they're
-- never a leveling step or the way to make a material (user, 2026-11-29).
local MOONCLOTH = 18560
function Leveling.HasCooldown(recipe)
    return recipe[Lv.SPELL] == MOONCLOTH or string.find(recipe[Lv.NAME] or "", "^Transmute") ~= nil
end

-- A recipe of this profession that makes this item, one you can use at this skill: { count, {mat, n, ...}, name }.
-- Falls back to the crafted materials list (Light Leather, Bolt of Linen Cloth...). nil when you can't make it.
function Leveling.MakerOf(item, professionIndex, skill)
    local best
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[Lv.PRODUCT] == item and r[Lv.PROF] == professionIndex and r[Lv.LEARN] <= (skill or 300) and r[Lv.HOW] ~= "?"
            and not Leveling.HasCooldown(r) and (not best or r[Lv.LEARN] < best[Lv.LEARN]) then
            best = r
        end
    end
    if best then return { count = best[Lv.COUNT] or 1, mats = best[Lv.MATS], name = best[Lv.NAME] } end
    local craft = (DufforthTweaksHelperMaterialCrafts or {})[item]
    if craft then return { count = craft[1] or 1, mats = craft[2] } end
    return nil
end

-- Fold a step's materials (open by default) or open a material's own materials (folded by default).
function Leveling.ToggleFold(row)
    if not (row and row.foldKey) then return end
    local db = Lv.DB()
    if row.nestFold then
        db.openNested = db.openNested or {}
        db.openNested[row.foldKey] = (not db.openNested[row.foldKey]) or nil
    else
        db.foldSteps = db.foldSteps or {}
        db.foldSteps[row.foldKey] = (not db.foldSteps[row.foldKey]) or nil
    end
    Leveling.Refresh()
end

-- The materials to make `missing` of an item yourself: { {id, count (per item made), need}, ... } or nil.
function Leveling.NestedMaterials(item, missing, professionIndex, skill)
    if missing <= 0 then return nil end
    local maker = Leveling.MakerOf(item, professionIndex, skill)
    if not maker then return nil end
    local crafts = math.ceil(missing / math.max(1, maker.count))
    local out = {}
    for i = 1, #maker.mats, 2 do
        out[#out + 1] = { id = maker.mats[i], per = maker.mats[i + 1], need = maker.mats[i + 1] * crafts, crafts = crafts }
    end
    return out
end

-- Selling what you make, without gambling (user, 2026-11-29: "only choose to craft items that will be sold almost
-- inmediatly"): a vendor buys at once. The auction house counts only for items that sell in numbers, and only up to
-- about a day of their sales; the rest of what you make counts at the vendor's price.
local SPEND_WEIGHT = 0.25 -- how much the gold paid up front counts beside the gold never coming back
-- A green recipe is used while a point still comes at least 1 craft in 8 (0.12), and only when the whole route comes out
-- cheaper with it (user, 2026-11-29: "use green gear if is very cheap", "reach max level without loosing gold").
local GREEN_CHANCE = 0.12
-- Speed (user, 2026-12-06: "green gear that will take a lot of time to reach 5 or 10 points avoid that ... speed up and avoid
-- gold lose"): crafting seconds cost gold in the plan, and a green point may not take more than this many seconds.
local SECOND_VALUE = 2 -- copper per second of crafting
local GREEN_MAX_SECONDS = 20 -- cast time / chance of a point, for a green recipe (orange and yellow are never held back)
Leveling.SECOND_VALUE, Leveling.GREEN_MAX_SECONDS = SECOND_VALUE, GREEN_MAX_SECONDS
local CITY_PREFER = 0.15 -- an auction-house recipe must be this much cheaper to beat a capital trainer's (user, 2026-11-29)
-- Sold in seven days: below this, "it sells" isn't a promise (the Disenchant tab's MIN_AH_SALES_PER_WEEK, as the Money tab)
local MIN_SOLD = (DufforthTweaksHelperDE and DufforthTweaksHelperDE.MIN_AH_SALES_PER_WEEK) or 20

-- Units of an item the auction house takes in about a day; 0 when it isn't a fast seller or nothing says.
function Leveling.DailySales(item, sold)
    local week = sold and sold[item] and sold[item][1] or 0
    return week >= MIN_SOLD and math.floor(week / 7) or 0
end

-- What disenchanting one crafted item gives, after the auction cut: for gear your enchanter can take (your DE alt:
-- not what binds when picked up). 0 for anything that can't be disenchanted. (user, 2026-11-29: "i have a DE alt")
local craftRows
function Leveling.DisenchantValue(recipe, prices)
    local DE = DufforthTweaksHelperDE
    if not (DE and DE.ValueFor) or (DufforthTweaksHelperBoP or {})[recipe[Lv.PRODUCT]] then return 0 end
    if not craftRows then
        craftRows = {}
        for _, row in ipairs(DufforthTweaksHelperCrafts or {}) do craftRows[row[1]] = row end
    end
    local row = craftRows[recipe[Lv.SPELL]]
    if not row then return 0 end
    local shipped = { m = setmetatable({}, { __index = function(_, id) return prices[id] or nil end }) }
    local ok, value = pcall(DE.ValueFor, { id = row[4], quality = row[6], level = row[7], classID = row[8] }, "m", shipped)
    return ok and value and value * CUT or 0
end

-- One unit of the product: the vendor's price, the auction price after the cut when that pays more and sells fast
-- (else nil), and how many a day it takes.
-- unitCost (optional): the materials for one unit; the auction house then counts only when it beats it by MIN_PROFIT
-- (user, 2026-12-06: "only craft profitable if they are way good to be selled way faster and the profit is good").
function Leveling.Sale(recipe, prices, sold, unitCost)
    local vendor = recipe[Lv.SELL] or 0
    local ah = prices[recipe[Lv.PRODUCT]]
    local daily = Leveling.DailySales(recipe[Lv.PRODUCT], sold)
    local usual = daily > 0 and sold[recipe[Lv.PRODUCT]][2]
    if ah and usual and usual > 0 then ah = math.min(ah, usual) end -- a spike above the usual price isn't promised
    local later, quota, how = nil, 0, nil
    local profitable = not unitCost or (ah and ah * CUT >= unitCost * (1 + MIN_PROFIT))
    if ah and daily > 0 and ah * CUT > vendor and profitable then later, quota, how = ah * CUT, daily, "auction" end
    -- Dusts, essences and shards sell in numbers, so disenchanting has no daily limit here.
    local de = Leveling.DisenchantValue(recipe, prices)
    if de > vendor and de > (later or 0) then later, quota, how = de, math.huge, "disenchant" end
    return vendor, later, quota, how
end

local function NPC(index)
    return (DufforthTweaksHelperLevelNPCs or {})[index]
end

-- Places that teach or sell a recipe, your side's first: { {npc, cost, extra}, ... }.
-- The capital cities: trainers there come first (the user's choice), since you pass them most.
Lv.CITIES = { ["Stormwind City"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
    ["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Undercity"] = true }
Leveling.CITIES = Lv.CITIES

local function Places(list, side, cityFirst)
    local out = {}
    for i = 1, #(list or {}), 3 do
        local npc = NPC(list[i])
        if npc and (npc[3] == "" or npc[3] == side or not side) then
            out[#out + 1] = { npc = npc, cost = list[i + 1], extra = list[i + 2] }
        end
    end
    table.sort(out, function(a, b)
        local ca, cb = Lv.CITIES[a.npc[4]] and 1 or 0, Lv.CITIES[b.npc[4]] and 1 or 0
        if cityFirst and ca ~= cb then return ca > cb end
        if a.cost ~= b.cost then return a.cost < b.cost end
        if ca ~= cb then return ca > cb end
        return a.npc[1] < b.npc[1]
    end)
    return out
end
Leveling.Places = Places

-- Is one of these places in a capital city?
function Leveling.InCapital(places)
    for _, p in ipairs(places or {}) do
        if Lv.CITIES[p.npc[4]] then return true end
    end
    return false
end

-- How you'd get a recipe and what it costs: cost (nil = can't plan on it), kind, places.
-- kind: known, starter, trainer, vendor, auction.
function Leveling.Acquire(recipe, known, side, prices)
    local spell, how = recipe[Lv.SPELL], recipe[Lv.HOW]
    if known and known.spells[spell] then return 0, "known" end
    if how == "s" then return 0, "starter" end
    if how == "t" then
        local trainers = Places((DufforthTweaksHelperLevelTrainers or {})[spell], side, true)
        if #trainers == 0 and (DufforthTweaksHelperLevelTrainers or {})[spell] then return nil end -- other faction only
        return trainers[1] and trainers[1].cost or 0, "trainer", trainers
    end
    local item = recipe[Lv.RECIPE_ITEM]
    if item and item > 0 then
        local vendors = Places((DufforthTweaksHelperLevelVendors or {})[item], side)
        local ah = prices[item]
        if ah then return ah, "auction", vendors end -- bought where you are: no trip to a vendor
        if vendors[1] then return vendors[1].cost, "vendor", vendors end
    end
    return nil
end

-- The cheapest plan from `skill` to `target` for one profession.
-- options: unlearned (include recipes you don't know), resale (count selling what you make).
-- Returns { steps = {...}, crafts, materials, learning, resale, total, stoppedAt, reached }.
-- One recipe as a plan candidate (how you'd get it, its materials and what its product sells for), or nil when the
-- plan can't use it: no way to get it without travel, or a material with no price.
local function Candidate(recipe, known, options, prices, side, sold)
    if Leveling.HasCooldown(recipe) or (known and known.skip and known.skip[recipe[Lv.SPELL]]) then return nil end
    local acquire, kind, places = Leveling.Acquire(recipe, known, side, prices)
    -- Never a trainer or vendor trip (user, 2026-11-29: "DO NOT MAKE ME TRAVEL ANYMORE"): what you know, or a
    -- recipe item listed on the auction house.
    local allowed = acquire ~= nil and (kind == "known" or kind == "starter" or (options.unlearned and (kind == "auction" or options.travel or (options.visit and options.visit[recipe[Lv.SPELL]])
            -- A capital city's trainer is worth going to (user, 2026-11-29: "allways prioritize recipes of
            -- trainers from main citys"); no other trainer or vendor trips.
            or (kind == "trainer" and Leveling.InCapital(places)))))
    local cost, parts = Leveling.MaterialsCost(recipe, prices)
    if not (allowed and cost) then return nil end
    local vendor, ah, daily, how = Leveling.Sale(recipe, prices, sold, cost / math.max(1, recipe[Lv.COUNT] or 1))
    return { recipe = recipe, acquire = acquire, kind = kind, places = places, parts = parts,
        materials = cost, vendor = vendor, ah = ah, daily = daily, sale = how,
        cast = (Leveling.CastTime(recipe)) }
end

-- Every recipe that still gives points between `skill` and `target`.
function Leveling.Candidates(professionIndex, skill, target, known, options, prices, side, sold)
    local candidates = {}
    for _, recipe in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if recipe[Lv.PROF] == professionIndex and recipe[Lv.GRAY] > skill and recipe[Lv.LEARN] < target then
            local c = Candidate(recipe, known, options, prices, side, sold)
            if c then candidates[#candidates + 1] = c end
        end
    end
    return candidates
end
Leveling.Candidate = Candidate

-- What `units` of a candidate's product bring back now, and how many of them at the auction house.
-- demand (optional): units of this product that later steps would otherwise buy, { units, each }. Those units are worth what
-- they save (user, 2026-12-06: "light leather ... a -9 copper loss and that gives me leatherworking level ... i will use it in
-- the next recipes"), not a vendor's or the auction's price. Used when choosing the route; Finish counts the real saving.
local function BackOf(options, listed, c, units, demand)
    local use, saved = demand and demand[c.recipe[Lv.PRODUCT]], 0
    if use then
        local n = math.min(units, use.units)
        saved, units = n * use.each, units - n
    end
    if not options.resale then return saved, 0 end
    local atAH = c.ah and math.min(units, math.max(0, c.daily - (listed[c.recipe[Lv.PRODUCT]] or 0))) or 0
    return saved + atAH * (c.ah or 0) + (units - atAH) * c.vendor, atAH
end

local function PlanOnce(professionIndex, skill, target, known, options, prices, side, sold, demand)
    prices = prices or {}
    local candidates = Leveling.Candidates(professionIndex, skill, target, known, options, prices, side, sold)

    local plan = { steps = {}, crafts = 0, materials = 0, learning = 0, resale = 0, total = 0, reached = skill }
    local learned, listed = {}, {} -- recipes already paid for; units of each product counted at the auction house
    local function Back(c, units) return BackOf(options, listed, c, units, demand) end
    -- What `crafts` of a recipe weigh when choosing (user, 2026-11-29: "the goal is reach max level without loosing
    -- gold", "not a money making leveling guide"): the gold that never comes back (vendor, fast auction sales or
    -- disenchanting; profit beyond your money back doesn't count) plus a quarter of what you pay up front.
    local function Purse(c, crafts)
        local mats = crafts * c.materials
        return math.max(0, mats - Back(c, crafts * c.recipe[Lv.COUNT])) + SPEND_WEIGHT * mats
    end
    -- Learning a recipe is paid once.
    local function Learning(c)
        return learned[c] and 0 or c.acquire
    end
    -- The whole route at once (user, 2026-11-29: "fix the guide"): the cheapest way to the target counting every
    -- recipe change, so a short stretch is used when it saves more than a change is worth. Picking one recipe at a
    -- time missed those.
    local cheapest = {} -- per level: the cheapest orange or yellow point, in materials
    for at = skill, target - 1 do
        for _, c in ipairs(candidates) do
            local r = c.recipe
            if r[Lv.LEARN] <= at and at < Leveling.Green(r) then
                local per = c.materials / Leveling.Chance(r, at)
                if not cheapest[at] or per < cheapest[at] then cheapest[at] = per end
            end
        end
    end
    -- best[level]: the cheapest known way from your skill to `level`. any: green is allowed whenever it gives points,
    -- only from a level where nothing orange, yellow or cheap green does.
    local best = { [skill] = { cost = 0 } }
    local function Extend(from, c, any)
        local r, crafts = c.recipe, 0
        local change = CHANGE_POINTS * (cheapest[from] or c.materials)
        local moved = false
        for at = from, target - 1 do
            local chance = r[Lv.LEARN] <= at and Leveling.Chance(r, at) or 0
            local slowGreen = at >= Leveling.Green(r) and c.cast / chance > GREEN_MAX_SECONDS
            if chance <= 0 or not (any or at < Leveling.Green(r) or (chance >= GREEN_CHANCE and not slowGreen)) then break end
            crafts = crafts + 1 / chance
            local weigh = c.kind == "auction" and 1 + CITY_PREFER or 1
            local seg = (Purse(c, crafts) + Learning(c)) * weigh + crafts * c.cast * SECOND_VALUE
            local cost = best[from].cost + seg + (from > skill and change + seg * SWITCH_PCT + SWITCH_FLOOR or 0)
            local there = best[at + 1]
            if not there or cost < there.cost - 1e-6 then
                best[at + 1] = { cost = cost, from = from, c = c, crafts = crafts }
            end
            moved = true
        end
        return moved
    end
    local top = skill
    for from = skill, target - 1 do
        if best[from] then
            local moved = false
            for _, c in ipairs(candidates) do moved = Extend(from, c, false) or moved end
            if not moved then for _, c in ipairs(candidates) do Extend(from, c, true) end end
        end
        if best[from + 1] then top = from + 1 end
    end
    if top < target then plan.stoppedAt = top end
    local runs, at = {}, top
    while at > skill do
        local b = best[at]
        table.insert(runs, 1, { c = b.c, from = b.from, to = at, crafts = b.crafts })
        at = b.from
    end
    return Leveling.Finish(plan, runs, { options = options, prices = prices, sold = sold, prof = professionIndex, known = known, side = side })
end

-- What to do with one step's product (user, 2026-12-06: "IDK if is better to be sell on AH VENDOR OR DE ... i need to
-- know if that item will be sold fast ... how many time ppl posted and was sold in the current week"): the three
-- ways side by side, with this week's auction sales, so the advice can be checked.
function Leveling.SellAdvice(recipe, prices, sold, units)
    local item = recipe[Lv.PRODUCT]
    local listed = prices[item]
    local row = sold and sold[item]
    local week, usual = row and row[1] or 0, row and row[2] or 0
    if listed and usual > 0 then listed = math.min(listed, usual) end
    local vendor, de = recipe[Lv.SELL] or 0, Leveling.DisenchantValue(recipe, prices)
    local fast = week >= MIN_SOLD
    local ahNet = listed and listed * CUT or 0
    local best, value = "vendor", vendor
    if fast and ahNet > value then best, value = "auction", ahNet end
    if de > value then best, value = "disenchant", de end
    local perDay = week / 7
    return { best = best, value = value, vendor = vendor, ah = listed, ahNet = ahNet, de = de, week = week, usual = usual,
        perDay = perDay, units = units, days = perDay > 0 and units / perDay or nil, fast = fast }
end

-- The best recipe of this profession that makes `item`, as a candidate (nil when you can't use one).
local function MakerCandidate(item, ctx)
    local best
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[Lv.PRODUCT] == item and r[Lv.PROF] == ctx.prof and r[Lv.HOW] ~= "?" and not Leveling.HasCooldown(r)
            and (not best or r[Lv.LEARN] < best[Lv.LEARN]) then best = r end
    end
    return best and Candidate(best, ctx.known, ctx.options, ctx.prices, ctx.side, ctx.sold) or nil
end

-- What a plan buys at the auction house that you could make with this profession: { [item] = { units, each } }.
local function Demand(plan, ctx)
    local demand = {}
    for _, s in ipairs(plan.steps) do
        if not s.prerequisite then
            for _, part in ipairs(s.candidate.parts) do
                if part.source == "auction" and part.each and part.each > 0 and part.id ~= s.recipe[Lv.PRODUCT] then
                    local d = demand[part.id]
                    if d then d.units = d.units + part.count * s.crafts
                    elseif MakerCandidate(part.id, ctx) then demand[part.id] = { units = part.count * s.crafts, each = part.each } end
                end
            end
        end
    end
    return demand
end

-- The cheapest plan; then once more counting what the route buys at the auction house that a cheap, quick step can make
-- on the way (Light Leather early, used by the recipes after it). The second plan stands only when it costs less.
function Leveling.Plan(professionIndex, skill, target, known, options, prices, side, sold)
    local plan = PlanOnce(professionIndex, skill, target, known, options, prices, side, sold)
    local ctx = { options = options, prices = prices or {}, sold = sold, prof = professionIndex, known = known, side = side }
    local demand = Demand(plan, ctx)
    if next(demand) then
        local second = PlanOnce(professionIndex, skill, target, known, options, prices, side, sold, demand)
        if second.reached >= plan.reached and second.total < plan.total - 1e-6 then return second end
    end
    return plan
end

-- A material you can make yourself cheaper than the auction house sells it (a glove for a glove): the plan crafts it
-- first, as its own step (user, 2026-12-06: "why id didnt make me craft the fine leather gloves before to use it in
-- further steps"). The step then buys the maker's materials instead of the made item.
local MAKE_MARGIN = 0.9 -- only when it saves at least a tenth
-- When to make a material yourself (user, 2026-12-06: "craft until the craft is gray, green only if take less than 5 sec ...
-- gray items if the saving is alot ... i will have more gold in return, not only savings").
local GREEN_MAX_CAST = 5 -- seconds: a green craft slower than this is bought instead
local GRAY_SAVE_PCT = 0.30 -- gray: crafting must cost at least this share less than buying ...
local GRAY_SAVE_MIN = 10000 -- ... and save at least this much in total (1 gold)
local GRAY_SURPLUS_MIN = 1000 -- gray: or the surplus sells fast and the pocket gains at least this much (10 silver)
local DEFAULT_CAST = 3 -- seconds, when the game doesn't say (unverified)
Leveling.GREEN_MAX_CAST, Leveling.GRAY_SAVE_PCT, Leveling.GRAY_SAVE_MIN, Leveling.GRAY_SURPLUS_MIN = GREEN_MAX_CAST, GRAY_SAVE_PCT, GRAY_SAVE_MIN, GRAY_SURPLUS_MIN

-- Seconds one craft of a recipe takes, from the spell's cast time; DEFAULT_CAST (second value false = unverified) when unknown.
function Leveling.CastTime(recipe)
    local spell, ms = recipe[Lv.SPELL], nil
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spell)
        ms = info and info.castTime
    elseif GetSpellInfo then
        ms = select(7, GetSpellInfo(spell))
    end
    if ms and ms > 0 then return ms / 1000, true end
    return DEFAULT_CAST, false
end

-- Make an intermediate or buy it? Returns { craft, why, color, saving, cast, crafts, seconds, surplus }.
-- why: skill (orange/yellow), cast (green too slow), small (saving too small), big (grey, big saving), surplus (grey, fast sale).
function Leveling.CraftOrBuy(mc, skill, units, each, learning)
    local r = mc.recipe
    local count = math.max(1, r[Lv.COUNT] or 1)
    local crafts = math.ceil(units / count)
    local buyCost, craftCost = each * units, crafts * mc.materials + learning
    local saving, color = buyCost - craftCost, Leveling.Color(r, skill)
    local cast, castKnown = Leveling.CastTime(r)
    local d = { color = color, saving = saving, cast = cast, castKnown = castKnown, crafts = crafts, seconds = crafts * cast,
        surplus = crafts * count - units, craft = false }
    if color == "orange" or color == "yellow" then
        d.craft, d.why = saving >= 0, saving >= 0 and "skill" or "small"
    elseif color == "green" then
        if cast >= GREEN_MAX_CAST then d.why = "cast"
        else d.craft, d.why = craftCost < buyCost * MAKE_MARGIN, craftCost < buyCost * MAKE_MARGIN and "green" or "small" end
    elseif saving >= GRAY_SAVE_PCT * buyCost and saving >= GRAY_SAVE_MIN then
        d.craft, d.why = true, "big"
    elseif d.surplus > 0 and mc.ah and saving + d.surplus * mc.ah >= GRAY_SURPLUS_MIN then
        d.craft, d.why = true, "surplus"
    else
        d.why = "small"
    end
    return d
end

local function AddPrerequisites(plan, ctx, learned)
    local steps = {}
    for _, s in ipairs(plan.steps) do
        for _, part in ipairs(s.candidate.parts) do
            local units = part.count * s.crafts
            if part.source == "auction" and part.each and units > 0 and not (s.supplied and s.supplied[part.id]) then
                local mc = MakerCandidate(part.id, ctx)
                if mc and mc.recipe ~= s.recipe and mc.recipe[Lv.LEARN] <= s.from then
                    local learning = learned[mc] and 0 or mc.acquire
                    local decision = Leveling.CraftOrBuy(mc, s.from, units, part.each, learning)
                    local crafts = decision.crafts
                    s.buy = s.buy or {}
                    if not decision.craft then s.buy[part.id] = decision end
                    if decision.craft then
                        learned[mc] = true
                        local pre = { candidate = mc, recipe = mc.recipe, from = s.from, to = s.from, crafts = crafts, learning = learning,
                            color = Leveling.Color(mc.recipe, s.from), chance = Leveling.Chance(mc.recipe, s.from),
                            prerequisite = true, forStep = s, units = units, item = part.id, back = 0, atAH = 0, decision = decision }
                        -- Skill points this subcraft gives (user, 2026-12-06: "the points i will receive crafting it"): crafts x the
                        -- chance of a point at the skill it starts, never past its gray point.
                        pre.points = math.min(crafts * pre.chance, math.max(0, mc.recipe[Lv.GRAY] - s.from))
                        pre.materials = crafts * mc.materials
                        pre.cost = pre.materials + learning
                        steps[#steps + 1] = pre
                        s.made = s.made or {}
                        s.made[part.id] = pre
                        s.materials = s.materials - part.each * units
                    end
                end
            end
        end
        steps[#steps + 1] = s
    end
    plan.steps = steps
end

-- Net cost of doing the whole span [from, to) with one candidate: { cost, crafts }, nil when a point in it can't be had.
-- owned: the recipe is already paid for (no learning cost).
function Leveling.SpanCost(c, from, to, options, owned)
    local r, crafts = c.recipe, 0
    for at = from, to - 1 do
        local chance = r[Lv.LEARN] <= at and Leveling.Chance(r, at) or 0
        if chance <= 0 then return nil end
        crafts = crafts + 1 / chance
    end
    local mats = crafts * c.materials
    local back = BackOf(options, {}, c, crafts * (r[Lv.COUNT] or 1))
    return { cost = mats - back + (owned and 0 or c.acquire), crafts = crafts }
end

-- Why a step was picked (user, 2026-12-06: "show why it was picked"): its cost per skill point, expected crafts and
-- skill range, why it ends, and when a switch was skipped, the best other recipe and how little it would save.
function Leveling.Why(s, plan, ctx)
    local points = math.max(1, s.to - s.from)
    local net = s.materials - s.back + s.learning
    s.why = { perPoint = net / points, points = points, crafts = s.crafts, from = s.from, to = s.to,
        ends = s.to >= s.recipe[Lv.GRAY] and "gray" or "cheaper" }
    local best
    for _, c in ipairs(Leveling.Candidates(ctx.prof, s.from, s.to, ctx.known, ctx.options, ctx.prices, ctx.side, ctx.sold)) do
        if c.recipe ~= s.recipe then
            -- the stretch of this step the other recipe could have taken over (from where it opens)
            local start = math.max(s.from, c.recipe[Lv.LEARN])
            local alt = start < s.to and Leveling.SpanCost(c, start, s.to, ctx.options)
            local own = alt and Leveling.SpanCost(s.candidate, start, s.to, ctx.options, true)
            local gain = alt and own and own.cost - alt.cost
            if gain and (not best or gain > best.saving) then best = { saving = gain, recipe = c.recipe } end
        end
    end
    local saving = best and best.saving
    if saving and saving > 0 and saving <= net * SWITCH_PCT + SWITCH_FLOOR + CHANGE_POINTS * s.candidate.materials then
        s.why.kept = { name = best.recipe[Lv.NAME], saving = math.floor(saving) }
    end
end

-- Turns chosen runs ({ c = candidate, from, to, crafts }) into the plan's steps and totals.
-- ctx: options, prices, sold, prof, known, side.
function Leveling.Finish(plan, runs, ctx)
    local options, prices, sold = ctx.options, ctx.prices, ctx.sold
    local learned, listed = {}, {} -- recipes already paid for; units of each product counted at the auction house
    local step
    for _, run in ipairs(runs) do
        local c = run.c
        if not step or step.candidate ~= c then
            step = { candidate = c, recipe = c.recipe, from = run.from, to = run.from, crafts = 0, learning = 0,
                color = Leveling.Color(c.recipe, run.from), chance = Leveling.Chance(c.recipe, run.from) }
            plan.steps[#plan.steps + 1] = step
            if not learned[c] then
                learned[c] = true
                step.learning = c.acquire
            end
        end
        step.to, step.crafts, plan.reached = run.to, step.crafts + run.crafts, run.to
    end
    -- What an earlier step makes and a later one uses isn't bought: the later step's materials drop by its price and the
    -- units are not sold (user, 2026-12-06).
    local stock = {} -- item -> { units, step } made so far and not yet used
    for _, s in ipairs(plan.steps) do
        s.crafts = math.ceil(s.crafts - 0.01)
        s.materials = s.crafts * s.candidate.materials
        for _, part in ipairs(s.candidate.parts) do
            local have = stock[part.id]
            if have and have.units > 0 and part.each then
                local take = math.min(have.units, part.count * s.crafts)
                have.units = have.units - take
                have.step.given = (have.step.given or 0) + take
                s.supplied = s.supplied or {}
                s.supplied[part.id] = take
                s.made = s.made or {}
                s.made[part.id] = have.step
                s.materials = s.materials - take * part.each
            end
        end
        local prod = s.recipe[Lv.PRODUCT]
        if not (stock[prod] and stock[prod].step == s) then
            stock[prod] = { units = (stock[prod] and stock[prod].units or 0) + s.crafts * s.recipe[Lv.COUNT], step = s }
        end
    end
    for _, s in ipairs(plan.steps) do
        local units = s.crafts * s.recipe[Lv.COUNT] - (s.given or 0)
        local back, atAH = BackOf(options, listed, s.candidate, units)
        s.back, s.atAH = math.floor(back), math.floor(atAH)
        s.sell = s.recipe[Lv.PRODUCT] > 0 and Leveling.SellAdvice(s.recipe, prices, sold, units) or nil
        listed[s.recipe[Lv.PRODUCT]] = (listed[s.recipe[Lv.PRODUCT]] or 0) + s.atAH
    end
    for _, s in ipairs(plan.steps) do Leveling.Why(s, plan, ctx) end
    AddPrerequisites(plan, ctx, learned)
    plan.seconds, plan.bonusPoints = 0, 0
    for _, s in ipairs(plan.steps) do
        plan.bonusPoints = plan.bonusPoints + (s.points or 0)
        s.cast = Leveling.CastTime(s.recipe)
        s.seconds = s.crafts * s.cast
        plan.seconds = plan.seconds + s.seconds
        s.cost = s.materials - s.back + s.learning
        plan.crafts = plan.crafts + s.crafts
        plan.materials = plan.materials + s.materials
        plan.resale = plan.resale + s.back
        plan.learning = plan.learning + s.learning
    end
    plan.total = plan.materials - plan.resale + plan.learning
    return plan
end

-- ---- A plan you can count on (user, 2026-12-06: "the recomended changes so it seems does not plan properly ... i
-- already bought stay on my inventory ... do not delete what was the initial plan") ----
-- The first plan for a profession and target is kept, per character. Later visits rebuild its steps from the saved list
-- (prices and what you know update, the recipes don't change) until you reach the target or ask for a new plan.

-- What to keep of a plan: its recipes and skill ranges, not its prices.
function Leveling.LockOf(plan, start, target, sig)
    local lock = { start = start, target = target, sig = sig, steps = {}, stoppedAt = plan.stoppedAt }
    for _, s in ipairs(plan.steps) do
        if not s.prerequisite then lock.steps[#lock.steps + 1] = { spell = s.recipe[Lv.SPELL], from = s.from, to = s.to } end
    end
    return lock
end

-- The saved plan from `skill` to `target`, or nil when one of its recipes can't be planned on any more (a price is
-- gone, a recipe was taken out): the caller then makes a new plan.
function Leveling.PlanLocked(professionIndex, skill, target, lock, known, options, prices, side, sold, lenient)
    prices = prices or {}
    local bySpell = {}
    for _, step in ipairs(lock.steps) do
        if step.to > skill and step.from < target then bySpell[step.spell] = true end
    end
    local candidates = {}
    for _, recipe in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if bySpell[recipe[Lv.SPELL]] and recipe[Lv.PROF] == professionIndex then
            local c = Candidate(recipe, known, options, prices, side, sold)
            if not c and not lenient then return nil end
            candidates[recipe[Lv.SPELL]] = c
        end
    end
    local plan = { steps = {}, crafts = 0, materials = 0, learning = 0, resale = 0, total = 0, reached = skill, broken = {} }
    local runs = {}
    for _, step in ipairs(lock.steps) do
        local from, to = math.max(step.from, skill), math.min(step.to, target)
        if to > from then
            local c = candidates[step.spell]
            if not c and not lenient then return nil end
            if c then
                -- A recipe that already turned gray gives nothing: its step is over and the next one starts (user, 2026-12-06).
                if from < c.recipe[Lv.GRAY] then
                    local crafts = 0
                    for at = from, to - 1 do crafts = crafts + 1 / math.max(0.05, Leveling.Chance(c.recipe, at)) end
                    runs[#runs + 1] = { c = c, from = from, to = to, crafts = crafts }
                end
            else
                for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
                    if r[Lv.SPELL] == step.spell then plan.broken[#plan.broken + 1] = r[Lv.NAME] end
                end
            end
        end
    end
    -- The first step starts where your skill is, so a gray step in front leaves no gap.
    local first = runs[1]
    if first and first.from > skill and first.c.recipe[Lv.LEARN] <= skill and skill < first.c.recipe[Lv.GRAY] then
        first.from, first.crafts = skill, 0
        for at = skill, first.to - 1 do first.crafts = first.crafts + 1 / math.max(0.05, Leveling.Chance(first.c.recipe, at)) end
    end
    if lock.stoppedAt and lock.stoppedAt < target then plan.stoppedAt = lock.stoppedAt end
    local broken = plan.broken
    plan = Leveling.Finish(plan, runs, { options = options, prices = prices, sold = sold, prof = professionIndex, known = known, side = side })
    plan.broken = broken
    return plan
end

-- Everything to buy for a plan: { {id, count, each, source}, ... }, most expensive first.
function Leveling.ShoppingList(plan)
    local totals, order = {}, {}
    for _, s in ipairs(plan.steps) do
        for _, part in ipairs(s.candidate.parts) do
            local made = s.made and s.made[part.id] and not (s.supplied and s.supplied[part.id])
            if not made and part.count * s.crafts - (s.supplied and s.supplied[part.id] or 0) > 0 then -- made in an earlier step: not bought
                local t = totals[part.id]
                if not t then
                    t = { id = part.id, count = 0, each = part.each, source = part.source }
                    totals[part.id] = t
                    order[#order + 1] = t
                end
                t.count = t.count + part.count * s.crafts - (s.supplied and s.supplied[part.id] or 0)
            end
        end
    end
    table.sort(order, function(a, b) return (a.each or 0) * a.count > (b.each or 0) * b.count end)
    return order
end
