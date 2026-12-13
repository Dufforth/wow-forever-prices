-- Warlock one-button macro (user, 2026-12-11: "Build them" for Rogue, Priest and Warlock). The shared work
-- (spec, live values, simulation, fitting, logging, the icon) is in ClassButton.lua; this file says what the macro is:
--   pet      /petattack on every press (sends your pet; harmless without one)
--   dots     the damage-over-time spells of your spec, once per target (reset=target/combat, "nil" ends the list),
--            long casts first. A dot stays out when the live Forever values say it does less inside a fight of about
--            ten seconds than the filler would in the same time.
--   filler   Shadow Bolt (or Searing Pain), chosen from the LIVE spell values; the wand when its damage per second
--            is higher, or when no spell is known. Shift = the wand at any time (out of mana).
-- Specs (the one shared choice, Auto reads talents): Affliction casts every shadow dot, Demonology Corruption and
-- Immolate, Destruction Immolate first. The dots are cast again only when a stated-input simulation gains 8% or more
-- (it never does in a ten second fight).
-- Stays on its own keys: Life Tap, Drain Soul, Fear, Death Coil, Health Funnel and every summon. No spell here uses
-- a soul shard (Soul Fire, Shadowburn and Drain Soul stay on your bars). NOT tuned from fight logs: none exist.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local K = DufforthTweaksHelperClassButton
local Z = {}
DufforthTweaksHelperWarlock = Z

Z.DOTS = {
    affliction = { "Corruption", "Curse of Agony", "Siphon Life", "Immolate" },
    demonology = { "Corruption", "Immolate" },
    destruction = { "Immolate", "Corruption" },
    default = { "Immolate", "Corruption", "Curse of Agony" },
}
Z.FILLERS = { "Shadow Bolt", "Searing Pain" }
Z.WAND = "Shoot"

local function AllNames()
    local list, seen = {}, {}
    for _, group in pairs(Z.DOTS) do
        for _, n in ipairs(group) do if not seen[n] then seen[n] = true; list[#list + 1] = n end end
    end
    for _, n in ipairs(Z.FILLERS) do list[#list + 1] = n end
    return list
end

-- ctx: { known, spec, wand, wandDps, values (optional: read when missing), seconds }. Returns lines, info or nil.
function Z.Build(ctx)
    local known = ctx.known
    local values = ctx.values or K.Values(known, AllNames())
    local seconds = ctx.seconds or K.FIGHT_SECONDS
    -- The filler: the best spell you know, or the wand when it hits harder per second (or there is no spell).
    local spell, how = K.Filler(Z.FILLERS, known, values)
    local fv = spell and values[spell] or nil
    local wand = ctx.wand and true or false
    local useWand = false
    if wand and not spell then useWand = true; how = "only"
    elseif wand and fv and ctx.wandDps and K.FillerRate(fv) < ctx.wandDps then useWand = true; how = "wand" end
    local filler = useWand and Z.WAND or spell
    if not filler then return nil end
    local rate = useWand and ctx.wandDps or K.FillerRate(fv)
    -- The dots of the spec you play that you know, long casts first; a dot that does not pay inside the fight stays out.
    local wanted = Z.DOTS[ctx.spec or ""] or Z.DOTS.default
    local names, left = {}, {}
    for _, name in ipairs(wanted) do
        if known[name] then
            if K.DotPays(values[name], rate, seconds) then names[#names + 1] = name else left[#left + 1] = name end
        end
    end
    names = K.SortByCast(names, values)
    local info = { filler = filler, how = how, dots = names, notWorth = left, wand = wand, seconds = seconds }
    -- Cast again after k fillers only when the simulation gains 8% or more (spell filler, every dot's values read).
    local dotValues = {}
    for _, name in ipairs(names) do if values[name] then dotValues[#dotValues + 1] = values[name] end end
    if not useWand and fv and #names > 0 and #dotValues == #names then
        info.every, info.gain = K.RefreshEvery(dotValues, fv, seconds)
    end
    local function build(skip)
        local lines = {}
        if not skip.tooltip then lines[#lines + 1] = "#showtooltip" end
        if wand then lines[#lines + 1] = "/cast [mod:shift] !" .. Z.WAND end
        lines[#lines + 1] = "/petattack [harm,nodead]"
        local list = {}
        for _, name in ipairs(names) do if not (skip.dots or {})[name] then list[#list + 1] = name end end
        local last = filler == Z.WAND and ("!" .. Z.WAND) or filler
        if info.every and not useWand then
            for _ = 1, info.every do list[#list + 1] = filler end
            lines[#lines + 1] = K.Sequence("harm,nodead", list, true)
        else
            if #list > 0 then lines[#lines + 1] = K.Sequence("harm,nodead", list, false) end
            lines[#lines + 1] = "/cast [harm,nodead] " .. last
        end
        return lines, info
    end
    local attempts = { {}, { tooltip = true } }
    for i = #names, 1, -1 do
        local dots = {}
        for j = #names, i, -1 do dots[names[j]] = true end
        attempts[#attempts + 1] = { tooltip = true, dots = dots }
    end
    return K.Fit(build, attempts)
end

function Z.Describe(info)
    local parts = {}
    if info.dots and #info.dots > 0 then
        local names = {}
        for i, n in ipairs(info.dots) do names[i] = L[n] end
        parts[#parts + 1] = string.format(L["%s once per target"], table.concat(names, ", "))
    end
    local filler = info.filler == "Shoot" and L["the wand"] or L[info.filler]
    parts[#parts + 1] = string.format(L["then %s on every press"], filler)
    local text = table.concat(parts, ", ") .. "."
    if info.notWorth and #info.notWorth > 0 then
        local names = {}
        for i, n in ipairs(info.notWorth) do names[i] = L[n] end
        text = text .. " " .. string.format(L["Left out (does less than the filler in a short fight): %s."], table.concat(names, ", "))
    end
    if info.every then text = text .. " " .. string.format(L["The dots are cast again after every %d fillers."], info.every) end
    return text .. " " .. L["Your pet attacks on every press. Shift casts the wand at any time."]
end

Z.OWN_KEYS = function() return L["On their own keys: Life Tap, Drain Soul, Fear, Death Coil, Health Funnel and your summons. No soul shard is spent by this button."] end

Z.help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: your pet attacks, each damage-over-time spell goes on once per target, then Shadow Bolt (or the wand). Hold |cffffd100Shift|r for the wand when you are out of mana. Life Tap, Drain Soul, Fear and your summons stay on their own keys."]

Z.object = K.New({
    token = "WARLOCK", key = "warlock", class = "WARLOCK", build = Z.Build, describe = Z.Describe,
    ownKeys = Z.OWN_KEYS, help = Z.help, manaClass = true,
})
