-- Leveling (Professions tab): crafting progress, trainer services, row actions and refresh.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

-- ---- Crafting progress: a bar with crafts done and time left ----
-- crafting = { spell, name, total, done, startedAt, firstAt, lastAt, endedAt, stopped }
local crafting
local CAST_GAP = 0.3 -- the short pause between two queued crafts
local SHOW_DONE_SECONDS, STALL_SECONDS = 5, 10

-- Share done (0-1) and seconds left. castStart/castEnd: the craft being cast now, if any.
-- Time per craft: the measured pace once two crafts finished, else this cast's length plus the gap.
function Leveling.CraftProgress(c, now, castStart, castEnd)
    local castLength = (castStart and castEnd and castEnd > castStart) and (castEnd - castStart) or nil
    local per = c.per or (castLength and castLength + CAST_GAP) or 3 + CAST_GAP
    local partial = castLength and math.max(0, math.min(1, (now - castStart) / castLength)) or 0
    if c.done >= c.total then partial = 0 end
    local fraction = math.min(1, (c.done + partial) / math.max(1, c.total))
    local left = math.max(0, (c.total - c.done - partial) * per)
    return fraction, left
end

-- 75 -> "1m 15s", 3700 -> "1h 1m".
function Leveling.Duration(seconds)
    seconds = math.floor(seconds + 0.5)
    if seconds < 60 then return seconds .. "s" end
    local m, sec = math.floor(seconds / 60), seconds % 60
    if m < 60 then return sec > 0 and (m .. "m " .. sec .. "s") or (m .. "m") end
    return math.floor(m / 60) .. "h " .. (m % 60) .. "m"
end

local function CastTimes()
    if not UnitCastingInfo then return nil end
    local _, _, _, startMS, endMS = UnitCastingInfo("player")
    if issecretvalue and (issecretvalue(startMS) or issecretvalue(endMS)) then return nil end -- hidden: no bar
    if startMS and endMS then return startMS / 1000, endMS / 1000 end
end

-- Draws the bar over the notice line while crafting, and for a few seconds after.
Lv.BAR_COLORS = { crafting = { 0.15, 0.55, 1 }, done = { 0.2, 0.8, 0.25 }, stopped = { 0.9, 0.25, 0.2 } }

local function ShowHeaderLines(show)
    Lv.panel.summary:SetShown(show); Lv.panel.notice:SetShown(show)
end

