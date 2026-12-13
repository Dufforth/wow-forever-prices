-- Memory, CPU, the API name walk, the frame count and the table census.
-- Long jobs return false until they finish, so the scheduler spreads them over many ticks.
local ADDON, P = ...
local type, pcall, pairs, ipairs, next = type, pcall, pairs, ipairs, next
local sub, find = string.sub, string.find
local floor, min = math.floor, math.min
local remove, sort = table.remove, table.sort
local G = _G
local M = {}
P.mem = M

local function r1(x) return x and floor(x * 10 + 0.5) / 10 or nil end
local function pnum(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, r = pcall(f, ...)
  return ok and P.num(r) or nil
end

local function readMem()
  pcall(G.UpdateAddOnMemoryUsage or error)
  local get = G.GetAddOnMemoryUsage
  local r = { ours = pnum(get, P.OURS), probe = pnum(get, ADDON) }
  local n = pnum(P.get("C_AddOns.GetNumAddOns"))
  if n and type(get) == "function" then
    local sum = 0
    for i = 1, min(n, 1000) do sum = sum + (pnum(get, i) or 0) end
    r.total = sum
  end
  local ok, c = pcall(G.collectgarbage, "count")
  r.lua = ok and P.num(c) or nil
  return r
end

-- One reading before and after one full collection. The collection only runs out of combat.
function M.sample(kind)
  local s = { k = kind, at = floor(P.now) }
  s.ts = pnum(G.GetServerTime) or "not found"
  local okv, ver = pcall(P.get("C_AddOns.GetAddOnMetadata") or error, P.OURS, "Version")
  s.ver = (okv and type(ver) == "string" and not P.isSecret(ver) and #ver < 20) and ver or "not found"
  local a = readMem()
  s.o0, s.p0, s.t0, s.l0 = r1(a.ours), r1(a.probe), r1(a.total), r1(a.lua)
  if P.inCombat() then
    s.gc = "skipped-combat"
  else
    local ok = pcall(G.collectgarbage, "collect")
    s.gc = ok and "ok" or "err"
    local b = readMem()
    s.o1, s.p1, s.t1, s.l1 = r1(b.ours), r1(b.probe), r1(b.total), r1(b.lua)
  end
  local cpu = pnum(G.GetAddOnCPUUsage, P.OURS)
  if cpu then s.cpu = r1(cpu) end
  local list = P.db.mem
  if #list >= 20 then remove(list, 1) end
  list[#list + 1] = s
  P.db.bytes = P.sizeOf(P.db)
  if P.onCommit then pcall(P.onCommit, "mem", kind) end
end

function M.login() M.sample("login") end
function M.request() M.sample("request") end

-- CPU: only readable when the game's own script profiling is already on. Never changed here.
function P.cpuCheck()
  local o = {}
  local ok, cv = pcall(P.get("C_CVar.GetCVar") or error, "scriptProfile")
  o.script_profile = (ok and type(cv) == "string" and not P.isSecret(cv) and #cv < 6) and cv or "?"
  o.functions = (type(G.GetAddOnCPUUsage) == "function" and type(G.UpdateAddOnCPUUsage) == "function") and "present" or "missing"
  if o.script_profile == "1" then
    pcall(G.UpdateAddOnCPUUsage or error)
    o.ours_ms = r1(pnum(G.GetAddOnCPUUsage, P.OURS))
  else
    o.available = false
    o.note = "needs the scriptProfile setting; not changed"
  end
  P.put("cpu", "info", o)
end

---------------------------------------------------------------- API name walk
local STEP = 40
function P.walkJob(j)
  local s = j.s
  local names, ghosts = P.names or {}, P.ghosts or {}
  if not s then
    s = { i = 0, missing = {}, wrong = {}, extra = {} }
    j.s = s
    P.walk = s
  end
  local total = #names + #ghosts
  local stop = min(s.i + STEP, total)
  for i = s.i + 1, stop do
    local isGhost = i > #names
    local nm = isGhost and ghosts[i - #names] or names[i]
    local ok, v = pcall(P.get, nm)
    local t = ok and P.typeOf(v) or "error"
    if isGhost then
      if t ~= "nil" and t ~= "error" then s.extra[nm] = t end
    elseif t == "nil" then
      if #s.missing < 800 then s.missing[#s.missing + 1] = nm end
    elseif t ~= "function" then
      s.wrong[nm] = t
    end
  end
  s.i = stop
  if stop < total then return false end
  P.put("api", "result", { checked = #names, ghosts = #ghosts, missing = s.missing, wrong = s.wrong,
    extra = s.extra, build = P.namesBuild or "?", done = true })
  P.walk = nil
  if P.onCommit then pcall(P.onCommit, "api", "result") end
end

---------------------------------------------------------------- frames created
function P.frameJob(j)
  local s = j.s
  if not s then s = { total = 0, ours = 0, regions = 0, types = {} }; j.s = s end
  local enum = G.EnumerateFrames
  if type(enum) ~= "function" then P.put("census", "frames", { err = "nofunc" }); return end
  local f = s.cur
  for _ = 1, 1500 do
    local ok, nxt = pcall(enum, f)
    if not ok or not nxt then
      P.put("census", "frames", { total = s.total, ours = s.ours, regions = s.regions, types = s.types, done = true })
      return
    end
    f = nxt
    s.total = s.total + 1
    local okn, nm = pcall(f.GetName, f)
    if okn and type(nm) == "string" and not P.isSecret(nm) and sub(nm, 1, 8) == "Dufforth" then
      s.ours = s.ours + 1
      local okr, nr = pcall(f.GetNumRegions, f)
      if okr and P.num(nr) then s.regions = s.regions + nr end
      local okt, ty = pcall(f.GetObjectType, f)
      if okt and type(ty) == "string" and not P.isSecret(ty) then s.types[ty] = (s.types[ty] or 0) + 1 end
    end
  end
  s.cur = f
  return false
end

---------------------------------------------------------------- global table sizes
local function label(g, k)
  if type(k) == "string" and find(k, "^[a-z][%w_]*$") and #k <= 24 then return g .. "." .. k end
  return g .. ".other"
end

local function startCensus()
  local s = { roots = {}, seen = {}, res = {}, nodes = 0 }
  for g, v in pairs(G) do
    if type(g) == "string" and sub(g, 1, 8) == "Dufforth" and type(v) == "table" then
      for k, child in pairs(v) do
        if type(child) == "table" then s.roots[#s.roots + 1] = { l = label(g, k), t = child } end
      end
    end
  end
  return s
end

function P.censusJob(j)
  local s = j.s
  if not s then s = startCensus(); j.s = s end
  local budget = 4000
  while budget > 0 do
    local cur = s.cur
    if not cur then
      local root = remove(s.roots)
      if not root then break end
      if not s.seen[root.t] then
        s.seen[root.t] = true
        s.cur = { l = root.l, stack = { { t = root.t } }, tables = 1, entries = 0, bytes = 0 }
      end
    else
      local top = cur.stack[#cur.stack]
      if not top then
        local r = s.res[cur.l] or { tables = 0, entries = 0, bytes = 0 }
        r.tables, r.entries, r.bytes = r.tables + cur.tables, r.entries + cur.entries, r.bytes + cur.bytes
        s.res[cur.l] = r
        s.cur = nil
      else
        local k, v = next(top.t, top.k)
        if k == nil then remove(cur.stack)
        else
          top.k = k
          budget = budget - 1
          cur.entries = cur.entries + 1
          s.nodes = s.nodes + 1
          if type(k) == "string" then cur.bytes = cur.bytes + #k end
          local tv = type(v)
          if tv == "string" then cur.bytes = cur.bytes + #v
          elseif tv == "table" and not s.seen[v] then
            s.seen[v] = true
            cur.tables = cur.tables + 1
            cur.stack[#cur.stack + 1] = { t = v }
          end
        end
      end
    end
    if s.nodes > 600000 then s.truncated = true; s.roots = {}; s.cur = nil; break end
  end
  if s.cur or #s.roots > 0 then return false end
  local rows = {}
  for l, r in pairs(s.res) do rows[#rows + 1] = { l = l, t = r.tables, e = r.entries, b = r.bytes } end
  sort(rows, function(a, b) return a.b + a.e * 16 > b.b + b.e * 16 end)
  for i = #rows, 13, -1 do rows[i] = nil end
  P.put("census", "tables", { rows = rows, found = #rows > 0, truncated = s.truncated or false, done = true })
  if P.onCommit then pcall(P.onCommit, "census", "tables") end
end

---------------------------------------------------------------- who makes the garbage (5 minutes, then everything is put back)
-- Wraps the repeating entry points of the main addon (frame scripts and the functions in its global tables) with
-- a counter: calls and KB allocated (collectgarbage("count") before and after). Nothing is read or changed
-- otherwise. C_Timer callbacks cannot be reached this way: that would need a hook on a Blizzard function.
local gc, rawget, rawset = collectgarbage, rawget, rawset
local SECONDS, STEP, MAXENT, MAXCALLS, MAXNODES, PERROOT = 300, 30, 4000, 4000000, 120000, 3000
local Z = { on = false, ents = {}, nent = 0, depth = 0, kid = {}, items = {}, calls = 0, gross = 0, freed = 0, last = 0, mem = {},
  meta = { skipped = 0 } }
P.prof = Z
local kid, stk = Z.kid, {}

local function entry(key, kind)
  local e = Z.ents[key]
  if e then return e end
  if Z.nent >= MAXENT then key, kind = "overflow", "o"; e = Z.ents[key]; if e then return e end end
  e = { k = kind, n = 0, i = 0, x = 0, m = 0, g = 0, key = key }
  Z.ents[key] = e
  Z.nent = Z.nent + 1
  return e
end

-- Inclusive KB = everything allocated during the call; exclusive = inclusive minus the wrapped calls inside it.
-- A call during which a collection ran gives a negative difference: counted in "g", not in the KB.
local function finish(e, my, c0, ...)
  local d = gc("count") - c0
  local kids = kid[my] or 0
  local who = stk[my - 1] -- the wrapped entry that called this one (nil: called by the game)
  Z.depth = my - 1
  local n = e.n + 1
  e.n = n
  if n % 32 == 0 then -- every 32nd call: who is calling
    local cs = e.cs
    if not cs then cs = {}; e.cs = cs end
    local ck = who and who.key or "-"
    cs[ck] = (cs[ck] or 0) + 1
  end
  if d < 0 then e.g = e.g + 1
  else
    local own = d - kids
    if own < 0 then own = 0 end
    e.i, e.x = e.i + d, e.x + own
    if d > e.m then e.m = d; e.mc = who and who.key or "-" end
    if my > 1 then kid[my - 1] = (kid[my - 1] or 0) + d end
  end
  return ...
end

local function wrapFn(orig, e)
  return function(...)
    if not Z.on then return orig(...) end
    local my = Z.depth + 1
    Z.depth, kid[my], stk[my] = my, 0, e
    Z.calls = Z.calls + 1
    return finish(e, my, gc("count"), orig(...))
  end
end

local function wrapEvent(orig, label)
  local per = {}
  return function(self, event, ...)
    if not Z.on then return orig(self, event, ...) end
    local nm = (type(event) == "string" and #event < 40 and find(event, "^[%u%d_]+$")) and event or "OTHER"
    local e = per[nm]
    if not e then e = entry("e:" .. label .. "." .. nm, "e"); per[nm] = e end
    local my = Z.depth + 1
    Z.depth, kid[my], stk[my] = my, 0, e
    Z.calls = Z.calls + 1
    return finish(e, my, gc("count"), orig(self, event, ...))
  end
end

local function bad(name) return find(name, "Macro") or find(name, "Bind") or find(name, "Secure") or find(name, "OneButton") end
local function short(g) return g == "DufforthTweaksHelper" and "Core" or (g:gsub("^DufforthTweaksHelper", "")) end
local function plainKey(k) return type(k) == "string" and #k <= 24 and find(k, "^[%a_][%w_]*$") end

local function isFrame(v)
  local ok, r = pcall(function() return type(v.GetScript) == "function" and type(v.SetScript) == "function" and type(v.IsProtected) == "function" end)
  return ok and r
end

-- Only frames reachable from the main addon's own global tables, never protected or Blizzard-named ones.
local function wantFrame(f)
  local ok, prot = pcall(f.IsProtected, f)
  if not ok or prot == true then return false end
  if type(f.IsForbidden) == "function" then
    local okf, forb = pcall(f.IsForbidden, f)
    if not okf or forb then return false end
  end
  local okn, nm = pcall(f.GetName, f)
  if not okn or P.isSecret(nm) then return false end
  if nm ~= nil and (type(nm) ~= "string" or sub(nm, 1, 8) ~= "Dufforth" or bad(nm)) then return false end
  return true
end

local function discover()
  local frames, funcs, seen, queue, head, nodes, used, cut = {}, {}, {}, {}, 1, 0, {}, 0
  for g, v in pairs(G) do
    if type(g) == "string" and sub(g, 1, 8) == "Dufforth" and type(v) == "table" and not bad(g)
      and not find(g, "Data") and not find(g, "DB$") and g ~= "DufforthTweaksHelperL" and not find(g, "Locale") then
      seen[v] = true
      queue[#queue + 1] = { v, short(g), 0, g }
    end
  end
  while queue[head] and nodes < MAXNODES do
    local t, label, depth, root = queue[head][1], queue[head][2], queue[head][3], queue[head][4]
    head = head + 1
    local frame = isFrame(t)
    if frame then frames[#frames + 1] = { f = t, l = label } end
    for k, v in pairs(t) do
      nodes = nodes + 1
      used[root] = (used[root] or 0) + 1
      if used[root] > PERROOT then cut = cut + 1; break end -- one big data table must not use up the budget
      local tv = type(v)
      if tv == "function" and not frame and depth <= 1 and plainKey(k) and not bad(k) then
        funcs[#funcs + 1] = { t = t, k = k, l = label .. "." .. k }
      elseif tv == "table" and depth < 3 and not seen[v] and not (v == t) then
        seen[v] = true
        queue[#queue + 1] = { v, label .. "." .. (plainKey(k) and k or "?"), depth + 1, root }
      end
    end
  end
  -- children of the frames found (their anonymous helper frames)
  local i = 1
  while frames[i] and #frames < 400 do
    local fr = frames[i]
    i = i + 1
    local ok, kids = pcall(function() return { fr.f:GetChildren() } end)
    if ok then
      for n, c in ipairs(kids) do
        if not seen[c] and isFrame(c) then seen[c] = true; frames[#frames + 1] = { f = c, l = fr.l .. ".c" .. n } end
      end
    end
  end
  return frames, funcs, cut
end

local function install()
  local meta = Z.meta
  local frames, funcs, cut = discover()
  meta.frames_found, meta.funcs_found, meta.cut_tables = #frames, #funcs, cut
  Z.found = frames
  local nf, nfn = 0, 0
  for _, fr in ipairs(frames) do
    if wantFrame(fr.f) then
      for _, sc in ipairs({ "OnUpdate", "OnEvent" }) do
        local ok, orig = pcall(fr.f.GetScript, fr.f, sc)
        if ok and type(orig) == "function" then
          local w = sc == "OnEvent" and wrapEvent(orig, fr.l) or wrapFn(orig, entry("u:" .. fr.l, "u"))
          if pcall(fr.f.SetScript, fr.f, sc, w) then
            Z.items[#Z.items + 1] = { f = fr.f, s = sc, o = orig, w = w }
            nf = nf + 1
          end
        end
      end
    else meta.skipped = meta.skipped + 1 end
  end
  for _, fn in ipairs(funcs) do
    local orig = rawget(fn.t, fn.k)
    if type(orig) == "function" then
      local w = wrapFn(orig, entry("f:" .. fn.l, "f"))
      rawset(fn.t, fn.k, w)
      Z.items[#Z.items + 1] = { t = fn.t, k = fn.k, o = orig, w = w }
      nfn = nfn + 1
    end
  end
  meta.wrapped_scripts, meta.wrapped_funcs = nf, nfn
end

local function calibrate()
  local clock = G.debugprofilestop
  if type(clock) ~= "function" then return nil end
  local w = wrapFn(function() end, { n = 0, i = 0, x = 0, m = 0, g = 0 })
  Z.on = true
  local t0 = clock()
  for _ = 1, 2000 do w() end
  local t1 = clock()
  Z.on, Z.calls, Z.depth = false, 0, 0
  return r1((t1 - t0) / 2000 * 1000)
end

-- Is one of the main addon's windows open? Counts the found frames that are visible and wider than 50.
local function windowsOpen()
  local n, names = 0, {}
  for _, fr in ipairs(Z.found or {}) do
    local ok, vis = pcall(fr.f.IsVisible, fr.f)
    if ok and vis == true then
      local okw, w = pcall(fr.f.GetWidth, fr.f)
      if okw and P.num(w) and w > 50 then
        n = n + 1
        if #names < 3 then names[#names + 1] = fr.l end
      end
    end
  end
  return n, table.concat(names, ",")
end

-- Saved: the top 60 by own KB and the top 20 by largest call; the rest is summed into "other".
local function trimmed()
  local list = {}
  for _, e in pairs(Z.ents) do if e.n > 0 then list[#list + 1] = e end end
  local keep = {}
  sort(list, function(a, b) return a.x > b.x end)
  for i = 1, min(60, #list) do keep[list[i]] = true end
  sort(list, function(a, b) return a.m > b.m end)
  for i = 1, min(20, #list) do keep[list[i]] = true end
  local ents, other, nother = {}, { k = "o", n = 0, i = 0, x = 0, m = 0, g = 0 }, 0
  local ranked = {}
  for _, e in ipairs(list) do if keep[e] then ranked[#ranked + 1] = e end end
  sort(ranked, function(a, b) return a.x > b.x end)
  local top = {}
  for i = 1, min(10, #ranked) do top[ranked[i]] = true end
  for _, e in ipairs(list) do
    if keep[e] then
      local o = { k = e.k, n = e.n, i = r1(e.i), x = r1(e.x), m = r1(e.m), g = e.g, mc = e.mc }
      if top[e] and e.cs then
        local cl = {}
        for ck, c in pairs(e.cs) do cl[#cl + 1] = { ck, c } end
        sort(cl, function(p, q) return p[2] > q[2] end)
        local parts = {}
        for i = 1, min(3, #cl) do parts[#parts + 1] = cl[i][1] .. "=" .. cl[i][2] end
        o.cl = table.concat(parts, ";")
      end
      ents[e.key] = o
    else
      nother = nother + 1
      other.n, other.i, other.x, other.g = other.n + e.n, other.i + e.i, other.x + e.x, other.g + e.g
      if e.m > other.m then other.m = e.m end
    end
  end
  if nother > 0 then
    ents["other"] = { k = "o", n = other.n, i = r1(other.i), x = r1(other.x), m = r1(other.m), g = other.g, cnt = nother }
  end
  return ents
end

local function snapshot(final)
  local sx = 0
  for _, e in pairs(Z.ents) do sx = sx + e.x end
  pcall(G.UpdateAddOnMemoryUsage or error)
  local okh, h = pcall(gc, "count")
  local nopen, wnames = windowsOpen()
  Z.mem[#Z.mem + 1] = { t = floor(P.now - Z.t0), a = r1(pnum(G.GetAddOnMemoryUsage, P.OURS)), h = okh and r1(h) or nil,
    gr = r1(Z.gross), fr = r1(Z.freed), s = r1(sx), o = nopen, ow = wnames }
  local m = Z.meta
  m.calls, m.secs, m.final, m.entries = Z.calls, floor(P.now - Z.t0), final or false, Z.nent
  m.overhead_ms = m.us_per_call and r1(Z.calls * m.us_per_call / 1000) or nil
  P.db.prof = { ents = trimmed(), mem = Z.mem, meta = m }
  P.db.bytes = P.sizeOf(P.db)
end

local function unwrap()
  for _, it in ipairs(Z.items) do
    if it.f then
      local ok, cur = pcall(it.f.GetScript, it.f, it.s)
      if ok and cur == it.w then pcall(it.f.SetScript, it.f, it.s, it.o) end
    elseif rawget(it.t, it.k) == it.w then rawset(it.t, it.k, it.o) end
  end
  Z.items = {}
  Z.meta.unwrapped = true
  if P.db then snapshot(true) end
end

function Z.finish(reason)
  if not Z.on then return end
  Z.on = false
  Z.meta.reason = reason
  pcall(snapshot, true)
  P.job("prof_unwrap", "ooc", unwrap, { sticky = true })
end

-- Called every frame by the event frame: the heap growth between frames (all addons and the game) and a reset of
-- the nesting depth in case a wrapped call ended with an error.
function Z.frame()
  if not Z.on then return end
  Z.depth = 0
  local c = gc("count")
  local d = c - Z.last
  Z.last = c
  if d > 0 then Z.gross = Z.gross + d else Z.freed = Z.freed - d end
  if Z.calls > MAXCALLS then Z.finish("calls") end
end

local function step()
  if not Z.on then return end
  if P.now - Z.t0 >= SECONDS - 1 then Z.finish("done"); return end
  pcall(snapshot, false)
  P.after(STEP, "prof_mem", "any", step, { sticky = true })
end

function P.profStart()
  if Z.started or not P.db then return end
  Z.started = true
  local meta = Z.meta
  local okv, ver = pcall(P.get("C_AddOns.GetAddOnMetadata") or error, P.OURS, "Version")
  meta.ver = (okv and type(ver) == "string" and not P.isSecret(ver) and #ver < 20) and ver or "not found"
  meta.ts = pnum(G.GetServerTime) or "not found"
  meta.timers = "not wrapped: C_Timer is a Blizzard function (needs a hook inside the main addon)"
  local ok, e = pcall(function() meta.us_per_call = calibrate() end)
  if not ok then meta.calibrate_err = P.cleanErr(e) end
  local ok2, e2 = pcall(install)
  if not ok2 then meta.install_err = P.cleanErr(e2) end
  Z.t0 = P.now
  local okc, c = pcall(gc, "count")
  Z.last = okc and c or 0
  Z.on = true
  pcall(snapshot, false)
  P.after(STEP, "prof_mem", "any", step, { sticky = true })
end
