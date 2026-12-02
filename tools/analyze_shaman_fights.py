"""Shaman fight log analysis: what your fights show and what to change in the one-button macro.

    python tools/analyze_shaman_fights.py "<game folder>" [--last N] [--level MIN-MAX]

Reads every account's SavedVariables/DufforthTweaksHelper.lua (written on /reload or logout; the Shaman fight
log in Shaman.lua). The math runs here with pandas; only the summary prints, with no character names.
Needs `pip install lupa pandas`.
"""
import argparse
import glob
import os
import re

import lupa.lua51 as L
import pandas as pd

CAST = re.compile(r"^(-?\d+(?:\.\d+)?) (.+?) s:(\d) f:(\d) m:(-?\d+) p:(.*)$")


def items(table):
    return list(table.items()) if table is not None else []


def load(game):
    fights, casts = [], []
    for path in sorted(glob.glob(os.path.join(game, "WTF", "Account", "*", "SavedVariables", "DufforthTweaksHelper.lua"))):
        lua = L.LuaRuntime(unpack_returned_tuples=True)
        lua.execute(open(path, encoding="utf-8", errors="replace").read())
        db = lua.globals().DufforthTweaksHelperDB
        sh = db and db.shaman
        if sh is None:
            continue
        for _, f in items(sh.fights):
            n = len(fights)
            fights.append({"id": n, "at": f.at, "level": f.level or 0, "seconds": f.seconds or 0, "result": str(f.result),
                           "shock": bool(f.shock), "shield_up": f.shield_up, "flame_up": f.flame_up,
                           "mana_start": f.mana_start, "mana_end": f.mana_end, "mana_low": f.mana_low,
                           "enemies": f.enemies or 0,
                           "errors": {str(k): int(v) for k, v in items(f.errors)},
                           "tried": {str(k): {str(a): int(b) for a, b in items(v)} for k, v in items(f.tried)},
                           "manual": {str(k): int(v) for k, v in items(f.manual)}})
            for _, c in items(f.casts):
                m = CAST.match(str(c))
                if m:
                    t, spell, s, fl, mana, pick = m.groups()
                    casts.append({"id": n, "t": float(t), "spell": spell, "shield": int(s), "flame": int(fl), "mana": int(mana), "pick": pick})
    return pd.DataFrame(fights), pd.DataFrame(casts)


def pct(x):
    return "n/a" if pd.isna(x) else f"{x:.0f}%"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("game")
    ap.add_argument("--last", type=int, default=0)
    ap.add_argument("--level", default="")
    a = ap.parse_args()
    fights, casts = load(a.game)
    if fights.empty:
        print("No Shaman fights saved yet. Play with the DTH Shaman macro (Class tab > Macro, 'Log my fights' on),")
        print("then /reload or log out so the game writes the file, and run this again.")
        return
    if a.level:
        lo, hi = (int(x) for x in a.level.split("-"))
        fights = fights[fights.level.between(lo, hi)]
    if a.last:
        fights = fights.tail(a.last)
    casts = casts[casts.id.isin(fights.id)] if not casts.empty else casts
    n = len(fights)
    died = (fights.result == "died").sum()
    print(f"fights {n}, levels {fights.level.min()}-{fights.level.max()}, won {n - died}, died {died}, "
          f"mean length {fights.seconds.mean():.1f}s, median {fights.seconds.median():.1f}s")
    print(f"shield up {pct(fights.shield_up.mean())} of fight time; Flame Shock on target {pct(fights.flame_up.mean())}")
    print(f"mana at start {pct(fights.mana_start[fights.mana_start >= 0].mean())}, at end {pct(fights.mana_end[fights.mana_end >= 0].mean())}, "
          f"lowest {pct(fights.mana_low.mean())}; fights ending under 20% mana: {(fights.mana_end.between(0, 19)).sum()}")
    if not casts.empty:
        per = casts.groupby("spell").size().sort_values(ascending=False)
        print("casts per fight: " + ", ".join(f"{k} {v / n:.1f}" for k, v in per.head(8).items()))
        fs = casts[casts.spell == "Flame Shock"]
        short = fights[fights.seconds < 12]
        wasted = fs[fs.id.isin(short.id)].shape[0]
        print(f"Flame Shock cast {fs.shape[0]} times; {wasted} of them in fights under 12s (the 12s DoT barely pays back)")
        lb = casts[casts.spell == "Lightning Bolt"]
        gaps = []
        for _, g in lb.groupby("id"):
            gaps += list(g.t.diff().dropna())
        if gaps:
            s = pd.Series(gaps)
            print(f"gap between Lightning Bolts: median {s.median():.1f}s, over 4s in {(s > 4).sum()} of {len(s)} (idle time)")
        manual = {}
        for _, f in fights.iterrows():
            for k, v in f.manual.items():
                manual[k] = manual.get(k, 0) + v
        if manual:
            print("cast by hand (not in the macro): " + ", ".join(f"{k} {v}" for k, v in sorted(manual.items(), key=lambda x: -x[1])))
    errors = {}
    for _, f in fights.iterrows():
        for k, v in f.errors.items():
            errors[k] = errors.get(k, 0) + v
    if errors:
        print("errors: " + "; ".join(f"{k} x{v}" for k, v in sorted(errors.items(), key=lambda x: -x[1])[:6]))
    refused = {}
    for _, f in fights.iterrows():
        for name, kinds in f.tried.items():
            for k, v in kinds.items():
                if k in ("F", "Q"):
                    refused[name] = refused.get(name, 0) + v
    if refused:
        print("refused tries: " + ", ".join(f"{k} {v}" for k, v in sorted(refused.items(), key=lambda x: -x[1])[:6]))

    losses = []
    if fights.shield_up.notna().any() and fights.shield_up.mean() < 70:
        losses.append(f"Lightning Shield down {100 - fights.shield_up.mean():.0f}% of fight time: cast it before the pull (first press out of combat)")
    if (fights.mana_end.between(0, 19)).mean() > 0.2:
        losses.append(f"mana under 20% at the end of {100 * (fights.mana_end.between(0, 19)).mean():.0f}% of fights: turn Flame Shock off or rest between pulls")
    if not casts.empty and wasted and fs.shape[0] and wasted / fs.shape[0] > 0.5:
        losses.append(f"Flame Shock in short fights ({wasted} of {fs.shape[0]}): turn the checkbox off")
    if died:
        losses.append(f"{died} death(s): check the heal prompt and the enemies count")
    if any("mana" in k.lower() for k in errors):
        losses.append("'not enough mana' errors: " + str(sum(v for k, v in errors.items() if "mana" in k.lower())))
    if losses:
        print("biggest losses:")
        for line in losses[:5]:
            print("  - " + line)


if __name__ == "__main__":
    main()
