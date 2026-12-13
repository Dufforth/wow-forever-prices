"""One catalog entry: how it is named, summarised and fingerprinted."""
import hashlib
import json
import re

KINDS = ("function", "method", "event", "enum", "struct", "constant", "callback", "cvar", "command", "template",
         "mixin", "frame", "ui_function", "string")
_CAMEL = re.compile(r"[A-Z]+(?=[A-Z][a-z])|[A-Z]?[a-z]+|[A-Z]+|\d+")
_ARG_KEYS = {"Name", "Type", "Nilable", "InnerType"}


def words(*names: str) -> str:
    """'C_Widgets.GetWidgetCount' -> 'c widgets get widget count' so topic words find names."""
    parts = []
    for name in names:
        parts += [w.lower() for w in _CAMEL.findall(name)]
    return " ".join(parts)


def canonical(detail) -> str:
    return json.dumps(detail, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def clean(value):
    """Drop the '@' that marks symbolic stand-ins from the sandbox (Enum.X.Y written in a documentation file)."""
    if isinstance(value, str):
        return value[1:] if value.startswith("@") else value
    if isinstance(value, list):
        return [clean(v) for v in value]
    if isinstance(value, dict):
        return {k: clean(v) for k, v in value.items()}
    return value


def as_list(value):
    """Lua cannot tell an empty list from an empty table."""
    if not value:
        return []
    return value if isinstance(value, list) else [value]


def param(p: dict) -> dict:
    """A documented argument, return value, payload value or field: the usual keys plus every other key as written."""
    out = {"name": p.get("Name", ""), "type": p.get("Type", ""), "nilable": p.get("Nilable")}
    if "InnerType" in p:
        out["inner"] = p["InnerType"]
    extra = {k: clean(v) for k, v in p.items() if k not in _ARG_KEYS}
    if extra:
        out["fields"] = extra
    return out


def tags(flags: dict) -> str:
    found = []
    if any(k.startswith("Secret") for k in flags):
        found.append("secret flags")
    if flags.get("IsProtectedFunction"):
        found.append("protected")
    if any(k.startswith("Requires") or k == "HasRestrictions" for k in flags):
        found.append("requires")
    return f" [{' '.join(found)}]" if found else ""


def _plist(items: list) -> str:
    return ", ".join(p["name"] + ("?" if p.get("nilable") else "") for p in items)


def summarize(kind: str, full_name: str, detail: dict, documented: bool) -> str:
    """The one-line form shown in result lists."""
    if kind in ("function", "method", "callback", "event"):
        if not documented:
            return f"{full_name}  [undocumented]"
        args = detail.get("args") if kind != "event" else detail.get("payload")
        text = f"{full_name}({_plist(args or [])})"
        if detail.get("returns"):
            text += " -> " + _plist(detail["returns"])
        return text + tags(detail.get("flags", {}))
    if kind == "enum":
        return f"{full_name}  {len(detail.get('values', {}))} values" + ("" if documented else " [undocumented]")
    if kind == "struct":
        return f"{full_name}  {{{_plist(detail.get('fields', []))}}}"[:110]
    if kind == "constant":
        return f"{full_name} = {detail.get('value')}"[:100]
    if kind == "command":
        return f"{full_name}  (console command) {detail.get('help', '')}"[:110]
    if kind == "cvar":
        return f"{full_name} = {detail.get('default')!r}  {detail.get('help', '')}"[:110]
    if kind == "string":
        return f"{full_name} = {detail.get('en', '')!r}"[:110]
    if kind == "template":
        return f"{full_name}  ({', '.join(f'{k} {v}' for k, v in detail.items())})"[:110]
    return full_name


def make(kind, full_name, detail, *, name=None, namespace="", documented=True, src=("", 0), body="") -> dict:
    name = name or full_name.rsplit(".", 1)[-1].rsplit(":", 1)[-1]
    text = canonical(detail)
    sig = hashlib.sha1(f"{kind}|{namespace}|{documented}|{text}".encode("utf-8")).hexdigest()[:16]
    return {"kind": kind, "name": name, "full_name": full_name, "namespace": namespace, "documented": documented,
            "summary": summarize(kind, full_name, detail, documented), "detail": detail, "detail_json": text,
            "src_file": src[0], "src_line": src[1], "sig": sig, "body": body,
            "words": words(full_name, name)}
