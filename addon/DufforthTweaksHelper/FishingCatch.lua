-- Fishing: what you catch, and what the bar, the catch card and the bobber mark say.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local F = DufforthTweaksHelperFishing
local S = F._

-- ---- What you catch ----
local function Prices()
    local market = DufforthTweaksHelper and DufforthTweaksHelper.MarketName and S.Call(DufforthTweaksHelper.MarketName) or ""
    return DufforthTweaksHelperPrices and DufforthTweaksHelperPrices[market] or {}
end

-- What one is worth: the auction house after its 5% cut, else what a vendor pays.
function F.Value(id)
    local ah = Prices()[id]
    if ah and ah > 0 then return math.floor(ah * 0.95) end
    local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local sell = select(11, S.Call(getter, id))
    return tonumber(sell) or 0
end

local recap -- the card that shows what you caught
local lastLoot = 0

local function ItemCount(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    return tonumber(S.Call(get, id)) or 0
end

local function LootList()
    local got = {}
    for i = 1, (S.Call(GetNumLootItems) or 0) do
        local link = S.Call(GetLootSlotLink, i)
        local id = type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
        if id then
            local _, name, count = S.Call(GetLootSlotInfo, i)
            got[#got + 1] = { id = id, name = type(name) == "string" and name or nil, count = tonumber(count) or 1 }
        end
    end
    return got
end

-- A chest (crate, clam...) you fished up and open counts too: loot from an item in your bags, after which one
-- you caught this session is gone from your bags. Its loot and money go to the session.
-- (declared in the shared table: S.chestPending)
function F.OnOtherLoot()
    local s = F.Session(false)
    if not s then return end
    local guid = GetLootSourceInfo and S.Call(GetLootSourceInfo, 1)
    if type(guid) == "string" and not string.find(guid, "^Item%-") then return end
    local counts = {}
    for id in pairs(s.items) do counts[id] = ItemCount(id) end
    S.chestPending = { counts = counts, got = LootList(), money = tonumber(S.Call(GetMoney)) or 0 }
end

function F.CreditChest()
    local p, s = S.chestPending, F.Session(false)
    S.chestPending = nil
    if not p or not s then return false end
    for id, before in pairs(p.counts) do
        if ItemCount(id) < before then
            s.chests = (s.chests or 0) + 1
            s.chestMoney = (s.chestMoney or 0) + math.max(0, (tonumber(S.Call(GetMoney)) or 0) - p.money)
            s.chestItems = s.chestItems or {}
            for _, g in ipairs(p.got) do
                local row = s.chestItems[g.id] or { id = g.id, name = g.name, count = 0 }
                row.count = row.count + g.count
                row.name = g.name or row.name
                s.chestItems[g.id] = row
            end
            return true
        end
    end
    return false
end

function F.OnLoot()
    if not (IsFishingLoot and S.Call(IsFishingLoot)) then return F.OnOtherLoot() end
    if S.Now() - lastLoot < 1 then return end -- LOOT_READY and LOOT_OPENED: once per catch
    lastLoot = S.Now()
    local s = F.Session(true)
    local zone = S.Zone()
    local all = S.DB().caught
    s.catches = s.catches + 1
    s.last = S.Now()
    zone.catches = zone.catches + 1
    local wait = S.channelAt > 0 and S.Now() - S.channelAt or nil
    if wait and wait > 0 and wait <= 30 then s.waits = s.waits + wait; s.waitN = s.waitN + 1 end
    local got = {}
    for i = 1, (S.Call(GetNumLootItems) or 0) do
        local link = S.Call(GetLootSlotLink, i)
        local id = type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
        if id then
            local _, name, count = S.Call(GetLootSlotInfo, i)
            if type(name) ~= "string" then name = nil end
            count = tonumber(count) or 1
            local first = all[id] == nil
            F.Record(s, id, name, count)
            local row = all[id] or { count = 0 }
            row.count = row.count + count
            row.name = name or row.name
            all[id] = row
            zone.items[id] = (zone.items[id] or 0) + count
            got[#got + 1] = { id = id, name = name or row.name or ("item " .. id), count = count, first = first }
        end
    end
    if #got > 0 then
        F.Alert("catch")
        if F.Opt("recap") then F.ShowRecap(got) end
    end
end

function F.OnError(message)
    if type(message) ~= "string" then return end
    if message == ERR_FISH_ESCAPED or message == FISH_ESCAPED then
        local s = F.Session(false)
        if s then s.escapes = s.escapes + 1 end
        S.Zone().escapes = S.Zone().escapes + 1
        F.Alert("escape")
        return
    end
    local p = F.Pattern(SPELL_FAILED_FISHING_TOO_LOW)
    local need = p and tonumber(string.match(message, p))
    if need then S.Zone().need = need end
end

function S.Money(copper)
    copper = math.floor(copper or 0)
    if copper >= 10000 then return string.format(L["%dg %ds"], math.floor(copper / 10000), math.floor(copper % 10000 / 100)) end
    if copper >= 100 then return string.format(L["%ds %dc"], math.floor(copper / 100), copper % 100) end
    return string.format(L["%dc"], copper)
end
F.Money = S.Money

-- ---- What the bar and the panel say ----
local function KeyText()
    local key = S.DB().key
    return key and (GetBindingText and S.Call(GetBindingText, key) or key) or nil
end

function F.StatusText(state, action, reason)
    local key = KeyText()
    local how = key and (F.Opt("doubleClick") and string.format(L["Press %s or double right-click"], key)
        or string.format(L["Press %s"], key))
        or (F.Opt("doubleClick") and L["Double right-click"] or L["Click the fishing bar's icon"])
    if action == "none" then
        if reason == "combat" then return L["|cffff5555In combat: fishing waits until the fight ends.|r"] end
        if reason == "unknown" then return L["Learn Fishing from a fishing trainer first."] end
        if reason == "nopole" then return L["|cffffd100Get a fishing pole: none equipped or in your bags.|r"] end
        if reason == "bagsfull" then return L["|cffffd100Make room for one item in your bags: your off hand goes there.|r"] end
    end
    if action == "hook" then
        if not key then return L["|cff33ff33Right-click the bobber when it splashes.|r"] end
        return "|cff33ff33" .. string.format(L["Press %s"], key) .. L[" to hook the fish when the bobber splashes.|r"]
    end
    if action == "gear" then return how .. L[" to put on your fishing gear."] end
    if action == "lure" then return how .. L[" to put a lure on the pole."] end
    if action == "food" then return how .. L[" to eat your fishing food."] end
    if not key and not F.Opt("doubleClick") then return L["Set a fishing key below, or click the fishing bar's icon."] end
    return how .. L[" to cast."]
end

function S.TitleText(state)
    local skill = F.Skill()
    local text = skill and string.format(L["Fishing %d"], skill) or L["Fishing"]
    if state and state.bonus and state.bonus > 0 then text = text .. string.format(L[" +%d"], state.bonus) end
    local left = F.LureLeft()
    if left then text = text .. string.format(L["   lure %d:%02d"], math.floor(left / 60), math.floor(left % 60)) end
    return text
end

function S.CountText(now)
    local s = F.Session(false)
    if not s then return L["No catches yet this session."] end
    local text = string.format(L["%d catches, %d an hour"], s.catches, math.floor(F.PerHour(s, now) + 0.5))
    if s.escapes > 0 then text = text .. string.format(L[", %d got away"], s.escapes) end
    return text
end

-- ---- On screen: the fishing bar, the catch card, the mark on your bobber ----
-- (declared in the shared table: S.bar)
local function Bar()
    if S.bar or S.InCombat() then return S.bar end
    local db = S.DB()
    S.bar = CreateFrame("Frame", "DufforthTweaksHelperFishingBar", UIParent, "BackdropTemplate")
    S.bar:SetSize(280, 48)
    if S.bar.SetBackdrop then
        S.bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        S.bar:SetBackdropColor(0.05, 0.05, 0.06, 0.92); S.bar:SetBackdropBorderColor(0.25, 0.6, 1, 0.8)
    end
    local p = db.point
    if p then S.bar:SetPoint(p[1], UIParent, p[1], p[2], p[3]) else S.bar:SetPoint("CENTER", UIParent, "CENTER", 260, -120) end
    S.bar:SetMovable(true); S.bar:EnableMouse(true); S.bar:RegisterForDrag("LeftButton"); S.bar:SetClampedToScreen(true)
    S.bar:SetScript("OnDragStart", function(self) if not S.InCombat() and not F.Opt("lock") then self:StartMoving() end end)
    S.bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, _, x, y = self:GetPoint()
        if a then S.DB().point = { a, x, y } end
    end)
    -- The icon is a second secure button with the same action as the key (a click: cast, gear, lure).
    local icon = S.SecureButton("DufforthTweaksHelperFishBarButton", S.bar, false)
    icon:SetSize(36, 36); icon:SetPoint("LEFT", 6, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK"); icon.tex:SetAllPoints()
    icon.tex:SetTexture("Interface\\Icons\\Trade_Fishing")
    icon:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Fishing"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Click: cast, or put on your fishing gear / a lure first."], 1, 1, 1, true)
        GameTooltip:AddLine(L["To hook, use your fishing key or right-click the bobber (a click here can't hook)."], 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(L["Drag the bar to move it. /dth fishing opens the options."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Weapons back at once (out of combat).
    local back = CreateFrame("Button", nil, S.bar, "UIPanelButtonTemplate")
    back:SetSize(64, 18); back:SetPoint("TOPRIGHT", -4, -4); back:SetText(L["Weapons"])
    back:SetScript("OnClick", function() F.GearBack() end)
    back:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Puts your weapons and own gear back on now."], 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    back:SetScript("OnLeave", function() GameTooltip:Hide() end)
    S.bar.back = back
    local function Line(y, font, w)
        local t = S.bar:CreateFontString(nil, "OVERLAY", font)
        t:SetPoint("TOPLEFT", 48, y); t:SetWidth(w or 224); t:SetJustifyH("LEFT")
        if t.SetWordWrap then t:SetWordWrap(false) end
        return t
    end
    S.bar.title = Line(-5, "GameFontNormalSmall", 160)
    S.bar.status = Line(-19, "GameFontHighlightSmall")
    S.bar.count = Line(-33, "GameFontDisableSmall")
    if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
        DufforthTweaksHelper.RegisterMovable({ label = L["Fishing bar"], get = function() return S.bar end,
            enter = function(frame) frame:Show() end, leave = function() F.Refresh() end })
    end
    S.bar:Hide()
    return S.bar
end
F.Bar = Bar

-- The catch card: a few seconds above the bar (or high in the middle), one line per item. The mouse goes through.
function F.ShowRecap(got)
    if not recap then
        recap = CreateFrame("Frame", "DufforthTweaksHelperFishCatch", UIParent, "BackdropTemplate")
        recap:SetSize(280, 20)
        recap:SetFrameStrata("HIGH")
        if recap.EnableMouse then recap:EnableMouse(false) end
        if recap.SetBackdrop then
            recap:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            recap:SetBackdropColor(0.05, 0.05, 0.06, 0.9); recap:SetBackdropBorderColor(1, 0.82, 0, 0.7)
        end
        recap.lines = {}
        for i = 1, 4 do
            local t = recap:CreateFontString(nil, "OVERLAY", i == 1 and "GameFontNormalSmall" or "GameFontHighlightSmall")
            t:SetPoint("TOPLEFT", 8, -5 - (i - 1) * 14); t:SetWidth(264); t:SetJustifyH("LEFT")
            if t.SetWordWrap then t:SetWordWrap(false) end
            recap.lines[i] = t
        end
    end
    local s = F.Session(false)
    recap.lines[1]:SetText(string.format(L["Your catch (%d this session)"], s and s.catches or 1))
    local shown = 1
    for i = 1, 3 do
        local g = got[i]
        if g then
            local worth = F.Value(g.id) * g.count
            local tail = g.first and L["   |cff33ff33First catch!|r"] or (worth > 0 and ("   |cffaaaaaa" .. S.Money(worth) .. "|r") or "")
            recap.lines[i + 1]:SetText(string.format(L["%d x %s"], g.count, g.name) .. tail)
            shown = i + 1
        else
            recap.lines[i + 1]:SetText("")
        end
    end
    recap:SetHeight(10 + shown * 14)
    recap:ClearAllPoints()
    if S.bar and S.bar:IsShown() then recap:SetPoint("BOTTOM", S.bar, "TOP", 0, 6) else recap:SetPoint("TOP", UIParent, "TOP", 0, -160) end
    recap:Show()
    local token = {}
    recap.token = token
    S.After(4, function() if recap.token == token then recap:Hide() end end)
end

-- The mark on your bobber: our round icon above its nameplate (the game gives the bobber one while it's your
-- interact key's target), bobbing gently; the game's own small icon steps aside meanwhile. Nothing to click.
local mark
local function BobberPlate()
    local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
    local plate = get and S.Call(get, "softinteract")
    return type(plate) == "table" and plate or nil
end

local function GameIcon(plate)
    local ok, icon = pcall(function() return plate.UnitFrame and plate.UnitFrame.SoftTargetFrame end)
    if ok and type(icon) == "table" and icon.SetAlpha then return icon end
end

function F.HideMark()
    if mark and mark.gameIcon then pcall(mark.gameIcon.SetAlpha, mark.gameIcon, 1); mark.gameIcon = nil end
    if mark then mark:Hide(); mark.plate = nil end
end

function F.UpdateMark()
    if not (F.Opt("marker") and F.Channeling() and F.BobberReady()) then return F.HideMark() end
    local plate = BobberPlate()
    if not plate then return F.HideMark() end
    if not mark then
        mark = CreateFrame("Frame", "DufforthTweaksHelperFishMark", UIParent)
        mark:SetSize(44, 44); mark.size = 44; mark:SetFrameStrata("LOW")
        if mark.EnableMouse then mark:EnableMouse(false) end
        local tex = mark:CreateTexture(nil, "ARTWORK"); tex:SetAllPoints()
        tex:SetTexture("Interface\\AddOns\\DufforthTweaksHelper\\Media\\GuideIcon")
        -- The same picture added on top of itself: brighter against dark water.
        mark.glow = mark:CreateTexture(nil, "OVERLAY"); mark.glow:SetAllPoints()
        mark.glow:SetTexture("Interface\\AddOns\\DufforthTweaksHelper\\Media\\GuideIcon")
        mark.glow:SetBlendMode("ADD"); mark.glow:SetAlpha(0.6)
        local ag = mark.CreateAnimationGroup and mark:CreateAnimationGroup()
        local up = ag and ag.CreateAnimation and ag:CreateAnimation("Translation")
        if up then
            up:SetOffset(0, 5); up:SetDuration(0.7)
            if ag.SetLooping then ag:SetLooping("BOUNCE") end
            mark.bob = ag
        end
        mark:Hide()
    end
    if mark.plate ~= plate then
        F.HideMark()
        local icon = GameIcon(plate)
        if icon and pcall(icon.SetAlpha, icon, 0) then mark.gameIcon = icon end
        mark:ClearAllPoints()
        if not pcall(mark.SetPoint, mark, "BOTTOM", plate, "TOP", 0, mark.gameIcon and 4 or 20) then return F.HideMark() end
        mark.plate = plate
    end
    if not mark:IsShown() then
        mark:Show()
        if mark.bob and mark.bob.Play then mark.bob:Play() end
    end
end
F.MarkShown = function() return mark ~= nil and mark:IsShown() end

function S.WatchMark()
    local token = {}
    F.markToken = token
    local function Tick()
        if F.markToken ~= token then return end
        F.UpdateMark()
        if F.Channeling() then S.After(0.25, Tick) end
    end
    Tick()
end

-- (declared in the shared table: S.panel) -- the Fishing tab's controls

function F.Refresh()
    local state = F.State()
    local action, value = F.Action(state)
    if not S.InCombat() then
        if not S.armed then S.SetAttributes(action, value) end
        S.SetSideButtons(state)
        F.UpdateBindings(state)
    end
    local status = F.StatusText(state, action, value)
    local b = Bar()
    if b and not S.InCombat() then
        local show = F.Opt("bar") and state.spell and (state.pole or S.modeOn) and true or false
        if DufforthTweaksHelper and DufforthTweaksHelper.EditMode and DufforthTweaksHelper.EditMode() then show = true end
        b:SetShown(show)
        b.title:SetText(S.TitleText(state)); b.status:SetText(status); b.count:SetText(S.CountText(S.Now()))
        b.back:SetShown(S.DB().weapons ~= nil)
    end
    if S.panel then S.panel.Refresh(state, status) end
end
