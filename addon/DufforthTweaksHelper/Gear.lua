-- Dufforth Tweaks Helper, class tab Gear view: upgrades for what you wear, from the auction house
-- and from quests you can do now (user, 2026-11-12: "recommend replacement for my current gear with
-- upgrades from AH and quest items I can go for").
--
-- Stats come from the game itself (C_Item.GetItemStats), so they match Forever. Each item gets
-- points: every stat times how much it helps your class (the consumables' class weights), weapon
-- damage per second times 14 attack power, and armor. An upgrade beats what you wear in that slot.
-- Candidates: AH gear the price data covers (GearData.lua) at or a bit below your level, and the
-- gear rewards of quests for your level, side and class that you haven't done (ZoneData.lua).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Gear = {}
DufforthTweaksHelperGear = Gear

local LEVEL_WINDOW = 8 -- AH items needing up to this many levels below yours
local QUEST_BELOW, QUEST_ABOVE = 3, 3
local MIN_GAIN = 1.5 -- points: smaller differences aren't worth the money or the trip
local AP_PER_DPS = 14

-- Item stats from the game -> the advice's stat names.
local STAT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_ATTACK_POWER_SHORT = "ap",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap", ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", RESISTANCE0_NAME = "armor",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps",
}
Gear.STAT_KEYS = STAT_KEYS

-- Inventory type -> the slots it can go in.
local SLOTS = { [1] = { 1 }, [2] = { 2 }, [3] = { 3 }, [5] = { 5 }, [20] = { 5 }, [6] = { 6 }, [7] = { 7 }, [8] = { 8 },
    [9] = { 9 }, [10] = { 10 }, [11] = { 11, 12 }, [12] = { 13, 14 }, [16] = { 15 }, [13] = { 16 }, [17] = { 16 },
    [21] = { 16 }, [22] = { 17 }, [14] = { 17 }, [23] = { 17 }, [15] = { 18 }, [25] = { 18 }, [26] = { 18 }, [28] = { 18 } }
Gear.SLOTS = SLOTS
local SLOT_NAMES = { [1] = L["Head"], [2] = L["Neck"], [3] = L["Shoulder"], [5] = L["Chest"], [6] = L["Waist"], [7] = L["Legs"], [8] = L["Feet"],
    [9] = L["Wrist"], [10] = L["Hands"], [11] = L["Ring"], [12] = L["Ring"], [13] = L["Trinket"], [14] = L["Trinket"], [15] = L["Back"],
    [16] = L["Main hand"], [17] = L["Off hand"], [18] = L["Ranged"] }
Gear.SLOT_NAMES = SLOT_NAMES
local EQUIP_LOC = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 20,
    INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
    INVTYPE_TRINKET = 12, INVTYPE_CLOAK = 16, INVTYPE_WEAPON = 13, INVTYPE_2HWEAPON = 17, INVTYPE_WEAPONMAINHAND = 21,
    INVTYPE_WEAPONOFFHAND = 22, INVTYPE_SHIELD = 14, INVTYPE_HOLDABLE = 23, INVTYPE_RANGED = 15, INVTYPE_THROWN = 25,
    INVTYPE_RANGEDRIGHT = 26, INVTYPE_RELIC = 28 }
Gear.EQUIP_LOC = EQUIP_LOC

-- What each class can wear: armor subclasses (0 misc, 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield)
-- and weapon subclasses (0/1 axe, 2 bow, 3 gun, 4/5 mace, 6 polearm, 7/8 sword, 10 staff, 13 fist,
-- 15 dagger, 16 thrown, 18 crossbow, 19 wand). Plate and mail come at level 40 (Classic).
local function Set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end
local ARMOR = {
    WARRIOR = { base = Set({ 0, 1, 2, 3, 6 }), at40 = 4 }, PALADIN = { base = Set({ 0, 1, 2, 3, 6, 7 }), at40 = 4 },
    HUNTER = { base = Set({ 0, 1, 2 }), at40 = 3 }, SHAMAN = { base = Set({ 0, 1, 2, 6, 9 }), at40 = 3 },
    ROGUE = { base = Set({ 0, 1, 2 }) }, DRUID = { base = Set({ 0, 1, 2, 8 }) },
    MAGE = { base = Set({ 0, 1 }) }, PRIEST = { base = Set({ 0, 1 }) }, WARLOCK = { base = Set({ 0, 1 }) },
}
local WEAPONS = {
    WARRIOR = Set({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }), PALADIN = Set({ 0, 1, 4, 5, 6, 7, 8 }),
    HUNTER = Set({ 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }), ROGUE = Set({ 2, 3, 4, 7, 13, 15, 16, 18 }),
    PRIEST = Set({ 4, 10, 15, 19 }), SHAMAN = Set({ 0, 1, 4, 5, 10, 13, 15 }), MAGE = Set({ 7, 10, 15, 19 }),
    WARLOCK = Set({ 7, 10, 15, 19 }), DRUID = Set({ 4, 5, 10, 13, 15 }),
}
local WEAPON, ARMOR_CLASS = 2, 4

