-- Warrior: enemy count, action-bar button icons, interrupts, curses and the next-ability icon.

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
            local aura = C_UnitAuras.GetAuraDataByIndex("target", i, "HARMFUL|PLAYER")
            if not aura then return false end
            auraName = S.Plain(aura.name)
        elseif UnitDebuff then
            local debuffName = UnitDebuff("target", i, "PLAYER")
            if not debuffName then return false end
            auraName = S.Plain(debuffName)
        else
            return false
        end
        if auraName == name then return true end
    end
    return false
end

local hint
function S.HintFacts()
    local state = W.state
    local known = state.known or W.KnownSpells()
    local numbers = state.numbers or W.StanceNumbers(known)
    return {
        known = known,
        stance = W.CurrentStance(numbers),
        inCombat = UnitAffectingCombat("player") and true or false,
        inGroup = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0) or false,
        shield = W.HasShield(),
        rendOnTarget = W.TargetHasMyDebuff("Rend"),
        shoutLeft = W.BuffLeft(S.SHOUT),
        shoutInMacro = state.shout,
        chargeStances = state.chargeStances, chargeInCombat = state.chargeInCombat,
        charge = S.DB().charge,
        victoryInMacro = state.victoryInMacro,
    }
end

-- Action buttons that hold the DTH Warrior macro get a picture of the next spell on top, because
-- the game's own macro icon shows the first spell whose conditions match, not the one it will cast.
local BAR_BUTTONS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
    "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
local overlays = {}
W.overlays = overlays

local function ButtonSlot(button)
    local slot = button.action
    if type(slot) ~= "number" and button.GetAttribute then slot = button:GetAttribute("action") end
    if type(slot) ~= "number" and button.GetPagedID then slot = button:GetPagedID() end
    return type(slot) == "number" and slot or nil
end

