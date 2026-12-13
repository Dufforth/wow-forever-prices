"""How much garbage the guide makes while you play, outside the game (user, 2026-12-11: the addon's memory climbed
about 17 MB a minute, 41 MB of it garbage within 146 s of a login).

Every call is measured with the collector stopped, on the real RestedXP route and a level 34 character (the setup of
rxp_same_view_sim). The mock frames return one shared no-op for every method, so only the addon's own tables, strings
and closures count. The caps are per call and per simulated minute (the arrow asks 20 times a second; a quest, bag or
XP event redraws the guide up to twice a second), with room above what was measured.

    python tests/addon/alloc_sim.py
"""
import io
import contextlib
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
with contextlib.redirect_stdout(io.StringIO()):
    import lupa.lua51 as L
    from parts import expand
    from rxp_sim import ADDON, UI_MOCK
    from guide_box_sim import MEASURE
    import rxp_same_view_sim as view

ADDON = Path(ADDON)
NOOP = "__index = (function() local n = function() end; return function() return n end end)()"
MOCK = UI_MOCK.replace("__index = function() return function() end end", NOOP)
failed = False


def check(label, ok, detail=""):
    global failed
    print(("PASS " if ok else "FAIL ") + label + (f"   [{detail}]" if detail != "" else ""))
    if not ok:
        failed = True


def runtime():
    ui = L.LuaRuntime(unpack_returned_tuples=True)
    for f in ("Locale.lua", "LocaleES.lua"):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    for chunk in (MOCK, MEASURE, view.STATE):
        ui.execute(chunk)
    ui.execute((ADDON / "GuideData.lua").read_text(encoding="utf-8"))
    for f in expand(("Guide.lua", "GuideRx.lua", "GuideUI.lua", "GuideRxUI.lua")):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    ui.execute('GU = DufforthTweaksHelperGuideUI; GU.PaceText = function() return "x" end; GU.Refresh(); GU.Refresh(); GU.Refresh()')
    return ui


ui = runtime()
ui.execute('''
function BYTES(fn, n)  -- bytes allocated per call, the collector stopped
  fn(); collectgarbage("collect"); collectgarbage("stop")
  local a = collectgarbage("count")
  for _ = 1, n do fn() end
  local used = (collectgarbage("count") - a) * 1024 / n
  collectgarbage("restart")
  return used
end
''')
refresh = ui.eval("BYTES(function() GU.Refresh() end, 40)")
arrow = ui.eval("BYTES(function() GU.UpdateArrow() end, 400)")
print(f"measured: Refresh {refresh:,.0f} B/call, arrow {arrow:,.0f} B/call")

REFRESH_CAP, ARROW_CAP, MINUTE_CAP = 190_000, 1_000, 5_500_000
check("a guide redraw on the real route stays under its cap (was 375,000 B)", refresh <= REFRESH_CAP, f"{refresh:,.0f}")
check("the arrow's 20 updates a second stay under their cap", arrow <= ARROW_CAP, f"{arrow:,.0f}")
minute = 1200 * arrow + 20 * refresh
check("one simulated minute (1200 arrow updates, 20 redraws) stays under 5.5 MB", minute <= MINUTE_CAP, f"{minute / 1e6:.2f} MB")

# The caches must not make the guide stale.
ui.execute("M1 = GU.model; GU.Refresh(); M2 = GU.model")
check("a new model on every redraw still shares the route's parts list", ui.eval("M1 ~= M2 and M1:Sections() == M2:Sections()") is True)
ui.execute("TAGS = { 'Warrior', 'Mage', '40', '!Mage', 'Warrior/Mage', 'Alliance', 'Horde' }")
before = ui.eval("(function() local o = {} for _, t in ipairs(TAGS) do o[#o + 1] = tostring(GU.model:RxApplies(t)) end return table.concat(o, ',') end)()")
ui.execute("LEVEL = 40; GU.Refresh()")
after = ui.eval("(function() local o = {} for _, t in ipairs(TAGS) do o[#o + 1] = tostring(GU.model:RxApplies(t)) end return table.concat(o, ',') end)()")
b, a = before.split(","), after.split(",")
check("a tag with a level follows your level (40 is false at 34, true at 40)", b[2] == "false" and a[2] == "true", (before, after))
check("class, negation and faction tags answer the same at both levels", b[:2] + b[3:] == a[:2] + a[3:], (before, after))
sys.exit(1 if failed else 0)
