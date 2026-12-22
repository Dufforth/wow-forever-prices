"""Raid need vs level-60 supply -> demand index per spec (heuristic; formula awaiting review).

    python tools/meta/demand.py [--date YYYY-MM-DD]     writes state/meta/snap/<date>/demand.json

Per raid: slots = the average composition used in logged clears (its total never changes), then
  DPS slots weighted by log score (100 = typical), a score with few parses pulled toward 100;
  tanks raised to the most any boss needs; a dispel/fear/kite need not covered is added to the providing
  class (its healer specs, else its one most used spec). Added slots come out of the other DPS.
index = share of raid slots / share of level-60 supply (above 1 = scarce). Raids combine by ATTENDANCE
(player-slots 10:20:40, an assumption). Pending buffs only change the separate "forecast" index, and only
move slots between specs of the same role.
"""
import argparse
import json
from pathlib import Path

ATTENDANCE = {"barrow-deeps": 10, "hyjal-summit": 20, "onyxias-lair": 40}
PENDING_FACTOR = 1.25  # slots of a spec with an announced, not yet live, buff (before rescaling its role)
SHRINK_PARSES = 50  # a score from n parses counts as 100 + (score - 100) * n / (n + SHRINK_PARSES)
# Spec of an ability named in a change line without a spec; unknown abilities count for every spec of the class.
ABILITY_SPEC = {
    "Paladin": {"Holy Shock": "Holy", "Oath of Light": "Holy", "Infusion of Light": "Holy",
                "Illumination": "Holy", "Light's Vigil": "Holy"},
    "Priest": {"Penance": "Discipline", "Soul Warding": "Discipline", "Power Infusion": "Discipline",
               "Power Word: Shield": "Discipline"},
    "Shaman": {"Riptide": "Restoration", "Purification": "Restoration", "Tidal Focus": "Restoration",
               "Mana Tide Totem": "Restoration"},
    "Warrior": {"Mortal Strike": "Arms", "Spearing Strike": "Arms", "Enrage": "Fury"},
}
MIN_DEMAND = 0.01  # below this share a spec is not ranked as scarce (tiny numbers make huge ratios)
MIN_SUPPLY = 1000  # level-60 characters; rarer specs are listed as "low data", not ranked
SUPPLY_LABEL = "pop-us-pvp-horde-spec"
HERE = Path(__file__).parent


def key(row):
    return row["class"], row["spec"]


def needs_of(raid):
    """{utility: (most any boss needs, [bosses])} from mechanics.json."""
    out = {}
    for boss in raid["bosses"]:
        for utility, count in boss["needs"].items():
            best, bosses = out.get(utility, (0, []))
            out[utility] = (max(best, count), bosses + [boss["boss"]])
    return out


def shrink(score, parses, k=SHRINK_PARSES):
    return 100 + (score - 100) * parses / (parses + k)


def take(slots, donors, amount):
    """Remove amount from the donor specs in proportion; returns what could be removed."""
    total = sum(slots[k] for k in donors)
    amount = min(amount, total)
    if total:
        for k in donors:
            slots[k] -= amount * slots[k] / total
    return amount


def raid_slots(composition, scores, needs, providers, supply, roles):
    """{(class, spec): expected players in one raid group}. scores: {(class, spec): (score, parses)}."""
    slots = {key(r): r["value"] for r in composition}
    role = {key(r): r["role"] for r in composition}
    dps = [k for k in slots if role[k] == "dps"]
    weighted = {k: slots[k] * (shrink(*scores[k]) if k in scores else 100) / 100 for k in dps}
    if sum(weighted.values()):
        scale = sum(slots[k] for k in dps) / sum(weighted.values())
        slots.update({k: v * scale for k, v in weighted.items()})
    protected = {c for u in needs if u != "tanks" for c in providers[u]}

    def move(amount, receivers):
        donors = [k for k in dps if k[0] not in protected and k not in receivers]
        donors = donors or [k for k in dps if k not in receivers]
        total = sum(receivers.values())
        moved = take(slots, donors, amount)
        for k, weight in receivers.items():
            slots[k] = slots.get(k, 0) + moved * weight / total

    tanks = {k: slots[k] for k in slots if role[k] == "tank"}
    want = needs.get("tanks", (0,))[0]
    if sum(tanks.values()) and want > sum(tanks.values()):
        move(want - sum(tanks.values()), tanks)
    for utility, (count, _) in sorted(needs.items()):
        if utility == "tanks":
            continue
        specs = [k for k in supply if k[0] in providers[utility]]
        short = count - sum(slots.get(k, 0) for k in specs)
        if short <= 0 or not specs:
            continue
        healers = [k for k in specs if roles.get(k[0], {}).get(k[1]) == "healer"]
        if healers:
            weights = {k: slots.get(k, 0) or 1e-9 for k in healers}
            if max(weights.values()) == 1e-9:
                weights = {k: supply[k] for k in healers}
        else:
            weights = {max(specs, key=lambda k: (slots.get(k, 0), supply[k])): 1}
        move(short, weights)
    return slots


