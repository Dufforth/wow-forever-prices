-- World buffs of every character (user, 2026-12-09). Only the buffs in W.LIST, by spell id (user, 2026-12-13: "only
-- world buff like onyxya or rend not spells from other polayers or me"). Ids marked seen were read from the game on
-- Forever; the rest are Classic ids not yet confirmed there. Saved in DufforthTweaksHelperDB.worldBuffs.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local W = {}
DufforthTweaksHelperWorldBuffs = W

W.LIST = {
    [22888] = "seen",  -- Rallying Cry of the Dragonslayer (Onyxia, Nefarian)
    [16609] = "seen",  -- Warchief's Blessing (Rend)
    [24425] = "unverified", -- Spirit of Zandalar
    [15366] = "unverified", -- Songflower Serenade
    [22817] = "unverified", -- Fengus' Ferocity (Dire Maul)
    [22818] = "unverified", -- Mol'dar's Moxie (Dire Maul)
    [22820] = "unverified", -- Slip'kik's Savvy (Dire Maul)
    -- Sayge's Dark Fortune (Darkmoon Faire): strength, agility, stamina, spirit, intellect, armor, damage, resistance
    [23735] = "unverified", [23736] = "unverified", [23737] = "unverified", [23738] = "unverified",
    [23766] = "unverified", [23767] = "unverified", [23768] = "unverified", [23769] = "unverified",
}

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Now() return time and time() or 0 end

function W.Store()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local s = DufforthTweaksHelperDB.worldBuffs or {}
    DufforthTweaksHelperDB.worldBuffs = s
    s.chars = s.chars or {}
    return s
end

function W.IsWorldBuff(aura)
    local id = Plain(aura.spellId)
    return id ~= nil and W.LIST[id] ~= nil
end

-- The player's world buffs now: { {id, name, icon, dur, left} }. nil when they cannot be read (combat, no API).
-- Also saves which aura fields the game filled in (`fields`), to see what Forever really gives.
function W.Read()
    if InCombatLockdown and InCombatLockdown() then return nil end
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get or not GetTime then return nil end
    local out, fields = {}, { source = false, fromPlayer = false, expiration = false, helpful = 0 }
    for i = 1, 40 do
        local ok, aura = pcall(get, "player", i, "HELPFUL")
        if not ok or not aura then break end
        fields.helpful = fields.helpful + 1
        fields.source = fields.source or Plain(aura.sourceUnit) ~= nil
        fields.fromPlayer = fields.fromPlayer or Plain(aura.isFromPlayerOrPlayerPet) ~= nil
        local expires = Plain(aura.expirationTime)
        fields.expiration = fields.expiration or type(expires) == "number"
        if W.IsWorldBuff(aura) and type(expires) == "number" and expires > 0 then
            out[#out + 1] = { id = Plain(aura.spellId), name = Plain(aura.name) or "?", icon = Plain(aura.icon),
                dur = Plain(aura.duration), left = math.max(0, expires - GetTime()) }
        end
    end
    W.Store().fields = fields
    return out
end

local function Mine()
    local R = DufforthTweaksHelperRested
    if not (R and R.Key) then return nil end
    local key, name = R.Key()
    local class = UnitClass and select(2, UnitClass("player")) or nil
    local level = UnitLevel and Plain(UnitLevel("player")) or nil
    return key, name, class, level
end

-- Saves what the player has now. A buff received again has a new end time, so its timer starts over (user, 2026-12-10:
-- "the buff does not consume while loged of only while login ... reseting when im recievnig the buff again").
function W.Update(list, now)
    local key, name, class, level = Mine()
    if not key or not list then return end
    local chars = W.Store().chars
    if #list == 0 then chars[key] = nil; return end
    local buffs = {}
    for i, b in ipairs(list) do
        buffs[i] = { id = b.id, name = b.name, icon = b.icon, dur = b.dur, left = b.left, endsAt = now + b.left }
    end
    chars[key] = { name = name, class = class, level = level, live = true, seenAt = now, buffs = buffs }
end

-- On logout: freeze the time left at this moment and remember when.
function W.Logout(now)
    local key = Mine()
    local rec = key and W.Store().chars[key]
    if not rec then return end
    local kept = {}
    for _, b in ipairs(rec.buffs) do
        b.left = (b.endsAt or now) - now
        if b.left > 0 then kept[#kept + 1] = b end
    end
    if #kept == 0 then W.Store().chars[key] = nil; return end
    rec.buffs, rec.live, rec.loggedOutAt = kept, false, now
end

-- Login: save what the player has now (the game's own numbers replace the ones saved at logout).
function W.OnLogin(now)
    local key = Mine()
    if not key then return end
    local list = W.Read()
    if not list then return end
    W.Update(list, now)
    W.ready = true -- from here the aura events may save; before, they would overwrite the logout record
end

-- The buffs to show for a character: { {name, icon, id, left, mode} }, mode live | frozen. The timer runs only while
-- the character is logged in (user, 2026-12-10), so a logged-out character keeps the time it had at logout.
function W.For(key, now)
    local store = W.Store()
    local rec = store.chars[key]
    local out = {}
    if not rec then return out end
    local me = Mine()
    for _, b in ipairs(rec.buffs or {}) do
        local left, mode
        if rec.live and key == me then
            left, mode = (b.endsAt or now) - now, "live"
        else
            left, mode = b.left, "frozen"
        end
        if left > 0 and W.LIST[b.id] then out[#out + 1] = { name = b.name, icon = b.icon, id = b.id, left = left, mode = mode } end
    end
    return out
end

-- Every saved character that still has a buff to show: { key = {name, class, level, buffs} }.
function W.All(now)
    local out = {}
    for key, rec in pairs(W.Store().chars) do
        local buffs = W.For(key, now)
        if #buffs > 0 then out[key] = { name = rec.name, class = rec.class, level = rec.level, buffs = buffs } end
    end
    return out
end

-- Hover lines for a row's buffs.
function W.Lines(buffs, duration)
    local lines = { L["World buffs"] }
    for _, b in ipairs(buffs) do
        lines[#lines + 1] = b.name .. ": " .. string.format(L["%s left"], duration(b.left))
    end
    lines[#lines + 1] = L["The timer runs only while this character is logged in and starts over when the buff is received again."]
    return lines
end

local function Mark(frame, event, ...)
    local now = Now()
    if event == "PLAYER_LOGOUT" then
        pcall(W.Logout, now)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if C_Timer and C_Timer.After then C_Timer.After(4, function() pcall(W.OnLogin, Now()) end) end
    elseif event == "UNIT_AURA" then
        if ... ~= "player" or not W.ready then return end
        if (W.lastRead or 0) > (GetTime and GetTime() or 0) - 5 then return end -- at most every 5 seconds
        W.lastRead = GetTime and GetTime() or 0
        local list = W.Read()
        if list then W.Update(list, now) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if not W.ready then return pcall(W.OnLogin, now) end -- a login in combat could not read the auras
        local list = W.Read()
        if list then W.Update(list, now) end
    end
end
W.OnEvent = Mark

if CreateFrame then
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED", "UNIT_AURA" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", Mark)
end
