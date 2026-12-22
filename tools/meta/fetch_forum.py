#!/usr/bin/env python3
"""Save the Forever staff tuning/hotfix topics of the Blizzard forum as JSON (official source, no Classic data).

    python tools/meta/fetch_forum.py [--since 2026-12-10] [--date YYYY-MM-DD]

Writes state/meta/raw/<date>/forum-<topic_id>.json; a saved topic is never fetched again that day.
Discovery: the forum's Blizzard tracker (General Discussion 347 and the hotfix category 352), the search
and the category listing. 1 request per second; any HTTP error stops the run.
"""
import argparse
import datetime
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = "https://us.forums.blizzard.com/en/wow"
AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36"
TITLE = re.compile(r"tuning|hotfix|adjustment|items update", re.I)
# The running hotfix post lives in category 352 and is edited in place; it is older than any --since date.
HOTFIX = re.compile(r"^WoW: Forever Hotfixes", re.I)


def get(url):
    time.sleep(1)
    req = urllib.request.Request(url, headers={"User-Agent": AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def candidates(since, fetch=get):
    """{topic_id: title} of tuning/hotfix topics that may hold staff changes since `since` (ISO date)."""
    found = {}

    def add(tid, title, created):
        if HOTFIX.search(title) or (TITLE.search(title) and created[:10] >= since):
            found[tid] = title

    for category in (347, 352):
        for p in fetch(f"{BASE}/groups/blizzard-tracker/posts.json?category_id={category}")["posts"]:
            # A reply can be newer than its topic; the topic date is checked again from the topic itself.
            add(p["topic_id"], p["topic_title"], p["created_at"])
    for word in ("tuning", "hotfix"):
        q = f"{word} category:347 in:first order:latest_topic after:{since}"
        for t in fetch(f"{BASE}/search.json?q={urllib.parse.quote(q)}").get("topics", []):
            add(t["id"], t["title"], t["created_at"])
    for t in fetch(f"{BASE}/c/347.json")["topic_list"]["topics"]:
        add(t["id"], t["title"], t["created_at"])
    return found


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--since", default="2026-12-10")
    ap.add_argument("--date", default=datetime.date.today().isoformat())
    args = ap.parse_args(argv)
    out = ROOT / "state" / "meta" / "raw" / args.date
    out.mkdir(parents=True, exist_ok=True)
    found = candidates(args.since)
    if not found:
        sys.exit("fetch_forum: no tuning or hotfix topic found; the forum layout may have changed")
    saved = staff = 0
    for tid, title in sorted(found.items()):
        path = out / f"forum-{tid}.json"
        if path.exists():
            staff += 1
            continue
        topic = get(f"{BASE}/t/{tid}.json")
        if not topic["post_stream"]["posts"][0].get("staff"):
            continue  # players' threads with "hotfix" in the title
        path.write_text(json.dumps(topic, ensure_ascii=False), encoding="utf-8")
        saved += 1
    print(f"fetch_forum: {len(found)} candidates, {saved} staff topics saved, {staff} already there -> {out}")


if __name__ == "__main__":
    main()
