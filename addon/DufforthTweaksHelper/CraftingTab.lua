-- The Disenchant tab's "Craft to disenchant" view: recipes grouped by profession in collapsible sections, sortable,
-- showing what is achievable now. One fixed-height row per line (two text lines), text cut with "..." and the full
-- text in the hover, controls and columns re-laid out from the measured text whenever the window is resized.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Crafting = DufforthTweaksHelperCrafting
local View = DufforthTweaksHelperCraftingView

local ROW_HEIGHT, MAX_ROWS = 32, 16
local panel, panelWidth = nil, 500
local lines, rows, offset, listTop = {}, {}, 0, 112

local function DB() return Crafting.Options() end
local function Market()
    return DufforthTweaksHelper and DufforthTweaksHelper.MarketName and DufforthTweaksHelper.MarketName() or ""
end

local function Width()
    local w = panel and panel.GetWidth and tonumber((panel:GetWidth())) or 0
    if w and w > 60 then return w end
    return panelWidth
end

-- Rows that fit the panel (the window can be short or tall); 9 when the height is unknown.
local function VisibleRows()
    local h = panel and panel.GetHeight and tonumber((panel:GetHeight())) or 0
    if h <= 0 then return 9 end
    return math.max(2, math.min(MAX_ROWS, math.floor((h - listTop - 22) / ROW_HEIGHT)))
end

local function Have(id)
    local lv = DufforthTweaksHelperLeveling
    return lv and lv.BagCount and (tonumber((lv.BagCount(id))) or 0) or 0
end

local function SearchHere()
    local where = DufforthTweaksHelperLeveling and DufforthTweaksHelperLeveling.Where and DufforthTweaksHelperLeveling.Where()
    return where and (where.auction or where.merchant) and true or false
end

local function QualityColor(quality)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return c and c.hex or "|cff1eff00"
end

local SOURCE_WORDS = {
    vendor = L["vendor"], auction = L["auction"], crafted = L["you craft it"],
    have = L["in your alts' bags"], short = L["too few listed"], none = L["no listings"],
}

local function ProfLabel(p)
    return DufforthTweaksHelperLocale and DufforthTweaksHelperLocale.Prof and DufforthTweaksHelperLocale.Prof(p) or p
end

local function TextWidth(fs)
    local ok, w = pcall(function() return (fs:GetUnboundedStringWidth()) end)
    return ok and tonumber(w) or 0
end

local function Measurer(fs)
    return function(t) fs:SetText(t); return TextWidth(fs) end
end

