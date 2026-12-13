-- The shared half of the Rogue, Priest and Warlock one-button macros (Rogue.lua, Priest.lua, Warlock.lua).
-- Each class file only says WHAT its macro is (which spells, in which order, which spec); this file does the rest the
-- same way for all three, like Shaman.lua and Druid.lua do for theirs:
--   * the spec (the shared choice: Gear / Grind spec buttons, Auto reads talents) and the live spell values;
--   * the simulation that decides whether a damage-over-time spell is worth its global cooldown, and whether it is
--     worth casting again (only when it gains 8% or more);
--   * fitting the macro in 255 characters, writing it out of combat and only when the text changed;
--   * the generic macro (OneButton.lua, G.Plan) when nothing better can be built;
--   * the next-press picture (it follows the macro's own castsequence), the fight log with the spec, the preview.
-- The addon never casts. A macro cannot test health, auras, energy or combo points; only the icon can read what the
-- game lets it read.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local OB = DufforthTweaksHelperOneButton
local CB = {}
DufforthTweaksHelperClassButton = CB

CB.LIMIT = OB.MACRO_LIMIT
CB.GCD = 1.5
CB.FIGHT_SECONDS = 10 -- STATED INPUT (estimate): a solo leveling fight lasts about 8 to 11 s (medians in the Arms Warrior, Shaman and Mage logs)
CB.REPEAT_GAIN = 1.08 -- a damage-over-time spell is cast again only when that gains at least 8%
CB.MAX_FILLERS = 8
CB.RESET = "reset=target/combat"
CB.objects = {}
local FIGHTS_KEPT, MAX_TRIES = 300, 400
local Plain = W.Plain
local SpellName = W.SpellName

local function Lockdown() return InCombatLockdown and InCombatLockdown() and true or false end

-- ---- Spec, spells, live values ----
function CB.Spec(class)
    local GS = DufforthTweaksHelperGearSpec
    if not (GS and GS.Current) then return nil end
    local ok, spec = pcall(GS.Current, class)
    return ok and type(spec) == "table" and spec.key or nil
end

-- name -> { avg, hit, dot, cost, castTime, perSecond, duration } for the listed spells you know; {} when unreadable.
function CB.Values(known, names)
    local out = {}
    local C = DufforthTweaksHelperSpellCalc
    if not (C and C.Value and C_Spell and C_Spell.GetSpellInfo) then return out end
    for _, name in ipairs(names) do
        if known[name] then
            local ok, info = pcall(C_Spell.GetSpellInfo, name)
            local id = ok and type(info) == "table" and info.spellID or nil
            local okv, v = pcall(C.Value, id)
            if okv and type(v) == "table" and type(v.avg) == "number" then
                out[name] = { name = name, avg = v.avg, hit = v.hit or 0, dot = v.dot or 0, cost = v.cost or 0,
                    castTime = v.castTime or 0, perSecond = v.perSecond, perMana = v.perMana,
                    duration = v.info and v.info.duration or nil }
            end
        end
    end
    return out
end

-- Wand damage per second from your own ranged weapon (readable out of combat), or nil.
function CB.WandDps()
    if not UnitRangedDamage then return nil end
    local ok, speed, lo, hi = pcall(UnitRangedDamage, "player")
    if not ok then return nil end
    speed, lo, hi = Plain(speed), Plain(lo), Plain(hi)
    if type(speed) == "number" and speed > 0 and type(lo) == "number" and type(hi) == "number" then
        return (lo + hi) / 2 / speed
    end
end

-- Main-hand auto-attack damage per second (readable out of combat), or nil.
function CB.SwingDps()
    if not (UnitDamage and UnitAttackSpeed) then return nil end
    local ok, lo, hi = pcall(UnitDamage, "player")
    local ok2, speed = pcall(UnitAttackSpeed, "player")
    if not (ok and ok2) then return nil end
    lo, hi, speed = Plain(lo), Plain(hi), Plain(speed)
    if type(lo) == "number" and type(hi) == "number" and type(speed) == "number" and speed > 0 then return (lo + hi) / 2 / speed end
end

function CB.HasWand(known)
    if not (known and known["Shoot"]) then return false end
    if HasWandEquipped then
        local ok, has = pcall(HasWandEquipped)
        if ok then return has and true or false end
    end
    return true -- cannot ask: the spell is known, so assume yes
end

-- Is a dagger in your main hand? (weapon class 2, subclass 15). nil when it cannot be asked.
function CB.Dagger()
    if not (GetInventoryItemID and C_Item and C_Item.GetItemInfoInstant) then return nil end
    local okId, id = pcall(GetInventoryItemID, "player", 16)
    if not okId then return nil end
    if not id then return false end
    local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, id)
    if not ok then return nil end
    return classID == 2 and subClassID == 15
