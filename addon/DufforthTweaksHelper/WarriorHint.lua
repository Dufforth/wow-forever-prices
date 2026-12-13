-- Warrior: enemy count, interrupts, curses and the rules for the one next-spell icon (OneButton.lua).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = DufforthTweaksHelperWarrior
local S = W._

-- Enemies that hit you or that you hit in the last few seconds, read from the game's combat log
-- (the same data as the damage details). guid -> { at = GetTime(), name = name }.
local RECENT_SECONDS = 5
local HOSTILE = 0x00000040 -- COMBATLOG_OBJECT_REACTION_HOSTILE
W.recent = {}

-- One combat log line. Returns true when it counted an enemy.
function W.CombatLog(subevent, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, amount)
    local me = UnitGUID and UnitGUID("player")
    if not me or not subevent then return false end
    local hit = string.find(subevent, "_DAMAGE$") or string.find(subevent, "_MISSED$") or subevent == "SWING_DAMAGE"
    if not hit then return false end
    local now = GetTime()
    if destGUID == me and sourceGUID and bit.band(sourceFlags or 0, HOSTILE) ~= 0 then
        W.recent[sourceGUID] = { at = now, name = sourceName }
        W.LogHit(sourceName, amount)
        return true
    elseif sourceGUID == me and destGUID and bit.band(destFlags or 0, HOSTILE) ~= 0 then
        W.recent[destGUID] = { at = now, name = destName }
        return true
    end
    return false
end

function W.ForgetDead(guid) W.recent[guid] = nil end

local function RecentCount()
    local now, count = GetTime(), 0
    for guid, seen in pairs(W.recent) do
        if now - seen.at <= RECENT_SECONDS then count = count + 1 else W.recent[guid] = nil end
    end
    return count
end

-- Enemies fighting you: the higher of the combat log count and the enemy nameplates
-- (nameplates catch enemies that haven't swung yet; the combat log works with nameplates off).
function W.EnemyCount()
    local count = RecentCount()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return count end
    local plates = 0
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if unit and UnitCanAttack("player", unit) and not UnitIsDead(unit) and UnitAffectingCombat(unit) then
            local threat = UnitThreatSituation and S.Plain(UnitThreatSituation("player", unit))
            if threat or UnitIsUnit(unit .. "target", "player") then plates = plates + 1 end
        end
    end
    return math.max(count, plates)
end

-- Whether your target has your Rend (or another debuff of yours by that name).
W.rendAt = {}
function W.TargetHasMyDebuff(name)
    if not UnitExists("target") then return false end
    if name == "Rend" then
        local guid = UnitGUID and S.Plain(UnitGUID("target"))
        local at = guid and W.rendAt[guid]
        return at and GetTime() - at < W.RendSeconds(UnitLevel and UnitLevel("player")) or false
    end
    if UnitAffectingCombat and UnitAffectingCombat("player") then return false end
    for i = 1, 40 do
        local auraName
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL|PLAYER")
            if not ok or not aura then return false end
            auraName = S.Plain(aura.name)
        elseif UnitDebuff then
            local ok, debuffName = pcall(UnitDebuff, "target", i, "PLAYER")
            if not ok or not debuffName then return false end
            auraName = S.Plain(debuffName)
        else
            return false
        end
        if auraName == name then return true end
    end
    return false
end

-- `into`: a table to refill instead of a new one (the 10-a-second fight tick passes its own: no garbage).
function S.HintFacts(into)
    local state = W.state
    local known = state.known or W.KnownSpells()
    local numbers = state.numbers or W.StanceNumbers(known)
    local facts = into or {}
    facts.known = known
    facts.stance = W.CurrentStance(numbers)
    facts.inCombat = UnitAffectingCombat("player") and true or false
    facts.inGroup = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0) or false
    facts.shield = W.HasShield()
    facts.rendOnTarget = W.TargetHasMyDebuff("Rend")
    facts.shoutLeft = W.BuffLeft(S.SHOUT)
    facts.shoutInMacro = state.shout
    facts.chargeStances, facts.chargeInCombat = state.chargeStances, state.chargeInCombat
    facts.charge = S.DB().charge
    facts.victoryInMacro = state.victoryInMacro
    return facts
end

-- The bar buttons and the picture of the next press on the DTH Button macros live in OneButton.lua.
local OB = DufforthTweaksHelperOneButton
W.AllBarButtons, W.ButtonSlot = OB.AllBarButtons, OB.ButtonSlot
W.RefreshButtons = function() OB.RefreshButtons() end

-- The icon's pick: the button's real next step when the macro is known, else the best ready spell.
-- Returns spell, ready, note.
-- kind: "aoe" for the AoE button, anything else the single-target one.
function W.Pick(facts, kind)
    local lines = W.MacroLines(kind)
    if #lines > 0 then return W.ButtonPick(lines, facts, S.SpellReady, GetTime()) end
    local spell = (kind == "aoe" and W.NextAoeSpell or W.NextSpell)(facts, S.SpellReady)
    return spell, spell ~= nil
end

