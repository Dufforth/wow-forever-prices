"""The "Find my step" panel (GuideFindUI.lua) with the real guide box and real route data: it opens only on a press,
shows the part and step before anything moves, moves only on Continue (and undoes), only names the step to pick when
RestedXP runs, says "loading" for an empty list, asks twice for a weak match and goes with the guide switch."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from parts import expand  # noqa: E402
from rxp_sim import ADDON, UI_MOCK, check  # noqa: E402
import rxp_sim  # noqa: E402
from guide_box_sim import MEASURE  # noqa: E402
import lupa.lua51 as L  # noqa: E402

STATE = r'''
LEVEL, ZONE = 24, "Durotar"
NAMES = { player = "Testchar" }
UnitName = function() return "Testchar", "Lastname" end
UnitGUID = function() return "Player-0-TEST" end
C_QuestLog.GetNumQuestLogEntries = function() return 0 end
C_QuestLog.GetInfo = function() return nil end
C_QuestLog.IsComplete = function() return false end
C_QuestLog.IsQuestFlaggedCompleted = function(id) return false end
COMPLETED = {}
C_QuestLog.GetAllCompletedQuestIDs = function() return COMPLETED end
GUIDE_ON = true
DufforthTweaksHelperSettings = { On = function(k) if k == "guideBox" then return GUIDE_ON end return true end }
DufforthTweaksHelperDB = { guide = { size = { 230, 1100 }, sizeV = 3, listOpen = true, shown = true } }
'''

HELPERS = r'''
D = DufforthTweaksHelperGuideData
GU = DufforthTweaksHelperGuideUI
F = DufforthTweaksHelperGuide.Find
function LINESOF(name)
  local m = DufforthTweaksHelperGuide.NewModel(D, name, GU.adapter or GU.GameAdapter(), { skipped = {} })
  local out = {}
  for n = 1, #m.route.rx do
    if m:RxShown(n) and m.route.rx[n].a then
      for _, r in ipairs(m:RxRows(n)) do
        local row = m.steps[r]
        if (row[1] == "accept" or row[1] == "turnin") and tonumber(row[2]) and row[2] > 0 then out[#out + 1] = { n = n, q = row[2], kind = row[1] } end
      end
    end
  end
  return out, m
end
-- The completed list of someone who followed the route up to line i.
function FOLLOW(i)
  local lines = LINESOF("Durotar")
  local o, log = {}, {}
  for k = 1, i do local l = lines[k]; if l.kind == "turnin" then o[#o + 1] = l.q end end
  COMPLETED = o
end
function AT() return GU.Saved(GU.RouteName()).rx and GU.Saved(GU.RouteName()).rx.at end
function PANEL() return DufforthTweaksHelperGuideUI.find.panel end
'''


def runtime():
    ui = L.LuaRuntime(unpack_returned_tuples=True)
    for f in ("Locale.lua", "LocaleES.lua"):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    for chunk in (UI_MOCK, MEASURE, STATE):
        ui.execute(chunk)
    ui.execute((ADDON / "GuideData.lua").read_text(encoding="utf-8"))
    for f in expand(("Guide.lua", "GuideRx.lua", "GuideFind.lua", "GuideUI.lua", "GuideRxUI.lua", "GuideFindUI.lua")):
        ui.execute((ADDON / f).read_text(encoding="utf-8"))
    ui.execute(HELPERS)
    ui.execute("GU.Refresh(); box = DufforthTweaksHelperGuideBox")
    return ui


def plain(t):
    import re
    return re.sub(r"\|c[0-9A-Fa-f]{8}|\|r", "", str(t or ""))


def text(ui):
    """Every row and button the panel shows, one per line."""
    ev = ui.eval
    out = [plain(ev(f"GU.find.view.rows[{i}].text")) for i in range(1, ev("#GU.find.view.rows") + 1)]
    out += [plain(ev(f"GU.find.view.buttons[{i}].label")) for i in range(1, ev("#GU.find.view.buttons") + 1)]
    return "\n".join(out)


def press(ui, start):
    """Clicks the shown button whose label starts with `start`; False when there is none."""
    ev = ui.eval
    for i in range(1, ev("#PANEL().buttons") + 1):
        if ev(f"PANEL().buttons[{i}].shown") and plain(ev(f"PANEL().buttons[{i}].text")).startswith(start):
            ev(f"PANEL().buttons[{i}].scripts.OnClick()")
            return True
    return False


def has(ui, start):
    ev = ui.eval
    return any(ev(f"PANEL().buttons[{i}].shown") and plain(ev(f"PANEL().buttons[{i}].text")).startswith(start)
               for i in range(1, ev("#PANEL().buttons") + 1))


def main():
    ui = runtime()
    ev = ui.eval
    check("menu has a Find my step row", ev("box.findRow ~= nil") and plain(ev("box.findRow.text")) == "Find my step")
    check("nothing runs before the press: no panel", ev("PANEL()") is None)

    ui.execute("LEVEL = 24; FOLLOW(math.floor(#LINESOF('Durotar') * 0.4))")
    at0 = ev("AT()")
    ev("box.findRow.scripts.OnClick()")
    t = text(ui)
    check("press: says where the guide is and where you are", ev("PANEL().shown") is True and "Guide is at: " in t and "You are at: " in t, t)
    check("  ...why, and how sure", "Why: your finished quests reach here" in t, t)
    check("  ...nothing moved yet", ev("AT()") == at0, (at0, ev("AT()")))
    check("  ...a button names where it goes, no Undo yet", has(ui, "Go to ") and not has(ui, "Undo"), t)

    check("pressing Go moves the guide", press(ui, "Go to ") and ev("AT()") != at0, (at0, ev("AT()")))
    moved = ev("AT()")
    check("  ...the box shows that step", ev("GU.model:RxAt()") == moved)
    check("  ...the panel says Done and offers Undo back", "Done: the guide is on" in text(ui) and has(ui, "Undo: back to "), text(ui))
    press(ui, "Undo")
    check("Undo puts the pointer back", ev("AT()") == at0, (at0, ev("AT()")))
    check("  ...and Undo goes away", not has(ui, "Undo"))

    # RestedXP running: says to pick it there too; Go holds the step here until RestedXP moves.
    ui.execute('''RXPCData = { currentGuideGroup = "RestedXP Forever Guide (H)", currentGuideName = "1-6 Durotar", currentStep = 1,
      currentStepId = 1, stepSkip = {}, guideMetaData = {} }''')
    ev("box.findRow.scripts.OnClick()")
    t = text(ui)
    check("RestedXP running: says to pick the step there too", "RestedXP is on" in t, t)
    at1 = ev("AT()")
    press(ui, "Go to ")
    held = ev("AT()")
    check("  ...Go moves our guide", held != at1, (at1, held))
    ui.execute("GU.Refresh(); GU.Refresh()")
    check("  ...and it stays while RestedXP stays", ev("AT()") == held, (held, ev("AT()")))
    press(ui, "Undo")
    rxn = ev("GU.model:RxFind(DufforthTweaksHelperGuideRxUI.RestedXPPlace(GU.model.routeName))")
    check("  ...Undo goes back to following RestedXP", ev("AT()") == rxn, (rxn, ev("AT()")))
    ev("box.findRow.scripts.OnClick()")
    press(ui, "Go to ")
    ui.execute("RXPCData.currentStep = 2; RXPCData.currentStepId = 2; GU.Refresh()")
    check("  ...RestedXP moves: the guide follows it again", ev("AT()") != held, (held, ev("AT()")))
    ui.execute("RXPCData = nil")

    # Completed list not loaded: loading first, then 'nothing matches' on the second try.
    ui.execute("COMPLETED = {}; GU.find.tries = 0; GU.find.undo = nil")
    ev("box.findRow.scripts.OnClick()")
    t = text(ui)
    check("empty list at first: says it is loading", "still loading" in t and "None of your" not in t, t)
    check("  ...Try again shown", press(ui, "Try again"))
    t = text(ui)
    check("empty list again: nothing matches, usual part named", "None of your quests matches" in t and "Usual part at level 24" in t, t)
    check("  ...no Go button", not has(ui, "Go to "))
    ui.execute("FOLLOW(math.floor(#LINESOF('Durotar') * 0.4))")
    ev("box.findRow.scripts.OnClick()")
    check("list arrives late: found on the next press", "You are at: " in text(ui), text(ui))

    # Weak match asks twice.
    ui.execute("LEVEL = 60; FOLLOW(8); GU.find.tries = 0")
    ev("box.findRow.scripts.OnClick()")
    at2 = ev("AT()")
    t = text(ui)
    check("level far from the part: weak guess", "weak guess" in t and "(?)" in t, t)
    press(ui, "Go to ")
    check("  ...first press only asks again", ev("AT()") == at2 and has(ui, "Press again"), text(ui))
    press(ui, "Press again")
    check("  ...second press moves", ev("AT()") != at2, (at2, ev("AT()")))

    # The guide switch hides the panel and stops a press.
    ui.execute("GUIDE_ON = false; GU.Refresh()")
    check("guide switched off: panel hidden", ev("PANEL().shown") is not True)
    ui.execute("PANEL().shown = nil; GU.FindOpen()")
    check("guide switched off: a press does nothing", ev("PANEL().shown") is not True)

    return 1 if rxp_sim.failed else 0


if __name__ == "__main__":
    sys.exit(main())
