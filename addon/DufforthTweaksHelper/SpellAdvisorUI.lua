-- The next-spell icon of the One-button helper (OneButton.lua), the same for every class. SpellAdvisor.lua picks
-- the generic choice; this file shows one icon. In a fight: a red prompt for a spell on its own key (a class rule),
-- else what your DTH Button casts next (class rules), else the most efficient damage spell. After a fight the heal
-- that fits (spells only, never food or drink). No valid suggestion: the icon hides; it never shows a question mark (user, 2026-12-06). It
-- never casts. Every fight is logged per character (what it recommended, what you cast):
-- DufforthTweaksHelperDB.spellAdvisor.
local A = DufforthTweaksHelperSpellAdvisor
local C = DufforthTweaksHelperSpellCalc
local V = DufforthTweaksHelperSpellValues
local OB = DufforthTweaksHelperOneButton
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })


local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    A.lastError = a
end

-- ---- Candidates: the spells on your bars ----
-- The Midnight engine dropped the old globals (IsUsableSpell, GetSpellCooldown, GetSpellTexture, GetSpellInfo): reads use C_Spell.
local Plain = C.Plain

-- A true/false the game may hide: nil when it is hidden (secret), so a comparison never touches it.
local function Flag(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The cooldown, the way the Warrior helper does it (WarriorNext.lua CooldownLeft): read it when the game shows it
-- and learn each spell's length then; in combat, when it is hidden, count from your last cast. true = ready,
-- false = on cooldown, nil = unknown (hidden, and no cast or length to count from).
A.castAt, A.cooldownLength = {}, {}
local function CooldownState(spellID, now)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local cd = Call(C_Spell.GetSpellCooldown, spellID)
        if type(cd) == "table" then start, duration = cd.startTime, cd.duration end
    end
    if start == nil and duration == nil then return true end -- this client gives no cooldown at all
    local s, d = Plain(start), Plain(duration)
    if s and d then
        if s > 0 and d > 1.5 then -- 1.5 s is the global cooldown
            if d > (A.cooldownLength[spellID] or 0) then A.cooldownLength[spellID] = d end
            return false
        end
        return true
    end
    local at, length = A.castAt[spellID], A.cooldownLength[spellID]
    if at and length then return now >= at + length end
    return nil
end

local function InRange(spellID, name)
    local inRange = name and Call(IsSpellInRange, name, "target")
    if inRange == nil and C_Spell and C_Spell.IsSpellInRange then inRange = Call(C_Spell.IsSpellInRange, spellID, "target") end
    inRange = Flag(inRange)
    return not (inRange == 0 or inRange == false)
end

local function Ready(spellID, name, harmful)
    local usable, noMana
    if C_Spell and C_Spell.IsSpellUsable then usable, noMana = Call(C_Spell.IsSpellUsable, spellID) end
    usable, noMana = Flag(usable), Flag(noMana)
    if usable == false or noMana == true then return false end
    local state = CooldownState(spellID, GetTime and GetTime() or 0)
    if state == false then return false end
    if harmful and UnitExists and UnitExists("target") and not InRange(spellID, name) then return false end
    return state -- true, or nil when the cooldown is hidden and cannot be counted
end

function A.SpellName(spellID)
    if not spellID then return nil end
    local name = C_Spell and C_Spell.GetSpellName and Call(C_Spell.GetSpellName, spellID)
    return type(name) == "string" and name or nil
end

-- The spells on your bars with their values. The list is rebuilt only when something it depends on changed (a bar,
-- the spells you know, stats, talents or buffs: V.version and the calculator's generation); each call only
-- refreshes the live part, `ready`, in place. A list built while a stat was unreadable is not kept.
local cache
function A.Candidates()
    local version, generation = V.version or 0, C.Generation and C.Generation() or 0
    if not (cache and cache.version == version and cache.generation == generation) then
        local list, seen = {}, {}
        C.unreadable = false
        for _, button in ipairs(V.Buttons()) do
            local id = V.SpellOnSlot(V.Slot(button))
            if id and not seen[id] then
                seen[id] = true
                local v = C.Value(id)
                if v and v.avg > 0 then
                    list[#list + 1] = { name = v.name, spellID = id, kind = v.kind, avg = v.avg, cost = v.cost,
                        safe = (v.hit or 0) > 0 and v.hit or v.avg,
                        castTime = v.castTime, perMana = v.perMana, perSecond = v.perSecond, mana = v.ptype == 0 }
                end
            end
        end
        cache = { version = version, generation = generation, list = list, keep = not C.unreadable }
    end
    for _, c in ipairs(cache.list) do c.ready = Ready(c.spellID, c.name, c.kind == "damage") end
    local list = cache.list
    if not cache.keep then cache = nil end
    return list
end

local function Unit(unit)
    return Plain(Call(UnitHealth, unit)), Plain(Call(UnitHealthMax, unit))
end

local function On() return OB == nil or OB.On() end

-- After a fight a heal that fits stays until you are full or a new fight starts.
A.recovering = false
A.HEAL_FROM_RECOVERING = 0.03

local function HealPick(cands, mana, manaMax)
    local health, healthMax = Unit("player")
    if health and healthMax and healthMax > 0 and health >= healthMax then A.recovering = false end
    local saved = A.HEAL_FROM
    if A.recovering then A.HEAL_FROM = A.HEAL_FROM_RECOVERING end
    local pick, why = A.ChooseHeal(cands, { inCombat = false, health = health, healthMax = healthMax, mana = mana })
    A.HEAL_FROM = saved
    if pick and health and healthMax then A.seen = { missing = healthMax - health } end
    return pick, why
end

-- What to show now: candidate, why, inCombat, note.
-- why: "alert" (own key), "button" (the DTH Button's next press), or the generic reasons.
-- Order: out of combat a heal that fits first; then a class alert; then the DTH Button's next press; then the
-- generic damage pick.
-- A pick whose cooldown the game hides and that was never cast: still suggested, but not called ready.
local function CooldownNote(pick)
    if pick.ready == nil then return L["Cooldown hidden in combat: ready is a guess"] end
end

function A.Now()
    if not On() then return nil end
    local inCombat = UnitAffectingCombat and UnitAffectingCombat("player") and true or false
    local hostile = UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target")
        and not (UnitIsDead and UnitIsDead("target")) and true or false
    local mana, manaMax = Plain(Call(UnitPower, "player", 0)), Plain(Call(UnitPowerMax, "player", 0))
    local cands = A.Candidates()
    A.seen = nil -- what this moment's suggestion was based on, for the advice log
    if not inCombat then
        local pick, why = HealPick(cands, mana, manaMax)
        if pick then return pick, why, false end
    end
    local rules = OB and OB.ClassRules()
    if rules then
        local spell, note = Call(rules.prompt)
        if spell then return { name = spell, ready = true }, "alert", inCombat, note end
    end
    local dpick, dwhy
    if hostile then dpick, dwhy = A.ChooseDamage(cands, { mana = mana, manaMax = manaMax }) end
    if rules and (hostile or inCombat or Call(rules.idle)) then
        local pick, ready, why = Call(rules.pick)
        if pick then
            return { name = pick, ready = ready and true or false }, "button", inCombat,
                Call(rules.notes, pick, ready, why) or why
        end
    end
    if dpick then return dpick, dwhy, inCombat, CooldownNote(dpick) end
    return nil
end

-- ---- The icon ----
local NOTES = {
    fast = L["Most damage per second"], mana = L["|cff5599ffMost damage per mana|r"],
    heal = L["|cff55ff55Best heal per mana|r"],
}
local icon

local function Build()
    if icon or not CreateFrame then return end
    icon = CreateFrame("Frame", "DufforthTweaksHelperSpellAdvisorIcon", UIParent)
    icon:SetSize(40, 40)
    local p = V.DB().advisorPoint
    icon:SetPoint(p and p[1] or "CENTER", UIParent, p and p[2] or "CENTER", p and p[3] or 0, p and p[4] or -220)
    icon:SetMovable(true); icon:SetClampedToScreen(true)
    icon:RegisterForDrag("LeftButton")
    icon:SetScript("OnDragStart", function(self) if self.unlocked then self:StartMoving() end end)
    icon:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        V.DB().advisorPoint = { point, relative, x, y }
    end)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.spell = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    icon.spell:SetPoint("TOP", icon, "BOTTOM", 0, -2)
    icon.note = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    icon.note:SetPoint("TOP", icon.spell, "BOTTOM", 0, -1)
    icon.note:SetWidth(200)
    icon.note:SetJustifyH("CENTER")
    -- Hover explains the pick; clicks go through to the world (no blocked camera spot) unless unlocked to drag.
    icon:EnableMouse(true)
    if icon.SetMouseClickEnabled then icon:SetMouseClickEnabled(false) end
    icon:SetScript("OnEnter", function(self) pcall(A.ShowHover, self) end)
    icon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    icon:Hide()
    A.frame = icon -- the health hints (HealthHint.lua) hang off it
end

-- The hover: what the icon suggests and why.
function A.ShowHover(owner)
    if not GameTooltip or owner.unlocked then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Next spell (a suggestion; it never casts)"])
    local text = owner.spell and owner.spell.GetText and owner.spell:GetText()
    if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1) end
    local note = owner.note and owner.note.GetText and owner.note:GetText()
    if note and note ~= "" then GameTooltip:AddLine(note) end
    GameTooltip:AddLine(L["After a fight: a heal that fits (no overheal), until full."], 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end
A.Build = Build

-- The picture of a real spell; nil when there is none (then nothing shows).
function A.Texture(pick)
    if not pick then return nil end
    local t = pick.spellID and C_Spell and Call(C_Spell.GetSpellTexture, pick.spellID)
    if not t and pick.name and OB then t = OB.SpellIcon(pick.name) end
    if type(t) == "string" and string.find(string.lower(t), "questionmark", 1, true) then return nil end
    if t == 134400 then return nil end -- the game's question mark file id
    return t
end

local lastAlert = 0
function A.Update()
    if not icon then return end
    if icon.unlocked then
        -- A plain dark square while you drag it: no question mark.
        icon.tex:SetColorTexture(0.1, 0.1, 0.15, 0.8)
        icon.spell:SetText(L["Drag to move"]); icon.note:SetText(""); icon:Show()
        return
    end
    local pick, why, inCombat, note = A.Now()
    pcall(A.LogAdvice, pick, why, inCombat) -- logged even when the spell has no picture to show
    local texture = A.Texture(pick)
    if not texture then icon:Hide(); return end
    if inCombat and pick.name then A.LogRec(pick.name, GetTime and GetTime() or 0) end
    icon.tex:SetTexture(texture)
    icon.tex:SetDesaturated(pick.ready == false)
    local label
    if why == "alert" then label = "|cffff3030" .. pick.name .. "!|r"
    elseif why == "button" then label = pick.ready and pick.name or ("|cff909090" .. pick.name .. "|r")
    else label = pick.name .. "  " .. C.Short(pick.avg) end
    if why == "alert" then
        local now = GetTime and GetTime() or 0
        if now - lastAlert > 3 and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
        lastAlert = now
    end
    icon.spell:SetText(label)
    icon.note:SetText(note or NOTES[why] or "")
    icon:Show()
end

function A.SetUnlocked(on)
    if not icon then return end
    icon.unlocked = on and true or false
    if icon.SetMouseClickEnabled then icon:SetMouseClickEnabled(icon.unlocked) else icon:EnableMouse(icon.unlocked) end
    A.Update()
end
function A.Unlocked() return icon and icon.unlocked or false end
if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Next spell icon"], get = function() return icon end,
        enter = function() A.SetUnlocked(true) end, leave = function() A.SetUnlocked(false) end })
