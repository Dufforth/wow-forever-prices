"""Compare two catalog databases: what a new game build added, removed or changed."""
import re
import sqlite3
from pathlib import Path

from .addoncheck import clean_lines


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


USED_KINDS = frozenset(("function", "ui_function", "event", "enum", "constant", "cvar", "template", "frame", "mixin", "method", "callback", "string"))
_NAME = re.compile(r"(?<![\w.:])([A-Za-z_]\w*(?:\.\w+)*)")


def used_names(addon: Path) -> dict:
    """{name: 'File.lua:12'} for every name the addon's code or strings mention, first place each. `x:Name(` is kept as ':Name'."""
    out: dict = {}
    for p in sorted(Path(addon).rglob("*.lua")):
        if p.name.endswith("Data.lua") or p.name == "LocaleES.lua":
            continue
        for n, code, strings in clean_lines(p.read_text(encoding="utf-8", errors="replace")):
            place = f"{p.name}:{n}"
            for chain in _NAME.findall(code):
                parts = chain.removeprefix("_G.").split(".")
                for i in range(1, len(parts) + 1):  # Enum.Kind.Value also uses Enum.Kind
                    out.setdefault(".".join(parts[:i]), place)
            for method in re.findall(r":(\w+)\s*\(", code):
                out.setdefault(":" + method, place)
            for word in (w for s in strings for w in re.findall(r"[A-Za-z_][\w.]*", s)):
                out.setdefault(word, place)
    return out


def only_used(diff: dict, used: dict) -> dict:
    """The part of a diff that touches names in `used`; each name carries the place that uses it. A method matches by its
    own name, so one of another widget class with the same name is listed too."""
    out = {"meta": diff["meta"], "added": {}}  # the addon cannot depend on what did not exist
    for part in ("removed", "changed"):
        out[part] = {}
        for kind, names in diff[part].items():
            hits = [(n, used.get(":" + n.split(":")[-1]) if kind == "method" else used.get(n)) for n in names]
            hits = [f"{n} ({place})" for n, place in hits if place]
            if kind in USED_KINDS and hits:
                out[part][kind] = hits
    return out
