"""The Leveling guide switch (user, 2026-12-06: "if i disabled the leveling guide why im seeing the pin routes and
targets floating over there also the use quest item is part of the leveling guide"). Off: the box, the targets and
quest-item bars, the arrow, the round icon and the map and minimap pins all hide and nothing updates on events; on
again: everything returns without a /reload."""
import sys

from rxp_sim import ADDON, check
import rxp_sim
import guide_box_sim as G

WATCH = r'''
WATCHERS = {}
local base = CreateFrame
function CreateFrame(kind, name, ...)
  local f = base(kind, name, ...)
  local reg = f.RegisterEvent
  function f:RegisterEvent(e, ...) WATCHERS[e] = f; if reg then return reg(self, e, ...) end end
  return f
end
'''
SETTINGS = (ADDON / "Settings.lua").read_text(encoding="utf-8")


def fire(ui, event="QUEST_LOG_UPDATE"):
    ui.execute(f"REFRESHES = 0; local r = GU.Refresh; GU.Refresh = function(...) REFRESHES = REFRESHES + 1; return r(...) end; "
               f"LOGS = 0; local l = GU.Log; GU.Log = function(...) LOGS = LOGS + 1; return l(...) end; "
               f"WATCHERS['{event}'].scripts.OnEvent(WATCHERS['{event}'], '{event}')")


def bars_box_arrow():
    ui = G.runtime(WATCH)
    ev, run = ui.eval, ui.execute
    run(SETTINGS)
    run("GS = DufforthTweaksHelperSettings; GU.ToggleStep(2); GU.ToggleStep(3); ITEMS[500] = 1; GU.Refresh()")
    run("GU.UpdateArrow()")
    arrow = "(DufforthTweaksHelperGuideArrow and DufforthTweaksHelperGuideArrow.shown == true)"
    check("guide on: box, targets bar and item bar show", ev("box.shown == true and ITEMBAR() and TARGETBAR()") is True)
    run("GS.SetOn('guideBox', false); GU.Refresh()")
    check("guide off: box, targets frame and quest-item button are hidden", ev("box.shown ~= true and not ITEMBAR() and not TARGETBAR()") is True)
    check("guide off: the round icon is hidden", ev("not (DufforthTweaksHelperGuideIcon and DufforthTweaksHelperGuideIcon.shown)") is True)
    check("guide off: the look pass (fight / world events) doesn't bring the box back",
          (run("GU.ApplyLook()") or True) and ev("box.shown ~= true and not ITEMBAR() and not TARGETBAR()") is True)
    run("GU.Refresh()")
    check("guide off: pressing Refresh again keeps it all hidden", ev("box.shown ~= true and not ITEMBAR() and not TARGETBAR()") is True)
    fire(ui)
    check("guide off: a game event neither redraws nor logs", ev("REFRESHES") == 0 and ev("LOGS") == 0, (ev("REFRESHES"), ev("LOGS")))
    run("GS.SetOn('guideBox', true); GU.Refresh()")
    check("guide on again: box, targets and quest-item button return, no /reload",
          ev("box.shown == true and ITEMBAR() and TARGETBAR()") is True)
    fire(ui)
    check("guide on again: events update it", ev("REFRESHES") >= 1, ev("REFRESHES"))
    # Changed() in Settings is what the Features tick calls: it must restore too.
    run("GS.SetOn('guideBox', false); GU.Refresh(); GS.SetOn('guideBox', true); GU.Refresh()")
    check("off then on twice: still working", ev("box.shown == true and ITEMBAR()") is True)


def pins():
    ui = G.runtime(G.YETI)
    ev, run = ui.eval, ui.execute
    run(SETTINGS)
    run("""
GS = DufforthTweaksHelperSettings
function DRAW() HBD.world, HBD.mini = {}, {}; GU.DrawMapLines(); GU.DrawMinimapPins(GU.model) end
function DRAWN() local n = 0 for _, l in ipairs(LINES) do if l.shown then n = n + 1 end end return n end
DRAW()""")
    run("GU.UpdateArrow()")
    ARROW = "(DufforthTweaksHelperGuideArrow ~= nil and DufforthTweaksHelperGuideArrow.shown == true)"
    check("guide on: the arrow points", ev("GU.target ~= nil") is True and ev(ARROW) is True, (ev("GU.target ~= nil"), ev(ARROW)))
    check("guide on: numbers on both maps", ev("#HBD.world") == 1 and ev("#HBD.mini") == 1, (ev("#HBD.world"), ev("#HBD.mini")))
    run("GS.SetOn('guideBox', false); GU.Refresh()")
    check("guide off: pins already drawn are cleared from both maps",
          ev("#HBD.world") == 0 and ev("#HBD.mini") == 0 and ev("DRAWN()") == 0, (ev("#HBD.world"), ev("#HBD.mini")))
    check("guide off: the arrow is hidden and has no target", ev("GU.target == nil") is True and ev(ARROW) is False)
    run("DRAW(); GU.UpdateArrow()")
    check("guide off: a later arrow update (its timer) keeps it hidden", ev(ARROW) is False)
    check("guide off: redrawing the maps draws nothing, whatever 'Map pins' says",
          ev("#HBD.world") == 0 and ev("#HBD.mini") == 0 and ev("GU.MapOption('worldNumbers') == false and GU.MapOption('routeLines') == false") is True)
    run("GS.SetOn('guideBox', true); GU.Refresh(); DRAW()")
    check("guide on again: pins and arrow return", ev("#HBD.world") == 1 and ev("#HBD.mini") == 1 and ev(ARROW) is True,
          (ev("#HBD.world"), ev("#HBD.mini"), ev(ARROW)))
    run("GS.SetOn('mapPins', false); DRAW()")
    check("map pins off with the guide on: no pins, the guide stays", ev("#HBD.world") == 0 and ev("#HBD.mini") == 0 and ev("box.shown == true") is True)
    run("GS.SetOn('mapPins', true)")


def features_row():
    ui = G.runtime()
    ui.execute(SETTINGS)
    rows = ui.eval("(function() local t = {} for _, f in ipairs(DufforthTweaksHelperSettings.Features()) do t[#t+1] = f.key .. '|' .. f.label .. '|' .. tostring(f.parent) end return table.concat(t, ';') end)()")
    rows = str(rows)
    check("Features: 'Leveling guide' first, 'Map pins' is its child", rows.startswith("guideBox|Leveling guide|nil;mapPins|Map pins and route lines|guideBox"), rows)


if __name__ == "__main__":
    features_row()
    bars_box_arrow()
    pins()
    sys.exit(1 if rxp_sim.failed else 0)
