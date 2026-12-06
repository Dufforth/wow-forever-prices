-- The next-spell icon of the One-button helper (OneButton.lua), the same for every class. SpellAdvisor.lua picks
-- the generic choice; this file shows one icon. In a fight: a red prompt for a spell on its own key (a class rule),
-- else what your DTH Button casts next (class rules), else the most efficient damage spell. After a fight the heal
-- (or eat or drink). No valid suggestion: the icon hides; it never shows a question mark (user, 2026-12-06). It
-- never casts. Every fight is logged per character (what it recommended, what you cast):
-- DufforthTweaksHelperDB.spellAdvisor.
local A = DufforthTweaksHelperSpellAdvisor
local C = DufforthTweaksHelperSpellCalc
local V = DufforthTweaksHelperSpellValues
local OB = DufforthTweaksHelperOneButton
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })

local EAT_ICON, DRINK_ICON = "Interface\\Icons\\INV_Misc_Fork&Knife", "Interface\\Icons\\INV_Drink_07"

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    A.lastError = a
end

-- ---- Candidates: the spells on your bars ----
local function Ready(spellID, name, harmful)
    local usable, noMana = Call(IsUsableSpell, spellID)
    if usable == nil and C_Spell and C_Spell.IsSpellUsable then usable, noMana = Call(C_Spell.IsSpellUsable, spellID) end
    if usable == false or noMana then return false end
    local start, duration = Call(GetSpellCooldown, spellID)
    if (tonumber(start) or 0) > 0 and (tonumber(duration) or 0) > 1.5 then return false end
    if harmful and name and IsSpellInRange and UnitExists and UnitExists("target") then
        if Call(IsSpellInRange, name, "target") == 0 then return false end
    end
    return true
end

function A.Candidates()
    local list, seen = {}, {}
    for _, button in ipairs(V.Buttons()) do
        local id = V.SpellOnSlot(V.Slot(button))
        if id and not seen[id] then
            seen[id] = true
            local v = C.Value(id)
            if v and v.avg > 0 then
                list[#list + 1] = { name = v.name, spellID = id, kind = v.kind, avg = v.avg, cost = v.cost,
                    castTime = v.castTime, perMana = v.perMana, perSecond = v.perSecond, mana = v.ptype == 0,
                    ready = Ready(id, v.name, v.kind == "damage") }
            end
        end
    end
    return list
end

local function Unit(unit)
    local hp, max = Call(UnitHealth, unit), Call(UnitHealthMax, unit)
    return tonumber(hp), tonumber(max)
end

local function On() return OB == nil or OB.On() end

-- What to show now: candidate (or eat/drink table), why, inCombat, note.
-- why: "alert" (own key), "button" (the DTH Button's next press), or the generic reasons.
function A.Now()
    if not On() then return nil end
    local inCombat = UnitAffectingCombat and UnitAffectingCombat("player") and true or false
    local hostile = UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target")
        and not (UnitIsDead and UnitIsDead("target")) and true or false
    local rules = OB and OB.ClassRules()
    if rules then
        local spell, note = Call(rules.prompt)
        if spell then return { name = spell, ready = true }, "alert", inCombat, note end
        if hostile or inCombat or Call(rules.idle) then
            local pick, ready, why = Call(rules.pick)
            if pick then
                return { name = pick, ready = ready and true or false }, "button", inCombat,
                    Call(rules.notes, pick, ready, why) or why
            end
        end
    end
    local mana, manaMax = Call(UnitPower, "player", 0), Call(UnitPowerMax, "player", 0)
    local cands = A.Candidates()
    if hostile then
        local hp, max = Unit("target")
        if max == 100 and not (UnitIsPlayer and UnitIsPlayer("target")) then hp = nil end -- only a percent known
        local pick, why = A.ChooseDamage(cands, { targetHealth = hp, mana = mana, manaMax = manaMax })
        if pick then return pick, why, inCombat end
        return nil
    end
    local health, healthMax = Unit("player")
    local pick, why = A.ChooseHeal(cands, { inCombat = inCombat, health = health, healthMax = healthMax,
        mana = mana, manaMax = manaMax })
    return pick, why, inCombat
end

-- ---- The icon ----
local NOTES = {
    finish = L["|cffffd100Finishes it|r"], fast = L["Most damage per second"], mana = L["|cff5599ffMost damage per mana|r"],
    heal = L["|cff55ff55Best heal per mana|r"], small = L["|cff55ff55Smallest heal (all overheal)|r"],
    eat = L["Eat: no heal worth the mana"], drink = L["|cff5599ffLow mana: drink|r"],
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
    icon:Hide()
end
A.Build = Build

-- The picture of a real spell, food or drink; nil when there is none (then nothing shows).
function A.Texture(pick)
    if not pick then return nil end
    if pick.eat then return EAT_ICON end
    if pick.drink then return DRINK_ICON end
    local t = pick.spellID and Call(GetSpellTexture, pick.spellID)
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
    local texture = A.Texture(pick)
    if not texture then icon:Hide(); return end
    if inCombat and pick.name then A.LogRec(pick.name, GetTime and GetTime() or 0) end
    icon.tex:SetTexture(texture)
    icon.tex:SetDesaturated(pick.ready == false)
    local label
    if pick.eat then label = L["Eat"]
    elseif pick.drink then label = L["Drink"]
    elseif why == "alert" then label = "|cffff3030" .. pick.name .. "!|r"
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
    icon:EnableMouse(icon.unlocked)
    A.Update()
end
function A.Unlocked() return icon and icon.unlocked or false end
if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Next spell icon"], get = function() return icon end,
        enter = function() A.SetUnlocked(true) end, leave = function() A.SetUnlocked(false) end })
end

-- ---- Ticker and events ----
local function Key()
    return DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?"
end

local elapsed = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + (delta or 0)
    if elapsed < 0.1 then return end
    elapsed = 0
    local ok, err = pcall(A.Update)
    if not ok then A.lastError = err end
end)

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SUCCEEDED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, unit, _, spellID)
    local now = GetTime and GetTime() or 0
    if event == "PLAYER_LOGIN" then pcall(Build)
    elseif event == "PLAYER_REGEN_DISABLED" then A.LogStart(Key(), now)
    elseif event == "PLAYER_REGEN_ENABLED" then A.LogEnd(now, time and time() or 0)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" then
        local name = spellID and GetSpellInfo and Call(GetSpellInfo, spellID)
        A.LogCast(name, now)
    end
end)
