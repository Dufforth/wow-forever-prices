-- One-click fishing (user, 2026-11-15): one key, a double right-click or the fishing bar's icon casts
-- Fishing, and the same key hooks the fish once the bobber has landed (the bobber is the game's soft
-- interact target). Ideas from Mastercraft's Angler (a Forever addon; its code is All Rights Reserved, so
-- nothing is copied): everything here is written for this addon.
-- Blizzard's rules: a cast needs your key press or click, so it's done by secure buttons (the game's own
-- action buttons) and override bindings, changed only out of combat. Never anything during a fight.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local F = {}
DufforthTweaksHelperFishing = F
local S = {}
DufforthTweaksHelperFishing._ = S -- private pieces shared by this module's files

F.SPELLS = { 7620, 7731, 7732, 18248 } -- Fishing ranks, lowest first
F.IS_SPELL = {}
for _, id in ipairs(F.SPELLS) do F.IS_SPELL[id] = true end
-- Lures, best first: { item, skill bonus }.
F.LURES = { { 6533, 100 }, { 6532, 75 }, { 7307, 75 }, { 6530, 50 }, { 6811, 50 }, { 6529, 25 } }
F.POLE_CLASS, F.POLE_SUBCLASS = 2, 20 -- weapon / fishing pole
F.MAIN, F.OFF = 16, 17
-- Fishing gear besides the pole goes in these slots (by the item's equip place).
F.GEAR_SLOTS = { INVTYPE_HEAD = 1, INVTYPE_FEET = 8, INVTYPE_HAND = 10, INVTYPE_TRINKET = 13 }
F.BOBBER = "35591" -- the Fishing Bobber game object
F.QUICK, F.MOVED = 0.35, 12 -- a right-click shorter than this, moving less than this, can start a double-click
F.DOUBLE_CLICK = 0.4 -- seconds for the second right-click
F.HOLD = 0.25 -- a second right-click held longer is turning the camera: it casts nothing
F.LAND = 1.5 -- at most this long after the cast the key waits for the bobber to land
F.IDLE = 90 -- seconds after the last cast: settings and weapons back
F.NEW_SESSION = 1800 -- a cast after 30 minutes away starts new counters
F.REMIND = 20 -- the "cast again" sound after this many seconds with no line out
F.BUTTON = "DufforthTweaksHelperFishButton"
F.WAIT = "DufforthTweaksHelperFishWait"
F.MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true }
-- Options and their defaults (sounds and the bar lock start off).
F.DEFAULTS = { doubleClick = true, pole = true, lure = true, food = true, loot = true, sound = true, bar = true, marker = true, timer = true,
    recap = true, lock = false, alertCatch = false, alertEscape = true, alertRemind = false }
-- Volumes while fishing (0 to 1; the game volume -1 = keep yours), and the extra keys.
F.NUMBERS = { volMaster = -1, volSFX = 1, volMusic = 0, volAmbience = 0 }
F.LURE_BUTTON, F.GEAR_BUTTON = "DufforthTweaksHelperFishLureButton", "DufforthTweaksHelperFishGearButton"
F.KEYS = { key = true, jumpKey = true, lureKey = true, gearKey = true }
F.ALERTS = { catch = { "alertCatch", "IG_QUEST_LIST_COMPLETE", 878 }, escape = { "alertEscape", "IG_QUEST_FAILED", 847 },
    remind = { "alertRemind", "READY_CHECK", 8960 } }

function S.DB()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    local db = DufforthTweaksHelperDB
    db.fishing = db.fishing or {}
    local f = db.fishing
    f.caught = f.caught or {}
    f.zones = f.zones or {}
    f.sessions = f.sessions or {}
    return f
end
F.DB = S.DB

function F.Opt(name)
    local v = S.DB()[name]
    if v == nil then return F.DEFAULTS[name] == true end
    return v == true
end

function F.Num(name)
    local v = tonumber(S.DB()[name])
    if v == nil then return F.NUMBERS[name] end
    return v
end

function F.SetNum(name, value)
    S.DB()[name] = math.floor(value * 100 + 0.5) / 100
    if F.ModeIsOn and F.ModeIsOn() then F.Reapply() end
    F.Refresh()
end

-- The jump key while fishing: Shift+Space unless you chose another one.
function F.JumpKey()
    local k = S.DB().jumpKey
    if k == nil then return "SHIFT-SPACE" end
    return k ~= "" and k or nil
end

function S.InCombat() return (InCombatLockdown and InCombatLockdown()) and true or false end
function S.Now() return (GetTime and GetTime()) or 0 end
function S.After(seconds, fn) if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) end end

function S.Call(fn, ...)
    if not fn then return nil end
    local r = { pcall(fn, ...) }
    if r[1] then return unpack(r, 2, table.maxn(r)) end
    return nil
end

-- ---- Pure rules (tested in tests/addon/fishing_sim.py) ----

