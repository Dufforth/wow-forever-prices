"""Arms warrior button against 33 logged fights (2026-11-28 .. 2026-12-10, level 35-36, two-hand, solo,
one enemy, Battle Stance, macro versions 40 and 41). Plays the macro text the addon builds, press by press,
under the proven macro rules (only the first global-cooldown spell of a press is tried, cast or refused; a
castsequence step moves only when its spell is cast; Heroic Strike is off the global cooldown).

What comes from the logs (Forever): per fight the seconds, the mob's total damage taken, the swing damage per
second, the damage taken per second, whether Charge opened it, and the damage of everything cast by hand (Rend,
Overpower, Hamstring ...), which stays the same under every macro. Mortal Strike averages 270 damage a cast
(144 logged casts), Heroic Strike adds 61 (tooltip), Mortal Strike has a 6 s cooldown (logged).
UNVERIFIED (Classic values, not in any Forever log): rage costs Mortal Strike 30, Heroic Strike 15, swing
speed 3.4 s. Rage income is not logged (rage reads 0 in combat): it is fitted so the replay of the macro that was
played gives the logged 40 Mortal Strikes (RAGE_DEALT 0.06 per damage point of swings, RAGE_TAKEN 0.1).

    python tests/addon/warrior_arms_sim.py        checks, quiet
    python tests/addon/warrior_arms_sim.py -v     also the table
"""
import os
import re
import statistics
import sys
from parts import names

import lupa.lua51 as L

HERE = os.path.dirname(os.path.abspath(__file__))
VERBOSE = "-v" in sys.argv
_src = open(os.path.join(HERE, "warrior_sim.py"), encoding="utf-8").read().split("lua = L.LuaRuntime")[0]
_env = {"__file__": os.path.join(HERE, "warrior_sim.py")}
exec(_src, _env)
MOCK, source = _env["MOCK"], _env["source"]
STANCE_IDS = {"battle": 2457, "defensive": 71, "berserker": 2458}

# level, seconds, mob damage, swing damage, damage taken, Charge opened it (1/0), logged Mortal Strikes,
# logged Heroic Strikes, rage spent by hand (Rend 10, Overpower 5, Hamstring 10, Execute 15 ...)
FIGHTS = [
    (35, 27.8, 1840, 1173, 476, 0, 1, 0, 70),
    (35, 21.2, 1938, 1112, 357, 1, 2, 1, 20),
    (35, 22.8, 1905, 743, 618, 1, 3, 1, 35),
    (35, 21.3, 1845, 971, 493, 1, 2, 0, 55),
    (35, 17, 1391, 788, 202, 1, 1, 1, 15),
    (35, 19.5, 1696, 777, 406, 1, 3, 1, 10),
    (35, 24.7, 1918, 1048, 464, 0, 2, 0, 35),
    (35, 6.3, 160, 137, 1811, 1, 0, 0, 10),
    (35, 18.3, 1608, 1188, 244, 0, 1, 0, 30),
    (35, 10.6, 1622, 866, 220, 1, 1, 1, 20),
    (35, 9.3, 1805, 599, 185, 1, 2, 1, 10),
    (35, 13.1, 2086, 1030, 229, 1, 1, 0, 55),
    (35, 9.6, 1829, 981, 84, 1, 1, 1, 25),
    (35, 12.1, 1787, 779, 241, 0, 1, 0, 25),
    (35, 12.6, 2047, 817, 235, 1, 2, 0, 25),
    (35, 26.8, 1663, 1166, 281, 0, 2, 0, 35),
    (35, 15.8, 1677, 737, 395, 0, 1, 0, 40),
    (35, 13.3, 1720, 835, 209, 0, 1, 0, 25),
    (36, 9, 1335, 1297, 80, 1, 0, 0, 0),
    (36, 8.2, 1462, 795, 145, 1, 1, 1, 0),
    (36, 7.3, 1371, 744, 62, 0, 0, 1, 0),
    (36, 8.5, 1438, 1054, 122, 0, 1, 0, 10),
    (36, 8.5, 1501, 934, 71, 1, 1, 1, 0),
    (36, 11.2, 1421, 492, 257, 1, 1, 2, 0),
    (36, 9.3, 1253, 690, 126, 1, 1, 1, 0),
    (36, 6.1, 1353, 1005, 0, 0, 1, 0, 0),
    (36, 7, 2523, 1257, 191, 1, 1, 2, 0),
    (36, 12.1, 1554, 960, 217, 0, 1, 1, 0),
    (36, 8, 1278, 966, 188, 1, 1, 0, 10),
    (36, 3.4, 1426, 468, 35, 0, 1, 1, 0),
    (36, 7, 1108, 510, 30, 1, 1, 1, 0),
    (36, 8.7, 2451, 1212, 132, 1, 1, 1, 0),
    (36, 9.7, 1288, 990, 0, 0, 1, 0, 20),
]

