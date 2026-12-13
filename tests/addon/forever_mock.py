"""A small fake WoW Forever for addon tests. Game functions can only be faked if the Forever catalog has them, and the
catalog (not the test's author) decides which answers are secret.

    game = forever_mock.Game()                  a real Lua 5.1 with frames, timers, saved errors and secret values
    game.api("UnitHealth", "function(unit) return 80 end")    raises NotOnForever when Forever has no such function
    game.load(folder, "MyAddon")                runs the files of the .toc in order, with the (name, namespace) pair
    game.fire("PLAYER_REGEN_DISABLED"); game.combat(True); game.tick()      events, combat, one frame
    game.errors()                               errors the addon raised
    game.lua.eval("...")                        anything else

Secret values act as measured in game (wow-addon-dev skill, references/research/probe-results-2026-12-11d.txt, Q10): + * < # floor
raise an error; type, tonumber, tostring, concat, format and display calls accept them. Lua cannot fake two errors:
== on a secret and a secret used as a table key pass here and fail in game.
Without the catalog ($WOWF_DEV or ~/wow-forever-dev) names are not checked and only PROVEN decides what is secret.
"""
import json
import os
import sqlite3
from pathlib import Path

import lupa.lua51 as lupa

DEV = Path(os.environ.get("WOWF_DEV") or Path.home() / "wow-forever-dev")
COMBAT_FLAGS = {"SecretWhenInCombat", "SecretWhenUnitStatsRestricted", "SecretWhenCooldownsRestricted",
                "SecretWhenUnitAuraRestricted", "SecretWhenAurasRestricted", "SecretWhenUnitPowerRestricted"}
# Seen in the real game on 2026-12-11; also the fallback when the catalog is missing.
PROVEN = {"UnitHealth": "always", "UnitHealthPercent": "always", "UnitHealthMax": "not player", "GetCritChance": "combat",
          "GetSpellCritChance": "combat", "UnitAttackPower": "combat", "UnitDamage": "combat"}
# Missing from the catalog but seen in the live client by ForeverProbe.
LIVE_ONLY = {"GetActionText", "IsPlayerSpell", "IsSpellKnown"}
FUNCTION_KINDS = ("function", "ui_function")


class NotOnForever(Exception):
    pass


def secrecy(name, flags):
    """When a function's answer is secret: "always", "combat", "not player" or None."""
    if name in PROVEN:
        return PROVEN[name]
    if flags.get("SecretReturns"):
        return "always"
    if flags.get("SecretWhenUnitHealthMaxRestricted") or flags.get("SecretWhenUnitPowerMaxRestricted"):
        return "not player"
    return "combat" if COMBAT_FLAGS & set(flags) else None


class Catalog:
    def __init__(self, dev=DEV):
        db = Path(dev) / "apidb.sqlite"
        self.con = sqlite3.connect(db) if db.exists() else None

    def function(self, name):
        """The flags of a Forever function; raises NotOnForever for an unknown one."""
        if self.con is None or name in LIVE_ONLY:
            return {}
        row = self.con.execute("select detail from entries where full_name = ? and kind in (?, ?)", (name, *FUNCTION_KINDS)).fetchone()
        if not row:
            raise NotOnForever(f"{name}: Forever has no such function, so a test must not invent it (python tools/api.py {name})")
        return json.loads(row[0] or "{}").get("flags") or {}

    def methods(self):
        return {r[0] for r in self.con.execute("select distinct name from entries where kind = 'method'")} if self.con else None


