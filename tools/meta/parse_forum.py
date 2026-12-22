#!/usr/bin/env python3
"""Saved forum topics -> state/meta/snap/<date>/tuning.json, then print the posts and the summary.

    python tools/meta/parse_forum.py [--since 2026-12-10] [--date YYYY-MM-DD]
"""
import argparse
import datetime
import json
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tuning  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


def _new(rows, key, seen):
    """Rows not seen before (same class or raid and boss, same text); adds them to `seen`."""
    out = []
    for r in rows:
        k = (r[key], r.get("boss"), tuning.same(r["text"]))
        if k not in seen:
            seen.add(k)
            out.append(r)
    return out


def build(topics, since, today):
    """Snapshot dict from topic JSONs; only lines dated `since` or later."""
    posts, changes, raid, seen = [], [], [], set()
    for topic in sorted(topics, key=lambda t: t["created_at"]):
        got, raids = tuning.parse_topic(topic, today)
        got = [c for c in got if c["date"] >= since]
        raids = [r for r in raids if r["date"] >= since]
        counts, raid_lines = dict(sorted(Counter(c["class"] for c in got).items())), len(raids)
        # The hotfix post repeats announced changes once live: count an identical line once in the totals
        # (each post's own counts stay as published).
        got = _new(got, "class", seen)
        raids = _new(raids, "raid", seen)
        if not counts and not raid_lines and topic["created_at"][:10] < since:
            continue
        posts.append({"id": topic["id"], "title": topic["title"], "date": topic["created_at"][:10],
                      "url": f"https://us.forums.blizzard.com/en/wow/t/{topic.get('slug') or 'topic'}/{topic['id']}",
                      "classes": counts, "raid_lines": raid_lines})
        changes += got
        raid += raids
    return {"source": "blizzard-forum", "fetched_at": today.isoformat(), "url": "https://us.forums.blizzard.com/en/wow/c/347",
            "since": since, "posts": posts, "changes": changes, "raid": raid,
            "predictions": tuning.predictions(changes), "notes": []}


def report(date, offline=False, since="2026-12-10"):
    """Fetch (unless offline) and parse one date; the Markdown lines of the tuning section (for run.py)."""
    if not offline:
        import fetch_forum
        fetch_forum.main(["--since", since, "--date", date])
    write(date, since)
    return tuning.tuning_summary(ROOT / "state" / "meta" / "snap" / date)


def write(date, since):
    """Parse state/meta/raw/<date> into snap/<date>/tuning.json and return the snapshot."""
    raw = ROOT / "state" / "meta" / "raw" / date
    files = sorted(raw.glob("forum-*.json"))
    if not files:
        sys.exit(f"parse_forum: no forum-*.json in {raw}; run fetch_forum.py first")
    topics = [json.loads(f.read_text(encoding="utf-8")) for f in files]
    data = build(topics, since, datetime.date.fromisoformat(date))
    snap = ROOT / "state" / "meta" / "snap" / date
    snap.mkdir(parents=True, exist_ok=True)
    (snap / "tuning.json").write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    return data


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--since", default="2026-12-10")
    ap.add_argument("--date", default=datetime.date.today().isoformat())
    args = ap.parse_args(argv)
    data = write(args.date, args.since)
    for p in data["posts"]:
        classes = ", ".join(f"{k} {v}" for k, v in p["classes"].items()) or "no class lines"
        print(f"{p['date']}  {p['title']}  [{classes}; raid {p['raid_lines']}]  {p['id']}")
    print()
    print("\n".join(tuning.tuning_summary(ROOT / "state" / "meta" / "snap" / args.date)))


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    main()
