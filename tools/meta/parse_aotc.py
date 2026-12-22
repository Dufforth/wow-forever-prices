"""aotc.gg pages -> snapshots: level-60 counts per class and spec, and real raid rosters.

parse_date(raw_dir, snap_dir) returns {label: snapshot}:
  pop-<scope>-class        n = level-60 characters per class (both factions)
  pop-<scope>-spec         n = level-60 characters per spec (both factions), value = share of 60s in %
  pop-<scope>-horde-class  n = Horde level-60 characters per class
  pop-<scope>-horde-spec   ESTIMATE: Horde class count x the spec's share inside its class
  roster-<raid>            value = average players of the spec per cleared group, n = groups cleared
"""
import json
import re
from datetime import datetime, timezone
from pathlib import Path

from bs4 import BeautifulSoup

from fetch_browser import BASE, PAGES, RAIDS

ROLES = json.loads(Path(__file__).with_name("roles.json").read_text(encoding="utf-8"))
SCOPES = ("all", "us-pvp")
CHUNK = re.compile(r'self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)')
ALIASES = {("Druid", "Feral (Bear)"): "Guardian"}
FILTER_NOTE = ("aotc filters: region and ruleset (PvP) by URL; faction only for class counts, "
               "not for spec or role numbers; no realm pages.")


def number(text):
    return int(text.replace(",", ""))


def role_of(cls, spec):
    if spec not in ROLES.get(cls, {}):
        raise ValueError(f"unknown spec {spec} {cls}: add it to roles.json")
    return ROLES[cls][spec]


def section(soup, title):
    for head in soup.find_all("h2"):
        if head.get_text(strip=True) == title:
            return head.find_parent("section") or head.find_parent(class_="rounded-xl")
    raise ValueError(f"section '{title}' not found: the page layout changed")


def class_counts(soup):
    out = {}
    for item in section(soup, "Level 60 by class").find_all("li"):
        match = re.match(r"(\w+) ([\d,]+) [\d.]+ ?%", item.get_text(" ", strip=True))
        if match:
            out[match[1]] = number(match[2])
    if len(out) != len(ROLES):
        raise ValueError(f"level 60 by class: {len(out)} classes, expected {len(ROLES)}")
    return out


def spec_counts(soup):
    """{(class, spec): characters} = role total x the spec's share of that role."""
    out = {}
    for head in section(soup, "Level 60 by role").find_all("h3"):
        total = re.search(r"([\d,]+)\s*characters", head.parent.get_text(" ", strip=True))
        if not total:
            raise ValueError(f"no character total for role {head.get_text()}")
        for item in head.parent.parent.find_all("li"):
            label = item.find("p")
            name = label.find("span")
            cls = name.get_text(strip=True)
            spec = label.get_text(" ", strip=True)[:-len(cls)].strip()
            share = re.search(r"([\d.]+)\s*%", item.get_text("", strip=True))
            out[cls, ALIASES.get((cls, spec), spec)] = round(number(total[1]) * float(share[1]) / 100)
    return out


def flight(html):
    text = "".join(json.loads(chunk) for chunk in CHUNK.findall(html))
    if not text:
        raise ValueError("no Next.js flight data in the page")
    return text


def horde_classes(html):
    """Horde level-60 per class. The page lists faction blocks for all levels first, then level 60."""
    text = flight(html)
    blocks = [json.JSONDecoder().raw_decode(text, m.start())[0]
              for m in re.finditer(r'\{"faction":"Horde","totalCharacters"', text)]
    if len(blocks) != 2 or blocks[1]["totalCharacters"] >= blocks[0]["totalCharacters"]:
        raise ValueError(f"expected all-levels and level-60 Horde blocks, got {len(blocks)}")
    return {c["className"]: c["totalCharacters"] for c in blocks[1]["classes"]}


