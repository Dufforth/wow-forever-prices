"""The "Find my step" panel's layout (user, 2026-12-12: "i dont understand what is going on"): rows drawn on top of
each other, two buttons touching, the same quest listed three times, a step named from a route the guide is not on.
On forever_mock: the real GuideFind.lua and GuideFindUI.lua with a very long answer; every row and button is checked
by its position and size, not only its text.

    python tests/addon/guide_find_layout_sim.py
"""
import sys
from pathlib import Path

import forever_mock

ADDON = Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper"
fails = []


def check(name, ok, detail=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok or detail is None else f"   [{detail}]"))
    if not ok:
        fails.append(name)


def start():
    game = forever_mock.Game()
    lu = game.lua
    lu.execute('''
      DufforthTweaksHelperGuide = {}
      local Gu = { WINDOW_BG = { 0, 0, 0 }, EDGE = { 0, 0, 1 }, Font = function(fs) return fs end,
                   DB = function() return {} end }
      Gu.Flat = function(parent, text, w, h) local b = CreateFrame("Button", nil, parent); b:SetSize(w, h); b:SetText(text) return b end
      DufforthTweaksHelperGuideUI = { _ = Gu }
      GameTooltip = CreateFrame("GameTooltip")
    ''')
    for f in ("GuideFind.lua", "GuideFindUI.lua"):
        lu.globals().MOCK_LOAD((ADDON / f).read_text(encoding="utf-8"), f, "DufforthTweaksHelper", game.ns)
    return game


# A long answer: long part names, many chains (one quest name listed three times), many ready hand-ins, two choices.
ANSWER = r'''
local skipped = {}
for i = 1, 12 do
  for k = 1, (i == 1 and 3 or 1) do
    skipped[#skipped + 1] = { title = i == 1 and "Tiger Mastery" or ("A Very Long Quest Name Number " .. i), level = 30 + k,
      zone = "Stranglethorn Vale", prio = i == 1 and 1 or 3 }
  end
end
local waiting = {} for i = 1, 20 do waiting[i] = { title = "Ready Quest " .. i } end
RESULT = { status = "ok", choices = {
  { part = "34-35 Desolace and the Far Northern Stranglethorn Coast", number = 26, conf = 3, matched = 560, conflicts = 16,
    route = "Durotar (dungeons)", ask = { kind = "turnin", title = "Alliance Relations" }, waiting = waiting, skipped = skipped, ignored = 90 },
  { part = "35-37 Northern Stranglethorn", number = 14, conf = 1, matched = 4, conflicts = 2, route = "Durotar (dungeons)", skipped = {} } } }
local UI = DufforthTweaksHelperGuideUI
VIEW = DufforthTweaksHelperGuide.Find.View({ result = RESULT, L = setmetatable({}, { __index = function(_, k) return k end }),
  now = { part = "34-35 Shimmering Flats", number = 6, route = "Durotar (dungeons)" }, rxp = true })
VIEW.buttons[#VIEW.buttons + 1] = { label = "Undo: back to Shimmering Flats, step 6" }
UI.FindDraw(VIEW)
F = UI.find.panel
'''


def boxes(lu):
    """(name, left, top, width, height) of everything shown in the panel."""
    out = []
    for kind in ("rows", "buttons"):
        for i in range(1, lu.eval(f"#F.{kind}") + 1):
            o = f"F.{kind}[{i}]"
            if not lu.eval(f"{o}.shown"):
                continue
            x, y = lu.eval(f"{o}.calls.SetPoint[2]"), lu.eval(f"{o}.calls.SetPoint[3]")
            w, h = lu.eval(f"{o}.calls.SetSize[1]"), lu.eval(f"{o}.calls.SetSize[2]")
            out.append((f"{kind}{i}", x, y, w, h))
    return out


def main():
    game = start()
    lu = game.lua
    lu.execute(ANSWER)
    rows = [lu.eval(f"VIEW.rows[{i}].text") for i in range(1, lu.eval("#VIEW.rows") + 1)]
    labels = [lu.eval(f"VIEW.buttons[{i}].label") for i in range(1, lu.eval("#VIEW.buttons") + 1)]
    for t in rows + labels:
        print("     |", t)
    all_ = boxes(lu)
    spans = sorted(((-y, -y + h, n) for n, _, y, _, h in all_))
    overlaps = [(a[2], b[2]) for a, b in zip(spans, spans[1:]) if b[0] < a[1]]
    check("no row or button overlaps another", not overlaps, overlaps)
    btn = sorted((-y, -y + h) for n, _, y, _, h in all_ if n.startswith("buttons"))
    check("buttons have a gap between them", all(b[0] - a[1] >= 2 for a, b in zip(btn, btn[1:])), btn)
    wide = lu.eval("F.wide or 260")
    check("everything fits the panel's width", all(x >= 0 and x + w <= wide for _, x, _, w, _ in all_), wide)
    height = lu.eval("F.calls.SetHeight[1]")
    check("the panel is tall enough for all of it", max(s[1] for s in spans) <= height, (max(s[1] for s in spans), height))
    check("every row is one line (no wrapping)", lu.eval("(function() for _, r in ipairs(F.rows) do if r.text.calls.SetWordWrap[1] ~= false then return false end end return true end)()"))
    check("says where the guide is now", rows[0] == "Guide is at: Shimmering Flats, step 6", rows[0])
    check("says where we think you are", rows[1].startswith("You are at: Desolace"), rows[1])
    check("buttons name their destination", labels[0].startswith("Go to Desolace") and labels[1].startswith("Go to Northern Stranglethorn, step 14"), labels)
    check("no jargon", not any(w in " ".join(rows + labels) for w in ("choice", "match", "out of place")))
    check("a quest name is listed once", sum("Tiger Mastery" in t for t in rows) == 1, rows)
    check("  ...with its count, levels in the hover", any(t.startswith("Tiger Mastery x3") for t in rows)
          and lu.eval("(function() for _, r in ipairs(VIEW.rows) do if r.text:find('Tiger') then return r.tip:find('level 33') ~= nil end end end)()"))
    check("at most 4 quest rows, then a count", sum("Quest Name Number" in t for t in rows) <= 3 and any(t.startswith("+ ") for t in rows), rows)
    check("no errors", game.errors() == "", game.errors())
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
