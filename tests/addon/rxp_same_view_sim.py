"""The guide next to RestedXP, same step, same text, same layout (user, 2026-11-28 screenshot: "why we are having a lot
of difference yet? I expreseivly order that our gyude must follow exact same steps and design as rested xp").

UDD: the screenshot's state. An Orc Warrior level 34 on the Durotar route, RestedXP running on "30-33 Hillsbrad/Arathi"
step 76 (Dun Garok, step id 2995721270, guide id 2995720443) with its "group quests" setting on, Battle of Hillsbrad
(541) and Humbert's Sword (547) in the log, and our own pointer six steps ahead (where it was in game). The real
GuideData.lua and the real box are drawn; the checks are what the user compares by eye.

EDD: `python rxp_same_view_sim.py --before "<installed AddOns/DufforthTweaksHelper>"` scores the same check list on
another copy of the addon (the one installed before the fix) and prints how many points differ from RestedXP."""
import sys
from parts import expand
from pathlib import Path

import lupa.lua51 as L

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rxp_sim import ADDON, UI_MOCK, check  # noqa: E402
import rxp_sim  # noqa: E402
from guide_box_sim import MEASURE  # noqa: E402

STATE = r'''
LEVEL, ZONE = 34, "Hillsbrad Foothills"
LOG[541] = true; LOG[547] = true
NAMES = { player = "Testchar" }
UnitName = function(unit) if unit == "player" then return "Testchar", "Lastname" end return NAMES[unit] end
UnitGUID = function() return "Player-0-TEST" end
OBJ = { [541] = { { text = "0/10 Dun Garok Mountaineer slain" }, { text = "0/8 Dun Garok Rifleman slain" },
  { text = "0/4 Dun Garok Priest slain" }, { text = "0/1 Captain Ironhill slain" } }, [547] = { { text = "0/1 Humbert's Sword" } } }
C_QuestLog.GetQuestObjectives = function(id) return OBJ[id] or {} end
C_QuestLog.IsOnQuest = function(id) return LOG[id] == true end
PORTRAITS = {}
SetPortraitTexture = function(tex, unit) tex.portrait = unit; PORTRAITS[#PORTRAITS + 1] = unit end
RXPCData = { currentGuideGroup = "RestedXP Forever Guide (H)", currentGuideName = "30-33 Hillsbrad/Arathi",
  currentStep = 76, currentStepId = 2995721270,
  stepSkip = { [1] = true, [3] = true, [4] = true, [10] = true, [16] = true, [32] = true, [34] = true, [35] = true, [40] = true, [41] = true, [58] = true },
  guideMetaData = { ["RestedXP Forever Guide (H)||30-33 Hillsbrad/Arathi"] = { guideId = 2995720443 } } }
RXPSettings = { profileKeys = { ["Testchar Lastname"] = "Testchar Lastname" }, profiles = { ["Testchar Lastname"] = { enableGroupQuests = true } } }
DufforthTweaksHelperDB = { guide = { size = { 230, 1100 }, sizeV = 3, listOpen = true } }
'''

# What RestedXP shows in the screenshot (its own text, CC BY-NC-SA 4.0, credit in LICENSE-DATA.md).
RXP_STEP = 76
RXP_TEXT = "Kill Dun Garok Soldiers and Captain Ironhill. Loot them for Humbert's Sword"
RXP_WARN = "Be careful on your way in and out of Dun Garok"
RXP_GROUP = "Do NOT attempt this quest unless you are in a group of at least 4"
RXP_OBJECTIVES = ["0/10 Dun Garok Mountaineer slain", "0/8 Dun Garok Rifleman slain", "0/4 Dun Garok Priest slain",
                  "0/1 Captain Ironhill slain", "0/1 Humbert's Sword"]
RXP_LIST = {77: "Travel to Thoradin's Wall", 78: "Climb up the cart", 79: "Click the Messenger Bag"}
EXTRA = ("Viewing step", "Continue from here", "Back to my step", "zone ", "Done", "Next")


def plain(t):
    import re
    t = re.sub(r"\|c[0-9A-Fa-f]{8}", "", str(t or ""))
    return re.sub(r"\|T.*?\|t ?", "", t.replace("|r", "")).strip()


def runtime(addon):
    ui = L.LuaRuntime(unpack_returned_tuples=True)
    for f in ("Locale.lua", "LocaleES.lua"):
        ui.execute((addon / f).read_text(encoding="utf-8"))
    for chunk in (UI_MOCK, MEASURE, STATE):
        ui.execute(chunk)
    ui.execute((addon / "GuideData.lua").read_text(encoding="utf-8"))
    for f in expand(("Guide.lua", "GuideRx.lua", "GuideUI.lua", "GuideRxUI.lua")):
        ui.execute((addon / f).read_text(encoding="utf-8"))
    ui.execute('''
GU = DufforthTweaksHelperGuideUI
GU.PaceText = function(long) return long and "Next level in about 47m." or "Level up in 47m" end
GU.Refresh(); box = DufforthTweaksHelperGuideBox
-- Ours had run ahead to RestedXP's line 885 (Travel to Arathi Highlands) in game: put it there, as it was.
local m = GU.model
for n, rec in ipairs(m.route.rx) do if rec.ln == 885 and m:RxPartName(rec.p) == "30-33 Hillsbrad/Arathi" then GU.Saved(GU.RouteName()).rx.at = n end end
GU.Refresh()
for _, b in ipairs(DufforthTweaksHelperGuideBar.buttons) do rawset(b.icon, "SetTexture", function(self, t) rawset(self, "texture", t) end) end
GU.Refresh()
function CARDS() local o = {} for _, b in pairs(box.blocks) do if b.shown then o[#o + 1] = b end end table.sort(o, function(a, b) return a.pt[5] > b.pt[5] end) return o end
function TABTEXT() for _, b in ipairs(CARDS()) do if b.tab and b.tab.shown then return b.header.text end end return "" end
function STEPCARD() for _, b in ipairs(CARDS()) do if b.tab and b.tab.shown then return b end end end
function LINES(b) local o = {} for k = 1, 40 do local it = b and b.items and b.items[k] if it and it.shown then o[#o + 1] = it.text.text end end return o end
function ROWS() local o = {} for k = 1, 40 do local r = box.rows[k] if r and r.shown and not r.isHeader then o[#o + 1] = r end end return o end
function SHOWNTEXTS() local o = {} for _, f in ipairs(ALL) do if f.text and f.shown ~= false and (f.parentShown == nil) then o[#o + 1] = f.text end end return o end
''')
    return ui


