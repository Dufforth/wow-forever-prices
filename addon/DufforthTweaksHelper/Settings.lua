-- The window's settings, saved for the whole account in DufforthTweaksHelperDB.settings (user, 2026-12-06: tabs that
-- are not used go away, a Settings tab holds every on/off switch, the look, the logs and the tab order).
-- This file is the logic only (no frames): which tab goes where, the switches other files ask about, the look
-- values. The tab itself is MenuSettings.lua. Other files ask `S.On(key)`; a missing Settings.lua means "on".
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local S = {}
DufforthTweaksHelperSettings = S

-- Alts first, your class second, Professions third, then the rest; Settings is always last (user, 2026-12-06).
S.DEFAULT_ORDER = { "Alts", "Class", "Professions", "Disenchant", "Zone", "Fishing" }
S.LAST = "Settings"
S.SCALE_MIN, S.SCALE_MAX = 0.7, 1.4
S.ALPHA_MIN, S.ALPHA_MAX = 0.4, 1
S.FONT_MIN, S.FONT_MAX = -2, 3

function S.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.settings = db.settings or {}
    local s = db.settings
    s.off = s.off or {}
    return s
end

-- A switch: on unless it was turned off.
function S.On(key) return S.DB().off[key] ~= true end
function S.SetOn(key, on) S.DB().off[key] = (not on) or nil end

-- ---- Tabs ----
function S.TabOn(name) return name == S.LAST or S.On("tab:" .. name) end

-- `all`: the names of the tabs that exist. The saved order wins; tabs it doesn't know follow in the default order;
-- Settings is last.
function S.Order(all)
    local exists, out, seen = {}, {}, {}
    for _, n in ipairs(all) do exists[n] = true end
    local function add(n)
        if exists[n] and not seen[n] and n ~= S.LAST then seen[n] = true; out[#out + 1] = n end
    end
    local saved = S.DB().tabOrder
    if type(saved) == "table" then for _, n in ipairs(saved) do add(n) end end
    for _, n in ipairs(S.DEFAULT_ORDER) do add(n) end
    for _, n in ipairs(all) do add(n) end
    if exists[S.LAST] then out[#out + 1] = S.LAST end
    return out
end

-- Moves a tab one place up (dir -1) or down (+1) and saves the whole order. Returns true if it moved.
function S.Move(name, dir, all)
    local order = S.Order(all)
    if order[#order] == S.LAST then order[#order] = nil end
    for i, n in ipairs(order) do
        if n == name then
            local j = i + (dir < 0 and -1 or 1)
            if j < 1 or j > #order then return false end
            order[i], order[j] = order[j], order[i]
            S.DB().tabOrder = order
            return true
        end
    end
    return false
end

function S.Reset() S.DB().tabOrder = nil end

-- ---- Look ----
local function Clamp(v, low, high, default)
    v = tonumber(v)
    if not v then return default end
    return math.max(low, math.min(high, v))
end
function S.Scale() return Clamp(S.DB().scale, S.SCALE_MIN, S.SCALE_MAX, 1) end
function S.Alpha() return Clamp(S.DB().alpha, S.ALPHA_MIN, S.ALPHA_MAX, 0.97) end
function S.FontDelta() return math.floor(Clamp(S.DB().fontDelta, S.FONT_MIN, S.FONT_MAX, 0) + 0.5) end
function S.Set(key, value) S.DB()[key] = value end

-- ---- Sections other modules add ----
-- `DufforthTweaksHelper.Settings:Register("Spell values", function(parent) ... end)` (or the dot form) adds a view to
-- the Settings tab without editing Menu.lua. `build(parent)` fills `parent`, a frame as big as the view; an error in
-- it shows in the view and nothing else breaks. Register while the addon loads (before the window first opens); the
-- same name again replaces the earlier builder. Returns true when it was accepted.
S.sections = {}
function S.Register(a, b, c)
    local name, build = a, b
    if a == S then name, build = b, c end -- called as S:Register(name, build)
    if type(name) ~= "string" or name == "" or type(build) ~= "function" then return false end
    for _, sec in ipairs(S.sections) do
        if sec.name == name then sec.build = build; return true end
    end
    S.sections[#S.sections + 1] = { name = name, build = build }
    return true
end
DufforthTweaksHelper = DufforthTweaksHelper or {}
DufforthTweaksHelper.Settings = S

-- ---- Switches ----
-- The One-button helper keeps its own switch (OneButton.lua); this tab reads and writes that same one.
-- The list the Features view shows: { key, label, tip, get, set }. `where` runs after a change.
function S.Features()
    local list = {
        { key = "guideBox", label = L["Leveling guide"],
          tip = L["The whole guide: its step box, the targets and quest-item buttons, the arrow, and the pins and route lines on the maps. Off: none of it shows or updates until you turn this on again."] },
        { key = "mapPins", label = L["Map pins and route lines"], parent = "guideBox",
          tip = L["The guide's numbered pins on the world map and the minimap, and its route lines. Off: the guide stays but nothing of ours is drawn on the maps. Needs the Leveling guide on."] },
        { key = "auctionAlerts", label = L["Auction expiry alerts (Alts)"],
          tip = L["Alts: marks characters with expired, ended or soon-ending auctions and lists them first. Off: the table only counts auctions."] },
        { key = "cooldownAlerts", label = L["Profession cooldown alerts"],
          tip = L["The on-screen notice when a transmute, Mooncloth or Salt Shaker cooldown is ready. Off: Alts still lists the cooldowns."] },
    }
    local auto = DufforthTweaksHelperQuestAuto
    if auto and auto.Enabled and auto.SetEnabled then
        list[#list + 1] = { key = "questAuto", label = L["Auto accept and turn in quests"],
            tip = L["Accepts and turns in the guide's quests for you. Hold Shift to do one yourself."],
            get = function() return auto.Enabled() and true or false end, set = function(on) auto.SetEnabled(on) end }
    end
    local ob = DufforthTweaksHelperOneButton
    if ob and ob.On and ob.SetOn then
        list[#list + 1] = { key = "oneButton", label = L["One-button helper"],
            tip = L["For every class: keeps the DTH Button macro up to date and shows the next-spell icon. Off: it stops rewriting the macro, so you can edit it yourself, and the icon hides."],
            get = function() return ob.On() and true or false end, set = function(on) ob.SetOn(on) end }
    end
    local hh = DufforthTweaksHelperHealthHint
    if hh and hh.On and hh.TIPS then
        list[#list + 1] = { key = "healthHint", label = L["Health hints (low health heal, finisher)"], tip = hh.TIPS.switch,
            get = function() return hh.On() end, set = function(on) S.SetOn("healthHint", on); hh.Refresh() end }
    end
    for _, f in ipairs(list) do
        if not f.get then
            local key = f.key
            f.get = function() return S.On(key) end
            f.set = function(on) S.SetOn(key, on) end
        end
    end
    return list
end

-- The tab visibility switches, one per tab that can be hidden.
function S.HideableTabs() return { "Alts", "Class", "Professions", "Disenchant", "Zone", "Fishing" } end
