-- ForeverProbe core: safe reads, saved data with a size cap, and a small job scheduler.
-- Read-only developer probe. No chat output, no protected calls, no changed settings.
local ADDON, P = ...
P.V = 1
P.CAP = 300000
P.OURS = "DufforthTweaksHelper"
P.now, P.epoch, P.combat = 0, 0, false
P.jobs, P.timers = {}, {}

local type, pcall, pairs, ipairs, tostring = type, pcall, pairs, ipairs, tostring
local sub, gsub, find, gmatch = string.sub, string.gsub, string.find, string.gmatch
local concat, remove = table.concat, table.remove
local floor = math.floor
local G = _G

-- Secret values: never compare, join or save one. Only type() and issecretvalue() touch them.
function P.isSecret(v)
  local f = G.issecretvalue
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, v)
  return ok and r == true
end

local function typeOf(v)
  local ok, t = pcall(type, v)
  return ok and t or "?"
end
P.typeOf = typeOf

function P.tag(v)
  local t = typeOf(v)
  if t == "nil" then return "nil" end
  return t .. (P.isSecret(v) and ":S" or ":p")
end

-- Plain booleans show their value; every other plain value shows its type only.
function P.shape(v)
  local t = typeOf(v)
  if t == "nil" then return "nil" end
  if P.isSecret(v) then return t .. ":S" end
  if t == "boolean" then return v and "true" or "false" end
  return t .. ":p"
end

-- Enumerations (secrecy level, restriction state): plain numbers are saved as "n<value>".
function P.enum(v)
  local t = typeOf(v)
  if t == "number" and not P.isSecret(v) then return "n" .. floor(v) end
  return P.shape(v)
end

function P.num(v)
  if typeOf(v) == "number" and not P.isSecret(v) then return v end
end

