-- Fishing: a thin bar that counts down how long your line stays out. It shows only the cast's own time, which the
-- game gives every addon; it knows nothing about bites (the game doesn't tell, and we don't work around that).

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local F = DufforthTweaksHelperFishing
local S = F._

local ENDING = 5 -- the last seconds are orange

-- When your line started and ends, in seconds; nil when there's no line or the game hides the times.
local function LineTimes()
    if not F.Channeling() then return nil end
    local _, _, _, from, to = S.Call(UnitChannelInfo, "player")
    if issecretvalue and (issecretvalue(from) or issecretvalue(to)) then return nil end
    if type(from) ~= "number" or type(to) ~= "number" or to <= from then return nil end
    return from / 1000, to / 1000
end

local bar
local function Draw(self)
    local left = self.ends - S.Now()
    if left <= 0 then return self:Hide() end
    self:SetValue(left)
    if left <= ENDING then self:SetStatusBarColor(1, 0.55, 0.1) else self:SetStatusBarColor(0.2, 0.75, 1) end
    self.label:SetText(string.format(L["Line out: %d s left"], math.ceil(left)))
end

local function Bar()
    if bar then return bar end
    bar = CreateFrame("StatusBar", "DufforthTweaksHelperFishTimer", UIParent)
    bar:Hide()
    bar:SetSize(280, 14)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    if bar.EnableMouse then bar:EnableMouse(false) end
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(); back:SetColorTexture(0.05, 0.05, 0.06, 0.9)
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.label:SetPoint("CENTER", 0, 0)
    bar:SetScript("OnUpdate", Draw)
    return bar
end

local function Start()
    local from, to = LineTimes()
    if not from or not F.Opt("timer") then
        if bar then bar:Hide() end
        return
    end
    local b = Bar()
    b.ends = to
    b:SetMinMaxValues(0, to - from)
    b:ClearAllPoints()
    -- Under the fishing bar, so it moves with it; without that bar, high in the middle.
    if S.bar and S.bar:IsShown() then b:SetPoint("TOP", S.bar, "BOTTOM", 0, -2) else b:SetPoint("TOP", UIParent, "TOP", 0, -140) end
    Draw(b)
    if b.ends > S.Now() then b:Show() end
end

local events = CreateFrame("Frame")
F.timerEvents = events
for _, e in ipairs({ "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "PLAYER_REGEN_DISABLED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, unit)
    if event ~= "PLAYER_REGEN_DISABLED" and unit ~= "player" then return end
    if event == "UNIT_SPELLCAST_CHANNEL_START" then pcall(Start) elseif bar then bar:Hide() end
end)
