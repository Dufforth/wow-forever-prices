-- Q10: what each operation does to a secret value. This is the only file that touches a secret
-- with arithmetic, comparison or text; every operation runs in its own pcall and only the
-- error text (cleaned) and the shape of the result are kept.
local ADDON, P = ...
local type, pcall, ipairs = type, pcall, ipairs
local G = _G

local scratch = {}
local ops = {
  { "add", function(v) return v + 1 end },
  { "mul", function(v) return v * 2 end },
  { "lt", function(v) return v < 1 end },
  { "eq_number", function(v) return v == 1 end },
  { "eq_self", function(v) return v == v end },
  { "concat", function(v) return v .. "" end },
  { "len", function(v) return #v end },
  { "not", function(v) return not v end },
  { "if", function(v) if v then return 1 end return 0 end },
  { "tostring", function(v) return tostring(v) end },
  { "format_d", function(v) return string.format("%d", v) end },
  { "floor", function(v) return math.floor(v) end },
  { "tonumber", function(v) return tonumber(v) end },
  { "type", function(v) return type(v) end },
  { "as_key", function(v) return scratch[v] end },
  { "settext", function(v) P.fs:SetText(v) end },
  { "setvalue", function(v) P.sb:SetValue(v) end },
  { "issecret_of_tostring", function(v) return G.issecretvalue(tostring(v)) end },
}

local sources = {
  { "UnitHealth", "target" }, { "UnitHealth", "player" },
  { "UnitHealthMax", "player" }, { "UnitPower", "player", 0 },
}

local function findSecret()
  for _, s in ipairs(sources) do
    local f = G[s[1]]
    if type(f) == "function" then
      local ok, r = pcall(f, s[2], s[3])
      if ok and P.isSecret(r) then return r, s[1] .. ":" .. s[2] end
    end
  end
end

function P.q10()
  local o = {}
  local v, src = findSecret()
  if not src then
    o.source = "nosecret"
    P.emit("q", P.key("Q10"), o)
    return
  end
  o.source = src
  for _, op in ipairs(ops) do
    local ok, r = pcall(op[2], v)
    if ok then o[op[1]] = "ok:" .. P.shape(r) else o[op[1]] = "err:" .. P.cleanErr(r) end
  end
  P.emit("q", P.key("Q10"), o)
end
