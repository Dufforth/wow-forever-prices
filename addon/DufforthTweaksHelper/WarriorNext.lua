-- Warrior: what the button will do next, following the macro's castsequence.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local S = W._

-- ---- What the button will do next (for the icon) ----

-- Seconds until a spell's cooldown ends (0 = ready). The game hides cooldowns in combat, so the
-- addon learns each spell's cooldown when it can read it (out of combat) and, in combat, counts
-- from its last cast. Learned lengths are kept in DufforthTweaksHelperDB.warrior.cooldowns.
W.lastCastAt = {}
function W.CooldownLeft(name, now)
    now = now or GetTime()
    local start, duration = S.SpellCooldown(name)
    start, duration = S.Plain(start), S.Plain(duration)
    if start and duration then
        if start > 0 and duration > 1.5 then -- 1.5 s is the global cooldown
            local learned = S.DB().cooldowns
            if not learned[name] or duration > learned[name] then learned[name] = duration end
            return math.max(0, start + duration - now)
        end
        return 0
    end
    local at, length = W.lastCastAt[name], S.DB().cooldowns[name]
    if at and length then return math.max(0, at + length - now) end
    return 0
end

function S.SpellReady(name)
    local usable, noMana = S.SpellUsable(name)
    usable, noMana = S.Plain(usable), S.Plain(noMana)
    if usable == false or noMana then return false end
    if W.CooldownLeft(name) > 0 then return false end
    if UnitExists("target") and not S.SpellInRange(name) then return false end
    return true
end

-- What the button will cast on the next press (the icon). The castsequence position is inside the
-- game, so for Defensive Stance it shows the best spell that's ready right now.
-- facts = { known, stance, inCombat, inGroup, shield, rendOnTarget, shoutLeft, shoutInMacro, charge };
-- ready(name) -> bool.
function W.NextSpell(facts, ready)
    local known = facts.known
    local function ok(name) return known[name] and ready(name) end
    if facts.victoryInMacro and ok("Victory Rush") then return "Victory Rush" end -- once, after a kill
    if not facts.inCombat and facts.charge ~= false and ok("Charge") then return "Charge" end
    if facts.shoutInMacro and known[S.SHOUT] and not facts.shoutLeft and ok(S.SHOUT) then return S.SHOUT end
    if facts.stance == S.BATTLE and not facts.rendOnTarget and ok("Rend") then return "Rend" end
    if facts.stance == S.DEFENSIVE then
        if facts.shield and ok("Shield Block") then return "Shield Block" end
        for _, name in ipairs({ "Shield Slam", "Revenge", "Sunder Armor" }) do
            local sunderFits = name == "Sunder Armor" and (facts.inGroup or not facts.shield) -- same rule as the macro
            if ((facts.shield and name ~= "Sunder Armor") or sunderFits) and ok(name) then return name end
        end
    elseif facts.stance == S.BATTLE then
        local big = S.BigAttack(known, S.BATTLE)
        if big and ok(big) then return big end
        if not big and known["Execute"] then
            if ok("Execute") then return "Execute" end
        elseif ok("Overpower") then return "Overpower" end
    elseif facts.stance == S.BERSERKER then
        local big = S.BigAttack(known, S.BERSERKER)
        if big and ok(big) then return big end
        if not big and known["Execute"] and ok("Execute") then return "Execute" end
    end
    if ok("Heroic Strike") then return "Heroic Strike" end
end

-- The AoE button's best ready spell when its macro text can't be read (same order as BuildAoeLines).
function W.NextAoeSpell(facts, ready)
    local known = facts.known
    local function ok(name) return known[name] and ready(name) end
    if not facts.inCombat and facts.charge ~= false and ok("Charge") then return "Charge" end
    if facts.shoutInMacro and known[S.SHOUT] and not facts.shoutLeft and ok(S.SHOUT) then return S.SHOUT end
    if facts.stance == S.DEFENSIVE then
        if facts.shield and ok("Shield Block") then return "Shield Block" end
        if facts.shield and ok("Revenge") then return "Revenge" end
    elseif facts.stance == S.BATTLE then
        if ok("Thunder Clap") then return "Thunder Clap" end
    elseif facts.stance == S.BERSERKER then
        if ok("Whirlwind") then return "Whirlwind" end
    end
    if ok("Cleave") then return "Cleave" end
end

-- While the button holds the after-kill Victory Rush, pressing Victory Rush on its own key would
-- break the rotation for the rest of that fight, so the icon says not to.
local VICTORY_WARNING = L["|cffffd100Victory Rush is on the button: don't use its key|r"]
function W.VictoryWarning(facts)
    if facts.victoryInMacro and facts.known["Victory Rush"] then return VICTORY_WARNING end
end