function Gear.CanWear(class, level, itemClass, subclass)
    if itemClass == ARMOR_CLASS then
        local a = ARMOR[class]
        return a and (a.base[subclass] or (a.at40 == subclass and level >= 40)) and true or false
    elseif itemClass == WEAPON then
        return WEAPONS[class] and WEAPONS[class][subclass] or false
    end
    return false
end

-- stats = { [game stat key] = amount } -> { str = .., dps = .. }
function Gear.Normalize(raw)
    local out = {}
    for key, value in pairs(raw or {}) do
        local name = STAT_KEYS[key]
        if name and type(value) == "number" then out[name] = (out[name] or 0) + value end
    end
    return out
end

-- ---- Spell damage by school (user, 2026-11-13: a warlock casts fire and shadow, not frost or nature) ----
-- The school shows only in the tooltip ("Increases damage done by Frost spells..." or "+9 Shadow Spell Damage"),
-- so the advice reads those lines and counts only the schools your class casts.
local SCHOOLS = {
    MAGE = { Fire = true, Frost = true, Arcane = true }, WARLOCK = { Shadow = true, Fire = true },
    PRIEST = { Shadow = true, Holy = true }, SHAMAN = { Nature = true, Fire = true, Frost = true },
    DRUID = { Nature = true, Arcane = true }, PALADIN = { Holy = true },
}
Gear.SCHOOLS = SCHOOLS

-- Spell damage that helps your class from an item's tooltip lines, or nil when it has none (then the
-- game's stats are kept as they are).
function Gear.SchoolSpellDamage(lines, class, schools)
    local mine, found, total = schools or SCHOOLS[class] or {}, false, 0
    for _, line in ipairs(lines or {}) do
        local text = type(line) == "table" and line.leftText or line
        if type(text) == "string" then
            local school, amount = string.match(text, "Increases damage done by (%a+) spells and effects by up to (%d+)")
            if not school then amount, school = string.match(text, "^%+(%d+) (%a+) Spell Damage") end
            if school and SCHOOLS.MAGE[school] == nil and SCHOOLS.PRIEST[school] == nil and SCHOOLS.SHAMAN[school] == nil
                and SCHOOLS.DRUID[school] == nil then school = nil end -- not a school name
            local generic = string.match(text, "Increases damage and healing done by magical spells and effects by up to (%d+)")
                or string.match(text, "^%+(%d+) Spell Damage and Healing") or string.match(text, "^%+(%d+) Damage and Healing Spells")
            if generic then found, total = true, total + tonumber(generic)
            elseif school and amount then
                found = true
                if mine[school] then total = total + tonumber(amount) end
            end
        end
    end
    if not found then return nil end
    return total
end

-- The advice's stats with spell damage counted for your class's schools only.
function Gear.ApplySchools(stats, lines, class, schools)
    local sp = Gear.SchoolSpellDamage(lines, class, schools)
    if sp ~= nil then stats.sp = sp end
    return stats
end

local function TooltipLines(id)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    return ok and data and data.lines or nil
end

-- The spec the advice is rated for now, or nil (then the class weights): see GearSpec.lua.
local function CurrentSpec(class)
    local GS = DufforthTweaksHelperGearSpec
    if not (GS and GS.Current) then return nil end
    local ok, spec = pcall(GS.Current, class)
    return ok and spec or nil
end
local function Allows(spec, info)
    local GS = DufforthTweaksHelperGearSpec
    return not (spec and GS) or GS.Allows(spec, info.inv, info.class == WEAPON and info.subclass or nil)
end

