-- Grind tab: the best places around the world to kill monsters for experience or gold, for your
-- level, class and spec (user, 2026-11-15). Data: GrindData.lua (catalog/build_grind.py, Classic
-- CMaNGOS spawns and loot). Experience, kills per hour and time to level are worked out here.
-- The model (Grind.KillXP, Grind.Rate, Grind.List, Grind.SPECS) is pure and tested in grind_sim.py;
-- the panel at the bottom only draws it.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Grind = {}
DufforthTweaksHelperGrind = Grind
local Gx = {}
DufforthTweaksHelperGrind._ = Gx -- private pieces shared by this module's files

Gx.CASTER, Gx.HEALER, Gx.FLEES, Gx.ELITE, Gx.PACK = 1, 2, 4, 8, 16
Grind.FLAGS = { caster = Gx.CASTER, healer = Gx.HEALER, flees = Gx.FLEES, elite = Gx.ELITE, pack = Gx.PACK }
function Gx.Has(flags, bit) return flags % (bit * 2) >= bit end
Grind.Has = Gx.Has

-- ---- Experience ------------------------------------------------------------------------
-- Classic kill experience, then Forever's rule: monsters below your level give 4-20% less
-- (conquestcapped's Forever review). Read as 4% less per level below, at most 20%: unconfirmed.
Grind.BELOW_STEP, Grind.BELOW_MAX = 0.04, 0.20

local function ZeroDiff(level)
    if level < 8 then return 5 elseif level < 10 then return 6 elseif level < 12 then return 7
    elseif level < 16 then return 8 elseif level < 20 then return 9 elseif level < 30 then return 11
    elseif level < 40 then return 12 elseif level < 45 then return 13 elseif level < 50 then return 14
    elseif level < 55 then return 15 elseif level < 60 then return 16 end
    return 17
end

function Grind.GrayLevel(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - 5 - math.floor(level / 10) end
    return level - 1 - math.floor(level / 5)
end

function Grind.KillXP(level, mob, elite)
    if not level or not mob or mob <= 0 then return 0 end
    local base = level * 5 + 45
    local xp
    if mob >= level then
        xp = base * (1 + 0.05 * math.min(mob - level, 4))
    else
        if mob <= Grind.GrayLevel(level) then return 0 end
        xp = base * (1 - (level - mob) / ZeroDiff(level))
        xp = xp * (1 - math.min(Grind.BELOW_MAX, Grind.BELOW_STEP * (level - mob)))
    end
    if elite then xp = xp * 2 end
    return math.max(0, xp)
end

-- Average over the spot's levels (each level about as common).
function Grind.SpotXP(level, low, high, elite)
    local sum, n = 0, 0
    for m = low, math.max(low, high) do sum, n = sum + Grind.KillXP(level, m, elite), n + 1 end
    return n > 0 and sum / n or 0
end

-- Kills still needed with rested experience (each kill gives double until the rested pool is used).
function Grind.XPToGo(need, rested)
    rested = rested or 0
    return math.max(need / 2, need - rested)
end

-- ---- Classes and specs ---------------------------------------------------------------------
-- speed: how fast the spec kills (1 = average), rest: share of time eating, drinking or bandaging,
-- casters / packs: "good", "ok" or "bad" for that spec, elites: "ok" when the spec can solo the
-- easier ones a few levels below, interrupt: has a way to stop a cast (healers and casters).
-- From Classic class knowledge; Forever may differ. Unsure rules are the user's to confirm.
local function S(key, name, speed, rest, casters, packs, elites, interrupt, why)
    return { key = key, name = name, speed = speed, rest = rest, casters = casters, packs = packs,
        elites = elites, interrupt = interrupt, why = why }
end
Grind.SPECS = {
    WARRIOR = { S("arms", L["Arms"], 1.0, 0.45, "bad", "bad", "bad", false, L["no self-healing and spells ignore your armor"]),
                S("fury", L["Fury"], 1.05, 0.5, "bad", "bad", "bad", false, L["no self-healing and spells ignore your armor"]),
                S("protection", L["Protection (tank)"], 0.8, 0.3, "ok", "ok", "bad", true, L["Shield Bash stops casts"]) },
    PALADIN = { S("holy", L["Holy"], 0.75, 0.15, "bad", "ok", "bad", false, L["no interrupt and no way to close the gap"]),
                S("protection", L["Protection (tank)"], 0.8, 0.1, "bad", "good", "ok", false, L["no interrupt and no way to close the gap"]),
                S("retribution", L["Retribution"], 0.95, 0.15, "bad", "ok", "bad", false, L["no interrupt and no way to close the gap"]) },
    HUNTER = { S("beast", L["Beast Mastery"], 1.15, 0.1, "good", "bad", "ok", false, L["the pet holds them while you shoot"]),
               S("marksmanship", L["Marksmanship"], 1.1, 0.15, "good", "bad", "ok", false, L["the pet holds them while you shoot"]),
               S("survival", L["Survival"], 1.05, 0.15, "good", "bad", "ok", false, L["the pet holds them while you shoot"]) },
    ROGUE = { S("assassination", L["Assassination"], 1.05, 0.35, "good", "bad", "bad", true, L["Kick stops casts"]),
              S("combat", L["Combat"], 1.1, 0.35, "good", "bad", "bad", true, L["Kick stops casts"]),
              S("subtlety", L["Subtlety"], 1.0, 0.35, "good", "bad", "bad", true, L["Kick stops casts"]) },
    PRIEST = { S("discipline", L["Discipline"], 0.8, 0.3, "ok", "bad", "bad", false, L["slow kills, but you outheal them"]),
               S("holy", L["Holy"], 0.7, 0.3, "ok", "bad", "bad", false, L["slow kills, but you outheal them"]),
               S("shadow", L["Shadow"], 1.0, 0.25, "good", "bad", "bad", true, L["Silence and Psychic Scream stop casts"]) },
    SHAMAN = { S("elemental", L["Elemental"], 1.0, 0.35, "good", "bad", "bad", true, L["Earth Shock stops casts"]),
               S("enhancement", L["Enhancement"], 1.05, 0.2, "good", "ok", "bad", true, L["Earth Shock stops casts"]),
               S("restoration", L["Restoration"], 0.75, 0.25, "good", "bad", "bad", true, L["Earth Shock stops casts"]) },
    MAGE = { S("arcane", L["Arcane"], 0.95, 0.4, "bad", "ok", "bad", true, L["casters don't chase you, so kiting doesn't work"]),
             S("fire", L["Fire"], 1.05, 0.4, "bad", "bad", "bad", true, L["casters don't chase you, so kiting doesn't work"]),
             S("frost", L["Frost"], 1.0, 0.35, "bad", "good", "bad", true, L["casters don't chase you, so kiting doesn't work"]) },
    WARLOCK = { S("affliction", L["Affliction"], 1.05, 0.1, "ok", "ok", "ok", false, L["Fear and your pet handle them"]),
                S("demonology", L["Demonology"], 1.0, 0.1, "ok", "ok", "ok", false, L["Fear and your pet handle them"]),
                S("destruction", L["Destruction"], 1.0, 0.2, "ok", "bad", "bad", false, L["Fear and your pet handle them"]) },
    DRUID = { S("balance", L["Balance"], 0.9, 0.35, "ok", "bad", "bad", false, L["you trade spells with them"]),
              S("feral", L["Feral (cat, damage)"], 1.05, 0.25, "ok", "bad", "bad", false, L["they hit hard through cat armor"]),
              S("tank", L["Feral (bear, tank)"], 0.85, 0.15, "ok", "good", "ok", true, L["Bash stops casts"]),
              S("restoration", L["Restoration"], 0.7, 0.3, "ok", "bad", "bad", false, L["slow kills, but you outheal them"]) },
}
Grind.GENERIC = S("any", L["Any"], 1.0, 0.3, "ok", "bad", "bad", false, "")

function Grind.SpecInfo(class, key)
    for _, s in ipairs(Grind.SPECS[class] or {}) do if s.key == key then return s end end
    return nil
end

-- Talent tree number -> spec, for classes where the tree says it. Druid Feral is ambiguous
-- (cat or bear), so it needs your answer.
local TREES = {
    WARRIOR = { "arms", "fury", "protection" }, PALADIN = { "holy", "protection", "retribution" },
    HUNTER = { "beast", "marksmanship", "survival" }, ROGUE = { "assassination", "combat", "subtlety" },
    PRIEST = { "discipline", "holy", "shadow" }, SHAMAN = { "elemental", "enhancement", "restoration" },
    MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "affliction", "demonology", "destruction" },
    DRUID = { "balance", nil, "restoration" },
}
Grind.MIN_TALENT_POINTS = 5

-- points = {tree 1 points, tree 2, tree 3}; returns a spec key or nil (ask the player).
function Grind.SpecFromTalents(class, points)
    if not points then return nil end
    local best, top, total = nil, -1, 0
    for i = 1, 3 do
        local p = points[i] or 0
        total = total + p
        if p > top then best, top = i, p end
    end
    if total < Grind.MIN_TALENT_POINTS then return nil end
    for i = 1, 3 do if i ~= best and (points[i] or 0) == top then return nil end end -- tie
    local trees = TREES[class]
    return trees and trees[best] or nil
end

-- ---- Rates -----------------------------------------------------------------------------------
Grind.KILL_SECONDS = 16   -- an average spec on a monster of its own level
Grind.RUN = 7             -- yards per second (no mount)
Grind.LOOT_SECONDS = 3
Grind.MIN_GAP = 8         -- yards: even packed monsters need a few steps
Grind.WALK_FACTOR = 1.5   -- the next living monster is further than the nearest spawn once the camp thins out
Grind.CUT = 0.95          -- auction house cut
Grind.WINDOW_BELOW, Grind.WINDOW_ABOVE = 2, 2   -- levels around you that the list shows (user: only your level, never gray)
Grind.BEST_SHARE = 0.85   -- "Best" within this share of the top experience per hour
Grind.BEST_GAP, Grind.BEST_SPAWNS = 30, 12

-- What one drop is worth to you: the better of the AH after the cut and the vendor.
-- The auction house only counts for a drop people buy often (user, 2026-12-06: "never sell something you recommend to
-- sell so if the item is barely buyed just recomment DE or vendor"); otherwise the vendor price.
local function SellsOften(id)
    local DE = DufforthTweaksHelperDE
    local market = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
    return DE and DE.SellsOften and DE.SellsOften(id, market) or false
end

function Grind.DropValue(id, items, prices)
    local ah = prices and prices[id] or 0
    local sell = items and items[id] and items[id][3] or 0
    if ah > 0 and ah * Grind.CUT > sell and SellsOften(id) then return ah * Grind.CUT, "auction" end
    return sell, sell > 0 and "vendor" or nil
end

-- The sides' own leveling zones: the other side's are a long trip past its guards, so they
-- sort after yours (still shown). Contested zones (Duskwood, Wetlands, Ashenvale...) are no one's.
Grind.ZONE_SIDE = {
    ["Dun Morogh"] = "A", ["Elwynn Forest"] = "A", ["Teldrassil"] = "A", ["Darkshore"] = "A", ["Loch Modan"] = "A",
    ["Westfall"] = "A", ["Redridge Mountains"] = "A",
    ["Durotar"] = "H", ["Mulgore"] = "H", ["Tirisfal Glades"] = "H", ["Silverpine Forest"] = "H", ["The Barrens"] = "H",
}

-- Why a spot doesn't suit you: a list of {key, text, severe}.
function Grind.Warnings(spot, spec, level, side)
    local flags, out = Grind.SpotFlags(spot), {}
    local zoneSide = Grind.ZONE_SIDE[DufforthTweaksHelperGrindZones and DufforthTweaksHelperGrindZones[spot[1]] or ""]
    if side and zoneSide and zoneSide ~= side then
        out[#out + 1] = { key = "enemy", severe = false, text = L["The other faction's zone"] }
    end
    if Gx.Has(flags, Gx.ELITE) and not (spec.elites == "ok" and spot[5] <= level - 2) then
        out[#out + 1] = { key = "elite", severe = true, text = L["Elite: needs a group"] }
    end
    if Gx.Has(flags, Gx.CASTER) and spec.casters == "bad" then
        out[#out + 1] = { key = "caster", severe = true, text = L["Casters: hard for you"] }
    end
    if Gx.Has(flags, Gx.PACK) and spec.packs == "bad" then
        out[#out + 1] = { key = "pack", severe = true, text = L["Packs: you pull several"] }
    end
    if spot[4] > level + Grind.WINDOW_ABOVE then
        out[#out + 1] = { key = "high", severe = true, text = L["Too high for you"] }
    end
    if Gx.Has(flags, Gx.HEALER) and not spec.interrupt then
        out[#out + 1] = { key = "healer", severe = false, text = L["Some heal themselves"] }
    end
    if Gx.Has(flags, Gx.FLEES) then
        out[#out + 1] = { key = "flees", severe = false, text = L["Some run away"] }
    end
    return out
end

-- One spot for you. p = {level, xp, xpMax, rested, spec}; items, prices from the data.
function Grind.Rate(spot, p, items, prices)
    local spec = p.spec or Grind.GENERIC
    local level, flags = p.level, Grind.SpotFlags(spot)
    local elite = Gx.Has(flags, Gx.ELITE)
    local xp = Grind.SpotXP(level, spot[4], spot[5], elite) * (p.bonus or 1)
    local mid = (spot[4] + spot[5]) / 2
    local kill = Grind.KILL_SECONDS * math.max(0.5, 1 + 0.1 * (mid - level)) / spec.speed
    if elite then kill = kill * 3 end
    local rest = spec.rest
    if Gx.Has(flags, Gx.CASTER) and spec.casters == "bad" then kill, rest = kill * 1.15, rest * 1.4 end
    if Gx.Has(flags, Gx.CASTER) and spec.casters == "good" then kill = kill * 0.95 end
    if Gx.Has(flags, Gx.PACK) and spec.packs == "bad" then rest = rest * 1.3 end
    if Gx.Has(flags, Gx.PACK) and spec.packs == "good" then kill = kill * 0.85 end
    if Gx.Has(flags, Gx.HEALER) and not spec.interrupt then kill = kill * 1.15 end
    if Gx.Has(flags, Gx.FLEES) then kill = kill * 1.05 end
    local walk = math.max(Grind.MIN_GAP, spot[7] or 0) * Grind.WALK_FACTOR / Grind.RUN + Grind.LOOT_SECONDS
    local perKill = kill * (1 + rest) + walk
    local kph = 3600 / perKill
    local cap = (spot[8] or 0) > 0 and spot[6] * 3600 / spot[8] or kph
    local limited = cap < kph
    kph = math.min(kph, cap)
    local copper = spot[10] or 0
    for _, d in ipairs(spot[12] or {}) do copper = copper + d[2] * Grind.DropValue(d[1], items, prices) end
    local r = { spot = spot, xp = xp, kph = kph, perKill = perKill, kill = kill, limited = limited,
        xph = kph * xp, copper = copper, gph = kph * copper }
    if p.xpMax and p.xpMax > 0 and r.xph > 0 then
        r.toLevel = Grind.XPToGo(p.xpMax - (p.xp or 0), p.rested) / r.xph * 3600
        r.kills = math.ceil(Grind.XPToGo(p.xpMax - (p.xp or 0), p.rested) / xp)
    end
    r.warnings = Grind.Warnings(spot, spec, level, p.side)
    r.bad, r.enemy = false, false
    for _, w in ipairs(r.warnings) do
        if w.severe then r.bad = true end
        if w.key == "enemy" then r.enemy = true end
    end
    r.tier = r.bad and 2 or r.enemy and 1 or 0
    return r
end

-- How much each mode weighs experience against gold (shares of the best spot's numbers).
Grind.MODES = { balance = { xp = 0.5, gold = 0.5 }, xp = { xp = 1, gold = 0 }, gold = { xp = 0, gold = 1 } }
Grind.DEFAULT_MODE = "balance"

-- A spot fits you when its monsters are within WINDOW_BELOW / WINDOW_ABOVE levels of you and none is
-- gray (every one gives experience).
function Grind.Fits(low, high, level)
    return high >= level - Grind.WINDOW_BELOW and low <= level + Grind.WINDOW_ABOVE and low > Grind.GrayLevel(level)
end

-- Spots for you, best first. mode "balance" (default: the best mix of experience and gold),
-- "xp" or "gold". Each spot's score is its experience and gold an hour as shares of the best spot's,
-- weighed by the mode. Spots that don't suit you go last.
function Grind.List(spots, p, items, prices, mode)
    local weights = Grind.MODES[mode or ""] or Grind.MODES[Grind.DEFAULT_MODE]
    local out, topX, topG = {}, 0, 0
    for _, spot in ipairs(spots or {}) do
        if Grind.Fits(spot[4], spot[5], p.level) then
            local r = Grind.Rate(spot, p, items, prices)
            if r.xp > 0 then
                out[#out + 1] = r
                if r.tier == 0 then topX, topG = math.max(topX, r.xph), math.max(topG, r.gph) end
            end
        end
    end
    local topScore = 0
    for _, r in ipairs(out) do
        r.score = weights.xp * (topX > 0 and r.xph / topX or 0) + weights.gold * (topG > 0 and r.gph / topG or 0)
        if r.tier == 0 and r.score > topScore then topScore = r.score end
    end
    for _, r in ipairs(out) do
        r.best = r.tier == 0 and r.spot[5] <= p.level + 1 and r.score >= topScore * Grind.BEST_SHARE
            and (r.spot[7] or 99) <= Grind.BEST_GAP and r.spot[6] >= Grind.BEST_SPAWNS
    end
    table.sort(out, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.score ~= b.score then return a.score > b.score end
        return a.spot[6] > b.spot[6]
    end)
    return out
end

-- Monsters: spot[11] holds numbers into DufforthTweaksHelperGrindMobs
-- ({name, min, max, model id, creature type, family, flags, vendor copper a kill, {{item, per kill}}}).
-- Test data may hold names.
function Grind.Mob(i)
    if type(i) ~= "number" then return nil end
    return DufforthTweaksHelperGrindMobs and DufforthTweaksHelperGrindMobs[i] or nil
end

function Grind.MobName(i)
    if type(i) == "string" then return i end
    local m = Grind.Mob(i)
    return m and m[1] or "?"
end

function Grind.MobNames(spot, n)
    local out = {}
    for k, i in ipairs(spot[11] or {}) do
        if k > (n or 3) then break end
        out[#out + 1] = Grind.MobName(i)
    end
    return table.concat(out, ", ")
end

-- The list grouped by zone (zones in the order of their best spot), with camps of the same main
-- monster in a zone merged into one row (r.camps = every camp's spot, best first).
function Grind.Group(list)
    local zones, byZone = {}, {}
    for _, r in ipairs(list or {}) do
        local z = r.spot[1]
        local g = byZone[z]
        if not g then
            g = { zone = z, rows = {}, keyed = {} }
            byZone[z] = g
            zones[#zones + 1] = g
        end
        local key = tostring(r.spot[11] and r.spot[11][1])
        local row = g.keyed[key]
        if row then
            row.camps[#row.camps + 1] = r.spot
        else
            r.camps = { r.spot }
            g.keyed[key] = r
            g.rows[#g.rows + 1] = r
        end
    end
    return zones
end

-- The best spot that suits you right now for each mode: { xp = r, gold = r, balance = r }.
function Grind.BestNow(spots, p, items, prices)
    local out = {}
    for mode in pairs(Grind.MODES) do
        local list = Grind.List(spots, p, items, prices, mode)
        if list[1] and list[1].tier == 0 then out[mode] = list[1] end
    end
    return out
end

-- Each zone's monsters at your level with their drops, zones in the order of the spots list.
-- { {zone, mobs = { {index, mob, xp, value, camps = {spot...}, flags} }} }, mobs by value a kill.
function Grind.Monsters(spots, p, items, prices)
    local zones, byZone = {}, {}
    for _, r in ipairs(Grind.List(spots, p, items, prices, "balance")) do
        local z = r.spot[1]
        local g = byZone[z]
        if not g then g = { zone = z, mobs = {}, keyed = {} }; byZone[z] = g; zones[#zones + 1] = g end
        for _, i in ipairs(r.spot[11] or {}) do
            local m = Grind.Mob(i)
            if m and Grind.Fits(m[2], m[3], p.level) then
                local e = g.keyed[i]
                if not e then
                    local value = m[8] or 0
                    for _, d in ipairs(m[9] or {}) do value = value + d[2] * Grind.DropValue(d[1], items, prices) end
                    e = { index = i, mob = m, flags = m[7] or 0, camps = {}, value = value,
                        xp = Grind.SpotXP(p.level, m[2], m[3], Gx.Has(m[7] or 0, Gx.ELITE)) * (p.bonus or 1) }
                    g.keyed[i] = e
                    g.mobs[#g.mobs + 1] = e
                end
                e.camps[#e.camps + 1] = r.spot
            end
        end
    end
    for _, g in ipairs(zones) do table.sort(g.mobs, function(a, b) return a.value > b.value end) end
    local out = {}
    for _, g in ipairs(zones) do if #g.mobs > 0 then out[#out + 1] = g end end
    return out
end

-- The game's difficulty colors for a monster's level.
function Grind.LevelColor(level, mob)
    local d = mob - level
    if d >= 5 then return "ff2020" elseif d >= 3 then return "ff8040" elseif d >= -2 then return "ffff00" end
    if mob > Grind.GrayLevel(level) then return "40c040" end
    return "808080"
end

function Grind.Levels(level, low, high)
    local text = low == high and tostring(low) or (low .. "-" .. high)
    return "|cff" .. Grind.LevelColor(level, high) .. text .. "|r"
end

function Grind.Duration(seconds)
    if not seconds or seconds ~= seconds or seconds == math.huge then return "?" end
    local m = math.floor(seconds / 60 + 0.5)
    if m < 60 then return string.format(L["%dm"], math.max(1, m)) end
    return string.format(L["%dh %dm"], math.floor(m / 60), m % 60)
end