def forecast_slots(slots, pending, role_of):
    """PENDING_FACTOR on buffed specs, then each role rescaled to its old total."""
    boosted = {k: v * (PENDING_FACTOR if k in pending else 1) for k, v in slots.items()}
    old, new = {}, {}
    for k, v in slots.items():
        old[role_of[k]] = old.get(role_of[k], 0) + v
        new[role_of[k]] = new.get(role_of[k], 0) + boosted[k]
    return {k: v * old[role_of[k]] / new[role_of[k]] if new[role_of[k]] else 0 for k, v in boosted.items()}


def shares(values):
    total = sum(values.values())
    return {k: v / total for k, v in values.items()} if total else {}


def pending_specs(changes, roles):
    """(specs with an announced buff that is not live, pending lines not applied because they are not buffs)."""
    out, ignored = set(), []
    for c in changes:
        if c["live"] != "pending":
            continue
        if c["direction"] != "buff":
            ignored.append(f"{c['class']} ({c['direction']}): {c['text']}")
            continue
        ability = c.get("ability", "").replace("\u2019", "'")
        spec = c["spec"] or ABILITY_SPEC.get(c["class"], {}).get(ability)
        out |= {(c["class"], s) for s in ([spec] if spec else roles.get(c["class"], {}))}
    return out, ignored


def ranked(demand, supply, forecast):
    """Rows for every spec with supply, scarcest first."""
    supply_share = shares(supply)
    out = []
    for k, share in supply_share.items():
        d = demand.get(k, 0)
        out.append({"class": k[0], "spec": k[1], "demand_share": round(d, 4), "supply_share": round(share, 4),
                    "index": round(d / share, 2) if share else None,
                    "forecast_index": round(forecast.get(k, 0) / share, 2) if share else None,
                    "pending_buff": False})
    return sorted(out, key=lambda r: (-(r["index"] or 0), r["class"], r["spec"]))


def compute(supply_rows, compositions, scores, mechanics, changes, roles, attendance=ATTENDANCE,
            min_supply=MIN_SUPPLY):
    """compositions: {raid: rows}; scores: {raid: {(class, spec): (score, parses)}}; changes: tuning "changes"."""
    supply = {key(r): r["n"] for r in supply_rows if r["n"]}
    pending, ignored = pending_specs(changes, roles)
    total = {"now": {}, "forecast": {}}
    raids = {}
    used = {r: attendance[r] for r, rows in compositions.items() if rows}
    weights = {r: round(w / sum(used.values()), 3) for r, w in used.items()}
    missing = [r for r in compositions if r not in used]
    notes = []
    if missing:
        notes.append("no roster for %s: overall weights are now %s"
                     % (", ".join(missing), ", ".join(f"{r} {w:.0%}" for r, w in weights.items())))
    notes += [f"unverified provider {u}: {why}" for u, why in mechanics.get("unverified_providers", {}).items()]
    for raid in used:
        rows = compositions[raid]
        needs = needs_of(mechanics["raids"][raid])
        slots = raid_slots(rows, scores.get(raid, {}), needs, mechanics["providers"], supply, roles)
        role_of = {k: roles.get(k[0], {}).get(k[1]) for k in slots}
        role_of.update({key(r): r["role"] for r in rows})
        later = forecast_slots(slots, pending, role_of)
        for name, values in (("now", shares(slots)), ("forecast", shares(later))):
            for k, v in values.items():
                total[name][k] = total[name].get(k, 0) + v * used[raid] / sum(used.values())
        raids[raid] = {"ranking": ranked(shares(slots), supply, shares(later)),
                       "slots": {f"{k[0]}/{k[1]}": round(v, 2) for k, v in slots.items()},
                       "needs": {u: {"count": c, "bosses": b} for u, (c, b) in needs.items()}}
    overall = ranked(total["now"], supply, total["forecast"])
    for rows in [overall] + [r["ranking"] for r in raids.values()]:
        for row in rows:
            row["pending_buff"] = (row["class"], row["spec"]) in pending
            row["supply"] = supply[row["class"], row["spec"]]
    # shares still count every spec; the rare ones are only kept out of the rankings
    low = [r for r in overall if r["supply"] < min_supply]
    overall = [r for r in overall if r["supply"] >= min_supply]
    for raid in raids.values():
        raid["low_data"] = [r for r in raid["ranking"] if r["supply"] < min_supply]
        raid["ranking"] = [r for r in raid["ranking"] if r["supply"] >= min_supply]
    return {"overall": overall, "raids": raids, "pending": sorted(f"{c}/{s}" for c, s in pending),
            "pending_ignored": ignored, "low_data": low, "min_supply": min_supply, "weights": weights, "notes": notes}