end

-- ---- Advice log (rows defined in SpellAdvisor.lua) ----
local function Key()
    return DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?"
end
local function R(n) return n and math.floor(n + 0.5) or nil end

-- One row per change of suggestion: what it suggested in a fight, or your missing health after a fight.
function A.LogAdvice(pick, why, inCombat)
    if not pick or not pick.name then return end
    local now = GetTime and GetTime() or 0
    local seen = A.seen or {}
    if inCombat then
        A.LogSuggest(Key(), { k = "D", t = R(now - (A.fightStart or now)), s = pick.name,
            v = R(pick.avg or (pick.spellID and C.Value(pick.spellID) or {}).avg), w = why })
    elseif why == "heal" then
        A.LogSuggest(Key(), { k = "H", t = R(now - (A.fightEnd or now)), m = R(seen.missing), s = pick.name,
            v = R(pick.avg), w = why })
    end
end

-- After a cast: the row gets what you cast; a killing blow's waste or a heal's result is read a moment later.
local pending
function A.OnCastLogged(name, v, now)
    local row = A.LogSuggestCast(name)
    if not row or not v then return end
    if row.k == "H" and v.kind == "heal" then
        local health, healthMax = Unit("player")
        if health and healthMax then
            pending = { row = row, kind = "H", value = v.avg, before = health, max = healthMax, at = now }
        end
    end
