-- Grind: the player (talents, spec, boosts) and the text of a row.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Grind = DufforthTweaksHelperGrind
local Gx = Grind._

-- ---- The player (game glue) --------------------------------------------------------------------
function Gx.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.grind = db.grind or {}
    db.grind.spec = db.grind.spec or {}
    return db.grind
end

local function CharKey()
    local name = UnitName and UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or ""
    return name .. "-" .. realm
end

function Gx.ClassToken()
    if not UnitClass then return "WARRIOR" end
    local _, token = UnitClass("player")
    return token or "WARRIOR"
end

-- Talent points per tree, { tree 1, tree 2, tree 3 }, or nil when the game can't be asked.
-- Forever's own talent window reads them with C_SpecializationInfo.GetSpecializationInfo(tab): its 7th value
-- is pointsSpent (Blizzard_FrameXML/Cata/TalentFrameBase.lua). GetTalentTabInfo only exists when the
-- "loadDeprecationFallbacks" setting is on, so it is the second choice. All guarded; secret values are skipped.
local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function PointsFromSpecInfo()
    local info = C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo
    if type(info) ~= "function" then return nil end
    local points, got = {}, false
    for tab = 1, 3 do
        local ok, _, _, _, _, _, _, spent = pcall(info, tab, false, false)
        local p = ok and Plain(spent) or nil
        if type(p) == "number" and p >= 0 and p <= 61 then got = true; points[tab] = p else points[tab] = 0 end
    end
    return got and points or nil
end

local function PointsFromTabInfo()
    if not (GetNumTalentTabs and GetTalentTabInfo) then return nil end
    local points = {}
    for tab = 1, math.min(3, GetNumTalentTabs() or 0) do
        local values = { GetTalentTabInfo(tab) }
        local p
        for i = 2, #values do
            local v = Plain(values[i])
            if type(v) == "number" and v >= 0 and v <= 61 then p = v; break end
        end
        points[tab] = p or 0
    end
    return #points == 3 and points or nil
end

-- Second value: true when the points are the game's real numbers (false = only your current tree is known, counted
-- as MIN_TALENT_POINTS; fight logs must not store that).
function Grind.ReadTalents()
    local points = PointsFromSpecInfo() or PointsFromTabInfo()
    if points then return points, true end
    -- Last resort: only the tree you are in is known (counts as MIN_TALENT_POINTS in it).
    local current = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
    local ok, index = pcall(current or function() end)
    index = ok and Plain(index) or nil
    if type(index) == "number" and index >= 1 and index <= 3 then
        points = { 0, 0, 0 }
        points[index] = Grind.MIN_TALENT_POINTS
        return points, false
    end
    return nil
end

-- The one saved spec of this character, shared by Grind and Gear (user: single source of truth). nil = Auto.
function Grind.SpecChoice()
    local class = Gx.ClassToken()
    local db = Gx.DB()
    local key = db.spec[CharKey()]
    if not key then
        -- An older Gear-only choice moves here once (its Druid keys were cat and bear).
        local old = DufforthTweaksHelperDB and DufforthTweaksHelperDB.gearSpec
        local legacy = old and old[CharKey()]
        if legacy then
            legacy = ({ cat = "feral", bear = "tank" })[legacy] or legacy
            if Grind.SpecInfo(class, legacy) then db.spec[CharKey()] = legacy; key = legacy end
            old[CharKey()] = nil
        end
    end
    if key and Grind.SpecInfo(class, key) then return key end
    return nil
end

function Grind.SetSpecChoice(key)
    Gx.DB().spec[CharKey()] = key
end

-- Your spec: your own choice (saved per character) first, else from talents, else nil.
function Grind.CurrentSpec()
    local class = Gx.ClassToken()
    local chosen = Grind.SpecChoice()
    if chosen then return Grind.SpecInfo(class, chosen), "chosen" end
    local ok, points = pcall(Grind.ReadTalents)
    local key = ok and Grind.SpecFromTalents(class, points) or nil
    if key then return Grind.SpecInfo(class, key), "talents" end
    return nil, nil
end

function Grind.ChooseSpec(key)
    Grind.SetSpecChoice(key)
    Grind.choosing = false
    Grind.Refresh()
end

function Gx.Prices()
    local market = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
    return DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market] or {}
end

function Grind.Side()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
end