LEVEL35 = ["Battle Stance", "Defensive Stance", "Berserker Stance", "Heroic Strike", "Battle Shout", "Charge", "Rend",
           "Overpower", "Sunder Armor", "Revenge", "Victory Rush", "Cleave", "Execute", "Mortal Strike", "Hamstring",
           "Bloodrage", "Sweeping Strikes", "Thunder Clap", "Demoralizing Shout", "Intercept"]

# The macro the logs were played with (macro version 41, saved by the addon before this change).
OLD_MACRO = ("/startattack\n/cast [nocombat,form:1] Charge;[nocombat,form:3] Intercept\n"
             "/castsequence [form:2] Sunder Armor,Heroic Strike\n/castsequence [form:1] Mortal Strike,Heroic Strike\n"
             "/castsequence [form:3] Mortal Strike,Heroic Strike")


def build(spells, stances, level, buffs=("Battle Shout",)):
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    for loc in ("Locale.lua", "LocaleES.lua"):
        lua.execute((__import__("pathlib").Path(__file__).resolve().parents[2] / "addon" / "DufforthTweaksHelper" / loc).read_text(encoding="utf-8"))
    lua.execute(MOCK)
    lua.execute(source("Core.lua"))
    [lua.execute(source(p)) for p in names("Warrior.lua")]
    g = lua.globals()
    g.SPELLS = lua.table_from(spells)
    g.FORMS = lua.table_from([STANCE_IDS[s] for s in stances])
    g.UnitLevel = lambda unit: level
    g.BUFFS = lua.table_from([lua.table_from([b, 1e12]) for b in buffs])
    g.SHIELD = False
    g.IsInGroup = lambda: False
    w = g.DufforthTweaksHelperWarrior
    w.Update()
    build.last = g
    build.lua = lua
    return g.MACROS[w.MACRO_NAME]


# ---- The fight model ----
COST = {"Mortal Strike": 30, "Heroic Strike": 15, "Overpower": 5, "Rend": 10}
GCD, MS_COOLDOWN, MS_DAMAGE, HS_BONUS, SWING = 1.5, 6.0, 270, 61, 3.4
RAGE_DEALT, RAGE_TAKEN = 0.06, 0.1
DT, PRESS = 0.05, 0.4