def horde_specs(specs, horde):
    totals = {}
    for (cls, _), count in specs.items():
        totals[cls] = totals.get(cls, 0) + count
    return {(cls, spec): round(horde[cls] * count / totals[cls]) for (cls, spec), count in specs.items()}


def rows(counts):
    total = sum(counts.values())
    out = []
    for key, count in counts.items():
        cls, spec = key if isinstance(key, tuple) else (key, None)
        out.append({"class": cls, "spec": spec, "role": role_of(cls, spec) if spec else None,
                    "value": round(100 * count / total, 2), "n": count})
    return sorted(out, key=lambda r: (-r["n"], r["class"], r["spec"] or ""))


def composition(html):
    """(rows, notes): aotc's average players per spec over every logged clear group of the raid."""
    text = flight(html)
    start = text.find('{"tank":{"role":"tank","perGroup"')
    if start < 0:
        return [], ["no composition on the page"]
    data = json.JSONDecoder().raw_decode(text, start)[0]
    cleared = re.search(r"([\d,]+)\s+groups?\s+cleared", BeautifulSoup(html, "html.parser").get_text(" "))
    groups = number(cleared[1]) if cleared else 0
    out, per_role = [], {}
    for role in ("tank", "healer", "dps"):
        per_role[role] = data[role]["perGroup"]
        for spec in data[role]["specs"]:
            cls, name = spec["className"], spec["specName"]
            name = "Guardian" if (cls, name, role) == ("Druid", "Feral", "tank") else ALIASES.get((cls, name), name)
            role_of(cls, name)  # fails on a spec roles.json does not know
            out.append({"class": cls, "spec": name, "role": role, "value": spec["perGroup"], "n": groups})
    notes = ["groups_cleared=%d per_group_tank=%s per_group_healer=%s per_group_dps=%s"
             % (groups, per_role["tank"], per_role["healer"], per_role["dps"])]
    return sorted(out, key=lambda r: (-r["value"], r["class"], r["spec"])), notes


def bear_notes(aotc):
    """aotc sometimes logs bear tanks as Feral DPS: a 0 for Guardian then means "not seen", not "unwanted"."""
    raids = [raid for raid in RAIDS if f"roster-{raid}" in aotc
             and not any(r["spec"] == "Guardian" for r in aotc[f"roster-{raid}"]["rows"])]
    return [f"No Guardian Druid in the rosters of {', '.join(raids)}: bears may be counted as Feral DPS, "
            "so do not read either index as real demand."] if raids else []


def snapshot(raw_path, page, data, notes):
    stamp = datetime.fromtimestamp(raw_path.stat().st_mtime, timezone.utc).isoformat(timespec="seconds")
    return {"source": "aotc", "fetched_at": stamp, "url": BASE + PAGES[page], "rows": data, "notes": notes}


def parse_date(raw_dir, snap_dir):
    out = {}
    for scope in SCOPES:
        page = f"aotc-pop-{scope}"
        path = raw_dir / f"{page}.html"
        if not path.exists():  # blocked at fetch time: the report says "population not refreshed"
            continue
        html = path.read_text(encoding="utf-8")
        soup = BeautifulSoup(html, "html.parser")
        classes, specs, horde = class_counts(soup), spec_counts(soup), horde_classes(html)
        parts = {"class": classes, "spec": specs, "horde-class": horde, "horde-spec": horde_specs(specs, horde)}
        for part, counts in parts.items():
            notes = [FILTER_NOTE] + (["estimate from class share"] if part == "horde-spec" else [])
            out[f"pop-{scope}-{part}"] = snapshot(path, page, rows(counts), notes)
    for raid in RAIDS:
        page = f"aotc-raid-{raid}"
        path = raw_dir / f"{page}.html"
        if not path.exists():
            continue
        data, notes = composition(path.read_text(encoding="utf-8"))
        out[f"roster-{raid}"] = snapshot(path, page, data, notes)
    snap_dir.mkdir(parents=True, exist_ok=True)
    (snap_dir / "aotc.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    return out