def view(addon):
    """The side-by-side check list: {point: (same as RestedXP?, what ours shows)}."""
    ui = runtime(addon)
    ev = ui.eval
    out = {}
    tab = plain(ev("TABTEXT()"))
    out["step number on the card"] = (tab == f"Step {RXP_STEP}", tab)
    lines = [plain(x) for x in ev("LINES(STEPCARD())").values()] if ev("STEPCARD()") else []
    out["step text"] = (bool(lines) and lines[0].startswith(RXP_TEXT), lines[:1])
    out["warning line"] = (len(lines) > 1 and lines[1].startswith(RXP_WARN), lines[1:2])
    objectives = [x for x in lines[2:] if x != RXP_GROUP]
    out["5 objectives, the game's lines in RestedXP's order"] = ([o.strip() for o in objectives] == RXP_OBJECTIVES, objectives)
    out["group warning last"] = (bool(lines) and lines[-1] == RXP_GROUP, lines[-1:])
    nums = [str(r.num.text) for r in ev("ROWS()").values()]
    texts = {str(r.num.text): plain(r.label.text) for r in ev("ROWS()").values()}
    out["list numbers 76 77 78 79 then 81 (80 is optional)"] = ("76,77,78,79,81" in ",".join(nums), nums)
    out["list text in RestedXP's order"] = (all(texts.get(str(k), "").startswith(v) for k, v in RXP_LIST.items()),
                                            {k: texts.get(str(k)) for k in RXP_LIST})
    bar = plain(ev("box.bar.label.text"))
    sub = plain(ev("box.bar.sub.text"))
    out["part bar: part name and group only"] = (bar == "30-33 Hillsbrad/Arathi" and "30-40" in sub and ev("box.bar.shown") is True, (bar, sub))
    out["no Viewing step / Continue / Back bar"] = (ev("box.viewBar.shown") is not True, plain(ev("box.viewBar.label.text")))
    out["no zone % bar"] = (ev("box.progress.shown") is not True, plain(ev("box.progress.label.text")))
    out["no Done / Next / < > buttons"] = (ev("box.doneToggle.shown or box.nextToggle.shown or box.prevSection.shown or box.nextSection.shown") is not True, "")
    out["no part counter (12/37)"] = ("/37" not in bar and "|cff888888" not in str(ev("box.bar.label.text")), bar)
    card_y, bar_y, list_y = ev("STEPCARD() and STEPCARD().pt[5]"), ev("box.bar.pt and box.bar.pt[5]"), ev("box.list.pt and box.list.pt[5]")
    out["card on top, part bar, then the list"] = (None not in (card_y, bar_y, list_y) and card_y > bar_y > list_y, (card_y, bar_y, list_y))
    tb = "DufforthTweaksHelperGuideBar"
    names = [ev(f"{tb}.buttons[{k}].shown and {tb}.buttons[{k}].who or nil") for k in range(1, 7)]
    names = [n for n in names if n]
    out["one target button per distinct target"] = (len(names) == len(set(names)) == 4, names)
    icons = {str(ev(f"{tb}.buttons[{k}].icon.texture")) for k in range(1, 5)}
    out["target placeholder = RestedXP's sword until seen"] = (icons == {"135274"}, icons)
    ui.execute(f"NAMES.nameplate1 = 'Dun Garok Priest'; DufforthTweaksHelperGuideRxUI.Scan('nameplate1')")
    shown = [k for k in range(1, 7) if ev(f"{tb}.buttons[{k}].who == 'Dun Garok Priest' and {tb}.buttons[{k}].icon.portrait == 'nameplate1'")]
    out["a seen target shows its own portrait"] = (len(shown) == 1, shown)
    return out


def main():
    if "--before" in sys.argv:
        before = view(Path(sys.argv[sys.argv.index("--before") + 1]))
        after = view(ADDON)
        print(f"{'point':55} before after")
        for k in after:
            print(f"{k:55} {'same' if before.get(k, (False,))[0] else 'DIFF':6} {'same' if after[k][0] else 'DIFF'}")
        nb, na = sum(1 for v in before.values() if not v[0]), sum(1 for v in after.values() if not v[0])
        print(f"EDD differences from RestedXP: before {nb} of {len(after)}, after {na} of {len(after)}")
        return
    for k, (ok, shown) in view(ADDON).items():
        check(f"same as RestedXP: {k}", ok, shown)
    if rxp_sim.failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