-- Your boosts, read out of combat (buffs are hidden in a fight on Forever); kept for the fight.
function Grind.ReadBoosts()
    local inCombat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
    if inCombat and Grind.boosts then return Grind.boosts end
    local level = UnitLevel and UnitLevel("player") or 1
    local state = { level = level, maxLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60,
        rested = (GetXPExhaustion and GetXPExhaustion()) or 0 }
    for i = 1, 40 do
        local ok, a = pcall(function() return C_UnitAuras and C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL") end)
        if not ok or not a then break end
        local id, name = Gx.Plain(a.spellId), Gx.Plain(a.name)
        if id == Grind.ELIXIR_SPELL then state.elixirActive = true end
        if name == "Well Fed" or (name and name:find("Well Fed", 1, true)) then state.wellFed = true end
    end
    local function have(id)
        return (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
    end
    state.elixirInBags = have(Grind.ELIXIR_ITEM) > 0
    local Cons, data = DufforthTweaksHelperConsumables, DufforthTweaksHelperConsumableData
    if Cons and data and not state.wellFed then
        local class = Gx.ClassToken()
        local row = Cons.BestFoodInBags and Cons.BestFoodInBags(data, class, level, have)
        if row then state.food = (GetItemInfo and GetItemInfo(row[1])) or row[2]
        elseif Cons.FoodToBuy then
            local okBuy, e = pcall(Cons.FoodToBuy, data, class, level, Gx.Prices())
            if okBuy and e and e.row and e.price then state.buy = { (GetItemInfo and GetItemInfo(e.row[1])) or e.row[2], e.price } end
        end
    end
    Grind.boosts = state
    return state
end

function Grind.Player()
    local spec = Grind.CurrentSpec()
    local okB, boosts = pcall(Grind.ReadBoosts)
    return { level = UnitLevel and UnitLevel("player") or 1, xp = UnitXP and UnitXP("player") or 0,
        xpMax = UnitXPMax and UnitXPMax("player") or 0, rested = GetXPExhaustion and GetXPExhaustion() or 0,
        spec = spec or Grind.GENERIC, class = Gx.ClassToken(), side = Grind.Side(),
        bonus = Grind.XPBonus(okB and boosts or nil), boosts = okB and boosts or nil }
end

function Gx.Money(c)
    if DufforthTweaksHelperDE and DufforthTweaksHelperDE.Money then return DufforthTweaksHelperDE.Money(math.floor(c + 0.5)) end
    return tostring(math.floor(c + 0.5)) .. "c"
end

function Gx.ZoneOf(spot) return DufforthTweaksHelperGrindZones and DufforthTweaksHelperGrindZones[spot[1]] or "?" end
Grind.ZoneOf = Gx.ZoneOf

function Gx.ShownZone(zone)
    local Loc = DufforthTweaksHelperLocale
    return Loc and Loc.ShowZone and Loc.ShowZone(zone) or zone
end

function Gx.XY(spot) return string.format("%d, %d", math.floor(spot[2] + 0.5), math.floor(spot[3] + 0.5)) end

Gx.MODE_TAG = { xp = "|cff66ccff" .. L["Experience"] .. "|r", gold = "|cffffd100" .. L["Gold"] .. "|r",
    balance = "|cff33ff33" .. L["Balanced"] .. "|r" }

-- Text of one spot row: name line, second line, right value, right detail. The zone is in the
-- section header, so the row doesn't repeat it.
function Grind.RowText(r, mode, level)
    local s = r.spot
    level = level or s[4]
    local tag = r.best and ("|cff33ff33" .. L["Best"] .. "|r  ") or ""
    local name = tag .. "|cffffffff" .. Grind.MobNames(s, 2) .. "|r  " .. Grind.Levels(level, s[4], s[5])
    local parts = { string.format(L["%d xp a kill"], math.floor(r.xp + 0.5)), string.format(L["%d kills/h"], math.floor(r.kph + 0.5)) }
    if r.toLevel then parts[#parts + 1] = L["level up in "] .. Grind.Duration(r.toLevel) end
    if r.camps and #r.camps > 1 then parts[#parts + 1] = string.format(L["%d camps"], #r.camps) end
    local sub = table.concat(parts, "   ")
    local warn = {}
    for _, w in ipairs(r.warnings) do if w.severe then warn[#warn + 1] = w.text end end
    if #warn > 0 then sub = "|cffff7777" .. table.concat(warn, ", ") .. "|r   " .. sub end
    local right, detail
    if mode == "gold" then right, detail = Gx.Money(r.gph) .. L["/h"], Gx.Short(r.xph) .. L[" xp/h"]
    else right, detail = Gx.Short(r.xph) .. L[" xp/h"], Gx.Money(r.gph) .. L["/h"] end
    return name, sub, right, detail
end
