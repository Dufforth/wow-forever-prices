"""Evaluate untrusted Lua data files in a Lua 5.1 sandbox with no file, OS or Python access."""
import lupa.lua51 as lupa

INSTRUCTION_LIMIT = 50_000_000

_RUNNER = """
local loadstring, setfenv, sethook, pcall = loadstring, setfenv, debug.sethook, pcall
local string, math, table = string, math, table
local pairs, rawget, setmetatable, tostring, type, ipairs = pairs, rawget, setmetatable, tostring, type, ipairs
local limit = __LIMIT__

local function copy(t) local c = {}; for k, v in pairs(t) do c[k] = v end; return c end

-- Stand-in for Enum.*, Constants.* and other globals the documentation files read: values stay symbolic.
local proxy
local function text(x) if type(x) == "table" then return rawget(x, "__proxy") or "?" end return tostring(x) end
local mt = {}
local symbols = {add = "+", sub = "-", mul = "*", div = "/", mod = "%", pow = "^", concat = ".."}
for op, sym in pairs(symbols) do
  mt["__" .. op] = function(a, b) return proxy("(" .. text(a) .. sym .. text(b) .. ")") end
end
mt.__index = function(t, k) return proxy(rawget(t, "__proxy") .. "." .. tostring(k)) end
proxy = function(path) return setmetatable({__proxy = path}, mt) end

return function(code, name, mode)
  local env = {string = copy(string), math = copy(math), table = copy(table), pairs = pairs, ipairs = ipairs,
               tostring = tostring, type = type}
  env._G = env
  local captured = {}
  if mode == "doc" then
    env.APIDocumentation = {AddDocumentationTable = function(_, t) captured[#captured + 1] = t end}
    setmetatable(env, {__index = function(_, k) return proxy(k) end})
  end
  local fn, err = loadstring(code, name)
  if not fn then return nil, err end
  setfenv(fn, env)
  sethook(function() error("instruction limit reached") end, "", limit)
  local ok, ret = pcall(fn)
  sethook()
  if not ok then return nil, tostring(ret) end
  for _, k in ipairs({"string", "math", "table", "pairs", "ipairs", "tostring", "type", "_G", "APIDocumentation"}) do env[k] = nil end
  if mode == "doc" then env = {} end
  return {ret = ret, env = env, captured = captured}
end
"""

_runtime = None
_run = None


def _runner():
    global _runtime, _run
    if _run is None:
        _runtime = lupa.LuaRuntime(register_eval=False, register_builtins=False, unpack_returned_tuples=True)
        _run = _runtime.execute(_RUNNER.replace("__LIMIT__", str(INSTRUCTION_LIMIT)))
        _runtime.execute("os, io, debug, package, require, dofile, loadfile, loadstring, load, python, setfenv, getfenv = nil")
    return _run


class LuaFailure(Exception):
    """The chunk did not compile, raised an error or hit the instruction limit."""


def to_python(value):
    """Convert a Lua table to dict/list; numbers that are whole become int; symbolic stand-ins become '@path'."""
    if lupa.lua_type(value) == "table":
        keys = list(value.keys())
        if "__proxy" in keys:
            return "@" + str(value["__proxy"])
        if keys and sorted(k for k in keys if isinstance(k, (int, float))) == list(range(1, len(keys) + 1)) and len(keys) == len([k for k in keys if isinstance(k, (int, float))]):
            return [to_python(value[k]) for k in range(1, len(keys) + 1)]
        return {str(k): to_python(value[k]) for k in keys}
    if isinstance(value, float) and value.is_integer():
        return int(value)
    if value is None or isinstance(value, (bool, int, float, str, bytes)):
        return value.decode("utf-8") if isinstance(value, bytes) else value
    return None  # functions and other Lua objects are never handed to Python


def run(code: str, name: str, mode: str = "data") -> dict:
    """Run code; return {'ret': ..., 'env': {...}, 'captured': [...]} converted to Python. Raises LuaFailure."""
    result = _runner()(code, name, mode)
    if isinstance(result, tuple):
        raise LuaFailure(f"{name}: {result[1]}")
    return {"ret": to_python(result["ret"]), "env": to_python(result["env"]), "captured": to_python(result["captured"])}
