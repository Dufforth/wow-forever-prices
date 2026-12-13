"""Where Blizzard's own interface code uses each catalog entry (file and line only; the text is read on demand)."""
import re
from pathlib import Path

MAX_KEPT = 8
SKIP_DIRS = ("Blizzard_APIDocumentation", "Blizzard_APIDocumentationGenerated")
_TOKEN = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*")
_METHOD = re.compile(r":([A-Za-z_][A-Za-z0-9_]*)\s*\(")
_QUOTED = re.compile(r'"([A-Za-z_][A-Za-z0-9_]*)"')
_TRAILING_COMMENT = re.compile(r"\s--[^\"']*$")


def _index(entries: list) -> dict:
    """Name lookups per way of writing a name in code."""
    idx = {"dotted": {}, "method": {}, "event": {}, "cvar": {}, "quoted": {}}
    for i, e in enumerate(entries):
        kind, full = e["kind"], e["full_name"]
        if kind in ("function", "ui_function", "mixin", "enum", "constant"):
            idx["dotted"].setdefault(full, []).append(i)
        elif kind == "method":
            idx["method"].setdefault(e["name"], []).append(i)
        elif kind == "event":
            idx["event"].setdefault(full, []).append(i)
        elif kind == "cvar":
            idx["cvar"].setdefault(full, []).append(i)
        elif kind == "template":
            idx["quoted"].setdefault(full, []).append(i)
    return idx


def _hits(line: str, idx: dict):
    """Entry numbers mentioned on one line of code."""
    found = set()
    for tok in _TOKEN.findall(line):
        found.update(idx["dotted"].get(tok, ()))
        if tok.startswith("Enum."):
            found.update(idx["dotted"].get(".".join(tok.split(".")[:2]), ()))
    for m in _METHOD.findall(line):
        found.update(idx["method"].get(m, ()))
    for q in _QUOTED.findall(line):
        found.update(idx["event"].get(q, ()))
        found.update(idx["quoted"].get(q, ()))
        if "cvar" in line.lower():
            found.update(idx["cvar"].get(q, ()))
    return found


def _is_comment(line: str, is_xml: bool) -> bool:
    s = line.lstrip()
    return s.startswith("<!--") if is_xml else s.startswith("--")


def _files(root: Path):
    for p in sorted(root.rglob("*")):
        if p.suffix.lower() in (".lua", ".xml") and not any(part in SKIP_DIRS for part in p.relative_to(root).parts):
            yield p


def scan(ui_root: Path, entries: list) -> None:
    """Fill entry['usage'] (up to MAX_KEPT places, one per file first) and entry['usage_count'] (lines)."""
    idx = _index(entries)
    for e in entries:
        e["usage"], e["usage_count"] = [], 0
    for path in _files(ui_root / "Interface" / "AddOns"):
        rel = "wow-ui-source/" + path.relative_to(ui_root).as_posix()
        is_xml = path.suffix.lower() == ".xml"
        for n, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if _is_comment(line, is_xml):
                continue
            for i in _hits(_TRAILING_COMMENT.sub("", line), idx):
                e = entries[i]
                e["usage_count"] += 1
                if len(e["usage"]) < MAX_KEPT and (not e["usage"] or e["usage"][-1][0] != rel):
                    e["usage"].append((rel, n))
