-- Priest one-button macro (user, 2026-12-11: "Build them" for Rogue, Priest and Warlock): a DAMAGE button only. A macro
-- cannot see who is hurt, so there is no healing line; the heal and the shield are on the modifier keys. The shared
-- work (spec, live values, simulation, fitting, logging, the icon) is in ClassButton.lua; this file says what it is:
--   shadow            Shadow Word: Pain (and Devouring Plague) once per target, Mind Blast once, Mind Flay once when
--                     the live values say it beats the wand, then the wand (no wand: Mind Flay, else Smite).
--   holy / discipline Holy Fire and Shadow Word: Pain once per target, Mind Blast once, then Smite or the wand,
--                     whichever the live values say hits harder.
--   Shift = the wand at any time, Ctrl = a heal on yourself, Alt = Power Word: Shield on yourself.
-- Shadowform is never cast and never broken by the macro: nothing holy is in the shadow list, and when you know
-- Shadowform the heal, the shield and every holy line carry [noform] so they do nothing while you are in it
-- (holy spells would drop the form: unverified on Forever). Dots are cast again only when a stated-input
-- simulation gains 8% or more (never in a ten second fight). NOT tuned from fight logs: none exist.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local K = DufforthTweaksHelperClassButton
local P = {}
DufforthTweaksHelperPriest = P

P.WAND = "Shoot"
P.HEALS = { "Lesser Heal", "Heal", "Flash Heal" } -- the order when the live values cannot be read
P.SHIELD = "Power Word: Shield"
-- Devouring Plague (a racial with a 3 minute cooldown) stays on its own key: a castsequence step that is refused for
-- its cooldown would hold the whole button.
P.SHADOW_DOTS = { "Shadow Word: Pain" }
P.HOLY_DOTS = { "Holy Fire", "Shadow Word: Pain" }
P.HOLY_SCHOOL = { ["Holy Fire"] = true, ["Smite"] = true }
P.ALL = { "Shadow Word: Pain", "Holy Fire", "Mind Blast", "Mind Flay", "Smite", "Lesser Heal", "Heal", "Flash Heal" }

-- Which layout: Shadow when the spec says so, or when no spec is known and you know Shadowform.
function P.IsShadow(ctx)
    if ctx.spec == "shadow" then return true end
    return ctx.spec == nil and ctx.known["Shadowform"] and true or false
end

-- The self heal with the most healing per mana (live values), else the first of P.HEALS you know.
function P.Heal(known, values)
    local best, bestScore
    for _, name in ipairs(P.HEALS) do
        local v = values[name]
        if known[name] and v and v.perMana and (not bestScore or v.perMana > bestScore) then best, bestScore = name, v.perMana end
    end
    if best then return best end
    for _, name in ipairs(P.HEALS) do if known[name] then return name end end
end

