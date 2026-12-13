"""Short text output for lookups. Defaults stay small; --all lifts the limits."""
import json
from pathlib import Path

MAX_DOC = 300
MAX_PARAMS = 12
MAX_VALUES = 20
MAX_FLAG = 160


def _param(p: dict, full: bool = False) -> str:
    text = f"{p['name']}: {p['type']}"
    if p.get("inner"):
        text += f"<{p['inner']}>"
    if p.get("nilable"):
        text += "?"
    extra = {k: v for k, v in (p.get("fields") or {}).items() if full or k != "Documentation"}
    if extra:
        text += " (" + ", ".join(f"{k}={_value(v)}" for k, v in extra.items()) + ")"
    return text


def _params(label: str, items: list, show_all: bool) -> list:
    if not items:
        return []
    shown = items if show_all else items[:MAX_PARAMS]
    lines = [f"  {label}: " + "; ".join(_param(p, show_all) for p in shown)]
    if len(items) > len(shown):
        lines[0] += f"; ... +{len(items) - len(shown)} more (--all)"
    return lines


def _value(v) -> str:
    if v is True or v is False:
        return "true" if v else "false"
    return json.dumps(v, ensure_ascii=False, separators=(",", ":")) if isinstance(v, (list, dict)) else str(v)


def _flag(k: str, v, show_all: bool) -> str:
    text = _value(v)
    return f"{k}={text if show_all or len(text) <= MAX_FLAG else text[:MAX_FLAG] + '...'}"


def _flags(flags: dict, show_all: bool = False) -> list:
    return ["  flags: " + ", ".join(_flag(k, v, show_all) for k, v in sorted(flags.items()))] if flags else []


def _doc(doc: list, show_all: bool) -> list:
    text = " ".join(doc)
    if not text:
        return []
    return ["  doc: " + (text if show_all or len(text) <= MAX_DOC else text[:MAX_DOC] + "...")]


def _body(e: dict, show_all: bool) -> list:
    d, kind = e["detail"], e["kind"]
    if kind in ("function", "method", "callback"):
        out = _params("args", d.get("args", []), show_all) + _params("returns", d.get("returns", []), show_all)
        if kind == "method" and d.get("inherits"):
            out.append("  class inherits: " + ", ".join(d["inherits"]))
        return out + _flags(d.get("flags", {}), show_all) + _doc(d.get("doc", []), show_all)
    if kind == "event":
        return _params("payload", d.get("payload", []), show_all) + _flags(d.get("flags", {}), show_all) + _doc(d.get("doc", []), show_all)
    if kind == "enum":
        vals = sorted(d["values"].items(), key=lambda kv: (kv[1] if isinstance(kv[1], (int, float)) else 0, kv[0]))
        shown = vals if show_all else vals[:MAX_VALUES]
        out = ["  " + "; ".join(f"{k} = {v}" for k, v in shown)]
        return out + ([f"  ... +{len(vals) - len(shown)} more (--all)"] if len(vals) > len(shown) else [])
    if kind == "struct":
        return _params("fields", d.get("fields", []), show_all) + _doc(d.get("doc", []), show_all)
    if kind == "string":
        return [f"  {loc}: {text}" for loc, text in d.items()]
    return [f"  {k}: {_value(v)}" for k, v in d.items() if v not in ("", None, [], {})]


def entry_text(e: dict, show_all: bool = False) -> str:
    head = f"{e['kind']} {e['full_name']}" + ("" if e["documented"] else "  [no documentation: name only]")
    lines = [head, f"  {e['summary']}"] if e["kind"] in ("function", "method", "event", "callback") and e["documented"] else [head]
    lines += _body(e, show_all)
    if e["src_file"]:
        lines.append(f"  source: {e['src_file']}:{e['src_line']}")
    if e["usage_count"]:
        by = " by method name, any object" if e["kind"] == "method" else ""
        lines.append(f"  used by Blizzard UI code on {e['usage_count']} lines{by} (--examples)")
    return "\n".join(lines)


def rows_text(rows: list) -> str:
    return "\n".join(f"{r['kind']:<11} {r['summary']}" for r in rows)


def examples_text(places: list, sources: Path, count: int) -> str:
    out = []
    for p in places[:count]:
        line = ""
        try:
            line = (Path(sources) / p["file"]).read_text(encoding="utf-8", errors="replace").splitlines()[p["line"] - 1].strip()[:160]
        except (OSError, IndexError):
            line = "(source folder not available)"
        out.append(f"  {p['file']}:{p['line']}: {line}")
    return "\n".join(out)


def info_text(meta: dict) -> str:
    kinds = sorted((k[6:], v) for k, v in meta.items() if k.startswith("count_"))
    return "\n".join([
        f"UI source   {meta.get('ui_build')}  commit {str(meta.get('ui_commit'))[:10]}  {meta.get('ui_commit_date')}",
        f"Lists       {meta.get('lists_build')}  commit {str(meta.get('lists_commit'))[:10]}  {meta.get('lists_commit_date')}",
        "Counts      " + ", ".join(f"{k} {v}" for k, v in kinds)])
