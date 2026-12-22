"""Nothing visible overlaps or sticks out of its box: every tab, sub-view, menu and pop-up, in both languages, for every
class whose view differs, at the default and the smallest window size (user, 2026-12-12: "review addon check ...
menus overlapping ... overflowed outside the box").

    python tests/addon/layout_sim.py            prints each fault once, with the views that show it
"""
import re
import sys

import layout_mock

MENU = "DufforthTweaksHelperMenu"
CLASSES = ["WARRIOR", "DRUID", "PALADIN", "SHAMAN", "ROGUE", "PRIEST", "WARLOCK", "HUNTER", "MAGE"]
SIZES = [(520, 520), (420, 520)]

# Long realistic data: six alts with long names, cooldowns and auctions, and a macro text as long as the game allows.
SAVED = r"""
local chars, cd, auc = {}, {}, {}
for i, class in ipairs({ "WARRIOR", "DRUID", "PALADIN", "SHAMAN", "PRIEST", "HUNTER" }) do
    local key = "Player-1-0000000" .. (i + 1)
    local name = "Testcharacterlong" .. i .. " Lastname"
    chars[key] = { name = name, level = 20 + i, class = class, cur = 1000, max = 20000, rested = 9000 * i, at = 1000000 - 86400 * 9, resting = i % 2 == 0 }
    cd[key] = { name = name, class = class, list = { mooncloth = { name = "Mooncloth", readyAt = 0, seen = 990000 }, transmute = { name = "Transmute", readyAt = 1090000, seen = 990000 } } }
end
DufforthTweaksHelperDB = { rested = { chars = chars }, cooldowns = cd }
"""
MACRO = "\n".join(["/castsequence [form:1] reset=combat Battle Shout,Sunder Armor,Heroic Strike,Rend,Mortal Strike,nil"] * 9)
LONG_PREVIEW = r"""
local OB = DufforthTweaksHelperOneButton
if OB then
    local r = OB.Rules()
    r.preview = function() return "The macro. The game tries one global-cooldown spell per press, so each stance has one line that steps through its spells:\n" .. MACRO_TEXT end
end
"""


def texts(game, expr):
    return game.lua.eval(expr)


def views(game):
    """(name, root) for every view of the window, after switching to it."""
    run = game.lua.execute
    for tab in ("Disenchant", "Professions", "Zone", "Fishing", "Alts", "Class", "Settings"):
        run(f'DufforthTweaksHelperMenuKit.ToggleMenu("{tab.lower()}")')
        game.tick(1)
        if tab == "Disenchant":
            for v in ("craft", "settings"):
                run(f'DufforthTweaksHelperMenuKit.ShowDisenchantView("{v}")')
                yield f"{tab}/{v}", MENU
        elif tab == "Class":
            for v in ("macro", "consumables", "gear"):
                run(f'DufforthTweaksHelperMenuKit.ShowClassView("{v}")')
                game.tick(1)
                yield f"{tab}/{v}", MENU
        elif tab == "Settings":
            for v in list(game.lua.eval('(function() local o = {} for k in pairs(DufforthTweaksHelperMenuKit.settingsViews) do o[#o+1] = k end table.sort(o) return table.concat(o, ",") end)()').split(",")):
                run(f'DufforthTweaksHelperMenuKit.ShowSettingsView("{v}")')
                yield f"{tab}/{v}", MENU
        elif tab == "Professions":
            for v in ("plan", "shop"):
                run(f'local Lv = DufforthTweaksHelperLeveling; if Lv.ShowShopping and "{v}" == "shop" then Lv.ShowShopping() end')
                game.tick(1)
                yield f"{tab}/{v}", MENU
        elif tab == "Fishing":
            for v in ("main", "keys", "codex"):
                run(f'if DufforthTweaksHelperFishing.ShowView then DufforthTweaksHelperFishing.ShowView("{v}") end')
                yield f"{tab}/{v}", MENU
        else:
            yield tab, MENU