-- Points for a class, or for a spec when given (its own weights, weapon kind rules); ranged = the ranged slot
-- (its damage counts through ranged attack power). item = { inv, sub } tells the weapon kind.
function Gear.Score(stats, class, ranged, spec, item)
    local weights = DufforthTweaksHelperConsumables and DufforthTweaksHelperConsumables.WEIGHTS or {}
    local w = spec and spec.weights or weights[class] or weights.WARRIOR or {}
    local GS = DufforthTweaksHelperGearSpec
    local kind = spec and item and GS and GS.Kind(item.inv, item.sub) or nil
    local total = kind and spec.bonus[kind] or 0
    for key, value in pairs(stats) do
        if key == "dps" then
            local per = ranged and (w.rap or 0) or (w.ap or 0)
            total = total + value * AP_PER_DPS * per * ((spec and GS) and GS.DpsMult(spec, kind) or 1)
        else
            total = total + (w[key] or 0) * value
        end
    end
    return total
end

-- equipped = { [slot] = { score, name, invType } }; candidates = { { id, inv, score, source... } }.
-- -> list of { slot, candidate, gain, current } best per slot and source (auction / quest).
function Gear.Upgrades(candidates, equipped, spec)
    local best = {}
    for _, c in ipairs(candidates) do
        local slots = SLOTS[c.inv]
        if slots then
            -- Rings and trinkets: compare with the weaker of your two.
            local slot, current = nil, nil
            local main, off = equipped[16], equipped[17]
            if spec and spec.twoHand and c.inv == 17 and main and main.inv and main.inv ~= 17 then
                -- A two-handed spec weighs the two-hander against the one-hander and whatever is in the other hand.
                slots = {}
                slot = 16
                current = { score = main.score + (off and off.score or 0), name = main.name .. (off and (" + " .. off.name) or ""),
                    norm = main.norm }
            end
            for _, s in ipairs(slots) do
                local e = equipped[s]
                local fits = true
                if s == 16 and e and e.inv then fits = (c.inv == 17) == (e.inv == 17) end -- two-hander for two-hander
                if s == 17 and e and e.inv then fits = (c.inv == 14) == (e.inv == 14) end -- shield for shield
                if s == 17 and not e then fits = c.inv == 14 or c.inv == 23 end
                if s == 17 and equipped[16] and equipped[16].inv == 17 then fits = false end -- a two-hander fills both hands
                if fits and (not current or (e and e.score or 0) < current.score) then slot, current = s, e or { score = 0, name = "nothing" } end
            end
            if slot then
                local gain = c.score - current.score
                if gain >= MIN_GAIN then
                    local key = slot .. ":" .. c.source
                    if not best[key] or gain > best[key].gain or (gain == best[key].gain and (c.price or 0) < (best[key].candidate.price or 0)) then
                        best[key] = { slot = slot, candidate = c, gain = gain, current = current }
                    end
                end
            end
        end
    end
    local out = {}
    for _, b in pairs(best) do out[#out + 1] = b end
    table.sort(out, function(a, b)
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.candidate.source < b.candidate.source
    end)
    return out
end

-- Quests that reward gear, for your level, side and class, not done: { { id, title, level, zone, giver, x, y, items } }.
function Gear.QuestRewards(zones, level, side, classBit, done)
    local out = {}
    for zone, z in pairs(zones or {}) do
        for _, q in ipairs(z.q or {}) do
            local rewards = q[15]
            if rewards and #rewards > 0 and q[4] <= level and q[3] >= level - QUEST_BELOW and q[3] <= level + QUEST_ABOVE
                and (q[5] == "" or q[5] == side) and (q[13] == 0 or not classBit or math.floor(q[13] / classBit) % 2 == 1)
                and q[12] ~= "dungeon" and q[12] ~= "raid" and not (done and done(q[1])) then
                out[#out + 1] = { id = q[1], title = q[2], level = q[3], zone = zone, giver = q[9], x = q[10], y = q[11], items = rewards }
            end
        end
    end
    return out
end

-- ---- Reading the game ----
local pending = {}

local function ItemStats(link)
    if not link then return nil end
    local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
    if not getStats then return nil end
    local ok, stats = pcall(getStats, link)
    return ok and stats or nil
end

local function ItemInfo(id)
    local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInstant or not getInfo then return {} end
    local _, _, _, equipLoc, _, classID, subclassID = getInstant(id)
    local name, _, quality, _, minLevel = getInfo(id)
    return { equipLoc = equipLoc, inv = EQUIP_LOC[equipLoc], class = classID, subclass = subclassID, name = name, quality = quality, minLevel = minLevel }
end

local function Request(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    pending[id] = true
end

local function Equipped(class, spec)
    local out = {}
    for slot = 1, 18 do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        if link then
            local id = GetInventoryItemID("player", slot)
            local stats = ItemStats(link)
            local info = id and ItemInfo(id) or {}
            local lines = C_TooltipInfo and C_TooltipInfo.GetInventoryItem and select(2, pcall(C_TooltipInfo.GetInventoryItem, "player", slot))
            lines = type(lines) == "table" and lines.lines or (id and TooltipLines(id))
            local norm = stats and Gear.ApplySchools(Gear.Normalize(stats), lines, class, spec and spec.schools)
            local item = { inv = info.inv, sub = info.class == WEAPON and info.subclass or nil }
            out[slot] = { score = norm and Gear.Score(norm, class, slot == 18, spec, item) or 0, name = info.name or "?", inv = info.inv,
                link = link, id = id, norm = norm }
        end
    end
    return out
end

local function Prices()
    local market = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
    return DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market] or {}
end

-- ---- Quest reward choice (user, 2026-11-14) ----
-- Pure: choices = { {gain = points better than what you wear, or nil; price = vendor price} } -> index, why.
-- The biggest upgrade wins; with none, the reward that sells for the most.
function Gear.PickReward(choices)
    local best, bestGain = nil, 0
    for i, c in ipairs(choices) do
        if c.gain and c.gain > bestGain then best, bestGain = i, c.gain end
    end
    if best then return best, "upgrade" end
    local top, topPrice = nil, -1
    for i, c in ipairs(choices) do
        if (c.price or 0) > topPrice then top, topPrice = i, c.price or 0 end
    end
    return top, "sell"
end

-- The quest window's reward choices, scored for you: { {id, name, gain, price} }.
local RANGED_INV = { [15] = true, [25] = true, [26] = true }
function Gear.RewardChoices()
    local class, level = select(2, UnitClass("player")), UnitLevel("player")
    local spec = CurrentSpec(class)
    local equipped = Equipped(class, spec)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local out = {}
    for i = 1, (GetNumQuestChoices and GetNumQuestChoices()) or 0 do
        local link = GetQuestItemLink and GetQuestItemLink("choice", i)
        local id = link and tonumber(string.match(link, "item:(%d+)"))
        local info = id and ItemInfo(id) or {}
        local price = id and getInfo and select(11, getInfo(id)) or 0
        local gain
        if id and info.inv and Gear.CanWear(class, level, info.class, info.subclass) and Allows(spec, info) then
            local stats = ItemStats(link)
            local norm = stats and Gear.ApplySchools(Gear.Normalize(stats), TooltipLines(id), class, spec and spec.schools)
            if norm then
                local item = { inv = info.inv, sub = info.class == WEAPON and info.subclass or nil }
                local up = Gear.Upgrades({ { id = id, inv = info.inv, sub = item.sub, norm = norm, source = "quest",
                    score = Gear.Score(norm, class, RANGED_INV[info.inv], spec, item) } }, equipped, spec)
                gain = up[1] and up[1].gain or nil
            end
        end
        out[i] = { id = id, name = info.name or (L["Reward "] .. i), gain = gain, price = tonumber(price) or 0 }
    end
    return out
end

-- Builds the candidates from the game's item data; items not loaded yet are requested and counted.
function Gear.Advice()
    local class = (UnitClass and select(2, UnitClass("player"))) or "WARRIOR"
    local classID = UnitClass and select(3, UnitClass("player"))
    local level = UnitLevel and UnitLevel("player") or 1
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local side = faction == "Alliance" and "A" or faction == "Horde" and "H" or ""
    local prices = Prices()
    local spec = CurrentSpec(class)
    local candidates, waiting = {}, 0
    local function Add(id, inv, source, extra, itemClass, subclass)
        if not Allows(spec, { inv = inv, class = itemClass, subclass = subclass }) then return end
        local stats = ItemStats("item:" .. id)
        if not stats or next(stats) == nil then
            Request(id); waiting = waiting + 1
            return
        end
        local norm = Gear.ApplySchools(Gear.Normalize(stats), TooltipLines(id), class, spec and spec.schools)
        local sub = itemClass == WEAPON and subclass or nil
        local c = { id = id, inv = inv, sub = sub, norm = norm, source = source,
            score = Gear.Score(norm, class, SLOTS[inv] and SLOTS[inv][1] == 18, spec, { inv = inv, sub = sub }) }
        for k, v in pairs(extra or {}) do c[k] = v end
        candidates[#candidates + 1] = c
    end
    for _, row in ipairs(DufforthTweaksHelperGearData or {}) do
        local id, inv, rl, itemClass, sub = row[1], row[2], row[3], row[4], row[5]
        local price = prices[id]
        if price and rl <= level and rl >= level - LEVEL_WINDOW and Gear.CanWear(class, level, itemClass, sub) then
            Add(id, inv, "auction", { price = price }, itemClass, sub)
        end
    end
    local done = function(id)
        return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id) or false
    end
    for _, q in ipairs(Gear.QuestRewards(DufforthTweaksHelperZoneData, level, side, classID and 2 ^ (classID - 1), done)) do
        for _, id in ipairs(q.items) do
            local info = ItemInfo(id)
            if not info.inv then
                Request(id); waiting = waiting + 1
            elseif info.class and Gear.CanWear(class, level, info.class, info.subclass) and (not info.minLevel or info.minLevel <= level + QUEST_ABOVE) then
                Add(id, info.inv, "quest", { quest = q }, info.class, info.subclass)
            end
        end
    end
    return Gear.Upgrades(candidates, Equipped(class, spec), spec), waiting, spec
end

-- ---- Panel ----
local ROW_HEIGHT, TOP = 30, -64 -- the spec picker row sits between the note and the list
local panel, lines, rows, offset = nil, {}, {}, 0
local picker

-- Rows that fit the page now: the window can be made taller or shorter, so more rows are made than
-- fit and the rest stay hidden.
local function Shown()
    local h = panel and panel.GetHeight and panel:GetHeight() or 0
    if not h or h <= 0 then return #lines end
    return math.max(4, math.min(#lines, math.floor((h + TOP - 20) / ROW_HEIGHT)))
end

-- Sections fold with a click on their header; folded ones are remembered (DB.collapsed[key]).
local function Collapsed(key)
    local c = DufforthTweaksHelperDB and DufforthTweaksHelperDB.collapsed
    return c and c[key] or false
end
local function Section(key, title, note, entries)
    local closed = Collapsed(key)
    rows[#rows + 1] = { header = title, key = key, closed = closed, count = #entries, note = note }
    if not closed then for _, e in ipairs(entries) do rows[#rows + 1] = e end end
end
local function Toggle(key)
    if not key then return end
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.collapsed = DufforthTweaksHelperDB.collapsed or {}
    DufforthTweaksHelperDB.collapsed[key] = (not DufforthTweaksHelperDB.collapsed[key]) or nil
    Gear.Refresh()
end
local QUALITY = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee" }

local function Money(c) return DufforthTweaksHelperDE and DufforthTweaksHelperDE.Money and DufforthTweaksHelperDE.Money(c) or tostring(c) end
local function NameOf(id)
    local name, _, quality = (C_Item and C_Item.GetItemInfo or GetItemInfo)(id)
    return name and ("|cff" .. (QUALITY[quality] or "ffffff") .. name .. "|r") or (L["Item "] .. id)
end
local function AtAuction()
    local LV = DufforthTweaksHelperLeveling
    return LV and LV.Where and LV.Where().auction or false
end

local function PlaceRight(line, searching)
    local inset = searching and -66 or -4
    line.cost:ClearAllPoints(); line.cost:SetPoint("TOPRIGHT", inset, -3)
    line.detail:ClearAllPoints(); line.detail:SetPoint("BOTTOMRIGHT", inset, 4)
end

local function Draw()
    local auction = AtAuction()
    for i, line in ipairs(lines) do
        local r = i <= Shown() and rows[offset + i] or nil
        line.row = r
        line:SetShown(r ~= nil)
        local searching = r ~= nil and not r.header and r.candidate.source == "auction" and auction and true or false
        line.search:SetShown(searching)
        PlaceRight(line, searching)
        if r and r.header then
            DufforthTweaksHelper.StyleRow(line, "header", r.closed)
            line.cost:SetText(""); line.detail:SetText(r.closed and ("|cffaaaaaa" .. r.count .. " hidden|r") or "")
            line.name:SetText("|cffffd100" .. r.header .. "|r"); line.sub:SetText(r.closed and "" or (r.note or ""))
        elseif r then
            DufforthTweaksHelper.StyleRow(line, "child")
            local c = r.candidate
            line.icon:Show()
            line.icon:SetTexture((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(c.id)) or (GetItemIcon and GetItemIcon(c.id)) or "Interface\\Icons\\INV_Misc_QuestionMark")
            line.name:SetText(NameOf(c.id))
            local from = c.source == "auction" and ("|cffff9933AH|r " .. Money(c.price))
                or string.format(L["|cffffd100Quest|r %s (%d, %s)"], c.quest.title, c.quest.level, c.quest.zone)
            line.sub:SetText(string.format(L["%s, replaces %s. %s"], SLOT_NAMES[r.slot], r.current.name, from))
            line.cost:SetText(string.format("|cff40ff40+%.1f|r", r.gain))
            line.detail:SetText("points")
        end
    end
    panel.pageText:SetText(#rows > Shown() and string.format("%d / %d", math.floor(offset / Shown()) + 1, math.ceil(#rows / Shown())) or "")
end

local function Scroll(delta)
    offset = math.max(0, math.min(offset + delta, math.max(0, #rows - Shown())))
    Draw()
end

function Gear.Refresh()
    if not panel or not (panel.IsVisible and panel:IsVisible()) then return end
    local ok, upgrades, waiting, spec = pcall(Gear.Advice)
    if not ok then
        panel.empty:SetText(L["|cffff5555The gear advice hit an error:|r "] .. tostring(upgrades))
        return
    end
    local className = UnitClass and (UnitClass("player")) -- the first value is the name in the game's language
    panel.title:SetText(string.format(L["Gear upgrades for your %s, level %d"], className or "class", UnitLevel and UnitLevel("player") or 1))
    local GS = DufforthTweaksHelperGearSpec
    if GS then
        panel.legend:SetText(GS.Status(select(2, UnitClass("player"))) .. L[" Hover an item to see why."])
        if picker then picker.Refresh() end
    end
    rows = {}
    local auction, quest = {}, {}
    for _, u in ipairs(upgrades) do
        if u.candidate.source == "quest" then quest[#quest + 1] = u else auction[#auction + 1] = u end
    end
    if #quest > 0 then Section("gear:quest", L["From quests you can do now"], nil, quest) end
    if #auction > 0 then Section("gear:auction", L["From the auction house"], nil, auction) end
    panel.status:SetText(waiting > 0 and string.format(L["Loading %d items from the game..."], waiting) or "")
    panel.empty:SetText(#rows > 0 and "" or (waiting > 0 and L["Loading item data, one moment."] or L["No upgrades found: your gear beats what the AH and your quests offer at your level."]))
    offset = math.min(offset, math.max(0, #rows - Shown()))
    Draw()
end

local function ShowRow(line)
    local r = line.row
    if not r or r.header then return end
    local c = r.candidate
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(c.id) else GameTooltip:SetText(NameOf(c.id)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["Better than "] .. r.current.name, string.format(L["+%.1f points"], r.gain), 0.8, 0.8, 0.8, 0.25, 1, 0.25)
    local GS = DufforthTweaksHelperGearSpec
    local spec = GS and GS.Current and GS.Current(select(2, UnitClass("player")))
    local why = spec and GS.WhyText(r, spec)
    if why then GameTooltip:AddLine(why, 0.9, 0.9, 0.9, true) end
    if c.source == "quest" then
        GameTooltip:AddLine(string.format(L["Reward of \"%s\" (level %d) in %s%s."], c.quest.title, c.quest.level, c.quest.zone,
            c.quest.giver ~= "" and (L[", from "] .. c.quest.giver) or ""), 1, 0.82, 0, true)
        GameTooltip:AddLine(L["Quest data: Classic estimates. Some quests let you pick one reward."], 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine(L["On the auction house for about "] .. Money(c.price) .. ".", 1, 0.6, 0.2, true)
    end
    GameTooltip:AddLine(L["Points: each stat times how much it helps your class, weapon damage per second x 14 attack power, and armor. "]
        .. L["Spell damage counts only for the schools your class casts."], 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function Search(line)
    local r = line.row
    local LV = DufforthTweaksHelperLeveling
    if r and not r.header and LV and LV.SearchAuctionHouse then LV.SearchAuctionHouse(r.candidate.id) end
end

function Gear.BuildPanel(parent, width)
    panel = parent
    panel.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 8, -4)
    panel.title:SetJustifyH("LEFT")
    if DufforthTweaksHelper.OneRow then DufforthTweaksHelper.OneRow(panel.title, parent, width - 184) end
    panel.legend = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.legend:SetPoint("TOPLEFT", 8, -22); panel.legend:SetWidth(width - 16); panel.legend:SetJustifyH("LEFT")
    if DufforthTweaksHelper.OneRow then DufforthTweaksHelper.OneRow(panel.legend, parent, width - 16) end
    if panel.legend.SetWordWrap then panel.legend:SetWordWrap(false) end -- one line; the picker sits right under it
    panel.legend:SetText(L["Better than what you wear, by points for your class. Hover for the item; at the AH, Search opens it."])
    if DufforthTweaksHelperGearSpec then picker = DufforthTweaksHelperGearSpec.BuildPicker(parent, width, -40) end
    panel.status = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.status:SetPoint("BOTTOMLEFT", 8, 8)
    panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.empty:SetPoint("TOPLEFT", 12, TOP - 8); panel.empty:SetWidth(width - 24); panel.empty:SetJustifyH("LEFT")
    local height = parent.GetHeight and parent:GetHeight() or 0
    local count = height > 0 and math.floor((height + TOP - 20) / ROW_HEIGHT) or 13
    count = 24 -- more than fit; Shown() decides how many show
    for i = 1, count do
        local line = CreateFrame("Button", nil, parent)
        line:SetSize(width - 8, ROW_HEIGHT)
        line:SetPoint("TOPLEFT", 4, TOP - (i - 1) * ROW_HEIGHT)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(24, 24); line.icon:SetPoint("LEFT", 2, 0)
        line.cost = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        line.cost:SetJustifyH("RIGHT")
        line.detail = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        line.detail:SetJustifyH("RIGHT")
        PlaceRight(line, false)
        line.name = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        line.name:SetPoint("TOPLEFT", 32, -3); line.name:SetPoint("RIGHT", line.cost, "LEFT", -6, 0); line.name:SetJustifyH("LEFT")
        line.sub = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        line.sub:SetPoint("BOTTOMLEFT", 32, 4); line.sub:SetPoint("RIGHT", line.detail, "LEFT", -6, 0); line.sub:SetJustifyH("LEFT")
        for _, f in ipairs({ line.name, line.sub }) do if f.SetWordWrap then f:SetWordWrap(false) end end
        local thisLine = line
        line.search = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
        line.search:SetSize(58, 20); line.search:SetPoint("RIGHT", -4, 0); line.search:SetText(L["Search"])
        line.search:SetScript("OnClick", function() pcall(Search, thisLine) end)
        line.search:Hide()
        line:SetScript("OnEnter", ShowRow)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line:SetScript("OnClick", function(self) if self.row and self.row.header then Toggle(self.row.key) end end)
        lines[i] = line
    end
    panel.up = DufforthTweaksHelper.ArrowButton(parent, "up", function() Scroll(-Shown()) end)
    panel.up:SetPoint("BOTTOMRIGHT", -30, 2)
    panel.down = DufforthTweaksHelper.ArrowButton(parent, "down", function() Scroll(Shown()) end)
    panel.down:SetPoint("LEFT", panel.up, "RIGHT", 4, 0)
    panel.pageText = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.pageText:SetPoint("RIGHT", panel.up, "LEFT", -6, 0); panel.pageText:SetJustifyH("RIGHT")
    parent:EnableMouseWheel(true)
    parent:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    parent:HookScript("OnShow", Gear.Refresh)
end

-- Item data arriving, gear changes, level-ups, the AH opening: redraw (at most twice a second).
local watcher = CreateFrame("Frame")
for _, event in ipairs({ "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "QUEST_TURNED_IN" }) do
    pcall(watcher.RegisterEvent, watcher, event)
end
local soon = false
watcher:SetScript("OnEvent", function()
    if soon or not panel then return end
    soon = true
    local function go() soon = false; pcall(Gear.Refresh) end
    if C_Timer then C_Timer.After(0.5, go) else go() end
end)
