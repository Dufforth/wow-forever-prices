-- Questions Q1 to Q9 and Q11 to Q15. Each function is one read-only check; the scheduler
-- runs each in its own pcall, and every read inside also has its own pcall.
local ADDON, P = ...
local type, pcall, ipairs, pairs, unpack = type, pcall, ipairs, pairs, unpack
local sub, concat = string.sub, table.concat
local G = _G
local C = {}
P.checks = C

local function call(path, ...)
  local f = P.get(path)
  if type(f) ~= "function" then return false end
  return pcall(f, ...)
end

-- Q1: restrictions on? (plus the group predicates, which are cheap)
function C.q1()
  local o = {}
  P.try(o, "has_restrictions", "C_Secrets.HasSecretRestrictions")
  P.try(o, "auras_secret", "C_Secrets.ShouldAurasBeSecret")
  P.try(o, "cooldowns_secret", "C_Secrets.ShouldCooldownsBeSecret")
  P.try(o, "stats_secret", "C_Secrets.ShouldUnitStatsBeSecret")
  P.try(o, "can_access", "canaccesssecrets")
  P.emit("q", P.key("Q1"), o)
end

-- Q3: player values.
local Q3 = {
  { "health", "UnitHealth", "player" }, { "healthmax", "UnitHealthMax", "player" },
  { "mana", "UnitPower", "player", 0 }, { "powermax", "UnitPowerMax", "player" },
  { "healthpct", "UnitHealthPercent", "player" },
  { "spellcrit", "GetSpellCritChance", 2 }, { "crit", "GetCritChance" },
  { "attackpower", "UnitAttackPower", "player" }, { "damage", "UnitDamage", "player" },
  { "strength", "UnitStat", "player", 1 },
  { "stats_secret", "C_Secrets.ShouldUnitStatsBeSecret" },
  { "power_secret", "C_Secrets.ShouldUnitPowerBeSecret", "player", 0 },
}
function C.q3()
  local o = {}
  for _, r in ipairs(Q3) do P.try(o, r[1], r[2], unpack(r, 3, 4)) end
  for t = 0, 4 do P.tryE(o, "secrecy_power" .. t, "C_Secrets.GetPowerTypeSecrecy", t) end
  P.emit("q", P.key("Q3"), o)
end

-- Q4: target health, by what kind of target it is.
local function targetKind()
  local ok, e = call("UnitExists", "target")
  if not ok or P.typeOf(e) ~= "boolean" and not P.isSecret(e) then return nil end
  if P.isSecret(e) then return "unknown" end
  if e ~= true then return nil end
  local _, pl = call("UnitIsPlayer", "target")
  local _, atk = call("UnitCanAttack", "player", "target")
  if P.isSecret(pl) or P.isSecret(atk) then return "unknown" end
  return (atk == true and "hostile" or "friendly") .. (pl == true and "Player" or "NPC")
end

function C.q4()
  local kind = targetKind()
  if not kind then return end
  local o = {}
  P.try(o, "health", "UnitHealth", "target")
  P.try(o, "healthmax", "UnitHealthMax", "target")
  P.try(o, "healthpct", "UnitHealthPercent", "target")
  P.try(o, "healthmax_secret", "C_Secrets.ShouldUnitHealthMaxBeSecret", "target")
  P.emit("q", P.key("Q4", kind), o)
end

-- Q5 and Q15 need spell ids from the action bars.
local function barSpells()
  local ids, seen = {}, {}
  local f = P.get("GetActionInfo")
  if type(f) ~= "function" then return ids end
  for slot = 1, 180 do
    local ok, kind, id = pcall(f, slot)
    if ok and not P.isSecret(kind) and kind == "spell" and not P.isSecret(id) and type(id) == "number" and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
      if #ids >= 150 then break end
    end
  end
  return ids
end

