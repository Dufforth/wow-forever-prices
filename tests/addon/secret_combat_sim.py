"""Combat with secret values, outside the game: the game hides some numbers in combat ("secret values") and any
arithmetic, comparison or joining on one raises an error. The fake secret below raises on all of them.

User scenario: casting in a fight must still be logged, the spell values must not break or turn into zeros,
and a cooldown the game hides must not be shown as ready.

    python tests/addon/secret_combat_sim.py
"""
import os
import sys

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "menu_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "menu_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]

lua = L.LuaRuntime(unpack_returned_tuples=True)
for name in ("Locale.lua", "LocaleES.lua"):
    lua.execute(source(name))
lua.execute(MOCK)
for name in ("Core.lua", "OneButton.lua", "SpellCalc.lua", "SpellCalcLive.lua", "ActionBarValues.lua", "SpellAdvisor.lua",
             "SpellAdvisorUI.lua", "SpellValuesSettings.lua"):
    lua.execute(source(name))
g = lua.globals()
C, A = g.DufforthTweaksHelperSpellCalc, g.DufforthTweaksHelperSpellAdvisor
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def near(a, b, tol=0.01):
    return a is not None and abs(a - b) <= tol


lua.execute(r"""
-- A secret: every arithmetic, comparison or joining on it is an error. tonumber passes it through (the worst case).
local function boom() error("attempt to perform arithmetic on a secret value") end
SECRET = setmetatable({}, { __add = boom, __sub = boom, __mul = boom, __div = boom, __mod = boom, __pow = boom,
    __unm = boom, __lt = boom, __le = boom, __concat = boom, __len = boom })
issecretvalue = function(v) return rawequal(v, SECRET) end
local realTonumber = tonumber
tonumber = function(v) if rawequal(v, SECRET) then return v end return realTonumber(v) end

SPELLS = {
  [101] = { "Frostbolt", "Rank 3", 3000, 40, "Launches a bolt of frost at the enemy, causing 100 to 120 Frost damage." },
  [102] = { "Fire Blast", "Rank 2", 0, 40, "Blasts the enemy for 60 to 70 Fire damage." },
}
C_Spell = {
  GetSpellInfo = function(id) local s = SPELLS[id]; if s then return { name = s[1], iconID = 1, castTime = s[3], spellID = id } end end,
  GetSpellName = function(id) local s = SPELLS[id]; return s and s[1] end,
  GetSpellDescription = function(id) return SPELLS[id] and SPELLS[id][5] end,
  GetSpellPowerCost = function(id) return { { type = 0, cost = SPELLS[id][4] } } end,
  IsSpellUsable = function() return true, false end,
  GetSpellCooldown = function() return { startTime = COOLDOWN[1], duration = COOLDOWN[2] } end,
}
GetSpellBonusDamage = function() return 100 end
GetSpellBonusHealing = function() return 50 end
GetSpellCritChance = function() return 10 end
GetCritChance = function() return 5 end
GetRangedCritChance = function() return 5 end
UnitAttackPower = function() return 100, 10, 0 end
UnitRangedAttackPower = function() return 80, 0, 0 end
UnitDamage = function() return 20, 30 end
UnitRangedDamage = function() return 2.8, 40, 50 end
UnitStat = function(_, i) return 0, 50 end
SLOTS = { [1] = 101, [2] = 102 }
GetActionInfo = function(slot) if SLOTS[slot] then return "spell", SLOTS[slot] end end
for i = 1, 2 do local b = CreateFrame("CheckButton", "ActionButton" .. i); b.action = i end
INCOMBAT = false
UnitAffectingCombat = function() return INCOMBAT end
UnitExists = function(u) return u == 'player' or u == 'target' end
UnitCanAttack = function() return true end
UnitIsDead = function() return false end
UnitIsPlayer = function() return false end
UnitName = function(u) return u == 'target' and 'Mottled Boar' or 'Testchar' end
UnitLevel = function() return 10 end
UnitHealth = function(u) return 500 end
UnitHealthMax = function(u) return 500 end
UnitPower = function() return 1000 end
UnitPowerMax = function() return 1000 end
NOW = 100
GetTime = function() return NOW end
COOLDOWN = { 0, 0 }
""")

