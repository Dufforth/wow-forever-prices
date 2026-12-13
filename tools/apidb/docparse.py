"""Turn Blizzard's API documentation tables (evaluated in the sandbox) into catalog entries."""
from pathlib import Path

from . import entries as E
from . import lineindex, sandbox

_FUNC_SKIP = {"Name", "Type", "Arguments", "Returns", "Documentation", "Namespace"}
_EVENT_SKIP = {"Name", "Type", "LiteralName", "Payload", "Documentation"}


def load_tables(path: Path) -> list:
    """The documentation tables a file registers."""
    result = sandbox.run(path.read_text(encoding="utf-8"), path.name, "doc")
    return E.as_list(result["captured"])


def _function(system: dict, f: dict, idx: dict, rel: str) -> dict:
    scripted = system.get("Type") == "ScriptObject"
    ns = f.get("Namespace") or ("" if scripted else system.get("Namespace", ""))
    owner = system.get("Name", "") if scripted else ns
    full = f"{owner}:{f['Name']}" if scripted else (f"{ns}.{f['Name']}" if ns else f["Name"])
    detail = {"args": [E.param(a) for a in E.as_list(f.get("Arguments"))],
              "returns": [E.param(r) for r in E.as_list(f.get("Returns"))],
              "flags": {k: E.clean(v) for k, v in f.items() if k not in _FUNC_SKIP},
              "doc": E.as_list(f.get("Documentation")), "system": system.get("Name", ""),
              "environment": system.get("Environment", "")}
    body = " ".join(detail["doc"] + [p["name"] for p in detail["args"] + detail["returns"]])
    return E.make("method" if scripted else "function", full, detail, name=f["Name"], namespace=owner,
                  src=(rel, lineindex.lookup(idx, "Function", f["Name"])), body=body)


def _event(system: dict, ev: dict, idx: dict, rel: str) -> dict:
    detail = {"payload": [E.param(p) for p in E.as_list(ev.get("Payload"))],
              "flags": {k: E.clean(v) for k, v in ev.items() if k not in _EVENT_SKIP},
              "doc": E.as_list(ev.get("Documentation")), "system": system.get("Name", ""), "doc_name": ev["Name"]}
    body = " ".join(detail["doc"] + [p["name"] for p in detail["payload"]] + [ev["Name"]])
    return E.make("event", ev["LiteralName"], detail, name=ev["LiteralName"], namespace=system.get("Name", ""),
                  src=(rel, lineindex.lookup(idx, "Event", ev["Name"])), body=body)


def _table(system: dict, t: dict, idx: dict, rel: str) -> list:
    kind, name = t["Type"], t["Name"]
    src = (rel, lineindex.lookup(idx, kind, name))
    if kind == "Enumeration":
        values = {f["Name"]: f.get("EnumValue") for f in E.as_list(t.get("Fields"))}
        detail = {"values": values, "min": t.get("MinValue"), "max": t.get("MaxValue"), "doc": E.as_list(t.get("Documentation"))}
        return [E.make("enum", f"Enum.{name}", detail, name=name, namespace=system.get("Name", ""), src=src, body=" ".join(values))]
    if kind == "Structure":
        detail = {"fields": [E.param(f) for f in E.as_list(t.get("Fields"))], "doc": E.as_list(t.get("Documentation"))}
        return [E.make("struct", name, detail, namespace=system.get("Name", ""), src=src, body=" ".join(f["name"] for f in detail["fields"]))]
    if kind == "CallbackType":
        detail = {"args": [E.param(a) for a in E.as_list(t.get("Arguments"))], "flags": {}, "returns": []}
        return [E.make("callback", name, detail, namespace=system.get("Name", ""), src=src)]
    if kind == "Constants":
        return [E.make("constant", f"Constants.{name}.{v['Name']}", {"type": v.get("Type"), "value": E.clean(v.get("Value")), "group": name},
                       name=v["Name"], namespace=name, src=(rel, lineindex.lookup(idx, None, v["Name"]))) for v in E.as_list(t.get("Values"))]
    raise ValueError(f"{rel}: unknown table type {kind!r} ({name})")


def entries_from_file(path: Path, rel: str) -> list:
    out = []
    idx = lineindex.doc_index(path.read_text(encoding="utf-8"))
    for system in load_tables(path):
        out += [_function(system, f, idx, rel) for f in E.as_list(system.get("Functions"))]
        out += [_event(system, ev, idx, rel) for ev in E.as_list(system.get("Events"))]
        for t in E.as_list(system.get("Tables")):
            out += _table(system, t, idx, rel)
    return out
