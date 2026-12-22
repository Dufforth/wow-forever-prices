"""Warcraft Logs statistics tables saved by hand -> snapshot in the plan's schema.

The site shows a human check, so nothing fetches it: the owner passes the check, then the table is read in that
browser and saved as raw/<date>/warcraftlogs-<raid>.txt: the page address, then Class|Spec|Score|Max|Parses rows.
value is the Score rescaled so the middle spec is 100 (like timesaver), n its parses (one player on one boss).
"""
import json
import statistics

from parse_timesaver import ROLES

ZONES = {"barrow-deeps": 3003, "hyjal-summit": 3002, "onyxias-lair": 3001}
HEAD = "Class|Spec|Score|Max|Parses"


def parse(text, raid, date):
    url, head, *body = text.split("\n")
    if f"/zone/statistics/{ZONES[raid]}" not in url or head != HEAD:
        raise ValueError(f"{raid}: not a saved damage table for zone {ZONES[raid]}")
    rows = []
    for line in filter(None, body):
        cls, spec, score, _, parses = line.split("|")
        if ROLES[cls][spec] != "dps":
            raise ValueError(f"{raid}: {spec} {cls} is not a damage spec (wrong page saved?)")
        rows.append({"class": cls, "spec": spec, "role": "dps", "value": float(score),
                     "n": int(parses.replace(",", ""))})
    if not rows:
        raise ValueError(f"{raid}: no rows")
    typical = statistics.median(r["value"] for r in rows)
    for row in rows:
        row["value"] = round(100 * row["value"] / typical, 1)
    rows.sort(key=lambda r: (-r["value"], r["class"], r["spec"]))
    return {"source": "warcraftlogs", "fetched_at": date, "url": url, "rows": rows, "notes": []}


def parse_date(raw_dir, snap_dir, date):
    """Parse the tables saved for one date, write the snapshots and return {raid: snapshot} (maybe empty)."""
    out = {}
    for raid in ZONES:
        page = raw_dir / f"warcraftlogs-{raid}.txt"
        if page.exists():
            out[raid] = parse(page.read_text(encoding="utf-8"), raid, date)
            (snap_dir / f"warcraftlogs-{raid}.json").write_text(json.dumps(out[raid], indent=1) + "\n",
                                                               encoding="utf-8")
    return out


def missing_note(scores):
    """A note naming the raids without a saved table, or None."""
    missing = [raid for raid in ZONES if raid not in scores]
    return (f"No Warcraft Logs scores saved for {', '.join(missing)}: using timesaver where it has the raid."
            if missing else None)
