-- Warrior macro: building the macro text and writing it into the game (Warrior.lua has the shared parts).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local S = W._

-- ---- Building the macro (pure: no game calls) ----

local function ClauseText(clause, numbers)
    local conditions = {}
    if clause.when then conditions[#conditions + 1] = clause.when end
    if clause.equipped then conditions[#conditions + 1] = "equipped:" .. clause.equipped end
    if clause.stance then
        if not numbers[clause.stance] then return nil end -- a stance you don't have
        conditions[#conditions + 1] = "form:" .. numbers[clause.stance]
    elseif clause.stances then
        local forms = {}
        for _, stance in ipairs(clause.stances) do
            if numbers[stance] then forms[#forms + 1] = numbers[stance] end
        end
        if #forms == 0 then return nil end
        table.sort(forms)
        conditions[#conditions + 1] = "form:" .. table.concat(forms, "/")
    end
    if #conditions == 0 then return clause.spell end
    return "[" .. table.concat(conditions, ",") .. "] " .. clause.spell
end

-- The macro's lines for these known spells, stance numbers and options.
-- Where Charge can be cast besides Battle Stance. The Warbringer talent allows every stance and
-- combat; other talents are found by asking the game, out of combat, whether Charge is usable in the
-- stance you're in. Saved per character in warrior.charge["Name-Realm"] = { [stance] = true/false }.
function W.LearnCharge(known, numbers)
    if not known["Charge"] then return {}, false end
    if known["Warbringer"] then return { [S.DEFENSIVE] = true, [S.BERSERKER] = true }, true end
    local saved = S.DB().chargeStances or {}
    S.DB().chargeStances = saved
    local key = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?"
    saved[key] = saved[key] or {}
    local mine = saved[key]
    local stance = W.CurrentStance(numbers)
    if stance and stance ~= S.BATTLE and not S.Lockdown() then
        local usable = S.SpellUsable("Charge")
        mine[stance] = usable and true or false
    end
    local out = {}
    for s, ok in pairs(mine) do if ok then out[s] = true end end
    return out, false
end

-- Whether you hold a shield: the item in your off hand is armor (class 4) of the shield kind (6).
function W.HasShield()
    local equipped = C_Item and C_Item.IsEquippedItemType
    if equipped then
        local ok, yes = pcall(equipped, L["Shields"])
        if ok and yes == true then return true end
    end
    local id = GetInventoryItemID and GetInventoryItemID("player", 17)
    if not id then return false end
    local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not info then return false end
    local _, _, _, _, _, classID, subclassID = info(id)
    return classID == 4 and subclassID == 6
end

function W.OnlyHolds(only, shield, group)
    if only == "shield" then return shield and true or false end
    if only == "group" then return group and true or false end
    if only == "solo" then return not group end
    return true
end

-- Rend lasts longer at higher ranks; ranks come with level (9 s at first, 21 s from level 40).
function W.RendSeconds(level)
    level = level or 1
    if level >= 40 then return 21 elseif level >= 30 then return 18 elseif level >= 20 then return 15 elseif level >= 10 then return 12 end
    return 9
end

-- Charge works in Battle Stance out of combat, unless a talent widens it:
-- chargeStances = { [DEFENSIVE] = true, ... } stances where Charge is allowed too, chargeInCombat.
local function ChargeClause(clause, options)
    if clause.spell ~= "Charge" then return clause end
    local stances = { S.BATTLE }
    for _, stance in ipairs({ S.DEFENSIVE, S.BERSERKER }) do
        if options.chargeStances and options.chargeStances[stance] then stances[#stances + 1] = stance end
    end
    return { spell = "Charge", stances = stances, when = not options.chargeInCombat and "nocombat" or nil }
end
W.ChargeClause = ChargeClause

-- options: shout (Battle Shout is missing), charge (false = no Charge), shield, group, level,
-- chargeStances / chargeInCombat (where your talents allow Charge).
-- The start both buttons share: attack, Charge or Intercept, and Battle Shout once a fight.
local function Opening(known, numbers, options)
    local out = { "/startattack" }
    -- Off the global cooldown: tried on every press.
    if options.charge ~= false then
        local parts = {}
        local intercept = known["Intercept"] and numbers[S.BERSERKER]
        if known["Charge"] then
            if intercept or options.chargeInCombat then
                local text = ClauseText(ChargeClause({ spell = "Charge" }, options), numbers)
                if text then parts[#parts + 1] = text end
            else
                -- Off the global cooldown: in a stance where it can't be used the game just rejects it.
                parts[#parts + 1] = L["[nocombat] Charge"]
            end
        end
        if intercept then parts[#parts + 1] = "[nocombat,form:" .. numbers[S.BERSERKER] .. L["] Intercept"] end
        if #parts > 0 then out[#out + 1] = "/cast " .. table.concat(parts, ";") end
    end

    -- Global cooldown, once each.
    -- Victory Rush is not in the button (2026-11-11, user: "remove vr from the rotation, this will be
    -- casted on demand"); the icon still prompts it for its own key when it can be cast.
    -- Battle Shout: written while the buff is missing or has under SHOUT_KEEP_SECONDS left, once per
    -- fight. reset=combat, because reset=120 restarted its timer on every press and often never
    -- re-armed between pulls (Battle Shout was up 86% of the last 30 fights).
    if options.shout and known[S.SHOUT] then out[#out + 1] = "/castsequence reset=combat " .. S.SHOUT .. ",nil" end
    return out
end

-- "/cast [form:1/3] Spell" for the stances given (nil when none of them is known).
local function CastIn(stances, numbers, spell)
    local forms = {}
    for _, stance in ipairs(stances) do if numbers[stance] then forms[#forms + 1] = numbers[stance] end end
    if #forms == 0 then return nil end
    return "/cast [form:" .. table.concat(forms, "/") .. "] " .. spell
end

-- Bloodrage: free rage, off the global cooldown, so it never takes another spell's try; on its
-- one-minute cooldown the game just skips it. "Not enough rage" was the most common error in
-- every stance (user asked for it, 2026-11-12). In combat only, so it isn't spent before a pull.
-- Once per fight: a castsequence at "nil" is skipped silently, so after Bloodrage goes off the
-- button stops asking for it (it was refused 15-26 times a fight on its cooldown).
-- No space after "]": the game trims it, and it keeps the level 26 macro at 255 characters.
local BLOODRAGE_LINE = "/castsequence [combat]reset=combat Bloodrage,nil"

-- The AoE button: only spells that hit every enemy around you (Thunder Clap, Whirlwind, Cleave,
-- Demoralizing Shout, Sweeping Strikes). Revenge stays in Defensive Stance with a shield, because
-- it is that stance's only attack that needs no rage pool and blocks come faster with more enemies.
-- Same press rule as the single-target button: one global-cooldown line per stance.
function W.BuildAoeLines(known, numbers, options)
    options = options or {}
    local out = Opening(known, numbers, options)
    local cleave = known["Cleave"] and "Cleave" or nil
    -- Once a fight each: they hit everything, so they open the pull.
    if known["Demoralizing Shout"] then out[#out + 1] = "/castsequence reset=combat Demoralizing Shout,nil" end
    if known["Sweeping Strikes"] and numbers[S.BATTLE] then
        out[#out + 1] = string.format("/castsequence [form:%d] reset=combat Sweeping Strikes,nil", numbers[S.BATTLE])
    end
    local withCleave = {} -- stances whose sequence already queues Cleave
    local function Line(stance, spell)
        if not numbers[stance] or not spell then return end
        if cleave then
            out[#out + 1] = "/castsequence [form:" .. numbers[stance] .. "] " .. spell .. "," .. cleave
            withCleave[stance] = true
        else
            out[#out + 1] = "/cast [form:" .. numbers[stance] .. "] " .. spell
        end
    end
    Line(S.DEFENSIVE, options.shield and known["Revenge"] and "Revenge" or nil)
    Line(S.BATTLE, known["Thunder Clap"] and "Thunder Clap" or nil)
    Line(S.BERSERKER, known["Whirlwind"] and "Whirlwind" or nil)
    if options.shield and known["Shield Block"] and numbers[S.DEFENSIVE] then
        out[#out + 1] = "/cast [form:" .. numbers[S.DEFENSIVE] .. L["] Shield Block"]
    end
    -- Cleave on every press where no sequence above queues it.
    if cleave then
        local rest = {}
        for _, stance in ipairs({ S.BATTLE, S.DEFENSIVE, S.BERSERKER }) do if not withCleave[stance] then rest[#rest + 1] = stance end end
        local line = CastIn(rest, numbers, cleave)
        if line then out[#out + 1] = line end
    end
    if known["Bloodrage"] then out[#out + 1] = BLOODRAGE_LINE end
    return out
end

-- The single-target button. options: shout (Battle Shout is missing), charge (false = no Charge),
-- shield, group, level, chargeStances / chargeInCombat (where your talents allow Charge),
-- aoe (true = build the AoE button instead).
function W.BuildLines(known, numbers, options)
    options = options or {}
    if options.aoe then return W.BuildAoeLines(known, numbers, options) end
    local out = Opening(known, numbers, options)
    -- Heroic Strike only: Cleave hits a second enemy, so it belongs to the AoE button.
    local filler = known["Heroic Strike"] and "Heroic Strike" or nil
    -- Rend in Battle Stance only, once per pull (2026-11-11, user agreed): in Defensive it did 33
    -- damage a cast (3.3 per rage point, Revenge 23) and took the global-cooldown try from Revenge.
    -- reset=combat, because reset=N restarts its timer on every press and never re-armed it.
    if known["Rend"] and numbers[S.BATTLE] then
        out[#out + 1] = string.format("/castsequence [form:%d] reset=combat Rend,nil", numbers[S.BATTLE])
    end

    -- One global-cooldown line per stance.
    local function Line(stance, spells)
        if not numbers[stance] or #spells == 0 then return end
        if #spells == 1 then
            out[#out + 1] = "/cast [form:" .. numbers[stance] .. "] " .. spells[1]
        else
            out[#out + 1] = "/castsequence [form:" .. numbers[stance] .. "] " .. table.concat(spells, ",")
        end
    end
    local defensive = {}
    if options.shield and known["Shield Slam"] then defensive[#defensive + 1] = "Shield Slam" end
    if options.shield and known["Revenge"] then defensive[#defensive + 1] = "Revenge" end -- needs blocks to come up
    -- Sunder Armor only in a group (threat), or when it's the only attack Defensive Stance has (no
    -- shield). Solo it gave ~2 damage per rage point against Heroic Strike's 7.6 (user: "remove it",
    -- 2026-11-11; tools/sunder_value.py).
    local hasRevenge = defensive[#defensive] == "Revenge" or defensive[1] == "Shield Slam"
    if known["Sunder Armor"] and (options.group or not hasRevenge) then defensive[#defensive + 1] = "Sunder Armor" end
    if #defensive > 0 and filler then defensive[#defensive + 1] = filler end
    Line(S.DEFENSIVE, defensive)
    -- Mortal Strike stands alone: in a sequence "Mortal Strike,Heroic Strike" the Heroic Strike step
    -- waits for 15 rage before Mortal Strike (30 rage, 6 s) is tried again, and the sequence keeps
    -- its place between fights (38 of 83 logged Arms fights opened on Heroic Strike). Replay of
    -- 33 logged solo fights: 52 Mortal Strikes instead of 38 (tests/addon/warrior_arms_sim.py).
    local function BigSteps(big) return (filler and big ~= "Mortal Strike") and { big, filler } or { big } end
    local battleBig = S.BigAttack(known, S.BATTLE)
    -- Overpower (about 270 damage for 5 rage in the logs) only works right after a dodge, and a
    -- refused try would take the press from Mortal Strike, so it waits for Shift (the icon says when).
    if battleBig and known["Overpower"] and numbers[S.BATTLE] then
        out[#out + 1] = "/cast [mod:shift,form:" .. numbers[S.BATTLE] .. "] Overpower"
    end
    if battleBig then Line(S.BATTLE, BigSteps(battleBig))
    elseif known["Execute"] then Line(S.BATTLE, { "Execute" })
    elseif known["Overpower"] then Line(S.BATTLE, { "Overpower" }) end
    local berserkerBig = S.BigAttack(known, S.BERSERKER)
    if berserkerBig then Line(S.BERSERKER, BigSteps(berserkerBig))
    elseif known["Execute"] then Line(S.BERSERKER, { "Execute" }) end

    -- Off the global cooldown again.
    if options.shield and known["Shield Block"] and numbers[S.DEFENSIVE] then
        out[#out + 1] = "/cast [form:" .. numbers[S.DEFENSIVE] .. L["] Shield Block"]
    end
    -- Heroic Strike on every press where no sequence above already uses it (Battle Stance at low
    -- level, Berserker Stance before Bloodthirst).
    if filler then
        local rest = {}
        if not battleBig then rest[#rest + 1] = S.BATTLE end
        if not berserkerBig then rest[#rest + 1] = S.BERSERKER end
        local line = CastIn(rest, numbers, filler)
        if line then out[#out + 1] = line end
    end
    if known["Bloodrage"] then out[#out + 1] = BLOODRAGE_LINE end
    return out
end

-- The macro text, at most 255 characters: if it's longer, the least important lines go first.
local DROP_FIRST = { "Bloodrage", "Rend", "[mod:shift", "Charge", "Battle Shout" }
-- The AoE button is pressed once you're among the enemies, so Charge goes before the spells that hit them all.
local DROP_FIRST_AOE = { "Bloodrage", "Charge", "Demoralizing Shout", "Battle Shout", "Sweeping Strikes" }
W.DROP_FIRST_AOE = DROP_FIRST_AOE
-- With Victory Rush in (right after a kill), Charge goes first: you are usually close already.
local DROP_FIRST_VICTORY = { "Bloodrage", "Charge", "Battle Shout", "Rend" }
function W.Fit(lines, order)
    local kept = {}
    for i, line in ipairs(lines) do kept[i] = line end
    local function TooLong() return #table.concat(kept, "\n") > S.MACRO_LIMIT end
    local victory = false
    for _, line in ipairs(kept) do if string.find(line, "Victory Rush", 1, true) then victory = true end end
    for _, name in ipairs(order or (victory and DROP_FIRST_VICTORY) or DROP_FIRST) do
        if not TooLong() then break end
        for i = #kept, 1, -1 do
            if string.find(kept[i], name, 1, true) then table.remove(kept, i); break end
        end
    end
    while TooLong() and #kept > 1 do table.remove(kept) end
    return table.concat(kept, "\n"), #lines - #kept
end

-- ---- Writing the macro ----

W.state = { status = L["Not built yet."] }
local shoutTimer

-- Rebuilds the macro if anything changed. Returns true when it wrote the macro.
function W.Update()
    local state = W.state
    if not W.IsWarrior() then state.status = L["Only for warriors."]; return false end -- tests check this text
    local options = S.DB()
    if not DufforthTweaksHelperOneButton.On() then state.status = L["Off."]; return false end
    if S.Lockdown() then state.pending = true; return false end -- try again when the fight ends
    state.pending = false

    local known = W.KnownSpells()
    local numbers = W.StanceNumbers(known)
    local left = W.BuffLeft(S.SHOUT)
    local shout = not left or left < S.SHOUT_KEEP_SECONDS
    local chargeStances, chargeInCombat = W.LearnCharge(known, numbers)
    -- Victory Rush is cast on demand (its own key), never written into the button.
    local victoryLeft = W.BuffLeft(S.VICTORIOUS)
    state.victoryLeft = victoryLeft
    local victorious = false
    local shield = W.HasShield()
    local group = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0) or false
    local build = { shout = shout, charge = options.charge, shield = shield, group = group,
        chargeStances = chargeStances, chargeInCombat = chargeInCombat, victorious = victorious,
        level = UnitLevel and UnitLevel("player") }
    local lines = W.BuildLines(known, numbers, build)
    local body, dropped = W.Fit(lines)
    build.aoe = true
    local aoeLines = W.BuildAoeLines(known, numbers, build)
    local aoeBody, aoeDropped = W.Fit(aoeLines, DROP_FIRST_AOE)
    state.aoeLines, state.aoeDropped = aoeLines, aoeDropped
    state.known, state.numbers, state.lines, state.dropped = known, numbers, lines, dropped
    state.shout, state.shield, state.group = shout, shield, group
    state.victoryInMacro = string.find(body, "Victory Rush", 1, true) ~= nil
    state.chargeStances, state.chargeInCombat = chargeStances, chargeInCombat

    -- Come back when Battle Shout is about to run out, so the macro adds it again in time.
    if left and left ~= math.huge and left >= S.SHOUT_KEEP_SECONDS and C_Timer and not shoutTimer then
        shoutTimer = true
        C_Timer.After(left - S.SHOUT_KEEP_SECONDS + 1, function() shoutTimer = nil; W.Update() end)
    end

    -- Each macro is saved only when its text changed: a rewrite resets its castsequences.
    local wrote = false
    for _, job in ipairs({ { name = S.MACRO_NAME, body = body, key = "body" }, { name = S.MACRO_AOE, body = aoeBody, key = "aoeBody" } }) do
        if job.body ~= state[job.key] then
            local ok, err = W.SaveMacro(job.name, job.body)
            if not ok then
                state.status = L["|cffff5555Couldn't save the macro: "] .. tostring(err) .. "|r"
                return wrote
            end
            state[job.key] = job.body
            wrote = true
        end
    end
    if not wrote then return false end
    state.status = string.format(L["Macro %s: %d lines, %d characters%s."], S.MACRO_NAME, #lines - dropped, #body,
        dropped > 0 and (", " .. dropped .. L[" left out to fit"]) or "") .. " "
        .. string.format(L["Macro %s: %d lines, %d characters%s."], S.MACRO_AOE, #aoeLines - aoeDropped, #aoeBody,
        aoeDropped > 0 and (", " .. aoeDropped .. L[" left out to fit"]) or "")
    return true
end

-- Creates or rewrites one character macro. Returns ok, error.
function W.SaveMacro(name, body) return DufforthTweaksHelperOneButton.SaveMacro(name, body) end

-- W.Update, with any error shown on the Warrior tab.
function W.SafeUpdate()
    local ok, result = pcall(W.Update)
    if not ok then
        W.state.status = L["|cffff5555Error: "] .. tostring(result) .. "|r"
        W.RecordError("update", result)
    end
    local debug = S.DB().debug
    debug.status = W.state.status
    debug.build = GetBuildInfo and table.concat({ tostring((GetBuildInfo())), tostring(select(2, GetBuildInfo())), tostring(select(4, GetBuildInfo())) }, " ") or "?"
    debug.updatedAt = time and time() or 0
    debug.missingEvents = table.concat(W.missingEvents, "; ")
    if W.state.known then
        local names = {}
        for name in pairs(W.state.known) do
            for _, line in ipairs(S.LINES) do
                for _, clause in ipairs(line) do if clause.spell == name then names[#names + 1] = name end end
            end
        end
        table.sort(names)
        debug.rotationSpells = table.concat(names, ", ")
    end
    return ok and result
end

-- kind: "aoe" picks up the AoE button, anything else the single-target one.
function W.PickUp(kind) DufforthTweaksHelperOneButton.PickUp(kind) end

function W.Print()
    local say = DufforthTweaksHelper.Print
    if not W.state.lines then say(W.state.status); return end
    say(W.state.status)
    for _, line in ipairs(W.state.lines) do DEFAULT_CHAT_FRAME:AddMessage("  " .. line) end
    DEFAULT_CHAT_FRAME:AddMessage(S.MACRO_AOE .. ":")
    for _, line in ipairs(W.state.aoeLines or {}) do DEFAULT_CHAT_FRAME:AddMessage("  " .. line) end
end
