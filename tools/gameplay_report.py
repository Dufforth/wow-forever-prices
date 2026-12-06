"""Gameplay report from the saved settings: the same summary, fights and recommendations as the addon's Logs panel
(it runs the addon's own GameplayLog/GameplayAdvisorSim/GameplayAdvisor code through lupa), for every character or one.

    python tools/gameplay_report.py "D:\\World of Warcraft\\_forever_"
    python tools/gameplay_report.py "<game>" --char Name --fights 20
    python tools/gameplay_report.py --saved path\\to\\DufforthTweaksHelper.lua

Recommendations are suggestions with simulated gains over your logged fights; nothing is changed in the game.
"""
import argparse
import glob
import os
import sys
import time

import lupa.lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "addon", "DufforthTweaksHelper")
FILES = ("Locale.lua", "GameplayLog.lua", "GameplayLogGame.lua", "GameplayLogEvents.lua", "GameplayAdvisorSim.lua", "GameplayAdvisor.lua",
         "GameplayAdvisorSummary.lua")


def saved_files(game):
    return sorted(glob.glob(os.path.join(game, "WTF", "Account", "*", "SavedVariables", "DufforthTweaksHelper.lua")))


def runtime(saved_path):
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    lua.execute("GetLocale = function() return 'enUS' end")
    lua.execute(open(saved_path, encoding="utf-8", errors="replace").read())
    for name in FILES:
        lua.execute(open(os.path.join(ADDON, name), encoding="utf-8").read())
    return lua


def items(table):
    return list(table.items()) if table is not None else []


def seq(table):
    return [table[i] for i in range(1, len(table) + 1)] if table is not None else []


def report(lua, name_filter=None, fights=10, now=None):
    g = lua.globals()
    GL, A = g.DufforthTweaksHelperGameplayLog, g.DufforthTweaksHelperGameplayAdvisor
    now = now or int(time.time())
    lua.execute(f"DufforthTweaksHelperGameplayLog.game.time = function() return {now} end")
    db = g.DufforthTweaksHelperDB
    chars = db and db.gameplay and db.gameplay.chars
    out = []
    for guid, c in sorted(items(chars), key=lambda kv: str(kv[1].name)):
        if name_filter and str(c.name).lower() != name_filter.lower():
            continue
        out.append(f"=== {c.name} ({c.realm}), level {c.level} {c['class']}  [{guid}]")
        rows = seq(A.Summary(c, now))
        width = max(len(str(r[1])) for r in rows)
        out.append(f"{'':{width}}  {'24 hours':>12}  {'7 days':>12}  {'All time':>12}")
        for r in rows:
            out.append(f"{str(r[1]):{width}}  {str(r[2]):>12}  {str(r[3]):>12}  {str(r[4]):>12}")
        recent = seq(GL.Recent(c.fights, GL.FIGHTS, fights))
        out.append(f"-- Last {len(recent)} fights")
        for f in recent:
            out.append("  " + str(A.FightLine(f, now)))
            for line in seq(A.FightTip(f))[1:3]:
                out.append("      " + str(line))
        recs, ctx = A.Recommend(c)
        recs = seq(recs)
        out.append(f"-- Recommendations ({len(recs)}, from {len(ctx.fights)} logged fights; simulated, not promised)")
        if not recs:
            out.append("  none: not enough fights or no clear gain")
        for i, r in enumerate(recs, 1):
            lines = seq(A.RecLines(r))
            out.append(f"  {i}. {lines[0]}")
            for line in lines[1:]:
                out.append(f"     {line}")
        out.append("")
    return "\n".join(out)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("game", nargs="?", help="the game folder (with WTF)")
    p.add_argument("--saved", help="a DufforthTweaksHelper.lua saved-variables file instead of the game folder")
    p.add_argument("--char", help="only this character name")
    p.add_argument("--fights", type=int, default=10, help="recent fights to list (default 10)")
    p.add_argument("--now", type=int, help="the time to measure 24 hours / 7 days from (default: now)")
    args = p.parse_args(argv)
    paths = [args.saved] if args.saved else saved_files(args.game or "")
    if not paths:
        print("no DufforthTweaksHelper.lua saved settings found")
        return 1
    for path in paths:
        print(f"# {os.path.basename(os.path.dirname(os.path.dirname(path)))}")
        print(report(runtime(path), args.char, args.fights, args.now))
    return 0


if __name__ == "__main__":
    sys.exit(main())
