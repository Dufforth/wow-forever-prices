"""The question before the guide takes a flight: the addon's own window, never the game's shared popups (R27).

    python tests/addon/flight_sim.py
"""
import sys

import layout_mock

fails = []
BOX = "DufforthTweaksHelperFlyBox"


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"   [{detail}]" if detail != "" else ""))
    if not ok:
        fails.append(name)


for locale in ("enUS", "esMX"):
    game = layout_mock.Game(locale, "WARRIOR")
    run, ev = game.lua.execute, game.lua.eval
    run("""TAKEN, POPUPS = nil, 0
        StaticPopupDialogs = {}
        StaticPopup_Show = function() POPUPS = POPUPS + 1 return {} end""")
    game.api("TakeTaxiNode", "function(i) TAKEN = i end")
    for event in ("PLAYER_LOGIN", "PLAYER_ENTERING_WORLD"):
        game.fire(event)
    game.tick(5)

    def shown():
        return bool(ev(f"{BOX} ~= nil and {BOX}.shown"))

    def click(button):
        run(f"local b = {BOX}.{button}; b.scripts.OnClick(b)")

    def ask(index=3, name="Crossroads, The Barrens"):
        run(f'TAKEN = nil; DufforthTweaksHelperGuideUI.OfferFlight({index}, "{name}")')

    ask()
    check(f"{locale}: asks, does not fly", shown() and ev("TAKEN") is None)
    check(f"{locale}: leaves the game's popups alone", ev("POPUPS") == 0 and ev("next(StaticPopupDialogs)") is None)
    if not shown():
        continue
    check(f"{locale}: names the place", "Crossroads" in str(ev(f"{BOX}.text.text")), ev(f"{BOX}.text.text"))
    click("yes")
    check(f"{locale}: Yes takes that flight and closes", ev("TAKEN") == 3 and not shown(), ev("TAKEN"))
    ask()
    click("no")
    check(f"{locale}: No closes without flying", ev("TAKEN") is None and not shown())
    ask(7, "Orgrimmar")
    click("yes")
    check(f"{locale}: a second question flies to the new place", ev("TAKEN") == 7)
    ask()
    game.fire("TAXIMAP_CLOSED")
    check(f"{locale}: closing the flight map closes the question", not shown() and ev("TAKEN") is None)
    check(f"{locale}: Escape closes it", ev(f'(function() for _, n in ipairs(UISpecialFrames or {{}}) do if n == "{BOX}" then return true end end end)()') is True)
    ask(3, "A very long flight master name, Somewhere in the Eastern Kingdoms")
    faults = layout_mock.problems(game, BOX)
    check(f"{locale}: layout: nothing overlaps or leaves the box", not faults, "; ".join(faults))
    check(f"{locale}: no Lua errors", not game.errors() and not game.load_errors, game.errors()[:300])

print("all passed" if not fails else f"FAILED: {len(fails)}")
sys.exit(1 if fails else 0)