-- The bracket buttons: which bracket, and Build / Rebuild / Rebuild from here.
function Lv.ShowBracketButtons(bracket, saved, plan)
    local b, r = Lv.panel.bracketButton, Lv.panel.replan
    if not (b and r) then return end
    b:SetShown(bracket ~= nil)
    if bracket then b:SetText(string.format("%d-%d", bracket.from, bracket.to)) end
    local label = (not bracket) and L["New plan"] or (saved and ((plan.broken and #plan.broken > 0) and L["Rebuild from here"] or L["Rebuild"])) or L["Build bracket plan"]
    r:SetText(label)
    local fs = r.GetFontString and r:GetFontString()
    local w = fs and fs.GetUnboundedStringWidth and tonumber((fs:GetUnboundedStringWidth())) or 100
    r:SetWidth(math.max(70, math.ceil(w) + 14)) -- as wide as its words, in any language
    r.dthSelected = bracket ~= nil and not saved -- the call to action stands out until a plan is saved
end

-- Crafts left in the plan's current step for this recipe, or nil when that isn't the current step.
function Leveling.CraftsLeft(spell)
    local plan = Lv.current and Lv.current.plan
    for _, s in ipairs(plan and plan.steps or {}) do
        if not s.prerequisite then
            return s.recipe[Lv.SPELL] == spell and s.crafts or nil
        end
    end
    return nil
end

function Lv.UpdateProgress()
    if not (Lv.panel and Lv.panel.progress) then return end
    local c, now = crafting, Lv.Now()
    if c and not c.endedAt then
        local castStart = CastTimes()
        -- The queue ended without telling us (out of materials, moved): stop after a quiet while.
        if not castStart and now - (c.lastAt or c.startedAt) > STALL_SECONDS then c.endedAt, c.stopped = now, true end
    end
    if c and c.endedAt and now - c.endedAt > SHOW_DONE_SECONDS then crafting, c = nil, nil end
    if not c then
        Lv.panel.progress:Hide()
        ShowHeaderLines(true)
        return
    end
    local castStart, castEnd = CastTimes()
    -- One count (user, 2026-12-06): what this batch did plus the crafts left in the plan's current step (as the step row and
    -- the Craft button show), never above the batch you started.
    local total = c.total
    if not c.endedAt then
        local left = Leveling.CraftsLeft(c.spell)
        if left then total = math.min(c.total, math.max(c.done + left, c.done + 1)) end -- never more than the batch you started
    end
    local fraction, left = Leveling.CraftProgress(setmetatable({ total = total }, { __index = c }), now, castStart, castEnd)
    local bar = Lv.panel.progress
    bar:SetValue(fraction)
    local state = c.endedAt and (c.stopped and "stopped" or "done") or "crafting"
    bar:SetStatusBarColor(unpack(Lv.BAR_COLORS[state]))
    bar.count:SetText(string.format("%d / %d", c.done, total))
    if state == "crafting" then
        bar.label:SetText(L["Crafting "] .. c.name)
        bar.timeLeft:SetText(string.format(L["about %s left"], Leveling.Duration(left)))
    elseif state == "done" then
        bar.label:SetText(L["Done: "] .. c.name)
        bar.timeLeft:SetText(c.bagsFull and L["|cffffd100bags full|r"] or "")
    else
        bar.label:SetText(L["Stopped: "] .. c.name)
        bar.timeLeft:SetText("")
    end
    -- Below the bar: when your bags will be full, if before the step is done.
    bar.note:SetText(c.bagsFull and string.format(L["Bags full after %d of the %d this step needs: make room to craft the rest."], c.total, c.wanted) or "")
    bar:Show()
    ShowHeaderLines(false)
end
Leveling.UpdateProgress = Lv.UpdateProgress

-- Spell events for the craft in progress. Returns true when it handled the event.
function Lv.TrackCraft(event, spell)
    local c = crafting
    if not c or c.endedAt then return false end
    if spell and spell ~= c.spell then return false end
    local now = Lv.Now()
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        c.done = c.done + 1
        c.firstAt = c.firstAt or now
        c.lastAt = now
        if c.done >= 2 then c.per = (c.lastAt - c.firstAt) / (c.done - 1) end
        if c.done >= c.total then c.endedAt = now end
    elseif event == "UNIT_SPELLCAST_START" then
        c.lastAt = now
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
        c.endedAt, c.stopped = now, true
    end
    Lv.UpdateProgress()
    return true
end

-- The open trainer's entry for a recipe: { index, category = available | unavailable | used }, or nil.
-- One trainer entry: name and category (available / unavailable / used). Classic returns
-- (name, rank, category); Forever returns (name, category, icon), seen in the user's log
-- (2026-11-12: "Bronze Mace | available | 133483"), so the category is whichever value is one.
local CATEGORIES = { available = true, unavailable = true, used = true }
function Leveling.ServiceInfo(i)
    local name, second, third = GetTrainerServiceInfo(i)
    if CATEGORIES[second] then return name, second end
    return name, third
end

-- What the open trainer lists, for the Learn hover: "The trainer lists 12 spells: A, B, C...".
function Leveling.TrainerSummary()
    if not (GetNumTrainerServices and GetTrainerServiceInfo) then return L["The game gave no trainer list to the addon."] end
    local n, names = GetNumTrainerServices() or 0, {}
    for i = 1, math.min(n, 6) do
        local serviceName, category = Leveling.ServiceInfo(i)
        if serviceName then names[#names + 1] = serviceName .. (category and category ~= "available" and (" (" .. category .. ")") or "") end
    end
    return string.format(L["The trainer lists %d spell%s%s"], n, n == 1 and "" or "s", #names > 0 and (": " .. table.concat(names, ", ") .. (n > 6 and "..." or "")) or ".")
end

function Leveling.FindTrainerService(name)
    if not (GetNumTrainerServices and GetTrainerServiceInfo and name) then return nil end
    local wanted = string.lower(name)
    for i = 1, GetNumTrainerServices() or 0 do
        local serviceName, category = Leveling.ServiceInfo(i)
        if serviceName and string.lower(serviceName) == wanted then return { index = i, category = category } end
    end
    return nil
end

-- The Craft button of one plan step: { label, enabled, tip = { lines }, run }. The label says
-- why it can't craft: Learn (unknown recipe), No mats, or plain Craft while the window is closed.
local function CraftState(step)
    local r, c = step.recipe, step.candidate
    local profession = Lv.current.chosen and Lv.current.chosen.name or "profession"
    if c.kind ~= "known" and c.kind ~= "starter" then
        -- A recipe item: Search finds it at the auction house, or at a vendor that sells it.
        local item = r[Lv.RECIPE_ITEM] or 0
        local soldHere = item > 0 and Lv.placeNow.merchant and Lv.current.merchant and Lv.current.merchant[item] ~= nil
        if item > 0 and (Lv.placeNow.auction or soldHere or c.kind == "auction") then
            local ready = Lv.placeNow.auction or soldHere
            return {
                label = L["Search"], enabled = ready,
                tip = { L["You don't know "] .. r[Lv.NAME] .. L[" yet: it's learned from a recipe item."], Lv.LearnLine(c),
                    ready and L["Search opens it so you can buy it."] or L["Open the auction house to search for it."] },
                run = ready and function() Lv.SearchRow({ learn = step }) end or nil,
            }
        end
        if Lv.placeNow.trainer and c.kind == "trainer" then
            local service = Leveling.FindTrainerService(r[Lv.NAME])
            if service and service.category == "available" then
                return {
                    label = L["Learn"], enabled = true,
                    tip = { L["Learns "] .. r[Lv.NAME] .. L[" from this trainer."], Lv.LearnLine(c) },
                    run = function()
                        BuyTrainerService(service.index)
                        -- Counted as known now, so the plan moves on without reopening your profession window.
                        DufforthTweaksHelperCrafting.Known().spells[r[Lv.SPELL]] = true
                        return L["Learned "] .. r[Lv.NAME] .. "."
                    end,
                }
            end
            if service and service.category == "used" then
                DufforthTweaksHelperCrafting.Known().spells[r[Lv.SPELL]] = true
                return { label = L["Learn"], enabled = false, tip = { L["You already know "] .. r[Lv.NAME] .. L[". Open your profession window to update the plan."] } }
            end
            if service then
                return { label = L["Learn"], enabled = false, tip = { L["This trainer can't teach you "] .. r[Lv.NAME] .. L[" yet: your skill or level is too low (the trainer marks it "] .. tostring(service.category) .. ").", Lv.LearnLine(c) } }
            end
            return { label = L["Learn"], enabled = false, tip = { L["This trainer doesn't teach "] .. r[Lv.NAME] .. L[". If the trainer list is filtered, show all."], Lv.LearnLine(c), Leveling.TrainerSummary() } }
        end
        local seen = c.kind == "trainer" and GetNumTrainerServices and (GetNumTrainerServices() or 0) > 0
        return { label = L["Learn"], enabled = false, tip = { L["You don't know "] .. r[Lv.NAME] .. " yet.", Lv.LearnLine(c),
            c.kind == "trainer" and L["Talk to the trainer and this button learns it."] or L["This recipe isn't taught by a trainer."],
            seen and (L["|cffff8040The addon didn't get the trainer-opened signal. "] .. Leveling.TrainerSummary() .. "|r") or nil } }
    end
    if not Lv.placeNow.tradeSkill then
        return { label = L["Craft"], enabled = false, tip = { string.format(L["Open your %s window to craft %s here."], DufforthTweaksHelperLocale.Prof(profession), r[Lv.NAME]) } }
    end
    if Lv.Casting() then return { label = "Crafting", enabled = false, tip = { L["Crafting now."] } } end
    local found = Lv.FindOpenRecipe(r[Lv.SPELL], r[Lv.NAME])
    if not found then
        return { label = L["Craft"], enabled = false, tip = { r[Lv.NAME] .. L[" isn't in the open window. Open your "] .. profession .. " window." } }
    end
    if Lv.IsEnchant(r) then return Lv.EnchantCraftState(step, found) end
    local bags = Lv.CanMake(r)
    local available = math.max(found.available, bags)
    local count = found.once and math.min(1, available) or Leveling.CraftCount(step, available)
    local why = string.format(L["Your bags have materials for %d; the %s says %d."], bags, found.source or "window", found.available)
    -- Bag space: each craft makes r[COUNT] of the product.
    local free, fits = Lv.FreeSlots(), nil
    if free then
        fits = Leveling.CraftsThatFit(free, Lv.StackSize(r[Lv.PRODUCT]), Lv.BagCount(r[Lv.PRODUCT]), r[Lv.COUNT])
        why = why .. string.format(L[" Your bags have %d free slots: room for at least %d crafts."], free, fits)
        if fits == 0 and count > 0 then
            return { label = L["Bags full"], enabled = false, tip = { L["No room in your bags for "] .. r[Lv.NAME] .. L[". Sell, bank or destroy something, then craft."], why } }
        end
    end
    local wanted = count
    if fits and fits < count then count = fits end
    if count == 0 then
        return { label = L["No mats"], enabled = false, tip = { L["You don't have the materials for one "] .. r[Lv.NAME] .. L[". The rows under this step say what's missing."], why } }
    end
    local tip = { string.format(L["Crafts %s %d times: this step needs about %d, your materials allow %d."], r[Lv.NAME], count, step.crafts, available), why }
    if count < wanted then tip[#tip + 1] = string.format(L["|cffff8040Your bags fill up after %d crafts: make room to craft the other %d.|r"], count, wanted - count) end
    if found.once then tip = { L["Crafts one "] .. r[Lv.NAME] .. L[". This window makes one per click."], why } end
    return {
        label = L["Craft "] .. count, enabled = Lv.Now() >= Lv.busyUntil, tip = tip,
        run = function()
            found.craft(count)
            crafting = { spell = r[Lv.SPELL], name = r[Lv.NAME], total = count, done = 0, startedAt = Lv.Now(), bagsFull = count < wanted, wanted = wanted }
            Lv.UpdateProgress()
            Lv.busyUntil = Lv.Now() + 1.5 -- until the craft starts, so a second click can't queue it twice
            return string.format(L["Crafting %s %d times. The plan updates as you skill up."], r[Lv.NAME], count)
        end,
    }
end

Lv.CraftState = CraftState

-- The button at the right of a row: Craft on a step, Search on a material.
function Lv.RowButtonClick(row)
    if row and row.craft then
        local state = row.craft
        if not (state.enabled and state.run) then return end
        local ok, result = pcall(state.run)
        if not ok or result then -- Search sets its own message
            Lv.current.status = { at = Lv.Now(), text = ok and result or (L["|cffff5555That didn't work: "] .. tostring(result) .. "|r") }
        end
        Leveling.Refresh()
        return
    end
    Lv.SearchRow(row)
end

local function Choices(mine)
    local list = {}
    for i, name in ipairs(Lv.Professions()) do
        if mine[name] and not Lv.GATHERING[name] then list[#list + 1] = { name = name, index = i } end
    end
    return list
end

local RefreshNow

-- Any error shows in the tab instead of leaving it blank, so it can be reported.
function Leveling.Refresh()
    if not Lv.panel or not Lv.panel:IsVisible() then return end
    local ok, err = pcall(RefreshNow)
    if not ok then
        Lv.rows = {}
        pcall(Lv.Draw)
        Lv.panel.summary:SetText("")
        Lv.panel.notice:SetText("")
        Lv.panel.empty:SetText(L["|cffff5555The Leveling tab hit an error. Please send this text:|r\n"] .. tostring(err))
    end
end

RefreshNow = function()
    local options = Lv.DB()
    local mine = Leveling.ReadProfessions()
    local list = Choices(mine)
    local chosen
    for _, p in ipairs(list) do if p.name == options.profession then chosen = p end end
    chosen = chosen or list[1]
    Lv.current = { list = list, chosen = chosen, notes = {}, status = Lv.current.status } -- a button's result stays until you leave
    local function Shown(frame) return frame and frame.IsShown and frame:IsShown() and true or false end
    if MerchantFrame and MerchantFrame.IsShown then Lv.placeNow.merchant = Shown(MerchantFrame) end
    if AuctionHouseFrame and AuctionHouseFrame.IsShown then Lv.placeNow.auction = Shown(AuctionHouseFrame) end
    -- TRAINER_SHOW / TRAINER_CLOSED decide; the frame can only add. Forever's trainer list may not be
    -- ClassTrainerFrame, and reading that hidden frame turned Learn off at the trainer (user, 2026-11-12:
    -- "I'm interacting with the NPC that teaches Bronze Mace and the Learn button is disabled").
    if ClassTrainerFrame and ClassTrainerFrame.IsShown and ClassTrainerFrame:IsShown() then Lv.placeNow.trainer = true end
    local craftFrames = { TradeSkillFrame, ProfessionsFrame, CraftFrame }
    for _, f in ipairs(craftFrames) do if f and f.IsShown and f:IsShown() then Lv.placeNow.tradeSkill = true end end
    Lv.current.merchant = Lv.placeNow.merchant and Lv.ReadMerchant() or nil
    for _, box in ipairs(Lv.panel.boxes) do box:SetChecked(options[box.key] and true or false) end
    Lv.panel.prev:SetShown(#list > 1); Lv.panel.next:SetShown(#list > 1)
    Lv.rows = {} -- the scroll place stays: bag and skill updates redraw often
    Lv.current.action = nil
    Lv.panel.summary:SetText(""); Lv.panel.total:SetText(""); Lv.panel.notice:SetText(""); Lv.panel.empty:SetText("")
    if not chosen then
        Lv.panel.title:SetText(L["No crafting profession"])
        Lv.panel.empty:SetText(L["Learn a crafting profession at a trainer, then open this tab. Mining levels by mining."])
        Lv.Draw()
        return
    end
    local skill = mine[chosen.name]
    -- At your cap the plan goes on to the next one, under who gives the next rank (user, 2026-11-29).
    local rank
    if skill.rank >= skill.max and skill.max < 300 then
        local here = DufforthTweaksHelperLocale.ZoneName()
        rank = Leveling.NextRank(chosen.name, skill.max, Leveling.Side(), here)
    end
    Lv.current.nextRank, Lv.current.skill = rank, skill.rank
    local target = rank and rank.to or skill.max
    Lv.panel.title:SetText(string.format(L["%s  |cffffffff%d / %d|r"], DufforthTweaksHelperLocale.Prof(chosen.name), skill.rank, skill.max))
    local market = Lv.Market()
    local download = DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market]
    local prices, from = Leveling.LivePrices(market, download)
    Lv.current.priceSources = from
    local known = DufforthTweaksHelperCrafting.Known()
    local sold = (DufforthTweaksHelperSold or {})[market]
    Lv.current.sold = sold
    local visit = rank and Leveling.Visit(chosen.index, rank, skill.rank) or nil
    local asked = visit and setmetatable({ visit = visit }, { __index = function(_, k) return options[k] end }) or options
    Lv.current.visit = visit
    -- A saved bracket plan stays as it is; without one, today's live recommendation (user, 2026-12-06).
    local bracket = not rank and Leveling.BracketOf(skill.rank, options.bracketPick) or nil
    Lv.current.ctx = { chosen = chosen, bracket = bracket, known = known, asked = asked, prices = prices, priceCount = from, sold = sold, skill = skill.rank }
    local plan, saved = Lv.BracketPlan(chosen, skill.rank, bracket, known, prices, sold)
    local gone
    if not plan then plan, _, gone = Lv.PlanFor(chosen, skill.rank, target, known, asked, options, prices, sold, rank) end
    Lv.current.plan, Lv.current.saved = plan, saved
    Lv.ShowBracketButtons(bracket, saved, plan)
    local number = 0 -- steps are numbered; a step that makes a material says which step it is for
    for _, s in ipairs(plan.steps) do
        if not s.prerequisite then number = number + 1; s.no = number end
    end
    for _, s in ipairs(plan.steps) do
        if s.prerequisite then s.no = s.forStep.no end
    end

    local notes = Lv.current.notes
    if saved then
        notes[#notes + 1] = Leveling.BracketTag(saved)
        if #plan.broken > 0 then
            table.insert(notes, 1, string.format(L["|cffff8040This plan can't go on: %s can't be done any more (not known or not obtainable, or a material is gone). It is kept as it is: press Rebuild from here.|r"], table.concat(plan.broken, ", ")))
        end
    end
    if gone then notes[#notes + 1] = L["|cffffd100The saved plan couldn't be kept (a price or recipe changed), so this is a new plan.|r"] end
    if not download then notes[#notes + 1] = L["|cffff5555No prices for your market ("] .. market .. L["). Download the addon again from the Forever Prices page.|r"] end
    if known.scanned[chosen.name] ~= true then notes[#notes + 1] = L["|cffffd100Open your "] .. DufforthTweaksHelperLocale.Prof(chosen.name) .. L[" window once to read your recipes.|r"] end
    if rank then
        notes[#notes + 1] = string.format(L["|cffffd100You're at your cap (%d). Get %s to go on: first row.|r"], skill.max, rank.name)
    end
    local why -- why the plan past the cap is empty or short
    if rank and plan.stoppedAt then
        why = string.format(options.unlearned and L["No recipe with prices gives points at %d."]
            or L["No recipe you know gives points at %d: tick Include recipes I don't know."], plan.stoppedAt)
        notes[#notes + 1] = "|cffffd100" .. why .. "|r"
    elseif plan.stoppedAt then
        notes[#notes + 1] = string.format(L["|cffffd100Nothing without travel gives points at %d: no recipe you know or listed on the auction house.|r"], plan.stoppedAt)
    elseif not rank and skill.max < 300 then
        notes[#notes + 1] = string.format(L["At %d, train %s to keep going."], skill.max, Lv.RANK_NAMES[skill.max] or L["the next rank"])
    end
    if not rank and not options.travel and options.unlearned then
        local far = Leveling.Plan(chosen.index, skill.rank, target, known,
            setmetatable({ travel = true }, { __index = function(_, k) return options[k] end }), prices, Leveling.Side(), sold)
        local saved = plan.total - far.total
        if far.reached >= plan.reached and saved >= Lv.TONS then
            notes[#notes + 1] = string.format(L["A trip to trainers or vendors would save about %s (Classic data, not checked in Forever)."], Lv.Money(saved))
        end
    end
    if bracket and not saved and not rank then
        notes[#notes + 1] = string.format(L["|cffffd100No fixed plan yet: this one changes as you level. Press Build bracket plan (best at the auction house) to fix the plan for skill %d to %d.|r"], bracket.from, bracket.to)
    end
    Lv.current.action = not rank and Lv.BuildAction(plan) or nil -- nothing to craft or buy for a rank you don't have yet
    if Lv.current.action and Lv.current.action.notice then table.insert(notes, 1, Lv.current.action.notice) end
    -- A button's result shows for a few seconds, then the line goes back to what's true now.
    if Lv.current.status and Lv.Now() - Lv.current.status.at < Lv.STATUS_SECONDS then table.insert(notes, 1, Lv.current.status.text) end
    Lv.panel.notice:SetText(notes[1] or "")
    Lv.panel.noticeHover:SetShown(#notes > 0)

    -- Earlier steps (user, 2026-11-14): what you crafted from 1 up to your skill, folded under one header; open, they
    -- show greyed as done, so you can look back at the whole plan. They come from the saved plan, not a new one.
    local function Earlier()
        if skill.rank > 1 then
            local earlier = Lv.EarlierPlan(chosen, skill.rank, known, options, prices, sold)
            local steps = {}
            for _, st in ipairs(earlier and earlier.steps or {}) do steps[#steps + 1] = st end
            -- The recipe you are on is one step, not a done one above and a current one below (user, 2026-12-06: "why im
            -- seeing as early step the same step im currently in"): the current step then shows the whole range.
            Leveling.MergeEarlier(steps, plan)
            if #steps > 0 then
                Lv.rows[#Lv.rows + 1] = { earlierHeader = true, count = #steps, to = skill.rank }
                if Lv.DB().showEarlier then
                    for _, s in ipairs(steps) do Lv.rows[#Lv.rows + 1] = { step = s, done = true } end
                end
            end
        end
    end
    if #plan.steps == 0 and not rank and skill.rank >= target then
        Lv.FinishedView(chosen, skill, known, prices, sold, Earlier)
        return
    end
    if #plan.steps == 0 and not rank then
        -- The notes fill the list area here, so the small notice line stays empty (it showed the cap note twice).
        Lv.panel.notice:SetText("")
        Lv.panel.empty:SetText(#notes > 0 and table.concat(notes, "\n\n") or L["Nothing to plan."])
        Lv.Draw()
        return
    end
    if #plan.steps > 0 then
        local _, missingCost = Leveling.ShoppingNeeds(plan)
        local spend = missingCost + plan.learning -- only what is still missing
        Lv.panel.total:SetText(spend > 0 and (L["Spend "] .. Lv.Money(spend)) or L["|cff40c040Nothing to buy|r"])
    end
    local top = {} -- at your cap: who gives the next rank (the two best places), then the plan past it
    if rank then
        for i = 1, math.max(1, math.min(2, #rank.places)) do top[#top + 1] = { rank = rank, trainer = rank.places[i] } end
        top[#top + 1] = { rank = rank, nextHeader = true,
            why = #plan.steps == 0 and (why or L["Nothing to plan past your cap."]) or nil }
    end
    if options.view == Lv.VIEW_SHOP then
        Lv.rows = Lv.ShoppingRows(plan)
        for i = #top, 1, -1 do table.insert(Lv.rows, 1, top[i]) end
        local _, buy, everything = Leveling.ShoppingNeeds(plan)
        if everything then
            Lv.panel.summary:SetText(string.format(L["|cff40c040To %d: you have all the materials on the list.|r"], plan.reached)
                .. (plan.learning > 0 and (L[", learn recipes for "] .. Lv.Money(plan.learning)) or ""))
        else
            Lv.panel.summary:SetText(string.format(L["To %d: buy %s of materials%s"], plan.reached, Lv.Money(buy),
                plan.learning > 0 and (L[", learn recipes for "] .. Lv.Money(plan.learning)) or ""))
        end
    else
        if not rank then Earlier() end -- at your cap the next rank comes first, the earlier steps last
        for _, row in ipairs(top) do Lv.rows[#Lv.rows + 1] = row end
        local left = {} -- what's still in your bags for the next steps
        for _, s in ipairs(plan.steps) do
            local stepKey = tostring(s.recipe[1]) .. ":" .. s.from
            local folded = (Lv.DB().foldSteps or {})[stepKey] and true or false
            -- Past the cap only Learn / Search for a recipe you can already get: crafting gives no points yet.
            local button = true
            if rank then button = s.candidate.kind ~= "known" and s.candidate.kind ~= "starter" and s.recipe[Lv.LEARN] <= skill.rank end
            Lv.rows[#Lv.rows + 1] = { step = s, craft = button and CraftState(s) or nil, foldKey = stepKey, folded = folded }
            for _, part in ipairs(folded and {} or s.candidate.parts) do
                local need = part.count * s.crafts
                if left[part.id] == nil then left[part.id] = Lv.Held(part.id).total end
                local have = math.min(left[part.id], need)
                left[part.id] = left[part.id] - have
                local partRow = { part = part, partOf = s, have = have, need = need, made = s.made and s.made[part.id] or nil }
                Lv.rows[#Lv.rows + 1] = partRow
                -- A material you can craft (a glove for a glove): what it takes to make the rest yourself (user, 2026-11-14),
                -- folded until you open it.
                local subs = not partRow.made and Leveling.NestedMaterials(part.id, need - have, chosen.index, skill.rank) or nil
                local nestKey = stepKey .. ":" .. part.id
                local open = (Lv.DB().openNested or {})[nestKey] and true or false
                if subs then partRow.foldKey, partRow.nestFold, partRow.folded = nestKey, true, not open end
                for _, sub in ipairs(open and subs or {}) do
                    if left[sub.id] == nil then left[sub.id] = Lv.Held(sub.id).total end
                    local subHave = math.min(left[sub.id], sub.need)
                    left[sub.id] = left[sub.id] - subHave
                    local each, source = DufforthTweaksHelperCrafting.MaterialCost(sub.id, prices)
                    Lv.rows[#Lv.rows + 1] = { part = { id = sub.id, count = sub.per, each = each, source = source }, partOf = s, nested = part,
                        crafts = sub.crafts, have = subHave, need = sub.need }
                end
            end
        end
        if plan.leftovers and #plan.leftovers > 0 then
            Lv.rows[#Lv.rows + 1] = { plain = { icon = "Interface\Icons\INV_Misc_Bag_08", name = L["Leftover materials"], sub = L["More than the rest of the plan needs: use them in the next bracket or sell them."] } }
            for _, t in ipairs(plan.leftovers) do Lv.rows[#Lv.rows + 1] = { buy = t } end
        end
        if rank then Earlier() end
        local skipped = 0
        for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
            if r[Lv.PROF] == chosen.index and known.skip and known.skip[r[Lv.SPELL]] then skipped = skipped + 1 end
        end
        if skipped > 0 then Lv.rows[#Lv.rows + 1] = { skipped = skipped, profession = chosen.index } end
        Lv.panel.summary:SetText(#plan.steps > 0 and string.format(L["To %d: about %d crafts in %d steps"], plan.reached, plan.crafts, #plan.steps)
            .. ((plan.bonusPoints or 0) >= 1 and string.format(L[", +%d skill from making materials"], math.floor(plan.bonusPoints + 0.5)) or "")
            .. ((plan.seconds or 0) > 0 and string.format(L[", about %s of crafting"], Leveling.Duration(math.ceil(plan.seconds))) or "") or "")
    end
    Lv.offset = math.max(0, math.min(Lv.offset, #Lv.rows - Lv.VisibleRows()))
    Lv.Draw()
end

-- A full profession: what you did, the known recipes that pay, and the cooldowns with their buttons.
local function Header(icon, name, sub)
    return { plain = { icon = icon, name = name, sub = sub or "" } }
end

function Lv.FinishedView(chosen, skill, known, prices, sold, Earlier)
    Lv.panel.notice:SetText(""); Lv.panel.empty:SetText(""); Lv.panel.total:SetText("")
    Lv.rows = { Header("Interface\\Icons\\INV_Misc_Note_01", L["|cff40c040Profession full|r"],
        L["What you did to level it, what pays now, and your cooldowns."]) }
    local profit = Lv.ProfitRecipes(chosen, skill.rank, known, prices, sold)
    Lv.rows[#Lv.rows + 1] = Header("Interface\\Icons\\INV_Misc_Coin_01", L["|cffffd100Recipes that pay now|r"],
        #profit > 0 and L["Best first: what one craft brings (vendor, a fast auction seller or disenchanting) minus its materials."]
        or L["None of your known recipes pays at the current prices."])
    for i = 1, math.min(#profit, 15) do Lv.rows[#Lv.rows + 1] = profit[i] end
    local cooldowns = Lv.CooldownRows(chosen, skill.rank, known, prices)
    if #cooldowns > 0 then
        Lv.rows[#Lv.rows + 1] = Header("Interface\\Icons\\INV_Misc_PocketWatch_01", L["|cffffd100Cooldowns|r"],
            L["Craft each one when it is ready. Search finds the materials at the auction house."])
        for _, row in ipairs(cooldowns) do
            Lv.rows[#Lv.rows + 1] = row
            for _, part in ipairs(row.step and row.step.candidate.parts or {}) do
                local have = math.min(Lv.BagCount(part.id), part.count)
                Lv.rows[#Lv.rows + 1] = { part = part, partOf = row.step, have = have, need = part.count }
            end
        end
    end
    Earlier() -- what you did, last: fold it or open it
    Lv.panel.summary:SetText(string.format(L["%s is at %d. Hover a row for the details."], DufforthTweaksHelperLocale.Prof(chosen.name), skill.rank))
    Lv.offset = math.max(0, math.min(Lv.offset, #Lv.rows - Lv.VisibleRows()))
    Lv.Draw()
end

function Lv.ShowSummaryTooltip(owner)
    local plan = Lv.current.plan
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if plan and #plan.steps > 0 then
        GameTooltip:AddLine(string.format(L["%s to %d"], Lv.current.chosen.name, plan.reached), 1, 0.82, 0)
        GameTooltip:AddDoubleLine(L["Crafts (about)"], tostring(plan.crafts), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["Materials"], Lv.Money(plan.materials), 0.8, 0.8, 0.8, 1, 1, 1)
        if plan.learning > 0 then GameTooltip:AddDoubleLine(L["Learning recipes"], Lv.Money(plan.learning), 0.8, 0.8, 0.8, 1, 1, 1) end
        if plan.resale > 0 then GameTooltip:AddDoubleLine(L["Selling what you make"], "-" .. Lv.Money(plan.resale), 0.8, 0.8, 0.8, 0.4, 1, 0.4) end
        GameTooltip:AddDoubleLine(L["Total"], Lv.SignedMoney(plan.total), 1, 0.82, 0, 1, 1, 1)
    end
    local from = Lv.current.priceSources
    if from then
        GameTooltip:AddLine(string.format(L["Auction prices: %d from your searches, %d from Auctionator, %d from the download."],
            from.search, from.auctionator, from.download), 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine(L["Search an item or scan at the auction house to update them."], 0.6, 0.6, 0.6, true)
    end
    for _, note in ipairs(Lv.current.notes or {}) do GameTooltip:AddLine(note, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- "I can't learn this" (user, 2026-11-29: "still listing same recipe i cannot learn"): out of this character's plan.
function Leveling.Skip(recipe)
    local known = DufforthTweaksHelperCrafting.Known()
    known.skip = known.skip or {}
    known.skip[recipe[Lv.SPELL]] = true
    Lv.replan = true -- the saved plan had it
    Lv.current.status = { at = Lv.Now(), text = string.format(L["%s is out of the plan."], recipe[Lv.NAME]) }
    Leveling.Refresh()
end

function Leveling.Unskip(professionIndex)
    local known = DufforthTweaksHelperCrafting.Known()
    Lv.replan = true
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[Lv.PROF] == professionIndex and known.skip then known.skip[r[Lv.SPELL]] = nil end
    end
    Leveling.Refresh()
end

-- What the tab shows now: { plan, chosen, action, notes, status } (read by the tests).
function Leveling.Current() return Lv.current end

-- Opens the window on this tab's shopping list (/dth shopping).
function Leveling.ShowShopping()
    Lv.DB().view = Lv.VIEW_SHOP
    if DufforthTweaksHelperMenu_Toggle then DufforthTweaksHelperMenu_Toggle("leveling") end
    Leveling.Refresh()
end

function Lv.SetView(view)
    Lv.DB().view = view
    Lv.offset = 0
    Leveling.Refresh()
end

function Lv.Cycle(direction)
    local list = Lv.current.list or {}
    if #list < 2 then return end
    local at = 1
    for i, p in ipairs(list) do if Lv.current.chosen and p.name == Lv.current.chosen.name then at = i end end
    at = (at - 1 + direction) % #list + 1
    Lv.DB().profession = list[at].name
    Lv.offset = 0
    Leveling.Refresh()
end

function Lv.Tip(frame, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function Lv.Check(parent, x, y, key, text, tip)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(22, 22)
    box:SetPoint("TOPLEFT", x, y)
    box.key = key
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 2, 0)
    label:SetText(text)
    label:SetJustifyH("LEFT")
    local room = (tonumber((parent:GetWidth())) or 0) - x - 28
    if room > 0 and (tonumber((label:GetUnboundedStringWidth())) or 0) > room then label:SetWidth(room); if label.SetWordWrap then label:SetWordWrap(false) end end
    box:SetScript("OnClick", function(self)
        Lv.DB()[key] = self:GetChecked() and true or false
        Leveling.Refresh()
    end)
    Lv.Tip(box, tip)
    return box
end

function Lv.SmallButton(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(text)
    return b
end

function Lv.OneLine(fontString, width)
    fontString:SetWidth(width)
    fontString:SetJustifyH("LEFT")
    if fontString.SetWordWrap then fontString:SetWordWrap(false) end
    if fontString.SetMaxLines then fontString:SetMaxLines(1) end
end