-- Finds the buttons with the macro and puts an overlay on each. New overlays are made only out of
-- combat; in combat (a stance change flips the bar) existing ones are just shown or hidden.
local function AllBarButtons()
    local list, seen = {}, {}
    local function add(button) if button and not seen[button] then seen[button] = true; list[#list + 1] = button end end
    for _, prefix in ipairs(BAR_BUTTONS) do
        for i = 1, 12 do add(_G[prefix .. i]) end
    end
    -- Newer clients keep every action button in this list.
    if ActionBarButtonEventsFrame and type(ActionBarButtonEventsFrame.frames) == "table" then
        for _, button in pairs(ActionBarButtonEventsFrame.frames) do add(button) end
    end
    return list
end
W.AllBarButtons, W.ButtonSlot = AllBarButtons, ButtonSlot

function W.RefreshButtons()
    if not GetActionInfo then return end
    local index = GetMacroIndexByName and GetMacroIndexByName(S.MACRO_NAME) or 0
    local aoeIndex = GetMacroIndexByName and GetMacroIndexByName(S.MACRO_AOE) or 0
    -- Saved for the log: what the game reports for every bar slot holding a macro.
    local facts, matched = {}, {}
    for slot = 1, 180 do
        local kind, id, subType = GetActionInfo(slot)
        if kind == "macro" then facts[#facts + 1] = slot .. "=" .. tostring(id) .. "/" .. tostring(subType) end
    end
    for _, overlay in pairs(overlays) do overlay.active = false end
    if (index and index > 0) or (aoeIndex and aoeIndex > 0) then
        for _, button in ipairs(AllBarButtons()) do
            do
                local slot = button and ButtonSlot(button)
                if slot then
                    local kind, id = GetActionInfo(slot)
                    local name = GetActionText and GetActionText(slot)
                    local which
                    if kind == "macro" then
                        if name == S.MACRO_AOE or (aoeIndex > 0 and id == aoeIndex) then which = "aoe"
                        elseif name == S.MACRO_NAME or (index > 0 and id == index) then which = "single" end
                    end
                    if which then
                        matched[#matched + 1] = tostring(button.GetName and button:GetName() or "?") .. "@" .. slot
                        local overlay = overlays[button]
                        if not overlay and not S.Lockdown() then
                            overlay = CreateFrame("Frame", nil, button)
                            overlay:SetAllPoints(button)
                            overlay:SetFrameLevel((button:GetFrameLevel() or 1) + 2)
                            overlay:EnableMouse(false)
                            overlay.icon = overlay:CreateTexture(nil, "OVERLAY")
                            overlay.icon:SetPoint("TOPLEFT", 2, -2)
                            overlay.icon:SetPoint("BOTTOMRIGHT", -2, 2)
                            overlays[button] = overlay
                        end
                        if overlay then overlay.active, overlay.kind = true, which end
                    end
                end
            end
        end
    end
    for _, overlay in pairs(overlays) do overlay:SetShown(overlay.active and S.DB().buttonIcon and true or false) end
    local debug = S.DB().debug
    debug.buttons = string.format(L["macro index %s; macro slots %s; matched %s"], tostring(index) .. "/" .. tostring(aoeIndex),
        table.concat(facts, " "), #matched > 0 and table.concat(matched, " ") or "none")
end

-- picks: { single = { spell, ready }, aoe = { spell, ready } }; each button shows its own macro's pick.
local function ShowOnButtons(picks)
    for _, overlay in pairs(overlays) do
        local pick = picks[overlay.kind or "single"] or {}
        local texture = pick[1] and S.SpellIcon(pick[1])
        overlay:SetShown(overlay.active and S.DB().buttonIcon and texture ~= nil or false)
        if overlay.active and texture then
            overlay.icon:SetTexture(texture)
            overlay.icon:SetDesaturated(not pick[2])
        end
    end
end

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

local lastAlert = 0
local function UpdateHint()
    if not hint then return end
    local options = S.DB()
    if not W.IsWarrior() then hint:Hide(); return end
    local facts = S.HintFacts()
    local enemies = W.EnemyCount()
    local picks = {}
    for _, entry in ipairs(W.KINDS) do picks[entry.kind] = { W.Pick(facts, entry.kind) } end
    local hintKind = W.HintKind(enemies)
    local spell, ready, pickNote = picks[hintKind][1], picks[hintKind][2], picks[hintKind][3]
    W.currentPick = spell
    ShowOnButtons(picks)
    facts.casting = W.TargetCasting()
    local curse = W.CurseOnYou()
    local cleanse = W.CursePrompt(facts, S.SpellReady, curse)
    local interrupt = W.Interrupt(facts, S.SpellReady) or cleanse or W.OwnKeyPrompt(facts, S.SpellReady)
    W.currentInterrupt = interrupt
    if interrupt then
        if GetTime() - lastAlert > 3 and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
            PlaySound(SOUNDKIT.RAID_WARNING)
        end
        lastAlert = GetTime()
        hint:Show()
        hint.icon:SetTexture(S.SpellIcon(interrupt) or "Interface\\Icons\\INV_Misc_QuestionMark")
        hint.icon:SetDesaturated(false)
        hint.spell:SetText("|cffff3030" .. interrupt .. "!|r")
        hint.notes:SetText(facts.casting and W.Interrupt(facts, S.SpellReady) and L["|cffff3030Enemy casting|r"]
            or interrupt == cleanse and ("|cffc080ff" .. curse .. "|r") or L["|cffff3030Own key|r"])
        return
    end
    local hostile = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
    -- After a kill the icon also shows without a target, counting down Victory Rush.
    local victoryLeft = facts.victoryInMacro and W.BuffLeft(S.VICTORIOUS)
    local show = options.hint and (hostile or UnitAffectingCombat("player") or victoryLeft) or hint.unlocked
    hint:SetShown(show and true or false)
    if not show then return end
    local texture = spell and S.SpellIcon(spell)
    if not texture and not hint.unlocked then hint:Hide(); return end -- nothing to show: no question mark, no placeholder text
    hint.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    hint.icon:SetDesaturated(not ready)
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
    hint.spell:SetText(hint.unlocked and L["Drag to move"] or (ready and spell or ("|cff909090" .. spell .. "|r")))
    hint.notes:SetText(table.concat(notes, "\n"))
end

function S.BuildHint()
    local options = S.DB()
    hint = CreateFrame("Frame", "DufforthTweaksHelperWarriorHint", UIParent)
    hint:SetSize(44, 44)
    local p = options.hintPoint
    hint:SetPoint(p and p[1] or "CENTER", UIParent, p and p[2] or "CENTER", p and p[3] or 0, p and p[4] or -160)
    hint:SetMovable(true); hint:SetClampedToScreen(true)
    hint:RegisterForDrag("LeftButton")
    hint:SetScript("OnDragStart", function(self) if self.unlocked then self:StartMoving() end end)
    hint:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        S.DB().hintPoint = { point, relative, x, y }
    end)
    hint.icon = hint:CreateTexture(nil, "ARTWORK")
    hint.icon:SetAllPoints()
    hint.spell = hint:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint.spell:SetPoint("TOP", hint, "BOTTOM", 0, -2)
    -- Notes go under the spell name (the user's choice), centered, short.
    hint.notes = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint.notes:SetPoint("TOP", hint.spell, "BOTTOM", 0, -2)
    hint.notes:SetWidth(200)
    hint.notes:SetJustifyH("CENTER")
    hint:Hide()
    local elapsed = 0
    local ticker = CreateFrame("Frame")
    local guardedHint, guardedTick = W.Guard("icon", UpdateHint), W.Guard(L["log tick"], function(step) W.LogTick(step) end)
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        local step = elapsed
        elapsed = 0
        guardedHint()
        guardedTick(step)
    end)
end

-- Unlock to drag the icon; lock again to keep it in place and let clicks pass through.
function W.SetHintUnlocked(on)
    if not hint then return end
    hint.unlocked = on and true or false
    hint:EnableMouse(hint.unlocked)
    UpdateHint()
end
function W.HintUnlocked() return hint and hint.unlocked or false end
if DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Warrior icon"], get = function() return hint end,
        enter = function() W.SetHintUnlocked(true) end, leave = function() W.SetHintUnlocked(false) end })
end
