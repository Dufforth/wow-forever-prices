-- Gameplay summary and fight lines: the 24 hours / 7 days / all-time table and one line (and hover) per fight,
-- for the Logs panel (GameplayLogPanel.lua) and tools/gameplay_report.py. No game calls.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local A = DufforthTweaksHelperGameplayAdvisor
local GL = DufforthTweaksHelperGameplayLog
local S = DufforthTweaksHelperGameplaySim
local Int = A.Int
local function Pct(a, b) return b and b > 0 and math.floor(a * 100 / b + 0.5) or 0 end

-- The summary rows: { label, last 24 hours, last 7 days, all time }.
function A.Summary(c, now)
    local windows = { GL.Window(c, 24, now), GL.Window(c, 168, now), GL.Window(c, nil, now) }
    local rows = {}
    local function Row(label, f)
        local r = { label }
        for i, b in ipairs(windows) do r[i + 1] = f(b) end
        rows[#rows + 1] = r
    end
    local function Played(b) return (b.combat or 0) + (b.active or 0) + (b.idle or 0) end
    Row(L["Played"], function(b) return A.Duration(Played(b)) end)
    Row(L["In combat / idle"], function(b) return string.format("%d%% / %d%%", Pct(b.combat or 0, Played(b)), Pct(b.idle or 0, Played(b))) end)
    Row(L["Fights (died)"], function(b) return string.format("%d (%d)", b.fights or 0, b.died or 0) end)
    Row(L["Kills"], function(b) return Int(b.kills) end)
    Row(L["Damage per second"], function(b) return (b.dmgSec or 0) > 0 and Int(b.dmg / b.dmgSec) or "-" end)
    Row(L["XP per hour"], function(b) return Played(b) > 0 and Int(S.XPRate(b.xp or 0, Played(b))) or "-" end)
    Row(L["Quests taken / done / dropped"], function(b) return string.format("%d / %d / %d", b.qa or 0, b.qc or 0, b.qx or 0) end)
    Row(L["Deaths"], function(b) return Int(b.deaths) end)
    return rows
end

-- One line per fight, and its hover.
function A.FightLine(f, now)
    local ago = A.Duration(math.max(0, (now or f.at) - (f.at or 0)))
    local dps = S.Usable(f) and Int(f.dmg / f.sec) or "-"
    local mob = f.mob and (f.mobLvl and string.format("%s (%d)", f.mob, f.mobLvl) or f.mob) or L["unknown enemy"]
    local result = f.result == "died" and L["|cffff6060died|r"] or ""
    return string.format(L["%s ago  %s  %.1f s  DPS %s  %s"], ago, mob, f.sec or 0, dps, result)
end

function A.FightTip(f)
    local out = { string.format(L["Level %d in %s, %d enemies, %d killed, %s XP"], f.lvl or 0, tostring(f.zone or "?"), f.enemies or 1, f.kills or 0, Int(f.xp)) }
    if f.open and f.open ~= "" then out[#out + 1] = string.format(L["Opener: %s"], f.open) end
    if f.seq and f.seq ~= "" then out[#out + 1] = string.format(L["Rotation: %s"], f.seq) end
    local names = {}
    for spell in pairs(f.dmgBy or {}) do names[#names + 1] = spell end
    table.sort(names, function(a, b) return f.dmgBy[a] > f.dmgBy[b] end)
    for i = 1, math.min(5, #names) do
        local spell = names[i]
        out[#out + 1] = string.format(L["%s: %s damage in %d casts"], spell, Int(f.dmgBy[spell]), (f.casts or {})[spell] or 0)
    end
    if f.taken then out[#out + 1] = string.format(L["Damage taken: %s"], Int(f.taken)) end
    if f.buffs and f.buffs ~= "" then out[#out + 1] = string.format(L["Buffs at the pull: %s"], f.buffs) end
    if f.capped and f.powerSec then out[#out + 1] = string.format(L["Resource full: %.1f s of %.1f s"], f.capped, f.powerSec) end
    return out
end
