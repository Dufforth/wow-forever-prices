-- Event wiring and the automatic flow: login tests, combat samples, post-fight reads.
local ADDON, P = ...
local type, pcall, pairs, ipairs = type, pcall, pairs, ipairs
local sub, concat = string.sub, table.concat
local floor = math.floor
local G = _G
local C = P.checks
local H = {}

local function states()
  local out, f = {}, P.get("C_RestrictedActions.GetAddOnRestrictionState")
  for t = 0, 5 do
    local n
    if type(f) == "function" then
      local ok, r = pcall(f, t)
      n = ok and P.num(r) or nil
    end
    out[#out + 1] = n and floor(n) or "S"
  end
  return concat(out, ",")
end

local function count(key)
  local d = P.db
  local n = (d.cnt[key] or 0)
  if n < 1000000 then P.put("cnt", key, n + 1) end
end
P.count = count

---------------------------------------------------------------- what counts as done
function P.checkLogin()
  local d = P.db
  local api, fr, tb = d.api.result, d.census.frames, d.census.tables
  local hasMem = d.steps.memlogin
  if api and api.done and fr and (fr.done or fr.err) and tb and tb.done and hasMem then d.steps.login = true end
end

function P.onCommit(sec, key)
  local d = P.db
  if sec == "q" then
    if sub(key, 1, 11) == "Q3|-|combat" then
      d.steps.fightn = (d.steps.fightn or 0) + 1
      if d.steps.fightn >= 2 then d.steps.fight = true end
      local ctx = key:match("|([^|]*)$")
      if ctx == "party" or ctx == "raid" then d.steps.dungeon = true end
    elseif sub(key, 1, 3) == "Q7|" and sub(key, 1, 9) ~= "Q7|target" and key:find("|combat|", 1, true) then
      d.steps.other = true
    elseif sub(key, 1, 9) == "Q12|post|" then
      d.steps.post = true
    end
  elseif sec == "mem" then
    if key == "login" then d.steps.memlogin = true elseif key == "request" or key == "auto" then d.steps.mem = true end
  end
  P.checkLogin()
end

---------------------------------------------------------------- jobs
local function makeFrames()
  local plain = CreateFrame("Frame")
  P.plainf = plain
  P.fs = plain:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  local sb = CreateFrame("StatusBar", nil, plain)
  sb:SetMinMaxValues(0, 100)
  P.sb = sb
  local ok, btn = pcall(CreateFrame, "Button", nil, plain, "SecureActionButtonTemplate")
  if ok then P.secbtn = btn end
end

local function queueBaseline()
  for _, name in ipairs({ "q15", "q1", "q3", "q4", "q5", "q6", "q7", "q9", "q11", "q13", "q14" }) do
    P.job(name, "ooc", C[name])
  end
  P.job("q10", "ooc", P.q10)
  P.job("q12", "ooc", C.q12, { arg = "ooc" })
end

local function queueLogin()
  P.job("frames", "ooc", makeFrames, { sticky = true })
  P.after(4, "mem_login", "ooc", P.mem.login, { sticky = true })
  P.after(4, "build", "any", function()
    local f = G.GetBuildInfo
    if type(f) == "function" then
      local ok, v, b, dt, toc = pcall(f)
      if ok then
        P.put("build", "info", { version = P.isSecret(v) and "?" or tostring(v), build = P.isSecret(b) and "?" or tostring(b),
          date = P.isSecret(dt) and "?" or tostring(dt), toc = P.num(toc) or "?" })
      end
    end
  end, { sticky = true })
  P.after(4, "cpu", "any", P.cpuCheck, { sticky = true })
  P.after(4, "walk", "any", P.walkJob, { sticky = true })
  P.after(4, "frame_census", "any", P.frameJob, { sticky = true })
  P.after(4, "census", "any", P.censusJob, { sticky = true })
  P.after(4, "baseline", "any", queueBaseline, { sticky = true })
  P.after(10, "prof_start", "ooc", P.profStart, { sticky = true })
  P.after(6, "hint_create", "ooc", function() if P.hint then P.hint.ensure() end end, { sticky = true })
  P.after(330, "mem_auto", "ooc", function() P.mem.sample("auto") end, { sticky = true })
end

local function scheduleSample(delay)
  P.after(delay, "sample", "any", function()
    if P.inCombat() and (P.sampleN or 0) < 6 then
      P.sampleN = (P.sampleN or 0) + 1
      P.queueCombatSample()
      scheduleSample(P.sampleN < 3 and 1.5 or 5)
    end
  end, { sticky = true })
end

---------------------------------------------------------------- events
function H.PLAYER_LOGIN()
  P.initDB()
  local s = P.db.steps
  if s.login and P.db.sessions >= 2 then s.reload = true end -- a new session after saved data: the reload happened
  if P.uiCreate then pcall(P.uiCreate) end
end

function H.PLAYER_ENTERING_WORLD()
  if not P.db then return end
  P.seen = P.seen or {}
  local ctx = P.ctx()
  if not P.chain then
    P.chain, P.seen[ctx] = true, true
    queueLogin()
  elseif not P.seen[ctx] then
    P.seen[ctx] = true
    P.after(3, "baseline_ctx", "any", queueBaseline, { sticky = true })
  end
end

function H.PLAYER_REGEN_DISABLED()
  if not P.db then return end
  P.combat, P.epoch = true, P.epoch + 1
  local ctx = P.ctx()
  local n = (P.db.cnt["fight|" .. ctx] or 0) + 1
  P.put("cnt", "fight|" .. ctx, n)
  local o = {}
  P.try(o, "can_access_handler", "canaccesssecrets")
  P.emit("q", P.key("Q13", "handler"), o)
  P.log("RD", { s = states() })
  if n <= 5 then P.sampleN = 0; scheduleSample(0.3) end
  if P.hint then pcall(P.hint.onCombat, true) end
end

function H.PLAYER_REGEN_ENABLED()
  if not P.db then return end
  P.combat, P.epoch = false, P.epoch + 1
  P.log("RE", { s = states() })
  P.dropCombatWork()
  P.after(0.3, "post_q3", "ooc", C.q3)
  P.after(0.6, "post_q4", "ooc", C.q4)
  P.after(1.6, "post_q12", "ooc", C.q12, { arg = "post" })
  if P.hint then pcall(P.hint.ensure); pcall(P.hint.onCombat, false) end
end

function H.ADDON_RESTRICTION_STATE_CHANGED(kind, state)
  if not P.db then return end
  P.log("ARS", { a = P.enum(kind), b = P.enum(state), s = states() })
end

function H.ENCOUNTER_START() if P.db then P.log("ES", { s = states() }) end end
function H.ENCOUNTER_END() if P.db then P.log("EE", { s = states() }) end end

local function unitClass(u)
  if P.isSecret(u) then return "secret" end
  if type(u) ~= "string" then return "other" end
  if u == "player" then return "player" end
  if u == "target" then return "target" end
  if sub(u, 1, 9) == "nameplate" then return "nameplate" end
  if sub(u, 1, 5) == "party" then return "party" end
  if sub(u, 1, 4) == "raid" then return "raid" end
  if sub(u, 1, 3) == "pet" then return "pet" end
  return "other"
end

function H.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if not P.db then return end
  local id = P.isSecret(spellID) and "secretid" or "plainid"
  count(concat({ "q8", P.state(), unitClass(unit), id }, "|"))
end

function H.CHAT_MSG_SYSTEM(text)
  if not P.db then return end
  count(concat({ "q9", "system_msg", P.ctx(), P.isSecret(text) and "secret" or "plain" }, "|"))
end

function H.COMBAT_LOG_EVENT_UNFILTERED()
  if not P.db then return end
  P.clog = (P.clog or 0) + 1
  count(concat({ "q9", "combatlog_event", P.state(), P.ctx() }, "|"))
  if P.clog > 300 and P.ev then pcall(P.ev.UnregisterEvent, P.ev, "COMBAT_LOG_EVENT_UNFILTERED") end
end

local function hintEvent(event, unit)
  if not (P.hwin and P.hwin:IsShown()) then return end
  if unit == nil then count(concat({ "q16", "event", event, P.state() }, "|"))
  else count(concat({ "q16", "event", event, unitClass(unit), P.state() }, "|")) end
  if P.hint then pcall(P.hint.onEvent) end
end
function H.UNIT_HEALTH(unit) if P.db then hintEvent("UNIT_HEALTH", unit) end end
function H.UNIT_MAXHEALTH(unit) if P.db then hintEvent("UNIT_MAXHEALTH", unit) end end
function H.PLAYER_TARGET_CHANGED() if P.db then hintEvent("PLAYER_TARGET_CHANGED") end end

function H.PLAYER_LOGOUT()
  if P.prof and P.prof.on then pcall(P.prof.finish, "logout") end
  P.finalize()
end

---------------------------------------------------------------- frame
local ev = CreateFrame("Frame")
P.ev = ev
ev:RegisterEvent("PLAYER_LOGIN")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "ADDON_RESTRICTION_STATE_CHANGED", "ENCOUNTER_START", "ENCOUNTER_END", "UNIT_SPELLCAST_SUCCEEDED",
  "CHAT_MSG_SYSTEM", "COMBAT_LOG_EVENT_UNFILTERED" }) do
  local ok, err = pcall(ev.RegisterEvent, ev, e)
  if not ok then P.regFail = (P.regFail or "") .. e .. ";" end
end

ev:SetScript("OnEvent", function(_, event, ...)
  local h = H[event]
  if h then
    local ok, err = pcall(h, ...)
    if not ok and P.db then P.fail("event:" .. event, err) end
  end
end)

local acc, ui = 0, 0
ev:SetScript("OnUpdate", function(_, elapsed)
  if P.prof and P.prof.on then P.prof.frame() end
  acc = acc + elapsed
  if acc < 0.1 then return end
  P.now, acc = P.now + acc, 0
  if P.db then pcall(P.tick) end
  ui = ui + 1
  if ui >= 10 then ui = 0; if P.uiRefresh then pcall(P.uiRefresh) end end
end)
