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

-- A number the addon may read: nil when the game hides it (secret values on the Midnight engine, in combat).
function C.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return tonumber(v)
end

-- The real tooltip text of each spell the addon reads, kept so the weapon phrasings can be checked against
-- Forever's own text (DufforthTweaksHelperDB.spellValues.tooltips[name] = text).
function C.KeepTooltip(name, text)
    if type(name) ~= "string" or type(text) ~= "string" or not DufforthTweaksHelperDB then return end
    local sv = DufforthTweaksHelperDB.spellValues
    if type(sv) ~= "table" then return end
    sv.tooltips = sv.tooltips or {}
    sv.tooltips[name] = text:sub(1, 300)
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
function C.Generation() return generation end

function C.Invalidate(talentsToo)
    snapshot = nil
    generation = generation + 1
    if talentsToo then C.talents = nil end
end

-- Your talents' bonuses, read the way Forever's own talent window reads them (Blizzard_FrameXML/Cata/TalentFrameBase.lua):
-- C_SpecializationInfo.GetTalentInfo({ specializationIndex = tab, talentIndex = i }) gives each talent's rank and id, and
-- C_TooltipInfo.GetTalent(talentID) its tooltip text. (GetNumTalentTabs / GetNumTalents / GetTalentInfo(tab, i) are not in
-- Forever's catalog.) Read once and kept until a talent changes (Invalidate(true)); nothing runs per frame.
-- C.talentsState: "ok" = every talent read, "partial" = some rank or text was hidden or missing, "unavailable" = the game
-- gave no talent data. Then the value is shown without the bonuses that could not be read, and the hover says so.
local MAX_TABS, MAX_TALENTS = 3, 40

local function SafeText(v)
    if type(v) ~= "string" then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The current-rank lines of a talent's tooltip text ("Next rank:" and what follows are left out), or nil.
local function TalentLines(talent)
    local data = Call(C_TooltipInfo and C_TooltipInfo.GetTalent, talent.talentID, false)
    local out, hidden
    if type(data) == "table" and type(data.lines) == "table" then
        if TooltipUtil and TooltipUtil.SurfaceArgs then Call(TooltipUtil.SurfaceArgs, data) end
        out = {}
        for j, line in ipairs(data.lines) do
            if TooltipUtil and TooltipUtil.SurfaceArgs then Call(TooltipUtil.SurfaceArgs, line) end
            local text = type(line) == "table" and SafeText(line.leftText) or nil
            if j > 1 and type(line) == "table" and line.leftText ~= nil and not text then hidden = true end -- a secret line
            if j > 1 then
                if text and text:find("^Next [Rr]ank") then break end
                if text then out[#out + 1] = text end
            end
        end
    end
    if out and #out > 0 then return out, hidden end
    -- No tooltip data: the talent's own spell description is the current rank's text.
    local text = SafeText(Call(GetSpellDescription, talent.spellID))
        or SafeText(C_Spell and Call(C_Spell.GetSpellDescription, talent.spellID))
    return text and { text } or nil
end

function C.Talents()
    if C.talents then return C.talents end
    local effects, unread = {}, 0
    local read = C_SpecializationInfo and C_SpecializationInfo.GetTalentInfo
    if type(read) ~= "function" then
        C.talents, C.talentsState = effects, "unavailable"
        return effects
    end
    for tab = 1, MAX_TABS do
        for i = 1, MAX_TALENTS do
            local ok, talent = pcall(read, { specializationIndex = tab, talentIndex = i, isInspect = false, isPet = false })
            if not ok then unread = unread + 1; break end
            if type(talent) ~= "table" then break end -- past the last talent of this tree
            local rank = talent.rank
            if issecretvalue and issecretvalue(rank) then
                unread = unread + 1
            elseif (tonumber(rank) or 0) > 0 then
                local lines, hidden = TalentLines(talent)
                if hidden then unread = unread + 1 end
                if lines then
                    for _, e in ipairs(C.ParseTalentText(table.concat(lines, " "))) do effects[#effects + 1] = e end
                elseif not hidden then
                    unread = unread + 1
                end
            end
        end
    end
    C.talents, C.talentsState = effects, unread > 0 and "partial" or "ok"
    return effects
end

-- One number the game may hide in combat: read it through Plain; a hidden read keeps the last readable value
-- (C.lastStats), and stays nil only if it was never readable. `stale` is set when an old value stood in.
-- A read that returns nothing (the call is missing on this client) is a plain 0, as before; only a hidden one is unread.
local function Num(v)
    if v == nil then return 0 end
    if issecretvalue and issecretvalue(v) then return nil end
    return tonumber(v) or 0
end

local function Last(key, value, s)
    C.lastStats = C.lastStats or {}
    value = Num(value)
    if value ~= nil then C.lastStats[key] = value; return value end
    s.stale = true
    return C.lastStats[key]
end

-- A sum of readable parts (attack power: base + bonuses); one hidden part makes the whole sum unreadable.
local function Sum(key, s, ...)
    local total = 0
    for i = 1, select("#", ...) do
        local part = Num((select(i, ...)))
        if part == nil then return Last(key, nil, s) end
        total = total + part
    end
    return Last(key, total, s)
end

local function ReadWeapons(s)
    -- Weapon hits: a hidden (secret) or missing value keeps the last one read, so a strike never drops to its bonus.
    local lo, hi = Call(UnitDamage, "player")
    lo, hi = C.Plain(lo), C.Plain(hi)
    if lo and hi and hi > 0 then C.lastMelee = (lo + hi) / 2 end
    s.melee = C.lastMelee or 0
    local _, rlo, rhi = Call(UnitRangedDamage, "player")
    rlo, rhi = C.Plain(rlo), C.Plain(rhi)
    if rlo and rhi and rhi > 0 then C.lastRanged = (rlo + rhi) / 2 end
    s.ranged = C.lastRanged or 0
end

-- The player's bonuses, each read through Plain. s.missing lists what was never readable: such a snapshot is
-- returned for this call but not kept, and C.Mods gives no value from it (never zeros standing in for hidden numbers).
local function ReadStats(s)
    for word, i in pairs(C.SCHOOLS) do
        s.power[word] = Last("power" .. word, Call(GetSpellBonusDamage, i), s)
        local crit = Last("crit" .. word, Call(GetSpellCritChance, i), s)
        s.crit[word] = crit and crit / 100
    end
    s.heal = Last("heal", Call(GetSpellBonusHealing), s)
    local healCrit
    for word, c in pairs(s.crit) do
        if word ~= "Physical" and (not healCrit or c > healCrit) then healCrit = c end
    end
    s.healCrit = healCrit
    local melee, ranged = Last("meleeCrit", Call(GetCritChance), s), Last("rangedCrit", Call(GetRangedCritChance), s)
    s.meleeCrit, s.rangedCrit = melee and melee / 100, ranged and ranged / 100
    s.ap = Sum("ap", s, Call(UnitAttackPower, "player"))
    s.rap = Sum("rap", s, Call(UnitRangedAttackPower, "player"))
    for i = 1, 5 do
        local _, effective = Call(UnitStat, "player", i)
        s.stats[i] = Last("stat" .. i, effective, s)
    end
end

local function Complete(s)
    if s.ap == nil or s.rap == nil or s.heal == nil or s.healCrit == nil or s.meleeCrit == nil or s.rangedCrit == nil then return false end
    for word in pairs(C.SCHOOLS) do
        if s.power[word] == nil or s.crit[word] == nil then return false end
    end
    for i = 1, 5 do if s.stats[i] == nil then return false end end
    return true
end

local function Snapshot()
    if snapshot then return snapshot end
    local s = { power = {}, crit = {}, stats = {} }
    ReadStats(s)
    ReadWeapons(s)
    s.complete = Complete(s)
    if s.complete then snapshot = s end -- never keep one built from numbers that were never readable
    return s
end
C.Snapshot = Snapshot

-- The modifiers for one parsed spell.
function C.Mods(info, name, castTime, cost, level)
    local s = Snapshot()
    if not s.complete then return nil end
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
    if info.weapon and info.bonusSpellPower then m.bonusPower = s.power[info.bonusSchool or "Holy"] or 0 end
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
        local text = name and C.Description(spellID)
        C.KeepTooltip(name, text)
        local info = name and C.ParseDescription(text, name)
        p = info and { info = info, name = name, castTime = castTime, cost = cost, ptype = ptype, level = level, rank = rank } or false
        parsed[spellID] = p
    end
    if not p then return nil end
    local m = C.Mods(p.info, p.name, p.castTime, p.cost, p.level)
    if not m then C.unreadable = true; return nil end -- never readable (in combat since login): no value yet, nothing kept
    v = C.Compute(p.info, m)
    v.gen, v.name, v.rank, v.ptype, v.info, v.talentPct, v.spellID = generation, p.name, p.rank, p.ptype, p.info, m.pct, spellID
    v.talentUnread = C.talentsState ~= nil and C.talentsState ~= "ok" -- some talent bonuses could not be read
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
    if v.weaponPart then
        add(L["Weapon hit + bonus"], v.weaponUnknown and (L["unknown"] .. " + " .. C.Short(v.bonusPart))
            or (C.Short(v.weaponPart) .. " + " .. C.Short(v.bonusPart)))
        if v.info and v.info.byName then add(L["Weapon ability"], L["by name (unverified)"]) end
    end
    -- What the game's damage meter measured for this spell in your own fights (checks the formula above).
    local A = DufforthTweaksHelperSpellAdvisor
    local key = DufforthTweaksHelper and DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey()
    local real, shown, n
    if A and A.Seen and key then real, shown, n = A.Seen(key, v.name) end
    if real then
        add(L["Seen in your fights (per cast)"], string.format("%s  (%d)", C.Short(real), n))
        if shown and shown > 0 and math.abs(real - shown) > shown * 0.25 then
            add(L["Shown value is off by"], string.format("%+d%%", math.floor((real / shown - 1) * 100 + 0.5)))
        end
    end
    if v.dot > 0 then add(L["Over time"], C.Short(v.dot)) end
    add(L["Crit chance"], string.format("%d%%", math.floor(v.crit * 100 + 0.5)))
    if v.perMana then add(L["Per mana"], string.format("%.1f", v.perMana)) end
    add(L["Per cast second"], C.Short(v.perSecond))
    if (v.talentPct or 0) ~= 0 then add(L["From talents"], string.format("+%d%%", v.talentPct)) end
    if v.talentUnread then add(L["Talent bonuses not included"], L["your talents can't be read"]) end
    if v.coefDirect > 0 or v.coefDot > 0 then
        add(L["Bonus coefficient (unverified)"], string.format("%.2f", v.coefDirect + v.coefDot))
    end
    return out
end
