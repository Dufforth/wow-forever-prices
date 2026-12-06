"""Runs the gameplay log (GameplayLog.lua) and its Logs panel (GameplayLogPanel.lua) outside the game: fights (opener,
rotation, cast times, damage from the meter, kills and XP that arrive after combat), the ring buffer, hourly buckets
and the 24 h / 7 d / all-time windows, keying by GUID (two characters), quests (taken, done, dropped), XP across a
level up, time in combat / active / idle / dead per zone, deaths with their cause and time lost, the class fight log
import (once), the mob cap, no chat output, and the panel (character picker, summary, fights, Recommend).

    python tests/addon/gameplay_sim.py
"""
import os
import sys

import lupa.lua51 as L
from parts import expand

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, "..", "..", "addon", "DufforthTweaksHelper")

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
CHAT = {}
print = function(...) CHAT[#CHAT + 1] = table.concat({...}, " ") end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }
ALL = {}
local function object(kind)
  local o = { kind = kind, scripts = {}, events = {}, shown = true }
  function o:SetScript(k, f) self.scripts[k] = f end
  function o:RegisterEvent(e) self.events[e] = true end
  function o:CreateFontString() local f = object("FontString"); ALL[#ALL + 1] = f; return f end
  function o:SetText(t) self.text = t end
  function o:GetText() return self.text end
  function o:Show() self.shown = true end
  function o:Hide() self.shown = false end
  function o:SetShown(v) self.shown = v and true or false end
  function o:IsShown() return self.shown end
  function o:GetUnboundedStringWidth() return string.len(self.text or "") * 6 end
  return setmetatable(o, { __index = function() return function() end end })
end
FRAMES = {}
function CreateFrame(kind, name, parent, template)
  local f = object(kind); f.template = template; FRAMES[#FRAMES + 1] = f; ALL[#ALL + 1] = f; return f
end
GameTooltip = object("GameTooltip")
DufforthTweaksHelperGrind = { ParseXP = function(msg)
  local name, xp = string.match(msg, "^(.-) dies, you gain (%d+) experience")
  return name, tonumber(xp), 0 end }
""")
for name in expand(("GameplayLog.lua", "GameplayAdvisorSim.lua", "GameplayAdvisor.lua", "GameplayLogPanel.lua")):
    lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
lua.execute(r"""
GL = DufforthTweaksHelperGameplayLog
NOW, CLOCK = 100, 1800000000
G = { guid = "Player-1-0000000A", name = "Testchar", realm = "Testrealm", class = "WARRIOR", level = 20, zone = "Durotar",
      xp = 1000, xpMax = 5000, combat = false, afk = false, dead = false, x = 40, y = 50, power = nil, powerMax = 100,
      powerType = "RAGE", pet = false, buffs = { "Battle Shout" }, target = { "Testboar", 19 }, enemies = 1, meter = nil }
LATER = {}
GL.game = {
  now = function() return NOW end, time = function() return CLOCK end, guid = function() return G.guid end,
  name = function() return G.name end, realm = function() return G.realm end, class = function() return G.class end,
  level = function() return G.level end, zone = function() return G.zone end, xp = function() return G.xp end,
  xpMax = function() return G.xpMax end, combat = function() return G.combat end, afk = function() return G.afk end,
  dead = function() return G.dead end, pos = function() return G.x, G.y end,
  power = function() return G.power, G.powerMax, G.powerType end, pet = function() return G.pet end,
  buffs = function() return G.buffs end, target = function() if G.target then return G.target[1], G.target[2] end end,
  enemies = function() return G.enemies end,
  readDamage = function(f) if G.meter then f.damageTotal = G.meter.total; f.spellDamage = G.meter.by; f.damageTaken = G.meter.taken; f.takenBy = G.meter.takenBy end end,
  after = function(s, f) LATER[#LATER + 1] = f end, spellName = function(id) return id end,
  characterKey = function() return G.name .. "-" .. G.realm end,
}
function RUN() local l = LATER; LATER = {}; for _, f in ipairs(l) do f() end end
function EV(...) GL.OnEvent(nil, ...) end
function CAST(spell) EV("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", spell) end
-- One fight: casts at the given seconds, the meter's damage, then combat ends.
function FIGHT(casts, sec, meter)
  G.combat = true; EV("PLAYER_REGEN_DISABLED")
  local t0 = NOW
  for _, c in ipairs(casts) do NOW = t0 + c[1]; CAST(c[2]) end
  NOW = t0 + sec; G.meter = meter; G.combat = false; EV("PLAYER_REGEN_ENABLED")
end
""")
g = lua.globals()
GL = g.GL
fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + str(detail) + "]") if detail != "" and not ok else ""))
    if not ok:
        fails.append(name)


def ev(*a):
    g.EV(*a)


def char(guid="Player-1-0000000A"):
    return g.DufforthTweaksHelperDB.gameplay.chars[guid]


def recent(c, limit=None):
    r = GL.Recent(c.fights, GL.FIGHTS, limit)
    return [r[i] for i in range(1, len(r) + 1)]


ev("PLAYER_LOGIN")
c = char()
check("GUID keying: the character is saved under its GUID with its name, class and level",
      c is not None and c.name == "Testchar" and c["class"] == "WARRIOR" and c.level == 20)

# ---- One fight: a pre-pull Charge is the opener; the kill XP line arrives after combat ----
lua.execute("NOW = 200; CAST('Charge'); NOW = 201")
lua.execute("""FIGHT({ {0.5, 'Rend'}, {2, 'Heroic Strike'}, {5, 'Heroic Strike'}, {8, 'Heroic Strike'} }, 12,
  { total = 600, by = { ['Heroic Strike'] = 450, Rend = 90, Charge = 60 }, taken = 200, takenBy = { Testboar = 200 } })""")
check("a fight waits for the meter before it is saved", c.fights.n == 0)
ev("CHAT_MSG_COMBAT_XP_GAIN", "Testboar dies, you gain 120 experience.")
lua.execute("G.xp = 1120"); ev("PLAYER_XP_UPDATE", "player")
g.RUN()
f = recent(c)[0] if c.fights.n else None
check("the fight is saved once settled", f is not None and c.fights.n == 1)
check("opener is the pre-pull cast and the first two in the fight", f and f.open == "Charge>Rend>Heroic Strike", f and f.open)
check("rotation keeps the order", f and f.seq == "Charge,Rend,Heroic Strike,Heroic Strike,Heroic Strike", f and f.seq)
check("cast counts and times per spell", f and f.casts["Heroic Strike"] == 3 and f.times["Heroic Strike"] == "2.0,5.0,8.0", f and f.times["Heroic Strike"])
check("fight length, damage, damage taken from the meter", f and f.sec == 12 and f.dmg == 600 and f.taken == 200 and f.dmgBy["Heroic Strike"] == 450)
check("kill and XP that came after combat count for the fight", f and f.kills == 1 and f.xp == 120, (f and f.kills, f and f.xp))
check("target name and level, buffs at the pull", f and f.mob == "Testboar" and f.mobLvl == 19 and f.buffs is None)
check("all-time totals", c.total.fights == 1 and c.total.kills == 1 and c.total.dmg == 600 and c.total.dmgSec == 12 and c.total.xp == 120)
check("per-spell totals with damage per cast", c.spells["Heroic Strike"].casts == 3 and c.spells["Heroic Strike"].dmg == 450 and c.spells["Heroic Strike"].dmgCasts == 3)
check("mob kills and time to kill", c.mobs["Testboar"].k == 1 and c.mobs["Testboar"].n == 1 and c.mobs["Testboar"].ttk == 12)

# ---- Buffs and pet are read out of combat (the game hides them in fights) ----
lua.execute("NOW = 300; GL.Tick(); NOW = 305; GL.Tick()")
lua.execute("FIGHT({ {0, 'Heroic Strike'} }, 4, { total = 100, by = { ['Heroic Strike'] = 100 } }); RUN()")
check("buffs seen just before the pull are saved on the fight", recent(c, 1)[0].buffs == "Battle Shout")

# ---- Ring buffer ----
lua.execute("for i = 1, 70 do NOW = NOW + 30; FIGHT({ {0, 'Heroic Strike'} }, 5, { total = i, by = {} }); RUN() end")
r = recent(c)
check("ring buffer keeps the last 60 fights", c.fights.n == 72 and len(r) == 60, (c.fights.n, len(r)))
check("newest first, oldest dropped", r[0].dmg == 70 and r[-1].dmg == 11, (r[0].dmg, r[-1].dmg))
check("totals keep counting past the ring", c.total.fights == 72)
check("Recent with a limit", len(recent(c, 5)) == 5)

# ---- Hourly buckets and windows ----
lua.execute("CLOCK0 = CLOCK; CLOCK = CLOCK - 2 * 86400; GL.Add(GL.Char(G.guid), 'kills', 5); CLOCK = CLOCK0")
lua.execute("CLOCK = CLOCK - 10 * 86400; GL.Add(GL.Char(G.guid), 'kills', 7); CLOCK = CLOCK0")
w24, w7, wall = GL.Window(c, 24), GL.Window(c, 168), GL.Window(c, None)
check("24 hours excludes 2 days ago; 7 days includes it; all time has the 10-day-old too",
      w24.kills == 1 and w7.kills == 6 and wall.kills == 13, (w24.kills, w7.kills, wall.kills))
lua.execute("CLOCK = CLOCK + 9 * 86400; GL.Add(GL.Char(G.guid), 'kills', 1)")
hours = [h for h, _ in c.hours.items()]
check("buckets older than 7 days are dropped", all(int(lua.eval("CLOCK")) // 3600 - h < 168 for h in hours) and len(hours) == 1, hours)
lua.execute("CLOCK = CLOCK0")

# ---- Quests ----
ev("QUEST_ACCEPTED", 1, 101); ev("QUEST_ACCEPTED", 2, 102)
ev("QUEST_TURNED_IN", 101, 300, 0); ev("QUEST_REMOVED", 101)
ev("QUEST_REMOVED", 102)
g.RUN()
check("quests taken / done / dropped (a turn-in is not a drop)", c.total.qa == 2 and c.total.qc == 1 and c.total.qx == 1, (c.total.qa, c.total.qc, c.total.qx))

# ---- XP across a level up ----
before = c.total.xp
lua.execute("G.xp = 4900; EV('PLAYER_XP_UPDATE'); G.level = 21; G.xp = 100; G.xpMax = 5500; EV('PLAYER_LEVEL_UP'); EV('PLAYER_XP_UPDATE')")
check("XP across a level up counts the rest of the old level", c.total.xp - before == (4900 - 1120) + (5000 - 4900) + 100, c.total.xp - before)
check("XP per zone", c.zones["Durotar"].xp == c.total.xp)

# ---- Time: active, idle, combat, dead, per zone ----
lua.execute("""
local C = GL.Char(G.guid)
A0, I0, C0, D0, Z0 = C.total.active, C.total.idle, C.total.combat, C.total.dead, (C.zones['The Barrens'] or {}).sec or 0
G.zone = 'The Barrens'
NOW = 10000; GL.Tick(); GL.state.lastActive = NOW
for i = 1, 6 do NOW = NOW + 5; G.x = G.x + 1; GL.Tick() end            -- moving: 30 s active
for i = 1, 30 do NOW = NOW + 5; GL.Tick() end                          -- standing: idle after 120 s
G.combat = true; for i = 1, 4 do NOW = NOW + 5; GL.Tick() end; G.combat = false
G.dead = true; for i = 1, 2 do NOW = NOW + 5; GL.Tick() end; G.dead = false
NOW = NOW + 600; GL.Tick()                                              -- a loading screen counts at most 30 s
""")
active, idle, combat, dead = c.total.active - g.A0, c.total.idle - g.I0, c.total.combat - g.C0, c.total.dead - g.D0
check("active while moving, idle after 2 minutes still (and after a gap)", active == 30 + 115 and idle == 30 + 35 + 30, (active, idle))
check("combat and dead time", combat == 20 and dead == 10, (combat, dead))
check("time per zone", c.zones["The Barrens"].sec - g.Z0 == 30 + 30 + 150 + 20 + 10 + 30, c.zones["The Barrens"].sec)

# ---- Death: cause from the meter, time lost until alive ----
lua.execute("""G.enemies = 3; G.combat = true; EV('PLAYER_REGEN_DISABLED'); NOW = NOW + 1; CAST('Heroic Strike'); NOW = NOW + 7
G.dead = true; EV('PLAYER_DEAD'); G.meter = { total = 300, by = {}, taken = 900, takenBy = { Testwolf = 700, Testboar = 200 } }
G.combat = false; EV('PLAYER_REGEN_ENABLED'); RUN(); G.enemies = 1
NOW = NOW + 95; G.dead = false; EV('PLAYER_ALIVE')""")
deaths = GL.Recent(c.deaths, GL.DEATHS)
dd = deaths[1]
check("a death is saved with zone, level, enemies, who hit hardest", c.total.deaths == 1 and dd.by == "Testwolf" and dd.enemies == 3 and dd.zone == "The Barrens", (dd.by, dd.enemies))
check("time dead until alive again", dd.down == 95, dd.down)
check("the fight is marked died", recent(c, 1)[0].result == "died" and c.total.died == 1)

# ---- Second character: its own record ----
lua.execute("G.guid = 'Player-1-0000000B'; G.name = 'Testalt'; G.class = 'HUNTER'; G.level = 12; EV('PLAYER_LOGIN')")
lua.execute("FIGHT({ {0, 'Arcane Shot'} }, 6, { total = 120, by = { ['Arcane Shot'] = 120 } }); RUN()")
c2 = char("Player-1-0000000B")
check("two characters keep separate logs", c2.total.fights == 1 and c.total.fights == 73 and c2.name == "Testalt", (c2.total.fights, c.total.fights))

# ---- Class fight logs come in once ----
lua.execute(r"""
DufforthTweaksHelperDB.paladin = { fights = {
  { character = "Testpal-Testrealm", at = CLOCK - 100, seconds = 14, level = 18, zone = "Westfall", result = "won", enemies = 1,
    casts = { "0.0 Seal of Command s:0 j:0 m:90 p:Holy Strike", "0.9 Judgement s:1 j:0 m:85 p:-", "1.5 Holy Strike s:1 j:1 m:80 p:Holy Strike" },
    damageTotal = 500, spellDamage = { ["Holy Strike"] = 300, Judgement = 200 } },
  { character = "Someoneelse-Testrealm", at = CLOCK - 50, seconds = 9, casts = { "0.0 Holy Strike s:0 j:0 m:1 p:-" } } } }
DufforthTweaksHelperDB.hunter = { fights = { { character = "Testpal-Testrealm", at = CLOCK - 90, seconds = 7, casts = { "0.0 Shadow Word: Pain t:ab12 h:0" } } } }
G.guid = 'Player-1-0000000C'; G.name = 'Testpal'; G.class = 'PALADIN'; EV('PLAYER_LOGIN')
""")
c3 = char("Player-1-0000000C")
r3 = recent(c3)
check("the character's own class-log fights are imported, others' are not", c3.fights.n == 2, c3.fights.n)
pal = [x for x in r3 if x.zone == "Westfall"][0]
check("casts parsed from class logs (values with spaces, spell names with a colon)",
      pal.open == "Seal of Command>Judgement>Holy Strike" and r3[0].seq == "Shadow Word: Pain" or pal.open == "Seal of Command>Judgement>Holy Strike" and any(x.seq == "Shadow Word: Pain" for x in r3),
      [x.seq for x in r3])
check("imported damage per spell", pal.dmg == 500 and c3.spells["Judgement"].dmg == 200)
lua.execute("EV('PLAYER_LOGIN')")
check("import runs once", c3.fights.n == 2)

# ---- Mob cap ----
lua.execute("local C = GL.Char(G.guid); for i = 1, 200 do C.mobs['Mob' .. i] = { k = i, n = 0, ttk = 0 } end; GL.PruneMobs(C)")
names = [k for k, _ in c3.mobs.items()]
check("mob list capped, fewest kills dropped", len(names) == 150 and "Mob200" in names and "Mob1" not in names, len(names))

# ---- Off switch ----
lua.execute("DufforthTweaksHelperDB.gameplay.on = false; FIGHT({ {0, 'Holy Strike'} }, 5, { total = 10, by = {} }); RUN()")
check("logging off records nothing", c3.fights.n == 2)
lua.execute("DufforthTweaksHelperDB.gameplay.on = true")

check("events the game knows are registered", all(g.FRAMES[1].events[e] for e in ("PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SUCCEEDED", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_XP_GAIN")))
check("nothing printed to chat", len(g.CHAT) == 0, list(g.CHAT.values()) if len(g.CHAT) else "")

# ---- The panel ----
lua.execute("G.guid = 'Player-1-0000000A'; PANEL = GL:BuildPanel(CreateFrame('Frame'))")
panel = g.PANEL


def texts():
    return [str(rawtext) for f in g.ALL.values() if (rawtext := lua.eval("function(f) return rawget(f, 'text') end")(f)) is not None and f.shown]


t = texts()
check("panel: the character you play first", any(x.startswith("Testchar, level") for x in t), [x for x in t if "level" in x][:3])
check("panel: summary windows", "24 hours" in t and "7 days" in t and "All time" in t and "XP per hour" in t)
check("panel: recent fights listed", any("DPS" in x for x in t))
lua.execute("PANEL.state.index = PANEL.state.index + 1; PANEL.Refresh()")
check("panel: the picker moves to another character", any(x.startswith("Testalt") or x.startswith("Testpal") for x in texts()))
lua.execute("PANEL.state.index = 1; PANEL.state.mode = 'recs'; PANEL.Refresh()")
t = texts()
check("panel: Recommend shows its list or why it is empty", any(x.startswith("Recommendations from") for x in t))
lua.execute("PANEL.state.index = 3; PANEL.Refresh()")
check("panel: few fights says how many are needed", any("Not enough fights logged yet" in x for x in texts()))
check("panel: no Unicode in game text", all(all(ord(ch) < 128 for ch in x) for x in texts()))
check("panel: as GL.BuildPanel(parent) too", lua.eval("GL.BuildPanel(CreateFrame('Frame')) ~= nil"))

print("all passed" if not fails else f"FAILED: {len(fails)}")
sys.exit(1 if fails else 0)
