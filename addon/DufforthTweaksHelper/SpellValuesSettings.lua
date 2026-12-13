-- Settings > Spell values: on/off for the numbers on the action bar spells, their text size, colours and place.
-- The next-spell icon is part of the One-button helper (OneButton.lua): one switch for every class, in Features.
-- MenuSettings.lua finds `DufforthTweaksHelperSpellValues:BuildSettings(frame)` and adds the view.
local V = DufforthTweaksHelperSpellValues
local A = DufforthTweaksHelperSpellAdvisor
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })

local ROW = 26

local function Tip(frame, text)
    frame:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function Check(parent, y, text, tip, get, set)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetPoint("TOPLEFT", 8, y)
    box:SetSize(24, 24)
    box:SetChecked(get() and true or false)
    box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 4, 0)
    label:SetText(text)
    Tip(box, tip)
    return y - ROW
end

local function Button(parent, text, width, x, y, tip, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if tip then Tip(b, tip) end
    return b
end

local function Line(parent, y, text, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", color or "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", 12, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

-- Opens the game's colour picker on one of the saved colours.
local function PickColor(key, swatch)
    local c = V.DB()[key]
    local old = { c[1], c[2], c[3] }
    local function apply(r, g, b)
        c[1], c[2], c[3] = r, g, b
        swatch.tex:SetColorTexture(r, g, b)
        V.MarkDirty()
    end
    local function current()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        apply(r, g, b)
    end
    local function cancel() apply(old[1], old[2], old[3]) end
    if not ColorPickerFrame then return end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({ r = c[1], g = c[2], b = c[3], hasOpacity = false,
            swatchFunc = current, cancelFunc = cancel })
        return
    end
    ColorPickerFrame.func, ColorPickerFrame.cancelFunc, ColorPickerFrame.hasOpacity = current, cancel, false
    ColorPickerFrame.previousValues = old
    if ColorPickerFrame.SetColorRGB then ColorPickerFrame:SetColorRGB(c[1], c[2], c[3]) end
    if ShowUIPanel then ShowUIPanel(ColorPickerFrame) else ColorPickerFrame:Show() end
end

local function Swatch(parent, x, y, key, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    b:SetPoint("TOPLEFT", x, y)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    local c = V.DB()[key]
    b.tex:SetColorTexture(c[1], c[2], c[3])
    b:SetScript("OnClick", function(self) PickColor(key, self) end)
    Tip(b, tip)
    return b
end

-- One line about the advisor log for this character.
function V.LogSummary(key)
    local log = A and A.LogDB(key)
    local fights = log and log.fights or {}
    local followed, total = 0, 0
    for _, f in ipairs(fights) do followed, total = followed + (f.followed or 0), total + (f.total or 0) end
    if #fights == 0 then return L["No fights logged yet on this character."] end
    return string.format(L["Last %d fights: %d of %d casts were the advised spell."], #fights, followed, total)
end

function V.BuildSettings(_, parent)
    local o = V.DB()
    local y = -6
    local width = (DufforthTweaksHelperMenuKit and DufforthTweaksHelperMenuKit.PAGE_WIDTH or 504) - 24
    local function Note(text, top) -- wraps inside the window; returns where the next control starts
        local fs = Line(parent, top, text, "GameFontHighlightSmall")
        fs:SetWidth(width)
        return top - math.max(20, math.ceil(tonumber((fs:GetStringHeight())) or 24)) - 8
    end
    y = Note(L["Numbers on your action bar spells: one cast's expected damage or heal, with your bonuses, talents and crit. Hover a spell for the details."], y)
    y = Check(parent, y, L["Show spell values on the action bars"], L["Off: no numbers on your buttons."],
        function() return o.show end, function(on) o.show = on; V.MarkDirty() end)
    local size = Line(parent, y - 4, string.format(L["Text size: %d"], o.size))
    local function setSize(d)
        o.size = math.max(V.SIZE_MIN, math.min(V.SIZE_MAX, o.size + d))
        size:SetText(string.format(L["Text size: %d"], o.size))
        V.Restyle()
    end
    Button(parent, "-", 24, 180, y, L["Smaller numbers"], function() setSize(-1) end)
    Button(parent, "+", 24, 208, y, L["Bigger numbers"], function() setSize(1) end)
    y = y - ROW
    Line(parent, y - 4, L["Damage colour"])
    local dSw = Swatch(parent, 130, y - 2, "damage", L["Click to choose the colour of damage numbers."])
    Line(parent, y - 4, L["Heal colour"]):SetPoint("TOPLEFT", 170, y - 4)
    local hSw = Swatch(parent, 300, y - 2, "heal", L["Click to choose the colour of heal numbers."])
    y = y - ROW
    Button(parent, L["Default colours"], 140, 12, y, nil, function()
        local d = V.DEFAULTS
        o.damage, o.heal = { d.damage[1], d.damage[2], d.damage[3] }, { d.heal[1], d.heal[2], d.heal[3] }
        dSw.tex:SetColorTexture(o.damage[1], o.damage[2], o.damage[3])
        hSw.tex:SetColorTexture(o.heal[1], o.heal[2], o.heal[3])
        V.MarkDirty()
    end)
    y = y - ROW
    local place
    local function placeText() return (V.POSITIONS[o.position] or V.POSITIONS.inside).label end
    place = Button(parent, placeText(), 150, 12, y, L["Click to move the number: inside the button at the bottom, inside at the top, or under the button."], function()
        o.position = (V.POSITIONS[o.position] or V.POSITIONS.inside).next
        place:SetText(placeText())
        V.Restyle()
    end)
    y = y - ROW - 8
    y = Note(L["The next-spell icon belongs to the One-button helper: turn it on or off in Features. It works the same for every class."], y)
    local key = DufforthTweaksHelper and DufforthTweaksHelper.CharacterKey and DufforthTweaksHelper.CharacterKey() or "?"
    Line(parent, y - 4, V.LogSummary(key), "GameFontHighlightSmall")
end
