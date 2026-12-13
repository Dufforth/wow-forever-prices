-- Example feature: shows the two kinds of hidden number. Health is always secret, so the game draws it. Critical
-- chance is secret only in a fight, so the last readable number stays on screen and says so.
local _, ns = ...
local L = ns.L
local S = { key = "status", title = L["Status"],
    note = L["Your health and critical chance. The game hides exact health, so the bar is drawn by the game."] }
ns.Status = S

S.LOW = 0.35 -- show "Low health" under this share of full health
local bar, low, crit, curve
local lastCrit

local function DrawHealth()
    local most = ns.Read(UnitHealthMax, "player")
    if most then bar:SetMinMaxValues(0, most) end
    bar:SetValue(ns.Call(UnitHealth, "player") or 0) -- `or` is allowed on a secret; + < == are not
    if curve then low:SetAlpha(ns.Call(UnitHealthPercent, "player", true, curve) or 0) end
end

local function DrawCrit()
    local now = ns.Read(GetCritChance)
    lastCrit = now or lastCrit
    if now then crit:SetText(L["Critical chance: %.1f%%"]:format(now))
    elseif lastCrit then crit:SetText(L["Critical chance: %.1f%% (from before the fight)"]:format(lastCrit))
    else crit:SetText(L["Critical chance: not readable yet"]) end
end

function S.Draw()
    DrawHealth()
    DrawCrit()
end

function S.Build(page)
    bar = CreateFrame("StatusBar", nil, page)
    bar:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    bar:SetSize(220, 14)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.2, 0.8, 0.2)
    low = page:CreateFontString(nil, "OVERLAY", "GameFontRed")
    low:SetPoint("LEFT", bar, "RIGHT", 8, 0)
    low:SetText(L["Low health"])
    low:SetAlpha(0)
    crit = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    crit:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -10)
    curve = ns.BelowCurve(S.LOW)
    S.bar, S.low, S.crit = bar, low, crit
end

local redraw = ns.Once(S.Draw)
local events = ns.Events(redraw, { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "COMBAT_RATING_UPDATE" },
    { UNIT_HEALTH = "player", UNIT_MAXHEALTH = "player" })

function S.Start()
    events.Start()
    S.Draw()
end
S.Stop = events.Stop

ns.Feature(S)
