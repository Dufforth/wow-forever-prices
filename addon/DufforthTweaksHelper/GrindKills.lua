-- Grind: the kill log in the game.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Grind = DufforthTweaksHelperGrind
local Gx = Grind._

-- ---- The kill log in the game ----
local function SpecKey()
    local spec = Grind.CurrentSpec()
    return spec and spec.key or nil
end

Grind.game = {
    now = function() return GetTime and GetTime() or 0 end,
    time = function() return time and time() or 0 end,
    format = COMBATLOG_XPGAIN_FIRSTPERSON,
    target = function()
        if not (UnitExists and UnitExists("target")) or (UnitIsPlayer and UnitIsPlayer("target")) then return nil end
        if UnitCanAttack and not UnitCanAttack("player", "target") then return nil end
        return { guid = Gx.Plain(UnitGUID and UnitGUID("target")), name = Gx.Plain(UnitName and UnitName("target")),
            level = Gx.Plain(UnitLevel and UnitLevel("target")), rank = Gx.Plain(UnitClassification and UnitClassification("target")),
            kind = Gx.Plain(UnitCreatureType and UnitCreatureType("target")) }
    end,
    casting = function()
        -- A hidden (secret) value still means something is being cast.
        return (UnitCastingInfo and UnitCastingInfo("target")) ~= nil or (UnitChannelInfo and UnitChannelInfo("target")) ~= nil
    end,
    player = function()
        local Loc = DufforthTweaksHelperLocale
        local zone = Loc and Loc.ZoneName and Loc.ZoneName() or (GetRealZoneText and GetRealZoneText()) or ""
        local x, y
        if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
            local map = C_Map.GetBestMapForUnit("player")
            local pos = map and C_Map.GetPlayerMapPosition(map, "player")
            if pos and pos.GetXY then
                local px, py = pos:GetXY()
                px, py = Gx.Plain(px), Gx.Plain(py)
                if px and py then x, y = math.floor(px * 1000 + 0.5) / 10, math.floor(py * 1000 + 0.5) / 10 end
            end
        end
        return { level = UnitLevel and UnitLevel("player") or 0, zone = zone, x = x, y = y,
            group = IsInGroup and IsInGroup() or false, class = Gx.ClassToken(), spec = SpecKey() }
    end,
}

local function KillLog()
    local g = Gx.DB()
    g.kills = g.kills or {}
    return g.kills
end

local function Guarded(where, f, ...)
    local ok, err = pcall(f, ...)
    if not ok then
        local g = Gx.DB()
        g.logErrors = g.logErrors or {}
        local key = where .. ": " .. tostring(err)
        g.logErrors[key] = (g.logErrors[key] or 0) + 1
    end
end

local function LogDebug()
    local g = Gx.DB()
    g.logDebug = g.logDebug or {}
    return g.logDebug
end

local killWatcher = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_XP_UPDATE" }) do
    local ok = pcall(killWatcher.RegisterEvent, killWatcher, event)
    if not ok then Guarded("register", error, "unknown event " .. event) end
end
local tickAt = 0
killWatcher:SetScript("OnEvent", function(_, event, msg)
    if event == "PLAYER_LOGIN" then
        Guarded("login", function()
            Gx.DB().logErrors = nil -- only this session's errors
            Gx.DB().logDebug = { session = time and time() or 0, format = COMBATLOG_XPGAIN_FIRSTPERSON or "none" }
            Grind.ApplyTune(DufforthTweaksHelperGrindTune)
        end)
        return
    end
    if not Grind.tracker then
        Grind.tracker = Grind.NewTracker(Grind.game, KillLog(), LogDebug())
        Grind.tracker.lastXP = { Gx.Plain(UnitXP and UnitXP("player")), Gx.Plain(UnitXPMax and UnitXPMax("player")), UnitLevel and UnitLevel("player") }
    end
    local t = Grind.tracker
    if event == "PLAYER_TARGET_CHANGED" then Guarded("target", t.OnTarget, t)
    elseif event == "PLAYER_REGEN_DISABLED" then Guarded("combat", t.OnCombat, t, true)
    elseif event == "PLAYER_REGEN_ENABLED" then Guarded("combat", t.OnCombat, t, false)
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then Guarded("xp", t.OnXP, t, msg)
    elseif event == "PLAYER_XP_UPDATE" then
        Guarded("xpbar", t.OnXPUpdate, t, Gx.Plain(UnitXP and UnitXP("player")), Gx.Plain(UnitXPMax and UnitXPMax("player")),
            UnitLevel and UnitLevel("player"))
    end
end)
killWatcher:SetScript("OnUpdate", function()
    local t = Grind.tracker
    if not t then return end
    if t.pending then Guarded("flush", t.Flush, t) end
    if not t.fightStart then return end
    local now = GetTime and GetTime() or 0
    if now - tickAt < 0.5 then return end
    tickAt = now
    Guarded("tick", t.OnTick, t)
end)

function Grind.KillCount() return #(KillLog()) end
