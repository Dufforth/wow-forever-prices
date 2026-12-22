-- Fishing: the Codex (what bites where), the Fishing tab and the events.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local F = DufforthTweaksHelperFishing
local S = F._

-- ---- The Codex: what bites where (Classic data, FishingData.lua) next to what you caught there ----
local function Codex() return DufforthTweaksHelperFishCodex or { zones = {}, names = {}, chests = {} } end

function F.ItemName(id)
    local name = Codex().names[id]
    if name then return name end
    local row = S.DB().caught[id]
    if row and row.name then return row.name end
    local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local n = S.Call(getter, id)
    return type(n) == "string" and n or ("item " .. id)
end

-- Every zone with a list or with your own catches, by name.
function F.CodexZones()
    local seen, out = {}, {}
    for name in pairs(Codex().zones) do seen[name] = true end
    for name, z in pairs(S.DB().zones) do if next(z.items or {}) then seen[name] = true end end
    for name in pairs(seen) do if name ~= "?" then out[#out + 1] = name end end
    table.sort(out)
    return out
end

-- A zone's rows: { head = text } or { id, pct (Classic, or nil), mine (your catches there) }.
function F.CodexRows(zone)
    local rows, listed = {}, {}
    local z = Codex().zones[zone]
    local mine = (S.DB().zones[zone] or {}).items or {}
    local function List(loot)
        for _, r in ipairs(loot) do
            rows[#rows + 1] = { id = r[1], pct = r[2], mine = mine[r[1]] or 0 }
            listed[r[1]] = true
        end
    end
    if z then
        if z.loot and #z.loot > 0 then List(z.loot) end
        local places = {}
        for place in pairs(z.subs or {}) do places[#places + 1] = place end
        table.sort(places)
        for _, place in ipairs(places) do
            rows[#rows + 1] = { head = place }
            List(z.subs[place])
        end
    end
    local extra = {}
    for id, n in pairs(mine) do if not listed[id] then extra[#extra + 1] = { id = id, mine = n } end end
    if #extra > 0 then
        table.sort(extra, function(a, b) return a.mine > b.mine end)
        rows[#rows + 1] = { head = L["Also caught here (yours)"] }
        for _, r in ipairs(extra) do rows[#rows + 1] = r end
    end
    return rows
end

-- ---- The Fishing tab ----
local PERKS = {
    { "doubleClick", L["Double right-click"], L["A quick right-click on open water, then a second one, casts while a fishing pole is in your hands. A second click held down turns the camera as usual. Right-clicking a person, monster or anything you can loot stays normal."] },
    { "pole", L["Fishing gear"], L["The first press puts on your best fishing pole and any fishing hat, boots, gloves or trinket from your bags (read from their tooltips); the next one casts. Your weapons and own gear go back on 90 seconds after your last cast, after a fight, or with the Weapons button."] },
    { "lure", L["Put on a lure"], L["When the pole has no lure, the press puts on your best lure first (Aquadynamic Fish Attractor, Bright Baubles, Flesh Eating Worm, Nightcrawlers, Shiny Bauble)."] },
    { "food", L["Eat fishing food"], L["When you have no fishing buff, the press eats the best food in your bags that gives Fishing (read from its tooltip) before casting. Sit until you're Well Fed: casting stands you up."] },
    { "loot", L["Auto loot"], L["Turns on the game's auto loot while you fish, and back to your setting afterwards."] },
    { "sound", L["Louder splash"], L["While you fish: sound effects at full volume; music, ambience, voices and the error speech off, so the splash is easy to hear. Your settings come back when you stop (unless you changed one yourself meanwhile). The volumes are in Keys and sound."] },
    { "marker", L["Mark my bobber"], L["A big, bright icon bobs above your own bobber once it has landed, so you know where to watch for the splash."] },
    { "timer", L["Line timer"], L["A bar under the fishing bar counts down how long your line stays out. It doesn't know when a fish bites: watch or listen for the splash."] },
    { "bar", L["Fishing bar"], L["A small bar on screen while a pole is equipped: click its icon to cast, and see your skill and bonus, lure time and catches. Drag it to move it."] },
    { "lock", L["Lock the bar"], L["The fishing bar stays where it is (Move pieces still moves it)."] },
    { "recap", L["Show what I caught"], L["A card for a few seconds after each catch: what it is, how many, and what it's worth (or First catch!)."] },
    { "alertCatch", L["Sound: a catch"], L["A sound with every catch."] },
    { "alertEscape", L["Sound: it got away"], L["A sound when a fish gets away because you were too slow."] },
    { "alertRemind", L["Sound: cast again"], L["A sound when you've had no line out for 20 seconds while you're still fishing."] },
}
local KEY_ROWS = {
    { "key", L["Fishing key"], L["Click, then press the key you want for fishing (with Shift, Ctrl or Alt if you like). The key casts on release, and once the bobber has landed it hooks the fish. It works only while you can fish and never in combat; the key's normal use comes back otherwise. Right-click clears it."] },
    { "jumpKey", L["Jump while fishing"], L["When your fishing key is your jump key (Space), this key jumps while you fish. Shift+Space at first. Right-click clears it."] },
    { "lureKey", L["Lure key"], L["Puts your best lure on the pole, whenever you like (not only when it has none). Right-click clears it."] },
    { "gearKey", L["Gear key"], L["Puts your fishing gear on, or your weapons and own gear back. Right-click clears it."] },
}
local VOLUMES = {
    { "volMaster", L["Game volume"], -1 },
    { "volSFX", L["Sound effects"], 0 },
    { "volMusic", L["Music"], 0 },
    { "volAmbience", L["Ambience"], 0 },
}

function F.KeyLabel(field)
    local key = field == "jumpKey" and F.JumpKey() or S.DB()[field]
    return key and (GetBindingText and S.Call(GetBindingText, key) or key) or nil
end

-- A key row: click, then press a key or a mouse button over the box (the left one cancels, the right one clears).
-- ui = { Text, Tip, refreshers } of the panel.
local function KeyRow(ui, parent, y, row)
    ui.Text(parent, 8, y - 4, "GameFontHighlightSmall", 130):SetText(row[2])
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(150, 22); b:SetPoint("TOPLEFT", 140, y)
    b:RegisterForClicks("AnyUp")
    local capture = CreateFrame("Frame", nil, parent)
    capture:Hide()
    if capture.EnableKeyboard then capture:EnableKeyboard(true) end
    if capture.SetPropagateKeyboardInput then capture:SetPropagateKeyboardInput(false) end
    local function Take(key)
        local name = F.KeyName(key, S.Call(IsAltKeyDown), S.Call(IsControlKeyDown), S.Call(IsShiftKeyDown))
        if not name then return end
        capture:Hide()
        F.SetKey(name, row[1])
    end
    capture:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then self:Hide(); F.Refresh(); return end
        Take(key)
    end)
    b:SetScript("OnClick", function(_, mouse)
        if S.InCombat() then return end
        if mouse == "RightButton" then capture:Hide(); F.SetKey(nil, row[1]); return end
        local waiting = capture:IsShown()
        if mouse ~= "LeftButton" then
            if waiting then Take(F.MouseKey(mouse)) end
        elseif waiting then
            capture:Hide(); F.Refresh()
        else
            capture:Show()
            b:SetText(L["Key or mouse button"])
        end
    end)
    ui.Tip(b, row[3] .. "\n\n" .. L["A middle or side mouse button works too: click this box, then press the button over it. Esc cancels."])
    ui.refreshers[#ui.refreshers + 1] = function()
        if not capture:IsShown() then b:SetText(F.KeyLabel(row[1]) or L["Set a key"]) end
    end
    return b
end

function F.BuildPanel(page, width)
    local refreshers = {}
    local function Tip(owner, text)
        owner:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(text, 1, 1, 1, 1, true); GameTooltip:Show()
        end)
        owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local function Text(parent, x, y, font, w)
        local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
        t:SetPoint("TOPLEFT", x, y); t:SetWidth(w or (width - x - 8)); t:SetJustifyH("LEFT")
        if t.SetWordWrap then t:SetWordWrap(false) end
        return t
    end
    local function Btn(parent, text, w, tip, onClick)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(w, 20); b:SetText(text)
        b:SetScript("OnClick", onClick)
        if tip then Tip(b, tip) end
        return b
    end

    local ui = { Text = Text, Tip = Tip, refreshers = refreshers }

    local title = Text(page, 8, -4, "GameFontNormal")
    local status = Text(page, 8, -22, "GameFontHighlightSmall")

    -- Three views: the switches and counters, the keys and volumes, the Codex.
    local views, viewButtons = {}, {}
    local VIEWS = { { "main", L["Fishing"] }, { "keys", L["Keys and sound"] }, { "codex", L["Codex"] } }
    local function ShowView(name)
        if not views[name] then name = "main" end
        S.DB().view = name
        for key, v in pairs(views) do v:SetShown(key == name) end
        for key, b in pairs(viewButtons) do if b.LockHighlight then if key == name then b:LockHighlight() else b:UnlockHighlight() end end end
        F.Refresh()
    end
    F.ShowView = ShowView
    for i, v in ipairs(VIEWS) do
        local b = Btn(page, v[2], 120, nil, function() ShowView(v[1]) end)
        b:SetPoint("TOPLEFT", 8 + (i - 1) * 124, -40)
        viewButtons[v[1]] = b
        local f = CreateFrame("Frame", nil, page)
        f:SetPoint("TOPLEFT", 0, -66); f:SetPoint("BOTTOMRIGHT", 0, 0)
        f:Hide()
        views[v[1]] = f
    end

    -- ---- Main view ----
    local main = views.main
    KeyRow(ui, main, 0, KEY_ROWS[1])
    local back = Btn(main, L["Weapons back"], 110, L["Puts your weapons and own gear back on now."], function() F.GearBack() end)
    back:SetPoint("TOPRIGHT", -6, 0)
    refreshers[#refreshers + 1] = function() if back.SetEnabled then back:SetEnabled(S.DB().weapons ~= nil) end end
    local colWidth = math.floor((width - 16) / 2)
    for i, perk in ipairs(PERKS) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local box = CreateFrame("CheckButton", nil, main, "UICheckButtonTemplate")
        box:SetSize(22, 22); box:SetPoint("TOPLEFT", 8 + col * colWidth, -26 - row * 22)
        local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", box, "RIGHT", 2, 0); label:SetWidth(colWidth - 30); label:SetJustifyH("LEFT")
        if label.SetWordWrap then label:SetWordWrap(false) end
        label:SetText(perk[2])
        box:SetScript("OnClick", function(self) F.SetOpt(perk[1], self:GetChecked() and true or false) end)
        Tip(box, perk[3])
        refreshers[#refreshers + 1] = function() box:SetChecked(F.Opt(perk[1])) end
    end
    local y = -26 - math.ceil(#PERKS / 2) * 22 - 6
    local session = Text(main, 8, y, "GameFontNormal", width - 130)
    local reset = Btn(main, L["New session"], 110, L["Starts the catch counters again (a cast after 30 minutes away does it too)."], function() F.EndSession() end)
    reset:SetPoint("TOPRIGHT", -6, y + 3)
    local chests = Text(main, 8, y - 18, "GameFontHighlightSmall")
    local here = Text(main, 8, y - 33, "GameFontHighlightSmall")
    y = y - 51
    local lines = {}
    for i = 1, 5 do lines[i] = Text(main, 16, y - (i - 1) * 15, "GameFontHighlightSmall") end
    local allTime = Text(main, 8, y - 5 * 15 - 3, "GameFontDisableSmall")
    local other = Text(main, 8, y - 5 * 15 - 18, "GameFontDisableSmall")

    -- ---- Keys and sound ----
    local keys = views.keys
    for i, row in ipairs(KEY_ROWS) do KeyRow(ui, keys, -(i - 1) * 26, row) end
    Text(keys, 8, -4 * 26 - 6, "GameFontNormal"):SetText(L["Volumes while you fish (Louder splash on)"])
    for i, v in ipairs(VOLUMES) do
        local vy = -4 * 26 - 26 - (i - 1) * 24
        Text(keys, 16, vy - 4, "GameFontHighlightSmall", 140):SetText(v[2])
        local value = Text(keys, 236, vy - 4, "GameFontHighlightSmall", 60)
        value:SetJustifyH("CENTER")
        local minus = Btn(keys, "-", 24, nil, function()
            local cur = F.Num(v[1])
            F.SetNum(v[1], (v[3] < 0 and cur <= 0) and -1 or math.max(v[3], cur - 0.1))
        end)
        minus:SetPoint("TOPLEFT", 206, vy)
        local plus = Btn(keys, "+", 24, nil, function() F.SetNum(v[1], math.min(1, math.max(0, F.Num(v[1]) + 0.1))) end)
        plus:SetPoint("TOPLEFT", 300, vy)
        refreshers[#refreshers + 1] = function()
            local cur = F.Num(v[1])
            value:SetText(cur < 0 and L["Yours"] or string.format(L["%d%%"], math.floor(cur * 100 + 0.5)))
        end
    end

    -- ---- Codex ----
    local codex = views.codex
    local zoneLabel = Text(codex, 40, -4, "GameFontNormal", width - 170)
    zoneLabel:SetJustifyH("CENTER")
    local function Browse(step)
        local list = F.CodexZones()
        if #list == 0 then return end
        local at = 1
        for i, name in ipairs(list) do if name == F.codexZone then at = i end end
        F.codexZone = list[(at - 1 + step) % #list + 1]
        F.Refresh()
    end
    Btn(codex, "<", 26, L["Previous zone"], function() Browse(-1) end):SetPoint("TOPLEFT", 8, 0)
    Btn(codex, ">", 26, L["Next zone"], function() Browse(1) end):SetPoint("TOPRIGHT", -96, 0)
    Btn(codex, L["Here"], 80, L["The zone you're in."], function() F.codexZone = nil; F.Refresh() end):SetPoint("TOPRIGHT", -8, 0)
    local codexRows = {}
    for i = 1, 16 do
        local r = CreateFrame("Button", nil, codex)
        r:SetSize(width - 24, 15); r:SetPoint("TOPLEFT", 12, -26 - (i - 1) * 15)
        r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.label:SetPoint("LEFT", 0, 0); r.label:SetWidth(width - 24); r.label:SetJustifyH("LEFT")
        if r.label.SetWordWrap then r.label:SetWordWrap(false) end
        r:SetScript("OnEnter", function(self)
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.id) else GameTooltip:SetText(F.ItemName(self.id)) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        codexRows[i] = r
    end
    Text(codex, 8, -26 - 16 * 15 - 4, "GameFontDisableSmall"):SetText(L["Chances per catch from Classic data (CMaNGOS); Forever may differ, so your own catches show next to them."])

    S.panel = {}
    function S.panel.Refresh(state, statusText)
        title:SetText(S.TitleText(state))
        status:SetText(statusText)
        for _, r in ipairs(refreshers) do r() end
        -- main
        local s = F.Session(false)
        local rows2, total = F.Rows(s and s.items or {}, F.Value)
        if s then
            local text = S.CountText(S.Now()) .. (total > 0 and string.format(L[", worth %s"], S.Money(total)) or "")
            if s.waitN > 0 then text = text .. string.format(L[", a bite every %d s"], math.floor(s.waits / s.waitN + 0.5)) end
            session:SetText(text)
            local crow, cworth = F.Rows(s.chestItems or {}, F.Value)
            if (s.chests or 0) > 0 then
                chests:SetText(string.format(L["%d chests opened: %s in coins, %d items worth %s"], s.chests, S.Money(s.chestMoney or 0), #crow, S.Money(cworth)))
            else
                chests:SetText("")
            end
        else
            session:SetText(L["No catches yet this session."])
            chests:SetText("")
        end
        local zone, zoneName = S.Zone()
        local ztext = string.format(L["Here (%s): %d casts, %d catches"], zoneName, zone.casts, zone.catches)
        if zone.need then ztext = ztext .. string.format(L[", needs Fishing %d"], zone.need) end
        here:SetText(ztext)
        for i, line in ipairs(lines) do
            local r = rows2[i]
            if r then
                line:SetText(string.format(L["%d x %s"], r.count, r.name) .. (r.value > 0 and ("   |cffaaaaaa" .. S.Money(r.value) .. "|r") or ""))
            elseif i == 1 then
                line:SetText(L["|cffaaaaaaWhat you catch shows here.|r"])
            else
                line:SetText("")
            end
        end
        local count = 0
        for _, row in pairs(S.DB().caught) do count = count + (row.count or 0) end
        allTime:SetText(string.format(L["All time on this account: %d fish and items caught."], count))
        local gaap = C_AddOns and C_AddOns.IsAddOnLoaded and S.Call(C_AddOns.IsAddOnLoaded, "GaapOneKeyFishing")
        other:SetText(gaap and L["|cffffd100Gaap One-Key Fishing is on too: give the two different keys, or turn one off.|r"] or "")
        -- codex
        local cz = F.codexZone or zoneName
        zoneLabel:SetText(cz)
        local list = F.CodexRows(cz)
        for i, r in ipairs(codexRows) do
            local row = list[i]
            r.id = row and row.id
            if not row then
                r.label:SetText(i == 1 and L["|cffaaaaaaNo fish known here yet: fish here, or pick a zone with < and >.|r"] or "")
            elseif row.head then
                r.label:SetText("|cffffd100" .. row.head .. "|r")
            else
                local pct = row.pct and string.format(L["%.1f%%"], row.pct) or "   "
                local mine = row.mine > 0 and string.format(L["   |cff33ff33you: %d|r"], row.mine) or ""
                local worth = F.Value(row.id)
                local chest = Codex().chests[row.id] and L[" (opens)"] or ""
                r.label:SetText(pct .. "  " .. F.ItemName(row.id) .. chest .. mine .. (worth > 0 and ("   |cffaaaaaa" .. S.Money(worth) .. "|r") or ""))
            end
        end
    end
    ShowView(S.DB().view or "main")
end

-- ---- Events (each registered in pcall: an unknown event on this client must not break the rest) ----
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "PLAYER_EQUIPMENT_CHANGED",
    "UNIT_INVENTORY_CHANGED", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED",
    "UI_ERROR_MESSAGE", "PLAYER_SOFT_INTERACT_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do
    pcall(events.RegisterEvent, events, e)
end
F.events = events

function F.OnEvent(event, a1, a2, a3)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Just before the fight locks things: bindings off, bar away, settings back. Nothing during the fight.
        if ClearOverrideBindings then for _, o in pairs(S.owners) do ClearOverrideBindings(o) end end
        S.armed, S.hooking, S.hookToken = false, false, nil
        if S.bar then S.bar:Hide() end
        F.HideMark()
        S.ModeOff()
        return
    end
    if event == "PLAYER_SOFT_INTERACT_CHANGED" or event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        return F.UpdateMark()
    end
    if event == "UI_ERROR_MESSAGE" then return F.OnError(a2) end
    if event == "LOOT_READY" or event == "LOOT_OPENED" then return F.OnLoot() end
    if event == "LOOT_CLOSED" then
        if S.chestPending then S.After(0.5, function() if F.CreditChest() then F.Refresh() end end) end
        return
    end
    if S.InCombat() then return end
    if event == "PLAYER_LOGIN" then
        -- A /reload or crash while fishing: your settings back first.
        local db = S.DB()
        if db.savedCVars then F.RestoreCVars(db.savedCVars, S.CVarGet, S.CVarSet); db.savedCVars = nil end
        if WorldFrame and WorldFrame.HookScript then
            pcall(WorldFrame.HookScript, WorldFrame, "OnMouseDown", function(_, button) pcall(F.WorldMouseDown, button) end)
            pcall(WorldFrame.HookScript, WorldFrame, "OnMouseUp", function(_, button) pcall(F.WorldMouseUp, button) end)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if F.Opt("pole") then F.GearBack() end
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        if a1 ~= "player" or not F.Channeling() then return end
        S.channelAt, S.reminded = S.Now(), 0
        S.Disarm()
        S.Begin()
        S.HookOn()
        S.WatchMark()
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if a1 ~= "player" then return end
        S.stoppedAt = S.Now()
        F.UpdateMark()
        -- The key goes back to casting a moment later: the release of the press that hooked must not cast.
        S.After(0.4, function() if not F.Channeling() then S.HookOff() end end)
    elseif string.find(event, "^UNIT_") and a1 ~= "player" then
        return
    end
    F.Refresh()
end

events:SetScript("OnEvent", function(_, event, a1, a2, a3)
    pcall(F.OnEvent, event, a1, a2, a3) -- a failure here must never spill into chat or other features
end)
