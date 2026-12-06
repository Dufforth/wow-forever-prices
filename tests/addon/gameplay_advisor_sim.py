"""The gameplay advisor (GameplayAdvisor.lua) and its simulation (GameplayAdvisorSim.lua) on synthetic logs, one character per
rule, with the expected numbers worked out by hand: cooldowns left unused, strong spells cast rarely or no longer,
the opener (from the logs, and a class opener you have but don't open with), resource sitting full, running out,
deaths with several enemies, a slow zone, buffs at the pull, the pet, idle time; the simulation math itself; that it
never edits macros or the saved log; and tools/gameplay_report.py printing the same report from a saved file.

    python tests/addon/gameplay_advisor_sim.py
"""
import os
import subprocess
import sys
import tempfile

import lupa.lua51 as L
from parts import expand

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
CALLS = {}
for _, name in ipairs({ "CreateMacro", "EditMacro", "DeleteMacro", "SetBinding", "SetBindingMacro", "PickupMacro", "PlaceAction" }) do
  _G[name] = function() CALLS[#CALLS + 1] = name end
end
""")
for name in expand(("GameplayLog.lua", "GameplayAdvisorSim.lua", "GameplayAdvisor.lua")):
    lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
lua.execute(r"""
GL, S, A = DufforthTweaksHelperGameplayLog, DufforthTweaksHelperGameplaySim, DufforthTweaksHelperGameplayAdvisor
CLOCK = 1800000000
GL.game.time = function() return CLOCK end
function CHAR(guid, class)
  local c = GL.Char(guid); c.name = "Test" .. guid; c.class = class; c.level = 20; return c
end
-- times: "0,3,6" for n casts every `gap` seconds from `from`
function TIMES(n, gap, from)
  local t = {}
  for i = 0, n - 1 do t[#t + 1] = string.format("%.1f", (from or 0) + i * gap) end
  return table.concat(t, ",")
end
function FIGHT(c, f)
  f.at = f.at or CLOCK - 60; f.lvl = f.lvl or 20; f.zone = f.zone or "Durotar"; f.result = f.result or "won"
  f.enemies = f.enemies or 1; f.kills = 1; f.xp = 0
  local dmg = 0
  for _, d in pairs(f.dmgBy or {}) do dmg = dmg + d end
  f.dmg = f.dmg or dmg
  GL.Record(c, f)
end
function IDS(c)
  local recs = A.Recommend(c)
  local out = {}
  for i, r in ipairs(recs) do out[r.id] = r end
  return out, recs
end
""")
g = lua.globals()
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail != "" and not ok else ""))
    if not ok:
        fails.append(name)


def near(a, b, tol=0.01):
    return a is not None and abs(a - b) <= tol


def recs(guid):
    ids, _ = g.IDS(g.GL.Char(guid))
    return dict(ids.items())


S = g.S

# ---- Simulation math ----
check("sim: casts that fit in 30 s with a 10 s cooldown", S.Possible(30, 10) == 3 and S.Possible(1, 10) == 0 and S.Possible(11.5, 10) == 2)
run = lua.eval("S.Run({ { dmg = 1000, sec = 20, result = 'won', enemies = 1 } }, function() return 200 end)")
check("sim: +200 damage in a 1000-damage 20 s fight: 50 -> 60 DPS, 20 -> 16.67 s to kill",
      near(run.dpsBefore, 50) and near(run.dpsAfter, 60) and near(run.ttkBefore, 20) and near(run.ttkAfter, 16.6667) and near(run.gain, 20))
check("sim: died and unknown-damage fights are left out",
      lua.eval("S.Run({ { dmg = 1000, sec = 20, result = 'died' }, { sec = 20 } }, nil)") is None)
check("sim: cooldown needs 3 gaps", lua.eval("S.Cooldown({ { times = { X = '0,10' } }, { times = { X = '0,12' } } }, 'X')") is None
      and lua.eval("S.Cooldown({ { times = { X = '0,10.2,20.2' } }, { times = { X = '0,12' } } }, 'X')") == 10)
st = lua.eval("S.SaveTime(1000, 3600, 1800)")
check("sim: XP per hour when half the time comes back", near(st.before, 1000) and near(st.after, 2000) and near(st.gain, 100))
lift = lua.eval("S.Lift({ { dmg = 100, sec = 10, result = 'won' }, { dmg = 300, sec = 10, result = 'won' } }, function(f) return f.dmg == 100 end, 30)")
check("sim: lifting a slow fight is capped at +30%", near(lift.dpsAfter, (130 + 300) / 20))

# ---- Cooldown left unused ----
lua.execute(r"""
local c = CHAR("CD", "WARRIOR")
for i = 1, 12 do
  local two = i <= 3
  FIGHT(c, { sec = 30, casts = { Bolt = 10, Strike = two and 2 or 1 },
    times = { Bolt = TIMES(10, 3), Strike = two and "1.5,11.5" or "1.5" },
    dmgBy = { Bolt = 400, Strike = two and 200 or 100 }, open = "Strike>Bolt>Bolt" })
end
""")
r = recs("CD")
cd = r["cooldown:Strike"]
check("cooldown: Strike ready 36 times, cast 15: suggested", cd is not None)
if cd:
    s = cd.sim
    check("cooldown: evidence has the counts and the cooldown from the logs",
          "cast 15 times in 12 fights" in cd.evidence[1] and "ready about 36 times" in cd.evidence[1] and "about 10 s" in cd.evidence[1], cd.evidence[1])
    check("cooldown: damage per cast vs the filler", "Strike did about 100" in cd.evidence[2] and "Bolt, about 40" in cd.evidence[2], cd.evidence[2])
    check("cooldown: simulated 17.5 -> 21 DPS (+20%)", near(s.dpsBefore, 17.5) and near(s.dpsAfter, 21) and near(s.gain, 20), (s.dpsBefore, s.dpsAfter))
    check("cooldown: simulated time to kill 30 -> 24.96 s", near(s.ttkBefore, 30) and near(s.ttkAfter, (9 * 30 * 500 / 620 + 3 * 30 * 600 / 660) / 12), s.ttkAfter)
check("cooldown: the filler itself is not flagged", "rare:Bolt" not in r and "cooldown:Bolt" not in r)

# ---- A strong spell cast rarely, and one no longer cast ----
lua.execute(r"""
local c = CHAR("RARE", "MAGE")
for i = 1, 12 do
  local blast = i <= 2
  FIGHT(c, { sec = 20, casts = { Bolt = 6, Blast = blast and 1 or nil }, times = { Bolt = TIMES(6, 3) },
    dmgBy = { Bolt = 240, Blast = blast and 120 or nil }, open = "Bolt>Bolt>Bolt" })
end
c.spells["Old Blast"] = { casts = 30, fights = 10, dmg = 3000, dmgCasts = 30 }
""")
r = recs("RARE")
rare = r["rare:Blast"]
check("rare: Blast cast in 2 of 12 fights: suggested", rare is not None and rare.title == "Cast Blast more often")
if rare:
    check("rare: evidence", "cast in 2 of your last 12 fights" in rare.evidence[1], rare.evidence[1])
    check("rare: simulated 13 -> 16.33 DPS (+25.6%)", near(rare.sim.dpsBefore, 13) and near(rare.sim.dpsAfter, 16.3333) and near(rare.sim.gain, 25.641), rare.sim.gain)
old = r["rare:Old Blast"]
check("rare: a strong spell no longer cast says so", old is not None and old.title == "You stopped casting Old Blast")
if old:
    check("rare: its damage per cast comes from the all-time totals: +60 a fight", near(old.sim.dpsAfter, (3120 + 12 * 60) / 240))

# ---- Opener from the logs ----
lua.execute(r"""
local c = CHAR("OPEN", "MAGE")
for i = 1, 6 do FIGHT(c, { sec = 20, casts = { Bolt = 5 }, dmgBy = { Bolt = 400 }, open = "Bolt>Bolt>Bolt" }) end
for i = 1, 4 do FIGHT(c, { sec = 16, casts = { Bolt = 4, Mark = 1 }, dmgBy = { Bolt = 400 }, open = "Mark>Bolt>Bolt" }) end
""")
op = recs("OPEN").get("opener:Mark")
check("opener: Mark kills faster than the usual Bolt opener: suggested", op is not None and op.title == "Open with Mark")
if op:
    check("opener: evidence for both openers", "Opened with Mark in 4 fights: 25 damage per second, 16.0 s" in op.evidence[1]
          and "Opened with Bolt in 6 fights: 20 damage per second, 20.0 s" in op.evidence[2], list(op.evidence.values()))
    check("opener: simulated 21.74 -> 25 DPS, 18.4 -> 16 s to kill",
          near(op.sim.dpsBefore, 4000 / 184) and near(op.sim.dpsAfter, 25) and near(op.sim.ttkBefore, 18.4) and near(op.sim.ttkAfter, 16), (op.sim.dpsAfter, op.sim.ttkAfter))
lua.execute(r"""
local c = CHAR("OPEN2", "WARRIOR")
for i = 1, 10 do FIGHT(c, { sec = 20, casts = { ["Heroic Strike"] = 5, Charge = 1 }, times = { ["Heroic Strike"] = TIMES(5, 3, 1) },
  dmgBy = { ["Heroic Strike"] = 400 }, open = "Heroic Strike>Charge>Heroic Strike" }) end
""")
op2 = recs("OPEN2").get("opener:Charge")
check("opener: a class opener you cast but never open with: try it (not simulated)",
      op2 is not None and op2.sim is None and "Not simulated" in op2.note and "opened only 0 of 10" in op2.evidence[1])

# ---- Resource full, and running out ----
lua.execute(r"""
local c = CHAR("RES", "ROGUE")
for i = 1, 10 do FIGHT(c, { sec = 30, casts = { ["Sinister Strike"] = 10 }, times = { ["Sinister Strike"] = TIMES(10, 3) },
  dmgBy = { ["Sinister Strike"] = 500 }, powerType = "ENERGY", powerSec = 30, capped = 6,
  err = i <= 4 and { energy = 2 } or nil, open = "Sinister Strike" }) end
""")
r = recs("RES")
cap = r.get("capped")
check("resource: energy full 20% of fight time: suggested", cap is not None and "(20%)" in cap.evidence[1], cap and cap.evidence[1])
if cap:
    check("resource: simulated with the stated assumption: 16.67 -> 19.17 DPS (+15%)",
          near(cap.sim.dpsAfter, 5750 / 300) and near(cap.sim.gain, 15) and "assumes 10 energy a second and 40" in cap.evidence[2])
ran = r.get("ran-out")
check("resource: out of energy in 4 of 10 fights", ran is not None and "in 4 of your last 10 fights" in ran.evidence[1] and ran.sim is None)

# ---- Deaths with several enemies ----
lua.execute(r"""
local c = CHAR("DIE", "WARRIOR")
for i = 1, 4 do FIGHT(c, { sec = 10, casts = { Hit = 3 }, dmgBy = { Hit = 100 }, enemies = i <= 2 and 2 or 1, result = i <= 2 and "died" or "won", takenBy = { Testwolf = 500 } }) end
FIGHT(c, { sec = 10, casts = { Hit = 3 }, dmgBy = { Hit = 100 }, enemies = 1, result = "died", takenBy = { Testboar = 300 } })
local d = GL.Recent(c.deaths, GL.DEATHS)
d[1].down = 50; d[2].down = 60; d[3].down = 100
c.total.xp = 36000; c.total.combat = 3600; c.total.active = 3600; c.total.idle = 3600; c.total.dead = 3600
""")
dr = recs("DIE").get("pulls")
check("deaths: 2 of 3 deaths with 2+ enemies: pull one at a time", dr is not None and "2 of your last 3 deaths" in dr.evidence[1])
if dr:
    check("deaths: died in 2 of 2 multi fights, 1 of 3 single", "died in 2 of 2. With one enemy: 1 of 3" in dr.evidence[2], dr.evidence[2])
    check("deaths: most deaths to the right enemy", "Most deaths to: Testwolf" in dr.evidence[3])
    check("deaths: 160 s back: XP per hour 9000 -> 9101 (simulated)", dr.sim.kind == "xp" and near(dr.sim.before, 9000) and near(dr.sim.after, 36000 * 3600 / 14240), dr.sim.after)

# ---- A slow zone ----
lua.execute(r"""
local c = CHAR("ZONE", "PRIEST")
c.zones = { ["Zone A"] = { sec = 3600, xp = 10000, lvl = 20 * 3600, kills = 0, deaths = 0 },
            ["Zone B"] = { sec = 3600, xp = 30000, lvl = 21 * 3600, kills = 0, deaths = 0 },
            ["Zone C"] = { sec = 3600, xp = 1000, lvl = 40 * 3600, kills = 0, deaths = 0 } }
c.total.xp = 41000; c.total.active = 10800
""")
r = recs("ZONE")
z = r.get("zone:Zone A")
check("zone: 10,000 XP per hour vs 30,000 at the same level: suggested", z is not None and "10000 XP per hour over 1 h 00 min (about level 20)" in z.evidence[1], z and z.evidence[1])
if z:
    check("zone: simulated overall XP per hour 13,667 -> 20,333", near(z.sim.before, 41000 / 3) and near(z.sim.after, 61000 / 3) and near(z.sim.gain, 48.78, 0.01))
check("zone: the fast zone and a zone with no peers are not flagged", "zone:Zone B" not in r and "zone:Zone C" not in r)

# ---- Buffs at the pull, and the pet ----
lua.execute(r"""
local c = CHAR("BUFF", "WARRIOR")
for i = 1, 12 do
  local up = i <= 6
  FIGHT(c, { sec = 10, casts = { Hit = 3 }, dmgBy = { Hit = up and 300 or 240 }, buffs = up and "Battle Shout,Testbuff" or "Testbuff" })
end
local h = CHAR("PET", "HUNTER")
for i = 1, 10 do FIGHT(h, { sec = 10, casts = { Shot = 3 }, dmgBy = { Shot = i <= 4 and 200 or 250 }, pet = i > 4 }) end
""")
r = recs("BUFF")
b = r.get("buff:Battle Shout")
check("buff: Battle Shout up in 6 of 12 pulls, faster with it: suggested", b is not None and "up at the pull in 6 of 12" in b.evidence[1])
if b:
    check("buff: simulated 27 -> 30 DPS (+11.1%)", near(b.sim.dpsBefore, 27) and near(b.sim.dpsAfter, 30) and near(b.sim.gain, 11.111))
check("buff: a buff you always have is not flagged", "buff:Testbuff" not in r)
p = recs("PET").get("pet")
check("pet: no pet in 4 of 10 pulls: suggested, simulated +8.7%", p is not None and near(p.sim.gain, 200 / 2300 * 100), p and p.sim and p.sim.gain)
check("pet: not suggested to a class without a pet", "pet" not in r)

# ---- Idle ----
lua.execute(r"""
local c = CHAR("IDLE", "DRUID")
c.total.combat = 1800; c.total.active = 1800; c.total.idle = 2400; c.total.xp = 12000
""")
i = recs("IDLE").get("idle")
check("idle: 40% idle: suggested, XP per hour 7,200 -> 10,286 (simulated)", i is not None and "(40%)" in i.evidence[1] and near(i.sim.after, 12000 * 3600 / 4200))

# ---- Few fights, ordering, lines, safety ----
lua.execute(r"""
local c = CHAR("FEW", "MAGE")
for i = 1, 3 do FIGHT(c, { sec = 10, casts = { Bolt = 3 }, dmgBy = { Bolt = 100 }, open = "Bolt" }) end
""")
few = recs("FEW")
check("few fights: no fight advice", len(list(few.keys())) == 0, list(few.keys()))
_, ordered = g.IDS(g.GL.Char("RARE"))
gains = [ordered[k].gain for k in range(1, len(ordered) + 1)]
check("biggest simulated gain first", gains == sorted(gains, reverse=True), gains)
lines = lua.eval("A.RecLines(IDS(GL.Char('CD'))['cooldown:Strike'])")
text = [lines[k] for k in range(1, len(lines) + 1)]
check("hover lines: title, evidence, simulated result labelled as simulated, what to do",
      text[0] == "Use Strike whenever it is ready" and any(t.startswith("Simulated over 12 fights: 18 -> 21 damage per second (+20.0%)") for t in text)
      and any(t.startswith("Simulated time to kill one enemy: 30.0 s -> 25.0 s") for t in text) and text[-1].startswith("Cast Strike as soon"), text)
lua.execute(r"""
local function Dump(v, seen)
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. Dump(v[k] ~= nil and v[k] or v[tonumber(k)]) end
  return "{" .. table.concat(out, ",") .. "}"
end
BEFORE = Dump(DufforthTweaksHelperDB)
for guid in pairs(DufforthTweaksHelperDB.gameplay.chars) do A.Recommend(GL.Char(guid)) end
AFTER = Dump(DufforthTweaksHelperDB)
""")
check("Recommend only reads: the saved log is unchanged", g.BEFORE == g.AFTER)
check("Recommend never touches macros, bindings or bars", len(g.CALLS) == 0)
allrecs = [r for guid in ("CD", "RARE", "OPEN", "OPEN2", "RES", "DIE", "ZONE", "BUFF", "PET", "IDLE") for r in recs(guid).values()]
check("every suggestion has evidence and either a simulation or why not",
      all(len(r.evidence) >= 1 and (r.sim is not None or r.note) for r in allrecs), [r.id for r in allrecs if not (r.sim is not None or r.note)])
check("no Unicode in any suggestion text", all(all(ord(ch) < 128 for ch in str(line)) for r in allrecs for line in lua.eval("A.RecLines")(r).values()))

# ---- The offline report reads the same saved settings ----
lua.execute(r"""
local function Ser(v, ind)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) ~= "table" then return tostring(v) end
  local out = { "{" }
  for k, x in pairs(v) do
    local key = type(k) == "string" and string.format("[%q]", k) or "[" .. tostring(k) .. "]"
    out[#out + 1] = key .. " = " .. Ser(x) .. ","
  end
  out[#out + 1] = "}"
  return table.concat(out, "\n")
end
SAVED = "DufforthTweaksHelperDB = " .. Ser(DufforthTweaksHelperDB)
""")
with tempfile.TemporaryDirectory() as tmp:
    path = os.path.join(tmp, "DufforthTweaksHelper.lua")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(g.SAVED)
    out = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gameplay_report.py"), "--saved", path, "--char", "TestCD",
                          "--now", str(g.CLOCK)], capture_output=True, text=True)
report = out.stdout
check("report tool: runs", out.returncode == 0, out.stderr[-400:])
check("report tool: summary, fights and the same recommendation with its simulation",
      "=== TestCD" in report and "All time" in report and "Last 10 fights" in report and "Use Strike whenever it is ready" in report
      and "Simulated over 12 fights: 18 -> 21 damage per second (+20.0%)" in report, report[:1500])
check("report tool: --char keeps to one character", "=== TestRARE" not in report)

print("all passed" if not fails else f"FAILED: {len(fails)}")
sys.exit(1 if fails else 0)
