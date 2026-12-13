"""Build the catalog database from the two Forever source folders."""
import os
import re
import subprocess
from pathlib import Path

from . import docparse, listparse, sandbox, schema, usage, widgetlink

DOC_SUBDIR = "Interface/AddOns/Blizzard_APIDocumentationGenerated"


class SourceError(Exception):
    """A source file is missing or could not be read safely; nothing is written."""


def _git(folder: Path) -> dict:
    """Commit, date and subject of a clone, or 'unknown' for a folder that is not a clone."""
    if not (folder / ".git").exists():
        return {"commit": "unknown", "date": "unknown", "subject": "unknown"}
    out = subprocess.run(["git", "-C", str(folder), "log", "-1", "--format=%H%n%cI%n%s"], capture_output=True, text=True, check=True)
    commit, date, subject = out.stdout.strip().split("\n", 2)
    return {"commit": commit, "date": date, "subject": subject}


def _lists_build(subject: str) -> str:
    m = re.match(r"(\d+\.\d+\.\d+) \((\d+)\)", subject)
    return f"{m.group(1)}.{m.group(2)}" if m else "unknown"


def _meta(ui: Path, res_repo: Path, sources: Path) -> dict:
    a, b = _git(ui), _git(res_repo)
    version = ui / "version.txt"
    return {"ui_build": version.read_text(encoding="utf-8").strip() if version.exists() else "unknown",
            "ui_commit": a["commit"], "ui_commit_date": a["date"],
            "lists_build": _lists_build(b["subject"]), "lists_commit": b["commit"], "lists_commit_date": b["date"],
            "sources_dir": str(sources)}


def _documented(ui: Path) -> list:
    folder = ui / DOC_SUBDIR
    files = sorted(folder.glob("*Documentation.lua"))
    if not files:
        raise SourceError(f"no documentation files in {folder}")
    out = []
    for path in files:
        try:
            out += docparse.entries_from_file(path, f"wow-ui-source/{DOC_SUBDIR}/{path.name}")
        except sandbox.LuaFailure as exc:
            raise SourceError(f"cannot read {path.name} safely: {exc}") from exc
    return out


def _listed(res: Path) -> list:
    try:
        return (listparse.functions(res) + listparse.events(res) + listparse.enums(res) + listparse.cvars(res)
                + listparse.templates(res) + listparse.plain(res, "Mixins.lua", "mixin") + listparse.plain(res, "Frames.lua", "frame")
                + listparse.plain(res, "FrameXML.lua", "ui_function") + listparse.methods(res) + listparse.strings(res))
    except (sandbox.LuaFailure, OSError) as exc:
        raise SourceError(f"cannot read the list files in {res}: {exc}") from exc


def merge(documented: list, listed: list) -> tuple:
    """Documentation wins; listed names without documentation are added as undocumented. Returns (entries, notes)."""
    seen, out, dup = {}, [], 0
    for e in documented:
        key = (e["kind"], e["full_name"])
        if key in seen:
            dup += 1
            continue
        seen[key] = e
        out.append(e)
    only_doc = {k: 0 for k in ("function", "event", "enum")}
    list_keys = {(e["kind"], e["full_name"]) for e in listed}
    for e in listed:
        if (e["kind"], e["full_name"]) not in seen:
            out.append(e)
    for key in seen:
        if key[0] in only_doc and key not in list_keys:
            only_doc[key[0]] += 1
    linked = widgetlink.link(out)
    notes = {"duplicate_documentation_entries": dup, "widget_classes_with_documentation": len(linked),
             **{f"documented_not_in_lists_{k}": v for k, v in only_doc.items()}}
    return out, notes


def build_db(sources: Path, out: Path) -> dict:
    """Read both sources and write the database at `out` (replaced in one step). Returns counts and build facts."""
    sources, out = Path(sources), Path(out)
    ui, res_repo = sources / "wow-ui-source", sources / "blizzard-interface-resources"
    if not ui.is_dir() or not (res_repo / "Resources").is_dir():
        raise SourceError(f"expected wow-ui-source and blizzard-interface-resources inside {sources}")
    entries, notes = merge(_documented(ui), _listed(res_repo / "Resources"))
    usage.scan(ui, entries)
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(out.name + ".tmp")
    summary = schema.write(tmp, entries, {**_meta(ui, res_repo, sources), **notes})
    os.replace(tmp, out)
    return summary
