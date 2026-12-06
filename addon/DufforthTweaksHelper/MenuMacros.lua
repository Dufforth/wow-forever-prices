-- The class tab's macro view: the One-button helper (OneButton.lua), the same view for every class. It shows the
-- class's own rules when it has them (help, the macro, its options) and the generic rule otherwise. Fight logs are
-- in Settings > Logs (the shared gameplay log), for every class.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local Header, Check, Button = K.Header, K.Check, K.Button
local refreshers = K.refreshers

local function BuildOneButton(page)
    local OB = DufforthTweaksHelperOneButton
    local A = DufforthTweaksHelperSpellAdvisor
    local y = -4
    y = Header(page, y, L["One button for every class"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not OB then
        Text(60):SetText(L["|cffff5555The one-button helper didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    local rules = OB.Rules()
    Text(86):SetText(rules.help or "")
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(OB.Status()) end
    local preview = Text(150, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        local r = OB.Rules()
        if r.state and not r.state.lines and not OB.Lockdown() then OB.Update() end
        preview:SetText(r.preview and r.preview() or "")
    end
    y = Check(page, y, L["One-button helper"], L["Keeps the DTH Button macro up to date for this character and shows the next-spell icon. Off: it stops rewriting the macro, so you can edit it yourself, and the icon hides."],
        function() return OB.On() end, function(on) OB.SetOn(on) end)
    y = Check(page, y, L["Show the next spell on the button"], L["The game's own macro icon shows the first spell that matches, not the one the press will cast. This puts the picture of the spell your next press will cast on the DTH Button itself."],
        function() return OB.DB().buttonIcon end, function(on) OB.DB().buttonIcon = on; OB.RefreshButtons() end)
    for _, opt in ipairs(rules.options or {}) do
        y = Check(page, y, opt.label, opt.tip, opt.get, opt.set)
    end
    Button(page, y, L["Put it on my cursor"], L["Builds the DTH Button macro and picks it up so you can drop it on your action bar. Only out of combat."], function() OB.PickUp() end)
    if rules.aoe then
        Button(page, y - 56, L["AoE on cursor"], L["Builds the DTH Button AoE macro and picks it up so you can drop it on your action bar. Only out of combat."], function() OB.PickUp("aoe") end)
    end
    local move = Button(page, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        if A and A.SetUnlocked then A.SetUnlocked(not A.Unlocked()) end
    end, 184, 150)
    refreshers[#refreshers + 1] = function() move:SetText(A and A.Unlocked and A.Unlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], function() OB.Rebuild() end)
end

K.BuildOneButton = BuildOneButton