-- Spells for their own key, shown on the icon when they can be cast: they can't share the button,
-- because the game would try them first on every press and skip the rest while they can't be cast.
function W.OwnKeyPrompt(facts, ready)
    -- When the macro already has it (a kill before this pull), the button casts it: no prompt.
    if facts.known["Victory Rush"] and not facts.victoryInMacro and ready("Victory Rush") then return "Victory Rush" end
    -- Execute: only when the button doesn't have it (with Mortal Strike, Bloodthirst or Whirlwind).
    local big = facts.stance == S.BATTLE and S.BigAttack(facts.known, S.BATTLE) or facts.stance == S.BERSERKER and S.BigAttack(facts.known, S.BERSERKER)
    if facts.known["Execute"] and big and ready("Execute") then return "Execute" end
    -- Overpower: Shift on the button (Battle Stance only), ready right after a dodge.
    if facts.stance == S.BATTLE and big and facts.known["Overpower"] and ready("Overpower") then return "Overpower" end
end

-- ---- Following the button's castsequence (what the next press really does) ----
-- The proven rule: per press the game tries only the first global-cooldown spell the macro's lines
-- give (cast or rejected), while off-global-cooldown spells are tried on every press. A
-- /castsequence line gives the spell at its current step, which lives inside the game, so this
-- keeps its own copy of each step: a cast of the step's spell moves it on (Heroic Strike and Cleave
-- when queued), "nil" stays until a reset, the end wraps to the start. reset=N starts over after N
-- seconds without a press (every press counts, so pressing through a fight never resets it),
-- reset=combat when a fight ends. A /reload starts every sequence over, in the game and here.
S.OFF_GCD = { ["Shield Block"] = true, ["Heroic Strike"] = true, ["Cleave"] = true, ["Charge"] = true,
    ["Intercept"] = true, ["Bloodrage"] = true, ["Berserker Rage"] = true, ["Pummel"] = true,
    ["Shield Bash"] = true, ["Recklessness"] = true, ["Shield Wall"] = true, ["Retaliation"] = true }
W.OFF_GCD = S.OFF_GCD
local ON_SWING = { ["Heroic Strike"] = true, ["Cleave"] = true } -- the step moves when they're queued
W.sequences = {} -- sequence text -> { index = n, used = GetTime() of the last press }

local function Trim(text) return (string.gsub(text or "", "^%s*(.-)%s*$", "%1")) end

-- One condition list ("nocombat,form:1/2") against the facts; unknown conditions count as met.
local function ConditionsMet(list, facts)
    for word in string.gmatch(list, "[^,]+") do
        word = Trim(word)
        local no, name, value = string.match(word, "^(n?o?)(%a+):?(.*)$")
        local met = true
        if name == "combat" then
            met = facts.inCombat and true or false
        elseif name == "group" then
            met = facts.inGroup and true or false
        elseif name == "mod" or name == "modifier" then
            local down = { shift = IsShiftKeyDown, ctrl = IsControlKeyDown, alt = IsAltKeyDown }
            local test = down[value] or IsModifierKeyDown
            met = test and test() and true or false
        elseif name == "form" or name == "stance" then
            met = false
            if value == "" then met = (facts.stance or 0) > 0 end
            for number in string.gmatch(value, "%d+") do
                if tonumber(number) == facts.stance then met = true end
            end
        end
        local tested = name == "combat" or name == "group" or name == "mod" or name == "modifier" or name == "form" or name == "stance"
        if no == "no" and tested then met = not met end -- unknown ones ("nodead", "harm") count as met either way
        if not met then return false end
    end
    return true
end

-- The text a /cast or /castsequence line acts on right now, or nil. Uses the game's own parser
-- when there is one.
function W.LineAction(args, facts)
    if SecureCmdOptionParse then
        local ok, action = pcall(SecureCmdOptionParse, args)
        if ok then return action ~= nil and action ~= "" and action or nil end
    end
    for clause in string.gmatch(args .. ";", "([^;]*);") do
        clause = Trim(clause)
        local any, open = false, false
        local rest = string.gsub(clause, "%[([^%]]*)%]", function(list)
            open = true
            if ConditionsMet(list, facts) then any = true end
            return ""
        end)
        if not open or any then
            rest = Trim(rest)
            return rest ~= "" and rest or nil
        end
    end
end