LUA = r"""
local rawtype, rawtonumber, rawtostring, rawfloor = type, tonumber, tostring, math.floor
local COMBAT, NOW, TIMERS, ERRORS, FRAMES = false, 0, {}, {}, {}

-- ---- Secret values ----
local function Boom() error("attempt to perform arithmetic or a comparison on a secret value", 2) end
local SECRET = { __add = Boom, __sub = Boom, __mul = Boom, __div = Boom, __mod = Boom, __pow = Boom, __unm = Boom,
    __lt = Boom, __le = Boom, __len = Boom, __index = Boom, __newindex = Boom }
local function IsSecret(v) return rawtype(v) == "table" and getmetatable(v) == SECRET end
local function Secret(v) return setmetatable({ real = v }, SECRET) end
SECRET.__concat = function() return Secret("text") end
function issecretvalue(v) return IsSecret(v) end
function type(v) if IsSecret(v) then return rawtype(rawget(v, "real")) end return rawtype(v) end
function tonumber(v, ...) if IsSecret(v) then return v end return rawtonumber(v, ...) end
function tostring(v) if IsSecret(v) then return Secret("text") end return rawtostring(v) end
function math.floor(v) if IsSecret(v) then Boom() end return rawfloor(v) end
local rawformat = string.format
function string.format(f, ...)
    for i = 1, select("#", ...) do if IsSecret((select(i, ...))) then return Secret("text") end end
    return rawformat(f, ...)
end

local function Hide(v)
    if rawtype(v) == "number" then return Secret(v) end
    if rawtype(v) == "table" and not IsSecret(v) and not getmetatable(v) then -- a record such as { startTime, duration }
        local out = {}
        for k, x in pairs(v) do out[k] = rawtype(x) == "number" and Secret(x) or x end
        return out
    end
    return v
end
local function HideAll(...)
    local out, n = { ... }, select("#", ...)
    for i = 1, n do out[i] = Hide(out[i]) end
    return unpack(out, 1, n)
end

-- when: "always", "combat", "not player" or nil
function MOCK_API(space, name, when, fn)
    local wrapped = fn
    if when then
        wrapped = function(...)
            if when == "always" or (when == "combat" and COMBAT) or (when == "not player" and (...) ~= "player") then
                return HideAll(fn(...))
            end
            return fn(...)
        end
    end
    if space == "" then _G[name] = wrapped; return end
    _G[space] = _G[space] or {}
    _G[space][name] = wrapped
end

-- ---- Frames: one object for every kind; `calls` keeps the last arguments of each method ----
local Methods = {}
MOCK_METHODS, MOCK_FRAMES = Methods, FRAMES -- tests/addon/layout_mock.py adds geometry
local function NewObject(kind, parent)
    local o = { kind = kind, parent = parent, shown = true, scripts = {}, events = {}, units = {}, calls = {} }
    FRAMES[#FRAMES + 1] = o
    return setmetatable(o, { __index = function(self, key)
        if Methods[key] then return Methods[key] end
        if METHOD_NAMES[key] then -- a real method nobody needs to model: remember the call
            return function(this, ...) this.calls[key] = { ... } end
        end
    end })
end
local function RunScript(self, name, ...) local f = self.scripts[name]; if f then f(self, ...) end end
function Methods:SetScript(name, fn) self.scripts[name] = fn end
function Methods:Show() if not self.shown then self.shown = true; RunScript(self, "OnShow") end end
function Methods:Hide() if self.shown then self.shown = false; RunScript(self, "OnHide") end end
function Methods:SetShown(v) if v then self:Show() else self:Hide() end end
function Methods:IsShown() return self.shown end
function Methods:RegisterEvent(e) if MOCK_EVENT(e) then self.events[e] = true end end
function Methods:RegisterUnitEvent(e, unit) if MOCK_EVENT(e) then self.events[e] = true; self.units[e] = unit end end
function Methods:UnregisterEvent(e) self.events[e] = nil end
function Methods:UnregisterAllEvents() self.events = {} end
function Methods:CreateTexture() return NewObject("Texture", self) end
function Methods:CreateFontString() return NewObject("FontString", self) end
function Methods:SetText(t) self.text = t; if self.label then self.label.text = t end end
function Methods:GetText() return self.text end
function Methods:GetFontString() self.label = self.label or NewObject("FontString", self); self.label.isLabel = true; self.label.text = self.text; return self.label end
function Methods:GetUnboundedStringWidth() return 6 * #(self.text or "") end
function Methods:GetCenter() return self.x or 500, self.y or 400 end
function Methods:SetAlpha(a) self.alpha = a end
function Methods:SetValue(v) self.value = v end
function Methods:SetMinMaxValues(a, b) self.low, self.high = a + 0, b + 0 end

UIParent = NewObject("Frame")
SlashCmdList = {}
function CreateFrame(kind, name, parent)
    local f = NewObject(kind, parent)
    if name then _G[name] = f end
    return f
end
function geterrorhandler() return function(e) ERRORS[#ERRORS + 1] = rawtostring(e) end end
function InCombatLockdown() return COMBAT end
function GetTime() return NOW end
C_Timer = { After = function(wait, fn) TIMERS[#TIMERS + 1] = { at = NOW + wait, fn = fn } end }

-- ---- What the test drives ----
function MOCK_COMBAT(v) COMBAT = v end
function MOCK_TICK(seconds)
    NOW = NOW + (seconds or 0)
    local due, later = {}, {}
    for _, t in ipairs(TIMERS) do if t.at <= NOW then due[#due + 1] = t else later[#later + 1] = t end end
    TIMERS = later
    for _, t in ipairs(due) do t.fn() end
end
function MOCK_FIRE(event, ...)
    local first, heard = ..., 0
    for i = 1, #FRAMES do
        local f = FRAMES[i]
        if f.events[event] and (not f.units[event] or f.units[event] == first) then heard = heard + 1; RunScript(f, "OnEvent", event, ...) end
    end
    return heard
end
function MOCK_ERRORS() return table.concat(ERRORS, "\n") end
function MOCK_LOAD(text, file, addon, ns) return assert(loadstring(text, "@" .. file))(addon, ns) end
"""


