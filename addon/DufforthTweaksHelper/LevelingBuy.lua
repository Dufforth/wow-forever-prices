-- Leveling: buying from a vendor. Reading what it sells, the purchases themselves, and the quantity
-- box that Search opens, for any amount (the game's own split box stops at one stack).
-- Nothing is bought without your click on Buy or Enter.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Leveling = DufforthTweaksHelperLeveling
local Lv = Leveling._

local STEP = 0.25 -- seconds between purchases: how many in a row the client takes is not known
local NAME = "DufforthTweaksHelperBuyBox"

function Lv.ReadMerchant()
    local out = {}
    -- Forever: C_MerchantFrame.GetItemInfo(index) -> { price, stackCount, numAvailable, isPurchasable, hasExtendedCost, ... }
    local get = C_MerchantFrame and C_MerchantFrame.GetItemInfo
    if not (GetMerchantNumItems and get) then return out end
    for i = 1, GetMerchantNumItems() or 0 do
        local ok, r = pcall(get, i)
        r = ok and type(r) == "table" and r or {}
        local id = GetMerchantItemID and GetMerchantItemID(i)
        if not id and GetMerchantItemLink then id = tonumber(string.match(GetMerchantItemLink(i) or "", "item:(%d+)")) end
        if id and type(r.price) == "number" and r.price > 0 and r.hasExtendedCost ~= true and r.isPurchasable ~= false and not out[id] then
            out[id] = { index = i, price = r.price, bundle = r.stackCount or 1, available = r.numAvailable or -1 }
        end
    end
    return out
end

local function MaxStack(index)
    return math.max(1, (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or 20)
end

-- Buys the list, stopping when your money runs out. Returns copper spent and whether money ran short.
function Lv.BuyFromMerchant(buys)
    local money = GetMoney and GetMoney() or math.huge
    local spent, short = 0, false
    for _, b in ipairs(buys) do
        local purchases = b.purchases
        if b.price > 0 then purchases = math.min(purchases, math.floor((money - spent) / b.price)) end
        if purchases < b.purchases then short = true end
        if purchases > 0 then
            if b.bundle > 1 then
                for _ = 1, purchases do BuyMerchantItem(b.index) end
            else
                local stack = MaxStack(b.index)
                local left = purchases
                while left > 0 do
                    local n = math.min(left, stack)
                    BuyMerchantItem(b.index, n)
                    left = left - n
                end
            end
            spent = spent + purchases * b.price
        end
    end
    return spent, short
end

-- Lights up an item's slot in the vendor window for a few seconds. The page is only read, never turned: a page
-- number written by an addon can get the vendor window's own buttons blocked. On another page it lights up when
-- you turn to it.
local glow, target, hooked
local function PlaceGlow()
    local per = MERCHANT_ITEMS_PER_PAGE or 10
    local here = target and (MerchantFrame.selectedTab or 1) == 1 and (MerchantFrame.page or 1) == math.ceil(target.index / per)
    local name = here and L["MerchantItem"] .. ((target.index - 1) % per + 1)
    local slot = name and _G[name]
    local button = slot and (slot.ItemButton or _G[name .. "ItemButton"] or slot)
    if not button then
        if glow then glow:Hide() end
        return false
    end
    if not glow then
        glow = CreateFrame("Frame")
        local texture = glow:CreateTexture(nil, "OVERLAY")
        texture:SetTexture("Interface\\Buttons\\CheckButtonHilight"); texture:SetBlendMode("ADD")
        texture:SetAllPoints(glow)
        Lv.vendorGlow = glow
    end
    glow:SetParent(button); glow:ClearAllPoints(); glow:SetAllPoints(button)
    if glow.SetFrameLevel and button.GetFrameLevel then glow:SetFrameLevel((button:GetFrameLevel() or 0) + 5) end
    glow:Show()
    if not target.timed and C_Timer then
        target.timed = true
        local mine = target
        C_Timer.After(5, function() if target == mine then target = nil; glow:Hide() end end)
    end
    return true
end

-- Returns whether it is lit now, and the page it is on.
function Lv.ShowAtVendor(index)
    if not MerchantFrame then return false end
    if not hooked and hooksecurefunc and MerchantFrame_Update then
        hooked = true
        hooksecurefunc("MerchantFrame_Update", function() if target then PlaceGlow() end end)
    end
    target = { index = index }
    return PlaceGlow(), math.ceil(index / (MERCHANT_ITEMS_PER_PAGE or 10))
end

-- ---- How many, and what it costs ----

function Lv.ParseQuantity(text)
    local n = tonumber(string.match(text or "", "^%s*(%d+)%s*$"))
    if n and n > 0 then return n end
end

-- Units of this item your normal bags still take; nil when the game doesn't say.
local function Room(id)
    local free = Lv.FreeSlots()
    if not free then return nil end
    return Leveling.CraftsThatFit(free, Lv.StackSize(id), Lv.BagCount(id), 1)
end

-- What buying `want` of a vendor item gives: whole bundles, cut by stock, money and bag room.
-- Returns units, cost, and what cut it ("stock", "money", "bags" or nil).
function Lv.BuyPlan(m, want, money, room)
    local bundle = math.max(1, m.bundle)
    local purchases, cut = math.ceil(want / bundle), nil
    local function Limit(max, why) if max < purchases then purchases, cut = math.max(0, max), why end end
    if m.available >= 0 then Limit(m.available, "stock") end
    if m.price > 0 then Limit(math.floor(money / m.price), "money") end
    if room then Limit(math.floor(room / bundle), "bags") end
    return purchases * bundle, purchases * m.price, cut
end

-- ---- The box ----

local CUT = {
    stock = L["Only %d of %d: the vendor has no more in stock."],
    money = L["Only %d of %d: you don't have money for more."],
    bags = L["Only %d of %d: your normal bags have no room for more."],
}
local STOPPED = {
    stock = L["The vendor has no more in stock."],
    money = L["You ran out of money."],
    bags = L["Your bags are full."],
}

local box, job

local function Say(info, note)
    box.info:SetText(info or "")
    box.note:SetText(note and ("|cffffd100" .. note .. "|r") or "")
end

local function CanBuy(on)
    box.buy.on = on
    box.buy:SetEnabled(on)
    box.buy:SetAlpha(on and 1 or 0.4)
end

local function Money() return GetMoney and GetMoney() or math.huge end

local function Preview()
    if job then return end
    local m = Lv.ReadMerchant()[box.id]
    local want = Lv.ParseQuantity(box.edit:GetText())
    if not m then CanBuy(false); return Say(L["This vendor doesn't sell it any more."]) end
    if not want then CanBuy(false); return Say(L["Type how many you want (a whole number, 1 or more)."]) end
    local units, cost, cut = Lv.BuyPlan(m, want, Money(), Room(box.id))
    CanBuy(units > 0)
    local text
    if m.bundle > 1 then text = string.format(L["Sold %d at a time: you get %d. Total: %s."], m.bundle, units, Lv.Money(cost))
    else text = string.format(L["You get %d. Total: %s."], units, Lv.Money(cost)) end
    Say(text, cut and string.format(CUT[cut], units, want))
end

local function Status(text)
    Lv.current.status = { at = Lv.Now(), text = "|cffffd100" .. text .. "|r" }
end

-- Ends the running purchase. `why`: "stock", "money", "bags", "closed" (vendor window) or nil when done.
local function Finish(why)
    local done = job
    if not done then return end
    job, Lv.buying = nil, nil
    Lv.busyUntil = Lv.Now() + 2 -- until your bags update
    if why == "closed" or not box.shown then
        local text = why == "closed" and L["Buying stopped because the vendor window closed: bought %d of %d."]
            or L["Stopped buying: bought %d of %d."]
        Status(string.format(text, done.bought, done.total))
    else
        box.edit:SetText("") -- so a second Enter can't buy it again
        box.edit:ClearFocus()
        CanBuy(false)
        if why then
            Say(string.format(L["Stopped: bought %d of %d."], done.bought, done.total), STOPPED[why])
        else
            Say(string.format(L["Bought %d for %s."], done.bought, Lv.Money(done.spent)), done.cut)
            -- The game can refuse a purchase without saying: compare with what reached your bags.
            if C_Timer then
                C_Timer.After(1, function()
                    local got = Lv.BagCount(done.id) - done.had
                    if not job and box.shown and box.id == done.id and got < done.bought then
                        Say(string.format(L["Bought %d for %s."], done.bought, Lv.Money(done.spent)),
                            string.format(L["Only %d reached your bags so far. Click Search again for the rest."], math.max(0, got)))
                    end
                end)
            end
        end
    end
    if Leveling.Refresh then Leveling.Refresh() end
end

-- One purchase (one bundle, or up to one stack), then the next a moment later.
local function Step(mine)
    if job ~= mine then return end
    if MerchantFrame and not MerchantFrame:IsShown() then return Finish("closed") end
    local m = Lv.ReadMerchant()[job.id]
    if not m or m.available == 0 or m.price ~= job.price or m.bundle ~= job.bundle then return Finish("stock") end
    local purchases = math.ceil((job.total - job.bought) / job.bundle)
    local room = Room(job.id)
    if room then purchases = math.min(purchases, math.floor(room / job.bundle)) end
    if purchases < 1 then return Finish("bags") end
    purchases = math.min(purchases, job.bundle > 1 and 1 or MaxStack(m.index))
    if m.available > 0 then purchases = math.min(purchases, m.available) end
    local spent = Lv.BuyFromMerchant({ { index = m.index, purchases = purchases, bundle = job.bundle, price = job.price } })
    if spent <= 0 then return Finish("money") end
    job.spent = job.spent + spent
    job.bought = job.bought + math.floor(spent / job.price + 0.5) * job.bundle
    if job.bought >= job.total then return Finish() end
    Say(string.format(L["Buying: %d of %d..."], job.bought, job.total))
    C_Timer.After(STEP, function() Step(mine) end)
end

local function Buy()
    if job or not box.buy.on then return end
    local m = Lv.ReadMerchant()[box.id]
    local want = Lv.ParseQuantity(box.edit:GetText())
    if not (m and want) then return Preview() end
    local units, _, cut = Lv.BuyPlan(m, want, Money(), Room(box.id))
    if units < 1 then return Preview() end
    job = { id = box.id, price = m.price, bundle = math.max(1, m.bundle), total = units, bought = 0, spent = 0,
        had = Lv.BagCount(box.id), cut = cut and string.format(CUT[cut], units, want) }
    Lv.buying = true
    CanBuy(false)
    Step(job)
    if Leveling.Refresh then Leveling.Refresh() end
end

local function Build()
    local K = DufforthTweaksHelperMenuKit
    box = CreateFrame("Frame", NAME, UIParent, "BackdropTemplate")
    box:SetSize(300, 176)
    if box.SetBackdrop then
        local white = "Interface\\Buttons\\WHITE8x8"
        box:SetBackdrop({ bgFile = white, edgeFile = white, edgeSize = 1 })
        box:SetBackdropColor(0.05, 0.05, 0.06, 0.97); box:SetBackdropBorderColor(0, 0, 0, 1)
    end
    box:SetFrameStrata("DIALOG")
    box:SetToplevel(true)
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    box:Hide()
    if tinsert and UISpecialFrames then tinsert(UISpecialFrames, NAME) end -- Escape closes it

    local function Text(font, x, y, width, height)
        local t = box:CreateFontString(nil, "OVERLAY", font)
        t:SetPoint("TOPLEFT", x, y); t:SetSize(width, height)
        t:SetJustifyH("LEFT"); t:SetJustifyV("TOP")
        return t
    end
    box.title = Text("GameFontNormal", 12, -8, 250, 14)
    if box.title.SetWordWrap then box.title:SetWordWrap(false) end
    Text("GameFontHighlight", 12, -38, 90, 14):SetText(L["How many?"])
    box.info = Text("GameFontHighlightSmall", 12, -64, 276, 48)
    box.note = Text("GameFontHighlightSmall", 12, -118, 276, 48)

    local close = K.Flat(box, "X", 20, 18)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() box:Hide() end)

    local edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
    edit:SetSize(80, 20); edit:SetPoint("TOPLEFT", 112, -35)
    edit:SetAutoFocus(false); edit:SetNumeric(true); edit:SetMaxLetters(5)
    edit:SetScript("OnTextChanged", function(_, byUser) if byUser then Preview() end end)
    edit:SetScript("OnEnterPressed", Buy)
    edit:SetScript("OnEscapePressed", function() box:Hide() end)
    box.edit = edit

    box.buy = K.Flat(box, L["Buy"], 84, 22)
    box.buy:SetPoint("TOPRIGHT", -12, -34)
    box.buy:SetScript("OnClick", Buy)

    box:SetScript("OnHide", function()
        edit:ClearFocus()
        Finish()
    end)
    Lv.buyBox = box
end

-- Search at a vendor: the box for that item, filled in with what you still miss.
function Lv.OpenBuyBox(id, missing)
    if job or not DufforthTweaksHelperMenuKit then return end -- let the running purchase finish
    if not box then Build() end
    box.id = id
    box:ClearAllPoints()
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    box.title:SetText(Lv.ItemName(id))
    box.edit:SetText(missing > 0 and tostring(missing) or "")
    box:Show()
    Preview()
    box.edit:SetFocus()
    box.edit:HighlightText()
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("MERCHANT_CLOSED")
watcher:SetScript("OnEvent", function()
    Finish("closed")
    target = nil
    if glow then glow:Hide() end
    if box then box:Hide() end
end)