-- Which button the icon follows: the AoE one once two or more enemies are on you.
W.AOE_ENEMIES = 2
function W.HintKind(enemies) return (enemies or 0) >= W.AOE_ENEMIES and "aoe" or "single" end

-- Whether your target is casting or channeling. Values may be hidden in combat; a hidden value
-- still means a cast is there.
function W.TargetCasting()
    if not UnitExists("target") or not UnitCanAttack("player", "target") then return false end
    for _, fn in ipairs({ UnitCastingInfo, UnitChannelInfo }) do
        if fn then
            local ok, name = pcall(fn, "target")
            if ok and name ~= nil then return true end
        end
    end
    return false
end

-- The interrupt to press on its own key when the target casts: Shield Bash with a shield in
-- Battle or Defensive Stance, Pummel in Berserker Stance. A macro can't see enemy casts, and with
-- a cooldown in the macro every press would stop on it, so this is only a prompt on the icon.
function W.Interrupt(facts, ready)
    if not facts.casting then return nil end
    if facts.stance == S.BERSERKER then
        if facts.known["Pummel"] and ready("Pummel") then return "Pummel" end
    elseif facts.shield and facts.known["Shield Bash"] and ready("Shield Bash") then
        return "Shield Bash"
    end
end

-- A curse on you (or a "Bane"): its name, else nil. Shatter Curse is only suggested, never in the button.
-- Forever blocks reading auras in combat ("Auras cannot be accessed when secret while tainted"), and
-- an error here once froze the icon on Charge (2026-11-12). So the read is protected, hidden values
-- are dropped, and once the game blocks it the check rests until the fight ends.
local CLEANSE = L["Shatter Curse"]
local curseBlocked = false

local function ReadCurse()
    for i = 1, 40 do
        local name, kind
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HARMFUL")
            if not aura then return nil end
            name, kind = S.Plain(aura.name), S.Plain(aura.dispelName)
        elseif UnitDebuff then
            local n, _, _, k = UnitDebuff("player", i)
            if not n then return nil end
            name, kind = S.Plain(n), S.Plain(k)
        else
            return nil
        end
        if kind == "Curse" or (type(name) == "string" and string.find(name, "Bane", 1, true)) then return name end
    end
    return nil
end

-- In combat the aura list can't be read, so curses are also tracked from UNIT_AURA's own report of
-- what was added and removed (updateInfo). Whether Forever lets an addon read that report in combat
-- is unknown: DB().debug.auraSignal counts readable and hidden reports to find out.
W.curses = {}
function W.TrackCurse(updateInfo)
    if type(updateInfo) ~= "table" then return end
    local signal = S.DB().debug.auraSignal or { reports = 0, readable = 0, hidden = 0, curses = 0 }
    S.DB().debug.auraSignal = signal
    signal.reports = signal.reports + 1
    if updateInfo.isFullUpdate then W.curses = {} end
    for _, aura in ipairs(updateInfo.addedAuras or {}) do
        local id, name, kind = S.Plain(aura.auraInstanceID), S.Plain(aura.name), S.Plain(aura.dispelName)
        if id == nil or (name == nil and kind == nil) then
            signal.hidden = signal.hidden + 1
        else
            signal.readable = signal.readable + 1
            if kind == "Curse" or (type(name) == "string" and string.find(name, "Bane", 1, true)) then
                W.curses[id] = name or "Curse"
                signal.curses = signal.curses + 1
            end
        end
    end
    for _, id in ipairs(updateInfo.removedAuraInstanceIDs or {}) do
        local plain = S.Plain(id)
        if plain ~= nil then W.curses[plain] = nil end
    end
end

function W.CurseOnYou()
    local fighting = UnitAffectingCombat and UnitAffectingCombat("player")
    if not fighting then curseBlocked = false end
    for _, name in pairs(W.curses) do return name end -- seen through aura events (works in combat if allowed)
    if curseBlocked then return nil end
    local ok, name = pcall(ReadCurse)
    if not ok then
        curseBlocked = true -- blocked in this fight: don't keep asking
        return nil
    end
    return name
end

function W.CursePrompt(facts, ready, curse)
    if curse and facts.known[CLEANSE] and ready(CLEANSE) then return CLEANSE end
    return nil
end