class Game:
    def __init__(self, dev=DEV, locale="enUS"):
        self.catalog = Catalog(dev)
        self.lua = lupa.LuaRuntime(unpack_returned_tuples=True)
        g = self.lua.globals()
        methods = self.catalog.methods()
        if methods is None:
            self.lua.execute("METHOD_NAMES = setmetatable({}, { __index = function(_, k) return k:match('^[A-Z]%l') ~= nil end })")
        else:
            g.METHOD_NAMES = self.lua.table_from({m: True for m in methods})
        g.MOCK_EVENT = self._event
        self.lua.execute(LUA)
        self.ns = self.lua.table()
        self.api("GetLocale", f"function() return '{locale}' end")

    def _event(self, name):
        con = self.catalog.con
        if con and not con.execute("select 1 from entries where kind = 'event' and name = ?", (name,)).fetchone():
            raise NotOnForever(f"event {name}: Forever has no such event")
        return True

    def api(self, name, code):
        """Fake one game function. The catalog says whether it exists and when its answer is secret."""
        when = secrecy(name, self.catalog.function(name))
        space, _, short = name.rpartition(".")
        self.lua.globals().MOCK_API(space, short, when, self.lua.eval(code))

    def load(self, folder, addon):
        folder = Path(folder)
        for line in (folder / f"{addon}.toc").read_text(encoding="utf-8").splitlines():
            if line.strip().endswith(".lua"):
                self.lua.globals().MOCK_LOAD((folder / line.strip()).read_text(encoding="utf-8"), line.strip(), addon, self.ns)
        self.fire("ADDON_LOADED", addon)

    def fire(self, event, *args):
        return self.lua.globals().MOCK_FIRE(event, *args)

    def combat(self, on):
        self.lua.globals().MOCK_COMBAT(on)
        self.fire("PLAYER_REGEN_DISABLED" if on else "PLAYER_REGEN_ENABLED")

    def tick(self, seconds=0):
        self.lua.globals().MOCK_TICK(seconds)

    def errors(self):
        return self.lua.globals().MOCK_ERRORS()
