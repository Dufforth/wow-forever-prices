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

-- `left` seconds to go. `sure`: the profession window said so, so it may also end a saved wait; a spell or item
-- read of 0 may not (the game does not always report a recipe's cooldown outside the window).
function C.Set(key, left, sure, label)
    local list = Mine()
    local old = list[key]
    left = left or 0
    if left > 0 then
        list[key] = { name = label, spell = old and old.spell, readyAt = Now() + math.floor(left), seen = Now() }
    elseif not old then
        list[key] = { name = label, readyAt = 0, seen = Now() }
    elseif (old.readyAt or 0) <= Now() then
        old.name, old.seen = label or old.name, Now() -- still ready: keep since when
        if sure then old.used = nil end
    elseif sure then
        old.readyAt, old.seen = Now(), Now()
    end
end

local function KeyOf(id)
    if id == C.MOONCLOTH then return "mooncloth" end
    if TRANSMUTE[id] then return "transmute" end
    return nil
end

C.KeyOf = KeyOf

-- `spell`: the transmute just cast. `known`: the transmutes this character has; only a single one names the entry.
local function Remember(spell, known)
    local e = Mine().transmute
    if not e then return end
    if spell then e.spell = spell elseif known and #known == 1 and not e.spell then e.spell = known[1] end
end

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
    local found, known = {}, {}
    local T = C_TradeSkillUI
    if T and T.GetAllRecipeIDs and T.GetRecipeCooldown then
        -- someone else's linked or guild profession is not this character's
        if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then return end
        for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
            local info = T.GetRecipeInfo and T.GetRecipeInfo(id)
            if info and info.learned ~= false then
                if TRANSMUTE[id] then known[#known + 1] = id end
                Seen(found, id, info.name, (T.GetRecipeCooldown(id)))
            end
        end
    end
    if GetNumTradeSkills and GetTradeSkillCooldown then
        for i = 1, (GetNumTradeSkills() or 0) do
            local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
            local id = link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
            local label = GetTradeSkillInfo and GetTradeSkillInfo(i)
            if id then
                if TRANSMUTE[id] then known[#known + 1] = id end
                Seen(found, id, label, GetTradeSkillCooldown(i))
            end
        end
    end
    for key, f in pairs(found) do C.Set(key, f.left, true, f.label) end
    Remember(nil, known)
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
-- A profession dropped or the Salt Shaker gone: its saved cooldown goes too (user, 2026-12-20: "i change profesion
-- with druid i dont have salt shaker anymore"). Only when the game can tell; never on a guess.
function C.ScanCarried()
    local canTell = IsPlayerSpell or IsSpellKnown
    local mine = Mine()
    if Knows(C.MOONCLOTH) then
        local left = SpellLeft(C.MOONCLOTH)
        if left then C.Set("mooncloth", left) end
    elseif canTell then
        mine.mooncloth = nil
    end
    local wait, known = nil, {}
    for _, id in ipairs(C.TRANSMUTES) do
        if Knows(id) then
            known[#known + 1] = id
            local left = SpellLeft(id)
            if left then wait = math.max(wait or 0, left) end
        end
    end
    if wait then C.Set("transmute", wait) end
    if canTell and #known == 0 then mine.transmute = nil end
    Remember(nil, known)
    local count = Plain(C_Item and C_Item.GetItemCount and C_Item.GetItemCount(C.SALT_ITEM, true))
    -- the profession list decides, not the item: a shaker kept in the bags after dropping Leatherworking is no
    -- cooldown (user, 2026-12-20: "I DONT HAVE THAT PROFESION ANYMORE"). An empty list may be the game not ready yet.
    local profs = DufforthTweaksHelper and DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions()
    local has = profs and next(profs) and profs
    if has and not has.Leatherworking then count = 0 end
    if has and not has.Alchemy then mine.transmute = nil end
    if has and not has.Tailoring then mine.mooncloth = nil end
    if count == 0 then mine.salt = nil end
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
            rows[#rows + 1] = { guid = key, label = C.Label(cd, e), char = char.name or key, me = key == me, key = cd, spell = e.spell, class = char["class"] or (saved and saved[key] and saved[key]["class"]), what = NAMES[cd] or e.name or cd,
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

-- The LevelingData row of a recipe: {spell, profession, ..., [6] product, [9] name}.
local function Recipe(spell)
    if not spell then return nil end
    for _, r in ipairs(DufforthTweaksHelperLevelRecipes or {}) do
        if r[1] == spell then return r end
    end
end

local function SpellOf(key, spell)
    if key == "mooncloth" then return C.MOONCLOTH end
    if key == "transmute" then return spell end
    return tonumber(key and key:match("^recipe:(%d+)$"))
end

-- ---- Craft / Search / Use beside "Ready in" (user, 2026-12-07: "add a buttom that craft or use the cd ... craft or
-- search if i dont have the mats"). Only for the logged-in character. Nothing is ever bought.
C.DEEPROCK_SALT = 8150 -- what the Salt Shaker refines (unverified: not read from the game)
local ARCANITE = 17187
local ACT_W = 60
local windowOpen = false

local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    return (get and Plain(get(id))) or 0
end

local function ItemName(id)
    local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name or ("item " .. id)
end

-- The recipe a row would cast: the one remembered, else Arcanite or the first transmute known.
local function CastOf(row)
    if row.key ~= "transmute" then return SpellOf(row.key, row.spell) end
    if row.spell then return row.spell end
    if Knows(ARCANITE) then return ARCANITE end
    for _, id in ipairs(C.TRANSMUTES) do if Knows(id) then return id end end
end

-- nil, or { kind = "craft" | "search" | "use", spell, name, mats = { {id, have, need} }, missing = id, note }.
-- kind is nil when there are materials to list but nothing to click.
function C.Action(row)
    if not row.me or row.left > 0 then return nil end
    local a, list = { title = C.Label(row.key, { spell = row.spell }) }, nil
    if row.key == "salt" then
        a.kind, list = "use", { C.DEEPROCK_SALT, 1 }
    else
        a.spell = CastOf(row)
        local r = Recipe(a.spell)
        if not r then return nil end
        a.kind, a.name, list = "craft", C.Label(row.key, { spell = a.spell, name = r[9] }), r[12]
        a.title = a.name
    end
    a.mats = {}
    for i = 1, #list, 2 do
        local m = { id = list[i], need = list[i + 1], have = Count(list[i]) }
        a.mats[#a.mats + 1] = m
        if m.have < m.need then a.missing = a.missing or m.id end
    end
    if a.missing then
        a.kind = "search"
    elseif a.kind == "use" and Count(C.SALT_ITEM) < 1 then
        a.kind, a.note = nil, L["The Salt Shaker is not in your bags."]
    end
    return a
end

-- One hover row per material: "Thorium Bar   0/1", red while short (user, 2026-12-20: hovers as labelled lines).
local function MatLines(a, lines, title)
    local R = DufforthTweaksHelperRested
    if a.name and a.name ~= title then -- nothing repeated: the title often is the recipe already
        lines[#lines + 1] = R.TipRow(L["Makes"], a.name) end
    for _, m in ipairs(a.mats) do
        lines[#lines + 1] = R.TipRow(ItemName(m.id), R.Paint(m.have >= m.need and "good" or "full",
            string.format("%d/%d", m.have, m.need)))
    end
    if a.note then lines[#lines + 1] = R.TipNote(a.note) end
end

local function Say(text)
    if UIErrorsFrame and text then UIErrorsFrame:AddMessage(text, 1, 0.82, 0) end -- on screen, never in chat
end

local function AuctionHouseOpen()
    local f = AuctionHouseFrame or AuctionFrame
    return f and f.IsShown and f:IsShown() or false
end

-- Every missing material of an action: { {id, name, count} }; nil while the game is still loading a name.
local function Missing(a)
    local out = {}
    for _, m in ipairs(a.mats) do
        if m.have < m.need then
            local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(m.id)) or (GetItemInfo and GetItemInfo(m.id))
            if not name then
                ItemName(m.id) -- asks the game to load it
                return nil
            end
            out[#out + 1] = { id = m.id, name = name, count = m.need - m.have }
        end
    end
    return out
end

local function Auctionator1()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.CreateShoppingList and api.ConvertToSearchString and api or nil
end

-- Puts every missing material in an Auctionator shopping list and, at the auction house, searches them all.
local function ShoppingList(a, missing)
    local api = Auctionator1()
    if not api then return false end
    return (pcall(function()
        local caller, terms, strings = "DufforthTweaksHelper", {}, {}
        for i, m in ipairs(missing) do
            terms[i] = { searchString = m.name, isExact = true, quantity = m.count, categoryKey = "" }
            strings[i] = api.ConvertToSearchString(caller, terms[i])
        end
        api.CreateShoppingList(caller, "DTH " .. a.title, strings)
        if AuctionHouseOpen() and api.MultiSearchAdvanced then api.MultiSearchAdvanced(caller, terms) end
    end))
end

-- The game's own name search, so the search box and the results always match.
local function SearchName(name)
    local f = AuctionHouseFrame
    local bar = f and f.SearchBar
    if bar and bar.StartSearch then
        if f.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
            pcall(f.SetDisplayMode, f, AuctionHouseFrameDisplayMode.Buy)
        end
        if bar.SetSearchText then bar:SetSearchText(name) else bar.SearchBox:SetText(name) end
        bar:StartSearch()
        return true
    end
    if BrowseName and AuctionFrameBrowse_Search then
        BrowseName:SetText(name)
        AuctionFrameBrowse_Search()
        return true
    end
    return false
end

local step = {} -- per cooldown: which missing material the next click searches (this session)

local function StepOf(a, count)
    return ((step[a.title] or 0) % math.max(1, count)) + 1
end

local function Search(a)
    local missing = Missing(a)
    if not missing then return Say(L["The game is still loading this item. Click Search again in a moment."]) end
    if ShoppingList(a, missing) then
        if not AuctionHouseOpen() then Say(string.format(L["Saved Auctionator shopping list: %s"], "DTH " .. a.title)) end
        return
    end
    if not AuctionHouseOpen() then return Say(L["Open the auction house, then click Search."]) end
    local i = StepOf(a, #missing)
    if SearchName(missing[i].name) then step[a.title] = i
    else Say(L["Couldn't reach the auction house search. Search for "] .. missing[i].name .. L[" by hand."]) end
end

local function SearchText(a)
    local count = 0
    for _, m in ipairs(a.mats) do if m.have < m.need then count = count + 1 end end
    if count < 2 or Auctionator1() then return L["Search"] end
    return string.format("%s %d/%d", L["Search"], StepOf(a, count), count)
end

-- The click on Craft or Search ("use" is the secure button's own).
function C.Click(a)
    if not a or (InCombatLockdown and InCombatLockdown()) then return end
    local Lv = DufforthTweaksHelperLeveling
    if a.kind == "search" then
        Search(a)
    elseif a.kind == "craft" then
        local found = windowOpen and Lv and Lv._ and Lv._.FindOpenRecipe and Lv._.FindOpenRecipe(a.spell, a.name)
        if not found then return Say(string.format(L["Open the profession window, then click Craft: %s"], a.name)) end
        found.craft(1)
    end
end

-- Using an item needs a secure button. It sits on UIParent at the row's spot, never anchored to our window: that
-- would protect the whole window and stop it closing in combat.
local use, useAt
local function PlaceUse()
    if not use or (InCombatLockdown and InCombatLockdown()) then return end
    local x, y = nil, nil
    if useAt and useAt:IsVisible() then x, y = useAt:GetLeft(), useAt:GetBottom() end
    if not x or not y then use:Hide(); return end
    local scale = useAt:GetEffectiveScale() / UIParent:GetEffectiveScale()
    use:SetScale(scale) -- same units as the row after this
    use:SetSize(useAt:GetWidth() or ACT_W, useAt:GetHeight() or 16)
    use:ClearAllPoints()
    use:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
    use:Show()
end

local function ShowUse(placeholder)
    useAt = placeholder
    if InCombatLockdown and InCombatLockdown() then return end
    if not use and placeholder then
        use = CreateFrame("Button", "DufforthTweaksHelperSaltButton", UIParent, "SecureActionButtonTemplate")
        use:SetSize(ACT_W, 16); use:SetFrameStrata("FULLSCREEN")
        use:SetScript("OnEnter", function() local f = useAt and useAt.onEnter; if f then f(useAt) end end)
        use:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        use:RegisterForClicks("AnyUp", "AnyDown")
        use:SetAttribute("type", "item"); use:SetAttribute("item", "item:" .. C.SALT_ITEM)
        local watch = CreateFrame("Frame")
        watch:SetScript("OnUpdate", PlaceUse)
        watch:RegisterEvent("PLAYER_REGEN_DISABLED") -- fires just before the lockdown
        watch:SetScript("OnEvent", function() use:Hide() end)
    end
    PlaceUse()
end

-- ---- One cooldown in the Alts table (AltsTable.lua draws it): its text, hover and click ----
-- The text of a cooldown's slot: the wait, "Ready", or what a click does on this character.
function C.SlotText(cd, a)
    local R = DufforthTweaksHelperRested
    if cd.left <= 0 then
        if a and a.kind then
            return R.Paint("good", a.kind == "craft" and L["Craft"] or a.kind == "search" and SearchText(a) or L["Use"])
        end
        return R.Paint("good", L["Ready"])
    end
    return R.Paint(cd.left <= R.SOON_SECONDS and "soon" or "low", R.Brief(cd.left))
end

-- The hover of a cooldown's slot: the cooldown as the title, when it is ready, the materials and what a click does.
function C.SlotTip(cd, a)
    local R = DufforthTweaksHelperRested
    local lines = { R.TipRow(cd.label or cd.what, cd.char) }
    if cd.left <= 0 then
        lines[#lines + 1] = R.TipRow(L["Ready"], R.Paint("good", cd.me and L["now"] or L["now - log in and use it"]))
    else
        lines[#lines + 1] = R.TipRow(L["Ready in"], R.Paint(cd.left <= R.SOON_SECONDS and "soon" or "low", R.Duration(cd.left)))
    end
    if a then MatLines(a, lines, cd.label or cd.what) end
    if a and a.kind == "search" and not Auctionator1() then
        local missing = Missing(a)
        if missing and #missing > 1 then
            local i = StepOf(a, #missing)
            lines[#lines + 1] = R.TipRow(string.format(L["Next search %d/%d"], i, #missing), missing[i].name)
        end
    end
    if a and a.kind then
        lines[#lines + 1] = R.Paint("good", a.kind == "craft" and L["Click: craft it (profession window open)"]
            or a.kind == "search" and L["Click: search the AH for what is missing"]
            or L["Click: use the Salt Shaker"])
    end
    if cd.seen then lines[#lines + 1] = R.TipNote(string.format(L["Checked %s ago"], R.Duration(math.max(0, Now() - cd.seen)))) end
    return table.concat(lines, "\n")
end

C.ShowUse = function(placeholder) ShowUse(placeholder) end

-- ---- On-screen notice when a cooldown is ready (user, 2026-12-01: "why im not recieving a notification for the cd
-- ready on the alts"). On screen, never in chat. Only while you play: the game runs no addon while you are logged out.
function C.Pending(now)
    local list = {}
    for guid, char in pairs(C.Store()) do
        for cd, e in pairs(char.list or {}) do
            if (e.readyAt or 0) <= now and not e.used then
                local saved = DufforthTweaksHelperDB.rested and DufforthTweaksHelperDB.rested.chars
                list[#list + 1] = { guid = guid, char = char.name or "?", what = NAMES[cd] or e.name or cd, key = cd, entry = e,
                    label = C.Label(cd, e), spell = e.spell,
                    class = char["class"] or (saved and saved[guid] and saved[guid]["class"]) }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.char ~= b.char then return a.char < b.char end
        return a.what < b.what
    end)
    return list
end

-- The notice, in the main window's style: each ready cooldown with the icon of what it makes, the character in its
-- class colour and which cooldown it is (user, 2026-12-07: "why is an enchantin thumbnail for a transmute CD").
local notice
local LINE_H, MAX_LINES, MIN_W, TOP, ICON, GAP = 20, 5, 260, 34, 16, 18
local WHITE = "Interface\\Buttons\\WHITE8x8"
local ICONS = "Interface\\Icons\\"
local HEADER_ICON = ICONS .. "INV_Misc_PocketWatch_01"
local ALCHEMY, TAILORING = ICONS .. "Trade_Alchemy", ICONS .. "Trade_Tailoring"
local LEATHER = ICONS .. "Trade_LeatherWorking"
-- by the profession number of LevelingData
local PROFESSION_ICONS = { [1] = ALCHEMY, [9] = TAILORING }

local function ItemIcon(id)
    return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
end

-- The product's icon (the shaker for salt); else the profession's. Never the spell's own: that is a formula scroll.
function C.IconFor(key, spell)
    if key == "salt" then return ItemIcon(C.SALT_ITEM) or LEATHER end
    local r = Recipe(SpellOf(key, spell))
    local fallback = (key == "transmute" and ALCHEMY) or (key == "mooncloth" and TAILORING)
        or (r and PROFESSION_ICONS[r[2]]) or HEADER_ICON
    return (r and ItemIcon(r[6])) or fallback
end

-- Which cooldown it is: "Transmute: Arcanite", "Refined Salt"; the game's own spell name when it has one.
function C.Label(key, e)
    if key == "salt" then return L["Refined Salt"] end
    local id = SpellOf(key, e and e.spell)
    if key == "transmute" and id then
        local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or (GetSpellInfo and GetSpellInfo(id))
        local r = Recipe(id)
        return Plain(name) or (r and r[9]) or NAMES.transmute
    end
    return NAMES[key] or (e and e.name) or key
end

local function ClassName(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and c.colorStr and ("|c" .. c.colorStr .. name .. "|r") or name
end

local function TextW(fs)
    local w = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or (fs.GetStringWidth and fs:GetStringWidth())
    return type(w) == "number" and math.ceil(w) or 0
end

local function Rect(f, layer, color, a, b, height)
    local t = f:CreateTexture(nil, layer)
    t:SetPoint(a[1], a[2], a[3]); t:SetPoint(b[1], b[2], b[3]); t:SetHeight(height)
    t:SetColorTexture(unpack(color))
end

local function Text(f, font)
    local fs = f:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

-- Backdrop, header strip with icon and title, flat X and footer hairline: the colours of the main window (MenuKit).
local function BuildChrome(f)
    local edge, strip = { 0.20, 0.22, 0.27, 1 }, { 0.035, 0.039, 0.047, 1 }
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f:SetBackdropColor(0.067, 0.071, 0.086, 0.97); f:SetBackdropBorderColor(unpack(edge))
    end
    Rect(f, "BORDER", strip, { "TOPLEFT", 1, -1 }, { "TOPRIGHT", -1, -1 }, 26)
    Rect(f, "ARTWORK", edge, { "TOPLEFT", 1, -27 }, { "TOPRIGHT", -1, -27 }, 1)
    Rect(f, "ARTWORK", edge, { "BOTTOMLEFT", 1, 21 }, { "BOTTOMRIGHT", -1, 21 }, 1)
    f.headIcon = f:CreateTexture(nil, "ARTWORK"); f.headIcon:SetSize(16, 16); f.headIcon:SetPoint("TOPLEFT", 8, -6)
    f.headIcon:SetTexture(HEADER_ICON)
    f.title = Text(f, "GameFontNormal"); f.title:SetPoint("TOPLEFT", 30, -8)
    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(20, 18); f.close:SetPoint("TOPRIGHT", -4, -5)
    local label = f.close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); label:SetPoint("CENTER"); label:SetText("X")
    local hl = f.close:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(0.85, 0.2, 0.2, 0.45)
    f.close:SetScript("OnClick", function() C.Close() end)
    f.foot = Text(f, "GameFontDisableSmall"); f.foot:SetPoint("BOTTOMLEFT", 8, 6)
end

local function Notice()
    if notice then return notice end
    local f = CreateFrame("Button", "DufforthTweaksHelperCooldownNotice", UIParent, "BackdropTemplate")
    f:SetSize(MIN_W, 80)
    f:SetPoint("TOP", UIParent, "TOP", 0, -190)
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
    BuildChrome(f)
    f.lines = {}
    for k = 1, MAX_LINES + 1 do
        local line = {}
        line.icon = f:CreateTexture(nil, "ARTWORK"); line.icon:SetSize(ICON, ICON)
        line.char, line.what = Text(f, "GameFontHighlight"), Text(f, "GameFontNormal")
        f.lines[k] = line
    end
    f:SetScript("OnClick", function()
        C.Close()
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

-- Fills the lines and returns how many rows they take and the measured width of both columns and of "+N more".
local function FillLines(f, list)
    local shown = math.min(#list, MAX_LINES)
    local charW, whatW, moreW = 0, 0, 0
    for k = 1, MAX_LINES + 1 do
        local line, item = f.lines[k], list[k]
        if k <= shown then
            line.icon:SetTexture(C.IconFor(item.key, item.spell)); line.icon:Show()
            line.char:SetText(ClassName(item.char, item.class)); line.what:SetText(item.label or item.what)
            charW, whatW = math.max(charW, TextW(line.char)), math.max(whatW, TextW(line.what))
        else
            line.icon:Hide(); line.what:SetText("")
            local more = k == shown + 1 and #list > shown
            line.char:SetText(more and string.format(L["+ %d more, see the Alts tab"], #list - shown) or "")
            if more then moreW = TextW(line.char) end
        end
    end
    return shown + (#list > shown and 1 or 0), charW, whatW, moreW
end

-- `list`: {char, what, key, label, spell, class}. Up to MAX_LINES lines, then "+N more".
function C.ShowNotice(list)
    local f = Notice()
    f.title:SetText(#list == 1 and L["Profession cooldown ready"]
        or string.format(L["%d profession cooldowns ready"], #list))
    f.foot:SetText(L["Click to open the Alts tab. Drag to move."])
    local rows, charW, whatW, moreW = FillLines(f, list)
    local textX = 8 + ICON + 6
    local whatX = textX + charW + GAP
    for k, line in ipairs(f.lines) do
        local y = -TOP - (k - 1) * LINE_H
        line.icon:SetPoint("TOPLEFT", 8, y)
        line.char:SetPoint("TOPLEFT", textX, y - 2); line.what:SetPoint("TOPLEFT", whatX, y - 2)
    end
    f:SetWidth(math.max(MIN_W, whatX + whatW + 10, textX + moreW + 10, 30 + TextW(f.title) + 34, 16 + TextW(f.foot)))
    f:SetHeight(TOP + rows * LINE_H + 26)
    local full = {}
    for _, item in ipairs(list) do full[#full + 1] = item.char .. ": " .. (item.label or item.what) end
    f.full = table.concat(full, "\n")
    f.shown = { count = #list, lines = math.min(#list, MAX_LINES) }
    f.live = nil
    f:Show()
end

local closed = {} -- closed this session

local function Id(item) return tostring(item.guid) .. item.key .. (item.entry.readyAt or 0) end

function C.Close()
    if not notice then return end
    for _, item in ipairs(notice.live or {}) do closed[Id(item)] = true end
    notice:Hide()
end

if DufforthTweaksHelper and DufforthTweaksHelper.RegisterMovable then
    DufforthTweaksHelper.RegisterMovable({ label = L["Cooldown notice"], get = Notice,
        enter = function() C.ShowNotice({ { char = L["Your character"], what = L["Transmute"], key = "transmute", spell = 17187 },
            { char = L["Your character"], what = L["Mooncloth"], key = "mooncloth" } }) end,
        leave = function(f) f:Hide() end })
end

-- Shows every ready cooldown until it is used. Closing hides it until the next reload or login, or until another one
-- becomes ready (nothing about closing is saved).

function C.Check()
    local S = DufforthTweaksHelperSettings
    local list = (not S or S.On("cooldownAlerts")) and C.Pending(Now()) or {} -- Settings switch: no on-screen notice
    local open = notice and notice.live and notice:IsShown()
    local new = false
    for _, item in ipairs(list) do if not closed[Id(item)] then new = true end end
    if #list > 0 and (new or open) then
        C.ShowNotice(list)
        if notice then notice.live = list end
    elseif open then
        notice:Hide()
    end
end

function C.OnEvent(_, event, unit, _, spell)
    if not DufforthTweaksHelperRested then return end
    if event == "TRADE_SKILL_SHOW" then windowOpen = true elseif event == "TRADE_SKILL_CLOSE" then windowOpen = false; return end
    if DufforthTweaksHelperDB then DufforthTweaksHelperDB.cooldownProbe, DufforthTweaksHelperDB.cooldownRaw = nil, nil end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE" then
        pcall(C.ScanWindow)
        if notice and notice.live then pcall(C.Check) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit ~= "player" or not (C_Timer and C_Timer.After) then return end
        -- the cooldown starts just after the cast
        spell = Plain(spell)
        C_Timer.After(1, function()
            pcall(C.ScanCarried)
            if spell and TRANSMUTE[spell] then pcall(Remember, spell) end
            -- cast seen: it is used, even when the game reports no wait outside the profession window
            local key = spell and KeyOf(spell)
            local e = key and Mine()[key]
            if e and (e.readyAt or 0) <= Now() then e.used = true end
            if notice and notice.live then pcall(C.Check) end
        end) -- the window sends its own update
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
        "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE", "UNIT_SPELLCAST_SUCCEEDED" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", C.OnEvent)
end
