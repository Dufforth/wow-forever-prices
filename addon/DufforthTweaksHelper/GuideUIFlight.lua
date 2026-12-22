-- Dufforth Tweaks Helper, leveling guide: the question before an automatic flight.
-- Ask before flying (user, 2026-11-15: "make me confirm if i want to fly when you are auto using the fly path"): a
-- Yes/No window on screen; Yes takes the flight (a click, so the game allows it). It is our own window: using the
-- game's shared popups can block the game's own questions later.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local UI = DufforthTweaksHelperGuideUI
local NAME = "DufforthTweaksHelperFlyBox"

local box

local function Build()
    local K = DufforthTweaksHelperMenuKit
    box = CreateFrame("Frame", NAME, UIParent, "BackdropTemplate")
    box:SetSize(300, 92)
    box:SetPoint("TOP", UIParent, "TOP", 0, -140)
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

    box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.text:SetPoint("TOPLEFT", 12, -12); box.text:SetSize(276, 40)

    box.yes = K.Flat(box, YES or L["Yes"], 100, 22)
    box.yes:SetPoint("BOTTOMLEFT", 40, 12)
    box.yes:SetScript("OnClick", function()
        local index = box.index
        box:Hide()
        if index and TakeTaxiNode then TakeTaxiNode(index) end
    end)
    box.no = K.Flat(box, NO or L["No"], 100, 22)
    box.no:SetPoint("BOTTOMRIGHT", -40, 12)
    box.no:SetScript("OnClick", function() box:Hide() end)
    box:SetScript("OnHide", function() box.index = nil end)
end

function UI.OfferFlight(index, name)
    if not DufforthTweaksHelperMenuKit then return end
    if not box then Build() end
    box.text:SetText(string.format(L["Guide: fly to %s?"], name or "?"))
    box.index = index
    box:Show()
end

-- The flight master's window closed: the question no longer applies.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("TAXIMAP_CLOSED")
watcher:SetScript("OnEvent", function() if box then box:Hide() end end)