end

-- ---- Is a damage-over-time spell worth its global cooldown, and worth repeating? ----
-- The damage it does inside a fight of `seconds`, per second of casting. The rest of a long dot runs after the fight
-- (the enemy is dead), so it counts for nothing.
function CB.DotRate(d, seconds)
    seconds = seconds or CB.FIGHT_SECONDS
    local live = (d.duration and d.duration > 0) and math.min(1, seconds / d.duration) or 1
    return ((d.hit or 0) + (d.dot or 0) * live) / math.max(d.castTime or 0, CB.GCD)
end

-- fillerRate: damage per second of the filler (a spell: avg / cast time, or the wand's damage per second).
function CB.DotPays(d, fillerRate, seconds)
    if not d or not fillerRate then return true end -- nothing to compare with: keep it
    return CB.DotRate(d, seconds) >= fillerRate
end

function CB.FillerRate(f)
    if not f then return nil end
    return f.avg / math.max(f.castTime or 0, CB.GCD)
end

-- A fight of `seconds` on the global cooldown: dots first, then fillers; with `every` the dots are cast again after
-- that many fillers (the unused part of a dot cast early is lost). Returns the damage dealt inside the fight.
function CB.Simulate(dots, filler, every, seconds)
    local t, damage, fillers = 0, 0, 0
    local expires = {}
    local function applyDots()
        for i, d in ipairs(dots) do
            local start = t
            damage = damage + (d.hit or 0)
            t = t + math.max(d.castTime or 0, CB.GCD)
            local old = expires[i]
            if old and old > start then damage = damage - (d.dot or 0) * (old - start) / (d.duration or 1) end
            expires[i] = start + (d.duration or 0)
            damage = damage + (d.dot or 0)
        end
    end
    applyDots()
    while t < seconds do
        if every and fillers >= every then
            applyDots(); fillers = 0
        else
            damage = damage + filler.avg
            t = t + math.max(filler.castTime or 0, CB.GCD)
            fillers = fillers + 1
        end
    end
    for i, d in ipairs(dots) do
        if expires[i] and expires[i] > seconds then damage = damage - (d.dot or 0) * (expires[i] - seconds) / (d.duration or 1) end
    end
    return damage
end

-- The fillers between two rounds of the dots that gains the most over casting them once, or nil when no k gains
-- at least 8%. Also returns the gain (1.1 = 10%).
function CB.RefreshEvery(dots, filler, seconds)
    if #dots == 0 or not filler or not filler.avg then return nil end
    seconds = seconds or CB.FIGHT_SECONDS
    local once = CB.Simulate(dots, filler, nil, seconds)
    local best, bestGain
    for k = 1, CB.MAX_FILLERS do
        local gain = CB.Simulate(dots, filler, k, seconds) / math.max(once, 1)
        if gain >= CB.REPEAT_GAIN and (not bestGain or gain > bestGain) then best, bestGain = k, gain end
    end
    return best, bestGain
end

-- Of two or more fillers you know, the one to repeat: the faster one when its damage per mana is at least 75% of
-- the other's, else the cheaper one; the first listed when the values cannot be read. Returns the name and why.
function CB.Filler(names, known, values)
    local have = {}
    for _, name in ipairs(names) do if known[name] then have[#have + 1] = name end end
    if #have == 0 then return nil end
    if #have == 1 then return have[1], "only" end
    local a, b = values[have[1]], values[have[2]]
    if not (a and b and a.perSecond and b.perSecond and a.perMana and b.perMana) then return have[1], "default" end
    local fast, slow = have[1], have[2]
    if b.perSecond > a.perSecond then fast, slow = have[2], have[1] end
    if values[fast].perMana >= values[slow].perMana then return fast, "both" end
    if values[fast].perMana >= values[slow].perMana * 0.75 then return fast, "dps" end
    return slow, "mana"
end

-- Keeps the spells in `names` that are known, longest cast first, then the bigger damage; unknown values keep the
-- listed order. Used for the damage-over-time spells.
function CB.SortByCast(names, values)
    local list = {}
    for i, name in ipairs(names) do list[i] = { name = name, i = i, v = values[name] } end
    table.sort(list, function(x, y)
        local cx, cy = x.v and x.v.castTime or 0, y.v and y.v.castTime or 0
        if x.v and y.v and cx ~= cy then return cx > cy end
        if x.v and y.v and x.v.avg ~= y.v.avg then return x.v.avg > y.v.avg end
        return x.i < y.i
    end)
    local out = {}
    for i, e in ipairs(list) do out[i] = e.name end
    return out
end

-- ---- Writing macro lines ----
-- A /cast line of clauses: { { "mod:shift", "!Shoot" }, ... } -> "/cast [mod:shift] !Shoot;[mod:ctrl] X".
function CB.CastLine(clauses)
    if #clauses == 0 then return nil end
    local parts = {}
    for i, c in ipairs(clauses) do parts[i] = "[" .. c[1] .. "] " .. c[2] end
    return "/cast " .. table.concat(parts, ";")
end

function CB.Sequence(cond, names, loop)
    return "/castsequence [" .. cond .. "] " .. CB.RESET .. " " .. table.concat(names, ",") .. (loop and "" or ",nil")
end

local function Size(lines) return #table.concat(lines, "\n") end
CB.Size = Size

-- The first attempt whose macro fits in 255 characters. build(skip) -> lines, info; attempts: a list of skip tables
-- (later ones leave out more). Returns lines, info, skip (the one used), or the last attempt cut to size.
function CB.Fit(build, attempts)
    local lines, info, used
    for _, skip in ipairs(attempts) do
        lines, info = build(skip)
        used = skip
        if not lines then return nil end
        if Size(lines) <= CB.LIMIT then return lines, info, skip end
    end
    while lines and #lines > 2 and Size(lines) > CB.LIMIT do table.remove(lines, 2) end
    return lines, info, used
end

-- ---- One class ----
-- def: token ("ROGUE"), key ("rogue", the saved-variable table), class (GearSpec's class token, same as token),
--      build(ctx) -> lines, info (pure; nil when it cannot build), describe(info) -> text, ownKeys (text),
--      help (text), options (list), notes(obj, pick, ready, why) -> text, castExtra() -> text for the log.
function CB.New(def)
    local obj = { def = def, state = { status = L["Not built yet."] } }
    local state = obj.state
    CB.objects[def.token] = obj
    local fight
    obj.preTries = {}

    local function DB()
        DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
        local db = DufforthTweaksHelperDB
        db[def.key] = db[def.key] or {}
        local o = db[def.key]
        if o.log == nil then o.log = true end
        o.debug = o.debug or {}
        o.debug.errors = o.debug.errors or {}
        o.fights = o.fights or {}
        o.macros = o.macros or {}
        return o
    end
    obj.Options = DB

    function obj.Mine() return OB.Token() == def.token end

    function obj.RecordError(where, message)
        local errors = DB().debug.errors
        local key = where .. ": " .. tostring(message)
        if errors[key] then errors[key] = errors[key] + 1; return end
        local count = 0
        for _ in pairs(errors) do count = count + 1 end
        if count < 30 then errors[key] = 1 end
    end

    -- The facts the builders read (pure inputs for def.build).
    function obj.Context()
        local known = W.KnownSpells() or {}
        local G = OB.generic
        local wand = CB.HasWand(known)
        local ctx = { known = known, spec = CB.Spec(def.class or def.token), wand = wand, wandDps = wand and CB.WandDps() or nil,
            seconds = CB.FIGHT_SECONDS, dagger = CB.Dagger(), swing = CB.SwingDps() }
        ctx.generic = G
        return ctx
    end

    -- The generic macro of OneButton.lua: the fallback when nothing better can be built.
    local function Generic(ctx)
        local A = DufforthTweaksHelperSpellAdvisor
        local lines = OB.generic.Plan(A and A.Candidates and A.Candidates() or {}, { known = ctx.known, wand = ctx.wand })
        return lines
    end

    function obj.Write(lines, info)
        local body = table.concat(lines, "\n")
        state.lines, state.info = lines, info
        if body == state.body then return false end -- unchanged: the sequences keep their place
        local ok, err = OB.SaveMacro(OB.MACRO_NAME, body)
        if not ok then
            state.status = L["|cffff5555Couldn't save the macro: "] .. tostring(err) .. "|r"
            return false
        end
        state.body = body
        state.status = string.format(L["Macro %s: %d lines, %d characters%s."], OB.MACRO_NAME, #lines, #body, "")
        return true
    end

    function obj.Update()
        if not obj.Mine() then state.status = L["Not for this class."]; return false end
        if not OB.On() then state.status = L["Off."]; return false end
        if Lockdown() then state.pending = true; return false end
        state.pending = false
        local ctx = obj.Context()
        state.known, state.spec = ctx.known, ctx.spec
        local ok, lines, info = pcall(def.build, ctx)
        if not ok then obj.RecordError("build", lines); lines, info = nil, nil end
        if not lines or #lines == 0 then
            lines, info = Generic(ctx), { fallback = true }
        end
        if not lines then
            state.lines, state.info = nil, nil
            state.status = L["Put your damage spells on your action bars: the button casts the best one."]
            return false
        end
        return obj.Write(lines, info)
    end

    function obj.SafeUpdate()
        local ok, result = pcall(obj.Update)
        if not ok then
            state.status = L["|cffff5555Error: "] .. tostring(result) .. "|r"
            obj.RecordError("update", result)
        end
        DB().debug.status = state.status
        return ok and result
    end

    function obj.Rebuild() state.body = nil; return obj.SafeUpdate() end

    -- ---- The next press (the macro's own castsequence, as the generic button follows it) ----
    local function Facts()
        local stance = GetShapeshiftForm and Plain(GetShapeshiftForm()) or 0
        return { known = state.known or {}, stance = type(stance) == "number" and stance or 0,
            inCombat = UnitAffectingCombat and UnitAffectingCombat("player") and true or false,
            inGroup = IsInGroup and IsInGroup() and true or false }
    end
    obj.Facts = Facts

    -- The parsed macro without the lines that only run in stealth while you are not stealthed (the parser can't test it).
    function obj.Lines()
        local lines = W.ParseMacro(state.body or (state.lines and table.concat(state.lines, "\n")) or "")
        local stealthed = IsStealthed and IsStealthed() and true or false
        local out = {}
        for _, line in ipairs(lines) do
            local needs = string.find(line.args, "[stealth", 1, true) or string.find(line.args, ",stealth", 1, true)
            if stealthed or not needs then out[#out + 1] = line end
        end
        return out
    end

    function obj.Pick()
        local lines = obj.Lines()
        if #lines == 0 then return nil end
        local spell, ready, why = W.ButtonPick(lines, Facts(), OB.generic.Ready, GetTime and GetTime() or 0, {}, {})
        obj.currentPick = spell
        return spell, ready, why
    end

    function obj.buttonPicks()
        local spell, ready = obj.Pick()
        return { single = { spell, ready } }
    end

    function obj.Notes(spell, ready, why)
        local notes = {}
        if why then notes[#notes + 1] = why end
        local extra = def.notes and def.notes(obj, spell, ready)
        if extra then notes[#notes + 1] = extra end
        local pm = UnitPowerMax and Plain(UnitPowerMax("player", 0))
        local pc = UnitPower and Plain(UnitPower("player", 0))
        if def.manaClass and pm and pc and pm > 0 and pc / pm < 0.2 and state.known and state.known["Shoot"] then
            notes[#notes + 1] = L["|cff5599ffLow mana: hold Shift for the wand|r"]
        end
        return table.concat(notes, "\n")
    end

    -- A cast moves the sequence; a new target or the end of a fight starts the right ones over.
    local function Reset(which)
        for text, entry in pairs(W.sequences or {}) do
            local reset = string.match(text, "reset=(%S+)")
            if reset and string.find(reset, which, 1, true) then entry.index = 1 end
        end
    end

    function obj.Follow(event, unit, spellID)
        local now = GetTime and GetTime() or 0
        if event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" then
            local name = spellID and SpellName(spellID)
            local lines = obj.Lines()
            W.SequenceCast(lines, Facts(), name, "C", now, {})
            W.SequencePressed(lines, Facts(), now)
        elseif event == "PLAYER_REGEN_ENABLED" then Reset("combat")
        elseif event == "PLAYER_TARGET_CHANGED" then Reset("target") end
    end

    -- ---- Fight log (DufforthTweaksHelperDB[key].fights), with the spec the macro was written for ----
    local function MacroId(body)
        local macros = DB().macros
        for i, text in ipairs(macros) do if text == body then return i end end
        macros[#macros + 1] = body
        return #macros
    end

    function obj.FightStart()
        if not DB().log or not obj.Mine() then return end
        local body = state.body
        fight = {
            at = time and time() or 0, start = GetTime(),
            character = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?",
            zone = GetRealZoneText and GetRealZoneText() or "?", level = UnitLevel and UnitLevel("player") or 0,
            group = Facts().inGroup, macro = body and MacroId(body) or 0, spec = state.spec or "none",
            casts = {}, errors = {}, tries = {}, tried = {}, result = "won", manual = {},
        }
        local ok, talents = pcall(W.TalentText)
        fight.talents = ok and talents or "?"
        for _, try in ipairs(obj.preTries) do
            if fight.start - try.at <= 6 then
                fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", try.at - fight.start, try.kind, try.name)
            end
        end
        obj.preTries = {}
    end

    function obj.FightEnd()
        if not fight then return end
        local f = fight
        fight = nil
        f.seconds = math.floor((GetTime() - f.start) * 10 + 0.5) / 10
        f.start = nil
        if #f.casts == 0 and f.seconds < 3 then return end
        local fights = DB().fights
        fights[#fights + 1] = f
        while #fights > FIGHTS_KEPT do table.remove(fights, 1) end
        local read = function() pcall(W.ReadFightDamage, f) end
        if C_Timer then C_Timer.After(1.5, read) else read() end
    end

    function obj.LogTry(kind, name)
        if not name then return end
        if fight then
            if #fight.tries < MAX_TRIES then
                fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", GetTime() - fight.start, kind, name)
            end
            local tried = fight.tried[name] or {}
            tried[kind] = (tried[kind] or 0) + 1
            fight.tried[name] = tried
        elseif DB().log and obj.Mine() then
            table.insert(obj.preTries, { at = GetTime(), kind = kind, name = name })
            while #obj.preTries > 30 do table.remove(obj.preTries, 1) end
        end
    end

    -- "seconds spell p:<what the icon showed> <class extra: combo points, energy ...>"
    function obj.LogCast(spell)
        if not fight or not spell then return end
        local body = state.body
        if body and not string.find(body, spell, 1, true) then fight.manual[spell] = (fight.manual[spell] or 0) + 1 end
        local extra = def.castExtra and def.castExtra() or ""
        fight.casts[#fight.casts + 1] = string.format("%.1f %s p:%s%s", GetTime() - fight.start, spell,
            obj.currentPick or "-", extra ~= "" and (" " .. extra) or "")
    end

    function obj.LogError(message)
        if fight and message then fight.errors[message] = (fight.errors[message] or 0) + 1 end
    end

    function obj.FightCount() return #DB().fights end
    function obj.InFight() return fight ~= nil end

    -- ---- The text under the button ----
    function obj.Preview()
        if not state.lines then return "" end
        local info = state.info or {}
        local parts = {}
        if info.fallback then
            parts[#parts + 1] = L["The general macro (the best spells on your bars): nothing class-specific could be built."]
        else
            local spec = state.spec
            local GS = DufforthTweaksHelperGearSpec
            local found = spec and GS and GS.Find and GS.Find(def.class or def.token, spec)
            parts[#parts + 1] = found and string.format(L["Written for your spec: %s. The spec buttons in the Gear view change it (Auto follows your talents)."], GS.Label(found))
                or L["Written without a spec: the spec buttons in the Gear view set it (Auto follows your talents)."]
            if def.describe then parts[#parts + 1] = def.describe(info, state) end
            local own = type(def.ownKeys) == "function" and def.ownKeys() or def.ownKeys
            if own then parts[#parts + 1] = own end
            parts[#parts + 1] = L["Not tuned from fight logs yet: none were recorded for this class. Fights are logged with the spec."]
        end
        parts[#parts + 1] = L["The macro:\n"] .. table.concat(state.lines, "\n")
        return table.concat(parts, "\n")
    end

    OB.Register(def.token, {
        state = state, update = obj.SafeUpdate, rebuild = obj.Rebuild,
        pick = obj.Pick, buttonPicks = obj.buttonPicks, notes = obj.Notes,
        options = def.options, help = def.help, preview = obj.Preview,
    })
    return obj
end

-- The spec buttons changed: rewrite the macro of the class you play (out of combat only).
function CB.SpecChanged()
    local obj = CB.objects[OB.Token() or ""]
    if obj then obj.SafeUpdate(); OB.RefreshButtons() end
end

-- ---- Events (one frame for the three classes: the current class's object) ----
if CreateFrame then
    local events = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
        "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED",
        "UPDATE_BONUS_ACTIONBAR", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
        "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TARGET_CHANGED", "PLAYER_DEAD", "UI_ERROR_MESSAGE",
        "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET",
        "UNIT_SPELLCAST_INTERRUPTED" }) do
        pcall(events.RegisterEvent, events, e)
    end
    events:SetScript("OnEvent", function(_, event, a, b, c)
        local obj = CB.objects[OB.Token() or ""]
        if not obj then return end
        local ok, err = pcall(function()
            if event == "PLAYER_LOGIN" then obj.Options().debug.errors = {}; return end
            if event == "PLAYER_REGEN_DISABLED" then obj.FightStart(); return end
            if event == "PLAYER_REGEN_ENABLED" then
                obj.FightEnd(); obj.Follow(event); obj.SafeUpdate(); OB.RefreshButtons(); return
            end
            if event == "PLAYER_TARGET_CHANGED" then obj.Follow(event); return end
            if event == "PLAYER_DEAD" then return end
            if event == "UI_ERROR_MESSAGE" then
                local message = type(a) == "string" and a or b
                obj.LogError(message)
                obj.LogTry("E", message and tostring(Plain(message) or "?"))
                return
            end
            if event == "UNIT_SPELLCAST_SUCCEEDED" then
                if a ~= "player" then return end
                local name = c and SpellName(c)
                obj.LogCast(name); obj.LogTry("C", name); obj.Follow(event, a, c)
                return
            end
            if event == "UNIT_SPELLCAST_SENT" then
                if a ~= "player" then return end
                obj.LogTry("S", c and SpellName(c) or tostring(c))
                return
            end
            if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" or event == "UNIT_SPELLCAST_INTERRUPTED" then
                if a ~= "player" then return end
                local kind = event == "UNIT_SPELLCAST_FAILED" and "F" or (event == "UNIT_SPELLCAST_FAILED_QUIET" and "Q" or "I")
                obj.LogTry(kind, c and SpellName(c) or "?")
                return
            end
            if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" then
                OB.RefreshButtons(); return
            end
            if not Lockdown() then obj.SafeUpdate(); OB.RefreshButtons() end
        end)
        if not ok then obj.RecordError("events", err) end
    end)
end
