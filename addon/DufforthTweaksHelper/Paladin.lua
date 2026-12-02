-- Paladin one-button helper, built like the Druid one (Druid.lua) on the same proven macro rules:
--  * on each press the game tries only the FIRST matching spell that uses the global cooldown;
--  * "/castsequence ... X,nil" casts X once and then is skipped; reset=combat starts it over;
--  * a castsequence step moves only when its spell is cast (a refused one stays).
-- The button is a loop: Seal, then Judgement when it's ready (the press does nothing else while
-- Judgement is cooling down), then Seal again. Hammer of Justice, a self heal and a manual re-Seal
-- sit on modifiers (Shift, Ctrl, Alt); Lay on Hands stays on its own key (the icon asks for it).
-- Out of combat the first presses put up your Aura and Blessing. The addon never casts.
-- The fight log (DufforthTweaksHelperDB.paladin.fights) comes from the Hunter/Druid one: every
-- cast, each error, mana, how long the Seal and the Judgement were up (not yet checked in game).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
DufforthTweaksHelperPaladin = DufforthTweaksHelperPaladin or {}
local P = DufforthTweaksHelperPaladin
local W = DufforthTweaksHelperWarrior

local MACRO_NAME = "DTH Paladin"
local MACRO_ICON = "INV_MISC_QUESTIONMARK"
local MACRO_LIMIT = 255
P.MACRO_NAME, P.MACRO_LIMIT = MACRO_NAME, MACRO_LIMIT

local HEALS = { "Flash of Light", "Holy Light" }
local AURAS = { "Devotion Aura" }
local BLESSINGS = { "Blessing of Might" }
local HEAL_BELOW, LAY_BELOW = 35, 15 -- percent of your health
P.OFF_GCD = {} -- nothing in the button is off the global cooldown (unproven for Judgement: the log will show)
local ON_SWING = {}

local function DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.paladin = db.paladin or {}
    local o = db.paladin
    if o.enabled == nil then o.enabled = true end
    if o.hint == nil then o.hint = true end
    if o.log == nil then o.log = true end
    if o.buttonIcon == nil then o.buttonIcon = true end
    if o.command == nil then o.command = false end -- Seal of Command instead of Righteousness
    o.debug = o.debug or {}
    o.debug.errors = o.debug.errors or {}
    o.fights = o.fights or {}
    o.macros = o.macros or {}
    return o
end
P.Options = DB

function P.IsPaladin()
    local _, class = UnitClass("player")
    return class == "PALADIN"
end

local function Lockdown() return InCombatLockdown and InCombatLockdown() end
local Plain = W.Plain
local SpellName = W.SpellName

function P.RecordError(where, message)
    local errors = DB().debug.errors
    local key = where .. ": " .. tostring(message)
    if errors[key] then errors[key] = errors[key] + 1; return end
    local count = 0
    for _ in pairs(errors) do count = count + 1 end
    if count < 30 then errors[key] = 1 end
end

function P.Guard(where, fn)
    return function(...)
        local args, n = { ... }, select("#", ...)
        local ok, err = pcall(function() return fn(unpack(args, 1, n)) end)
        if not ok then P.RecordError(where, err) end
    end
end

local function SpellUsable(name)
    if C_Spell and C_Spell.IsSpellUsable then return C_Spell.IsSpellUsable(name) end
    if IsUsableSpell then return IsUsableSpell(name) end
    return false
end
local function SpellIcon(name)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(name) end
    return GetSpellTexture and GetSpellTexture(name)
end
local function SpellInRange(name)
    local result
    if C_Spell and C_Spell.IsSpellInRange then result = C_Spell.IsSpellInRange(name, "target")
    elseif IsSpellInRange then result = IsSpellInRange(name, "target") end
    return not (result == false or result == 0)
end

local function Listen(frame, names)
    for _, name in ipairs(names) do pcall(frame.RegisterEvent, frame, name) end
end

-- ---- Building the macro (pure: no game calls) ----

-- The Seal the button keeps up: Command when you chose it and know it, else Righteousness, else
-- whichever you know.
function P.SealName(known, preferCommand)
    if preferCommand and known["Seal of Command"] then return "Seal of Command" end
    if known["Seal of Righteousness"] then return "Seal of Righteousness" end
    if known["Seal of Command"] then return "Seal of Command" end
    return nil
