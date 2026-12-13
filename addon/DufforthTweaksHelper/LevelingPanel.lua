-- Leveling (Professions tab): the tab's rows and where you are (vendor, auction house, profession window).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

-- ---- The tab ----
-- Layout, top to bottom, each line one row high so nothing can overlap:
--   profession switcher | two options | Plan / Shopping list + total | summary | notice |
--   ROWS rows | page count and scroll arrows. Long text is cut to its row; hovering shows all of it.
Lv.panel, Lv.lines, Lv.rows, Lv.offset = nil, {}, {}, 0

-- Rows that fit the page now (the window can be made taller or shorter).
function Lv.VisibleRows()
    local h = Lv.panel and Lv.panel.GetHeight and Lv.panel:GetHeight() or 0
    if not h or h <= 0 or not Leveling.LAYOUT then return #Lv.lines end
    return math.max(4, math.min(#Lv.lines, math.floor((h + Leveling.LAYOUT.rows - 28) / Lv.ROW_HEIGHT)))
end
-- Which game windows are open: vendor, auction house, profession window.
Lv.placeNow = { merchant = false, auction = false, tradeSkill = false, trainer = false }

-- The item a row can look up on the auction house: a material, or a recipe sold there.
local function RowItem(row)
    if not row then return nil end
    if row.part then return row.part.id, row.part.count * row.partOf.crafts end
    if row.buy then return row.buy.id, row.buy.count end
    if row.learn and (row.learn.recipe[Lv.RECIPE_ITEM] or 0) > 0 then return row.learn.recipe[Lv.RECIPE_ITEM], 1 end
end
Lv.current = {}
Lv.VIEW_PLAN, Lv.VIEW_SHOP = "plan", "shopping"

local COLORS = { orange = "|cffff8040", yellow = "|cffffff00", green = "|cff40c040", gray = "|cff808080" }
-- Where a material comes from, short and in its own color (the user's choice): AH orange, Vendor blue.
local SOURCE_WORDS = { vendor = L["|cff59b3ffVendor|r"], auction = L["|cffff9933AH|r"], crafted = L["|cffccccccCraft it yourself|r"] }
Leveling.SOURCE_WORDS = SOURCE_WORDS
local KIND_WORDS = { known = L["|cff40ff40You know it|r"], starter = L["Comes with the profession"], trainer = L["Trainer"],
    vendor = L["Recipe from a "] .. SOURCE_WORDS.vendor, auction = L["Recipe on the "] .. SOURCE_WORDS.auction }

function Lv.Money(copper)
    return DufforthTweaksHelperDE and DufforthTweaksHelperDE.Money and DufforthTweaksHelperDE.Money(copper) or tostring(copper)
end

function Lv.SignedMoney(copper)
    if copper < 0 then return "|cff40ff40+" .. Lv.Money(-copper) .. "|r" end
    return Lv.Money(copper)
end

local function ItemIcon(id)
    return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- The game only knows an item's name once it has loaded it. Until then ask for it; the
-- watcher below redraws when it arrives (GET_ITEM_INFO_RECEIVED).
Lv.waitingForNames = false

local function ItemName(id)
    local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
    if name then return name end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    Lv.waitingForNames = true
    return DufforthTweaksHelperDE and DufforthTweaksHelperDE.MaterialName and DufforthTweaksHelperDE.MaterialName(id) or (L["Item "] .. id)
end

function Lv.BagCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    return GetItemCount and GetItemCount(id) or 0
end

-- What this character holds of an item and where (user, 2026-12-06: "the shoping list doesnt have what i already bought or
-- how many more items i need"): bags, bank (the game remembers the bank's last visit) and mail (the last mailbox opened).
function Lv.Held(id)
    local bags = Lv.BagCount(id)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    local withBank = count and tonumber(count(id, true)) or bags
    local mail = ((Lv.DB().mail or {})[DufforthTweaksHelperCrafting.Key()] or {})[id] or 0
    local bank = math.max(0, withBank - bags)
    return { bags = bags, bank = bank, mail = mail, total = bags + bank + mail }
end

-- The mailbox's attachments, saved per character when it opens or changes.
function Lv.SnapshotMail()
    if not (GetInboxNumItems and GetInboxItem) then return end
    local db = Lv.DB()
    db.mail = db.mail or {}
    local mail = {}
    for i = 1, (GetInboxNumItems() or 0) do
        for j = 1, 12 do
            local ok, _, id, _, n = pcall(GetInboxItem, i, j)
            if ok and type(id) == "number" then mail[id] = (mail[id] or 0) + (tonumber(n) or 1) end
        end
    end
    db.mail[DufforthTweaksHelperCrafting.Key()] = mail
end

-- The shopping list with what you hold: need, have, missing and the cost of the missing part only. Complete items last.
-- Returns the rows, the cost of what is missing, and whether everything is there.
function Leveling.ShoppingNeeds(plan)
    local out, cost = {}, 0
    for _, t in ipairs(Leveling.ShoppingList(plan)) do
        local held = Lv.Held(t.id)
        local missing = math.max(0, t.count - held.total)
        out[#out + 1] = { id = t.id, count = t.count, each = t.each, source = t.source, have = held.total, held = held,
            missing = missing, cost = (t.each or 0) * missing, done = missing == 0 }
        cost = cost + (t.each or 0) * missing
    end
    for i, t in ipairs(out) do t.order = i end
    table.sort(out, function(a, b)
        if a.done ~= b.done then return not a.done end
        if a.cost ~= b.cost then return a.cost > b.cost end
        return a.order < b.order
    end)
    local all = true
    for _, t in ipairs(out) do if not t.done then all = false end end
    return out, cost, all
end

-- Where the item is, split by place, for a hover.
function Lv.HeldTooltip(id)
    local h = Lv.Held(id)
    GameTooltip:AddDoubleLine(L["In your bags"], tostring(h.bags), 0.8, 0.8, 0.8, 1, 1, 1)
    if h.bank > 0 then GameTooltip:AddDoubleLine(L["In your bank"], tostring(h.bank), 0.8, 0.8, 0.8, 1, 1, 1) end
    if h.mail > 0 then GameTooltip:AddDoubleLine(L["In your mailbox"], tostring(h.mail), 0.8, 0.8, 0.8, 1, 1, 1) end
    if h.bank > 0 or h.mail > 0 then GameTooltip:AddDoubleLine(L["You have"], tostring(h.total), 1, 0.82, 0, 1, 1, 1) end
    return h
end

local function PlaceText(place)
    local npc = place.npc
    local where = npc[4] ~= "" and npc[4] or "?"
    -- Whole numbers only: the game's string.format errors on %d with a decimal like 63.1.
    if npc[5] then where = string.format("%s %d, %d", where, math.floor(npc[5] + 0.5), math.floor(npc[6] + 0.5)) end
    return npc[1], where
end

-- Places in the order to suggest them: the NPC you're talking to (or targeting), then ones in your
-- zone, then the rest (capitals first, as sorted). The user stood at Karn Stonehoof (Thunder Bluff)
-- while the plan named a trainer in Undercity (2026-11-12).
function Leveling.Nearest(places, here, talkingTo)
    local out, used = {}, {}
    local function take(test)
        for i, p in ipairs(places or {}) do
            if not used[i] and test(p) then out[#out + 1] = p; used[i] = true end
        end
    end
    if talkingTo then take(function(p) return p.npc[1] == talkingTo end) end
    if here and here ~= "" then take(function(p) return p.npc[4] == here end) end
    take(function() return true end)
    return out
end

-- The places that will deal with you at `skill`: some masters (Rogvar) only train from 200.
function Leveling.Open(places, skill)
    local talk, out = DufforthTweaksHelperLevelTalk or {}, {}
    for _, p in ipairs(places or {}) do
        if not skill or (talk[p.npc[1]] or 0) <= skill then out[#out + 1] = p end
    end
    return out
end

local function NearestPlaces(c)
    local talkingTo = UnitName and (UnitName("npc") or UnitName("target")) or nil
    local here = DufforthTweaksHelperLocale.ZoneName()
    return Leveling.Nearest(Leveling.Open(c.places, Lv.current.skill), here, talkingTo)
end

function Lv.LearnLine(c)
    if c.kind == "known" or c.kind == "starter" then return KIND_WORDS[c.kind] end
    local first = NearestPlaces(c)[1]
    local cost = Lv.Money(c.acquire)
    local name, where
    if first then name, where = PlaceText(first) end
    if c.kind == "trainer" then
        return first and string.format(L["Trainer %s, %s: %s"], name, where, cost) or (L["A trainer: "] .. cost)
    end
    if c.kind == "vendor" and first then return string.format(L["Recipe from %s, %s: %s"], name, where, cost) end
    return L["Recipe on the "] .. SOURCE_WORDS.auction .. ": " .. cost
end

-- What the list shows: plan steps, or recipes to learn then materials to buy.
function Lv.ShoppingRows(plan)
    local out = {}
    for _, s in ipairs(plan.steps) do
        if s.learning > 0 then out[#out + 1] = { learn = s } end
    end
    for _, t in ipairs((Leveling.ShoppingNeeds(plan))) do out[#out + 1] = { buy = t } end
    return out
end

local function AddPlaces(c)
    if c.kind == "auction" then GameTooltip:AddDoubleLine("    " .. SOURCE_WORDS.auction, Lv.Money(c.acquire), 0.8, 0.8, 0.8, 1, 1, 1) end
    for i, place in ipairs(NearestPlaces(c)) do
        if i > 4 then break end
        local name, where = PlaceText(place)
        local title = place.npc[2] ~= "" and (" <" .. place.npc[2] .. ">") or ""
        GameTooltip:AddDoubleLine("    " .. name .. title .. ", " .. where, Lv.Money(place.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if c.kind == "trainer" and not (c.places and c.places[1]) then GameTooltip:AddLine("    A " .. (Lv.current.chosen and Lv.current.chosen.name or "profession") .. " trainer", 0.8, 0.8, 0.8) end
    GameTooltip:AddLine(L["Trainer and vendor places are Classic estimates."], 0.6, 0.6, 0.6)
end

-- A trainer row: what to do, where, and what it asks for.
local function TrainerTexts(rank, place)
    local name, where
    if place then name, where = PlaceText(place) end
    local title
    if rank.how == "b" then
        title = place and string.format(L["Buy %s from %s"], rank.item, name) or string.format(L["Buy %s"], rank.item)
    elseif rank.how == "q" then
        title = place and string.format(L["Quest %s: %s"], rank.item, name) or string.format(L["Do the quest %s"], rank.item)
    else
        local profession = DufforthTweaksHelperLocale.Prof(rank.profession)
        local anyOne = string.find(rank.profession, "^[AEIOU]") and L["Train %s at an %s trainer"] or L["Train %s at a %s trainer"]
        title = place and string.format(L["Train %s: %s"], rank.name, name) or string.format(anyOne, rank.name, profession)
    end
    local needs = {}
    local mine = UnitLevel and UnitLevel("player")
    if rank.level > 0 then
        needs[#needs + 1] = string.format(L["level %d"], rank.level)
        if mine and mine > 0 and mine < rank.level then needs[#needs] = "|cffff5555" .. needs[#needs] .. string.format(L[" (you're %d)"], mine) .. "|r" end
    end
    if rank.skill > 0 then needs[#needs + 1] = string.format(L["skill %d"], rank.skill) end
    local need = #needs > 0 and (L["Needs "] .. table.concat(needs, ", ")) or ""
    return title, where, need
end

local function TrainerTooltip(rank)
    GameTooltip:AddLine(string.format(L["%s: next rank, %s"], DufforthTweaksHelperLocale.Prof(rank.profession), rank.name), 1, 0.82, 0)
    local _, _, need = TrainerTexts(rank, nil)
    if need ~= "" then GameTooltip:AddLine(need, 1, 1, 1, true) end
    for i, place in ipairs(rank.places) do
        if i > 5 then break end
        local name, where = PlaceText(place)
        GameTooltip:AddDoubleLine(name .. ", " .. where, place.cost > 0 and Lv.Money(place.cost) or "", 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if rank.places[1] then GameTooltip:AddLine(L["Click: the guide's arrow points there."], 0.45, 0.8, 1, true) end
    GameTooltip:AddLine(L["Classic places: Forever may have moved them."], 0.6, 0.6, 0.6, true)
end

function Lv.ShowRowTooltip(line)
    local row = line.row
    if not row or row.plain then return end
    if row.salt then
        GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:" .. row.salt) end
        GameTooltip:Show()
        return
    end
    if row.skipped then
        GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Skipped recipes"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Recipes you took out of this profession's plan. Click to bring them all back."], 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    if row.rank then
        GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
        if row.nextHeader then
            GameTooltip:SetText(L["After the next rank"], 1, 0.82, 0)
            GameTooltip:AddLine(string.format(L["What to craft from your skill to %d once you have %s. Recipes marked Learn are ones you don't know yet."], row.rank.to, row.rank.name), 1, 1, 1, true)
        else
            TrainerTooltip(row.rank)
        end
        GameTooltip:Show()
        return
    end
    if row.earlierHeader then
        GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Earlier steps"], 1, 0.82, 0)
        GameTooltip:AddLine(L["The plan from skill 1 to yours, for looking back. Click to open or fold."], 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if row.buy then
        local t = row.buy
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:" .. t.id) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L["Needed for this plan"], tostring(t.count), 0.45, 0.8, 1, 1, 1, 1)
        if t.missing ~= nil then
            Lv.HeldTooltip(t.id)
            GameTooltip:AddDoubleLine(L["Still to get"], tostring(t.missing), t.done and 0.4 or 1, t.done and 1 or 0.5, 0.4, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine(L["Cheapest from"], SOURCE_WORDS[t.source] or "?", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["Each"], Lv.Money(t.each or 0), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["All of them"], Lv.Money((t.each or 0) * (t.missing or t.count)), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:Show()
        return
    end
    if row.part then
        local part, s = row.part, row.partOf
        local need = part.count * s.crafts
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:" .. part.id) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format(L["For %s, skill %d to %d"], s.recipe[Lv.NAME], s.from, s.to), 0.45, 0.8, 1, true)
        GameTooltip:AddDoubleLine(L["Needed"], string.format(L["%d (%d a craft x %d crafts)"], need, part.count, s.crafts), 0.8, 0.8, 0.8, 1, 1, 1)
        Lv.HeldTooltip(part.id)
        if row.have then GameTooltip:AddDoubleLine(L["Counted for this step"], string.format("%d/%d", row.have, row.need), 0.8, 0.8, 0.8, 1, 1, 1) end
        if row.have and row.have < Lv.Held(part.id).total then GameTooltip:AddLine(L["The rest goes to later steps."], 0.6, 0.6, 0.6) end
        if row.have and row.have < row.need and Lv.Held(part.id).total > row.have then GameTooltip:AddLine(L["Earlier steps use the rest of what you hold."], 0.6, 0.6, 0.6) end
        GameTooltip:AddDoubleLine(L["Cheapest from"], SOURCE_WORDS[part.source] or "?", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["Each"], Lv.Money(part.each or 0), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["All of them"], Lv.Money((part.each or 0) * need), 0.8, 0.8, 0.8, 1, 1, 1)
        -- Is it really there to buy? An auction material nobody sold this week may not be listed now.
        if part.source == "auction" then
            local week = Lv.current.sold and Lv.current.sold[part.id] and Lv.current.sold[part.id][1] or 0
            if week > 0 then
                GameTooltip:AddDoubleLine(L["Sold at the auction house this week"], tostring(week), 0.8, 0.8, 0.8, 1, 1, 1)
            else
                GameTooltip:AddLine(L["|cffff8040Nobody sold it this week: check it is listed before you plan on it. Search it at the auction house."], 1, 1, 1, true)
            end
        end
        GameTooltip:Show()
        return
    end
    local s = row.learn or row.step
    local r, c = s.recipe, s.candidate
    if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:" .. r[Lv.PRODUCT]) end
    GameTooltip:AddLine(" ")
    if row.learn then
        GameTooltip:AddLine(L["Learn "] .. r[Lv.NAME] .. L[" for skill "] .. s.from .. " to " .. s.to, 0.45, 0.8, 1, true)
        AddPlaces(c)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddLine(string.format(L["Skill %d to %d: about %d crafts of %s"], s.from, s.to, s.crafts, r[Lv.NAME]), 0.45, 0.8, 1, true)
    GameTooltip:AddLine(string.format(L["|cffff8040Orange|r to %d, |cffffff00yellow|r to %d, |cff40c040green|r to %d, |cff808080gray|r from %d"],
        r[Lv.YELLOW], Leveling.Green(r), r[Lv.GRAY], r[Lv.GRAY]), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(string.format(L["Chance of a point at %d: %d%%"], s.from, math.floor(s.chance * 100 + 0.5)), 0.8, 0.8, 0.8)
    Lv.WhyTooltip(s)
    if s.prerequisite then
        GameTooltip:AddLine(string.format(L["Made first because %s needs it (step %d): cheaper than buying it at the auction house."], s.forStep.recipe[Lv.NAME], s.no or 0), 0.35, 1, 0.7, true)
    end
    GameTooltip:AddLine(L["Materials for one craft"], 0.45, 0.8, 1)
    for _, part in ipairs(c.parts) do
        GameTooltip:AddDoubleLine(string.format(L["    %dx %s (%s)"], part.count, ItemName(part.id), SOURCE_WORDS[part.source] or "?"),
            Lv.Money(part.each * part.count), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    GameTooltip:AddLine(L["This step"], 0.45, 0.8, 1)
    GameTooltip:AddDoubleLine(L["    Materials"], Lv.Money(s.materials), 0.8, 0.8, 0.8, 1, 1, 1)
    if s.back > 0 then GameTooltip:AddDoubleLine(L["    Selling what you make"], "-" .. Lv.Money(s.back), 0.8, 0.8, 0.8, 0.4, 1, 0.4) end
    if s.back > 0 then
        GameTooltip:AddLine(c.sale == "disenchant" and L["    Disenchant them on your enchanter and sell the dusts"]
            or s.atAH > 0 and string.format(L["    %d to the auction house (about %d sell a day), the rest to a vendor"], s.atAH, c.daily)
            or L["    All to a vendor: it doesn't sell fast at the auction house"], 0.6, 0.6, 0.6, true)
    end
    if s.learning > 0 then GameTooltip:AddDoubleLine(L["    Learning it"], Lv.Money(s.learning), 0.8, 0.8, 0.8, 1, 1, 1) end
    Lv.SellTooltip(s)
    GameTooltip:AddDoubleLine(L["    Total"], Lv.SignedMoney(s.cost), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddLine(L["Right-click: I can't learn this, plan something else."], 0.45, 0.8, 1, true)
    GameTooltip:AddLine(L["How to learn"], 0.45, 0.8, 1)
    if c.kind == "known" or c.kind == "starter" then
        GameTooltip:AddLine("    " .. KIND_WORDS[c.kind], 0.8, 0.8, 0.8)
    else
        AddPlaces(c)
    end
    GameTooltip:Show()
end

local COLOR_WORDS = { orange = L["orange"], yellow = L["yellow"], green = L["green"], gray = L["grey"] }
-- "buy it: grey, saves only 12s" / "craft: yellow, +skill".
function Lv.BuyReason(id, b)
    local name = ItemName and ItemName(id) or tostring(id)
    if b.why == "cast" then return string.format(L["    Buy %s: green, and a craft takes %ds (limit %ds)"], name, math.floor(b.cast + 0.5), Leveling.GREEN_MAX_CAST) end
    return string.format(L["    Buy %s: %s, saves only %s"], name, COLOR_WORDS[b.color] or b.color, Lv.Money(math.max(0, math.floor(b.saving))))
end
function Lv.CraftReason(dec)
    if dec.why == "skill" then return string.format(L["    Craft: %s, +skill (%s)"], COLOR_WORDS[dec.color] or dec.color, Leveling.Duration(math.ceil(dec.seconds))) end
    if dec.why == "big" then return string.format(L["    Craft: grey, but it saves %s"], Lv.Money(math.floor(dec.saving))) end
    if dec.why == "surplus" then return L["    Craft: grey, but the surplus sells fast for a profit"] end
    return string.format(L["    Craft: %s, saves %s"], COLOR_WORDS[dec.color] or dec.color, Lv.Money(math.floor(dec.saving)))
end

-- Why this recipe: cost per skill point, crafts, expected skill range, and the switch it skipped.
function Lv.WhyTooltip(s)
    local w = s.why
    if not w then return end
    GameTooltip:AddLine(L["Why this recipe"], 0.45, 0.8, 1)
    GameTooltip:AddDoubleLine(L["    Cost per skill point"], Lv.SignedMoney(math.floor(w.perPoint)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddLine(string.format(L["    About %d crafts for skill %d to %d (%d points, counting the chance of a point)"], w.crafts, w.from, w.to, w.points), 0.8, 0.8, 0.8, true)
    if w.ends == "gray" then GameTooltip:AddLine(L["    Used until it turns gray."], 0.8, 0.8, 0.8, true) end
    if s.seconds and s.seconds > 0 then
        GameTooltip:AddDoubleLine(L["    Crafting time"], Leveling.Duration(math.ceil(s.seconds)), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    for id, b in pairs(s.buy or {}) do
        GameTooltip:AddLine(Lv.BuyReason(id, b), 1, 0.82, 0.3, true)
    end
    if s.decision then GameTooltip:AddLine(Lv.CraftReason(s.decision), 0.35, 1, 0.7, true) end
    if s.prerequisite and s.points then
        GameTooltip:AddLine(string.format(L["    Gives about %d skill points while you make them (not taken off the steps below)."], math.floor(s.points + 0.5)), 0.35, 1, 0.7, true)
    end
    if w.kept then
        GameTooltip:AddLine(string.format(L["    Kept: the next option (%s) saves only %s, not worth changing recipe."], w.kept.name, Lv.Money(w.kept.saving)), 0.35, 1, 0.7, true)
    end
end

-- The three ways to sell a product side by side, with the week's auction sales, so the advice can be checked
-- (user, 2026-12-06: "IDK if is better to be sell on AH VENDOR OR DE ... if that item will be sold fast").
function Lv.SellTooltip(s)
    local adv = s.sell
    if not adv then return end
    GameTooltip:AddLine(string.format(L["Selling %d: the better way is %s"], adv.units,
        adv.best == "disenchant" and L["disenchanting"] or adv.best == "auction" and L["the auction house"] or L["the vendor"]), 0.45, 0.8, 1)
    GameTooltip:AddDoubleLine(L["    Vendor, each"], Lv.Money(adv.vendor), 0.8, 0.8, 0.8, 1, 1, 1)
    if adv.ah then
        GameTooltip:AddDoubleLine(L["    Auction house, each (after the cut)"], Lv.Money(math.floor(adv.ahNet)), 0.8, 0.8, 0.8, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine(L["    Auction house"], L["not listed in your prices"], 0.8, 0.8, 0.8, 1, 0.5, 0.5)
    end
    if adv.de > 0 then GameTooltip:AddDoubleLine(L["    Disenchant, each"], Lv.Money(math.floor(adv.de)), 0.8, 0.8, 0.8, 1, 1, 1) end
    GameTooltip:AddDoubleLine(L["    Sold at the auction house this week"], tostring(adv.week), 0.8, 0.8, 0.8, 1, 1, 1)
    if adv.week > 0 then
        GameTooltip:AddLine(string.format(L["    About %d a day. %s"], math.floor(adv.perDay + 0.5),
            adv.days and string.format(L["Your %d would take about %s to sell."], adv.units, Leveling.Duration(math.ceil(adv.days * 86400))) or ""), 0.6, 0.6, 0.6, true)
    end
    if not adv.fast then
        GameTooltip:AddLine(adv.week > 0 and L["    Too few sales to count on the auction house: the plan counts the vendor price."]
            or L["    Nobody sold it this week: the plan counts the vendor price."], 1, 0.6, 0.3, true)
    end
end

-- Past your cap, a recipe you don't have says when you can learn it.
local function LearnAt(s)
    local kind = s.candidate.kind
    if not Lv.current.nextRank or kind == "known" then return "" end
    if Lv.current.visit and Lv.current.visit[s.recipe[Lv.SPELL]] then return L["|cffff8040Learn before you leave.|r "] end
    return string.format(L["|cffff8040Learn at %d.|r "], s.recipe[Lv.LEARN])
end

-- Where a step's product goes, in two words.
function Lv.SellTag(s)
    local best = s.sell and s.sell.best
    if best == "disenchant" then return L["|cff59b3ffDE|r"] end
    if best == "auction" and s.atAH and s.atAH > 0 then return L["|cffff9933AH|r"] end
    return L["|cffccccccVendor|r"]
end

-- One line on how well a product sells: where, for how much, and this week's auction sales.
function Lv.SellWords(adv)
    if not adv then return "" end
    local where = adv.best == "disenchant" and L["Disenchant"] or adv.best == "auction" and L["Auction house"] or L["Vendor"]
    local sales = adv.week > 0 and string.format(L["%d sold this week"], adv.week) or L["no auction sales this week"]
    return string.format(L["%s, %s each; %s"], where, Lv.Money(math.floor(adv.value)), sales)
end

function Lv.Draw()
    local shopping = Lv.DB().view == Lv.VIEW_SHOP
    -- One money column: when any shown row has a button, every price ends left of the buttons.
    local anyButton = false
    for i = 1, Lv.VisibleRows() do
        local row = Lv.rows[i + Lv.offset]
        if row and not row.done and not row.earlierHeader then
            local id = RowItem(row)
            if row.craft or (id and (Lv.placeNow.auction or (Lv.placeNow.merchant and Lv.current.merchant and Lv.current.merchant[id] ~= nil))) then anyButton = true; break end
        end
    end
    for i, line in ipairs(Lv.lines) do
        local row = i <= Lv.VisibleRows() and Lv.rows[i + Lv.offset] or nil
        line.row = row
        line:SetShown(row ~= nil)
        -- Materials sit indented under their step, with a smaller icon.
        local indent = row and row.part and true or false
        local deep = row and row.nested and true or false -- a material of a material you craft
        local foldable = row and row.foldKey and not row.done and true or false
        line.fold:SetShown(foldable)
        -- Blocks of colour show what belongs together: a step is a navy band, its materials a darker block set in
        -- under it, headers a gold-tinted band (user, 2026-12-06: lines and spaces weren't enough to see the links).
        if line.band then
            line.band:ClearAllPoints()
            local r, g, b, a = 0, 0, 0, 0
            local left = 0
            if row and row.part then r, g, b, a = 0.03, 0.05, 0.10, 0.65; left = deep and 40 or 16
            elseif row and (row.plain or row.earlierHeader or row.rank or row.skipped) then r, g, b, a = 0.35, 0.28, 0.05, 0.28
            elseif row and row.done then r, g, b, a = 0.1, 0.1, 0.1, 0.35
            elseif row and row.step then
                if row.step.prerequisite then r, g, b, a = 0.12, 0.30, 0.22, 0.55 else r, g, b, a = 0.10, 0.20, 0.42, 0.55 end
            end
            line.band:SetPoint("TOPLEFT", left, 0); line.band:SetPoint("BOTTOMRIGHT", 0, 0)
            line.band:SetColorTexture(r, g, b, a)
        end
        if foldable then
            line.fold.icon:SetTexture(row.folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
            line.fold:ClearAllPoints(); line.fold:SetPoint("LEFT", indent and 8 or 2, 0)
        end
        if line.icon.SetDesaturated then line.icon:SetDesaturated(false) end
        line.icon:ClearAllPoints()
        local iconLeft = deep and 48 or (indent and 26 or (foldable and 18 or 2)) -- a step's icon makes room for its fold button
        line.icon:SetPoint("LEFT", iconLeft, 0)
        line.icon:SetSize(indent and 18 or 26, indent and 18 or 26)
        local textLeft = iconLeft + (indent and 18 or 26) + 6
        line.name:ClearAllPoints(); line.name:SetPoint("TOPLEFT", textLeft, -3)
        line.sub:ClearAllPoints(); line.sub:SetPoint("BOTTOMLEFT", textLeft, 4)
        local id = (row and not row.done and not row.earlierHeader) and RowItem(row) or nil
        local searchable = id ~= nil and (Lv.placeNow.auction or (Lv.placeNow.merchant and Lv.current.merchant and Lv.current.merchant[id] ~= nil)) or false
        local craft = (row and not row.done and row.craft) or nil -- never false: "false ~= nil" showed a stale Craft button on done rows
        if craft then
            line.rowButton:SetText(craft.label)
            line.rowButton:SetEnabled(craft.enabled and craft.run ~= nil)
        elseif searchable then
            line.rowButton:SetText(L["Search"])
            line.rowButton:SetEnabled(true)
        end
        searchable = searchable or craft ~= nil
        line.rowButton:SetShown(searchable)
        local right = (searchable or anyButton) and -66 or -4
        line.cost:ClearAllPoints(); line.cost:SetPoint("TOPRIGHT", right, -3)
        line.detail:ClearAllPoints(); line.detail:SetPoint("BOTTOMRIGHT", right, 4)
        local textWidth = line.textWidth - (searchable and 62 or 0) - (indent and 24 or 0) - (deep and 22 or 0) - ((foldable and not indent) and 16 or 0)
        line.name:SetWidth(textWidth); line.sub:SetWidth(textWidth)
        if row and row.plain then
            line.icon:SetTexture(row.plain.icon)
            line.name:SetText(row.plain.name); line.sub:SetText(row.plain.sub or "")
            line.cost:SetText(""); line.detail:SetText("")
        elseif row and row.salt then
            line.icon:SetTexture(ItemIcon(row.salt))
            line.name:SetText(ItemName(row.salt))
            line.sub:SetText(row.left and row.left > 0 and (L["Cooldown: ready in "] .. Leveling.Duration(row.left)) or L["|cff40c040Ready|r"])
            line.cost:SetText(""); line.detail:SetText("")
        elseif row and row.cooldown then
            local s, r = row.step, row.step.recipe
            line.icon:SetTexture(ItemIcon(r[Lv.PRODUCT]))
            line.name:SetText(r[Lv.NAME])
            line.sub:SetText((row.left and row.left > 0) and (L["Cooldown: ready in "] .. Leveling.Duration(row.left)) or L["|cff40c040Ready|r"])
            line.cost:SetText(Lv.Money(s.materials)); line.detail:SetText(L["materials"])
        elseif row and row.profit then
            local s, r = row.step, row.step.recipe
            local adv = s.sell
            line.icon:SetTexture(ItemIcon(r[Lv.PRODUCT]))
            line.name:SetText(r[Lv.NAME])
            line.sub:SetText(Lv.SellWords(adv))
            line.cost:SetText("|cff40ff40+" .. Lv.Money(row.profit) .. "|r"); line.detail:SetText(L["a craft"])
        elseif row and row.skipped then
            line.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
            line.name:SetText(string.format(L["|cffffd100Skipped recipes: %d|r"], row.skipped))
            line.sub:SetText(L["Click to bring them back into the plan."])
            line.cost:SetText(""); line.detail:SetText("")
        elseif row and row.nextHeader then
            line.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
            line.name:SetText(string.format(L["|cffffd100Next rank, after you train %s:|r"], row.rank.name))
            line.sub:SetText(row.why or (row.rank.how == "t" and row.rank.places[1]
                and string.format(L["Learn all you need from %s in that one visit."], row.rank.places[1].npc[1])
                or string.format(L["What to craft up to %d once you have it."], row.rank.to)))
            line.cost:SetText(""); line.detail:SetText("")
        elseif row and row.rank then
            local title, where, need = TrainerTexts(row.rank, row.trainer)
            line.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
            line.name:SetText(title)
            line.sub:SetText(where and (where .. ". " .. need) or need)
            local cost = row.trainer and row.trainer.cost or 0
            line.cost:SetText(cost > 0 and Lv.Money(cost) or "")
            line.detail:SetText(row.trainer and row.trainer.npc[5] and L["click: arrow"] or "")
        elseif row and row.earlierHeader then
            local open = Lv.DB().showEarlier
            line.icon:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
            line.name:SetText(string.format(L["|cffffd100Earlier steps|r |cffaaaaaa(1-%d, %d steps)|r"], row.to, row.count))
            line.sub:SetText(open and L["What the plan had you craft before your skill. Click to fold."] or L["Click to see what the plan had you craft before your skill."])
            line.cost:SetText(""); line.detail:SetText("")
        elseif row and row.done then
            local s, r = row.step, row.step.recipe
            line.icon:SetTexture(ItemIcon(r[Lv.PRODUCT])); line.icon:SetDesaturated(true)
            line.name:SetText(string.format(L["|cff808080%d-%d  %s|r"], s.from, s.to, r[Lv.NAME]))
            line.sub:SetText(string.format(L["|cff808080%d crafts. %s|r"], s.crafts, Lv.LearnLine(s.candidate)))
            line.cost:SetText("|cff40c040Done|r"); line.detail:SetText("")
        elseif row and row.part then
            local part, s = row.part, row.partOf
            local need, have = row.need, row.have
            line.icon:SetTexture(ItemIcon(part.id))
            line.name:SetText(string.format(L["|cffffffff%dx|r %s"], need, ItemName(part.id)))
            if row.nested then
                line.sub:SetText(string.format(L["For %d %s you make: %d each, %s, %s each"], row.crafts, ItemName(row.nested.id), part.count,
                    SOURCE_WORDS[part.source] or "?", Lv.Money(part.each or 0)))
            else
                line.sub:SetText(string.format(L["%d a craft, %s, %s each"], part.count, SOURCE_WORDS[part.source] or "?", Lv.Money(part.each or 0)))
            end
            line.cost:SetText(Lv.Money((part.each or 0) * need))
            line.detail:SetText(string.format(have >= need and "|cff40c040%d/%d|r" or "|cffffffff%d|r/%d", have, need))
            if row.made then
                line.sub:SetText(L["|cff59ffb0You make these in the step above.|r"])
                line.cost:SetText("")
            end
        elseif row and row.buy then
            local t = row.buy
            line.icon:SetTexture(ItemIcon(t.id))
            if t.missing == nil then -- a leftover: just the amount
                line.name:SetText(string.format(L["|cffffffff%dx|r %s"], t.count, ItemName(t.id)))
                line.sub:SetText(string.format(L["%s, %s each"], SOURCE_WORDS[t.source] or "?", Lv.Money(t.each or 0)))
                line.cost:SetText(Lv.Money((t.each or 0) * t.count))
                line.detail:SetText("")
            elseif t.done then -- complete: green, and nothing to pay
                line.name:SetText(string.format(L["|cff40c040%s %d/%d|r"], ItemName(t.id), t.have, t.count))
                line.sub:SetText(L["|cff40c040You have all of it.|r"])
                line.cost:SetText("")
                line.detail:SetText(string.format("|cff40c040%d/%d|r", t.have, t.count))
            else
                line.name:SetText(string.format(L["|cffffffff%s|r %d/%d - need %d"], ItemName(t.id), t.have, t.count, t.missing))
                line.sub:SetText(string.format(L["%s, %s each"], SOURCE_WORDS[t.source] or "?", Lv.Money(t.each or 0)))
                line.cost:SetText(Lv.Money(t.cost))
                line.detail:SetText(string.format("|cffffffff%d|r/%d", t.have, t.count))
            end
        elseif row and row.learn then
            local s = row.learn
            line.icon:SetTexture(ItemIcon(s.recipe[Lv.RECIPE_ITEM] > 0 and s.recipe[Lv.RECIPE_ITEM] or s.recipe[Lv.PRODUCT]))
            line.name:SetText("|cffffd100Learn|r " .. s.recipe[Lv.NAME])
            line.sub:SetText(LearnAt(s) .. Lv.LearnLine(s.candidate))
            line.cost:SetText(Lv.Money(s.learning))
            line.detail:SetText("")
        elseif row then
            local s, r = row.step, row.step.recipe
            line.icon:SetTexture(ItemIcon(r[Lv.PRODUCT]))
            if s.prerequisite then
                line.name:SetText(string.format(L["|cff59ffb0Make first|r  %s%s|r"], COLORS[s.color], r[Lv.NAME]))
                line.sub:SetText(string.format(L["|cffffffff%d crafts,|r used in step %d. %s"], s.crafts, s.no or 0, Lv.LearnLine(s.candidate)))
                line.detail:SetText(string.format(L["|cff59ffb0+%d skill|r"], math.floor((s.points or 0) + 0.5)))
            else
                line.name:SetText(string.format(L["|cffffd100Step %d|r  |cffbbbbbb%d-%d|r  %s%s|r"], s.no or 0, s.shownFrom or s.from, s.to, COLORS[s.color], r[Lv.NAME]))
                line.sub:SetText(LearnAt(s) .. (s.shownFrom and string.format(L["|cffffffff%d crafts left|r (skill %d done). %s"], s.crafts, s.from, Lv.LearnLine(s.candidate))
                    or string.format(L["|cffffffff%d crafts.|r %s"], s.crafts, Lv.LearnLine(s.candidate))))
                line.detail:SetText(s.back > 0 and (Lv.Money(s.back) .. " " .. Lv.SellTag(s)) or "")
            end
            line.cost:SetText(Lv.Money(s.materials + s.learning))
        end
    end
    local last = math.min(Lv.offset + Lv.VisibleRows(), #Lv.rows)
    Lv.panel.pageText:SetText(#Lv.rows > Lv.VisibleRows() and string.format(L["%d-%d of %d"], Lv.offset + 1, last, #Lv.rows) or "")
    Lv.panel.up:SetEnabled(Lv.offset > 0)
    Lv.panel.down:SetEnabled(last < #Lv.rows)
    -- A two-way toggle: both stay clickable, the open view is shown selected (was: disabled = open).
    Lv.panel.planButton.dthSelected, Lv.panel.shopButton.dthSelected = not shopping, shopping
    local ui = DufforthTweaksHelperUI
    if ui and ui.Select then ui.Select(Lv.panel.planButton, not shopping); ui.Select(Lv.panel.shopButton, shopping) end
    local action = Lv.current.action
    Lv.panel.action:SetShown(action ~= nil and action.label ~= nil)
    if action and action.label then
        Lv.panel.action:SetText(action.label)
        Lv.panel.action:SetEnabled(action.enabled and action.run ~= nil)
    end
end

function Lv.Scroll(by)
    Lv.offset = math.max(0, math.min(Lv.offset + by, #Lv.rows - Lv.VisibleRows()))
    Lv.Draw()
end

function Lv.Market()
    return DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
end

Lv.GATHERING = Lv.GATHERING_NAMES -- levels by gathering, not crafting

-- ---- Where you are: vendor, auction house, profession window ----
Lv.busyUntil = 0
Lv.STATUS_SECONDS = 8
Leveling.where = Lv.placeNow

function Lv.Now() return (GetTime and GetTime()) or 0 end

local Have = Lv.BagCount

function Lv.ReadMerchant()
    local out = {}
    -- Forever: C_MerchantFrame.GetItemInfo(index) -> { price, stackCount, numAvailable, isPurchasable, hasExtendedCost, ... }
    local get = C_MerchantFrame and C_MerchantFrame.GetItemInfo
    if not (GetMerchantNumItems and get) then return out end
    for i = 1, GetMerchantNumItems() or 0 do
        local ok, r = pcall(get, i)
        r = ok and type(r) == "table" and r or {}
        local id = GetMerchantItemID and GetMerchantItemID(i)
        if not id and GetMerchantItemLink then id = tonumber(string.match(GetMerchantItemLink(i) or "", "item:(%d+)")) end
        if id and type(r.price) == "number" and r.price > 0 and r.hasExtendedCost ~= true and r.isPurchasable ~= false and not out[id] then
            out[id] = { index = i, price = r.price, bundle = r.stackCount or 1, available = r.numAvailable or -1 }
        end
    end
    return out
end

-- Buys the list, stopping when your money runs out. Returns copper spent and whether money ran short.
local function BuyFromMerchant(buys)
    local money = GetMoney and GetMoney() or math.huge
    local spent, short = 0, false
    for _, b in ipairs(buys) do
        local purchases = b.purchases
        if b.price > 0 then purchases = math.min(purchases, math.floor((money - spent) / b.price)) end
        if purchases < b.purchases then short = true end
        if purchases > 0 then
            if b.bundle > 1 then
                for _ = 1, purchases do BuyMerchantItem(b.index) end
            else
                local stack = math.max(1, (GetMerchantItemMaxStack and GetMerchantItemMaxStack(b.index)) or 20)
                local left = purchases
                while left > 0 do
                    local n = math.min(left, stack)
                    BuyMerchantItem(b.index, n)
                    left = left - n
                end
            end
            spent = spent + purchases * b.price
        end
    end
    return spent, short
end

-- Opens one item in the game's own auction house, so you buy with the game's buttons. By item ID
-- first (its own page, never a look-alike name), else by typing its name into the search box.
-- Returns true, or nil and why not.
local function SearchAuctionHouse(id)
    local frame = AuctionHouseFrame
    local AH = C_AuctionHouse
    local key = AH and AH.MakeItemKey and AH.MakeItemKey(id)
    if frame and key and frame.SelectBrowseResult and AH.GetItemKeyInfo and AH.GetItemKeyInfo(key) then
        if pcall(frame.SelectBrowseResult, frame, { itemKey = key, minPrice = 0, totalQuantity = 0 }) then
            if AH.SendSearchQuery then
                local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
                pcall(AH.SendSearchQuery, key, { { sortOrder = order, reverseSort = false } }, true)
            end
            return true
        end
    end
    local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
    if not name then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil, L["The game is still loading this item. Click Search again in a moment."]
    end
    if frame and frame.SearchBar then
        if frame.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
            pcall(frame.SetDisplayMode, frame, AuctionHouseFrameDisplayMode.Buy)
        end
        local bar = frame.SearchBar
        if bar.SetSearchText then bar:SetSearchText(name) elseif bar.SearchBox then bar.SearchBox:SetText(name) end
        if bar.StartSearch then bar:StartSearch(); return true end
    end
    if BrowseName and AuctionFrameBrowse_Search then
        BrowseName:SetText(name)
        AuctionFrameBrowse_Search()
        return true
    end
    return nil, L["Couldn't reach the auction house search. Search for "] .. name .. L[" by hand."]
end

local function SpellOf(link)
    return link and tonumber(string.match(link, "enchant:(%d+)") or string.match(link, "spell:(%d+)"))
end

-- The recipe in the open profession window: { craft = function(count), available, once }.
function Lv.FindOpenRecipe(spell, name)
    if GetNumTradeSkills and GetTradeSkillInfo and DoTradeSkill then
        for i = 1, GetNumTradeSkills() or 0 do
            local skillName, kind, available = GetTradeSkillInfo(i)
            if kind ~= "header" then
                local id = SpellOf(GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i))
                if id == spell or (not id and skillName == name) then
                    return { available = tonumber(available) or 0, source = L["trade skill window"], craft = function(n) DoTradeSkill(i, n) end }
                end
            end
        end
    end
    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.CraftRecipe then
        local info = C_TradeSkillUI.GetRecipeInfo(spell)
        if info and info.learned ~= false then
            return { available = tonumber(info.numAvailable) or 0, source = L["profession window"], craft = function(n) C_TradeSkillUI.CraftRecipe(spell, n) end }
        end
    end
    -- Enchanting's older Craft window makes one per click.
    if GetNumCrafts and GetCraftInfo and DoCraft then
        for i = 1, GetNumCrafts() or 0 do
            local craftName, _, kind, available = GetCraftInfo(i)
            if kind ~= "header" then
                local id = SpellOf((GetCraftRecipeLink and GetCraftRecipeLink(i)) or (GetCraftItemLink and GetCraftItemLink(i)))
                if id == spell or (not id and craftName == name) then
                    return { available = tonumber(available) or 0, source = L["craft window"], once = true, craft = function() DoCraft(i) end }
                end
            end
        end
    end
end

-- Free slots in your normal bags (not profession bags, which only take their own goods).
function Lv.FreeSlots()
    local free, any = 0, false
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local n, family
        if C_Container and C_Container.GetContainerNumFreeSlots then n, family = C_Container.GetContainerNumFreeSlots(bag)
        elseif GetContainerNumFreeSlots then n, family = GetContainerNumFreeSlots(bag) end
        if n then any = true; if (family or 0) == 0 then free = free + n end end
    end
    return any and free or nil
end

function Lv.StackSize(id)
    local size = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
    if not size and GetItemInfo then size = select(8, GetItemInfo(id)) end
    return tonumber(size) or 1 -- unknown: count one per slot, the safe guess
end

function Lv.Casting()
    return (UnitCastingInfo and UnitCastingInfo("player")) and true or false
end

-- Opens a row's item on the auction house and says how many to buy.
-- Turns the vendor window to the page with that item and lights up its slot for a few seconds.
local glow, glowTexture
local function ShowAtVendor(index)
    if not (MerchantFrame and MerchantFrame_Update) then return false end
    local per = MERCHANT_ITEMS_PER_PAGE or 10
    MerchantFrame.page = math.ceil(index / per)
    MerchantFrame_Update()
    local slot = _G[L["MerchantItem"] .. ((index - 1) % per + 1)]
    local button = slot and (slot.ItemButton or _G[L["MerchantItem"] .. ((index - 1) % per + 1) .. "ItemButton"]) or slot
    if button then
        glow = glow or CreateFrame("Frame")
        glow:SetParent(button); glow:ClearAllPoints(); glow:SetAllPoints(button)
        if glow.SetFrameLevel and button.GetFrameLevel then glow:SetFrameLevel((button:GetFrameLevel() or 0) + 5) end
        glowTexture = glowTexture or glow:CreateTexture(nil, "OVERLAY")
        glowTexture:SetTexture("Interface\\Buttons\\CheckButtonHilight"); glowTexture:SetBlendMode("ADD")
        glowTexture:SetAllPoints(glow)
        glow:Show()
        local shown = glow
        if C_Timer then C_Timer.After(5, function() shown:Hide() end) end
    end
    return true
end

-- At a vendor: finds the row's item in the vendor window. At the auction house: opens it there.
function Lv.SearchRow(row)
    local id, need = RowItem(row)
    if not id then return end
    local missing = math.max(0, need - Lv.BagCount(id))
    if Lv.placeNow.merchant then
        local m = (Lv.current.merchant or Lv.ReadMerchant())[id]
        if not m then
            Lv.current.status = { at = Lv.Now(), text = L["|cffffd100This vendor doesn't sell "] .. ItemName(id) .. ".|r" }
        else
            local unit = Lv.Money(math.floor(m.price / math.max(1, m.bundle) + 0.5))
            local shown = ShowAtVendor(m.index)
            Lv.current.status = { at = Lv.Now(), text = string.format(L["|cffffd100%s:|r %s each here, buy %d more%s."], ItemName(id), unit, missing,
                shown and L[" (lit up in the vendor window)"] or "") }
        end
        Leveling.Refresh()
        return
    end
    if not Lv.placeNow.auction then return end
    local ok, why = SearchAuctionHouse(id)
    if ok then
        Lv.current.status = { at = Lv.Now(), text = string.format(L["|cffffd100%s:|r buy %d more%s."], ItemName(id), missing,
            missing > 0 and "" or L[", you already have enough"]) }
    else
        Lv.current.status = { at = Lv.Now(), text = "|cffff5555" .. why .. "|r" }
    end
    Leveling.Refresh()
end
Leveling.SearchRow = Lv.SearchRow
Leveling.FindOpenRecipe = Lv.FindOpenRecipe -- the Disenchant tab's Craft button
Leveling.BagCount = Lv.BagCount
Leveling.SearchAuctionHouse = SearchAuctionHouse
function Leveling.Where() return Lv.placeNow end

-- The one button that fits where you are: { label, enabled, notice, tip = { lines }, run }.
-- A vendor comes first, then the auction house, then your profession window.
function Lv.BuildAction(plan)
    if not plan or #plan.steps == 0 then return nil end
    local busy = Lv.Now() < Lv.busyUntil
    if Lv.placeNow.merchant then
        local buys, total = Leveling.VendorPlan(Leveling.ShoppingList(plan), Have, Lv.ReadMerchant())
        if #buys == 0 then
            return { label = L["Buy"], enabled = false, notice = L["This vendor sells nothing you still need for the plan."],
                tip = { L["This vendor sells nothing you still need for the plan, or sells it dearer than the list."] } }
        end
        local tip = { L["Buys what you still need from this vendor, minus what's in your bags:"] }
        for _, b in ipairs(buys) do tip[#tip + 1] = { string.format(L["%dx %s"], b.units, ItemName(b.id)), Lv.Money(b.cost) } end
        tip[#tip + 1] = { L["Total"], Lv.Money(total) }
        local short = GetMoney and GetMoney() < total
        if short then tip[#tip + 1] = L["|cffff5555You don't have enough money for all of it: it buys in this order until it runs out.|r"] end
        return {
            label = string.format(L["Buy %d items"], #buys), enabled = not busy, tip = tip,
            notice = string.format(L["|cffffd100This vendor sells %d things you need: %s.|r Hover Buy for the list."], #buys, Lv.Money(total)),
            run = function()
                local spent, ranShort = BuyFromMerchant(buys)
                Lv.busyUntil = Lv.Now() + 2 -- until your bags update, so a second click can't buy twice
                return string.format(L["Bought for %s%s."], Lv.Money(spent), ranShort and L[", then ran out of money"] or "")
            end,
        }
    end
    if Lv.placeNow.auction then return { notice = L["Click Search on a material, or the row itself, to open it on the auction house."] } end
    if Lv.placeNow.tradeSkill then return { notice = L["Click Craft on a step to craft it."] } end
end

-- How many crafts your bags have materials for, from the recipe data (mats are id, count pairs).
function Lv.CanMake(recipe)
    local mats, best = recipe[Lv.MATS] or {}, nil
    for i = 1, #mats - 1, 2 do
        local n = math.floor(Lv.BagCount(mats[i]) / math.max(1, mats[i + 1]))
        best = best and math.min(best, n) or n
    end
    return best or 0
end
Leveling.CanMake = Lv.CanMake
