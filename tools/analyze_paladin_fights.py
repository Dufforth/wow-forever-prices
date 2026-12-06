"""Paladin fight log analysis: what your fights show and what to change in the one-button macro.

    python tools/analyze_paladin_fights.py "<game folder>" [--last N] [--level MIN-MAX]

Reads every account's SavedVariables/DufforthTweaksHelper.lua (written on /reload or logout; the Paladin fight
log in Paladin.lua). The math runs here with pandas; only the summary prints, with no character names.
Needs `pip install lupa pandas`.
"""
import argparse
import glob
import os
import re

import lupa.lua51 as L
import pandas as pd

CAST = re.compile(r"^(-?\d+(?:\.\d+)?) (.+?) s:(\d) j:(\d) m:(-?\d+) p:(.*)$")
JUDGEMENT_CD = 8.0  # improved by talent (user, 2026-12-02); Holy Strike is 10 s


def items(table):
    return list(table.items()) if table is not None else []


def load(game):
    fights, casts = [], []
    for path in sorted(glob.glob(os.path.join(game, "WTF", "Account", "*", "SavedVariables", "DufforthTweaksHelper.lua"))):
        lua = L.LuaRuntime(unpack_returned_tuples=True)
        lua.execute(open(path, encoding="utf-8", errors="replace").read())
        db = lua.globals().DufforthTweaksHelperDB
        pal = db and db.paladin
        if pal is None:
            continue
        for _, f in items(pal.fights):
            n = len(fights)
            row = {"id": n, "at": f.at, "level": f.level or 0, "seconds": f.seconds or 0, "result": str(f.result),
                   "group": bool(f.group), "command": bool(f.command), "seal_up": f.seal_up, "judgement_up": f.judgement_up,
                   "mana_start": f.mana_start, "mana_end": f.mana_end, "mana_low": f.mana_low, "enemies": f.enemies or 0,
                   "errors": {str(k): int(v) for k, v in items(f.errors)},
                   "tried": {str(k): {str(a): int(b) for a, b in items(v)} for k, v in items(f.tried)},
                   "manual": {str(k): int(v) for k, v in items(f.manual)}}
            fights.append(row)
            for _, c in items(f.casts):
                m = CAST.match(str(c))
                if m:
                    t, spell, s, j, mana, pick = m.groups()
                    casts.append({"id": n, "t": float(t), "spell": spell, "seal": int(s), "jud": int(j), "mana": int(mana), "pick": pick})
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
        print("No Paladin fights saved yet. Play with the DTH Paladin macro (Class tab > Macro, 'Log my fights' on),")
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
    print(f"Seal up {pct(fights.seal_up.mean())} of fight time; Judgement on target {pct(fights.judgement_up.mean())}")
    print(f"mana at start {pct(fights.mana_start[fights.mana_start >= 0].mean())}, at end {pct(fights.mana_end[fights.mana_end >= 0].mean())}, "
          f"lowest {pct(fights.mana_low.mean())}; fights ending under 20% mana: {(fights.mana_end.between(0, 19)).sum()}")
    if not casts.empty:
        per = casts.groupby("spell").size().sort_values(ascending=False)
        print("casts per fight: " + ", ".join(f"{k} {v / n:.1f}" for k, v in per.head(8).items()))
        j = casts[casts.spell == "Judgement"]
        long_fights = fights[fights.seconds >= 12]
        if len(long_fights):
            possible = (long_fights.seconds / JUDGEMENT_CD).apply(int).clip(lower=1).sum()
            used = j[j.id.isin(long_fights.id)].shape[0]
            print(f"Judgement: {used} cast in fights of 12s+ where about {possible} were possible ({pct(100 * used / possible)})")
        late = []
        for fid, g in j.groupby("id"):
            late += list(g.t.diff().dropna())
        if late:
            s = pd.Series(late)
            print(f"gap between Judgements: median {s.median():.1f}s (cooldown {JUDGEMENT_CD:.0f}s), over 15s in {(s > 15).sum()} of {len(s)}")
        seals = casts[casts.spell.str.startswith("Seal of")]
        first = casts.groupby("id").t.min()
        print(f"Seal: {len(seals)} cast; first cast of a fight at median {seals.groupby('id').t.min().median():.1f}s; "
              f"cast while a Seal was already up: {(seals.seal == 1).sum()}")
        sent = sum(kinds.get("S", 0) for _, f in fights.iterrows() for name, kinds in f.tried.items() if name.startswith("Seal of"))
        print(f"Seals you cast (sent): {sent} in {n} fights = {sent / n:.1f} per fight; {len(seals) - sent} more 'Seal' cast events are Seal of Command procs")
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

    # The biggest losses, in plain words, each with its number.
    losses = []
    if fights.seal_up.notna().any() and fights.seal_up.mean() < 60:
        losses.append(f"Seal down {100 - fights.seal_up.mean():.0f}% of fight time: re-Seal after each Judgement, or fights too short to start it")
    if fights.judgement_up.notna().any() and fights.judgement_up.mean() < 40:
        losses.append(f"Judgement on the target only {fights.judgement_up.mean():.0f}% of the time")
    if (fights.mana_end.between(0, 19)).mean() > 0.2:
        losses.append(f"mana under 20% at the end of {100 * (fights.mana_end.between(0, 19)).mean():.0f}% of fights: Seal and Judgement cost too much, rest or use Righteousness")
    if died:
        losses.append(f"{died} death(s): check Lay on Hands / heal prompts and the enemies count")
    if any("mana" in k.lower() for k in errors):
        losses.append("'not enough mana' errors: " + str(sum(v for k, v in errors.items() if "mana" in k.lower())))
    if losses:
        print("biggest losses:")
        for line in losses[:5]:
            print("  - " + line)


if __name__ == "__main__":
    main()
