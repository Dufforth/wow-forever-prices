"""Compare two catalog databases: what a new game build added, removed or changed."""
import sqlite3
from pathlib import Path


def _rows(path: Path) -> dict:
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        return {(k, n): sig for k, n, sig in con.execute("SELECT kind, full_name, sig FROM entries")}
    finally:
        con.close()


def _meta(path: Path) -> dict:
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        return dict(con.execute("SELECT key, value FROM meta"))
    finally:
        con.close()


def compare_dbs(old: Path, new: Path) -> dict:
    """{'added'|'removed'|'changed': {kind: [names]}, 'meta': {...}}; changed means arguments, flags or documentation differ."""
    a, b = _rows(Path(old)), _rows(Path(new))
    out = {"added": {}, "removed": {}, "changed": {}}
    for key in sorted(b.keys() - a.keys()):
        out["added"].setdefault(key[0], []).append(key[1])
    for key in sorted(a.keys() - b.keys()):
        out["removed"].setdefault(key[0], []).append(key[1])
    for key in sorted(a.keys() & b.keys()):
        if a[key] != b[key]:
            out["changed"].setdefault(key[0], []).append(key[1])
    ma, mb = _meta(Path(old)), _meta(Path(new))
    out["meta"] = {"old": {k: ma.get(k) for k in ("ui_build", "lists_build")}, "new": {k: mb.get(k) for k in ("ui_build", "lists_build")}}
    return out


def render(diff: dict, limit: int = 15) -> str:
    """Short text: counts per kind, then the first names of each group."""
    lines = [f"old: ui {diff['meta']['old']['ui_build']}, lists {diff['meta']['old']['lists_build']}",
             f"new: ui {diff['meta']['new']['ui_build']}, lists {diff['meta']['new']['lists_build']}"]
    for part in ("added", "removed", "changed"):
        total = sum(len(v) for v in diff[part].values())
        lines.append(f"{part}: {total}")
        for kind, names in sorted(diff[part].items()):
            more = f" (+{len(names) - limit} more)" if len(names) > limit else ""
            lines.append(f"  {kind} {len(names)}: {', '.join(names[:limit])}{more}")
    return "\n".join(lines)
