-- The class tab's macro view: the One-button helper (OneButton.lua), the same view for every class. It shows the
-- class's own rules when it has them (help, the macro, its options) and the generic rule otherwise. Fight logs are
-- in Settings > Logs (the shared gameplay log), for every class.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local Header, Check, Button = K.Header, K.Check, K.Button
local refreshers = K.refreshers

local LINE_H = 12

-- The macro under the controls: one row per line, as many as fit the page, the mouse wheel for the rest and the
-- whole line on hover. It never runs under the checkboxes or out of the window (user, 2026-12-12).
local function PreviewList(page, above, source)
    local box = CreateFrame("Frame", nil, page)
    box:SetPoint("TOP", above, "BOTTOM", 0, -6)
    box:SetPoint("LEFT", page, "LEFT", 12, 0); box:SetPoint("RIGHT", page, "RIGHT", -12, 0)
    box:SetPoint("BOTTOM", page, "BOTTOM", 0, 2)
    local rows, lines, offset = {}, {}, 0
    local function Draw()
        local height = tonumber((box:GetHeight())) or 0
        local fit = height > 0 and math.floor(height / LINE_H) or 12
        offset = math.max(0, math.min(offset, #lines - fit))
        for i = 1, math.max(fit, #rows) do
            local row = rows[i]
            if not row and i <= fit then
                row = CreateFrame("Button", nil, box)
                row:SetHeight(LINE_H)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * LINE_H); row:SetPoint("TOPRIGHT", 0, -(i - 1) * LINE_H)
                row.fs = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                row.fs:SetPoint("TOPLEFT", 0, -1); row.fs:SetPoint("TOPRIGHT", 0, -1); row.fs:SetJustifyH("LEFT")
                if row.fs.SetWordWrap then row.fs:SetWordWrap(false) end
                row:SetScript("OnEnter", function(self)
                    if not self.full then return end
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:SetText(self.full, 1, 1, 1, 1, true)
                    if self.more then GameTooltip:AddLine(L["Mouse wheel: the rest of the macro."], 0.5, 0.8, 1, true) end
                    GameTooltip:Show()
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
                rows[i] = row
            end
            local line = i <= fit and lines[i + offset] or nil
            row.full, row.more = line, #lines > fit
            row.fs:SetText(line or "")
            row:SetShown(line ~= nil)
        end
    end
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3; Draw() end)
    refreshers[#refreshers + 1] = function()
        lines = {}
        for line in (source() .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
        if #lines == 1 and lines[1] == "" then lines = {} end
        Draw()
    end
end

local function BuildOneButton(page)
    local OB = DufforthTweaksHelperOneButton
    local A = DufforthTweaksHelperSpellAdvisor
    local top = Header(page, -4, L["One button for every class"])
    local function Text(above, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        if above then text:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -6) else text:SetPoint("TOPLEFT", 12, top) end
        text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        return text
    end
    if not OB then
        Text():SetText(L["|cffff5555The one-button helper didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    local rules = OB.Rules()
    local help = Text()
    help:SetText(rules.help or "")
    local status = Text(help)
    refreshers[#refreshers + 1] = function() status:SetText(OB.Status()) end
    local controls = CreateFrame("Frame", nil, page)
    controls:SetPoint("TOP", status, "BOTTOM", 0, -6)
    controls:SetPoint("LEFT", page, "LEFT", 0, 0); controls:SetPoint("RIGHT", page, "RIGHT", 0, 0)
    local y = 0
    y = Check(controls, y, L["One-button helper"], L["Keeps the DTH Button macro up to date for this character and shows the next-spell icon. Off: it stops rewriting the macro, so you can edit it yourself, and the icon hides."],
        function() return OB.On() end, function(on) OB.SetOn(on) end)
    y = Check(controls, y, L["Show the next spell on the button"], L["The game's own macro icon shows the first spell that matches, not the one the press will cast. This puts the picture of the spell your next press will cast on the DTH Button itself."],
        function() return OB.DB().buttonIcon end, function(on) OB.DB().buttonIcon = on; OB.RefreshButtons() end)
    for _, opt in ipairs(rules.options or {}) do
        y = Check(controls, y, opt.label, opt.tip, opt.get, opt.set)
    end
    Button(controls, y, L["Put it on my cursor"], L["Builds the DTH Button macro and picks it up so you can drop it on your action bar. Only out of combat."], function() OB.PickUp() end, 14, 180)
    local move = Button(controls, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        if A and A.SetUnlocked then A.SetUnlocked(not A.Unlocked()) end
    end, 200, 180)
    refreshers[#refreshers + 1] = function() move:SetText(A and A.Unlocked and A.Unlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(controls, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], function() OB.Rebuild() end, 14, 180)
    if rules.aoe then
        Button(controls, y - 28, L["AoE on cursor"], L["Builds the DTH Button AoE macro and picks it up so you can drop it on your action bar. Only out of combat."], function() OB.PickUp("aoe") end, 200, 180)
    end
    controls:SetHeight(-y + 50)
    PreviewList(page, controls, function()
        local r = OB.Rules()
        if r.state and not r.state.lines and not OB.Lockdown() then OB.Update() end
        return r.preview and r.preview() or ""
    end)
end

K.BuildOneButton = BuildOneButton