local function SplitSequence(text)
    local reset, list = string.match(text, "^reset=(%S+)%s+(.*)$")
    if not reset then list = text end
    local spells = {}
    for name in string.gmatch(list, "[^,]+") do spells[#spells + 1] = Trim(name) end
    return reset, spells
end

local function SequenceEntry(text, now)
    local entry = W.sequences[text]
    if not entry then entry = { index = 1 }; W.sequences[text] = entry end
    local reset = SplitSequence(text)
    local seconds = reset and tonumber(string.match(reset, "%d+"))
    if seconds and entry.used and now - entry.used > seconds then entry.index = 1 end
    return entry
end

-- The spell a sequence gives on the next press ("nil" gives nothing).
function W.SequenceNext(text, now)
    if QueryCastSequence then
        local ok, name = pcall(QueryCastSequence, text)
        if ok and type(name) == "string" and name ~= "" then W.queryWorks = true; return name ~= "nil" and name or nil end
    end
    local _, spells = SplitSequence(text)
    local name = spells[SequenceEntry(text, now).index]
    if name == "nil" then return nil end
    return name
end

-- The macro's /cast and /castsequence lines: { kind = "cast"|"castsequence", args = "..." }.
-- The same text gives the same list (kept for the last few texts; callers only read it): the icon and the fight log
-- ask 10 times a second and parsing it again each time was most of their garbage.
local parsedOf, parsedCount = {}, 0
function W.ParseMacro(body)
    body = body or ""
    local hit = parsedOf[body]
    if hit then return hit end
    local lines = {}
    for line in string.gmatch(body .. "\n", "([^\n]*)\n") do
        local command, args = string.match(Trim(line), "^/(%a+)%s+(.+)$")
        if command == "cast" or command == "castsequence" then lines[#lines + 1] = { kind = command, args = args } end
    end
    if parsedCount >= 16 then parsedOf, parsedCount = {}, 0 end
    parsedOf[body], parsedCount = lines, parsedCount + 1
    return lines
end

-- What the next press does. Returns the global-cooldown spell it tries (gcd) and the first ready
-- off-global-cooldown spell it casts (off).
function W.MacroNext(lines, facts, ready, now, offGcd)
    offGcd = offGcd or S.OFF_GCD
    local gcd, off
    for _, line in ipairs(lines) do
        local action = W.LineAction(line.args, facts)
        local spell = action
        if action and line.kind == "castsequence" then spell = W.SequenceNext(action, now) end
        if spell then spell = string.gsub(spell, "^!", "") end -- "/cast !Auto Shot" casts Auto Shot
        if spell then
            if offGcd[spell] then
                -- Bloodrage is background rage: the icon shows what you're fighting with instead.
                if not off and spell ~= "Bloodrage" and spell ~= "Enrage" and ready(spell) then off = spell end
            elseif not gcd then
                gcd = spell
            end
        end
    end
    return gcd, off
end

-- A press happened (any try): every sequence the macro reached is used now.
function W.SequencePressed(lines, facts, now)
    for _, line in ipairs(lines) do
        if line.kind == "castsequence" then
            local action = W.LineAction(line.args, facts)
            if action then SequenceEntry(action, now).used = now end
        end
    end
end

-- A spell went off (kind "C") or was queued (kind "S", for Heroic Strike and Cleave): sequences
-- waiting on it move to their next step.
function W.SequenceCast(lines, facts, name, kind, now, onSwing)
    if not name then return end
    if ((onSwing or ON_SWING)[name] or false) ~= (kind == "S") then return end
    for _, line in ipairs(lines) do
        if line.kind == "castsequence" then
            local action = W.LineAction(line.args, facts)
            if action then
                local entry = SequenceEntry(action, now)
                local _, spells = SplitSequence(action)
                if spells[entry.index] == name then
                    entry.index = entry.index + 1
                    if entry.index > #spells then entry.index = 1 end
                end
                entry.used = now
            end
        end
    end
end

-- A fight ended: sequences with reset=combat start over.
function W.SequenceCombatEnded()
    for text, entry in pairs(W.sequences) do
        local reset = SplitSequence(text)
        if reset and string.find(reset, "combat", 1, true) then entry.index = 1 end
    end
end

-- The icon's pick, and a note when the button's next spell can't be cast yet.
-- Returns spell, ready (bool), note.
local WHY_NOT_READY = {
    ["Revenge"] = L["needs a block, dodge or parry first"],
    ["Overpower"] = L["needs the enemy to dodge first"],
    ["Victory Rush"] = L["needs a kill first"],
    ["Execute"] = L["needs the enemy under 20% health"],
}
function W.ButtonPick(lines, facts, ready, now, offGcd, whyNotReady)
    local gcd, off = W.MacroNext(lines, facts, ready, now, offGcd)
    if gcd and ready(gcd) then return gcd, true end
    local why = gcd and ((whyNotReady or WHY_NOT_READY)[gcd] or L["not ready yet"])
    if off then
        return off, true, gcd and string.format(L["|cffc0c0c0Then %s (%s)|r"], gcd, why) or nil
    end
    if gcd then
        return gcd, false, string.format(L["|cffc0c0c0%s %s: this press only auto-attacks|r"], gcd, why)
    end
end

-- kind: "aoe" reads the AoE button, anything else the single-target one.
function W.MacroLines(kind)
    local name, saved = W.MacroNameFor(kind), kind == "aoe" and W.state.aoeLines or W.state.lines
    local body
    if GetMacroInfo and GetMacroIndexByName and (GetMacroIndexByName(name) or 0) > 0 then
        local ok, _, _, text = pcall(GetMacroInfo, name)
        if ok and type(text) == "string" then body = text end
    end
    if not body and saved then body = table.concat(saved, "\n") end
    return W.ParseMacro(body)
end