function P.Build(ctx)
    local known = ctx.known
    local values = ctx.values or K.Values(known, P.ALL)
    local seconds = ctx.seconds or K.FIGHT_SECONDS
    local shadow = P.IsShadow(ctx)
    local form = known["Shadowform"] and true or false
    local wand = ctx.wand and true or false
    -- The main spell: Smite for Holy and Discipline; Shadow uses Mind Flay when it beats the wand.
    local main = (not shadow and known["Smite"]) and "Smite" or nil
    local mf = shadow and known["Mind Flay"] and values["Mind Flay"] or nil
    local fillerName, how
    if shadow then
        if mf and ctx.wandDps and K.FillerRate(mf) >= ctx.wandDps then fillerName, how = nil, "flay" -- cast once in the list
        elseif mf and not wand then fillerName, how = "Mind Flay", "only" end
        if not fillerName and not wand then fillerName = known["Smite"] and not form and "Smite" or nil end
    else
        local sv = main and values[main] or nil
        if main and wand and sv and ctx.wandDps and K.FillerRate(sv) < ctx.wandDps then main = nil; how = "wand" end
        fillerName = main
    end
    local useWand = wand and not fillerName
    local filler = useWand and P.WAND or fillerName
    if not filler and not (mf and how == "flay") then return nil end
    local rate = useWand and ctx.wandDps or (fillerName and values[fillerName] and K.FillerRate(values[fillerName])) or ctx.wandDps
    -- Damage over time you know, long casts first; one that does less inside a fight than the filler stays out.
    local wanted = shadow and P.SHADOW_DOTS or P.HOLY_DOTS
    local dots, left = {}, {}
    for _, name in ipairs(wanted) do
        if known[name] then
            if K.DotPays(values[name], rate, seconds) then dots[#dots + 1] = name else left[#left + 1] = name end
        end
    end
    dots = K.SortByCast(dots, values)
    local once = {}
    for _, name in ipairs(dots) do once[#once + 1] = name end
    if known["Mind Blast"] then once[#once + 1] = "Mind Blast" end -- a cooldown spell goes after the dots
    if how == "flay" then once[#once + 1] = "Mind Flay"; fillerName = nil end
    local info = { shadow = shadow, filler = filler, how = how, dots = dots, once = once, notWorth = left, wand = wand,
        heal = P.Heal(known, values), shield = known[P.SHIELD] and P.SHIELD or nil, noform = form }
    local dotValues = {}
    for _, name in ipairs(dots) do if values[name] then dotValues[#dotValues + 1] = values[name] end end
    if fillerName and values[fillerName] and #dots > 0 and #dotValues == #dots then
        info.every, info.gain = K.RefreshEvery(dotValues, values[fillerName], seconds)
    end
    local function build(skip)
        local lines = {}
        if not skip.tooltip then lines[#lines + 1] = "#showtooltip" end
        local nf = form and ",noform" or ""
        local keys = {}
        if wand then keys[#keys + 1] = { "mod:shift", "!" .. P.WAND } end
        if info.heal and not skip.heal then keys[#keys + 1] = { "mod:ctrl" .. nf .. ",target=player", info.heal } end
        if info.shield and not skip.shield then keys[#keys + 1] = { "mod:alt" .. nf .. ",target=player", info.shield } end
        local line = K.CastLine(keys)
        if line then lines[#lines + 1] = line end
        local list = {}
        for _, name in ipairs(once) do if not (skip.once or {})[name] then list[#list + 1] = name end end
        local holy = false
        for _, name in ipairs(list) do if P.HOLY_SCHOOL[name] then holy = true end end
        if filler and P.HOLY_SCHOOL[filler] then holy = true end
        local cond = "harm,nodead" .. ((form and holy) and ",noform" or "")
        local last = filler == P.WAND and ("!" .. P.WAND) or filler
        if info.every and fillerName then
            local seq = {}
            for _, name in ipairs(dots) do seq[#seq + 1] = name end
            for _ = 1, info.every do seq[#seq + 1] = fillerName end
            lines[#lines + 1] = K.Sequence(cond, seq, true)
        else
            if #list > 0 then lines[#lines + 1] = K.Sequence(cond, list, false) end
            lines[#lines + 1] = "/cast [" .. cond .. "] " .. last
        end
        return lines, info
    end
    local attempts = { {}, { tooltip = true }, { tooltip = true, shield = true }, { tooltip = true, shield = true, heal = true } }
    local extra = { ["Mind Blast"] = true }
    attempts[#attempts + 1] = { tooltip = true, shield = true, heal = true, once = extra }
    return K.Fit(build, attempts)
end

function P.Describe(info)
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
    local keys = L["Shift: the wand."]
    if info.heal then keys = keys .. " " .. string.format(L["Ctrl: %s on yourself."], L[info.heal]) end
    if info.shield then keys = keys .. " " .. string.format(L["Alt: %s on yourself."], L[info.shield]) end
    if info.noform then keys = keys .. " " .. L["Ctrl and Alt do nothing while you are in Shadowform (a holy spell would drop it)."] end
    return text .. "\n" .. keys
end

P.OWN_KEYS = function() return L["On their own keys: healing others, Shadowform, Devouring Plague, Inner Fire, Fade, Psychic Scream and Dispel. The button has no healing line: a macro cannot see who is hurt."] end

P.help = L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: each damage-over-time spell once per target, Mind Blast, then Smite (or the wand). Hold |cffffd100Shift|r for the wand, |cffffd100Ctrl|r to heal yourself, |cffffd100Alt|r for Power Word: Shield. It never enters or breaks Shadowform."]

P.object = K.New({
    token = "PRIEST", key = "priest", class = "PRIEST", build = P.Build, describe = P.Describe,
    ownKeys = P.OWN_KEYS, help = P.help, manaClass = true,
})