function C.q15()
  local ids = barSpells()
  P.bar = ids
  local n = 0
  for _, id in ipairs(ids) do
    local o = {}
    P.tryE(o, "c", "C_Secrets.GetSpellCastSecrecy", id)
    P.tryE(o, "a", "C_Secrets.GetSpellAuraSecrecy", id)
    P.tryE(o, "k", "C_Secrets.GetSpellCooldownSecrecy", id)
    P.put("spells", id, o.c .. "," .. o.a .. "," .. o.k)
    n = n + 1
  end
  P.emit("q", "Q15|count", { spells = n }, "put")
end

function C.q5()
  local o = { checked = 0, start_secret = 0, duration_secret = 0 }
  local ids = P.bar or {}
  local f = P.get("C_Spell.GetSpellCooldown")
  for i = 1, math.min(#ids, 8) do
    local ok, t = pcall(f or error, ids[i])
    if ok and type(t) == "table" then
      o.checked = o.checked + 1
      local ok1, s = pcall(P.idx, t, "startTime")
      local ok2, d = pcall(P.idx, t, "duration")
      if ok1 and P.isSecret(s) then o.start_secret = o.start_secret + 1 end
      if ok2 and P.isSecret(d) then o.duration_secret = o.duration_secret + 1 end
    end
  end
  local ok, t = pcall(f or error, 61304) -- global cooldown
  if ok and type(t) == "table" then
    P.field(o, "gcd_start", t, "startTime")
    P.field(o, "gcd_duration", t, "duration")
  else o.gcd_start = "nil" end
  P.try(o, "item_cd", "C_Container.GetItemCooldown", 6948)
  P.try(o, "cooldowns_secret", "C_Secrets.ShouldCooldownsBeSecret")
  P.emit("q", P.key("Q5"), o)
end

-- Q6: auras.
function C.q6()
  local o = {}
  P.try(o, "aura_by_index", "C_UnitAuras.GetAuraDataByIndex", "player", 1, "HELPFUL")
  P.try(o, "auras_secret", "C_Secrets.ShouldAurasBeSecret")
  local f = P.get("C_UnitAuras.GetAuraDataByIndex")
  if type(f) == "function" then
    local ok, a = pcall(f, "player", 1, "HELPFUL")
    if ok and type(a) == "table" then P.field(o, "aura_spellid", a, "spellId") end
  end
  for _, id in ipairs({ 6673, 772, 8050, 20154 }) do -- shout, rend, flame shock, seal (rank-1 ids)
    P.tryE(o, "aura_secrecy_" .. id, "C_Secrets.GetSpellAuraSecrecy", id)
  end
  P.try(o, "player_aura_by_id", "C_UnitAuras.GetPlayerAuraBySpellID", 6673)
  P.emit("q", P.key("Q6"), o)
end

-- Q7: units and names. Only type and secret yes/no are kept, never a name or id.
function C.q7()
  for _, tok in ipairs({ "target", "mouseover", "nameplate1", "nameplate2" }) do
    local ok, e = call("UnitExists", tok)
    if ok and not P.isSecret(e) and e == true then
      local o = { exists = true }
      P.try(o, "name", "UnitName", tok)
      P.try(o, "guid", "UnitGUID", tok)
      P.try(o, "class", "UnitClass", tok)
      P.try(o, "identity_secret", "C_Secrets.ShouldUnitIdentityBeSecret", tok)
      if tok ~= "target" then P.try(o, "can_compare_target", "C_Secrets.CanCompareUnitTokens", "target", tok) end
      P.emit("q", P.key("Q7", tok), o)
    end
  end
end

-- Q9: chat and combat log.
function C.q9()
  local o = {}
  P.try(o, "chat_lockdown", "C_ChatInfo.InChatMessagingLockdown")
  P.try(o, "combatlog_restricted", "C_CombatLog.IsCombatLogRestricted")
  o.eventinfo_type = P.typeOf(P.get("C_CombatLog.GetCurrentEventInfo"))
  P.emit("q", P.key("Q9"), o)
end

-- Q11: duration objects.
local function durationInfo(o, prefix, dur)
  o[prefix] = P.shape(dur)
  if P.typeOf(dur) == "nil" then return end
  P.tryM(o, prefix .. "_has_secret", dur, "HasSecretValues")
  P.tryM(o, prefix .. "_is_zero", dur, "IsZero")
  P.tryM(o, prefix .. "_remaining", dur, "GetRemainingDuration")
end

function C.q11()
  local o = {}
  local ids = P.bar or {}
  local f = P.get("C_Spell.GetSpellCooldownDuration")
  if type(f) == "function" and ids[1] then
    local ok, d = pcall(f, ids[1], false)
    if ok then durationInfo(o, "spell_cd", d) else o.spell_cd = "err:" .. P.cleanErr(d) end
  else o.spell_cd = "nofunc" end
  local g = P.get("UnitCastingDuration")
  if type(g) == "function" then
    local ok, d = pcall(g, "player")
    if ok then durationInfo(o, "cast", d) else o.cast = "err:" .. P.cleanErr(d) end
  else o.cast = "nofunc" end
  P.emit("q", P.key("Q11"), o)
end

-- Q12: damage meter. j.arg is the phase ("combat" or "post").
function C.q12(j)
  local o = {}
  P.try(o, "available", "C_DamageMeter.IsDamageMeterAvailable")
  local f = P.get("C_DamageMeter.GetCombatSessionFromType")
  local enum = P.get("Enum.DamageMeterSessionType")
  local etype = P.get("Enum.DamageMeterType")
  if type(f) == "function" and type(enum) == "table" and type(etype) == "table" then
    local ok, s = pcall(f, enum.Current, etype.DamageDone)
    if ok then
      o.session = P.shape(s)
      if type(s) == "table" then P.field(o, "total", s, "totalAmount") end
    else o.session = "err:" .. P.cleanErr(s) end
  else o.session = "nofunc" end
  P.emit("q", "Q12|" .. ((j and j.arg) or "combat") .. "|" .. P.ctx(), o)
end

-- Q13: protected frames. Our own hidden secure button and plain frame are the subjects.
function C.q13()
  local o = {}
  local btn, plain = P.secbtn, P.plainf
  if btn then
    P.try(o, "allow_secure", "C_RestrictedActions.CheckAllowProtectedFunctions", btn, true)
    P.tryM(o, "secure_protected", btn, "IsProtected")
  else o.allow_secure = "noframe" end
  if plain then
    P.try(o, "allow_plain", "C_RestrictedActions.CheckAllowProtectedFunctions", plain, true)
    P.tryM(o, "plain_protected", plain, "IsProtected")
  end
  P.try(o, "can_access_job", "canaccesssecrets")
  P.emit("q", P.key("Q13"), o)
end

-- Q14: map position.
function C.q14()
  local o = {}
  local f, g = P.get("C_Map.GetBestMapForUnit"), P.get("C_Map.GetPlayerMapPosition")
  if type(f) ~= "function" or type(g) ~= "function" then o.position = "nofunc"
  else
    local ok, map = pcall(f, "player")
    o.map = ok and P.shape(map) or "err"
    if ok and P.num(map) then
      local ok2, pos = pcall(g, map, "player")
      o.position = ok2 and P.shape(pos) or ("err:" .. P.cleanErr(pos))
      if ok2 and type(pos) == "table" then P.field(o, "x", pos, "x") end
    end
  end
  P.emit("q", P.key("Q14"), o)
end

-- One sample of everything that needs combat: queued as separate jobs, one per tick.
local COMBAT = { "q3", "q4", "q5", "q6", "q7", "q10", "q11", "q12", "q13", "q14" }
function P.queueCombatSample()
  for _, name in ipairs(COMBAT) do
    local fn = (name == "q10") and P.q10 or C[name]
    P.job(name, "combat", fn)
  end
  if P.hwin and P.hint then P.job("hint_curves", "combat", P.hint.curveTest, { sticky = true }) end
end
