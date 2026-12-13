"""The low-health heal hint and the finisher hint (HealthHint.lua), outside the game, with fake secret values: the
game's health percent is hidden in a fight and any arithmetic or comparison on it raises an error. The hints may only
hand it to the icon's transparency.

User scenario: in a fight my heal icon shows when my health is under the limit and is invisible above it; the
finishing icon shows only on a living enemy target under its limit; with the switch off, a missing game function or
no known spell nothing is drawn; the icons never catch a click, and a fight of health events makes no garbage.

    python tests/addon/health_hint_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, "..", "..", "addon", "DufforthTweaksHelper")


def source(name):
    return open(os.path.join(ADDON, name), encoding="utf-8").read()


lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
-- A secret: every arithmetic, comparison or joining on it is an error.
local function boom() error("attempt to perform arithmetic on a secret value") end
local meta = { __add = boom, __sub = boom, __mul = boom, __div = boom, __mod = boom, __pow = boom,
    __unm = boom, __lt = boom, __le = boom, __concat = boom, __len = boom, __eq = nil }
SECRET_ON = setmetatable({ alpha = 1 }, meta)   -- what the curve gives under the limit
SECRET_OFF = setmetatable({ alpha = 0 }, meta)  -- and at or above it
issecretvalue = function(v) return rawequal(v, SECRET_ON) or rawequal(v, SECRET_OFF) end

-- A frame that records what the hints do to it.
local function object()
  local o = { shown = true, children = {}, registered = {}, unitEvents = {}, mouse = nil, alpha = 1 }
  function o:SetSize() end
  function o:SetAllPoints() end
  function o:EnableMouse(v) self.mouse = v end
  function o:Show() self.shown = true end
  function o:Hide() self.shown = false end
  function o:IsShown() return self.shown end
  function o:SetAlpha(a) self.alpha = a end
  function o:ClearAllPoints() self.points = nil end
  function o:SetPoint(...) self.points = { ... } end
  function o:SetScript(k, f) self[k] = f end
  function o:RegisterEvent(e) self.registered[e] = true end
  function o:RegisterUnitEvent(e, u) self.unitEvents[e] = u end
  function o:SetTexture(t) self.texture = t end
  function o:CreateTexture() return object() end
  return o
end
ALLFRAMES = {}
UIParent = object()
function CreateFrame() local f = object(); ALLFRAMES[#ALLFRAMES + 1] = f; return f end

-- Curves: AddPoint(x, y); a step curve answers the y of the last point at or below x.
C_CurveUtil = { CreateCurve = function()
  local c = { pts = {} }
  function c:SetType() end
  function c:AddPoint(x, y) self.pts[#self.pts + 1] = { x, y } end
  return c
end }
Enum = { LuaCurveType = { Step = 1 } }
CURVE_CALLS = 0
PCT = { player = 1.0, target = 1.0 }
UnitHealthPercent = function(unit, usePredicted, curve)
  CURVE_CALLS = CURVE_CALLS + 1
  assert(usePredicted == true and curve and curve.pts, "needs the curve")
  local y = 0
  for _, p in ipairs(curve.pts) do if p[1] <= PCT[unit] then y = p[2] end end
  return y == 1 and SECRET_ON or SECRET_OFF
end

INCOMBAT, HAS_TARGET, TARGET_DEAD, TARGET_HOSTILE, USABLE = true, true, false, true, true
UnitAffectingCombat = function() return INCOMBAT end
UnitExists = function(u) return u == "player" or HAS_TARGET end
UnitCanAttack = function() return TARGET_HOSTILE end
UnitIsDead = function() return TARGET_DEAD end
IsUsableSpell = function() return USABLE, false end
TOKEN = "PALADIN"
KNOWN = { ["Flash of Light"] = true, ["Hammer of Wrath"] = true }
DESC = "Hurls a hammer at an enemy below 20% health, dealing damage."
C_Spell = {
  GetSpellInfo = function(n) return { name = n, spellID = 7 } end,
  GetSpellDescription = function() return DESC end,
}
DufforthTweaksHelperOneButton = { Token = function() return TOKEN end, SpellIcon = function(n) return "icon:" .. n end }
DufforthTweaksHelperWarrior = { KnownSpells = function() return KNOWN end }
DufforthTweaksHelperSpellAdvisor = { frame = object() }
""")
for name in ("Settings.lua", "HealthHint.lua"):
    lua.execute(source(name))
lua.execute(r"""
HH = DufforthTweaksHelperHealthHint
S = DufforthTweaksHelperSettings
DufforthTweaksHelperDB = {}
function BOOT() HH.Build() end
function FIRE(kind, event, arg) local h = HH.hints[kind]; h.events.OnEvent(h.events, event, arg) end
function SHOWN(kind) return HH.hints[kind].frame.shown end
function ALPHA(kind) return rawget(HH.hints[kind].icon, "alpha") end
function RESET()
  PCT.player, PCT.target = 1.0, 1.0
  INCOMBAT, HAS_TARGET, TARGET_DEAD, TARGET_HOSTILE, USABLE = true, true, false, true, true
  DufforthTweaksHelperDB = {}
  KNOWN = { ["Flash of Light"] = true, ["Hammer of Wrath"] = true }
end
""")
g = lua.globals()
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def run(code):
    return lua.execute(code)