SECRET_STATS = ("GetSpellBonusDamage = function() return SECRET end; GetSpellBonusHealing = function() return SECRET end;"
                "GetSpellCritChance = function() return SECRET end; GetCritChance = function() return SECRET end;"
                "GetRangedCritChance = function() return SECRET end; UnitAttackPower = function() return SECRET, SECRET, SECRET end;"
                "UnitRangedAttackPower = function() return SECRET, SECRET, SECRET end;"
                "UnitStat = function() return SECRET, SECRET end; UnitDamage = function() return SECRET, SECRET end")
READABLE_STATS = ("GetSpellBonusDamage = function() return 100 end; GetSpellBonusHealing = function() return 50 end;"
                  "GetSpellCritChance = function() return 10 end; GetCritChance = function() return 5 end;"
                  "GetRangedCritChance = function() return 5 end; UnitAttackPower = function() return 100, 10, 0 end;"
                  "UnitRangedAttackPower = function() return 80, 0, 0 end; UnitStat = function() return 0, 50 end;"
                  "UnitDamage = function() return 20, 30 end")

# ---- 1. Spell values: the last readable stats are kept ----
C.Forget()
good = C.Value(101)
check("values: readable stats give a value", good is not None and good.avg > 0)
good_avg = good.avg
lua.execute(SECRET_STATS)
C.Invalidate(False)
ok, v = lua.eval("function() return pcall(DufforthTweaksHelperSpellCalc.Value, 101) end")()
check("values: stats hidden in combat do not raise an error", ok, v)
v = v if ok else None
check("values: stats hidden in combat keep the last readable value", v is not None and near(v.avg, good_avg), (v and v.avg, good_avg))

# ---- 2. Never read before: no value built from zeros, nothing cached, and the next readable read works ----
C.Forget()
lua.execute("DufforthTweaksHelperSpellCalc.lastStats = nil; DufforthTweaksHelperSpellCalc.lastMelee = nil; DufforthTweaksHelperSpellCalc.lastRanged = nil")
ok, v = lua.eval("function() return pcall(DufforthTweaksHelperSpellCalc.Value, 101) end")()
check("first read hidden: no error", ok, v)
v = v if ok else None
check("first read hidden: no value (not a number built from zeros)", v is None, v and v.avg)
lua.execute(READABLE_STATS)
C.Invalidate(False)
v = C.Value(101)
check("first read hidden then readable: the real value comes back (nothing was cached)", v is not None and near(v.avg, good_avg), (v and v.avg, good_avg))

# ---- 3. The cast is logged even when its value cannot be worked out ----
lua.execute("DufforthTweaksHelperSpellCalc.Value = function() error('attempt to perform arithmetic on a secret value') end")
fire = lua.eval("function(e, unit, id) local f = DufforthTweaksHelperSpellAdvisor.events; f.scripts.OnEvent(f, e, unit, nil, id) end")
lua.execute("INCOMBAT = true; DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}")
fire("PLAYER_REGEN_DISABLED")
ok = lua.eval("function() return pcall(function() local f = DufforthTweaksHelperSpellAdvisor.events; f.scripts.OnEvent(f, 'UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 101) end) end")()
check("cast: the handler does not raise when the value fails", ok)
fire("PLAYER_REGEN_ENABLED")
total = lua.eval("(function() local n = 0 for _, c in pairs(DufforthTweaksHelperDB.spellAdvisor or {}) do local f = c.fights[#c.fights]; if f then n = n + f.total end end return n end)()")
check("cast: the cast is in the fight log although its value failed", total == 1, total)
lua.execute("DufforthTweaksHelperSpellCalc.Value = nil")  # restored below by reloading the source
lua.execute(source("SpellCalcLive.lua").replace("local C = DufforthTweaksHelperSpellCalc", "local C = DufforthTweaksHelperSpellCalc", 1))
C = lua.globals().DufforthTweaksHelperSpellCalc

# ---- 4. Cooldown hidden in combat: unknown, never "ready" ----
lua.execute("INCOMBAT = true; C_Spell.GetSpellCooldown = function() return { startTime = SECRET, duration = SECRET } end")
C.Forget()
lua.execute("DufforthTweaksHelperSpellCalc.lastStats = nil")
cands = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")()
ready = {c["name"]: c["ready"] for c in cands.values()}
check("cooldown hidden: both bar spells are still candidates", set(ready) == {"Frostbolt", "Fire Blast"}, ready)
check("cooldown hidden, never seen: not presented as ready (unknown)", all(r is not True for r in ready.values()), ready)
check("cooldown hidden, never seen: not marked as on cooldown either", all(r is not False for r in ready.values()), ready)
now = lua.eval("function() local p, why, c, note = DufforthTweaksHelperSpellAdvisor.Now(); return p and p.name, why, p and p.ready, note end")
name, why, pready, note = now()
check("in combat with hidden cooldowns the advisor still suggests a spell", name is not None, (name, why))
check("that suggestion does not claim ready and says why", pready is not True and note is not None, (pready, note))

