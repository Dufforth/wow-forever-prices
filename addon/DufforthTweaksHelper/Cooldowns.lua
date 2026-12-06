-- Profession cooldowns of every character (user, 2026-11-29: "i need a way to track the profesions cd of my alts like
-- salt shaker drom leatherwworking , transmute cd from alchemy. mooncloth from tailoring"). Saves, per character, when
-- each one is ready again; the Alts tab lists them under the rested table. Durations are always read from the game.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local C = {}
DufforthTweaksHelperCooldowns = C

C.SALT_ITEM = 15846       -- Salt Shaker: the cooldown is on the item
C.MOONCLOTH = 18560
-- Every transmute shares one cooldown (spell ids from LevelingData).
C.TRANSMUTES = { 11479, 11480, 17187, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 25146, 1317279 }
C.MIN = 3600              -- shorter than this is not a daily-style cooldown (global cooldown and the like)

local TRANSMUTE = {}
for _, id in ipairs(C.TRANSMUTES) do TRANSMUTE[id] = true end
local NAMES = { mooncloth = L["Mooncloth"], transmute = L["Transmute"], salt = L["Salt Shaker"] }

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Now() return time and time() or 0 end

function C.Store()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.cooldowns = DufforthTweaksHelperDB.cooldowns or {}
    return DufforthTweaksHelperDB.cooldowns
end

local function Mine()
    local key, name = DufforthTweaksHelperRested.Key()
    local store = C.Store()
    store[key] = store[key] or { list = {} }
    store[key].name = name
    return store[key].list
end

-- `left` seconds to go. `sure`: the profession window said so, so it may also clear a saved wait; a spell or item
-- read of 0 may not (the game does not always report a recipe's cooldown outside the window).
function C.Set(key, left, sure, label)
    local list = Mine()
    local old = list[key]
    left = left or 0
    if left > 0 then
        list[key] = { name = label, readyAt = Now() + math.floor(left), seen = Now() }
    elseif old and (old.readyAt or 0) > 0 and old.told ~= old.readyAt and old.readyAt <= Now() then
        return -- ready, but not told yet: keep it until the notice has been shown
    elseif sure or not old or (old.readyAt or 0) <= Now() then
        list[key] = { name = label, readyAt = 0, seen = Now() }
    end
end

local function KeyOf(id)
    if id == C.MOONCLOTH then return "mooncloth" end
    if TRANSMUTE[id] then return "transmute" end
    return nil
end

C.KeyOf = KeyOf

-- Seconds left on this character's saved cooldown ("transmute", "mooncloth", "salt"); nil when never seen.
function C.Left(key)
    local e = Mine()[key]
    if not e then return nil end
    return math.max(0, (e.readyAt or 0) - Now())
end

-- One recipe seen in the profession window.
local function Seen(found, id, label, left)
    left = Plain(left) or 0
    local key = id and KeyOf(id)
    if not key then
        if left < C.MIN then return end -- any other recipe is only tracked once it shows a long wait
        key = "recipe:" .. tostring(id or label)
    end
    local f = found[key]
    if not f or left > f.left then found[key] = { left = left, label = not NAMES[key] and label or nil } end
end

function C.ScanWindow()
    local found = {}
    local T = C_TradeSkillUI
    if T and T.GetAllRecipeIDs and T.GetRecipeCooldown then
        -- someone else's linked or guild profession is not this character's
        if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then return end
        for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
            local info = T.GetRecipeInfo and T.GetRecipeInfo(id)
            if info and info.learned ~= false then Seen(found, id, info.name, (T.GetRecipeCooldown(id))) end
        end
    end
    if GetNumTradeSkills and GetTradeSkillCooldown then
        for i = 1, (GetNumTradeSkills() or 0) do
            local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
            local id = link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
            local label = GetTradeSkillInfo and GetTradeSkillInfo(i)
            if id then Seen(found, id, label, GetTradeSkillCooldown(i)) end
        end
    end
    for key, f in pairs(found) do C.Set(key, f.left, true, f.label) end
end

-- The game counts a cooldown's start from when the PC booted, in a 32-bit millisecond clock: one begun before the boot
-- comes back this many seconds too high.
local WRAP = 4294967.296

-- Seconds left, 0 when none, nil when the game's numbers make no sense (never guess the full duration).
local function Left(start, duration)
    start, duration = Plain(start), Plain(duration)
    if not start or not duration or duration < C.MIN or not GetTime then return 0 end
    local now = GetTime()
    if start > now + 60 then start = start - WRAP end
    local left = start + duration - now
    if left > duration + 60 then return nil end
    return math.max(0, math.min(duration, left))
end

local function SpellLeft(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(id)
        if not info then return 0 end
        return Left(info.startTime, info.duration)
    end
    if GetSpellCooldown then
        local start, duration = GetSpellCooldown(id)
        return Left(start, duration)
    end
    return 0
end

local function Knows(id)
    return (IsPlayerSpell and IsPlayerSpell(id)) or (IsSpellKnown and IsSpellKnown(id)) or false
end

-- Without the profession window: known recipes' spells and the Salt Shaker in your bags or bank.
function C.ScanCarried()
    if Knows(C.MOONCLOTH) then
        local left = SpellLeft(C.MOONCLOTH)
        if left then C.Set("mooncloth", left) end
    end
    local wait
    for _, id in ipairs(C.TRANSMUTES) do
        if Knows(id) then
            local left = SpellLeft(id)
            if left then wait = math.max(wait or 0, left) end
        end
    end
    if wait then C.Set("transmute", wait) end
    local count = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(C.SALT_ITEM, true)
    if count and count > 0 then
        local get = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown)
        if get then
            local start, duration = get(C.SALT_ITEM)
            local left = Left(start, duration)
            if left then C.Set("salt", left) end
        end
    end
end

-- Every saved cooldown, ready ones first: {char, me, what, left}.
function C.Rows(me, now)
    local rows = {}
    for key, char in pairs(C.Store()) do
        for cd, e in pairs(char.list or {}) do
            local saved = DufforthTweaksHelperDB and DufforthTweaksHelperDB.rested and DufforthTweaksHelperDB.rested.chars
            rows[#rows + 1] = { char = char.name or key, me = key == me, class = char["class"] or (saved and saved[key] and saved[key]["class"]), what = NAMES[cd] or e.name or cd,
                left = math.max(0, (e.readyAt or 0) - now), seen = e.seen }
        end
    end
    table.sort(rows, function(a, b)
        if a.left ~= b.left then return a.left < b.left end
        if a.char ~= b.char then return a.char < b.char end
        return a.what < b.what
    end)
    return rows
end

-- ---- The section under the Alts tab's rested table ----
C.MAX_ROWS = 24
local ROW_H = 18

-- Returns the redraw function: draw(top, bottom) uses the page from y = top down to y = bottom, and says how tall it came out.
function C.BuildSection(page, inner)
    local R = DufforthTweaksHelperRested
    local title = R.Line(page, "GameFontNormal", 12, 0, inner)
    local hint = R.Line(page, "GameFontHighlightSmall", 12, 0, inner)
    if hint.SetWordWrap then hint:SetWordWrap(true) end
    local cols = { { key = "class", min = 18, j = "LEFT", title = "" },
        { key = "char", min = 80, j = "LEFT", title = L["Character"] },
        { key = "what", min = 80, j = "LEFT", title = L["Cooldown"] },
        { key = "wait", min = 52, j = "RIGHT", title = L["Ready in"] } }
    local heads = {}
    for _, c in ipairs(cols) do heads[c.key] = R.Line(page, "GameFontDisableSmall", 12, 0, c.min, c.j) end
    local rows = {}
    for k = 1, C.MAX_ROWS do
        local r = CreateFrame("Button", nil, page)
        r:SetSize(inner + 4, ROW_H - 2)
        r.band = r:CreateTexture(nil, "BACKGROUND"); r.band:SetAllPoints()
        r.classIcon = r:CreateTexture(nil, "OVERLAY"); r.classIcon:SetSize(16, 16); r.classIcon:SetPoint("TOPLEFT", 4, -1)
        r.cells = {}
        for _, c in ipairs(cols) do r.cells[c.key] = R.Line(r, "GameFontHighlight", 4, -2, c.min, c.j) end
        r:SetScript("OnEnter", function(self) R.Tip(self, rawget(self, "tip")) end)
        r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        r:Hide()
        rows[k] = r
    end

    return function(top, bottom)
        local list = C.Rows(R.Key(), Now())
        local fit = math.max(0, math.min(C.MAX_ROWS, math.floor((top - bottom - 36) / ROW_H)))
        local shown = math.min(#list, fit)
        local ready = 0
        for _, row in ipairs(list) do if row.left <= 0 then ready = ready + 1 end end
        title:SetPoint("TOPLEFT", 12, top)
        if #list == 0 then
            title:SetText(L["Profession cooldowns"])
        elseif shown < #list then
            title:SetText(string.format(L["Profession cooldowns: %d ready (%d of %d shown)"], ready, shown, #list))
        else
            title:SetText(string.format(L["Profession cooldowns: %d ready"], ready))
        end
        hint:SetPoint("TOPLEFT", 12, top - 18)
        hint:SetText(#list == 0
            and L["None saved yet. On each character, open Alchemy or Tailoring once, or just log in with the Salt Shaker."] or "")

        local widths, cells = {}, {}
        for _, c in ipairs(cols) do
            heads[c.key]:SetText(shown > 0 and c.title or "")
            widths[c.key] = R.TextWidth(heads[c.key])
        end
        for k = 1, shown do
            local row = list[k]
            local state = row.left <= 0 and "good" or row.left <= R.SOON_SECONDS and "soon" or "low"
            cells[k] = { class = "", char = row.char, what = row.what,
                wait = R.Paint(state, row.left <= 0 and L["Ready"] or R.Clock(row.left)) }
            for _, c in ipairs(cols) do
                local fs = rows[k].cells[c.key]
                fs:SetText(cells[k][c.key])
                widths[c.key] = math.max(widths[c.key], R.TextWidth(fs))
            end
        end
        local tableW = R.Fit(cols, widths, inner)
        for _, c in ipairs(cols) do
            heads[c.key]:SetPoint("TOPLEFT", c.x, top - 18); heads[c.key]:SetWidth(c.w)
        end
        for k = 1, C.MAX_ROWS do
            local r, row = rows[k], list[k]
            if k <= shown then
                r:SetPoint("TOPLEFT", 8, top - 34 - (k - 1) * ROW_H); r:SetSize(tableW + 8, ROW_H - 2)
                for _, c in ipairs(cols) do
                    r.cells[c.key]:SetPoint("TOPLEFT", c.x - 8, -2); r.cells[c.key]:SetWidth(c.w)
                end
                R.SetClassIcon(r.classIcon, row.class)
                if row.me then r.band:SetColorTexture(0.30, 0.55, 0.90, 0.14)
                else r.band:SetColorTexture(1, 1, 1, k % 2 == 0 and 0.03 or 0) end
                local lines = { row.char .. ": " .. row.what }
                lines[#lines + 1] = row.left <= 0 and L["Ready now: log in and use it."]
                    or string.format(L["Ready in %s"], R.Duration(row.left))
                if row.seen then lines[#lines + 1] = string.format(L["Last checked %s ago."], R.Duration(math.max(0, Now() - row.seen))) end
                r.tip = table.concat(lines, "\n")
                r:Show()
            else
                r:Hide()
            end
        end
        return shown > 0 and (34 + shown * ROW_H) or 58
    end
end

-- ---- On-screen notice when a cooldown is ready (user, 2026-12-01: "why im not recieving a notification for the cd
-- ready on the alts"). On screen, never in chat. Only while you play: the game runs no addon while you are logged out.
-- Each ready cooldown is told once (`told` keeps the readyAt it was told for).
function C.Pending(now)
    local list = {}
    for _, char in pairs(C.Store()) do
        for cd, e in pairs(char.list or {}) do
            if (e.readyAt or 0) > 0 and e.readyAt <= now and e.told ~= e.readyAt then
                list[#list + 1] = { char = char.name or "?", what = NAMES[cd] or e.name or cd, key = cd, entry = e }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.char ~= b.char then return a.char < b.char end
        return a.what < b.what
    end)
    return list
end

-- The notice: a green-framed card with one line per ready cooldown, its own icon, the character in white and the
-- cooldown in gold (user, 2026-12-01: "i cannot read anything and looks generic same as spells").
local notice
local NOTICE_W, LINE_H, MAX_LINES = 400, 24, 5
local ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Note_01"

local function IconFor(key)
    local tex
    if key == "mooncloth" and GetSpellTexture then tex = GetSpellTexture(C.MOONCLOTH)
    elseif key == "transmute" and GetSpellTexture then tex = GetSpellTexture(C.TRANSMUTES[3])
    elseif key == "salt" then
        tex = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(C.SALT_ITEM)) or (GetItemIcon and GetItemIcon(C.SALT_ITEM))
    end
    return tex or ICON_FALLBACK
end

local function Notice()
    if notice then return notice end
    local f = CreateFrame("Button", "DufforthTweaksHelperCooldownNotice", UIParent, "BackdropTemplate")
    f:SetSize(NOTICE_W, 80)
    f:SetPoint("TOP", UIParent, "TOP", 0, -190)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
        f:SetBackdropColor(0.04, 0.07, 0.05, 0.95); f:SetBackdropBorderColor(0.25, 0.82, 0.32, 1)
    end
    f:SetFrameStrata("HIGH")
    f:SetMovable(true); f:SetClampedToScreen(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        DufforthTweaksHelperDB.cooldownNoticePoint = { point, relative, x, y }
    end)
    local saved = DufforthTweaksHelperDB and DufforthTweaksHelperDB.cooldownNoticePoint
    if saved then f:ClearAllPoints(); f:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4]) end
    f.head = f:CreateTexture(nil, "BORDER"); f.head:SetPoint("TOPLEFT", 2, -2); f.head:SetPoint("TOPRIGHT", -2, -2)
    f.head:SetHeight(28); f.head:SetColorTexture(0.25, 0.82, 0.32, 0.22)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); f.title:SetPoint("TOPLEFT", 12, -8)
    f.title:SetPoint("RIGHT", -34, 0); f.title:SetJustifyH("LEFT")
    f.lines = {}
    for k = 1, MAX_LINES + 1 do
        local line = {}
        line.icon = f:CreateTexture(nil, "ARTWORK"); line.icon:SetSize(20, 20)
        line.char = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); line.char:SetWidth(200); line.char:SetJustifyH("LEFT")
        line.what = f:CreateFontString(nil, "OVERLAY", "GameFontNormal"); line.what:SetWidth(130); line.what:SetJustifyH("LEFT")
        for _, t in ipairs({ line.char, line.what }) do if t.SetWordWrap then t:SetWordWrap(false) end end
        f.lines[k] = line
    end
    f.foot = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); f.foot:SetJustifyH("LEFT")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetSize(24, 24); f.close:SetPoint("TOPRIGHT", 0, 0)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f:SetScript("OnClick", function()
        f:Hide()
        if DufforthTweaksHelperMenu_Toggle then DufforthTweaksHelperMenu_Toggle("alts") end
    end)
    f:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(self.full or "", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f:Hide()
    notice = f
    return f
end

-- `list`: {char, what, key}. Up to MAX_LINES lines, then "+N more".
function C.ShowNotice(list)
    local f = Notice()
    f.title:SetText(#list == 1 and L["Profession cooldown ready"]
        or string.format(L["%d profession cooldowns ready"], #list))
    local shown = math.min(#list, MAX_LINES)
    local full = {}
    for k = 1, MAX_LINES + 1 do
        local line, item = f.lines[k], list[k]
        local y = -40 - (k - 1) * LINE_H
        if k <= shown then
            line.icon:SetTexture(IconFor(item.key)); line.icon:SetPoint("TOPLEFT", 12, y)
            line.char:SetPoint("TOPLEFT", 38, y - 3); line.what:SetPoint("TOPLEFT", 244, y - 3)
            line.char:SetText(item.char); line.what:SetText(item.what)
            line.icon:Show(); line.char:Show(); line.what:Show()
        elseif k == shown + 1 and #list > shown then
            line.icon:Hide()
            line.char:SetPoint("TOPLEFT", 38, y - 3); line.what:SetPoint("TOPLEFT", 244, y - 3)
            line.char:SetText(string.format(L["+ %d more, see the Alts tab"], #list - shown)); line.what:SetText("")
            line.char:Show(); line.what:Show()
        else
            line.icon:Hide(); line.char:SetText(""); line.what:SetText("")
        end
    end
    for _, item in ipairs(list) do full[#full + 1] = item.char .. ": " .. item.what end
    local rows = shown + (#list > shown and 1 or 0)
    f.foot:SetPoint("TOPLEFT", 12, -40 - rows * LINE_H - 2)
    f.foot:SetText(L["Click to open the Alts tab. Drag to move."])
    f:SetHeight(40 + rows * LINE_H + 22)
    f.full = table.concat(full, "\n")
    f.shown = { count = #list, lines = shown }
    f:Show()
    if C_Timer and C_Timer.After then
        C_Timer.After(30, function() if f:IsShown() and not (f.IsMouseOver and f:IsMouseOver()) then f:Hide() end end)
    end
end

if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Cooldown notice"], get = Notice,
        enter = function() C.ShowNotice({ { char = L["Your character"], what = L["Transmute"], key = "transmute" },
            { char = L["Your character"], what = L["Mooncloth"], key = "mooncloth" } }) end,
        leave = function(f) f:Hide() end })
end

-- Tells about the cooldowns that became ready since the last time.
function C.Check()
    local S = DufforthTweaksHelperSettings
    if S and not S.On("cooldownAlerts") then return end -- Settings switch: no on-screen notice
    local list = C.Pending(Now())
    if #list == 0 then return end
    for _, item in ipairs(list) do item.entry.told = item.entry.readyAt end
    C.ShowNotice(list)
end

function C.OnEvent(_, event, unit)
    if not DufforthTweaksHelperRested then return end
    if DufforthTweaksHelperDB then DufforthTweaksHelperDB.cooldownProbe, DufforthTweaksHelperDB.cooldownRaw = nil, nil end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE" then
        pcall(C.ScanWindow)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit ~= "player" or not (C_Timer and C_Timer.After) then return end
        -- the cooldown starts just after the cast
        C_Timer.After(1, function() pcall(C.ScanCarried) end) -- the window sends its own update
    else
        pcall(C.ScanCarried)
        if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then
            C_Timer.After(8, function() pcall(C.Check) end)
            if C_Timer.NewTicker and not C.ticker then C.ticker = C_Timer.NewTicker(30, function() pcall(C.Check) end) end
        end
    end
end

if CreateFrame then
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE",
        "TRADE_SKILL_LIST_UPDATE", "UNIT_SPELLCAST_SUCCEEDED" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", C.OnEvent)
end
