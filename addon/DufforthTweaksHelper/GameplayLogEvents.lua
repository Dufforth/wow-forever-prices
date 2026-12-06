-- Gameplay log, part 3: bringing in the class fight logs (once per character) and the game's events. Part of
-- GameplayLog.lua (see there for the saved data).

local GL = DufforthTweaksHelperGameplayLog

-- ---- Bringing in the class fight logs (once per character) ----
-- Their casts are strings "<seconds> <spell> k:value ..." with one-letter keys (a spell name may have "Word:" in it,
-- and a value may have spaces: "p:Holy Strike").
function GL.ParseCast(text)
    local t, rest = string.match(tostring(text), "^%s*(-?[%d%.]+) (.+)$")
    if not t then return nil end
    return tonumber(t), string.match(rest, "^(.-)%s%a:") or rest
end

function GL.FromClassFight(old)
    local f = { at = old.at or 0, sec = old.seconds or 0, lvl = old.level, zone = old.zone, result = old.result == "died" and "died" or "won",
        enemies = math.max(1, old.enemies or old.enemiesMax or 1), casts = {}, seq = {}, times = {}, kills = 0, xp = 0,
        pet = old.pet and true or nil, dmg = old.damageTotal, taken = old.damageTaken, takenBy = old.takenBy, from = "class log" }
    for _, line in ipairs(old.casts or {}) do
        local t, spell = GL.ParseCast(line)
        if spell then
            f.casts[spell] = (f.casts[spell] or 0) + 1
            if #f.seq < GL.SEQ then f.seq[#f.seq + 1] = spell end
            if f.casts[spell] <= GL.TIMES then
                f.times[spell] = (f.times[spell] and f.times[spell] .. "," or "") .. string.format("%.1f", math.max(0, t))
            end
        end
    end
    local by = {}
    for k, v in pairs(old.spellDamage or {}) do if type(v) == "number" then by[k] = math.floor(v + 0.5) end end
    f.dmgBy = next(by) and by or nil
    f.open = table.concat({ f.seq[1], f.seq[2], f.seq[3] }, ">")
    f.seq = table.concat(f.seq, ",")
    return f
end

function GL.Migrate()
    local c = GL.Current()
    local key = GL.game.characterKey()
    if not (c and key) then return 0 end
    local db, moved = DufforthTweaksHelperDB or {}, 0
    for _, source in ipairs({ "hunter", "paladin" }) do
        local log = db[source] and db[source].fights
        if not c.migrated[source] and type(log) == "table" then
            local mine = {}
            for _, old in ipairs(log) do if old.character == key then mine[#mine + 1] = old end end
            table.sort(mine, function(a, b) return (a.at or 0) < (b.at or 0) end)
            for _, old in ipairs(mine) do GL.Record(c, GL.FromClassFight(old)); moved = moved + 1 end
            c.migrated[source] = true
        end
    end
    return moved
end

-- ---- Events ----
function GL.OnEvent(_, event, a, b, c)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        GL.Current()
        GL.state.xp = nil
        GL.XP()
        GL.state.lastActive = GL.game.now()
        if event == "PLAYER_LOGIN" then GL.Migrate() end
        return
    end
    if not GL.DB().on then return end
    if event == "PLAYER_REGEN_DISABLED" then GL.FightStart()
    elseif event == "PLAYER_REGEN_ENABLED" then GL.FightEnd()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a == "player" then GL.Cast(c and GL.game.spellName(c)) end
    elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then GL.XP()
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then GL.KillMessage(a)
    elseif event == "PLAYER_DEAD" then GL.Died()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then GL.Alive()
    elseif event == "QUEST_ACCEPTED" then GL.Quest("accepted", b or a)
    elseif event == "QUEST_TURNED_IN" then GL.Quest("turned", a)
    elseif event == "QUEST_REMOVED" then GL.Quest("removed", a)
    elseif event == "UI_ERROR_MESSAGE" then GL.Error(type(a) == "string" and a or b)
    end
end

local function Guarded(f)
    return function(...)
        local ok, err = pcall(f, ...)
        if not ok then
            local g = GL.DB()
            g.errors = g.errors or {}
            local key = tostring(err)
            g.errors[key] = (g.errors[key] or 0) + 1
        end
    end
end

if CreateFrame then
    local frame = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_DEAD",
        "PLAYER_ALIVE", "PLAYER_UNGHOST", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "UI_ERROR_MESSAGE" }) do
        if frame.RegisterEvent then pcall(frame.RegisterEvent, frame, e) end
    end
    frame:SetScript("OnEvent", Guarded(GL.OnEvent))
    local tick, sample = 0, 0
    local onTick, onSample = Guarded(GL.Tick), Guarded(GL.Sample)
    frame:SetScript("OnUpdate", function(_, delta)
        tick, sample = tick + delta, sample + delta
        if sample >= 0.5 then onSample(sample); sample = 0 end
        if tick >= GL.TICK then tick = 0; onTick() end
    end)
end