# A cooldown learned while readable, then a cast while hidden: not ready until it has passed.
lua.execute("INCOMBAT = false; NOW = 200; COOLDOWN = { 190, 8 }; C_Spell.GetSpellCooldown = function() return { startTime = COOLDOWN[1], duration = COOLDOWN[2] } end")
cands = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")()
ready = {c["name"]: c["ready"] for c in cands.values()}
check("cooldown readable and running: not ready", ready.get("Frostbolt") is False, ready)
lua.execute("COOLDOWN = { 0, 0 }; NOW = 300")
cands = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")()
ready = {c["name"]: c["ready"] for c in cands.values()}
check("cooldown readable and finished: ready", ready.get("Frostbolt") is True, ready)
lua.execute("INCOMBAT = true; NOW = 400; C_Spell.GetSpellCooldown = function() return { startTime = SECRET, duration = SECRET } end")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", 101)
lua.execute("NOW = 402")
cands = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")()
ready = {c["name"]: c["ready"] for c in cands.values()}
check("cast 2 s ago, cooldown hidden, learned length 8 s: not ready", ready.get("Frostbolt") is False, ready)
lua.execute("NOW = 420")
cands = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")()
ready = {c["name"]: c["ready"] for c in cands.values()}
check("cast 20 s ago, cooldown hidden, learned length 8 s: ready again", ready.get("Frostbolt") is True, ready)

# ---- 5. The advisor's spell list is rebuilt only when bars, spells, stats or buffs change ----
lua.execute(READABLE_STATS)
lua.execute("INCOMBAT = false; COOLDOWN = { 0, 0 }; C_Spell.GetSpellCooldown = function() return { startTime = COOLDOWN[1], duration = COOLDOWN[2] } end")
lua.execute("""
DufforthTweaksHelperSpellCalc.Forget(); VALUE_CALLS = 0
local realValue = DufforthTweaksHelperSpellCalc.Value
DufforthTweaksHelperSpellCalc.Value = function(id) VALUE_CALLS = VALUE_CALLS + 1; return realValue(id) end
""")
cand = lua.eval("function() return DufforthTweaksHelperSpellAdvisor.Candidates() end")
V = lua.globals().DufforthTweaksHelperSpellValues
first = cand()
for _ in range(30):
    cand()
calls = lua.eval("VALUE_CALLS")
check("candidates: 31 ticks with nothing changed build the list once (2 spells = 2 value reads)", calls == 2, calls)
check("candidates: the list is the same", len(list(first.values())) == 2 and len(list(cand().values())) == 2)
lua.execute("COOLDOWN = { 500, 30 }; C_Spell.GetSpellCooldown = function() return { startTime = COOLDOWN[1], duration = COOLDOWN[2] } end; NOW = 510")
r = {c["name"]: c["ready"] for c in cand().values()}
check("candidates: a cooldown starting is still seen at once without a rebuild", r.get("Frostbolt") is False and lua.eval("VALUE_CALLS") == 2, (r, lua.eval("VALUE_CALLS")))
lua.execute("COOLDOWN = { 0, 0 }; NOW = 600")
V.MarkDirty()
cand()
check("candidates: a bar change rebuilds", lua.eval("VALUE_CALLS") == 4, lua.eval("VALUE_CALLS"))
lua.execute("DufforthTweaksHelperSpellCalc.Invalidate(false)")
cand()
check("candidates: a stat or buff change rebuilds", lua.eval("VALUE_CALLS") == 6, lua.eval("VALUE_CALLS"))
lua.execute(SECRET_STATS)
lua.execute("DufforthTweaksHelperSpellCalc.Forget(); DufforthTweaksHelperSpellCalc.lastStats = nil; VALUE_CALLS = 0")
none = cand()
cand()
check("candidates: a list built from unreadable stats is not kept (tries again next tick)", lua.eval("VALUE_CALLS") == 4 and len(list(none.values())) == 0, lua.eval("VALUE_CALLS"))

print()
print("FAILED: " + ", ".join(fails) if fails else "all secret-combat checks passed")
sys.exit(1 if fails else 0)
