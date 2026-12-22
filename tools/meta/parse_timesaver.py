"""timesaver.gg DPS tier list (Next.js flight data) -> snapshot in the plan's schema.

value is the spec's Score (100 = typical parse), n its parse count.
"""
import json
import re
from datetime import datetime, timezone
from pathlib import Path

from fetch import RAIDS, TIMESAVER_URL

ROLES = json.loads(Path(__file__).with_name("roles.json").read_text(encoding="utf-8"))
CHUNK = re.compile(r'self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)')
RANKING = ["Spec", "Tier", "Score"]
UNRANKED = ["Spec", "Parses", "Status"]


def flight(html):
    """The page's flight payload as one string."""
    text = "".join(json.loads(chunk) for chunk in CHUNK.findall(html))
    if not text:
        raise ValueError("no Next.js flight data in the page")
    return text


def _decode(text, start):
    return json.JSONDecoder().raw_decode(text, start)[0]


def _resolve(node, text):
    """A "$L<id>" reference -> the element on flight line <id>; anything else unchanged."""
    if not (isinstance(node, str) and node.startswith("$L")):
        return node
    line = re.search(rf"(?:^|\n){node[2:]}:(?=\[)", text)
    if not line:
        raise ValueError(f"unresolved flight reference {node}")
    return _decode(text, line.end())


def _is_element(node):
    return isinstance(node, list) and len(node) == 4 and node[0] == "$"


def _find(node, tag, text):
    """Every <tag> element under node, following references."""
    node = _resolve(node, text)
    if _is_element(node):
        if node[1] == tag:
            yield node
        else:
            yield from _find((node[3] or {}).get("children"), tag, text)
    elif isinstance(node, list):
        for child in node:
            yield from _find(child, tag, text)


def _text(node, text):
    """The visible text under node, following references (cells are often "$L<id>")."""
    node = _resolve(node, text)
    if isinstance(node, str):
        return "" if node.startswith("$") else node
    if _is_element(node):
        return _text((node[3] or {}).get("children"), text)
    if isinstance(node, list):
        return "".join(_text(child, text) for child in node)
    return "" if node is None else str(node)


def tables(text):
    """(column titles, rows as {title: cell text}) for every table in the payload."""
    for match in re.finditer(r'\["\$","table"', text):
        table = _decode(text, match.start())
        head = [_text(cell, text).strip() for cell in _find(table, "th", text)]
        rows = []
        for row in _find(table, "tr", text):
            cells = [_text(cell, text).strip() for cell in _find(row, "td", text)]
            if cells:
                rows.append(dict(zip(head, cells)))
        yield head, rows


def split_spec(name):
    """"Beast Mastery Hunter" -> (class, spec, role); unknown names raise."""
    for cls, specs in ROLES.items():
        spec = name[: -len(cls) - 1]
        if name.endswith(" " + cls) and spec in specs:
            return cls, spec, specs[spec]
    raise ValueError(f"unknown spec {name!r}: add it to roles.json")


def data_date(html):
    """The day the site last recomputed this page (it can lag days behind the fetch), or None."""
    found = re.search(r'"dateModified":"(\d{4}-\d\d-\d\d)', html)
    return found[1] if found else None


def stale_notes(raw_dir, date, skip=()):
    """One note per raid page whose log data is older than the report date; skip: raids scored elsewhere."""
    days = {raid: data_date((raw_dir / f"timesaver-{raid}.html").read_text(encoding="utf-8"))
            for raid in RAIDS if raid not in skip}
    return [f"Log scores for {raid} are old: timesaver last updated them {day or 'on an unknown day'}."
            for raid, day in days.items() if day != date]


def parse(html, url, fetched_at):
    rows, notes, ranked = [], [], False
    for head, body in tables(flight(html)):
        if head[:3] == RANKING:
            ranked = True
            for row in body:
                cls, spec, role = split_spec(row["Spec"])
                rows.append({"class": cls, "spec": spec, "role": role, "value": float(row["Score"]),
                             "n": int(row["Parses"].replace(",", ""))})
        elif head == UNRANKED:
            notes += [f"not ranked: {row['Spec']} ({row['Parses']} parses)" for row in body]
    if not ranked or not rows:
        raise ValueError(f"{url}: ranking table not found (page layout changed?)")
    rows.sort(key=lambda row: -row["value"])
    return {"source": "timesaver", "fetched_at": fetched_at, "url": url, "rows": rows, "notes": notes}


def parse_date(raw_dir, snap_dir):
    """Parse every raid page of one date; write the snapshots and return {raid: snapshot}."""
    out = {}
    snap_dir.mkdir(parents=True, exist_ok=True)
    for raid in RAIDS:
        page = raw_dir / f"timesaver-{raid}.html"
        fetched = datetime.fromtimestamp(page.stat().st_mtime, timezone.utc).isoformat(timespec="seconds")
        out[raid] = parse(page.read_text(encoding="utf-8"), TIMESAVER_URL.format(raid=raid), fetched)
        (snap_dir / f"timesaver-{raid}.json").write_text(json.dumps(out[raid], indent=1) + "\n", encoding="utf-8")
    return out
