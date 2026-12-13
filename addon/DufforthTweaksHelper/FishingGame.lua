-- Fishing: reading the game, the secure buttons and bindings, and the fishing time (settings while you fish).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local F = DufforthTweaksHelperFishing
local S = F._

-- ---- Reading the game (all in pcall: Forever's new engine hides some values) ----
local function ItemInstant(id)
    if not id then return nil end
    local getter = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local _, _, _, equipLoc, _, classID, subClassID = S.Call(getter, id)
    return classID, subClassID, equipLoc
end

local function TipLines(data)
    local out = {}
    if type(data) == "table" and type(data.lines) == "table" then
        for _, line in ipairs(data.lines) do
            if type(line) == "table" and type(line.leftText) == "string" then out[#out + 1] = line.leftText end
        end
    end
    return out
end

function F.FishingName()
    local name = C_Spell and C_Spell.GetSpellName and S.Call(C_Spell.GetSpellName, F.SPELLS[1])
    return type(name) == "string" and name or L["Fishing"]
end

local function EquipWord()
    local w = ITEM_SPELL_TRIGGER_ONEQUIP
    return type(w) == "string" and w ~= "" and w or nil
end

function F.Spell()
    local knows = IsPlayerSpell or IsSpellKnown
    local id = knows and F.KnownSpell(knows)
    if id then return id end
    -- Spell checks can be restricted: when the profession is there, use Fishing's first rank.
    local profs = DufforthTweaksHelper and DufforthTweaksHelper.Professions and S.Call(DufforthTweaksHelper.Professions)
    if profs and profs.Fishing then return F.SPELLS[1] end
    return nil
end

function F.Skill()
    local profs = DufforthTweaksHelper and DufforthTweaksHelper.Professions and S.Call(DufforthTweaksHelper.Professions)
    return profs and profs.Fishing
end

function F.PoleEquipped()
    return F.IsPole(ItemInstant(S.Call(GetInventoryItemID, "player", F.MAIN)))
end

local function WornBonus(slot)
    local get = C_TooltipInfo and C_TooltipInfo.GetInventoryItem
    if not get then return 0 end
    return F.Bonus(TipLines(S.Call(get, "player", slot)), F.FishingName(), EquipWord())
end

local function UseWord()
    local w = ITEM_SPELL_TRIGGER_ONUSE
    return type(w) == "string" and w ~= "" and w or nil
end

-- Your bags: counts by item, the fishing gear in them as { id, slot, bonus }, free slots, and the best
-- fishing food (food whose "Use:" line names Fishing).
local function ReadBags()
    local have, gear, free = {}, {}, 0
    local food, foodBonus = nil, 0
    local slots = C_Container and C_Container.GetContainerNumSlots
    local info = C_Container and C_Container.GetContainerItemInfo
    local tip = C_TooltipInfo and C_TooltipInfo.GetBagItem
    if not slots or not info then return have, gear, free end
    local fishing, equip, use = F.FishingName(), EquipWord(), UseWord()
    for bag = 0, 4 do
        free = free + ((C_Container.GetContainerNumFreeSlots and S.Call(C_Container.GetContainerNumFreeSlots, bag)) or 0)
        for slot = 1, (S.Call(slots, bag) or 0) do
            local item = S.Call(info, bag, slot)
            local id = type(item) == "table" and item.itemID or nil
            if id then
                have[id] = (have[id] or 0) + (item.stackCount or 1)
                local classID, subClassID, equipLoc = ItemInstant(id)
                local where = F.IsPole(classID, subClassID) and F.MAIN or F.GEAR_SLOTS[equipLoc or ""]
                if where then
                    local bonus = tip and F.Bonus(TipLines(S.Call(tip, bag, slot)), fishing, equip) or 0
                    gear[#gear + 1] = { id = id, slot = where, bonus = bonus }
                elseif tonumber(classID) == 0 and tonumber(subClassID) == 5 and tip then
                    local bonus = F.Bonus(TipLines(S.Call(tip, bag, slot)), fishing, use)
                    if bonus > foodBonus then food, foodBonus = id, bonus end
                end
            end
        end
    end
    return have, gear, free, food
end

-- A buff naming Fishing on you (Well Fed from fishing food): its bonus, or 0. Read out of combat only.
function F.FedBonus()
    if S.InCombat() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return 0 end
    local get = C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID
    if not get then return 0 end
    local fishing = F.FishingName()
    for i = 1, 40 do
        local aura = S.Call(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if type(aura) ~= "table" then break end
        local bonus = F.Bonus(TipLines(S.Call(get, "player", aura.auraInstanceID)), fishing)
        if bonus > 0 then return bonus end
    end
    return 0
end

function F.Channeling()
    if not UnitChannelInfo then return false end
    local ok, id = pcall(function() return select(8, UnitChannelInfo("player")) end)
    return ok and id ~= nil and F.IS_SPELL[id] == true
end

-- Seconds left on the pole's lure, or nil.
function F.LureLeft()
    -- Forever: C_Item.GetWeaponEnchantInfo(slot) -> list of { hasEnchant, timeLeft in ms }; the pole is the main hand.
    local get = C_Item and C_Item.GetWeaponEnchantInfo
    local list = get and S.Call(get, (Enum and Enum.WeaponSlot and Enum.WeaponSlot.MainHand) or 0)
    if type(list) ~= "table" or (issecretvalue and issecretvalue(list)) then return nil end
    for _, e in pairs(list) do
        if type(e) == "table" then
            local has, ms = e.hasEnchant, e.timeLeft
            if issecretvalue and (issecretvalue(has) or issecretvalue(ms)) then return nil end
            if has and type(ms) == "number" then return ms / 1000 end
        end
    end
    return nil
end

function F.State()
    local have, gear, free, food = ReadBags()
    local fed = F.FedBonus()
    local worn = {}
    for _, slot in ipairs({ F.MAIN, 1, 8, 10, 13 }) do
        local id = S.Call(GetInventoryItemID, "player", slot)
        if id then worn[slot] = { id = id, bonus = WornBonus(slot), pole = slot == F.MAIN and F.IsPole(ItemInstant(id)) } end
    end
    local plan, count = F.GearPlan(gear, worn)
    return { combat = S.InCombat(), spell = F.Spell(), pole = worn[F.MAIN] and worn[F.MAIN].pole or false,
        plan = plan, planCount = count, offHand = S.Call(GetInventoryItemID, "player", F.OFF) ~= nil, freeSlots = free,
        channel = F.Channeling(), lure = F.LureLeft() ~= nil, lureInBag = (F.BestLure(have)),
        fed = fed > 0, fedBonus = fed, foodInBag = food, have = have,
        bonus = (worn[F.MAIN] and worn[F.MAIN].bonus or 0) }
end

-- ---- The secure buttons and the bindings (out of combat only) ----
local buttons = {}
F.buttons = buttons
F.lastAction = "none"
F.lastValue = nil
S.owners = {}
local function Owner(name)
    if not S.owners[name] then S.owners[name] = CreateFrame("Frame", "DufforthTweaksHelperFish" .. name, UIParent) end
    return S.owners[name]
end
S.armed, S.armToken, S.rDown, S.rx, S.ry = false, nil, nil, 0, 0
S.channelAt, S.stoppedAt, S.reminded = 0, 0, 0
S.hooking, S.hookToken = false, nil
-- (declared in the shared table: S.Begin, S.Disarm)

-- Remember what fishing gear replaces, so it can go back afterwards (before the press runs).
local function RememberGear()
    if F.lastAction ~= "gear" or S.InCombat() or type(F.lastValue) ~= "table" then return end
    local db = S.DB()
    db.weapons = db.weapons or {}
    for slot in pairs(F.lastValue) do
        if db.weapons[slot] == nil then db.weapons[slot] = S.Call(GetInventoryItemID, "player", slot) or false end
    end
    if F.lastValue[F.MAIN] and db.weapons[F.OFF] == nil then db.weapons[F.OFF] = S.Call(GetInventoryItemID, "player", F.OFF) or false end
end

function S.SecureButton(name, parent, releaseOnly)
    local b = CreateFrame("Button", name, parent or UIParent, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    if releaseOnly then
        -- It acts when the key is let go, never on the press: a release whose press reached something else
        -- (the key was the hook key then) does nothing, and a long second right-click is the camera.
        b:SetAttribute("useOnKeyDown", false)
        b:SetScript("PreClick", function(self, _, down)
            if down then self.pressAt = S.Now(); return end
            local skip = not self.pressAt or (S.armed and S.Now() - self.pressAt > F.HOLD)
            self.pressAt = nil
            if skip and not S.InCombat() then
                self.skipped = self:GetAttribute("type"); self:SetAttribute("type", nil)
            elseif not skip then
                RememberGear()
            end
        end)
        b:SetScript("PostClick", function(self, _, down)
            if down then return end
            if self.skipped and not S.InCombat() then self:SetAttribute("type", self.skipped) end
            self.skipped = nil
            if S.armed then S.After(0, S.Disarm) end
            S.After(0.3, function() pcall(F.Refresh) end)
        end)
    else
        b:SetScript("PreClick", function() RememberGear() end)
        b:SetScript("PostClick", function() S.After(0.3, function() pcall(F.Refresh) end) end)
    end
    buttons[#buttons + 1] = b
    return b
end

function F.Button()
    if not buttons[1] and not S.InCombat() then
        local b = S.SecureButton(F.BUTTON, UIParent, true)
        b:SetSize(1, 1); b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0); b:SetAlpha(0); b:EnableMouse(false)
        -- While the bobber lands, the key clicks this plain button: an early press does nothing.
        local wait = CreateFrame("Button", F.WAIT, UIParent)
        wait:SetSize(1, 1); wait:SetAlpha(0); wait:EnableMouse(false); wait:RegisterForClicks("AnyUp", "AnyDown")
        -- The lure key's button (your best lure on the pole) and the gear key's (fishing gear on, or yours back).
        for _, name in ipairs({ F.LURE_BUTTON, F.GEAR_BUTTON }) do
            local x = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
            x:SetSize(1, 1); x:SetAlpha(0); x:EnableMouse(false); x:RegisterForClicks("AnyUp")
            x:SetScript("PostClick", function() S.After(0.3, function() pcall(F.Refresh) end) end)
        end
        _G[F.GEAR_BUTTON]:SetScript("PreClick", function(self)
            if S.InCombat() then return end
            if S.DB().weapons then F.GearBack() else F.lastAction, F.lastValue = "gear", self.plan; RememberGear() end
        end)
    end
    return buttons[1]
end

-- The lure and gear buttons follow your bags and what you wear (out of combat).
function S.SetSideButtons(state)
    if S.InCombat() or not _G[F.LURE_BUTTON] then return end
    local lure = _G[F.LURE_BUTTON]
    local la = state.pole and state.lureInBag and F.Attributes("lure", state.lureInBag) or F.Attributes("none")
    lure:SetAttribute("type", la.type); lure:SetAttribute("macrotext", la.macrotext)
    local gear = _G[F.GEAR_BUTTON]
    local ga = (not S.DB().weapons and (state.planCount or 0) > 0) and F.Attributes("gear", state.plan) or F.Attributes("none")
    gear.plan = state.plan
    gear:SetAttribute("type", ga.type); gear:SetAttribute("macrotext", ga.macrotext)
end

function S.SetAttributes(action, value)
    if S.InCombat() then return end
    F.Button()
    local attrs = F.Attributes(action, value)
    for _, b in ipairs(buttons) do
        for _, k in ipairs({ "type", "spell", "macrotext" }) do b:SetAttribute(k, attrs[k]) end
    end
    F.lastAction, F.lastValue = action, value
end

-- A key (or mouse button) still held down: "SHIFT-F" checks F.
local MOUSE = { BUTTON1 = "LeftButton", BUTTON2 = "RightButton", BUTTON3 = "MiddleButton", BUTTON4 = "Button4", BUTTON5 = "Button5" }
local function Held(key)
    if not key then return false end
    local base = string.match(key, "([^%-]+)$") or key
    if MOUSE[base] then return S.Call(IsMouseButtonDown, MOUSE[base]) == true end
    return S.Call(IsKeyDown, base) == true
end

-- Is this key one you jump with (the game's Jump binding, or Space)?
local function IsJumpKey(key)
    if key == "SPACE" then return true end
    local a, b = S.Call(GetBindingKey, "JUMP")
    return key ~= nil and (key == a or key == b)
end

-- The keys while you can fish: the fishing key casts (and equips, lures, feeds) through the button; when it's
-- your jump key, the jump key (Shift+Space) jumps meanwhile; the lure key and the gear key click their buttons.
-- None of them is taken when there's nothing to do: they keep their normal use.
function F.UpdateBindings(state)
    if S.InCombat() or not ClearOverrideBindings then return end
    local o = Owner("Key")
    ClearOverrideBindings(o)
    local db = S.DB()
    state = state or F.State()
    if not state.spell then return end
    if db.key and F.Action(state) ~= "none" then
        SetOverrideBindingClick(o, false, db.key, F.BUTTON, "LeftButton")
        local jump = F.JumpKey()
        if jump and jump ~= db.key and IsJumpKey(db.key) then SetOverrideBinding(o, false, jump, "JUMP") end
    end
    if db.lureKey and state.pole and state.lureInBag then SetOverrideBindingClick(o, false, db.lureKey, F.LURE_BUTTON, "LeftButton") end
    if db.gearKey and (db.weapons or (state.planCount or 0) > 0) then SetOverrideBindingClick(o, false, db.gearKey, F.GEAR_BUTTON, "LeftButton") end
end

-- field: "key" (the fishing key), "jumpKey", "lureKey" or "gearKey". A key given to one is taken from the others.
function F.SetKey(key, field)
    if S.InCombat() then return false end
    field = field or "key"
    if not F.KEYS[field] then return false end
    local db = S.DB()
    if key then
        for other in pairs(F.KEYS) do
            if other ~= field and (other == "jumpKey" and F.JumpKey() or db[other]) == key then db[other] = other == "jumpKey" and "" or nil end
        end
    end
    if field == "jumpKey" then db.jumpKey = key or "" else db[field] = key end
    F.UpdateBindings()
    F.Refresh()
    return true
end

-- Your bobber, as the thing your interact key reaches.
function F.BobberReady()
    local guid = S.Call(UnitGUID, "softinteract")
    if type(guid) ~= "string" then return false end
    return string.match(guid, "^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") == F.BOBBER
end

-- While the line is out, the fishing key hooks: first nothing (until the bobber lands), then the interact key.
-- Never changed while the key is held: its release must reach what its press reached.
function S.HookOn()
    local key = S.DB().key
    if not key or S.hooking == true then return end
    local token = {}
    S.hookToken = token
    local function Step()
        if S.hookToken ~= token or S.InCombat() then return end
        if not F.Channeling() then return F.HookOff() end -- the line ended (even without its event)
        if not Held(key) then
            local o = Owner("Hook")
            if F.BobberReady() or S.Now() - S.channelAt >= F.LAND then
                SetOverrideBinding(o, true, key, "INTERACTTARGET")
                S.hooking = true
                return
            elseif S.hooking ~= "wait" then
                SetOverrideBindingClick(o, true, key, F.WAIT, "LeftButton")
                S.hooking = "wait"
            end
        end
        S.After(0.1, Step)
    end
    Step()
end

function S.HookOff(waited)
    S.hookToken = nil
    if not S.hooking or S.InCombat() then return end
    waited = waited or 0
    if Held(S.DB().key) and waited < 5 then return S.After(0.1, function() S.HookOff(waited + 0.1) end) end
    ClearOverrideBindings(Owner("Hook"))
    S.hooking = false
end
F.HookOff = S.HookOff

-- Double right-click: a quick right-click on open ground (not a drag, not on anything you could talk to or
-- loot) arms the right button for a moment; the second click casts on its release. Only with a pole in your
-- hands, out of combat, and never while your line is out (right-click the bobber itself then, or use the key).
local function OverWorldThing()
    if S.Call(UnitExists, "mouseover") then return true end
    return GameTooltip and GameTooltip.IsShown and GameTooltip:IsShown() and GameTooltip:GetOwner() == UIParent
end

function F.EasyReady(state)
    state = state or F.State()
    if not F.Opt("doubleClick") or state.combat or not state.spell or not state.pole or state.channel then return false end
    local action = F.Action(state)
    if action ~= "cast" and action ~= "lure" and action ~= "gear" then return false end
    if S.Call(IsMounted) or S.Call(SpellIsTargeting) or S.Call(UnitCastingInfo, "player") then return false end
    if LootFrame and LootFrame.IsShown and LootFrame:IsShown() then return false end
    return not OverWorldThing()
end

S.Disarm = function()
    if not S.armed or S.InCombat() then return end
    if Held("BUTTON2") then return S.After(0.1, S.Disarm) end
    ClearOverrideBindings(Owner("Mouse"))
    S.armed, S.armToken = false, nil
end
F.Disarm = S.Disarm

local function Arm()
    if S.armed or S.InCombat() or Held("BUTTON2") then return end
    SetOverrideBindingClick(Owner("Mouse"), true, "BUTTON2", F.BUTTON, "LeftButton")
    S.armed = true
    local token = {}
    S.armToken = token
    S.After(F.DOUBLE_CLICK, function() if S.armToken == token then S.Disarm() end end)
end

function F.WorldMouseDown(button)
    if button == "RightButton" then
        S.rDown = S.Now(); S.rx, S.ry = S.Call(GetCursorPosition); S.rx, S.ry = S.rx or 0, S.ry or 0
    elseif S.armed then
        S.Disarm() -- another click in between: no double-click
    end
end

function F.WorldMouseUp(button)
    if button ~= "RightButton" or not S.rDown or S.InCombat() then return end
    local quick = S.Now() - S.rDown < F.QUICK
    local x, y = S.Call(GetCursorPosition)
    S.rDown = nil
    if not quick or math.abs((x or 0) - S.rx) + math.abs((y or 0) - S.ry) >= F.MOVED or S.armed then return end
    if not F.EasyReady() then return end
    -- Not this moment: this release still has to reach the game (its press started the camera turn).
    S.After(0, function() if not S.armed and F.EasyReady() then S.SetAttributes(F.Action(F.State())); Arm() end end)
end
F.IsArmed = function() return S.armed end

-- ---- The fishing time: settings while you fish, put back afterwards ----
function S.CVarGet(name) return (C_CVar and C_CVar.GetCVar or GetCVar)(name) end
function S.CVarSet(name, value) return (C_CVar and C_CVar.SetCVar or SetCVar)(name, value) end

S.modeOn = false
local function ModeOn()
    if S.InCombat() then return end
    local db = S.DB()
    local opts = { interact = S.DB().key ~= nil, marker = F.Opt("marker"), loot = F.Opt("loot"), sound = F.Opt("sound"),
        vol = { F.Num("volMaster"), F.Num("volSFX"), F.Num("volMusic"), F.Num("volAmbience") } }
    db.savedCVars = F.ApplyCVars(F.Wanted(opts, function(n) return S.Call(S.CVarGet, n) end), db.savedCVars or {}, S.CVarGet, S.CVarSet)
    S.modeOn = true
    -- The one-second check (idle end, reminder) runs only while Fishing mode is on.
    if not S.ticker and C_Timer and C_Timer.NewTicker then S.ticker = C_Timer.NewTicker(1, function() pcall(F.Tick) end) end
end

function S.ModeOff()
    local db = S.DB()
    if db.savedCVars then F.RestoreCVars(db.savedCVars, S.CVarGet, S.CVarSet) end
    db.savedCVars = nil
    S.modeOn = false
    if S.ticker then S.ticker:Cancel(); S.ticker = nil end
end
F.ModeOff = S.ModeOff
function F.ModeIsOn() return S.modeOn end
F.Reapply = function() if S.modeOn then ModeOn() end end

local function CharKey()
    return (DufforthTweaksHelper and DufforthTweaksHelper.CharacterKey and S.Call(DufforthTweaksHelper.CharacterKey)) or "?"
end

-- This character's session (kept over a /reload); a long break starts a new one.
function F.Session(create)
    local all = S.DB().sessions
    local s = all[CharKey()]
    if create and (not s or S.Now() - s.last > F.NEW_SESSION or S.Now() < s.last) then
        s = F.NewSession(S.Now()); all[CharKey()] = s
    end
    return s
end
function F.EndSession() S.DB().sessions[CharKey()] = nil; F.Refresh() end

local function ZoneName()
    local Loc = DufforthTweaksHelperLocale
    local name = Loc and Loc.ZoneName and S.Call(Loc.ZoneName)
    if type(name) == "string" and name ~= "" then return name end
    return (GetRealZoneText and S.Call(GetRealZoneText)) or "?"
end
function S.Zone()
    local zones = S.DB().zones
    local name = ZoneName()
    zones[name] = zones[name] or { casts = 0, catches = 0, escapes = 0, items = {} }
    return zones[name], name
end

S.Begin = function()
    local s = F.Session(true)
    s.last = S.Now()
    s.casts = s.casts + 1
    S.Zone().casts = S.Zone().casts + 1
    ModeOn()
end
F.Begin = S.Begin

function F.SetOpt(name, on)
    S.DB()[name] = on and true or false
    if S.modeOn then ModeOn() end -- a switch changed while fishing: the new mix now
    F.Refresh()
end

-- Weapons and your own gear back on (out of combat): the main hand first, the off hand once it's in.
function F.GearBack(tries)
    local db = S.DB()
    if S.InCombat() or not db.weapons or F.Channeling() then return end
    local equip = (C_Item and C_Item.EquipItemByName) or EquipItemByName
    if not equip then return end
    local w = db.weapons
    if not tries then
        if w[F.MAIN] and F.PoleEquipped() then pcall(equip, w[F.MAIN], F.MAIN) end
        for _, slot in ipairs({ 1, 8, 10, 13 }) do
            if w[slot] and S.Call(GetInventoryItemID, "player", slot) ~= w[slot] then pcall(equip, w[slot], slot) end
        end
        tries = 0
    end
    if w[F.OFF] then
        -- (the game puts the weapon on a moment after it's asked; the off hand waits for it, 3 s at most)
        if F.PoleEquipped() and tries < 6 then return S.After(0.5, function() F.GearBack(tries + 1) end) end
        pcall(equip, w[F.OFF], F.OFF)
    end
    db.weapons = nil
    F.Refresh()
end

function F.Idle()
    if S.modeOn then S.ModeOff() end
    if F.Opt("pole") then F.GearBack() end
end

-- Every second: the end of the fishing time, and the "cast again" sound.
function F.Tick()
    if F.Channeling() or S.InCombat() then return end
    local now = S.Now()
    if S.modeOn and S.stoppedAt > 0 and now - S.stoppedAt > F.IDLE then F.Idle(); F.Refresh(); return end
    if S.modeOn and S.stoppedAt > 0 and S.reminded == 0 and now - S.stoppedAt > F.REMIND then
        S.reminded = 1
        F.Alert("remind")
    end
end

function F.Alert(kind)
    local a = F.ALERTS[kind]
    if not a or not F.Opt(a[1]) then return false end
    local id = (SOUNDKIT and SOUNDKIT[a[2]]) or a[3]
    if PlaySound and id then pcall(PlaySound, id, "Master") end
    return true
end
