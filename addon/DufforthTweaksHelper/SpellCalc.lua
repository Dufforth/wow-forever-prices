-- Spell values, the math only (no game calls): reads a spell's own tooltip text, then adds your bonuses, talents and
-- crit (user, 2026-12-06: "show me the dmg of my spell right below the spell icon ... take into account the dmg
-- modifiers ... and my talents"). The base numbers come from the game's live tooltip (Forever data). The spell power
-- coefficients follow the generic rule (cast time / 3.5, duration / 15, area spells a third): there is no Forever
-- source for them, so every value says "unverified" in its hover. SpellCalcLive.lua reads the game; this file is
-- pure so the tests can run it outside the game.
local C = {}
DufforthTweaksHelperSpellCalc = C

-- School index for GetSpellBonusDamage / GetSpellCritChance.
C.SCHOOLS = { Physical = 1, Holy = 2, Fire = 3, Nature = 4, Frost = 5, Shadow = 6, Arcane = 7 }
C.GCD = 1.5
C.COEF_NOTE = "unverified" -- generic coefficient rule, no Forever source

local function Clean(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n]+", " ")
    text = text:gsub("(%d),(%d%d%d)", "%1%2") -- 1,234 -> 1234
    return text
end
C.Clean = Clean

local function School(word)
    if not word then return nil end
    word = word:sub(1, 1):upper() .. word:sub(2):lower()
    return C.SCHOOLS[word] and word or nil
end

local function Num(s) return tonumber(s) end

-- Periodic part: "N <School> damage over D sec", "N damage every T sec for D sec", "for N over D sec".
-- Returns total, duration, school, and the text with that part removed (so it isn't read again as a hit).
local function TakePeriodic(text)
    local a, b, n, word, every, dur = text:find("(%d+) ?(%a*) damage every (%d+%.?%d*) sec%.? for (%d+%.?%d*) sec")
    if a then
        return Num(n) * Num(dur) / math.max(Num(every), 0.1), Num(dur), School(word), text:sub(1, a - 1) .. text:sub(b + 1)
    end
    local patterns = { "(%d+) ?(%a*) damage over (%d+%.?%d*) sec", "of (%d+) ?(%a*) damage over (%d+%.?%d*) sec",
        "for (%d+) ?(%a*) ?over (%d+%.?%d*) sec", "(%d+) ?(%a*) ?health over (%d+%.?%d*) sec" }
    for _, p in ipairs(patterns) do
        a, b, n, word, dur = text:find(p)
        if a then return Num(n), Num(dur), School(word), text:sub(1, a - 1) .. text:sub(b + 1) end
    end
    return nil, nil, nil, text
end

-- ---- Weapon abilities: the hit is your weapon's average hit (UnitDamage / UnitRangedDamage, which already hold
-- attack power for the weapon's speed) times the % plus the flat bonus. One row per tooltip phrasing, first match
-- wins; each has a test in tests/addon/spell_values_sim.py. No Forever tooltip file exists offline, so the
-- phrasings are the ones these abilities use on the Classic-era ruleset; the addon saves the real text it reads
-- (DufforthTweaksHelperDB.spellValues.tooltips) so they can be checked.
-- { pattern, captures = "pct+range" | "pct+flat" | "pct" | "flat" (the % may have decimals), ranged = true when the phrase itself says ranged }
C.WEAPON_PATTERNS = {
    { "(%d+%.?%d*)%% weapon damage plus an additional (%d+) to (%d+)", "pct+range" }, -- Holy Strike (Forever, saved text)
    { "(%d+%.?%d*)%% weapon damage plus (%d+)", "pct+flat" },             -- Backstab, Ambush
    { "(%d+%.?%d*)%% of [%a ]-weapon damage plus (%d+)", "pct+flat" },
    { "(%d+%.?%d*)%% damage plus (%d+)", "pct+flat" },                    -- Shred, Ravage
    { "(%d+%.?%d*)%% of [%a ]-weapon damage", "pct" },
    { "(%d+%.?%d*)%% [%a ]-weapon damage", "pct" },                       -- Crusader Strike-style "110% weapon damage"
    { "ranged weapon damage plus (%d+)", "flat", true },            -- shots
    { "weapon damage plus (%d+)", "flat" },                         -- Mortal Strike, Overpower, Slam, Cleave, Holy Strike
    { "(%d+) [%a ]-damage in addition to [%a ]-weapon damage", "flat" }, -- Sinister Strike
    { "[Ii]ncreases [%a' ]-ranged damage by (%d+)", "flat", true },  -- Aimed Shot
    { "[Ii]ncreases [%a' ]-melee damage by (%d+)", "flat" },         -- Heroic Strike, Raptor Strike
    { "[Ii]ncreases [%a' ]-next attack by (%d+)", "flat" },          -- Maul
    { "weapon damage", "none" },                                    -- Whirlwind, Stormstrike: weapon only
}

-- Abilities that hit with the weapon even when their tooltip matches none of the rows above (unverified by name).
C.WEAPON_ABILITIES = {
    ["Holy Strike"] = "melee", ["Crusader Strike"] = "melee", ["Heroic Strike"] = "melee", ["Raptor Strike"] = "melee",
    ["Sinister Strike"] = "melee", ["Mortal Strike"] = "melee", ["Overpower"] = "melee", ["Cleave"] = "melee",
    ["Slam"] = "melee", ["Whirlwind"] = "melee", ["Backstab"] = "melee", ["Ambush"] = "melee", ["Maul"] = "melee",
    ["Claw"] = "melee", ["Shred"] = "melee", ["Ravage"] = "melee", ["Stormstrike"] = "melee",
    ["Auto Shot"] = "ranged", ["Aimed Shot"] = "ranged", ["Multi-Shot"] = "ranged",
}

-- Fills info.weapon / weaponPct / min / max / bonusSchool / bonusSpellPower from the first matching row.
function C.ParseWeapon(rest, name, info)
    local lower = rest:lower()
    for _, row in ipairs(C.WEAPON_PATTERNS) do
        local a, b, c = rest:match(row[1])
        if a or (row[2] == "none" and lower:find(row[1], 1, true)) then
            local pct, flat = 100, 0
            local high
            if row[2] == "pct+range" then pct, flat, high = Num(a), Num(b), Num(c)
            elseif row[2] == "pct+flat" then pct, flat = Num(a), Num(b)
            elseif row[2] == "pct" then pct = Num(a)
            elseif row[2] == "flat" then flat = Num(a) end
            local ranged = row[3] or lower:find("ranged") or (name and C.WEAPON_ABILITIES[name] == "ranged")
            info.weapon, info.weaponPct, info.min, info.max = ranged and "ranged" or "melee", pct, flat, high or flat
            local word = rest:match("as (%a+) damage") or rest:match("plus %d+ (%a+) damage") or rest:match("%d+ additional (%a+) damage")
            info.bonusSchool = School(word) ~= "Physical" and School(word) or nil
            info.school = "Physical"
            break
        end
    end
    -- A holy (or other school) bonus that scales with spell power: added with the generic instant coefficient.
    if info.weapon and (lower:find("spell power") or lower:find("spell damage")) then info.bonusSpellPower = true end
    return info.weapon ~= nil
end

-- Reads one rank's tooltip description. Returns nil when the text has no number to show (buffs, utility).
-- info = { kind = "damage"|"heal", min, max, dot, duration, school, weapon = "melee"|"ranged"|nil, weaponPct,
--          apPct, aoe, slow }
function C.ParseDescription(text, name)
    text = Clean(text)
    if text == "" then return nil end
    local lower = text:lower()
    local info = { school = nil }
    local heal = lower:find("heal") ~= nil and not lower:find("damage") or
        (lower:find("^heals?") ~= nil) or lower:find("^restores") ~= nil
    -- Renew-style "Heals the target of 45 damage over 15 sec" is a heal even though it says damage.
    if lower:find("^heals") or lower:find("heals the target") or lower:find("heal your target") then heal = true end
    local rest
    info.dot, info.duration, info.school, rest = TakePeriodic(text)

    C.ParseWeapon(rest, name, info)
    if not info.weapon then
        local lo, hi, word = rest:match("(%d+) to (%d+) ?(%a*) damage")
        if not lo then lo, hi = rest:match("for (%d+) to (%d+)") end
        if not lo then lo, hi = rest:match("(%d+) to (%d+)") end
        if not lo then
            local each, word2 = rest:match("causing (%d+) ?(%a*) damage each")
            local count = rest:match("(%d+) [%a ]-[Mm]issiles") or rest:match("(%d+) waves")
            if each then lo = Num(each) * (Num(count) or 1); hi, word = lo, word2 end
        end
        if not lo then lo, word = rest:match("(%d+) additional ?(%a*) damage") end
        if not lo then lo, word = rest:match("(%d+) ?(%a*) damage") end
        if not lo and heal then lo = rest:match("for (%d+)") end
        if lo then
            info.min, info.max = Num(lo), Num(hi or lo)
            info.school = info.school or School(word)
        end
    end
    local ap = rest:match("(%d+)%% of your [%a ]-attack power")
    if ap then info.apPct = Num(ap); info.min = info.min or 0; info.max = info.max or 0 end
    -- A known weapon ability whose tooltip matched no weapon phrase (e.g. "causes 4 additional Holy damage", or
    -- Auto Shot with no number): the number found is the bonus on top of the weapon hit (user, 2026-12-08: "my holy
    -- strike said only do 4 damage where is the weapon dmg?"). Marked byName: the phrase is unverified.
    local known = name and C.WEAPON_ABILITIES[name]
    if known and not info.weapon and not info.dot then
        info.weapon, info.weaponPct, info.byName = known, 100, true
        info.bonusSchool = info.school ~= "Physical" and info.school or nil
        info.school = "Physical"
        info.min = info.min or 0
        info.max = info.max or info.min
    end
    if not info.min and not info.dot then return nil end
    info.kind = heal and "heal" or "damage"
    if info.kind == "damage" and not info.school then
        info.school = (lower:find("shot") or lower:find("strike") or lower:find("attack")) and "Physical" or nil
    end
    info.aoe = lower:find("enemies") ~= nil or lower:find("all targets") ~= nil or lower:find("party members") ~= nil
        or lower:find("nearby") ~= nil
    info.slow = info.kind == "damage" and lower:find("slow") ~= nil
    return info
end

-- Spell power coefficients (generic rule, unverified for Forever). castTime in seconds; spellLevel optional.
function C.Coefficients(info, castTime, spellLevel)
    if info.weapon or (info.school == "Physical" and not info.dot) then return 0, 0 end
    local ct = math.min(math.max(castTime or 0, C.GCD), 3.5) / 3.5
    local dt = math.min(info.duration or 0, 15) / 15
    local hasDirect = (info.max or 0) > 0
    local direct, dot = 0, 0
    if hasDirect and info.dot then
        direct = ct * ct / (ct + dt)
        dot = dt * dt / (ct + dt)
    elseif hasDirect then
        direct = ct
    elseif info.dot then
        dot = dt
    end
    if info.aoe then direct, dot = direct / 3, dot / 3 end
    if info.slow then direct = direct * 0.95 end
    if spellLevel and spellLevel > 0 and spellLevel < 20 then
        local penalty = 1 - (20 - spellLevel) * 0.0375
        direct, dot = direct * penalty, dot * penalty
    end
    return direct, dot
end

-- The value of one cast.
-- m = { power = bonus damage or healing for this school, ap = attack power, weaponAvg = average weapon hit (already
--       with attack power), crit = 0..1, critBonusPct = talent bonus to the crit bonus, pct = talent damage/heal %,
--       castTime = seconds, cost = mana, spellLevel }
function C.Compute(info, m)
    m = m or {}
    local cd, cdot = C.Coefficients(info, m.castTime, m.spellLevel)
    local power = m.power or 0
    local hit = ((info.min or 0) + (info.max or info.min or 0)) / 2
    local weaponPart, bonusPart = nil, hit
    if info.weapon then
        weaponPart = (m.weaponAvg or 0) * (info.weaponPct or 100) / 100
        if info.bonusSpellPower then -- generic instant coefficient, unverified
            cd = C.GCD / 3.5
            bonusPart = bonusPart + (m.bonusPower or 0) * cd
        end
        hit = weaponPart + bonusPart
    end
    if info.apPct then hit = hit + (m.ap or 0) * info.apPct / 100 end
    if not info.weapon then hit = hit + power * cd end
    local dot = info.dot and (info.dot + power * cdot) or 0
    local mult = 1 + (m.pct or 0) / 100
    hit, dot = hit * mult, dot * mult
    local physical = info.weapon or info.school == "Physical"
    local base = physical and 1 or 0.5
    local critMult = 1 + base * (1 + (m.critBonusPct or 0) / 100)
    local crit = math.min(math.max(m.crit or 0, 0), 1)
    local avg = hit * (1 + crit * (critMult - 1)) + dot
    local cast = math.max(m.castTime or 0, C.GCD)
    local cost = m.cost or 0
    return {
        kind = info.kind, hit = hit, dot = dot, avg = avg, critMult = critMult, crit = crit,
        coefDirect = cd, coefDot = cdot, cost = cost, castTime = m.castTime or 0,
        perMana = cost > 0 and avg / cost or nil, perSecond = avg / cast,
        weaponPart = weaponPart and weaponPart * mult, bonusPart = info.weapon and bonusPart * mult or nil,
        weaponUnknown = info.weapon and (m.weaponAvg or 0) <= 0 or nil,
    }
end

-- 950 -> "950", 1234 -> "1.2k", 12345 -> "12k".
function C.Short(n)
    n = tonumber(n) or 0
    if n < 1000 then return string.format("%d", math.floor(n + 0.5)) end
    if n < 10000 then return (string.format("%.1fk", n / 1000):gsub("%.0k", "k")) end
    return string.format("%dk", math.floor(n / 1000 + 0.5))
end

-- ---- Talents: read from each talent's live tooltip (current rank) ----
-- Each sentence becomes an effect: { kind = "pct"|"crit"|"stat", value, school, spells, heal, all, ranged, stat }.

local STATS = { strength = 1, agility = 2, stamina = 3, intellect = 4, spirit = 5 }

local function Targets(subject)
    local t = {}
    local s = subject:lower()
    for word in pairs(C.SCHOOLS) do -- whole words only: "Starfire" is not Fire
        if s:find("%f[%a]" .. word:lower() .. "%f[%A]") then t.school = word end
    end
    if s:find("heal") then t.heal = true end
    if s:find("ranged") then t.ranged = true end
    if not t.school and not t.heal and not t.ranged then
        local list = {}
        local names = subject:gsub(" spells?$", ""):gsub(" abilities$", ""):gsub(",? and ", ", ")
        for n in names:gmatch("[^,]+") do
            n = n:gsub("^%s+", ""):gsub("%s+$", "")
            if n ~= "" and n:lower() ~= "your" then list[#list + 1] = n end
        end
        if #list > 0 then t.spells = list else t.all = true end
    end
    return t
end

local function Add(out, kind, value, target)
    target.kind, target.value = kind, tonumber(value)
    out[#out + 1] = target
end

function C.ParseTalentText(text)
    local out = {}
    text = Clean(text)
    for sentence in (text .. "."):gmatch("([^%.]+)%.") do
        local s = sentence
        local subject, v = s:match("critical strike damage bonus of your (.-) by (%d+)%%")
        if subject then Add(out, "crit", v, Targets(subject))
        else
            v = s:match("[Yy]our ranged weapon critical strike damage bonus by (%d+)%%")
            if v then Add(out, "crit", v, { ranged = true }) end
        end
        if not subject and not v then
            local amount, stat = s:match("by up to (%d+)%% of your total (%a+)")
            if amount and STATS[stat:lower()] then
                local t = { stat = STATS[stat:lower()] }
                t.heal = s:lower():find("healing") ~= nil
                t.damage = s:lower():find("damage") ~= nil
                Add(out, "stat", amount, t)
            else
                subject, v = s:match("damage done by your (.-) by (%d+)%%")
                if not subject then subject, v = s:match("damage caused by your (.-) by (%d+)%%") end
                if not subject then subject, v = s:match("amount healed by your (.-) by (%d+)%%") end
                if not subject then
                    v = s:match("effect of all healing spells by (%d+)%%") or s:match("healing done by your spells by (%d+)%%")
                    if v then subject = "healing spells" end
                end
                if not subject then
                    v = s:match("damage you deal with ranged weapons by (%d+)%%")
                    if v then subject = "ranged" end
                end
                if not subject then
                    v = s:match("[Yy]our spell damage by (%d+)%%") or s:match("[Yy]our spell damage and [%a ]- by (%d+)%%")
                    if v then subject = "your" end
                end
                if subject then Add(out, "pct", v, Targets(subject)) end
            end
        end
    end
    return out
end

-- Whether a talent effect touches this spell.
function C.Applies(effect, name, info)
    if effect.all then return info.kind == "damage" and not info.weapon end
    if effect.heal then return info.kind == "heal" end
    if effect.ranged then return info.weapon == "ranged" end
    if effect.school then return info.kind == "damage" and info.school == effect.school end
    if effect.spells and name then
        for _, n in ipairs(effect.spells) do
            if name == n or name:find(n, 1, true) or n:find(name, 1, true) then return true end
        end
    end
    return false
end

-- Talent totals for one spell: damage/heal %, crit bonus %, and extra power from stats.
-- stats = { [1] = strength, ... [5] = spirit }
function C.TalentTotals(effects, name, info, stats)
    local pct, critBonus, power = 0, 0, 0
    for _, e in ipairs(effects or {}) do
        if e.kind == "stat" then
            if (info.kind == "heal" and e.heal) or (info.kind == "damage" and e.damage and not info.weapon) then
                power = power + (stats and stats[e.stat] or 0) * e.value / 100
            end
        elseif C.Applies(e, name, info) then
            if e.kind == "pct" then pct = pct + e.value else critBonus = critBonus + e.value end
        end
    end
    return pct, critBonus, power
end