def scarce(ranking, top=5):
    return [r for r in ranking if r["demand_share"] >= MIN_DEMAND][:top]


def rare_lines(result):
    """The specs under min_supply: shown with their numbers, never ranked."""
    out = [f"Rare specs (few players, index less reliable): under {result['min_supply']} level 60s"]
    for r in result["low_data"]:
        buff = f", after announced buffs {r['forecast_index']} (pending buff)" if r["pending_buff"] else ""
        out.append(f"  {r['spec']} {r['class']}: index {r['index']}, {r['supply']} players{buff}")
    return out


def trend(overall, previous):
    """Adds "delta" (index change) against the previous demand.json, None when there is none."""
    old = {(r["class"], r["spec"]): r["index"] for r in (previous or {}).get("overall", [])}
    for row in overall:
        before = old.get((row["class"], row["spec"]))
        row["delta"] = None if before is None else round(row["index"] - before, 2)


def load(snap_dir, name):
    return json.loads((snap_dir / name).read_text(encoding="utf-8"))


def load_scores(snap):
    """{raid: {(class, spec): (score, parses)}}: Warcraft Logs where a table was saved, else timesaver."""
    out = {}
    for raid in ATTENDANCE:
        for source in ("warcraftlogs", "timesaver"):
            if (snap / f"{source}-{raid}.json").exists():
                out[raid] = {key(r): (r["value"], r["n"]) for r in load(snap, f"{source}-{raid}.json")["rows"]}
                break
    return out


def run_date(snap_root, date, mechanics=None, roles=None):
    """Read one date's snapshots, write demand.json there and return it."""
    snap = Path(snap_root) / date
    aotc = load(snap, "aotc.json")
    mechanics = mechanics or load(HERE, "mechanics.json")
    roles = roles or load(HERE, "roles.json")
    compositions = {raid: aotc.get(f"roster-{raid}", {}).get("rows", []) for raid in ATTENDANCE}
    scores = load_scores(snap)
    changes = load(snap, "tuning.json")["changes"] if (snap / "tuning.json").exists() else []
    if SUPPLY_LABEL not in aotc:
        raise SystemExit(f"{date}: population not refreshed (no {SUPPLY_LABEL})")
    out = compute(aotc[SUPPLY_LABEL]["rows"], compositions, scores, mechanics, changes, roles)
    older = sorted(p for p in Path(snap_root).glob("????-??-??") if p.name < date and (p / "demand.json").exists())
    trend(out["overall"], load(older[-1], "demand.json") if older else None)
    out.update({"date": date, "supply": "US PvP Horde level 60 per spec (ESTIMATE from class counts)",
                "previous": older[-1].name if older else None})
    (snap / "demand.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    return out


if __name__ == "__main__":
    from fetch import STATE

    args = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    args.add_argument("--date", default=max(p.name for p in (STATE / "snap").glob("????-??-??")))
    result = run_date(STATE / "snap", args.parse_args().date)
    for label, ranking in [("overall", result["overall"])] + [(r, v["ranking"]) for r, v in result["raids"].items()]:
        print(label + ": " + "; ".join(f"{r['spec']} {r['class']} {r['index']}->{r['forecast_index']}"
                                       for r in scarce(ranking)))
    print("least wanted: " + "; ".join(f"{r['spec']} {r['class']} {r['index']}" for r in result["overall"][-3:]))
    print("pending buffs:", ", ".join(result["pending"]))
    print("pending lines not applied:", len(result["pending_ignored"]))
    print("\n".join(result["notes"]))
    print("\n".join(rare_lines(result)))
