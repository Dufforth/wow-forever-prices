-- Saved data, errors, events and the list of features. No feature logic here.
local ADDON, ns = ...

-- ---- Saved data: a version number and one step per version; never reset ----
ns.DB_VERSION = 2
local MIGRATE = {
    [1] = function(db) -- 1 -> 2: the window place moved into its own table
        db.window = { x = db.x, y = db.y }
        db.x, db.y = nil, nil
    end,
}

-- Returns the data ready to use, and the error when a step failed (the data then stays at the version it reached).
function ns.OpenDB(saved)
    local db = type(saved) == "table" and saved or { version = ns.DB_VERSION }
    db.version = db.version or 1
    local failed
    while MIGRATE[db.version] and not failed do
        local ok, err = pcall(MIGRATE[db.version], db)
        if ok then db.version = db.version + 1 else failed = err end
    end
    db.window = db.window or {}
    db.settings = db.settings or {}
    return db, failed
end

-- ---- Errors: one feature's error is reported by the game and does not stop the others ----
function ns.Try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
    return ok
end

-- ---- Many events, one redraw: returns a function that runs fn once on the next frame ----
function ns.Once(fn)
    local waiting = false
    local function Run()
        waiting = false
        ns.Try(fn)
    end
    return function()
        if waiting then return end
        waiting = true
        C_Timer.After(0, Run)
    end
end

-- ---- Events a feature listens to only between Start and Stop. `units`: event -> unit, filtered by the game ----
function ns.Events(handler, events, units)
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, ...) ns.Try(handler, ...) end)
    local group = {}
    function group.Start()
        for _, event in ipairs(events) do frame:RegisterEvent(event) end
        for event, unit in pairs(units or {}) do frame:RegisterUnitEvent(event, unit) end
    end
    function group.Stop() frame:UnregisterAllEvents() end
    return group
end

-- ---- Features: { key, title, note, Build(page), Start(), Stop() }; each in its own file, shown as one tab ----
ns.features = {}
function ns.Feature(feature) ns.features[#ns.features + 1] = feature end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    ns.db, ns.dbError = ns.OpenDB(TemplateDB)
    TemplateDB = ns.db
end)