end

-- Called by the ticker: finishes a pending heal row (what it healed, the overheal).
function A.CheckPending(now)
    if not pending then return end
    local p = pending
    if now - p.at >= 1 then
        local health = Unit("player")
        if health then
            p.row.h = R(math.max(0, health - p.before))
            p.row.o = R(math.max(0, p.value - (p.max - p.before)))
        end
        pending = nil
    end
end

-- The game's damage meter for the fight that just ended: { [spell] = damage }, or nil (proven on Forever,
-- see WarriorLog.lua ReadFightDamage).
function A.MeterDamage()
    local meter = C_DamageMeter
    local sessions, types = Enum and Enum.DamageMeterSessionType, Enum and Enum.DamageMeterType
    if type(meter) ~= "table" or type(sessions) ~= "table" or type(types) ~= "table"
        or type(meter.GetCombatSessionSourceFromType) ~= "function" then return nil end
    local ok, source = pcall(meter.GetCombatSessionSourceFromType, sessions.Current, types.DamageDone,
        UnitGUID and UnitGUID("player"))
    if not ok or type(source) ~= "table" or type(source.combatSpells) ~= "table" then return nil end
    local out = {}
    for _, row in pairs(source.combatSpells) do
        local id, amount = Plain(row.spellID), Plain(row.totalAmount)
        local name = id and A.SpellName(id)
        if name and amount then out[name] = (out[name] or 0) + amount end
    end
    return out