function P.cleanErr(m)
  if typeOf(m) ~= "string" or P.isSecret(m) then return "?" end
  m = gsub(m, "^[^\n]-:%d+: ", "")
  local out, n = {}, 0
  for w in gmatch(m, "%S+") do
    n = n + 1
    if n > 14 then break end
    out[n] = (find(w, "^[%l%p]+$") and #w <= 16) and w or "?"
  end
  return concat(out, " ")
end

function P.get(path)
  local t = G
  for part in gmatch(path, "[^.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

local function idx(t, k) return t[k] end
P.idx = idx

-- One protected-call read of a global function by path; the result lands in out[label].
function P.try(out, label, path, ...)
  local f = P.get(path)
  if type(f) ~= "function" then out[label] = "nofunc"; return end
  local ok, a = pcall(f, ...)
  out[label] = ok and P.shape(a) or ("err:" .. P.cleanErr(a))
end

function P.tryE(out, label, path, ...)
  local f = P.get(path)
  if type(f) ~= "function" then out[label] = "nofunc"; return end
  local ok, a = pcall(f, ...)
  out[label] = ok and P.enum(a) or ("err:" .. P.cleanErr(a))
end

function P.field(out, label, tbl, key)
  local ok, a = pcall(idx, tbl, key)
  out[label] = ok and P.shape(a) or ("err:" .. P.cleanErr(a))
end

function P.tryM(out, label, obj, method, ...)
  local ok, f = pcall(idx, obj, method)
  if not ok or type(f) ~= "function" then out[label] = "nofunc"; return end
  local ok2, a = pcall(f, obj, ...)
  out[label] = ok2 and P.shape(a) or ("err:" .. P.cleanErr(a))
end

function P.inCombat()
  local f = G.InCombatLockdown
  if type(f) == "function" then
    local ok, r = pcall(f)
    if ok and not P.isSecret(r) then return r == true or r == 1 end
  end
  return P.combat
end

function P.ctx()
  local f = G.IsInInstance
  if type(f) == "function" then
    local ok, a, b = pcall(f)
    if ok and typeOf(b) == "string" and not P.isSecret(b) and #b < 12 then return b end
  end
  return "none"
end

function P.state() return P.inCombat() and "combat" or "ooc" end
function P.key(q, variant) return concat({ q, variant or "-", P.state(), P.ctx() }, "|") end

---------------------------------------------------------------- saved data
local function sizeOf(v)
  if P.isSecret(v) then return 0 end
  local t = type(v)
  if t == "table" then
    local s = 2
    for k, x in pairs(v) do s = s + sizeOf(k) + sizeOf(x) + 4 end
    return s
  elseif t == "string" then return #v + 4 end
  return 10
end
P.sizeOf = sizeOf

function P.initDB()
  local d = G.ForeverProbeDB
  if type(d) ~= "table" or d.v ~= P.V then d = { v = P.V, sessions = 0 } end
  G.ForeverProbeDB = d
  d.sessions = (d.sessions or 0) + 1
  d.steps = d.steps or {}
  for _, s in ipairs({ "q", "ev", "cnt", "spells", "mem", "api", "census", "cpu", "err", "build", "hint" }) do
    d[s] = d[s] or {}
  end
  d.shots = d.shots or { fights = 0, n = 0, off = false, auto = false, list = {} }
  d.bytes = sizeOf(d)
  P.db = d
  return d
end

function P.put(sec, key, v)
  local d = P.db
  if not d then return false end
  local s = d[sec]
  if not s then s = {}; d[sec] = s end
  local old = s[key]
  local delta = sizeOf(key) + sizeOf(v) - (old ~= nil and (sizeOf(key) + sizeOf(old)) or 0)
  if (d.bytes or 0) + delta > P.CAP then d.capHit = (d.capHit or 0) + 1; return false end
  d.bytes = (d.bytes or 0) + delta
  s[key] = v
  return true
end

-- Merge a sample into the saved one: "n" counts samples, differing values are joined with "|".
function P.note(sec, key, tbl)
  local old = P.db and P.db[sec] and P.db[sec][key]
  local new = { n = 1 }
  if old then
    for k, v in pairs(old) do new[k] = v end
    new.n = (old.n or 1) + 1
  end
  for k, v in pairs(tbl) do
    local o = new[k]
    if o == nil then new[k] = v
    elseif o ~= v then
      local so, sv = tostring(o), tostring(v)
      if not find(so, sv, 1, true) and #so < 60 then new[k] = so .. "|" .. sv end
    end
  end
  return P.put(sec, key, new)
end

function P.fail(name, msg)
  local old = P.db and P.db.err and P.db.err[name]
  P.put("err", name, { n = (old and old.n or 0) + 1, m = P.cleanErr(msg) })
end

function P.log(ev, extra)
  local d = P.db
  if not d then return end
  local e = { t = floor(P.now * 10) / 10, e = ev, c = P.inCombat(), x = P.ctx() }
  for k, v in pairs(extra or {}) do e[k] = v end
  local list = d.ev
  list[#list + 1] = e
  d.bytes = (d.bytes or 0) + sizeOf(e)
  while #list > 150 do d.bytes = d.bytes - sizeOf(remove(list, 1)) end
end

local function commit(item)
  if item[4] == "put" then P.put(item[1], item[2], item[3]) else P.note(item[1], item[2], item[3]) end
  if P.onCommit then pcall(P.onCommit, item[1], item[2]) end
end

-- Results of a job are held until it ends; if combat started or ended meanwhile, they are dropped.
function P.emit(sec, key, tbl, mode)
  local j = P.cur
  local item = { sec, key, tbl, mode }
  if j and not j.sticky then
    j.staged = j.staged or {}
    j.staged[#j.staged + 1] = item
  else
    commit(item)
  end
end

---------------------------------------------------------------- scheduler
function P.job(name, when, fn, opts)
  local j = { name = name, when = when, fn = fn }
  if opts then for k, v in pairs(opts) do j[k] = v end end
  P.jobs[#P.jobs + 1] = j
  return j
end

function P.after(delay, name, when, fn, opts)
  P.timers[#P.timers + 1] = { at = P.now + delay, name = name, when = when, fn = fn, opts = opts }
end

function P.dropCombatWork()
  for i = #P.jobs, 1, -1 do if P.jobs[i].when == "combat" then remove(P.jobs, i) end end
  for i = #P.timers, 1, -1 do if P.timers[i].when == "combat" then remove(P.timers, i) end end
end

local function runnable(j)
  if j.when == "any" then return true end
  local c = P.inCombat()
  if j.when == "combat" then return c end
  return not c
end

function P.run(j)
  local ep, cb = P.epoch, P.inCombat()
  P.cur, j.staged = j, nil
  local ok, ret = pcall(j.fn, j)
  P.cur = nil
  local done = true
  if not ok then
    P.fail(j.name, ret)
    j.staged = nil
  elseif P.epoch ~= ep or P.inCombat() ~= cb then
    P.db.raced = (P.db.raced or 0) + 1
    j.staged = nil
    j.tries = (j.tries or 0) + 1
    done = not (j.when ~= "combat" and j.tries < 3)
  else
    done = ret ~= false
  end
  if j.staged then
    for _, item in ipairs(j.staged) do commit(item) end
    j.staged = nil
  end
  return done
end

function P.tick()
  local due, keep = {}, {}
  for _, t in ipairs(P.timers) do
    if t.at <= P.now then due[#due + 1] = t else keep[#keep + 1] = t end
  end
  if #due > 0 then
    P.timers = keep
    for _, t in ipairs(due) do P.job(t.name, t.when, t.fn, t.opts) end
  end
  for i, j in ipairs(P.jobs) do
    if runnable(j) then
      if P.run(j) then remove(P.jobs, i) end
      return
    end
  end
end

-- Last step before the game writes the file: nothing but plain data, and under the cap.
function P.finalize()
  local d = P.db
  if not d then return end
  local function scrub(t, depth)
    for k, v in pairs(t) do
      local tv = type(v)
      if P.isSecret(v) or P.isSecret(k) or (tv ~= "table" and tv ~= "string" and tv ~= "number" and tv ~= "boolean") then
        t[k] = nil
      elseif tv == "string" and #v > 200 then t[k] = sub(v, 1, 200)
      elseif tv == "table" then
        if depth > 6 then t[k] = nil else scrub(v, depth + 1) end
      end
    end
  end
  scrub(d, 0)
  d.bytes = sizeOf(d)
  local api = d.api
  while d.bytes > P.CAP and api and api.missing and #api.missing > 20 do
    for _ = 1, 50 do remove(api.missing) end
    d.trunc = true
    d.bytes = sizeOf(d)
  end
  while d.bytes > P.CAP and #d.ev > 10 do
    for _ = 1, 10 do remove(d.ev, 1) end
    d.trunc = true
    d.bytes = sizeOf(d)
  end
  if d.bytes > P.CAP then
    d.q, d.census, d.spells, d.trunc = {}, {}, {}, true
    d.bytes = sizeOf(d)
  end
end
