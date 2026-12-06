-- Gameplay log, part 2: what the game says (GL.game), the one place that calls the game's API. Tests replace
-- GL.game with a fake. Part of GameplayLog.lua (see there for the saved data).

local GL = DufforthTweaksHelperGameplayLog
local Plain = GL.Plain

local function Call(f, ...)
    if type(f) ~= "function" then return nil end
    local ok, a, b, c = pcall(f, ...)
    if not ok then return nil end
    return Plain(a), Plain(b), Plain(c)
end

-- ---- What the game says (replaced in tests) ----
local function Buffs()
    local out = {}
    for i = 1, 40 do
        local name
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local data = Call(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            name = type(data) == "table" and Plain(data.name) or nil
            if not data then break end
        elseif UnitBuff then
            name = Call(UnitBuff, "player", i)
            if not name then break end
        else
            break
        end
        if type(name) == "string" then out[#out + 1] = name end
    end
    return out
end

GL.game = {
    now = function() return GetTime and GetTime() or 0 end,
    time = function() return time and time() or 0 end,
    guid = function() return Call(UnitGUID, "player") end,
    name = function() return Call(UnitName, "player") end,
    realm = function() return Call(GetRealmName) end,
    class = function() local _, token = Call(UnitClass, "player"); return token end,
    level = function() return Call(UnitLevel, "player") or 0 end,
    zone = function()
        local Loc = DufforthTweaksHelperLocale
        return (Loc and Loc.ZoneName and Call(Loc.ZoneName)) or Call(GetRealZoneText) or "?"
    end,
    xp = function() return Call(UnitXP, "player") end,
    xpMax = function() return Call(UnitXPMax, "player") end,
    combat = function() return Call(UnitAffectingCombat, "player") and true or false end,
    afk = function() return Call(UnitIsAFK, "player") and true or false end,
    dead = function() return Call(UnitIsDeadOrGhost, "player") and true or false end,
    pos = function()
        if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
        local map = Call(C_Map.GetBestMapForUnit, "player")
        local p = map and Call(C_Map.GetPlayerMapPosition, map, "player")
        if not (p and p.GetXY) then return nil end
        local ok, x, y = pcall(p.GetXY, p)
        x, y = ok and Plain(x), ok and Plain(y)
        if not (x and y) then return nil end
        return math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
    end,
    power = function()
        local _, token = Call(UnitPowerType, "player")
        return Call(UnitPower, "player"), Call(UnitPowerMax, "player"), token
    end,
    pet = function() return Call(UnitExists, "pet") and not Call(UnitIsDead, "pet") and true or false end,
    buffs = Buffs,
    target = function()
        if not Call(UnitExists, "target") or Call(UnitIsPlayer, "target") then return nil end
        if UnitCanAttack and not Call(UnitCanAttack, "player", "target") then return nil end
        return Call(UnitName, "target"), Call(UnitLevel, "target")
    end,
    enemies = function()
        local W = DufforthTweaksHelperWarrior
        return W and W.EnemyCount and Call(W.EnemyCount) or 0
    end,
    readDamage = function(fight)
        local W = DufforthTweaksHelperWarrior
        if W and W.ReadFightDamage then pcall(W.ReadFightDamage, fight) end
    end,
    after = function(seconds, f) if C_Timer and C_Timer.After then C_Timer.After(seconds, f) else f() end end,
    spellName = function(id)
        if C_Spell and C_Spell.GetSpellName then return Call(C_Spell.GetSpellName, id) end
        return Call(GetSpellInfo, id)
    end,
    characterKey = function()
        return DufforthTweaksHelper.CharacterKey and Call(DufforthTweaksHelper.CharacterKey) or nil
    end,
}
