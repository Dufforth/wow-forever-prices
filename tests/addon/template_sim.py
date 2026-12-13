"""The addon template (addon-dev/Template), outside the game, on mocks that only contain real Forever functions.

User scenario: I type /template, see my health bar and critical chance; in a fight the hidden numbers never break the
window, the last readable critical chance stays and says it is old; I drag the window and it stays there after a
reload; old saved settings are carried over, never thrown away; with the window closed nothing runs.

    python tests/addon/template_sim.py
"""
import sys
from pathlib import Path

import forever_mock

FOLDER = Path(__file__).resolve().parents[2] / "addon-dev" / "Template"
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def start(saved="nil", locale="enUS", without=()):
    """A logged-in game. `without`: functions this client does not have."""
    game = forever_mock.Game(locale=locale)
    game.lua.execute("HEALTH, MOST, CRIT, CRITS = 80, 100, 12.34, 0; TemplateDB = " + saved)
    for name, code in {
        "UnitHealth": "function() return HEALTH end",
        "UnitHealthMax": "function() return MOST end",
        "UnitHealthPercent": "function(_, _, curve) return curve.answer(HEALTH / MOST) end",
        "GetCritChance": "function() CRITS = CRITS + 1; return CRIT end",
        "C_CurveUtil.CreateCurve": """function()
            local points, c = {}, {}
            function c:SetType() end
            function c:AddPoint(x, y) points[#points + 1] = { x, y } end
            function c.answer(x) local y; for _, p in ipairs(points) do if p[1] <= x then y = p[2] end end; return y end
            return c end""",
    }.items():
        if name not in without:
            game.api(name, code)
    game.lua.execute("Enum = { LuaCurveType = { Step = 1 } }")
    game.load(FOLDER, "Template")
    return game


def toggle(game):
    game.lua.execute("SlashCmdList.TEMPLATE('')")


def real(game, what):
    """The number the game draws; our addon code never sees it."""
    return game.lua.eval(f"rawget({what}, 'real')")


# ---- Open, read, draw ----
game = start()
ns = game.ns
check("nothing is listened to or read before the window opens", game.fire("UNIT_HEALTH", "player") == 0 and game.lua.eval("CRITS") == 0)
toggle(game)
game.lua.globals().S = ns.Status
check("the bar gets the game's hidden health number", real(game, "S.bar.value") == 80)
check("the bar's full length is the plain maximum", game.lua.eval("S.bar.high") == 100)
check("critical chance is shown", game.lua.eval("S.crit.text") == "Critical chance: 12.3%", game.lua.eval("S.crit.text"))
check("80% health: the low-health words are invisible", real(game, "S.low.alpha") == 0)

# ---- In a fight ----
game.combat(True)
game.lua.execute("HEALTH = 20")
game.fire("UNIT_HEALTH", "player")
game.tick()
check("20% health: the low-health words show", real(game, "S.low.alpha") == 1)
check("in a fight the last readable critical chance stays and says it is old",
      game.lua.eval("S.crit.text") == "Critical chance: 12.3% (from before the fight)", game.lua.eval("S.crit.text"))
before = game.lua.eval("CRITS")
for _ in range(50):
    game.fire("UNIT_HEALTH", "player")
check("another unit's health is not listened to", game.fire("UNIT_HEALTH", "target") == 0)
game.tick()
check("50 health events in one frame make one redraw", game.lua.eval("CRITS") == before + 1, game.lua.eval("CRITS") - before)
game.lua.execute("CRIT = 15")
game.combat(False)
game.tick()
check("after the fight the new number is read", game.lua.eval("S.crit.text") == "Critical chance: 15.0%")
check("no errors", game.errors() == "", game.errors())

# ---- Closed means off ----
toggle(game)
check("closing the window stops every event", game.fire("UNIT_HEALTH", "player") == 0 and game.fire("PLAYER_REGEN_ENABLED") == 0)

# ---- Saved data ----
check("a new player gets the current version", game.lua.eval("TemplateDB.version") == 2)
game = start("{ x = 30, y = -40 }")
check("version 1 settings are carried to version 2", game.lua.eval("TemplateDB.version == 2 and TemplateDB.window.x == 30 and TemplateDB.window.y == -40 and TemplateDB.x == nil"))
game = start("{ version = 9, window = { x = 1 }, future = 'kept' }")
check("settings of a newer version are left alone", game.lua.eval("TemplateDB.version == 9 and TemplateDB.future == 'kept'"))
game = start("""setmetatable({ x = 30 }, { __newindex = function(t, k, v)
  if k == "window" and not BROKE then BROKE = true; error("broken step") end
  rawset(t, k, v) end })""")
check("a failed step keeps the data and is remembered", game.lua.eval("TemplateDB.x == 30 and TemplateDB.version == 1") and game.ns.dbError is not None)

# ---- A client without the functions ----
game = start(without=("GetCritChance", "UnitHealthPercent", "C_CurveUtil.CreateCurve"))
toggle(game)
check("missing functions: the window opens and says what it cannot read",
      game.errors() == "" and game.ns.Status.crit.text == "Critical chance: not readable yet", game.errors())

# ---- Spanish ----
game = start(locale="esMX")
toggle(game)
check("Spanish client: Spanish text", game.ns.Status.crit.text == "Probabilidad de crítico: 12.3%", game.ns.Status.crit.text)

# ---- Garbage of a busy fight (a sim number: only the game's own figure counts as proof) ----
game = start()
toggle(game)
game.combat(True)
kb = game.lua.eval("""(function()
  collectgarbage("collect"); collectgarbage("stop")
  local from = collectgarbage("count")
  for _ = 1, 1000 do MOCK_FIRE("UNIT_HEALTH", "player") end
  local used = collectgarbage("count") - from
  collectgarbage("restart"); return used end)()""")
check("1000 health events in one frame make under 100 KB of garbage", kb < 100, round(kb, 1))

# ---- The mocks themselves ----
if game.catalog.con is None:
    print("skipped: catalog not found, mock names were not checked")
else:
    for name in ("GetTalentTabInfo", "GetItemInfo"):
        try:
            game.api(name, "function() end")
            check(f"a test cannot invent {name}", False)
        except forever_mock.NotOnForever:
            check(f"a test cannot invent {name}", True)
    game.api("GetSpellCritChance", "function() return 5 end")
    check("the old mistake (tonumber(secret) / 100) fails in the test as it did in game",
          not game.lua.eval("(pcall(function() return (tonumber(GetSpellCritChance()) or 0) / 100 end))"))

print()
print("FAILED: " + ", ".join(fails) if fails else "all ok")
sys.exit(1 if fails else 0)
