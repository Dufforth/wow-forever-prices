-- Dufforth Tweaks Helper, Gear view: which spec the advice is rated for (user, 2026-12-11: "gear recomendations
-- should be based on the spec, allow me to select the spec to choose the recomendation on each class").
--
-- One weight table per spec instead of one mixed table per class. The spec is your choice (saved per
-- character) or "Auto": the talent tree with the most points (talents are read by Grind.ReadTalents).
-- With no talent points yet the advice falls back to the class weights of Consumables.lua and says so.
--
-- Evidence rule (user: Forever data only). src = "advisor": the stats that matter follow the abilities the
-- addon's own advisor files drive for that build on Forever (`via`). src = "estimate": no Forever source,
-- a plain estimate. The NUMBERS are estimates in both cases and the hover says so; nothing here is a fact
-- about Forever's item values.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local GS = {}
DufforthTweaksHelperGearSpec = GS

local function Set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end

-- Weights: points per stat point (same keys as Gear.Score). dps: weapon damage per second counts through
-- ap (rap for the ranged slot) x 14, times dpsMult[kind] (kinds: dagger, one, two, ranged; all = every kind).
-- forbid: kinds never offered (shield, two, ...). bonus: flat points for a kind. twoHand: a two-hander is
-- compared with both hands. schools: spell schools that count (nil = the class's own list).
local function S(key, name, tree, weights, o, tip)
    o = o or {}
    return { key = key, name = name, tree = tree, weights = weights, forbid = o.forbid or {}, dpsMult = o.dpsMult or {},
        bonus = o.bonus or {}, twoHand = o.twoHand, schools = o.schools, src = o.src or "estimate", via = o.via, tip = tip }
end

GS.SPECS = {
    WARRIOR = {
        S("arms", "Arms", 1, { str = 1, agi = 0.5, sta = 0.2, ap = 0.5, armor = 0.01 },
            { forbid = Set({ "shield" }), twoHand = true, src = "advisor", via = "Warrior.lua: Mortal Strike, Heroic Strike, Overpower" },
            "Two-handed weapons and Strength. Shields are not offered."),
        S("fury", "Fury", 2, { str = 1, agi = 0.6, sta = 0.25, ap = 0.5, armor = 0.01 },
            { forbid = Set({ "shield" }), src = "advisor", via = "Warrior.lua: Bloodthirst, Whirlwind, Heroic Strike" },
            "Strength and Agility with any weapons. Shields are not offered."),
        S("protection", "Protection", 3, { sta = 1, str = 0.4, agi = 0.3, armor = 0.05, ap = 0.1 },
            { forbid = Set({ "two" }), bonus = { shield = 8 }, src = "advisor", via = "Warrior.lua: Shield Slam, Shield Block, Revenge" },
            "Stamina, armor and a shield with a one-hander. Two-handers are not offered."),
    },
    PALADIN = {
        S("holy", "Holy", 1, { heal = 1, int = 0.8, mp5 = 2, sta = 0.3, sp = 0.3, armor = 0.01 },
            { src = "advisor", via = "Paladin.lua: Flash of Light, Holy Light" },
            "Healing power, Intellect and mana regeneration. Weapon damage counts for nothing."),
        S("protection", "Protection", 2, { sta = 1, str = 0.4, agi = 0.3, armor = 0.05, int = 0.2, sp = 0.3, ap = 0.1 },
            { forbid = Set({ "two" }), bonus = { shield = 8 }, src = "estimate" },
            "Stamina, armor and a shield with a one-hander. Two-handers are not offered."),
        S("retribution", "Retribution", 3, { str = 1, agi = 0.4, sta = 0.25, ap = 0.5, int = 0.1, armor = 0.01 },
            { forbid = Set({ "shield" }), twoHand = true, src = "advisor", via = "Paladin.lua: Holy Strike (weapon damage), Seals" },
            "Two-handed weapons and Strength. Shields are not offered."),
    },
    HUNTER = {
        S("beast", "Beast Mastery", 1, { agi = 1, rap = 0.5, int = 0.3, sta = 0.3, ap = 0.1 }, { dpsMult = { one = 0.3, two = 0.3, dagger = 0.3 } },
            "Agility and a good ranged weapon; melee weapons only for their stats."),
        S("marksmanship", "Marksmanship", 2, { agi = 1, rap = 0.6, int = 0.2, sta = 0.3, ap = 0.1 }, { dpsMult = { one = 0.3, two = 0.3, dagger = 0.3 } },
            "Agility, ranged attack power and a good ranged weapon."),
        S("survival", "Survival", 3, { agi = 1.1, rap = 0.5, int = 0.2, sta = 0.4, ap = 0.1 }, { dpsMult = { one = 0.3, two = 0.3, dagger = 0.3 } },
            "Agility and Stamina with a good ranged weapon."),
    },
    ROGUE = {
        S("assassination", "Assassination", 1, { agi = 1, str = 0.5, sta = 0.3, ap = 0.5, armor = 0.01 },
            { dpsMult = { dagger = 1.3, one = 0.8, two = 0.5 } }, "Agility and daggers. Other weapons count for less."),
        S("combat", "Combat", 2, { agi = 1, str = 0.5, sta = 0.3, ap = 0.5, armor = 0.01 },
            { dpsMult = { dagger = 0.85, one = 1, two = 0.6 } }, "Agility and swords, maces or fist weapons. Daggers count a little less."),
        S("subtlety", "Subtlety", 3, { agi = 1, str = 0.5, sta = 0.35, ap = 0.5, armor = 0.01 },
            { dpsMult = { dagger = 1.3, one = 0.8, two = 0.5 } }, "Agility and daggers. Other weapons count for less."),
    },
    PRIEST = {
        S("discipline", "Discipline", 1, { sp = 0.6, heal = 0.6, int = 1, spi = 0.5, mp5 = 1, sta = 0.3 }, { schools = Set({ "Holy" }) },
            "Intellect, healing and spell power, Spirit and mana regeneration."),
        S("holy", "Holy", 2, { heal = 1, int = 0.8, spi = 0.6, mp5 = 1.3, sp = 0.3, sta = 0.3 }, { schools = Set({ "Holy" }) },
            "Healing power, Intellect, Spirit and mana regeneration."),
        S("shadow", "Shadow", 3, { sp = 1, int = 0.4, spi = 0.2, sta = 0.3, mp5 = 0.7 }, { schools = Set({ "Shadow" }) },
            "Shadow spell power and Intellect. Healing power counts for nothing."),
    },
    SHAMAN = {
        S("elemental", "Elemental", 1, { sp = 1, int = 0.6, spi = 0.2, sta = 0.3, mp5 = 1 }, { schools = Set({ "Nature", "Fire", "Frost" }), src = "advisor", via = "Shaman.lua caster build: Flame Shock, Lightning Bolt" },
            "Spell power and Intellect. Melee stats count for nothing."),
        S("enhancement", "Enhancement", 2, { str = 0.8, agi = 0.4, ap = 0.5, int = 0.3, sta = 0.3, sp = 0.1, mp5 = 0.3 }, { src = "advisor", via = "Shaman.lua melee build: your swings, Earth Shock" },
            "Strength, attack power and weapon damage. Spell power counts for little."),
        S("restoration", "Restoration", 3, { heal = 1, int = 0.8, mp5 = 1.5, spi = 0.2, sta = 0.3, sp = 0.2 }, nil,
            "Healing power, Intellect and mana regeneration."),
    },
    MAGE = {
        S("arcane", "Arcane", 1, { sp = 1, int = 0.7, spi = 0.3, sta = 0.3, mp5 = 1.2 }, { schools = Set({ "Arcane" }) }, "Arcane spell power, Intellect and mana regeneration."),
        S("fire", "Fire", 2, { sp = 1, int = 0.6, spi = 0.2, sta = 0.3, mp5 = 1 }, { schools = Set({ "Fire" }) }, "Fire spell power and Intellect."),
        S("frost", "Frost", 3, { sp = 1, int = 0.6, spi = 0.3, sta = 0.3, mp5 = 1.2 }, { schools = Set({ "Frost" }) }, "Frost spell power, Intellect and mana regeneration."),
    },
    WARLOCK = {
        S("affliction", "Affliction", 1, { sp = 1, int = 0.4, sta = 0.5, spi = 0.2, mp5 = 0.8 }, { schools = Set({ "Shadow" }) }, "Shadow spell power and Stamina."),
        S("demonology", "Demonology", 2, { sp = 1, int = 0.3, sta = 0.6, spi = 0.2, mp5 = 0.8 }, { schools = Set({ "Shadow", "Fire" }) }, "Shadow and Fire spell power, Stamina."),
        S("destruction", "Destruction", 3, { sp = 1, int = 0.5, sta = 0.4, spi = 0.2, mp5 = 0.8 }, { schools = Set({ "Fire", "Shadow" }) }, "Fire and Shadow spell power and Intellect."),
    },
    DRUID = {
        S("balance", "Balance", 1, { sp = 1, int = 0.6, spi = 0.3, sta = 0.3, mp5 = 1 }, { schools = Set({ "Nature", "Arcane" }) },
            "Nature and Arcane spell power and Intellect."),
        S("feral", "Feral (cat)", 2, { agi = 1, str = 0.9, ap = 0.5, sta = 0.25, armor = 0.01 }, { dpsMult = { all = 0 }, src = "advisor", via = "Druid.lua cat rotation: Claw, Rake, Rip, Ferocious Bite" },
            "Agility, Strength and attack power. Forms don't use your weapon, so only its stats count."),
        S("tank", "Feral (bear)", 2, { sta = 1, agi = 0.5, str = 0.4, armor = 0.05, ap = 0.1 }, { dpsMult = { all = 0 }, src = "advisor", via = "Druid.lua bear rotation: Maul, Swipe, Demoralizing Roar" },
            "Stamina, armor and Agility. Forms don't use your weapon, so only its stats count."),
        S("restoration", "Restoration", 3, { heal = 1, int = 0.8, spi = 0.5, mp5 = 1.2, sta = 0.3, sp = 0.2 }, nil,
            "Healing power, Intellect, Spirit and mana regeneration."),
    },
}
-- Which spec each talent tree means (Druid Feral is the second tree: Auto reads it as cat).
local TREES = {}
for class, list in pairs(GS.SPECS) do
    TREES[class] = {}
    for _, s in ipairs(list) do if not TREES[class][s.tree] then TREES[class][s.tree] = s.key end end
end

function GS.List(class) return GS.SPECS[class] or {} end
function GS.Find(class, key)
    for _, s in ipairs(GS.SPECS[class] or {}) do if s.key == key then return s end end
    return nil
end
function GS.Label(spec) return L[spec.name] end

-- ---- What kind of item (for weapon rules) ----
-- inv: the game's inventory type; subclass 15 of a weapon is a dagger.
function GS.Kind(inv, subclass)
    if inv == 14 then return "shield" end
    if inv == 17 then return "two" end
    if inv == 15 or inv == 25 or inv == 26 then return "ranged" end
    if inv == 13 or inv == 21 or inv == 22 then return subclass == 15 and "dagger" or "one" end
    return nil
end

function GS.Allows(spec, inv, subclass)
    if not spec then return true end
    local kind = GS.Kind(inv, subclass)
    return not (kind and spec.forbid[kind])
end

-- Multiplier on weapon damage per second, and flat points, for an item kind.
function GS.DpsMult(spec, kind)
    local m = spec.dpsMult
    if m[kind] ~= nil then return m[kind] end
    if kind == "dagger" and m.one ~= nil then return m.one end
    if m.all ~= nil then return m.all end
    return 1
end

-- ---- The choice: ONE saved spec per character, shared with the Grind tab (Grind.SpecChoice) ----
local function ClassToken()
    local token = UnitClass and select(2, UnitClass("player"))
    return token or "WARRIOR"
end

local function Grind() return DufforthTweaksHelperGrind end

-- The spec key you chose (nil = Auto). Druid: "feral" is cat, "tank" is bear (Grind's names).
function GS.Chosen()
    local g = Grind()
    local key = g and g.SpecChoice and g.SpecChoice()
    if key and GS.Find(ClassToken(), key) then return key end
    return nil
end

-- key = a spec key, or nil for Auto. Redraws the Gear view (and the Grind tab) at once.
function GS.Choose(key)
    if key and not GS.Find(ClassToken(), key) then return end
    local g = Grind()
    if g and g.SetSpecChoice then g.SetSpecChoice(key) end
    for _, view in ipairs({ DufforthTweaksHelperGear, g }) do
        if view and view.Refresh then pcall(view.Refresh) end
    end    -- The Druid's one-button macro follows the spec (Balance has its own); it is rewritten out of combat only.
    local druid = DufforthTweaksHelperDruid
    if druid and druid.SafeUpdate then pcall(druid.SafeUpdate); if druid.RefreshButtons then pcall(druid.RefreshButtons) end end
    local cb = DufforthTweaksHelperClassButton -- Rogue, Priest and Warlock buttons follow the spec too
    if cb and cb.SpecChanged then pcall(cb.SpecChanged) end
end

-- Points per tree, or nil when the game can't be asked (then Auto can't work and the note says so).
function GS.Points()
    local g = Grind()
    if not (g and g.ReadTalents) then return nil end
    local ok, points = pcall(g.ReadTalents)
    return ok and type(points) == "table" and points or nil
end

-- The tree with the most points; ties go to the first. Nothing when there are no points.
function GS.Detected(class)
    local points = GS.Points()
    if not points then return nil end
    local best, top = nil, 0
    for i = 1, 3 do
        local p = tonumber(points[i]) or 0
        if p > top then best, top = i, p end
    end
    local key = best and TREES[class] and TREES[class][best]
    return key and GS.Find(class, key) or nil
end

-- The spec in use, how ("chosen", "talents", "none" = no points yet, "unreadable" = the game won't say),
-- and what Auto would pick.
function GS.Current(class)
    class = class or ClassToken()
    local detected = GS.Detected(class)
    local chosen = GS.Chosen()
    if chosen then return GS.Find(class, chosen), "chosen", detected end
    if detected then return detected, "talents", detected end
    return nil, GS.Points() and "none" or "unreadable", nil
end

-- One plain sentence: which spec the points are for and why.
function GS.Status(class)
    local spec, how, detected = GS.Current(class)
    if how == "chosen" then
        if detected and detected ~= spec then
            return string.format(L["Rated for %s (your choice). Auto would pick %s."], GS.Label(spec), GS.Label(detected))
        end
        return string.format(L["Rated for %s (your choice)."], GS.Label(spec))
    elseif how == "talents" then
        return string.format(L["Rated for %s (Auto: the talent tree with the most points)."], GS.Label(spec))
    elseif how == "unreadable" then
        return L["Can't read your talents, so gear is rated with the general class weights. Pick your spec above."]
    end
    return L["No talent points yet, so gear is rated with the general class weights. Pick a spec to rate for it."]
end

-- ---- Why an item is better, in plain words ----
local NAMES = { str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit", ap = "attack power",
    rap = "ranged attack power", sp = "spell power", heal = "healing power", mp5 = "mana every 5 sec", armor = "armor", dps = "weapon damage" }
GS.STAT_NAMES = NAMES

-- The two or three stats that make the difference: { { stat, amount, points } } best first.
function GS.Differences(upgrade, spec)
    local cand, cur = upgrade.candidate.norm, upgrade.current and upgrade.current.norm
    if not (cand and spec) then return {} end
    local out = {}
    for stat in pairs(NAMES) do
        local d = (cand[stat] or 0) - ((cur and cur[stat]) or 0)
        local w = spec.weights[stat]
        if stat == "dps" then
            w = (spec.weights.ap or 0) * 14
            local kind = GS.Kind(upgrade.candidate.inv, upgrade.candidate.sub)
            w = w * GS.DpsMult(spec, kind)
        end
        local points = d * (w or 0)
        if points > 0.5 then out[#out + 1] = { stat = stat, amount = d, points = points } end
    end
    table.sort(out, function(a, b) return a.points > b.points end)
    while #out > 3 do out[#out] = nil end
    return out
end

function GS.WhyText(upgrade, spec)
    local parts = {}
    for _, d in ipairs(GS.Differences(upgrade, spec)) do
        local amount = d.stat == "dps" and string.format("%+.1f", d.amount) or string.format("%+d", math.floor(d.amount + 0.5))
        parts[#parts + 1] = amount .. " " .. L[NAMES[d.stat]]
    end
    if #parts == 0 then return nil end
    return string.format(L["Better for %s: %s"], GS.Label(spec), table.concat(parts, ", "))
end

-- A spec's hover: what it values, and where that comes from.
function GS.Hover(spec)
    local lines = { L[spec.tip] }
    if spec.src == "advisor" then
        lines[#lines + 1] = string.format(L["Which stats matter follows the abilities the advisor uses for this build (%s). The numbers are estimates."], spec.via or "")
    else
        lines[#lines + 1] = L["Estimate: there is no Forever source for this spec's gear, so the weights are a plain estimate."]
    end
    return lines
end

-- ---- The picker row ----
-- widths: natural widths -> widths that fit in avail with gap between. Shrinks all in proportion, never below MIN.
local MIN_WIDTH, PAD = 30, 16
function GS.Layout(widths, avail, gap)
    local n, sum = #widths, 0
    for _, w in ipairs(widths) do sum = sum + w end
    local room = avail - gap * (n - 1)
    if sum <= room then
        local out = {}
        for i, w in ipairs(widths) do out[i] = w end
        return out
    end
    local out = {}
    for i, w in ipairs(widths) do out[i] = math.max(MIN_WIDTH, math.floor(w * room / sum)) end
    return out
end

local function Show(button, lines)
    if not GameTooltip then return end
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
    GameTooltip:SetText(lines[1], 1, 1, 1, 1, true)
    for i = 2, #lines do GameTooltip:AddLine(lines[i], 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end

-- Auto plus one button per spec of your class, on one row at y, as wide as measured text needs.
function GS.BuildPicker(parent, width, y)
    local class = ClassToken()
    local entries = { { label = L["Auto"], key = nil, hover = { L["Auto"], L["Rates gear for the talent tree with the most points. With no talent points it uses the general class weights."] } } }
    for _, spec in ipairs(GS.List(class)) do
        local lines = GS.Hover(spec)
        table.insert(lines, 1, GS.Label(spec))
        entries[#entries + 1] = { label = GS.Label(spec), key = spec.key, hover = lines }
    end
    local probe = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local natural = {}
    for i, e in ipairs(entries) do
        probe:SetText(e.label)
        local w = probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth()
        natural[i] = math.ceil(tonumber(w) or (#e.label * 7)) + PAD
    end
    probe:SetText("")
    local widths = GS.Layout(natural, width - 8, 4)
    local picker = { buttons = {} }
    local x = 4
    for i, e in ipairs(entries) do
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(widths[i], 20)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(e.label)
        b.specKey = e.key
        b:SetScript("OnClick", function() GS.Choose(e.key) end)
        b:SetScript("OnEnter", function(self) Show(self, e.hover) end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        picker.buttons[i] = b
        x = x + widths[i] + 4
    end
    function picker.Refresh()
        local chosen = GS.Chosen()
        for _, b in ipairs(picker.buttons) do
            local on = (b.specKey == nil and chosen == nil) or (b.specKey ~= nil and b.specKey == chosen)
            if on and b.LockHighlight then b:LockHighlight() elseif b.UnlockHighlight then b:UnlockHighlight() end
        end
    end
    picker.Refresh()
    return picker
end