end

-- ---- Ticker and events ----

local elapsed = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + (delta or 0)
    if elapsed < 0.1 then return end
    elapsed = 0
    local ok, err = pcall(A.Update)
    if not ok then A.lastError = err end
    pcall(A.CheckPending, GetTime and GetTime() or 0)
end)

local events = CreateFrame("Frame")
A.events = events -- the tests fire combat start and end through it
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SUCCEEDED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, unit, _, spellID)
    local now = GetTime and GetTime() or 0
    if event == "PLAYER_LOGIN" then pcall(Build)
    elseif event == "PLAYER_REGEN_DISABLED" then
        A.recovering, A.fightStart, A.fightEnd, A.inFight = false, now, nil, true
        A.ForgetLastEvent(); A.LogStart(Key(), now)
    elseif event == "PLAYER_REGEN_ENABLED" then
        A.recovering, A.fightEnd, A.inFight = true, now, false
        A.ForgetLastEvent()
        A.LogEnd(now, time and time() or 0, A.MeterDamage(), C.lastMelee)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" then
        local name = A.SpellName(spellID)
        if spellID and not (issecretvalue and issecretvalue(spellID)) then A.castAt[spellID] = now end
        local okValue, v = pcall(C.Value, spellID) -- an error here must not lose the log row; the value may be unknown
        if not okValue then v = nil end
        A.LogCast(name, now, v and v.avg)
        pcall(A.OnCastLogged, name, v, now)
    end
end)
