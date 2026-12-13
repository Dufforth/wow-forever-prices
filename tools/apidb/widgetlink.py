"""Attach documentation to widget methods.

The class list names classes plainly (Frame, Button) while Blizzard documents their methods under other
names (SimpleFrameAPI, SimpleButtonAPI). A class takes the documentation of the documentation object that
contains (nearly) all of its method names; the match is recorded in the entry as `documented_as`.
"""
from copy import deepcopy

from . import entries as E

MIN_CONTAINMENT = 0.9


HINT_CONTAINMENT = 0.5


def _hinted(cls: str, docs: dict) -> list:
    """Documentation objects named after the class (SimpleFrameAPI, SimpleFrameScriptObjectAPI, ...), best name first."""
    exact = [d for d in (f"Simple{cls}API", f"{cls}API", f"FrameAPI{cls}", f"{cls}FrameAPI") if d in docs]
    more = sorted(d for d in docs if d.startswith(f"Simple{cls}") and d not in exact)
    return exact + more


def _best(cls: str, methods: set, docs: dict) -> list:
    """The documentation objects covering a class: the named ones if they cover enough, else the one that holds its names."""
    hinted = _hinted(cls, docs)
    covered = set().union(*(set(docs[d]) for d in hinted)) & methods if hinted else set()
    if hinted and len(covered) / len(methods) >= HINT_CONTAINMENT:
        return hinted
    ranked = [(-len(methods & set(found)) / len(methods), abs(len(found) - len(methods)), doc) for doc, found in docs.items()
              if len(methods & set(found)) / len(methods) >= MIN_CONTAINMENT]
    return [min(ranked)[2]] if ranked else []


def link(entries: list) -> dict:
    """Upgrade undocumented widget methods in place; returns {class: documentation object} for the build notes."""
    docs, classes = {}, {}
    for e in entries:
        if e["kind"] != "method":
            continue
        (docs if e["documented"] else classes).setdefault(e["namespace"], {})[e["name"]] = e
    chosen = {}
    for cls, found in sorted(classes.items()):
        picked = _best(cls, set(found), docs)
        if not picked:
            continue
        chosen[cls] = picked
        for name, entry in found.items():
            source = next((docs[d][name] for d in picked if name in docs[d]), None)
            if source is None:
                continue
            detail = deepcopy(source["detail"])
            detail["documented_as"] = source["full_name"]
            detail["inherits"] = entry["detail"].get("inherits", [])
            new = E.make("method", entry["full_name"], detail, name=name, namespace=cls,
                         src=(source["src_file"], source["src_line"]), body=source["body"])
            entry.clear()
            entry.update(new)
    return chosen