-- Before a pull: whether Charge would land now (user: Charge failed with "Out of range" or "Target too
-- close" when pressed at the wrong distance, 2026-11-13). inRange: the game's range check; close:
-- within about 10 yards (Charge needs 8 to 25).
function W.ChargeNote(inRange, close)
    if inRange then return L["|cff40ff40In Charge range|r"] end
    if close then return L["|cffff8040Too close to Charge|r"] end
    return L["|cffaaaaaaGet closer to Charge|r"]
end

-- ---- The warrior's rules for the one icon (SpellAdvisorUI.lua shows it) ----

-- Both buttons' next press: { single = { spell, ready, note }, aoe = {...} }.
function W.ButtonPicks()
    local facts = S.HintFacts()
    local picks = {}
    for _, entry in ipairs(W.KINDS) do picks[entry.kind] = { W.Pick(facts, entry.kind) } end
    return picks
end

-- The icon follows the AoE button once two or more enemies are on you.
function W.IconPick()
    local pick = W.ButtonPicks()[W.HintKind(W.EnemyCount())] or {}
    W.currentPick = pick[1]
    return pick[1], pick[2], pick[3]
end

-- Whether the single-target macro text has this piece (plain find).
function S.ButtonHas(piece)
    for _, line in ipairs(W.state.lines or {}) do
        if string.find(line, piece, 1, true) then return true end
    end
    return false
end

-- An interrupt, a curse to cleanse or another spell for its own key.
function W.IconPrompt()
    local facts = S.HintFacts()
    facts.casting = W.TargetCasting()
    local curse = W.CurseOnYou()
    local cleanse = W.CursePrompt(facts, S.SpellReady, curse)
    local interrupt = W.Interrupt(facts, S.SpellReady) or cleanse or W.OwnKeyPrompt(facts, S.SpellReady)
    W.currentInterrupt = interrupt
    if not interrupt then return nil end
    return interrupt, facts.casting and W.Interrupt(facts, S.SpellReady) and L["|cffff3030Enemy casting|r"]
        or interrupt == cleanse and ("|cffc080ff" .. curse .. "|r")
        or interrupt == "Overpower" and S.ButtonHas("[mod:shift") and L["|cffff3030Hold Shift and press|r"]
        or L["|cffff3030Own key|r"]
end

-- After a kill the icon also shows without a target, counting down Victory Rush.
function W.IconIdle()
    local facts = S.HintFacts()
    return facts.victoryInMacro and W.BuffLeft(S.VICTORIOUS) and true or false
end

function W.IconNotes(spell, _, pickNote)
    local facts = S.HintFacts()
    local enemies = W.EnemyCount()
    local hostile = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
    local victoryLeft = facts.victoryInMacro and W.BuffLeft(S.VICTORIOUS)
    local notes = {}
    if pickNote then notes[#notes + 1] = pickNote end
    if victoryLeft and victoryLeft ~= math.huge then
        notes[#notes + 1] = string.format(L["|cff40ff40Victory Rush %ds|r"], math.floor(victoryLeft))
    end
    -- Guard: a Victory Rush pressed on its own key now would leave the button's Victory Rush line
    -- waiting all fight (the macro can't change in combat), and the rotation would stop.
    local warning = W.VictoryWarning(facts)
    if warning then notes[#notes + 1] = warning end
    if enemies >= 2 then notes[#notes + 1] = string.format(L["|cffffd100%d enemies: press %s|r"], enemies, S.MACRO_AOE) end
    if spell == "Charge" and not facts.inCombat and hostile then
        local close = CheckInteractDistance and CheckInteractDistance("target", 3) and true or false
        notes[#notes + 1] = W.ChargeNote(S.SpellInRange("Charge"), close)
    end
    if facts.known[S.SHOUT] and not facts.shoutLeft and facts.inCombat then notes[#notes + 1] = L["|cffff8040No Battle Shout|r"] end
    return table.concat(notes, "\n")
end

-- The fight log's clock (enemies seen, the icon's prediction), started at login for warriors.
function S.StartClock()
    local elapsed = 0
    local ticker = CreateFrame("Frame")
    local guardedTick = W.Guard(L["log tick"], function(step) W.LogTick(step) end)
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        local step = elapsed
        elapsed = 0
        guardedTick(step)
    end)
end

OB.Register("WARRIOR", {
    state = W.state, update = W.SafeUpdate, aoe = true,
    rebuild = function() W.state.body, W.state.aoeBody = nil, nil; return W.SafeUpdate() end,
    pick = W.IconPick, buttonPicks = W.ButtonPicks, prompt = W.IconPrompt, notes = W.IconNotes, idle = W.IconIdle,
    options = { { label = L["Charge into fights"],
        tip = L["Starts with Charge in Battle Stance (out of combat) or Intercept in Berserker Stance when the target is far enough away. Up close the button goes straight to the next ability."],
        get = function() return S.DB().charge end,
        set = function(on) S.DB().charge = on; W.state.body, W.state.aoeBody = nil, nil; W.SafeUpdate() end } },
    help = L["|cffffd100How to use it:|r two buttons that never mix. |cffffd100DTH Button|r hits one enemy; |cffffd100DTH Button AoE|r hits every enemy around you (Thunder Clap, Whirlwind, Cleave, Demoralizing Shout, Sweeping Strikes). Put each on your action bar and press the AoE one when 2 or more enemies are on you; the icon tells you. After every fight the addon rewrites both for the spells you know, your stances and your Battle Shout."],
    preview = function()
        local lines = W.state.lines
        return lines and (L["The macro. The game tries one global-cooldown spell per press, so each stance has one line that steps through its spells. Mortal Strike stands alone, because a second step in its sequence holds it back. Overpower waits on Shift; Victory Rush, Execute and Shield Bash go on their own keys; the icon flashes red when to press them:\n"] .. table.concat(lines, "\n")
            .. "\n|cffffd100" .. S.MACRO_AOE .. ":|r\n" .. table.concat(W.state.aoeLines or {}, "\n")) or ""
    end,
})
