-- Leveling (Professions tab): the plan you keep, what you did, and what to do once the profession is full.
--
-- user, 2026-12-06: "it is good to have recomendations but do not delete what was the initial plan" and "when i finished
-- my profesion keep showing what i did to level up or at least allow me to see the recomendation for profit recipes or
-- crafting, include a button to craft all the cooldowns".

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

-- ---- A plan you can count on ----
-- The first plan for a profession and target is kept per character. Later visits rebuild its steps from the saved
-- list: prices and what you know update, the recipes don't change, until the target is reached or you ask for a new plan.

local function Signature(options, rank, target)
    return table.concat({ options.unlearned and 1 or 0, options.resale and 1 or 0, options.travel and 1 or 0, rank and 1 or 0, target, "g1" }, ":") -- g1: green recipes last longer (4.39.1), plan once more
end

function Lv.LockKey(chosen)
    return DufforthTweaksHelperCrafting.Key() .. ":" .. chosen.index
end

-- The steps of `list` that start before `skill`, cut at it.
local function Clip(list, skill, into)
    for _, st in ipairs(list or {}) do
        if st.from < skill then into[#into + 1] = { spell = st.spell, from = st.from, to = math.min(st.to, skill) } end
    end
end

-- The plan to show, and whether it is the saved one. A new plan is made when none is saved, the options or target
-- changed, a recipe of the saved one can't be planned on any more, or "New plan" was clicked; what was done stays.
function Lv.PlanFor(chosen, skill, target, known, asked, options, prices, sold, rank)
    local db = Lv.DB()
    db.locks, db.history = db.locks or {}, db.history or {}
    local key, sig, side = Lv.LockKey(chosen), Signature(options, rank, target), Leveling.Side()
    local lock = db.locks[key]
    local plan
    if lock and lock.sig == sig and skill >= lock.start and not Lv.replan then
        plan = Leveling.PlanLocked(chosen.index, skill, target, lock, known, asked, prices, side, sold)
    end
    local kept = plan ~= nil
    local why
    if not plan then
        if lock and lock.sig == sig and not Lv.replan then why = "gone" end
        if lock then
            local done = {}
            Clip(db.history[key], skill, done)
            Clip(lock.steps, skill, done)
            db.history[key] = done
        end
        plan = Leveling.Plan(chosen.index, skill, target, known, asked, prices, side, sold)
        db.locks[key] = Leveling.LockOf(plan, skill, target, sig)
    end
    Lv.replan = nil
    return plan, kept, why
end

-- Starts a new plan the next time the tab draws.
function Leveling.NewPlan()
    Lv.replan = true
    Lv.current.status = { at = Lv.Now(), text = L["Made a new plan from your skill now."] }
    Leveling.Refresh()
end

-- What you did to get to `skill`: the saved steps, or (no history yet) a plan from 1.
function Lv.EarlierPlan(chosen, skill, known, options, prices, sold)
    local db = Lv.DB()
    local key, side = Lv.LockKey(chosen), Leveling.Side()
    local steps = {}
    Clip(db.history and db.history[key], skill, steps)
    Clip(db.locks and db.locks[key] and db.locks[key].steps, skill, steps)
    for _, saved in pairs(db.brackets and db.brackets[key] or {}) do Clip(saved.steps, skill, steps) end
    table.sort(steps, function(a, b) return a.from < b.from end)
    if #steps == 0 then return Leveling.Plan(chosen.index, 1, skill, known, options, prices, side, sold) end
    return Leveling.PlanLocked(chosen.index, 1, skill, { steps = steps }, known, options, prices, side, sold, true)
end

-- The last earlier step uses the recipe of the plan's first step: drop it from `steps` and let that step show the whole
-- range (shownFrom). Returns true when merged.
function Leveling.MergeEarlier(steps, plan)
    local last = steps[#steps]
    if not (last and plan) then return false end
    for _, s in ipairs(plan.steps) do
        if not s.prerequisite then
            if s.recipe[Lv.SPELL] == last.recipe[Lv.SPELL] and last.to >= s.from then
                s.shownFrom = last.from
                table.remove(steps)
                -- the materials it had you make first go with it
                while steps[#steps] and steps[#steps].prerequisite and steps[#steps].forStep == last do table.remove(steps) end
                return true
            end
            return false
        end
    end
    return false
end

-- ---- A bracket plan, built once and kept (user, 2026-12-06: "the guide is changing while im crafting ... build a
-- complete plan for the entire braket based on the AH prices ... a button that i can press when im in the AH") ----
-- Brackets follow the trainer ranks. The plan is saved per character and profession with the prices it was built on
-- and stays as it is: skill-ups only move you along its steps. It changes when you press Rebuild, or says clearly that
-- a step is impossible. The addon only plans; it never buys.
Leveling.BRACKETS = { 75, 150, 225, 300 }

-- { from, to, lo } for the bracket with your skill (pick 0) or the next one (pick 1); nil at 300.
function Leveling.BracketOf(skill, pick)
    local caps = Leveling.BRACKETS
    if skill >= caps[#caps] then return nil end
    local idx = #caps
    for i, cap in ipairs(caps) do
        if skill < cap then idx = i; break end
    end
    idx = math.min(#caps, idx + (pick == 1 and 1 or 0))
    local lo = idx == 1 and 1 or caps[idx - 1]
    return { from = math.max(skill, lo), to = caps[idx], lo = lo }
end

-- The prices a plan used, kept so a price that disappears later doesn't break it.
local function Snapshot(plan, prices)
    local out = {}
    local function Keep(id)
        local p = id and id > 0 and prices[id]
        if p and p > 0 then out[id] = p end
    end
    for _, s in ipairs(plan.steps) do
        Keep(s.recipe[Lv.PRODUCT]); Keep(s.recipe[Lv.RECIPE_ITEM])
        for _, part in ipairs(s.candidate.parts) do Keep(part.id) end
    end
    return out
end

function Lv.SavedBracket(chosen, to)
    local all = Lv.DB().brackets
    local mine = all and all[Lv.LockKey(chosen)]
    return mine and mine[to] or nil
end

-- Builds the whole plan for the bracket from today's prices and saves it. Uses what Lv.current.ctx holds (set when the tab draws).
function Leveling.BuildBracket()
    local ctx = Lv.current and Lv.current.ctx
    if not (ctx and ctx.bracket) then return false end
    local b, asked = ctx.bracket, ctx.asked
    local plan = Leveling.Plan(ctx.chosen.index, b.from, b.to, ctx.known, asked, ctx.prices, Leveling.Side(), ctx.sold)
    local count = ctx.priceCount or {}
    local live = ((count.search or 0) + (count.auctionator or 0)) > 0
    local shopping = {}
    for _, t in ipairs(Leveling.ShoppingList(plan)) do shopping[#shopping + 1] = { id = t.id, count = t.count, each = t.each, source = t.source } end
    local saved = { from = b.from, to = b.to, builtAt = time and time() or 0, ahOpen = Lv.placeNow.auction and true or false, live = live,
        reached = plan.reached, stoppedAt = plan.stoppedAt, total = plan.total, crafts = plan.crafts, seconds = plan.seconds,
        steps = Leveling.LockOf(plan, b.from, b.to, "bracket").steps, shopping = shopping, prices = Snapshot(plan, ctx.prices),
        options = { unlearned = asked.unlearned and true or false, resale = asked.resale and true or false, travel = asked.travel and true or false } }
    local db = Lv.DB()
    db.brackets = db.brackets or {}
    local key = Lv.LockKey(ctx.chosen)
    db.brackets[key] = db.brackets[key] or {}
    db.brackets[key][b.to] = saved
    Lv.current.status = { at = Lv.Now(), text = string.format(L["Built the plan for skill %d to %d. It stays as it is until you rebuild it."], b.from, b.to) }
    Leveling.Refresh()
    return true
end

-- The saved plan of the bracket, rebuilt from its saved steps (the same recipes; counts follow your skill), or nil.
-- Second result: the saved record. plan.broken lists steps that can't be done any more.
function Lv.BracketPlan(chosen, skill, bracket, known, prices, sold)
    local saved = bracket and Lv.SavedBracket(chosen, bracket.to)
    if not saved or skill >= saved.to then return nil end
    local merged = setmetatable({}, { __index = function(_, id) return prices[id] or saved.prices[id] or false end })
    local plan = Leveling.PlanLocked(chosen.index, math.max(skill, saved.from), saved.to, { steps = saved.steps, stoppedAt = saved.stoppedAt },
        known, saved.options, merged, Leveling.Side(), sold, true)
    plan.saved = saved
    plan.leftovers = Leveling.Leftovers(plan, saved)
    return plan, saved
end

-- Materials in your bags beyond what the rest of the plan needs, for what the plan had you buy.
function Leveling.Leftovers(plan, saved)
    local need = {}
    for _, t in ipairs(Leveling.ShoppingList(plan)) do need[t.id] = t.count end
    local out = {}
    for _, t in ipairs(saved.shopping or {}) do
        local extra = Lv.BagCount(t.id) - (need[t.id] or 0)
        if extra > 0 then out[#out + 1] = { id = t.id, count = extra, each = t.each, source = t.source } end
    end
    return out
end

-- One line: when it was built and on what prices.
function Leveling.BracketTag(saved)
    local when = (date and saved.builtAt and saved.builtAt > 0) and date("%b %d %H:%M", saved.builtAt) or "?"
    return string.format(L["Bracket plan %d-%d, built %s, %s, %s. It stays as it is until you press Rebuild."], saved.from, saved.to, when,
        saved.ahOpen and L["auction house open"] or L["built without AH open"],
        saved.live and L["prices from a scan or search"] or L["old prices (saved Forever prices)"])
end

-- ---- A full profession ----

-- A step-shaped record for something you craft on its own (a cooldown, a profit recipe), so the rows, buttons and
-- hovers of a plan step work on it.
local function Single(c, skill, crafts, advice)
    local r = c.recipe
    return { candidate = c, recipe = r, from = skill, to = skill, crafts = crafts, learning = 0, materials = crafts * c.materials,
        back = 0, atAH = 0, cost = crafts * c.materials, color = Leveling.Color(r, skill), chance = Leveling.Chance(r, skill), sell = advice }
end

-- Known recipes of this profession that pay: what one craft brings (the better of the vendor, a fast auction seller and
-- disenchanting) minus its materials, best first.
function Lv.ProfitRecipes(chosen, skill, known, prices, sold)
    local out, side = {}, Leveling.Side()
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[Lv.PROF] == chosen.index and known.spells[r[Lv.SPELL]] and not Leveling.HasCooldown(r) then
            local c = Leveling.Candidate(r, known, { unlearned = false, resale = true }, prices, side, sold)
            if c then
                local count = math.max(1, r[Lv.COUNT] or 1)
                local advice = Leveling.SellAdvice(r, prices, sold, count)
                local profit = math.floor(advice.value * count - c.materials)
                if profit > 0 then out[#out + 1] = { step = Single(c, skill, 1, advice), profit = profit } end
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    return out
end

-- Your profession's cooldown crafts (the transmutes, Mooncloth) and the Salt Shaker in your bags.
function Lv.CooldownRows(chosen, skill, known, prices)
    local rows = {}
    local Cooldowns = DufforthTweaksHelperCooldowns
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[Lv.PROF] == chosen.index and Leveling.HasCooldown(r) and known.spells[r[Lv.SPELL]] then
            local cost, parts = Leveling.MaterialsCost(r, prices)
            local c = { recipe = r, kind = "known", parts = parts, materials = cost or 0, acquire = 0, vendor = r[Lv.SELL] or 0 }
            local step = Single(c, skill, 1)
            local key = Cooldowns and Cooldowns.KeyOf and Cooldowns.KeyOf(r[Lv.SPELL])
            rows[#rows + 1] = { step = step, cooldown = true, left = key and Cooldowns.Left and Cooldowns.Left(key) or nil, craft = Lv.CraftState(step), single = true }
        end
    end
    local salt = Cooldowns and Cooldowns.SALT_ITEM
    if salt and Lv.BagCount(salt) > 0 then
        local left = Cooldowns.Left and Cooldowns.Left("salt")
        rows[#rows + 1] = { salt = salt, left = left, craft = {
            label = L["Use"], enabled = (left or 0) <= 0,
            tip = { L["Uses the Salt Shaker from your bags."], (left or 0) > 0 and L["It is still on cooldown."] or L["Ready."] },
            run = function()
                local use = (C_Item and C_Item.UseItemByName) or UseItemByName
                local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(salt)) or "Salt Shaker"
                if use then use(name) end
                return L["Used the Salt Shaker."]
            end } }
    end
    return rows
end