-- The highest Fishing rank you know; knows(id) says whether a spell is known.
function F.KnownSpell(knows)
    for i = #F.SPELLS, 1, -1 do
        local ok, yes = pcall(knows, F.SPELLS[i])
        if ok and yes then return F.SPELLS[i] end
    end
    return nil
end

function F.IsPole(classID, subClassID)
    return tonumber(classID) == F.POLE_CLASS and tonumber(subClassID) == F.POLE_SUBCLASS
end

-- The best lure you carry; have = { [item] = count }.
function F.BestLure(have)
    for _, lure in ipairs(F.LURES) do
        if (have[lure[1]] or 0) > 0 then return lure[1], lure[2] end
    end
    return nil
end

-- The Fishing bonus an item gives, from its tooltip lines: the number on an "Equip:" line naming Fishing.
-- Works in any language (the game's own words for Fishing and Equip). Lure lines don't count.
function F.Bonus(lines, fishing, equip)
    local best = 0
    for _, text in ipairs(lines or {}) do
        if type(text) == "string" and fishing and string.find(text, fishing, 1, true)
            and (not equip or string.find(text, equip, 1, true)) then
            local n = tonumber(string.match(text, "%+%s*(%d+)") or string.match(text, "(%d+)"))
            if n and n > best then best = n end
        end
    end
    return best
end

-- What fishing gear goes on: bag = { { id, slot, bonus } }, worn = { [slot] = { id, bonus, pole } }.
-- The best pole when none is on (or a better one), and any hat, boots, gloves or trinket that beats what's on.
function F.GearPlan(bag, worn)
    local plan, count = {}, 0
    local cur = worn[F.MAIN]
    local best = cur and cur.pole and cur.bonus or -1
    for _, it in ipairs(bag) do
        if it.slot == F.MAIN and it.bonus > best then plan[F.MAIN] = it.id; best = it.bonus end
    end
    for _, it in ipairs(bag) do
        if it.slot ~= F.MAIN and it.bonus > 0 then
            local have = worn[it.slot]
            local top = math.max(have and have.bonus or 0, plan[it.slot] and plan[it.slot .. "b"] or 0)
            if it.bonus > top then plan[it.slot] = it.id; plan[it.slot .. "b"] = it.bonus end
        end
    end
    local out = {}
    for slot, id in pairs(plan) do if type(slot) == "number" then out[slot] = id; count = count + 1 end end
    return out, count
end

-- What the next press does. s = { combat, spell, pole, plan, planCount, offHand, freeSlots, channel, lure, lureInBag }.
-- Returns the action ("none", "hook", "gear", "lure", "cast") and its value or the reason for none.
function F.Action(s)
    if s.combat then return "none", "combat" end
    if not s.spell then return "none", "unknown" end
    if s.channel then return "hook" end
    if F.Opt("pole") and (s.planCount or 0) > 0 then
        if s.plan[F.MAIN] and s.offHand and (s.freeSlots or 0) < 1 then return "none", "bagsfull" end
        if s.pole or s.plan[F.MAIN] then return "gear", s.plan end
    end
    if not s.pole then return "none", "nopole" end
    if F.Opt("lure") and not s.lure and s.lureInBag then return "lure", s.lureInBag end
    if F.Opt("food") and not s.fed and s.foodInBag then return "food", s.foodInBag end
    return "cast", s.spell
end

-- The secure button's attributes for an action (the game runs them on your press).
function F.Attributes(action, value)
    if action == "cast" then return { type = "spell", spell = value, macrotext = nil } end
    if action == "gear" then
        local lines = {}
        if value[F.MAIN] then lines[1] = "/equipslot " .. F.MAIN .. " item:" .. value[F.MAIN] end -- the pole first (both hands)
        for _, slot in ipairs({ 1, 8, 10, 13 }) do
            if value[slot] then lines[#lines + 1] = "/equipslot " .. slot .. " item:" .. value[slot] end
        end
        return { type = "macro", spell = nil, macrotext = table.concat(lines, "\n") }
    end
    if action == "lure" then return { type = "macro", spell = nil, macrotext = "/use item:" .. value .. "\n/use 16" } end
    if action == "food" then return { type = "macro", spell = nil, macrotext = "/use item:" .. value } end
    return { type = nil, spell = nil, macrotext = nil }
end

-- A key with its modifiers, as the game names it ("SHIFT-F"); nil for a lone modifier.
function F.KeyName(key, alt, ctrl, shift)
    if not key or F.MODIFIERS[key] then return nil end
    return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. key
end

-- Mouse buttons have two names: clicks and IsMouseButtonDown say "Button4", bindings say "BUTTON4".
local MOUSE = { LeftButton = "BUTTON1", RightButton = "BUTTON2", MiddleButton = "BUTTON3" }
function F.MouseKey(button)
    local n = string.match(button or "", "^Button(%d+)$")
    return MOUSE[button] or (n and "BUTTON" .. n) or nil
end
function F.MouseButton(key)
    for button, name in pairs(MOUSE) do if name == key then return button end end
    local n = string.match(key or "", "^BUTTON(%d+)$")
    return n and "Button" .. n or nil
end

-- The game's settings while you fish, by name: the bobber as your interact key's target (all around you,
-- as far as a cast lands; only ever raised), its nameplate for the mark, auto loot, a louder splash.
function F.Wanted(opts, current)
    local want = {}
    if opts.interact or opts.marker then
        want.SoftTargetInteract = "3"
        if (tonumber(current("SoftTargetInteractArc")) or 2) < 2 then want.SoftTargetInteractArc = "2" end
        if (tonumber(current("SoftTargetInteractRange")) or 30) < 30 then want.SoftTargetInteractRange = "30" end
    end
    if opts.marker then want.SoftTargetIconGameObject = "1" end
    if opts.loot then want.autoLootDefault = "1" end
    if opts.sound then
        -- vol = { master (-1 keep yours), sfx, music, ambience }, 0 to 1; a volume of 0 turns that sound off
        local vol = opts.vol or { -1, 1, 0, 0 }
        local function V(x) return string.format("%.2f", math.max(0, math.min(1, x))) end
        want.Sound_EnableAllSound = "1"; want.Sound_EnableSFX = "1"; want.Sound_SFXVolume = V(vol[2])
        if vol[1] >= 0 then want.Sound_MasterVolume = V(vol[1]) end
        if vol[3] <= 0 then want.Sound_EnableMusic = "0" else want.Sound_EnableMusic = "1"; want.Sound_MusicVolume = V(vol[3]) end
        if vol[4] <= 0 then want.Sound_EnableAmbience = "0" else want.Sound_EnableAmbience = "1"; want.Sound_AmbienceVolume = V(vol[4]) end
        want.Sound_EnableDialog = "0"; want.Sound_EnableErrorSpeech = "0"
    end
    return want
end

local function Same(a, b)
    if a == nil or b == nil then return a == b end
    local x, y = tonumber(a), tonumber(b)
    if x and y then return math.abs(x - y) < 0.001 end
    return tostring(a) == tostring(b)
end
F.Same = Same

-- Applies want; saved[name] = { old, set } keeps your own value. A setting no longer wanted goes back now.
function F.ApplyCVars(want, saved, get, set)
    for name, value in pairs(want) do
        local ok, cur = pcall(get, name)
        if ok and cur ~= nil then
            local e = saved[name]
            if not e and not Same(cur, value) then
                saved[name] = { old = tostring(cur), set = value }; pcall(set, name, value)
            elseif e and not Same(e.set, value) and Same(cur, e.set) then
                e.set = value; pcall(set, name, value)
            end
        end
    end
    for name in pairs(saved) do
        if want[name] == nil then F.RestoreCVars(saved, get, set, name) end
    end
    return saved
end

-- Puts back your values: only where the setting is still ours (you may have changed it meanwhile).
function F.RestoreCVars(saved, get, set, only)
    for name, e in pairs(saved) do
        if not only or only == name then
            if type(e) ~= "table" then e = { old = e } end
            local ok, cur = pcall(get, name)
            if e.set == nil or (ok and Same(cur, e.set)) then pcall(set, name, e.old) end
            saved[name] = nil
        end
    end
end

-- A pattern for one of the game's message formats ("Requires Fishing %d" -> "^Requires Fishing (%d+)$").
function F.Pattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = string.gsub(fmt, "%%%d%$", "%%")
    p = string.gsub(p, "[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
    p = string.gsub(p, "%%d", "(%%d+)")
    p = string.gsub(p, "%%s", "(.+)")
    return "^" .. p .. "$"
end

-- ---- Counters ----
function F.NewSession(now)
    return { start = now, last = now, casts = 0, catches = 0, fish = 0, escapes = 0, waits = 0, waitN = 0, items = {},
        chests = 0, chestMoney = 0, chestItems = {} }
end

function F.Record(session, id, name, count)
    count = tonumber(count) or 1
    local row = session.items[id]
    if not row then row = { id = id, name = name, count = 0 }; session.items[id] = row end
    row.count = row.count + count
    if name and name ~= "" then row.name = name end
    session.fish = session.fish + count
end

function F.PerHour(session, now)
    local seconds = math.max(60, (now or session.last) - session.start)
    return session.catches * 3600 / seconds
end

-- Rows sorted by count, then name; value = count x price(id) (auction house, else what a vendor pays).
function F.Rows(items, price)
    local rows, total = {}, 0
    for id, row in pairs(items) do
        local value = (price(id) or 0) * row.count
        total = total + value
        rows[#rows + 1] = { id = id, name = row.name or ("item " .. id), count = row.count, value = value }
    end
    table.sort(rows, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return rows, total
end