run("BOOT()")
run("RESET()")
run("HH.Refresh()")

# ---- Heal hint: your health against the limit (default 35%) ----
run("PCT.player = 1.0; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: full health, in a fight: the frame exists but the icon is invisible", run("return SHOWN('heal') and ALPHA('heal') == SECRET_OFF"))
run("PCT.player = 0.58; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: 58% (limit 35): invisible", run("return ALPHA('heal') == SECRET_OFF"))
run("PCT.player = 0.20; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: 20% (limit 35): visible", run("return SHOWN('heal') and ALPHA('heal') == SECRET_ON"))
run("PCT.player = 0.35; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: exactly at the limit: invisible", run("return ALPHA('heal') == SECRET_OFF"))
run("DufforthTweaksHelperDB.settings = { healHintLimit = 50 }; HH.Limits(); PCT.player = 0.45; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: limit raised to 50 in Settings: 45% shows", run("return ALPHA('heal') == SECRET_ON"))
run("DufforthTweaksHelperDB.settings.healHintLimit = 500; HH.Limits()")
check("heal: a silly saved limit is clamped to 95", run("return HH.HealLimit() == 95"))
run("RESET(); HH.Limits(); PCT.player = 0.2; INCOMBAT = false; FIRE('heal', 'PLAYER_REGEN_ENABLED')")
check("heal: out of combat nothing is shown (the advisor heals after a fight)", run("return not SHOWN('heal')"))
run("INCOMBAT = true; FIRE('heal', 'PLAYER_REGEN_DISABLED')")
check("heal: back in combat it shows again", run("return SHOWN('heal') and ALPHA('heal') == SECRET_ON"))
run("USABLE = false; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: a spell you cannot cast now (no mana) hides the hint", run("return not SHOWN('heal')"))
run("RESET(); KNOWN = {}; HH.Rescan(); FIRE('heal', 'SPELLS_CHANGED')")
check("heal: spell not known: nothing", run("return not SHOWN('heal')"))
run("TOKEN = 'WARRIOR'; KNOWN = { Execute = true }; HH.Rescan(); PCT.player = 0.1; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: a Warrior has no heal spell: nothing", run("return not SHOWN('heal')"))
run("TOKEN = 'PALADIN'; RESET(); HH.Rescan()")
check("heal: the icon is the class's own heal spell", run("return HH.hints.heal.pic.texture == 'icon:Flash of Light'"))
run("PCT.player = 0.2; FIRE('heal', 'UNIT_HEALTH', 'player')")
check("heal: another unit's health event is ignored", run("local c = CURVE_CALLS; FIRE('heal', 'UNIT_HEALTH', 'target'); return CURVE_CALLS == c"))

# ---- Finisher hint: the target's health ----
run("RESET(); HH.Rescan(); PCT.target = 1.0; FIRE('finish', 'PLAYER_TARGET_CHANGED')")
check("finisher: the limit comes from the spell's own text (20)", run("return HH.hints.finish.limit == 20"))
check("finisher: full health target: invisible", run("return SHOWN('finish') and ALPHA('finish') == SECRET_OFF"))
run("PCT.target = 0.58; FIRE('finish', 'UNIT_HEALTH', 'target')")
check("finisher: 58%: invisible", run("return ALPHA('finish') == SECRET_OFF"))
run("PCT.target = 0.07; FIRE('finish', 'UNIT_HEALTH', 'target')")
check("finisher: 7%: visible", run("return SHOWN('finish') and ALPHA('finish') == SECRET_ON"))
run("TARGET_DEAD = true; FIRE('finish', 'UNIT_HEALTH', 'target')")
check("finisher: dead target: hidden (plain check, not the percent)", run("return not SHOWN('finish')"))
run("TARGET_DEAD = false; HAS_TARGET = false; FIRE('finish', 'PLAYER_TARGET_CHANGED')")
check("finisher: no target: hidden", run("return not SHOWN('finish')"))
run("HAS_TARGET = true; TARGET_HOSTILE = false; FIRE('finish', 'PLAYER_TARGET_CHANGED')")
check("finisher: a friendly target: hidden", run("return not SHOWN('finish')"))
run("TARGET_HOSTILE = true; INCOMBAT = false; FIRE('finish', 'PLAYER_TARGET_CHANGED')")
check("finisher: out of combat on a living enemy at 7% still shows", run("return SHOWN('finish') and ALPHA('finish') == SECRET_ON"))
run("DESC = 'Hurls a hammer.'")
run("RESET(); HH.Rescan()")
run("DufforthTweaksHelperDB.settings = { finishHintLimit = 30 }; HH.Rescan(); PCT.target = 0.25; FIRE('finish', 'UNIT_HEALTH', 'target')")
check("finisher: text without a limit: the Settings limit (30) is used", run("return HH.hints.finish.limit == 30 and ALPHA('finish') == SECRET_ON"))
run("DESC = 'Hurls a hammer at an enemy below 20% health.'")
run("RESET(); TOKEN = 'DRUID'; KNOWN = { ['Ferocious Bite'] = true }; HH.Rescan(); PCT.target = 0.15; FIRE('finish', 'UNIT_HEALTH', 'target')")
check("finisher: a class with no rule spell uses the plain default of 20%", run("return HH.hints.finish.limit == 20 and ALPHA('finish') == SECRET_ON"))
run("TOKEN = 'PALADIN'; RESET(); HH.Rescan()")