-- The first version of a text that fits `avail`; the shortest, cut with "...", when none does. Returns whether cut.
local function FitText(fs, variants, avail)
    local measure = Measurer(fs)
    for _, t in ipairs(variants) do
        if measure(t) <= avail then fs:SetText(t); return false end
    end
    local text, cut = View.Truncate(variants[#variants], avail, measure)
    fs:SetText(text)
    return cut
end

local function Icon(id)
    return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- ---- Hover ----
local function ShowHeaderTooltip(line)
    local g = line.row.header
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ProfLabel(g.profession) .. "  (" .. g.count .. ")", 1, 0.82, 0)
    GameTooltip:AddLine(g.collapsed and L["Click to show these recipes."] or L["Click to fold these recipes away."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

local function AddMoneyLines(r)
    local Money = DufforthTweaksHelperDE.Money
    GameTooltip:AddDoubleLine(L["Profit if you disenchant it"], (r.profit >= 0 and "|cff40ff40+" or "|cffff5555-") .. Money(math.abs(r.profit)) .. "|r", 0.45, 0.8, 1)
    GameTooltip:AddDoubleLine(L["    Disenchant value (average)"], Money(r.value), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["    Materials cost"], Money(r.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    if r.recipeCost and r.recipeCost > 0 then
        GameTooltip:AddDoubleLine(L["    Recipe (auction house)"], Money(r.recipeCost), 0.8, 0.8, 0.8, 1, 1, 1)
    end
end

local function AddWhoLines(r)
    if r.crafter then
        local c = r.crafter
        GameTooltip:AddDoubleLine(L["Made by"], Crafting.ClassHex(c.class) .. c.name .. "|r " .. r.profession .. " " .. (c.rank or "?"), 0.45, 0.8, 1, 1, 1, 1)
        local more = r.others and r.others > 0 and string.format(L["%d other characters could also make it"], r.others)
        if more then GameTooltip:AddLine("    " .. more, 0.8, 0.8, 0.8) end
    end
    if r.who == "self" then GameTooltip:AddDoubleLine(L["Disenchanting"], L["you disenchant it"], 0.45, 0.8, 1, 1, 1, 1)
    elseif r.who and r.de then
        GameTooltip:AddDoubleLine(L["Disenchanting"], string.format(L["mail it to %s (Enchanting %d, needs %d)"], r.de.name, r.de.professions.Enchanting, r.need or 0), 0.45, 0.8, 1, 1, 1, 1)
    elseif r.who then
        GameTooltip:AddDoubleLine(L["Disenchanting"], L["mail to your enchanter"], 0.45, 0.8, 1, 1, 1, 1)
        GameTooltip:AddLine("    " .. string.format(L["no character has Enchanting %d yet"], r.need or 0), 0.8, 0.8, 0.8)
    end
end

local function ShowRowTooltip(line)
    if line.row and line.row.header then return ShowHeaderTooltip(line) end
    local r = line.result
    if not r then
        local p = line.row and line.row.part
        if p and GameTooltip.SetHyperlink then
            GameTooltip:SetOwner(line, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:" .. p.id); GameTooltip:Show()
        end
        return
    end
    local Money = DufforthTweaksHelperDE.Money
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:" .. r.product) end
    GameTooltip:AddLine(" ")
    AddMoneyLines(r)
    AddWhoLines(r)
    for _, t in ipairs(r.tags or {}) do
        local c = tonumber(t.hex, 16) or 0xffffff
        GameTooltip:AddLine(t.text .. ": " .. t.tip, math.floor(c / 65536) / 255, math.floor(c / 256) % 256 / 255, c % 256 / 255, true)
    end
    GameTooltip:AddLine(L["Materials"], 0.45, 0.8, 1)
    for _, part in ipairs(r.parts) do
        local name = DufforthTweaksHelperDE.MaterialName(part.id)
        GameTooltip:AddDoubleLine(string.format(L["    %dx %s |cff999999(%s)|r"], part.count, name, SOURCE_WORDS[part.status or part.source] or L["no price"]),
            part.each and Money(part.each * part.count) or L["no price"], 0.8, 0.8, 0.8, 1, 1, 1)
    end
    local skill = r.skill > 0 and (r.profession .. " " .. r.skill) or (r.profession .. L[", skill not known"])
    GameTooltip:AddDoubleLine(L["Needs"], skill, 0.45, 0.8, 1, 1, 1, 1)
    local learn = r.known and L["You know it"] or r.recipeFrom == "ah" and L["The auction house"] or r.recipeFrom == "bags" and L["A recipe item you hold"]
        or r.learn == 0 and L["A profession trainer"] or (r.learn and r.learn > 0) and DufforthTweaksHelperDE.MaterialName(r.learn) or L["Not known; check Wowhead"]
    GameTooltip:AddDoubleLine(L["Learn from"], learn, 0.45, 0.8, 1, 1, 1, 1)
    if r.ah then GameTooltip:AddDoubleLine(L["Or sell it on the auction house"], Money(r.ah * 0.95), 0.8, 0.8, 0.8, 1, 1, 1) end
    GameTooltip:Show()
end

-- ---- Drawing ----
local leftOf = setmetatable({}, { __mode = "k" })
local variantsOf = setmetatable({}, { __mode = "k" }) -- each row's second-line versions, longest first

-- Text anchored to the row, not the icon, so a small material icon doesn't squeeze its two lines together.
local function Place(line, iconLeft, iconSize)
    line.icon:ClearAllPoints(); line.icon:SetPoint("LEFT", iconLeft, 0); line.icon:SetSize(iconSize, iconSize)
    local x = iconLeft + iconSize + 6
    line.name:ClearAllPoints(); line.name:SetPoint("TOPLEFT", line, "TOPLEFT", x, -2)
    line.sub:ClearAllPoints(); line.sub:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", x, 3)
    leftOf[line] = x
end

local function SetName(line, text) line.nameText = text; line.name:SetText(text) end

local function DrawHeader(line, g)
    local Money = DufforthTweaksHelperDE.Money
    Place(line, 4, 1)
    line.icon:Hide()
    SetName(line, "|cffffd100" .. (g.collapsed and "[+] " or "[-] ") .. ProfLabel(g.profession) .. "|r  |cff999999(" .. g.count .. ")|r")
    line.sub:SetText("")
    line.profit:SetText(g.best and (L["best "] .. (g.best >= 0 and "|cff40ff40+" or "|cffff5555-") .. Money(math.abs(g.best)) .. "|r") or "")
    line.detail:SetText("")
    line.bg:Show()
end

local function DrawRecipe(line, r)
    local Money = DufforthTweaksHelperDE.Money
    Place(line, 2, 26)
    line.icon:Show(); line.icon:SetTexture(Icon(r.product))
    SetName(line, QualityColor(r.quality) .. r.name .. "|r" .. (r.level and ("  |cff999999" .. L["ilvl "] .. r.level .. "|r") or ""))
    variantsOf[line] = Crafting.RowText(r)
    line.profit:SetText((r.profit >= 0 and "|cff40ff40+" or "|cffff5555-") .. Money(math.abs(r.profit)) .. "|r")
    line.detail:SetText(L["cost "] .. Money(r.cost + (r.recipeCost or 0)))
end

local function DrawPart(line, p)
    local Money = DufforthTweaksHelperDE.Money
    Place(line, 26, 18)
    line.icon:Show(); line.icon:SetTexture(Icon(p.id))
    SetName(line, string.format("|cffffffff%dx|r %s %s", p.count, DufforthTweaksHelperDE.MaterialName(p.id), Crafting.HaveText(Have(p.id), p.count)))
    local bad = p.status == "none" or p.status == "short"
    local word = SOURCE_WORDS[p.status or p.source] or L["no price"]
    line.sub:SetText((bad and "|cffff5555" or "") .. word .. (bad and "|r" or "") .. (p.each and (", " .. Money(p.each) .. L[" each"]) or ""))
    line.profit:SetText("")
    line.detail:SetText(p.each and Money(p.each * p.count) or "")
end

local function DrawLine(line, row)
    local r = row and row.result
    line.row, line.result, variantsOf[line] = row, r, nil
    line:SetShown(row ~= nil)
    line.bg:SetShown(false)
    local craft = r and r.crafter and r.crafter.key == Crafting.Key() and Crafting.CraftFor(r)
    if line.craft then
        line.craft.found = craft
        if craft then line.craft:SetText(string.format(L["Craft (%d)"], craft.available or 0)) end
        line.craft:SetShown(craft and true or false)
    end
    if row and row.header then DrawHeader(line, row.header)
    elseif r then DrawRecipe(line, r)
    elseif row and row.part then DrawPart(line, row.part) end
    if line.search then line.search:SetShown(row ~= nil and not (row and row.header) and SearchHere()) end
end

local function Draw()
    local shown = {}
    local w = Width()
    for i, line in ipairs(lines) do
        DrawLine(line, i <= VisibleRows() and rows[i + offset] or nil)
        if line.row then shown[#shown + 1] = line end
    end
    -- Columns fit their measured text: the money column takes what it needs, the rest is for the names.
    local colW = 0
    for _, line in ipairs(shown) do colW = math.max(colW, TextWidth(line.profit), TextWidth(line.detail)) end
    for _, line in ipairs(shown) do
        local avail = View.Columns(w, leftOf[line] or 0, colW).text
        -- the Craft and Search buttons sit over the right of the second line: keep the text clear of them
        if line.search and line.search:IsShown() then avail = avail - 60 end
        if line.craft and line.craft:IsShown() then avail = avail - 76 end
        line.name:SetWidth(avail); line.sub:SetWidth(avail)
        local cut = false
        if variantsOf[line] then cut = FitText(line.sub, variantsOf[line], avail) end
        local text, nameCut = View.Truncate(type(line.nameText) == "string" and line.nameText or "", avail, Measurer(line.name))
        if nameCut then line.name:SetText(text) end
        cut = cut or nameCut
        line.cut = cut
    end
    panel.up:SetEnabled(offset > 0)
    panel.down:SetEnabled(offset + VisibleRows() < #rows)
end

-- ---- Controls ----
local GEAR = { "Blacksmithing", "Engineering", "Leatherworking", "Tailoring" }

-- Names for the characters, and the professions, that the filter buttons cycle through.
local function FilterLists(chars)
    local crafter, profession = { "" }, { "" }
    local seen = {}
    for _, c in ipairs(chars) do
        local makes = false
        for _, g in ipairs(GEAR) do
            if c.professions[g] then makes = true; seen[g] = true end
        end
        if c.professions.Enchanting then seen.Enchanting = true; makes = true end
        if makes then crafter[#crafter + 1] = c.key end
    end
    for _, g in ipairs({ "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }) do
        if seen[g] then profession[#profession + 1] = g end
    end
    return crafter, profession
end

local SORT_NAMES = { profit = L["Profit"], level = L["Item level"], skill = L["Skill needed"] }

local function SetFilterTexts(chars, options)
    local crafters, professions = FilterLists(chars)
    panel.crafterList, panel.professionList = crafters, professions
    local name = L["all"]
    for _, c in ipairs(chars) do if c.key == options.crafter then name = Crafting.ClassHex(c.class) .. c.name .. "|r" end end
    if options.crafter ~= "" and name == L["all"] then options.crafter = "" end
    local prof = options.profession == "" and L["all"] or ProfLabel(options.profession)
    local money = options.minProfit > 0 and DufforthTweaksHelperDE.Money(options.minProfit) or L["any"]
    panel.fCrafter:SetText(L["Crafter: "] .. name)
    panel.fProfession:SetText(L["Profession: "] .. prof)
    panel.fProfit:SetText(L["Min profit: "] .. money)
    panel.fSort:SetText(L["Sort: "] .. SORT_NAMES[options.sortKey])
    panel.fDir:SetText(options.sortDesc and L["High to low"] or L["Low to high"])
end

-- The sorted-by description for the count line and tooltips.
function Crafting.SortText(options)
    return (SORT_NAMES[options.sortKey] or SORT_NAMES.profit) .. (options.sortDesc and L[", high to low"] or L[", low to high"])
end

-- Who is used, one line each, for the status hover: "Name  Tailoring 150, Enchanting 300".
function Crafting.CharacterLines(chars)
    local out = {}
    for _, c in ipairs(chars) do
        local parts = {}
        for p, rank in pairs(c.professions) do parts[#parts + 1] = ProfLabel(p) .. " " .. (type(rank) == "number" and rank or "?") end
        table.sort(parts)
        out[#out + 1] = Crafting.ClassHex(c.class) .. c.name .. "|r  " .. table.concat(parts, ", ")
    end
    return out
end

local function CraftingChars(chars)
    local out = {}
    for _, c in ipairs(chars) do
        for p in pairs(c.professions) do
            if p ~= "Mining" and p ~= "Herbalism" and p ~= "Skinning" and p ~= "Fishing" and p ~= "Cooking" and p ~= "First Aid" then out[#out + 1] = c; break end
        end
    end
    return out
end

-- One short line: how many characters are used (the names are in its hover), and the windows still to open.
local function StatusText(chars)
    local used = CraftingChars(chars)
    local text = #used > 0 and string.format(L["%d characters used (hover for the list)"], #used) or L["No saved character has a crafting profession yet."]
    local unchecked, known = {}, Crafting.Known()
    for p in pairs(DufforthTweaksHelper.Professions and DufforthTweaksHelper.Professions() or {}) do
        for _, g in ipairs(GEAR) do if g == p and not known.scanned[p] then unchecked[#unchecked + 1] = p end end
    end
    if #unchecked > 0 then
        table.sort(unchecked)
        text = text .. "  |cffffd100" .. L["Open "] .. table.concat(unchecked, " and ") .. L[" once to read your recipes."] .. "|r"
    end
    return text, used
end

local EMPTY = {
    nochars = L["No saved character has a crafting profession yet. Log in on each alt once: the list then includes it."],
    noprices = L["No recipe has a price for your market yet. Download the addon again from the Forever Prices page."],
    bop = L["Recipes are hidden: they are Bind on Pickup, so they can't be mailed, and no character has the Enchanting skill to disenchant them."],
    nomatch = L["No recipe matches the filters. Set Crafter and Profession to all, or untick the boxes."],
    hard = L["Nothing is achievable right now: every recipe needs a recipe or a material that is not on the auction house, in a vendor or in your alts' bags. Tick Show everything to see them."],
}

-- Controls flow onto rows by their measured width, then the count line, then the list: nothing overlaps at any width.
local function Relayout()
    if not panel then return end
    local w = Width()
    local avail = w - 12
    panel.status:SetWidth(avail); panel.statusBtn:SetSize(avail, 14)
    local y = 22
    local widths = {}
    for i, box in ipairs(panel.boxes) do widths[i] = 22 + 2 + TextWidth(box.label) + 12 end
    local pos, rowsUsed = View.Flow(widths, avail, 0)
    for i, box in ipairs(panel.boxes) do
        box:ClearAllPoints(); box:SetPoint("TOPLEFT", 4 + pos[i].x, -(y + (pos[i].row - 1) * 22))
    end
    y = y + rowsUsed * 22 + 4
    local buttons = { panel.fCrafter, panel.fProfession, panel.fProfit, panel.fSort, panel.fDir }
    widths = {}
    for i, b in ipairs(buttons) do
        widths[i] = math.max(70, TextWidth(b:GetFontString()) + 22)
        b:SetWidth(widths[i])
    end
    pos, rowsUsed = View.Flow(widths, avail, 4)
    for i, b in ipairs(buttons) do
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", 4 + pos[i].x, -(y + (pos[i].row - 1) * 24))
    end
    y = y + rowsUsed * 24 + 2
    panel.count:ClearAllPoints(); panel.count:SetPoint("TOPLEFT", 8, -y); panel.count:SetWidth(math.max(40, w - 90))
    panel.up:ClearAllPoints(); panel.up:SetPoint("TOPRIGHT", -30, -y)
    panel.down:ClearAllPoints(); panel.down:SetPoint("LEFT", panel.up, "RIGHT", 4, 0)
    listTop = y + 20
    panel.empty:ClearAllPoints(); panel.empty:SetPoint("TOPLEFT", 12, -(listTop + 8)); panel.empty:SetWidth(math.max(40, w - 24))
    for i, line in ipairs(lines) do
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -listTop - (i - 1) * ROW_HEIGHT)
        line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -listTop - (i - 1) * ROW_HEIGHT)
    end
    Crafting.LastLayout = { width = w, listTop = listTop, controlRows = rowsUsed }
end

function Crafting.Refresh()
    if not panel or not panel:IsVisible() then return end
    pcall(Crafting.SaveSelf)
    local options = DB()
    local chars = Crafting.Characters()
    local market = Market()
    local results = Crafting.Plan(chars, options, market, DufforthTweaksHelperPrices)
    rows = View.Rows(results, options.collapsed, Crafting.DisplayRows)
    for _, box in ipairs(panel.boxes) do box:SetChecked(options[box.key] and true or false) end
    SetFilterTexts(chars, options)
    local status, used = StatusText(chars)
    panel.status:SetText(status)
    panel.statusLines = Crafting.CharacterLines(used)
    Relayout()
    offset = math.max(0, math.min(offset, #rows - VisibleRows()))

    local why = results.why and EMPTY[results.why] or ""
    if results.why == "noprices" and market ~= "" then why = L["This download has no prices for your market ("] .. market .. L["). Download the addon again from the Forever Prices page."] end
    panel.empty:SetText(why)
    local count = ""
    if results.fallback then
        count = string.format(L["Nothing makes a profit right now (or reaches your minimum). Showing the %d closest to break-even."], #results)
    elseif #results > 0 then
        count = string.format(L["%d recipes, %s"], #results, Crafting.SortText(options))
    end
    if #results > 0 and results.hidden > 0 then count = count .. string.format(L[". %d hidden: Bind on Pickup"], results.hidden) end
    if results.hiddenHard and results.hiddenHard > 0 and #results > 0 then count = count .. string.format(L[". %d hidden: hard to get"], results.hiddenHard) end
    panel.count:SetText(count)
    Draw()
end

local function Tip(self, text)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function Check(parent, key, text, tip)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(22, 22)
    box.key = key
    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    box.label:SetPoint("LEFT", box, "RIGHT", 2, 0)
    box.label:SetText(text)
    box:SetScript("OnClick", function(self)
        DB()[key] = self:GetChecked() and true or false
        offset = 0
        Crafting.Refresh()
    end)
    box:SetScript("OnEnter", function(self) Tip(self, tip) end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return box
end

-- A button that steps through a filter's values: click for the next, right-click for the previous.
local function FilterButton(parent, key, listName, tip, values)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(120, 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, mouse)
        local list = values and values() or parent[listName]
        DB()[key] = Crafting.Cycle(list, DB()[key], mouse == "RightButton" and -1 or 1)
        offset = 0
        Crafting.Refresh()
    end)
    b:SetScript("OnEnter", function(self) Tip(self, tip) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function BuildLine(parent, i)
    local line = CreateFrame("Button", nil, parent)
    line:SetHeight(ROW_HEIGHT)
    line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    line.bg = line:CreateTexture(nil, "BACKGROUND")
    line.bg:SetAllPoints(line); line.bg:SetColorTexture(0.12, 0.14, 0.2, 0.9); line.bg:Hide()
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(26, 26); line.icon:SetPoint("LEFT", 2, 0)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    line.sub = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    line.profit = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.profit:SetPoint("TOPRIGHT", -4, -2); line.profit:SetJustifyH("RIGHT")
    line.detail = line:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    line.detail:SetPoint("BOTTOMRIGHT", -4, 3); line.detail:SetJustifyH("RIGHT")
    for _, f in ipairs({ line.name, line.sub }) do
        f:SetJustifyH("LEFT")
        if f.SetWordWrap then f:SetWordWrap(false) end
        if f.SetMaxLines then f:SetMaxLines(1) end
    end
    line.search = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
    line.search:SetSize(56, 18); line.search:SetPoint("RIGHT", line, "RIGHT", -80, 0); line.search:SetText(L["Search"])
    line.search:SetScript("OnClick", function()
        local id, need = Crafting.SearchItem(line.row)
        local lv = DufforthTweaksHelperLeveling
        if id and lv and lv.SearchRow then pcall(lv.SearchRow, { part = { id = id, count = need }, partOf = { crafts = 1 } }) end
    end)
    line.search:Hide()
    -- Craft one, while the profession window is open (user, 2026-11-15: "craft to DE does not have a craft button").
    line.craft = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
    line.craft:SetSize(72, 18); line.craft:SetPoint("RIGHT", line.search, "LEFT", -4, 0); line.craft:SetText(L["Craft"])
    line.craft:SetScript("OnClick", function()
        local c = line.craft.found
        if c and c.craft then pcall(c.craft, 1) end
    end)
    line.craft:Hide()
    -- A section header folds and unfolds its recipes; the choice is saved.
    line:SetScript("OnClick", function()
        local g = line.row and line.row.header
        if not g then return end
        DB().collapsed[g.profession] = (not g.collapsed) and true or nil
        Crafting.Refresh()
    end)
    line:SetScript("OnEnter", ShowRowTooltip)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    line:EnableMouseWheel(true)
    line:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, math.min(offset - delta, #rows - VisibleRows()))
        Draw()
    end)
    return line
end

-- Builds the tab's content inside `parent` (the window's Craft to disenchant view).
function Crafting.BuildPanel(parent, width)
    panel, panelWidth = parent, width
    panel.status = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.status:SetPoint("TOPLEFT", 6, -4); panel.status:SetJustifyH("LEFT")
    if panel.status.SetWordWrap then panel.status:SetWordWrap(false) end
    panel.statusBtn = CreateFrame("Button", nil, parent)
    panel.statusBtn:SetPoint("TOPLEFT", 6, -4)
    panel.statusBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Characters used (all your saved alts)"], 1, 0.82, 0)
        for _, text in ipairs(panel.statusLines or {}) do GameTooltip:AddLine(text, 1, 1, 1) end
        GameTooltip:Show()
    end)
    panel.statusBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.boxes = {
        Check(parent, "onlyKnown", L["Only recipes I know"], L["Hides recipes no character knows yet, even when the recipe can be bought on the auction house."]),
        Check(parent, "onlyProfit", L["Only profitable"], L["Hides recipes whose materials (and recipe, if bought) cost more than the disenchant materials are worth."]),
        Check(parent, "showHigher", L["Above my skill"], L["Also shows recipes that need more skill than the character has."]),
        Check(parent, "canMake", L["Can make now"], L["Only recipes a saved character already knows and has the skill for."]),
        Check(parent, "showAll", L["Show everything"], L["Also shows recipes you cannot do right away: the recipe is not known or on the auction house, or a material has no listings (hard to get)."]),
    }
    panel.count = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.count:SetJustifyH("LEFT")
    if panel.count.SetWordWrap then panel.count:SetWordWrap(false) end
    panel.up = DufforthTweaksHelper.ArrowButton(parent, "up", function() offset = math.max(0, offset - VisibleRows()); Draw() end)
    panel.down = DufforthTweaksHelper.ArrowButton(parent, "down", function() offset = math.min(offset + VisibleRows(), math.max(0, #rows - VisibleRows())); Draw() end)
    panel.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.empty:SetJustifyH("LEFT")
    for i = 1, MAX_ROWS do lines[i] = BuildLine(parent, i) end
    panel.fCrafter = FilterButton(parent, "crafter", "crafterList", L["Show only what one character can make. Click for the next character, right-click for the previous."])
    panel.fProfession = FilterButton(parent, "profession", "professionList", L["Show only one profession's recipes. Click for the next, right-click for the previous."])
    panel.fProfit = FilterButton(parent, "minProfit", nil, L["Hide recipes that earn less than this. Click for more, right-click for less."], function() return Crafting.ProfitSteps end)
    panel.fSort = FilterButton(parent, "sortKey", nil, L["Sort each profession by profit, item level or the skill the recipe needs. Click for the next, right-click for the previous."], function() return View.SORTS end)
    panel.fDir = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    panel.fDir:SetSize(90, 20)
    panel.fDir:SetScript("OnClick", function() DB().sortDesc = not DB().sortDesc; offset = 0; Crafting.Refresh() end)
    panel.fDir:SetScript("OnEnter", function(self) Tip(self, L["Switch between highest first and lowest first."]) end)
    panel.fDir:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local note = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", 6, 4); note:SetPoint("BOTTOMRIGHT", -6, 4); note:SetJustifyH("LEFT")
    if note.SetWordWrap then note:SetWordWrap(false) end
    note:SetText(L["Profit = disenchant value minus materials (and the recipe, if you buy it). Hover a row for details."])
    parent:HookScript("OnShow", Crafting.Refresh)
    parent:HookScript("OnSizeChanged", function() if parent:IsVisible() then Relayout(); Draw() end end)
end