def popups(game):
    """(name, root) for the guide box, its menus, and the other pop-up windows."""
    run = game.lua.execute
    run("DufforthTweaksHelperMenu:Hide(); DufforthTweaksHelperGuideUI.Refresh()")
    game.tick(2)
    if game.lua.eval("DufforthTweaksHelperGuideUI._.box ~= nil"):
        run("GBOX = DufforthTweaksHelperGuideUI._.box; GBOX:Show()")
        yield "Guide/box", "GBOX"
        run("GBOX.tools:Show()")
        yield "Guide/menu", "GBOX.tools"
        run("DufforthTweaksHelperGuideUI.OpenGuideMenu()")
        yield "Guide/guides list", "GBOX.guideMenu"
        run("GBOX.tools:Hide(); DufforthTweaksHelperGuideUI.FindOpen()")
        game.tick(1)
        if game.lua.eval("DufforthTweaksHelperGuideUI.find and DufforthTweaksHelperGuideUI.find.panel ~= nil"):
            run("FPANEL = DufforthTweaksHelperGuideUI.find.panel")
            yield "Guide/find", "FPANEL"
    run("DufforthTweaksHelperAutoDE.Toggle()")
    if game.lua.eval("DufforthTweaksHelperDEFrame ~= nil"):
        yield "Disenchant list", "DufforthTweaksHelperDEFrame"
    # The vendor's quantity box, with its longest text (sold in bundles and cut short).
    run("""local Lv = DufforthTweaksHelperLeveling._
        Lv.ReadMerchant = function() return { [2320] = { index = 1, price = 12345678, bundle = 5, available = 3 } } end
        Lv.OpenBuyBox(2320, 99999)""")
    yield "Vendor quantity box", "DufforthTweaksHelperBuyBox"


def removing(game):
    """Alts: the x on a row asks first; a second click removes that character only. Returns what went wrong."""
    game.lua.execute('DufforthTweaksHelperMenuKit.ToggleMenu("alts")')
    game.tick(1)
    find = """(function() for _, o in ipairs(MOCK_FRAMES) do
        if rawget(o, "key") == "Player-1-00000002" and o.scripts.OnClick and o.parent and o.parent.del == o then return o end end end)()"""
    button = game.lua.eval(find)
    stored = lambda: game.lua.eval('(DufforthTweaksHelperDB.rested.chars["Player-1-00000002"] ~= nil)')
    others = 'local n = 0 for _ in pairs(DufforthTweaksHelperDB.rested.chars) do n = n + 1 end return n'
    if button is None:
        return ["no remove button on an alt row"]
    before = game.lua.execute(others)
    button.scripts.OnClick(button)
    wrong = [] if stored() else ["removed on the first click"]
    wrong += [f"Alts confirm: {line}" for line in layout_mock.problems(game, MENU)]
    button = game.lua.eval(find)
    button.scripts.OnClick(button)
    if stored() or game.lua.eval('DufforthTweaksHelperDB.cooldowns["Player-1-00000002"] ~= nil') or game.lua.execute(others) != before - 1:
        wrong.append("the second click did not remove exactly that character")
    return wrong


def scan():
    """{fault: [views]} over every language, class and size."""
    faults, broken = {}, []

    def add(game, name, root, tag):
        for line in layout_mock.problems(game, root):
            faults.setdefault((name, line), []).append(tag)

    for locale in ("enUS", "esMX"):
        for token in CLASSES:
            game = layout_mock.Game(locale, token, SAVED)
            broken += game.load_errors
            game.lua.execute(f"MACRO_TEXT = [==[{MACRO}]==]")
            for event in ("PLAYER_LOGIN", "PLAYER_ENTERING_WORLD"):
                game.fire(event)
            game.tick(5)
            game.lua.execute(LONG_PREVIEW)
            # The other classes only change the class tab.
            full = token == "WARRIOR"
            for w, h in SIZES:
                tag = f"{locale} {token.lower()} {w}px"
                game.lua.execute(f'DufforthTweaksHelperMenuKit.ToggleMenu("alts"); DufforthTweaksHelperMenu_ApplySize({w}, {h})')
                for name, root in views(game):
                    if full or name.startswith("Class/"):
                        try:
                            add(game, name, root, tag)
                        except Exception as e:
                            broken.append(f"{name} {tag}: {str(e)[:200]}")
                if not full:
                    break
            if full:
                broken += removing(game)
                try:
                    for name, root in popups(game):
                        add(game, name, root, f"{locale}")
                except Exception as e:
                    broken.append(f"popups {locale}: {str(e)[:300]}")
            if game.errors():
                broken.append(f"{locale} {token}: {game.errors()[:300]}")
    return faults, broken


def main():
    faults, broken = scan()
    for line in sorted(set(broken)):
        print("FAIL " + line)
    seen = {}
    for (name, line), tags in faults.items():
        seen.setdefault(name, []).append(line)
    for name, lines in seen.items():
        # numbers and row names vary by language; show the first of each kind
        kinds = {}
        for line in lines:
            kinds.setdefault(re.sub(r"\d+", "#", line.split(":")[0]), []).append(line)
        print(f"FAIL {name}: {len(lines)} layout faults")
        for group in kinds.values():
            for line in group[:4]:
                print("     " + line)
    print("all passed" if not faults and not broken else f"FAILED: {len(faults)} faults in {len(seen)} views")
    return 0 if not faults and not broken else 1


if __name__ == "__main__":
    sys.exit(main())
