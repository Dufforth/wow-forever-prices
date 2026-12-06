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
    return table.concat({ options.unlearned and 1 or 0, options.resale and 1 or 0, options.travel and 1 or 0, rank and 1 or 0, target }, ":")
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
    if #steps == 0 then return Leveling.Plan(chosen.index, 1, skill, known, options, prices, side, sold) end
    return Leveling.PlanLocked(chosen.index, 1, skill, { steps = steps }, known, options, prices, side, sold, true)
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