end

local function FirstKnown(known, names, skip)
    for _, name in ipairs(names) do if known[name] and not (skip and skip[name]) then return name end end
end

-- options: command (prefer Seal of Command), skip = { [spell] = true } (left out to fit), compact
-- (no space after "]").
function P.BuildLines(known, options)
    options = options or {}
    local skip = options.skip or {}
    local out = { "/targetenemy [noharm][dead]", "/startattack" } -- the first press picks the nearest enemy
    local seal = P.SealName(known, options.command)
    local prep = {}
    local aura, blessing = FirstKnown(known, AURAS, skip), FirstKnown(known, BLESSINGS, skip)
    if aura then prep[#prep + 1] = aura end
    if blessing then prep[#prep + 1] = blessing end

    -- Modifier keys, one line: Shift stuns, Ctrl heals you, Alt puts the Seal back up by hand.
    local keys = {}
    if known["Hammer of Justice"] and not skip["Hammer of Justice"] then keys[#keys + 1] = "[mod:shift] Hammer of Justice" end
    local heal = FirstKnown(known, HEALS, skip)
    if heal then keys[#keys + 1] = "[mod:ctrl,target=player] " .. heal end
    if seal and not skip["Seal key"] then keys[#keys + 1] = "[mod:alt] " .. seal end
    if #keys > 0 then out[#out + 1] = "/cast " .. table.concat(keys, ";") end

    -- Out of combat only: Aura then Blessing on yourself, again after 5 minutes without a press.
    if #prep > 0 then
        out[#out + 1] = "/castsequence [nocombat,target=player] reset=300 " .. table.concat(prep, ",") .. ",nil"
    end

    -- The loop: Seal, Judgement when it is ready, Seal again.
    if seal and known["Judgement"] then
        out[#out + 1] = "/castsequence reset=combat " .. seal .. ",Judgement"
    elseif seal then -- before Judgement (level 4): the Seal once a fight
        out[#out + 1] = "/castsequence reset=combat " .. seal .. ",nil"
    end

    if options.compact then
        for i, line in ipairs(out) do out[i] = (string.gsub(line, "%] ", "]")) end
    end
    return out
end

-- Least important parts go first when the macro is too long.
P.DROP_FIRST = { "Devotion Aura", "Blessing of Might", "Flash of Light", "Holy Light", "Seal key" }

-- Lines that fit in 255 characters, and the names left out.
function P.Fit(known, options)
    options = options or {}
    local skip, dropped = {}, {}
    local function try(compact)
        local lines = P.BuildLines(known, { command = options.command, skip = skip, compact = compact })
        return lines, #table.concat(lines, "\n")
    end
    local lines, size = try(false)
    if size <= MACRO_LIMIT then return lines, dropped end
    lines, size = try(true)
    if size <= MACRO_LIMIT then return lines, dropped end
    for _, name in ipairs(P.DROP_FIRST) do
        if size <= MACRO_LIMIT then break end
        if known[name] or name == "Seal key" then
            skip[name] = true
            dropped[#dropped + 1] = name
            lines, size = try(true)
        end
    end
    while size > MACRO_LIMIT and #lines > 1 do table.remove(lines, #lines - 1); size = #table.concat(lines, "\n") end
    return lines, dropped
end

-- ---- Writing the macro ----

P.state = { status = L["Not built yet."] }

function P.Update()
    local state = P.state
    if not P.IsPaladin() then state.status = L["Only for paladins."]; return false end
    local options = DB()
    if not options.enabled then state.status = L["Off."]; return false end
    if Lockdown() then state.pending = true; return false end
    state.pending = false
    local known = W.KnownSpells()
    local lines, dropped = P.Fit(known, { command = options.command })
    local body = table.concat(lines, "\n")
    state.known, state.lines, state.dropped = known, lines, dropped
    if body == state.body then return false end -- unchanged: don't reset the sequences
    local index = GetMacroIndexByName(MACRO_NAME)
    local ok, err
    if index and index > 0 then
        ok, err = pcall(EditMacro, index, MACRO_NAME, MACRO_ICON, body)
    else
        ok, err = pcall(CreateMacro, MACRO_NAME, MACRO_ICON, body, true)
        if ok and (not err or err == 0) then ok, err = false, L["no free character macro slot"] end
    end
    if not ok then
        state.status = L["|cffff5555Couldn't save the macro: "] .. tostring(err) .. "|r"
        return false
    end
    state.body = body
    state.status = string.format(L["Macro %s: %d lines, %d characters%s."], MACRO_NAME, #lines, #body,
        #dropped > 0 and (L[", left out to fit: "] .. table.concat(dropped, ", ")) or "")
    return true
end

function P.SafeUpdate()
    local ok, result = pcall(P.Update)
    if not ok then
        P.state.status = L["|cffff5555Error: "] .. tostring(result) .. "|r"
        P.RecordError("update", result)
    end
    DB().debug.status = P.state.status
    return ok and result
end

function P.PickUp()
    if Lockdown() then return end
    P.SafeUpdate()
    if PickupMacro then PickupMacro(MACRO_NAME) end
end

-- ---- Reading auras: the Seal on you, the Judgement on your target ----

local function AuraNames(unit, filter)
    local names = {}
    for i = 1, 40 do
        local name
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            name = ok and data and data.name
        elseif UnitAura then
            local ok, n = pcall(UnitAura, unit, i, filter)
            name = ok and n
        end
        name = Plain(name)
        if type(name) ~= "string" then break end
        names[#names + 1] = name
    end
    return names
end

function P.SealUp()
    for _, name in ipairs(AuraNames("player", "HELPFUL")) do
        if string.find(name, "^Seal of") then return true end
    end
    return false
end

function P.JudgementUp()
    if not (UnitExists and UnitExists("target")) then return false end
    for _, name in ipairs(AuraNames("target", "HARMFUL")) do
        if string.find(name, "^Judg") then return true end
    end
    return false
end

local function ManaPercent()
    local now, most = Plain(UnitPower and UnitPower("player", 0)), Plain(UnitPowerMax and UnitPowerMax("player", 0))
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then return nil end
    return now * 100 / most
end

local function HealthPercent()
    local now, most = Plain(UnitHealth("player")), Plain(UnitHealthMax("player"))
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then return nil end
    return now * 100 / most
end

-- ---- What the button does next (the icon) ----

local function SpellReady(name)
    local usable, noMana = SpellUsable(name)
    usable, noMana = Plain(usable), Plain(noMana)
    if usable == false or noMana then return false end
    if UnitExists("target") and not SpellInRange(name) then return false end
    return true
end
P.SpellReady = SpellReady

local WHY_NOT_READY = {
    ["Judgement"] = L["cooling down (10 seconds)"],
    ["Seal of Righteousness"] = L["needs mana"], ["Seal of Command"] = L["needs mana"],
}

function P.MacroLines()
    local body
    if GetMacroInfo and GetMacroIndexByName and (GetMacroIndexByName(MACRO_NAME) or 0) > 0 then
        local ok, _, _, text = pcall(GetMacroInfo, MACRO_NAME)
        if ok and type(text) == "string" then body = text end
    end
    if not body and P.state.lines then body = table.concat(P.state.lines, "\n") end
    return W.ParseMacro(body)
end

function P.Facts()
    local known = P.state.known or W.KnownSpells()
    return { known = known, form = "none", stance = 0,
        inCombat = UnitAffectingCombat("player") and true or false, inGroup = (IsInGroup and IsInGroup()) or false }
end

-- The button's next spell: spell, ready, note.
function P.Pick(facts, ready, now)
    ready = ready or SpellReady
    local lines = P.MacroLines()
    if #lines == 0 then return nil end
    return W.ButtonPick(lines, facts, ready, now or GetTime(), P.OFF_GCD, WHY_NOT_READY)
end

-- A spell for a modifier or its own key: the stun when the target casts, a heal when you're low,
-- Lay on Hands when you're about to die, the Seal when it fell off in a fight.
function P.OwnKeyPrompt(facts, ready, casting, health, sealUp)
    local known = facts.known
    if health and health < LAY_BELOW and known["Lay on Hands"] and ready("Lay on Hands") then
        return "Lay on Hands", L["|cffff3030Almost dead: Lay on Hands on its own key|r"]
    end
    if health and health < HEAL_BELOW then
        for _, name in ipairs(HEALS) do
            if known[name] and ready(name) then return name, L["|cffff3030Low health: hold Ctrl and press|r"] end
        end
    end
    if casting and known["Hammer of Justice"] and ready("Hammer of Justice") then
        return "Hammer of Justice", L["|cffff3030Enemy casting: hold Shift and press|r"]
    end
    if facts.inCombat and sealUp == false then
        local seal = P.SealName(known, DB().command)
        if seal and ready(seal) then return seal, L["|cffff3030Seal is down: hold Alt and press|r"] end
    end
end

function P.FollowTry(kind, name)
    local lines = P.MacroLines()
    if #lines == 0 then return end
    local facts, now = P.Facts(), GetTime()
    if kind == "C" or kind == "S" then W.SequenceCast(lines, facts, name, kind, now, ON_SWING) end
    W.SequencePressed(lines, facts, now)
end

-- ---- The icon and the picture on the button ----

local hint
local overlays = {}
P.overlays = overlays

function P.RefreshButtons()
    if not GetActionInfo then return end
    local index = GetMacroIndexByName and GetMacroIndexByName(MACRO_NAME) or 0
    for _, overlay in pairs(overlays) do overlay.active = false end
    if index and index > 0 then
        for _, button in ipairs(W.AllBarButtons()) do
            local slot = button and W.ButtonSlot(button)
            if slot then
                local kind, id = GetActionInfo(slot)
                local name = GetActionText and GetActionText(slot)
                if kind == "macro" and (id == index or name == MACRO_NAME) then
                    local overlay = overlays[button]
                    if not overlay and not Lockdown() then
                        overlay = CreateFrame("Frame", nil, button)
                        overlay:SetAllPoints(button)
                        overlay:SetFrameLevel((button:GetFrameLevel() or 1) + 2)
                        overlay:EnableMouse(false)
                        overlay.icon = overlay:CreateTexture(nil, "OVERLAY")
                        overlay.icon:SetPoint("TOPLEFT", 2, -2)
                        overlay.icon:SetPoint("BOTTOMRIGHT", -2, 2)
                        overlays[button] = overlay
                    end
                    if overlay then overlay.active = true end
                end
            end
        end
    end
    for _, overlay in pairs(overlays) do overlay:SetShown(overlay.active and DB().buttonIcon and true or false) end
end

local function ShowOnButtons(spell, ready)
    local texture = spell and SpellIcon(spell)
    for _, overlay in pairs(overlays) do
        overlay:SetShown(overlay.active and DB().buttonIcon and texture ~= nil or false)
        if overlay.active and texture then
            overlay.icon:SetTexture(texture)
            overlay.icon:SetDesaturated(not ready)
        end
    end
end

local lastAlert = 0
local function Alert(text, spell)
    if GetTime() - lastAlert > 3 and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
    lastAlert = GetTime()
    hint:Show()
    hint.icon:SetTexture(SpellIcon(spell) or "Interface\\Icons\\INV_Misc_QuestionMark")
    hint.icon:SetDesaturated(false)
    hint.spell:SetText("|cffff3030" .. spell .. "!|r")
    hint.notes:SetText(text)
end

function P.UpdateHint()
    if not hint then return end
    if not P.IsPaladin() then hint:Hide(); return end
    local facts = P.Facts()
    local spell, ready, note = P.Pick(facts)
    P.currentPick = spell
    ShowOnButtons(spell, ready)
    local prompt, why = P.OwnKeyPrompt(facts, SpellReady, W.TargetCasting(), HealthPercent(), facts.inCombat and P.SealUp() or nil)
    if prompt then Alert(why, prompt); return end
    local hostile = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
    local show = DB().hint and (hostile or UnitAffectingCombat("player")) or hint.unlocked
    hint:SetShown(show and true or false)
    if not show then return end
    local texture = spell and SpellIcon(spell)
    if not texture and not hint.unlocked then hint:Hide(); return end
    hint.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    hint.icon:SetDesaturated(not ready)
    local notes = {}
    if note then notes[#notes + 1] = note end
    local mana = ManaPercent()
    if mana and mana < 20 then notes[#notes + 1] = L["|cff5599ffLow mana|r"] end
    local enemies = W.EnemyCount()
    if enemies >= 2 then notes[#notes + 1] = enemies .. L[" enemies"] end
    hint.spell:SetText(hint.unlocked and L["Drag to move"] or (ready and spell or ("|cff909090" .. tostring(spell) .. "|r")))
    hint.notes:SetText(table.concat(notes, "\n"))
end

-- ---- Fight log (DufforthTweaksHelperDB.paladin.fights, written on /reload or logout) ----

local FIGHTS_KEPT, MAX_TRIES = 300, 400
P.FIGHTS_KEPT = FIGHTS_KEPT
local fight
P.preTries = {}

local function MacroId(body)
    local macros = DB().macros
    for i, text in ipairs(macros) do if text == body then return i end end
    macros[#macros + 1] = body
    return #macros
end

function P.FightStart()
    if not DB().log or not P.IsPaladin() then return end
    local body = P.state.body
    local facts = P.Facts()
    fight = {
        at = time and time() or 0, start = GetTime(),
        character = DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?",
        zone = GetRealZoneText and GetRealZoneText() or "?", level = UnitLevel("player") or 0,
        group = facts.inGroup, macro = body and MacroId(body) or 0,
        command = DB().command and true or false,
        casts = {}, errors = {}, tries = {}, tried = {}, result = "won", manual = {},
        seconds_seen = 0, seal_seconds = 0, judgement_seconds = 0, enemies = 0,
        mana_start = ManaPercent() or -1,
    }
    local ok, talents = pcall(W.TalentText)
    fight.talents = ok and talents or "?"
    for _, try in ipairs(P.preTries) do
        if fight.start - try.at <= 6 then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", try.at - fight.start, try.kind, try.name)
        end
    end
    P.preTries = {}
end

-- Called every 0.1 s: how long the Seal was on you and the Judgement on the target.
function P.Sample(delta)
    if not fight then return end
    fight.seconds_seen = fight.seconds_seen + delta
    if P.SealUp() then fight.seal_seconds = fight.seal_seconds + delta end
    if P.JudgementUp() then fight.judgement_seconds = fight.judgement_seconds + delta end
    local n = W.EnemyCount()
    if n > fight.enemies then fight.enemies = n end
    local mana = ManaPercent()
    if mana and (not fight.mana_low or mana < fight.mana_low) then fight.mana_low = math.floor(mana + 0.5) end
end

function P.FightEnd()
    if not fight then return end
    local f = fight
    fight = nil
    f.seconds = math.floor((GetTime() - f.start) * 10 + 0.5) / 10
    f.start = nil
    f.mana_end = ManaPercent() or -1
    if f.seconds_seen > 0 then
        f.seal_up = math.floor(f.seal_seconds * 1000 / f.seconds_seen + 0.5) / 10 -- percent of the fight
        f.judgement_up = math.floor(f.judgement_seconds * 1000 / f.seconds_seen + 0.5) / 10
    end
    f.seal_seconds, f.judgement_seconds, f.seconds_seen = nil, nil, nil
    if #f.casts == 0 and f.seconds < 3 then return end
    local fights = DB().fights
    fights[#fights + 1] = f
    while #fights > FIGHTS_KEPT do table.remove(fights, 1) end
    local read = P.Guard("damage meter", function() W.ReadFightDamage(f) end)
    if C_Timer then C_Timer.After(1.5, read) else read() end
end

function P.LogTry(kind, name)
    if not name then return end
    if fight then
        if #fight.tries < MAX_TRIES then
            fight.tries[#fight.tries + 1] = string.format("%.1f %s %s", GetTime() - fight.start, kind, name)
        end
        local tried = fight.tried[name] or {}
        tried[kind] = (tried[kind] or 0) + 1
        fight.tried[name] = tried
    elseif DB().log and P.IsPaladin() then
        table.insert(P.preTries, { at = GetTime(), kind = kind, name = name })
        while #P.preTries > 30 do table.remove(P.preTries, 1) end
    end
end

-- "seconds spell s:<seal up> j:<judgement on target> m:<mana %> p:<what the icon showed>"
function P.LogCast(spell)
    if not fight or not spell then return end
    local body = P.state.body
    if body and not string.find(body, spell, 1, true) then fight.manual[spell] = (fight.manual[spell] or 0) + 1 end
    fight.casts[#fight.casts + 1] = string.format("%.1f %s s:%d j:%d m:%d p:%s", GetTime() - fight.start, spell,
        P.SealUp() and 1 or 0, P.JudgementUp() and 1 or 0, math.floor(ManaPercent() or -1), P.currentPick or "-")
end

function P.LogError(message)
    if fight and message then fight.errors[message] = (fight.errors[message] or 0) + 1 end
end

function P.FightCount() return #DB().fights end
function P.ClearLog() DB().fights = {}; DB().macros = {} end

-- ---- The icon frame ----

local function BuildHint()
    local options = DB()
    hint = CreateFrame("Frame", "DufforthTweaksHelperPaladinHint", UIParent)
    hint:SetSize(44, 44)
    local p = options.hintPoint
    hint:SetPoint(p and p[1] or "CENTER", UIParent, p and p[2] or "CENTER", p and p[3] or 0, p and p[4] or -160)
    hint:SetMovable(true); hint:SetClampedToScreen(true)
    hint:RegisterForDrag("LeftButton")
    hint:SetScript("OnDragStart", function(self) if self.unlocked then self:StartMoving() end end)
    hint:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        DB().hintPoint = { point, relative, x, y }
    end)
    hint.icon = hint:CreateTexture(nil, "ARTWORK")
    hint.icon:SetAllPoints()
    hint.spell = hint:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint.spell:SetPoint("TOP", hint, "BOTTOM", 0, -2)
    hint.notes = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint.notes:SetPoint("TOP", hint.spell, "BOTTOM", 0, -2)
    hint.notes:SetWidth(200)
    hint.notes:SetJustifyH("CENTER")
    hint:Hide()
    local elapsed = 0
    local ticker = CreateFrame("Frame")
    local guarded = P.Guard("icon", function(delta) P.UpdateHint(); P.Sample(delta) end)
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        local step = elapsed
        elapsed = 0
        guarded(step)
    end)
end
P.BuildHint = BuildHint

function P.SetHintUnlocked(on)
    if not hint then return end
    hint.unlocked = on and true or false
    hint:EnableMouse(hint.unlocked)
    P.UpdateHint()
end
function P.HintUnlocked() return hint and hint.unlocked or false end
if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Paladin icon"], get = function() return hint end,
        enter = function() P.SetHintUnlocked(true) end, leave = function() P.SetHintUnlocked(false) end })
end

-- ---- Events ----

local events = CreateFrame("Frame")
Listen(events, { "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED",
    "UPDATE_BONUS_ACTIONBAR", "PLAYER_DEAD", "UI_ERROR_MESSAGE", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" })
events:SetScript("OnEvent", P.Guard("events", function(_, event, a, b, c, ...)
    if event == "PLAYER_LOGIN" then
        DB().debug.errors = {}
        if P.IsPaladin() then BuildHint() end
        return
    end
    if not P.IsPaladin() then return end
    if event == "PLAYER_REGEN_DISABLED" then P.FightStart(); return end
    if event == "PLAYER_REGEN_ENABLED" then P.FightEnd(); P.SafeUpdate(); P.RefreshButtons(); return end
    if event == "PLAYER_DEAD" then if fight then fight.result = "died" end; return end
    if event == "UI_ERROR_MESSAGE" then
        local message = type(a) == "string" and a or b
        P.LogError(message)
        P.LogTry("E", message and tostring(Plain(message) or "?"))
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a ~= "player" then return end
        local name = c and SpellName(c)
        P.LogCast(name)
        P.LogTry("C", name)
        P.FollowTry("C", name)
        return
    end
    if event == "UNIT_SPELLCAST_SENT" then
        if a ~= "player" then return end
        local spellID = ...
        local name = spellID and SpellName(spellID) or tostring(c)
        P.LogTry("S", name)
        P.FollowTry("S", name)
        return
    end
    if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if a ~= "player" then return end
        local kind = event == "UNIT_SPELLCAST_FAILED" and "F" or (event == "UNIT_SPELLCAST_FAILED_QUIET" and "Q" or "I")
        P.LogTry(kind, c and SpellName(c) or "?")
        P.FollowTry(kind)
        return
    end
    if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" then
        P.RefreshButtons()
        return
    end
    if not Lockdown() then P.SafeUpdate(); P.RefreshButtons() end
end))
