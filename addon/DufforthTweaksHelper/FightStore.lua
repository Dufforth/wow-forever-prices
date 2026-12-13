-- Saved fight logs, kept small in memory. Every class module saves its fights in DufforthTweaksHelperDB[class].fights
-- (hundreds of small tables each). A character plays one class, so at login the other classes' fights are stored as
-- one text each (DufforthTweaksHelperDB[class].fightsCold = { v = 1, n = count, s = text }) and the played class's
-- are read back into tables. Nothing is dropped: the text holds every fight, and the class limits (FIGHTS_KEPT in each
-- class file) still apply when a fight is added.
--
-- Safety: a class is stored as text only after the text was read back and compared with the original, fight by fight.
-- If anything fails (a value that cannot be written, a mismatch) its tables are left as they were. This is a one-way
-- upgrade (DufforthTweaksHelperDB.storeVersion = 1): an older addon version ignores the text and starts that class's
-- log empty, so do not go back to a version older than 4.38.4 with logs you want to keep.
-- tools/sv_thaw.py runs this same file to read the text back for the analysis scripts.

local Store = {}
DufforthTweaksHelperFightStore = Store

Store.VERSION = 1
Store.CLASSES = { "warrior", "druid", "hunter", "paladin", "shaman", "rogue", "priest", "warlock" }

-- ---- Writing a table as text that loadstring reads back ----
local RESERVED = {}
for word in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
    RESERVED[word] = true
end

local function Number(v)
    if v ~= v then error("not a number value") end
    if v == math.huge then return "1/0" elseif v == -math.huge then return "-1/0" end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.17g", v)
end

local function Put(v, out, depth)
    local t = type(v)
    if t == "number" then out[#out + 1] = Number(v)
    elseif t == "string" then out[#out + 1] = string.format("%q", v)
    elseif t == "boolean" then out[#out + 1] = v and "true" or "false"
    elseif t == "table" then
        if depth > 40 then error("table too deep") end
        out[#out + 1] = "{"
        local n = 0
        while v[n + 1] ~= nil do
            n = n + 1
            Put(v[n], out, depth + 1)
            out[#out + 1] = ","
        end
        for k, x in pairs(v) do
            local tk = type(k)
            if not (tk == "number" and k >= 1 and k <= n and k == math.floor(k)) then
                if tk == "string" and k:match("^[%a_][%w_]*$") and not RESERVED[k] then out[#out + 1] = k .. "="
                elseif tk == "string" or tk == "number" or tk == "boolean" then
                    out[#out + 1] = "["
                    Put(k, out, depth + 1)
                    out[#out + 1] = "]="
                else error("a key of type " .. tk) end
                Put(x, out, depth + 1)
                out[#out + 1] = ","
            end
        end
        out[#out + 1] = "}"
    else error("a value of type " .. t) end
end

function Store.Serialize(v)
    local out = {}
    Put(v, out, 0)
    return table.concat(out)
end

function Store.Deserialize(text)
    local fn, err = loadstring("return " .. text)
    if not fn then error(err) end
    return fn()
end

-- Two values equal in structure and content (numbers by value).
function Store.Same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Store.Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- ---- One class ----
-- Fights back into tables (cold text first, then any fights added since). Returns true when nothing is left cold.
function Store.Thaw(o)
    local cold = o.fightsCold
    if type(cold) ~= "table" then return true end
    local ok, list = pcall(Store.Deserialize, cold.s)
    if not ok or type(list) ~= "table" or (cold.n and #list ~= cold.n) then
        o.coldError = tostring(ok and "the stored fights do not read back" or list):sub(1, 120)
        return false -- the text stays as it is; a later login tries again
    end
    local now = o.fights or {}
    for _, f in ipairs(now) do list[#list + 1] = f end
    o.fights, o.fightsCold, o.coldError = list, nil, nil
    return true
end

-- Fights to text, only when the text reads back identical. Returns true when the class is cold (or had nothing to store).
function Store.Freeze(o)
    local fights = o.fights
    if type(fights) ~= "table" or #fights == 0 then return type(o.fightsCold) ~= "table" or o.coldError == nil end -- already stored
    if type(o.fightsCold) == "table" and not Store.Thaw(o) then return false end
    fights = o.fights
    local ok, text = pcall(Store.Serialize, fights)
    if not ok then o.coldError = tostring(text):sub(1, 120); return false end
    local ok2, back = pcall(Store.Deserialize, text)
    if not (ok2 and type(back) == "table" and #back == #fights and Store.Same(fights, back)) then
        o.coldError = "the stored text did not match"
        return false
    end
    o.fightsCold, o.fights, o.coldError = { v = Store.VERSION, n = #fights, s = text }, {}, nil
    return true
end

-- ---- The whole database ----
-- keep = the class key whose fights stay as tables (the one you play); every other class goes cold.
function Store.Upgrade(db, keep)
    if type(db) ~= "table" then return end
    for _, class in ipairs(Store.CLASSES) do
        local o = db[class]
        if type(o) == "table" then
            if class == keep then Store.Thaw(o) else Store.Freeze(o) end
        end
    end
    db.storeVersion = Store.VERSION
end

-- Every class back into tables (for the analysis scripts).
function Store.ThawAll(db)
    for _, class in ipairs(Store.CLASSES) do
        if type(db and db[class]) == "table" then Store.Thaw(db[class]) end
    end
end

local function PlayerClass()
    if not UnitClass then return nil end
    local _, token = UnitClass("player")
    return type(token) == "string" and token:lower() or nil
end

if CreateFrame then
    local frame = CreateFrame("Frame")
    pcall(frame.RegisterEvent, frame, "PLAYER_LOGIN")
    frame:SetScript("OnEvent", function()
        local ok, err = pcall(Store.Upgrade, DufforthTweaksHelperDB, PlayerClass())
        if not ok then Store.lastError = err end
    end)
end