def play(macro, rage_dealt=RAGE_DEALT, rage_taken=RAGE_TAKEN, start_step=0):
    """Plays every logged fight in order with one macro text. Returns one dict per fight."""
    lines = [l for l in macro.split("\n") if l.startswith("/cast")]
    steps = {}  # castsequence text -> step; kept between fights unless reset=combat
    results = []
    for _level, seconds, health, swing_dmg, taken, charge, ms_logged, hs_logged, hand_rage in FIGHTS:
        swing_rate, taken_rate = swing_dmg / seconds, taken / seconds
        other = max(0.0, health - swing_dmg - ms_logged * MS_DAMAGE - hs_logged * HS_BONUS) / seconds  # by hand, same for every macro
        rate = rage_dealt * swing_rate + rage_taken * taken_rate - hand_rage / seconds
        for key in list(steps):
            if "reset=combat" in key: steps[key] = start_step
        rage, t, dmg = 18.0 if charge else 0.0, 0.0, 0.0
        gcd_until = ms_ready = 0.0
        next_swing, next_press, queued = 0.5, 0.0, False
        r = {"ms": 0, "hs": 0, "refused": 0, "capped": 0.0}
        while dmg < health and t < 120:
            rage = max(0.0, rage + rate * DT)
            if rage > 100:
                r["capped"] += rage - 100
                rage = 100.0
            dmg += other * DT
            if t >= next_swing:
                dmg += swing_rate * SWING
                if queued: dmg += HS_BONUS; queued = False
                next_swing += SWING
            if t >= next_press:
                next_press += PRESS
                gcd_tried = False
                for line in lines:
                    m = re.match(r"/(cast|castsequence)\s+(.*)", line)
                    kind, args = m.group(1), m.group(2)
                    cond = ""
                    cm = re.match(r"\[([^\]]*)\]\s*(.*)", args)
                    if kind == "castsequence":
                        if cm: cond, args = cm.group(1), cm.group(2)
                        key = line
                        args = re.sub(r"^reset=\S+\s+", "", args)
                        spells = [x.strip() for x in args.split(",")]
                        if not _cond(cond): continue
                        spell = spells[steps.get(key, 0) % len(spells)]
                        if spell == "nil": continue
                        step_key = key
                    else:
                        spell = None
                        for clause in args.split(";"):
                            cm = re.match(r"\s*(?:\[([^\]]*)\])?\s*(.+)", clause)
                            if _cond(cm.group(1) or ""): spell = cm.group(2).strip(); break
                        if spell is None: continue
                        step_key = None
                    if spell == "Heroic Strike":  # off the global cooldown, tried on every press, queues
                        if queued or rage >= COST[spell]:
                            if not queued: rage -= COST[spell]; queued = True; r["hs"] += 1
                            if step_key: steps[step_key] = steps.get(step_key, 0) + 1
                        else: r["refused"] += 1
                        continue
                    if spell not in COST or gcd_tried:
                        continue  # not modeled (Charge out of combat, Sunder in Defensive ...) or a second GCD line
                    gcd_tried = True
                    if spell == "Mortal Strike" and (t < gcd_until or t < ms_ready or rage < COST[spell]):
                        r["refused"] += 1
                        continue
                    if spell == "Mortal Strike":
                        rage -= COST[spell]; ms_ready = t + MS_COOLDOWN; gcd_until = t + GCD; dmg += MS_DAMAGE; r["ms"] += 1
                        if step_key: steps[step_key] = steps.get(step_key, 0) + 1
            t = round(t + DT, 2)
        r.update(kill=t, left=rage)
        results.append(r)
    return results


def _cond(cond):
    for part in [c.strip() for c in cond.split(",") if c.strip()]:
        if part == "nocombat": return False
        if part.startswith("form:") and "1" not in part[5:].split("/"): return False
        if part.startswith("mod:"): return False  # no modifier held
    return True


def summary(results):
    return {"median kill s": round(statistics.median(r["kill"] for r in results), 1),
            "mean kill s": round(statistics.mean(r["kill"] for r in results), 1),
            "Mortal Strike": sum(r["ms"] for r in results), "Heroic Strike": sum(r["hs"] for r in results),
            "refused presses": sum(r["refused"] for r in results), "rage lost over 100": round(sum(r["capped"] for r in results)),
            "rage left at the kill": round(statistics.mean(r["left"] for r in results))}


fails = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (("  [" + detail + "]") if (detail and (VERBOSE or not ok)) else ""))
    if not ok:
        fails.append(name)


NEW_MACRO = build(LEVEL35, ["battle", "defensive", "berserker"], 35)
if VERBOSE:
    print(NEW_MACRO)
old, new = play(OLD_MACRO), play(NEW_MACRO)
so, sn = summary(old), summary(new)
if VERBOSE:
    for k in so: print(f"{k:24} old {so[k]!s:>8}   new {sn[k]!s:>8}")

# 1. The model reproduces what the logs showed for the macro that was played (40 Mortal Strikes logged).
logged_ms = sum(f[6] for f in FIGHTS)
check("replay of the played macro: Mortal Strike count within 15% of the logged count", abs(so["Mortal Strike"] - logged_ms) <= 0.15 * logged_ms, f"{so['Mortal Strike']} vs {logged_ms}")
check("replay of the played macro: median kill within 1 s of the logged 10.6 s", abs(so["median kill s"] - 10.6) <= 1.0, str(so["median kill s"]))