# ---- Off in Settings, functions missing ----
run("PCT.player = 0.1; PCT.target = 0.05; FIRE('heal', 'UNIT_HEALTH', 'player'); FIRE('finish', 'UNIT_HEALTH', 'target')")
check("both visible before turning them off", run("return SHOWN('heal') and SHOWN('finish')"))
run("S.SetOn('healthHint', false); HH.Refresh()")
check("off in Settings: both hidden", run("return not SHOWN('heal') and not SHOWN('finish')"))
run("S.SetOn('healthHint', true); HH.Refresh()")
check("on again: both back", run("return SHOWN('heal') and SHOWN('finish')"))
run("SAVED = UnitHealthPercent; UnitHealthPercent = nil; HH.Refresh()")
check("UnitHealthPercent missing: no hint, no error", run("return not SHOWN('heal') and not SHOWN('finish')"))
run("UnitHealthPercent = SAVED; SAVEDC = C_CurveUtil; C_CurveUtil = nil; HH.Refresh()")
check("curve functions missing: no hint, no error", run("return not SHOWN('heal') and not SHOWN('finish')"))
run("C_CurveUtil = SAVEDC; HH.Refresh()")
check("functions back: hints back", run("return SHOWN('heal') and SHOWN('finish')"))

# ---- The Settings tab lists the switch ----
check("Settings lists the health hints switch, on by default, and it drives the hint",
      run("""local f; for _, x in ipairs(S.Features()) do if x.key == 'healthHint' then f = x end end
             if not f or not f.get() then return false end
             f.set(false); local off = not HH.On() and not SHOWN('heal'); f.set(true)
             return off and HH.On() and SHOWN('heal')"""))
check("both limits and the switch have a plain hover text", run("return #HH.TIPS.switch > 40 and #HH.TIPS.heal > 20 and #HH.TIPS.finish > 20"))

# ---- Frames: no mouse, own unit's events only, no per-frame work, small, beside the advisor icon ----
check("no frame takes mouse input", run("for _, f in ipairs(ALLFRAMES) do if f.mouse == true then return false end end return true"))
check("both icons have mouse input switched off explicitly",
      run("return HH.hints.heal.frame.mouse == false and HH.hints.heal.icon.mouse == false and HH.hints.finish.frame.mouse == false"))
check("health events are for the hint's own unit only",
      run("local a, b = HH.hints.heal.events.unitEvents, HH.hints.finish.events.unitEvents "
          "return a.UNIT_HEALTH == 'player' and a.UNIT_MAXHEALTH == 'player' and b.UNIT_HEALTH == 'target' and b.UNIT_MAXHEALTH == 'target'"))
check("target changes only for the finisher", run("return HH.hints.finish.events.registered.PLAYER_TARGET_CHANGED and not HH.hints.heal.events.registered.PLAYER_TARGET_CHANGED"))
check("no OnUpdate anywhere (no per-frame work)", run("for _, f in ipairs(ALLFRAMES) do if f.OnUpdate then return false end end return true"))
check("the icons hang off the next-spell icon (they move with it)",
      run("local p = HH.hints.heal.frame.points; local q = HH.hints.finish.frame.points; "
          "return p[2] == DufforthTweaksHelperSpellAdvisor.frame and q[2] == DufforthTweaksHelperSpellAdvisor.frame"))

# ---- Allocation: a fight of health events makes (almost) no garbage ----
run("collectgarbage('collect'); collectgarbage('stop')")
run("PCT.player = 0.2; PCT.target = 0.1")
before = run("return collectgarbage('count')")
N = 4000
run("for i = 1, %d do FIRE('heal', 'UNIT_HEALTH', 'player'); FIRE('finish', 'UNIT_HEALTH', 'target') end" % N)
after = run("return collectgarbage('count')")
run("collectgarbage('restart')")
per_event = (after - before) * 1024 / (2 * N)
check("allocation: a health event makes under 64 bytes of garbage", per_event < 64, round(per_event, 1))
print("      %.1f bytes per event" % per_event)

print()
print("FAILED: " + ", ".join(fails) if fails else "all ok")
sys.exit(1 if fails else 0)
