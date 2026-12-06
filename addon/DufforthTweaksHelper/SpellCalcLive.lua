-- Spell values, the game side: reads the spell's tooltip, cost and cast time, your spell power, healing power,
-- attack power, weapon damage, crit and stats, and your talents' own tooltips, then asks SpellCalc.lua for the
-- number. Everything is read live from the client (Forever data); only the coefficient rule is generic.
-- Cheap in combat: the parsed tooltip is kept per spell rank, the bonuses are read once per change (Invalidate).
local C = DufforthTweaksHelperSpellCalc
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end

-- ---- Hidden tooltip for scans ----
local scanTip
local function Tip()
    if scanTip then return scanTip end
    if not CreateFrame then return nil end
    local ok, tip = pcall(CreateFrame, "GameTooltip", "DufforthTweaksHelperSpellScanTip", nil, "GameTooltipTemplate")
    if not ok or not tip then return nil end
    scanTip = tip
    return tip
end

local function TipLines(fill)
    local tip = Tip()
    if not tip or not tip.SetOwner then return {} end
    pcall(tip.SetOwner, tip, WorldFrame or UIParent, "ANCHOR_NONE")
    if tip.ClearLines then pcall(tip.ClearLines, tip) end
    pcall(fill, tip)
    local lines = {}
    local count = Call(tip.NumLines, tip) or 0
    for i = 1, count do
        local fs = _G["DufforthTweaksHelperSpellScanTipTextLeft" .. i]
        local text = fs and Call(fs.GetText, fs)
        if type(text) == "string" then lines[#lines + 1] = text end
    end
    return lines
end
C.TipLines = TipLines

-- ---- One spell rank ----

function C.Description(spellID)
    local text = Call(GetSpellDescription, spellID)
    if (type(text) ~= "string" or text == "") and C_Spell and C_Spell.GetSpellDescription then
        text = Call(C_Spell.GetSpellDescription, spellID)
    end
    if type(text) == "string" and text ~= "" then return text end
    -- The description is the last long line of the spell's tooltip.
    local lines = C.TipLines(function(tip) tip:SetSpellByID(spellID) end)
    for i = #lines, 1, -1 do if #lines[i] > 25 then return lines[i] end end
end

-- name, cast time (s), cost, power type (0 = mana), spell level, rank text
function C.Basics(spellID)
    local name, rank, castMs
    if GetSpellInfo then
        local n, r, _, ms = Call(GetSpellInfo, spellID)
        name, rank, castMs = n, r, ms
    end
    if not name and C_Spell and C_Spell.GetSpellInfo then
        local t = Call(C_Spell.GetSpellInfo, spellID)
        if type(t) == "table" then name, castMs = t.name, t.castTime end
    end
    local cost, ptype
    local costs = Call(GetSpellPowerCost, spellID) or (C_Spell and Call(C_Spell.GetSpellPowerCost, spellID))
    if type(costs) == "table" then
        for _, c in ipairs(costs) do
            if type(c) == "table" and (c.cost or 0) > 0 then cost, ptype = c.cost, c.type; break end
        end
    end
    if not cost then
        for _, line in ipairs(C.TipLines(function(tip) tip:SetSpellByID(spellID) end)) do
            local n = line:match("^(%d+) Mana")
            if n then cost, ptype = tonumber(n), 0; break end
        end
    end
    local level = Call(GetSpellLevelLearned, spellID)
    return name, (tonumber(castMs) or 0) / 1000, cost or 0, ptype or 0, tonumber(level), rank
end

-- ---- Your bonuses (read once per change) ----

local snapshot, generation = nil, 0
function C.Invalidate(talentsToo)
    snapshot = nil
    generation = generation + 1
    if talentsToo then C.talents = nil end
end

function C.Talents()
    if C.talents then return C.talents end
    local effects = {}
    local tabs = Call(GetNumTalentTabs) or 0
    for tab = 1, tabs do
        for i = 1, (Call(GetNumTalents, tab) or 0) do
            local _, _, _, _, rank = Call(GetTalentInfo, tab, i)
            if (tonumber(rank) or 0) > 0 then
                local lines = C.TipLines(function(tip) tip:SetTalent(tab, i) end)
                local current = {}
                for j = 2, #lines do
                    if lines[j]:find("^Next [Rr]ank") then break end
                    current[#current + 1] = lines[j]
                end
                for _, e in ipairs(C.ParseTalentText(table.concat(current, " "))) do effects[#effects + 1] = e end
            end
        end
    end
    C.talents = effects
    return effects
end

local function Snapshot()
    if snapshot then return snapshot end
    local s = { power = {}, crit = {}, stats = {} }
    for word, i in pairs(C.SCHOOLS) do
        s.power[word] = tonumber(Call(GetSpellBonusDamage, i)) or 0
        s.crit[word] = (tonumber(Call(GetSpellCritChance, i)) or 0) / 100
    end
    s.heal = tonumber(Call(GetSpellBonusHealing)) or 0
    s.healCrit = 0
    for word, c in pairs(s.crit) do if word ~= "Physical" and c > s.healCrit then s.healCrit = c end end
    s.meleeCrit = (tonumber(Call(GetCritChance)) or 0) / 100
    s.rangedCrit = (tonumber(Call(GetRangedCritChance)) or 0) / 100
    local base, pos, neg = Call(UnitAttackPower, "player")
    s.ap = (tonumber(base) or 0) + (tonumber(pos) or 0) + (tonumber(neg) or 0)
    base, pos, neg = Call(UnitRangedAttackPower, "player")
    s.rap = (tonumber(base) or 0) + (tonumber(pos) or 0) + (tonumber(neg) or 0)
    local lo, hi = Call(UnitDamage, "player")
    s.melee = ((tonumber(lo) or 0) + (tonumber(hi) or 0)) / 2
    local _, rlo, rhi = Call(UnitRangedDamage, "player")
    s.ranged = ((tonumber(rlo) or 0) + (tonumber(rhi) or 0)) / 2
    for i = 1, 5 do
        local _, effective = Call(UnitStat, "player", i)
        s.stats[i] = tonumber(effective) or 0
    end
    snapshot = s
    return s
end
C.Snapshot = Snapshot

-- The modifiers for one parsed spell.
function C.Mods(info, name, castTime, cost, level)
    local s = Snapshot()
    local m = { castTime = castTime, cost = cost, spellLevel = level, ap = s.ap }
    if info.kind == "heal" then
        m.power, m.crit = s.heal, s.healCrit
    elseif info.weapon == "ranged" then
        m.weaponAvg, m.crit, m.ap = s.ranged, s.rangedCrit, s.rap
    elseif info.weapon or info.school == "Physical" then
        m.weaponAvg, m.crit = s.melee, s.meleeCrit
    else
        m.power, m.crit = s.power[info.school or "Physical"] or 0, s.crit[info.school or "Physical"] or 0
        if not info.school then m.power = 0 end
    end
    local pct, critBonus, extra = C.TalentTotals(C.Talents(), name, info, s.stats)
    m.pct, m.critBonusPct, m.power = pct, critBonus, (m.power or 0) + extra
    return m
end

-- ---- The value of a spell rank: result table or nil ----
local parsed, values = {}, {}
function C.Forget() parsed, values = {}, {}; C.Invalidate(true) end

function C.Value(spellID)
    if not spellID then return nil end
    local v = values[spellID]
    if v and v.gen == generation then return v end
    local p = parsed[spellID]
    if p == nil then
        local name, castTime, cost, ptype, level, rank = C.Basics(spellID)
        local info = name and C.ParseDescription(C.Description(spellID), name)
        p = info and { info = info, name = name, castTime = castTime, cost = cost, ptype = ptype, level = level, rank = rank } or false
        parsed[spellID] = p
    end
    if not p then return nil end
    local m = C.Mods(p.info, p.name, p.castTime, p.cost, p.level)
    v = C.Compute(p.info, m)
    v.gen, v.name, v.rank, v.ptype, v.info, v.talentPct, v.spellID = generation, p.name, p.rank, p.ptype, p.info, m.pct, spellID
    if v.ptype ~= 0 then v.perMana = nil end
    values[spellID] = v
    return v
end

-- Hover lines for a value: { left, right } pairs.
function C.HoverLines(v)
    local out = {}
    local function add(a, b) out[#out + 1] = { a, b } end
    add(v.kind == "heal" and L["Expected heal per cast"] or L["Expected damage per cast"], C.Short(v.avg))
    if v.hit > 0 then add(L["Normal hit / critical hit"], C.Short(v.hit) .. " / " .. C.Short(v.hit * v.critMult)) end
    if v.dot > 0 then add(L["Over time"], C.Short(v.dot)) end
    add(L["Crit chance"], string.format("%d%%", math.floor(v.crit * 100 + 0.5)))
    if v.perMana then add(L["Per mana"], string.format("%.1f", v.perMana)) end
    add(L["Per cast second"], C.Short(v.perSecond))
    if (v.talentPct or 0) ~= 0 then add(L["From talents"], string.format("+%d%%", v.talentPct)) end
    if v.coefDirect > 0 or v.coefDot > 0 then
        add(L["Bonus coefficient (unverified)"], string.format("%.2f", v.coefDirect + v.coefDot))
    end
    return out
end
