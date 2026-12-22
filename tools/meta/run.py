"""Meta analyzer: fetch -> parse -> compute -> report. See docs/plans/meta-analyzer.md.

    python tools/meta/run.py [--offline] [--date YYYY-MM-DD] [--only SOURCE]

--offline uses the raw pages already on disk (the newest date unless --date is given).
Without --only the report goes to reports/meta/meta-<date>.md and latest.md, and each run adds to
state/meta/run.log. --only SOURCE just prints that source's top specs.
"""
import argparse
import contextlib
import datetime
import importlib.util
import io
import json
import sys
import traceback
from pathlib import Path

import demand
import fetch
import fetch_browser
import fetch_forum
import parse_aotc
import parse_forum
import parse_timesaver
import parse_warcraftlogs
import report

# source -> parse(raw_dir, snap_dir) -> {label: snapshot}. New sources register here and in fetch.FETCHERS;
# the report step (plan step 6) takes the dict that run() returns.
PARSERS = {"timesaver": parse_timesaver.parse_date}
TOP = 5
SINCE = "2026-12-10"  # baseline for tuning changes
REPORTS = fetch.ROOT / "reports" / "meta"


def pick_date(state, date, offline):
    if date:
        return date
    if not offline:
        return datetime.date.today().isoformat()
    dates = sorted(p.name for p in (state / "raw").glob("????-??-??"))
    if not dates:
        raise SystemExit("no raw pages on disk: run once without --offline")
    return dates[-1]


def run(state, date, sources, offline):
    """{source: {label: snapshot}} for one date."""
    raw = state / "raw" / date
    out = {}
    for source in sources:
        if not offline:
            fetch.FETCHERS[source](raw)
        out[source] = PARSERS[source](raw, state / "snap" / date)
    return out


def summary(date, snapshots):
    lines = [f"Meta {date}"]
    for source, parts in snapshots.items():
        for label, snap in parts.items():
            lines.append(f"{source} {label}: top {TOP} of {len(snap['rows'])} specs (score 100 = typical)")
            lines += [f"  {i}. {r['spec']} {r['class']} {r['value']} ({r['n']} parses)"
                      for i, r in enumerate(snap["rows"][:TOP], 1)]
    return "\n".join(lines)


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def population(state, date):
    """(aotc snapshots, note). Falls back to the newest earlier population when this one was blocked."""
    aotc = parse_aotc.parse_date(state / "raw" / date, state / "snap" / date)
    if demand.SUPPLY_LABEL in aotc:
        return aotc, None
    for path in sorted((state / "snap").glob("????-??-??/aotc.json"), reverse=True):
        old = read(path)
        if path.parent.name < date and demand.SUPPLY_LABEL in old:
            (state / "snap" / date / "aotc.json").write_text(json.dumps(old, indent=1), encoding="utf-8")
            return old, f"Population not refreshed (aotc blocked): using {path.parent.name}."
    raise SystemExit("no population: aotc was blocked and there is no earlier snapshot")


def tuning_snapshot(state, date):
    files = sorted((state / "raw" / date).glob("forum-*.json"))
    if not files:
        raise SystemExit(f"no forum pages for {date}: run without --offline")
    data = parse_forum.build([read(f) for f in files], SINCE, datetime.date.fromisoformat(date))
    out = state / "snap" / date / "tuning.json"
    out.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    return data


def build_report(state, date, offline, reports):
    """Fetch (unless offline), compute and write the report. Returns (path, five summary lines)."""
    raw, snap = state / "raw" / date, state / "snap" / date
    if not offline:
        fetch.FETCHERS["timesaver"](raw)
        fetch_browser.fetch_aotc(raw)  # never fails: a blocked page is noted in the report
        with contextlib.redirect_stdout(io.StringIO()):
            fetch_forum.main(["--since", SINCE, "--date", date])
    scores = parse_timesaver.parse_date(raw, snap)
    logs = parse_warcraftlogs.parse_date(raw, snap, date)
    scores.update(logs)
    aotc, note = population(state, date)
    tuning = tuning_snapshot(state, date)
    result = demand.run_date(state / "snap", date)
    here = Path(__file__).parent
    notes = [n for n in (note, parse_warcraftlogs.missing_note(logs)) if n]
    notes += parse_timesaver.stale_notes(raw, date, skip=logs) + parse_aotc.bear_notes(aotc)
    text = report.render(date, aotc, scores, tuning, result, read(here / "mechanics.json"),
                         read(here / "roles.json"), notes)
    reports.mkdir(parents=True, exist_ok=True)
    for name in (f"meta-{date}.md", "latest.md"):
        (reports / name).write_text(text, encoding="utf-8", newline="\n")
    return reports / f"meta-{date}.md", report.summary(result, aotc, tuning)


def log(state, lines):
    state.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now().isoformat(timespec="seconds")
    browser = "installed" if importlib.util.find_spec("playwright") else "MISSING"
    with open(state / "run.log", "a", encoding="utf-8") as f:
        f.write("\n".join([f"== {stamp} playwright {browser}"] + lines) + "\n")


def main(argv=None):
    args = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    args.add_argument("--offline", action="store_true")
    args.add_argument("--date")
    args.add_argument("--only", choices=sorted(PARSERS))
    args = args.parse_args(argv)
    date = pick_date(fetch.STATE, args.date, args.offline)
    if args.only:
        print(summary(date, run(fetch.STATE, date, [args.only], args.offline)))
        return
    try:
        path, lines = build_report(fetch.STATE, date, args.offline, REPORTS)
    except BaseException:  # a scheduled run has no visible console: keep the reason
        log(fetch.STATE, [traceback.format_exc()])
        raise
    log(fetch.STATE, [str(path)] + lines)
    print("\n".join([str(path)] + lines))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # forum text is not cp1252
    sys.exit(main())