# 2. The built macro: Mortal Strike alone, no Heroic Strike behind it, Overpower on Shift, 255 characters.
lines = NEW_MACRO.split("\n")
check("new macro: Mortal Strike is a plain /cast in Battle and Berserker Stance", "/cast [form:1] Mortal Strike" in lines and "/cast [form:3] Mortal Strike" in lines, NEW_MACRO)
check("new macro: no castsequence holds Mortal Strike and Heroic Strike together", not any("Mortal Strike," in l or ",Mortal Strike" in l for l in lines), NEW_MACRO)
check("new macro: Overpower only on Shift, in Battle Stance", "/cast [mod:shift,form:1] Overpower" in lines, NEW_MACRO)
check("new macro: fits 255 characters", len(NEW_MACRO) <= 255, str(len(NEW_MACRO)))
check("new macro: Defensive Stance keeps Sunder Armor then Heroic Strike", any("[form:2]" in l and "Heroic Strike" in l for l in lines), NEW_MACRO)
low = build(["Battle Stance", "Defensive Stance", "Heroic Strike", "Battle Shout", "Charge", "Rend", "Overpower"], ["battle", "defensive"], 12)
check("level 12 (no Mortal Strike): Heroic Strike is still the filler, no Shift line", "Heroic Strike" in low and "mod:shift" not in low, low)
bt = build(LEVEL35 + ["Bloodthirst"], ["battle", "defensive", "berserker"], 40)
check("Bloodthirst keeps its sequence with Heroic Strike (no log shows it either way)", "Bloodthirst,Heroic Strike" in bt, bt)

# The icon: Overpower is prompted when it can be cast with Mortal Strike on the button (Battle Stance only).
prompt = build.lua.execute("local W = DufforthTweaksHelperWarrior; local f = { known = { ['Mortal Strike'] = true, Overpower = true }, stance = 1 };"
                           "return W.OwnKeyPrompt(f, function(n) return n == 'Overpower' end), W.OwnKeyPrompt(f, function() return false end), "
                           "W.OwnKeyPrompt({ known = f.known, stance = 2 }, function(n) return n == 'Overpower' end)")
check("icon: Overpower prompt after a dodge, none without, none outside Battle Stance", prompt[0] == "Overpower" and not any(prompt[1:]), str(tuple(prompt)))

# 3. Against the logged fights, same model for both.
check("new macro: at least 25% more Mortal Strikes than the played macro", sn["Mortal Strike"] >= 1.25 * so["Mortal Strike"], f"{sn['Mortal Strike']} vs {so['Mortal Strike']}")
check("new macro: median kill is not slower", sn["median kill s"] <= so["median kill s"], f"{sn['median kill s']} vs {so['median kill s']}")
check("new macro: mean kill is faster", sn["mean kill s"] < so["mean kill s"], f"{sn['mean kill s']} vs {so['mean kill s']}")
# The result must not hang on the fitted rage numbers.
for dealt, taken in ((0.05, 0.1), (0.07, 0.1), (0.06, 0.2)):
    a, b = summary(play(OLD_MACRO, dealt, taken)), summary(play(NEW_MACRO, dealt, taken))
    check(f"rage fit {dealt}/{taken}: new macro casts more Mortal Strikes and kills no slower on average",
          b["Mortal Strike"] > a["Mortal Strike"] and b["mean kill s"] <= a["mean kill s"], f"{b} vs {a}")
# Heroic Strike on every press (the other way to keep it) starves Mortal Strike.
every = NEW_MACRO + "\n/cast [form:1] Heroic Strike"
se = summary(play(every))
check("Heroic Strike on every press would starve Mortal Strike (not used)", se["Mortal Strike"] < 0.5 * sn["Mortal Strike"], f"{se['Mortal Strike']} vs {sn['Mortal Strike']}")

if fails:
    sys.exit(f"{len(fails)} failed")
print("all passed")
