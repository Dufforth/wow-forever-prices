-- Fake WoW Forever client for the ForeverProbe tests (Lua 5.1).
-- Secret values are tables whose arithmetic, comparison and text operations raise errors.
-- Every operation on a secret outside Q10.lua is recorded in VIOLATIONS.
W = { php = 0.5, thp = 0.4, combat = false, secrets = true, instance = "none", time = 0, target = nil, mouse = nil, plate = nil,
      mem = { ours = 100000, probe = 300, lua = 180000 }, scriptProfile = "0", mid = nil, ars_calls = 0 }
VIOLATIONS, FORBIDDEN, GC, CHATS, NEWGLOBALS, METHODCALLS = {}, {}, {}, {}, {}, {}

local realtype, realtostring = type, tostring
local realissecret
local SMT = {}
local function inQ10()
  local lvl = 3
  while true do
    local i = debug.getinfo(lvl, "S")
    if not i then return false end
    if i.source:find("Q10.lua", 1, true) then return true end
    lvl = lvl + 1
  end
end
local function trip(what)
  return function()
    if not inQ10() then VIOLATIONS[#VIOLATIONS + 1] = what end
    error("attempt to " .. what .. " a secret value", 2)
  end
end
for _, m in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat", "__lt", "__le", "__eq", "__call" }) do
  SMT[m] = trip(m)
end
SMT.__tostring = trip("convert to text")
function mksecret(kind) return setmetatable({ _t = kind or "number" }, SMT) end
type = function(v) if realtype(v) == "table" and getmetatable(v) == SMT then return rawget(v, "_t") end return realtype(v) end
function issecretvalue(v) return realtype(v) == "table" and getmetatable(v) == SMT end
realissecret = issecretvalue
tostring = function(v) if realtype(v) == "table" and getmetatable(v) == SMT then return trip("convert to text")() end return realtostring(v) end

local function sec(v) if (W.combat or W.always) and W.secrets then return mksecret("number") end return v end

-- forbidden or chat functions: calling any of them is a test failure
local function forbid(name) return function(...) FORBIDDEN[#FORBIDDEN + 1] = name end end
for _, n in ipairs({ "CastSpellByName", "CastSpellByID", "UseAction", "TargetUnit", "TargetNearestEnemy", "RunMacroText", "RunMacro",
  "EditMacro", "CreateMacro", "SetBinding", "SetBindingClick", "SetOverrideBinding", "SetCVar", "SendChatMessage",
  "BuyMerchantItem", "SellContainerItem", "PickupSpell", "PickupContainerItem", "hooksecurefunc", "securecall", "RunScript",
  "SendMail", "AcceptQuest", "InteractUnit", "JumpOrAscendStart", "print" }) do _G[n] = forbid(n) end
C_CVar = { SetCVar = forbid("C_CVar.SetCVar"), GetCVar = function(n) if n == "scriptProfile" then return W.scriptProfile end return "0" end }
C_ChatInfo = { SendAddonMessage = forbid("C_ChatInfo.SendAddonMessage"), InChatMessagingLockdown = function() return W.instance ~= "none" end }
C_AuctionHouse = { PostItem = forbid("C_AuctionHouse.PostItem") }
DEFAULT_CHAT_FRAME = { AddMessage = forbid("AddMessage") }

-- frames: strict method set, so a method the real client lacks fails here too
local FRAMES, Methods = {}, {}
TEXTS = {}
local KNOWN = { UNIT_HEALTH = 1, UNIT_MAXHEALTH = 1, PLAYER_TARGET_CHANGED = 1, PLAYER_LOGIN = 1, PLAYER_ENTERING_WORLD = 1, PLAYER_LOGOUT = 1, PLAYER_REGEN_DISABLED = 1, PLAYER_REGEN_ENABLED = 1,
  ADDON_RESTRICTION_STATE_CHANGED = 1, ENCOUNTER_START = 1, ENCOUNTER_END = 1, UNIT_SPELLCAST_SUCCEEDED = 1,
  CHAT_MSG_SYSTEM = 1, COMBAT_LOG_EVENT_UNFILTERED = 1 }
local function newFrame(kind, name, parent, template, register)
  if template == "SecureActionButtonTemplate" and W.combat then error("cannot create a protected frame in combat") end
  local f = setmetatable({ _kind = kind, _name = name, _events = {}, _children = {}, _scripts = {}, _template = template, _shown = true, _regions = 0, _mouse = (kind == "Button") },
    { __index = Methods })
  if register ~= false then FRAMES[#FRAMES + 1] = f end
  if parent and parent._children then parent._children[#parent._children + 1] = f end
  return f
end
function CreateFrame(kind, name, parent, template) return newFrame(kind, name, parent, template) end
UIParent = newFrame("Frame", nil)
for _, m in ipairs({ "SetSize", "SetWidth", "SetPoint", "SetFrameStrata", "SetClampedToScreen", "SetMovable",
  "RegisterForDrag", "SetAllPoints", "SetColorTexture", "SetJustifyH", "SetMinMaxValues", "StartMoving", "StopMovingOrSizing" }) do
  Methods[m] = function(self) METHODCALLS[m] = (METHODCALLS[m] or 0) + 1 end
end
function Methods.RegisterEvent(self, e)
  if not KNOWN[e] then error("Attempt to register unknown event \"" .. e .. "\"") end
  if e == "COMBAT_LOG_EVENT_UNFILTERED" and W.clog_blocked then error("this event is restricted") end
  self._events[e] = true
end
function Methods.RegisterUnitEvent(self, e, ...) Methods.RegisterEvent(self, e) end
function Methods.UnregisterEvent(self, e) self._events[e] = nil end
function Methods.SetScript(self, n, fn) self._scripts[n] = fn end
function Methods.GetScript(self, n) return self._scripts[n] end
function Methods.Show(self)
  local was = self._shown
  self._shown = true
  if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Methods.Hide(self)
  local was = self._shown
  self._shown = false
  if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Methods.IsShown(self) return self._shown end
function Methods.EnableMouse(self, b) self._mouse = b end
function Methods.IsMouseEnabled(self) return self._mouse end
function Methods.SetAlpha(self, a) self._alpha = a end
function Methods.SetVertexColor(self, ...) self._vertex = { ... } end
function Methods.SetStatusBarTexture(self) return true end
function Methods.SetText(self, t) self._text = t end
function Methods.SetValue(self, v) self._value = v end
function Methods.SetEnabled(self, b) self._enabled = b end
function Methods.GetName(self) return self._name end
function Methods.IsForbidden(self) return false end
function Methods.IsVisible(self) return self._shown end
function Methods.GetWidth(self) return self._w or 0 end
function Methods.GetChildren(self) return unpack(self._children or {}) end
function Methods.GetNumRegions(self) return self._regions end
function Methods.GetObjectType(self) return self._kind end
function Methods.IsProtected(self) return self._template == "SecureActionButtonTemplate" end
function Methods.CreateFontString(self)
  self._regions = self._regions + 1
  local f = newFrame("FontString", nil, nil, nil, false)
  TEXTS[#TEXTS + 1] = f
  return f
end
function Methods.CreateTexture(self) self._regions = self._regions + 1; return newFrame("Texture", nil, nil, nil, false) end
Methods.SetAttribute = forbid("SetAttribute")
Methods.HookScript = forbid("HookScript")
function EnumerateFrames(f)
  if f == nil then return FRAMES[1] end
  for i, x in ipairs(FRAMES) do if x == f then return FRAMES[i + 1] end end
end
for i = 1, 200 do newFrame("Frame", i % 10 == 0 and ("DufforthFake" .. i) or nil) end

function GetTime() return W.time end
function InCombatLockdown() return W.combat end
function IsInInstance() return W.instance ~= "none", W.instance end
function canaccesssecrets() return not W.combat end
function GetBuildInfo() return "1.60.1", "71346", "Dec 9 2026", 16001 end
function GetFramerate() return 60 end
function collectgarbage(opt)
  if opt == "collect" then GC[#GC + 1] = W.combat; W.mem.ours = W.mem.ours * 0.6; W.mem.lua = W.mem.lua * 0.7; return 0 end
  if opt == "count" then return W.mem.lua end
  return 0
end
function UpdateAddOnMemoryUsage()
  W.ars_calls = W.ars_calls + 1
  if W.on_update_mem then local f = W.on_update_mem; W.on_update_mem = nil; f() end
end
function GetAddOnMemoryUsage(a)
  if a == "DufforthTweaksHelper" then return W.mem.ours end
  if a == "ForeverProbe" then return W.mem.probe end
  return 5000
end
function UpdateAddOnCPUUsage() end
function GetAddOnCPUUsage() return W.scriptProfile == "1" and 12.5 or 0 end
function GetServerTime() return 1796000000 end
date = function() return "101530" end
function debugprofilestop() W.clock = (W.clock or 0) + 0.0004; return W.clock end
function Screenshot()
  if W.shot_error then error("Screenshot is not allowed now") end
  W.shots = (W.shots or 0) + 1
  W.shot_log[#W.shot_log + 1] = W.combat
end
W.shot_log = {}
C_AddOns = { GetNumAddOns = function() return 3 end, GetAddOnMetadata = function() return "4.38.5" end }

-- unit data: values become secret in combat when W.secrets is on
local function unitOf(u)
  if u == "target" then return W.target elseif u == "mouseover" then return W.mouse elseif u == "nameplate1" then return W.plate end
end
function UnitExists(u) return u == "player" or unitOf(u) ~= nil end
function UnitIsPlayer(u) local t = unitOf(u); return t and t.player or u == "player" end
function UnitCanAttack(a, u) local t = unitOf(u); return t ~= nil and t.hostile end
function UnitHealth(u)
  if W.mid then local f = W.mid; W.mid = nil; f() end
  return sec(900)
end
function UnitHealthMax() return sec(1000) end
function UnitPower() return sec(50) end
function UnitPowerMax() return sec(100) end
CURVES = 0
local CurveMethods = {}
local function evalCurve(self, x)
  local pts, y = self.pts, nil
  if #pts == 0 then return 0 end
  y = pts[1].y
  for i = 1, #pts do
    if x >= pts[i].x then y = pts[i].y end
  end
  if self.ctype == 1 or self.color then return y end
  for i = 1, #pts - 1 do
    if x >= pts[i].x and x < pts[i + 1].x then
      local f = (x - pts[i].x) / (pts[i + 1].x - pts[i].x)
      local ya = realtype(pts[i].y) == "table" and pts[i].y.a or pts[i].y
      local yb = realtype(pts[i + 1].y) == "table" and pts[i + 1].y.a or pts[i + 1].y
      return ya + (yb - ya) * f
    end
  end
  return y
end
function CurveMethods.AddPoint(self, x, y)
  if W.curve_locked and W.combat then error("curves cannot be changed in combat") end
  self.pts[#self.pts + 1] = { x = x, y = y }
  table.sort(self.pts, function(a, b) return a.x < b.x end)
end
function CurveMethods.ClearPoints(self)
  if W.curve_locked and W.combat then error("curves cannot be changed in combat") end
  self.pts = {}
end
function CurveMethods.GetPointCount(self) return #self.pts end
function CurveMethods.SetType(self, t) self.ctype = t end
function CurveMethods.GetType(self) return self.ctype end
function CurveMethods.Evaluate(self, x)
  if issecretvalue(x) then return mksecret("number") end
  local y = evalCurve(self, x)
  return y
end
local function newCurve(color) CURVES = CURVES + 1; return setmetatable({ pts = {}, ctype = 0, color = color }, { __index = CurveMethods }) end
C_CurveUtil = { CreateCurve = function() return newCurve(false) end, CreateColorCurve = function() return newCurve(true) end }
Enum = Enum or {}
Enum.LuaCurveType = { Linear = 0, Step = 1, Cosine = 2, Cubic = 3 }
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function UnitHealthPercent(unit, predicted, curve)
  if W.hp_error and W.combat then error("UnitHealthPercent is not allowed now") end
  local pct = (unit == "player" and W.php or W.thp or 0.5) * (W.hp_scale or 1)
  if curve then
    local y = evalCurve(curve, pct)
    W.hp_last = { unit = unit, curve = curve, y = y }
    if (W.combat or W.always) and W.secrets then
      if curve.color then return { GetRGBA = function() return mksecret(), mksecret(), mksecret(), mksecret() end, _plain = y } end
      return mksecret("number")
    end
    if curve.color then return { GetRGBA = function() return 1, 1, 1, y.a end } end
    return y
  end
  return sec(pct)
end
function GetSpellCritChance() return sec(5.5) end
function GetCritChance() return sec(5.5) end
function UnitAttackPower() return sec(300) end
function UnitDamage() return sec(20) end
function UnitStat() return sec(100) end
function UnitName(u)
  if W.name_error then error("bad unit " .. W.name_error) end
  return W.combat and W.secrets and mksecret("string") or "Thrall"
end
function UnitGUID() return W.combat and W.secrets and mksecret("string") or "Player-1234-0ABCDEF" end
function UnitClass() return W.combat and W.secrets and mksecret("string") or "Warrior" end
function UnitCastingDuration() return nil end
function GetActionInfo(slot)
  if slot >= 1 and slot <= 5 then return "spell", 100 + slot, "spell" end
  if slot == 6 then return "macro", 7 end
end
C_Secrets = {
  HasSecretRestrictions = function() return true end, ShouldAurasBeSecret = function() return W.combat end,
  ShouldCooldownsBeSecret = function() return W.combat end, ShouldUnitStatsBeSecret = function() return W.combat end,
  ShouldUnitPowerBeSecret = function() return W.combat end, GetPowerTypeSecrecy = function(t) return t % 3 end,
  ShouldUnitHealthMaxBeSecret = function() return W.combat end, ShouldUnitIdentityBeSecret = function() return W.combat end,
  CanCompareUnitTokens = function() return not W.combat end, GetSpellCastSecrecy = function(id) return id % 3 end,
  GetSpellAuraSecrecy = function(id) return (id + 1) % 3 end, GetSpellCooldownSecrecy = function(id) return (id + 2) % 3 end,
}
C_RestrictedActions = {
  GetAddOnRestrictionState = function(t) return (W.combat and t == 0) and 2 or 0 end,
  CheckAllowProtectedFunctions = function() return not W.combat end,
}
C_Spell = {
  GetSpellCooldown = function() return { startTime = sec(10), duration = sec(6), isEnabled = true } end,
  GetSpellCooldownDuration = function()
    return setmetatable({}, { __index = {
      HasSecretValues = function() return W.combat end, IsZero = function() return false end,
      GetRemainingDuration = function() return sec(3) end } })
  end,
}
C_Container = { GetItemCooldown = function() return sec(0), sec(0), 1 end }
C_UnitAuras = {
  GetAuraDataByIndex = function()
    if W.combat and W.secrets and W.aura_error then error("secret aura data are not available") end
    return { spellId = sec(6673) }
  end,
  GetPlayerAuraBySpellID = function() return nil end,
}
C_CombatLog = { IsCombatLogRestricted = function() return true end }
Enum = Enum or {}
Enum.DamageMeterSessionType = nil
Enum = { LuaCurveType = Enum.LuaCurveType, DamageMeterSessionType = { Current = 1 }, DamageMeterType = { DamageDone = 0 } }
C_DamageMeter = {
  IsDamageMeterAvailable = function() return true end,
  GetCombatSessionFromType = function() return { totalAmount = sec(1234) } end,
}
C_Map = { GetBestMapForUnit = function() return 1 end,
  GetPlayerMapPosition = function() return W.instance ~= "none" and nil or { x = sec(0.5), y = sec(0.5) } end }
SlashCmdList = {}

-- saved addon data of ours, with character names as keys that must never be saved by the probe
DufforthTweaksHelperDB = { alts = { ["Thrall-Realm"] = { gold = 1, items = { 1, 2, 3 } }, ["Jaina-Realm"] = { gold = 2 } },
  logs = {}, Settings = { x = 1 } }
for i = 1, 300 do DufforthTweaksHelperDB.logs[i] = { t = i, name = "fight " .. i } end
DufforthTweaksHelper = { cache = { a = { 1, 2, 3 } } }

-- driver ---------------------------------------------------------------------
function FireEvent(name, ...)
  for _, f in ipairs(FRAMES) do
    if f._events[name] and f._scripts.OnEvent then f._scripts.OnEvent(f, name, ...) end
  end
end
function Tick(seconds)
  local n = math.floor(seconds / 0.05)
  for _ = 1, n do
    W.time = W.time + 0.05
    for _, f in ipairs(FRAMES) do
      local u = f._scripts.OnUpdate
      if u then u(f, 0.05) end
    end
  end
end
function EnterCombat()
  FireEvent("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
  W.combat = true
  FireEvent("ADDON_RESTRICTION_STATE_CHANGED", 0, 2)
  FireEvent("PLAYER_REGEN_DISABLED")
end
function LeaveCombat()
  W.combat = false
  FireEvent("PLAYER_REGEN_ENABLED")
  FireEvent("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
end
function FindButtons(prefix)
  local out = {}
  for _, f in ipairs(FRAMES) do
    if f._kind == "Button" and f._text and realtype(f._text) == "string" and f._text:sub(1, #prefix) == prefix then out[#out + 1] = f end
  end
  return out
end
function FindButton(prefix)
  for _, f in ipairs(FRAMES) do
    if f._kind == "Button" and f._text and realtype(f._text) == "string" and f._text:sub(1, #prefix) == prefix then return f end
  end
end
function AllText()
  local out = {}
  for _, f in ipairs(TEXTS) do if realtype(f._text) == "string" then out[#out + 1] = f._text end end
  return table.concat(out, "\n")
end

-- serializer: the format the game writes for a saved variable
function Serialize(name, t)
  local out = { name .. " = " }
  local function ser(v, depth)
    local tv = realtype(v)
    if realissecret(v) then error("secret value in saved data") end
    if tv == "table" then
      out[#out + 1] = "{\n"
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return realtostring(a) < realtostring(b) end)
      for _, k in ipairs(keys) do
        out[#out + 1] = string.rep("\t", depth + 1)
        if realtype(k) == "string" then out[#out + 1] = string.format("[%q] = ", k) else out[#out + 1] = "[" .. realtostring(k) .. "] = " end
        ser(v[k], depth + 1)
        out[#out + 1] = ",\n"
      end
      out[#out + 1] = string.rep("\t", depth) .. "}"
    elseif tv == "string" then out[#out + 1] = string.format("%q", v)
    elseif tv == "number" then out[#out + 1] = string.format("%.14g", v)
    elseif tv == "boolean" then out[#out + 1] = v and "true" or "false"
    else error("cannot save a " .. tv) end
  end
  ser(t, 0)
  out[#out + 1] = "\n"
  return table.concat(out)
end

-- stubs for every catalog name, so the walk finds them unless a test removes them
function DefineName(path)
  local t, parts = _G, {}
  for p in path:gmatch("[^.]+") do parts[#parts + 1] = p end
  for i = 1, #parts - 1 do
    if realtype(t[parts[i]]) ~= "table" then t[parts[i]] = {} end
    t = t[parts[i]]
  end
  if t[parts[#parts]] == nil then t[parts[#parts]] = function() end end
end
function RemoveName(path)
  local t, parts = _G, {}
  for p in path:gmatch("[^.]+") do parts[#parts + 1] = p end
  for i = 1, #parts - 1 do t = t[parts[i]] end
  t[parts[#parts]] = nil
end
function SetName(path, value)
  local t, parts = _G, {}
  for p in path:gmatch("[^.]+") do parts[#parts + 1] = p end
  for i = 1, #parts - 1 do t = t[parts[i]] end
  t[parts[#parts]] = value
end

-- detect writes to new globals from the moment the test calls ResetGlobals
function ResetGlobals() for i = #NEWGLOBALS, 1, -1 do NEWGLOBALS[i] = nil end end
setmetatable(_G, { __newindex = function(t, k, v) NEWGLOBALS[#NEWGLOBALS + 1] = realtostring(k); rawset(t, k, v) end })
