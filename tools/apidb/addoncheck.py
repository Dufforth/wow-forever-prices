"""Compare an addon's API use with the catalog: functions, events and enums as found, missing, or missing but guarded.

Heuristic by design: it reads Lua text, not types. A name is "missing" when the catalog has no entry for it and the
addon does not define it itself; whether a missing call is guarded is judged from the twelve lines before it.
"""
import re
from pathlib import Path

LUA_CORE = frozenset("""assert collectgarbage error getfenv getmetatable ipairs loadstring next pairs pcall print rawequal rawget
rawset require select setfenv setmetatable tonumber tostring type unpack xpcall""".split())
KEYWORDS = frozenset("and break do else elseif end false for function if in local nil not or repeat return then true until while".split())
STD_LIBS = frozenset("string table math bit os io debug coroutine".split())
STATUS_ORDER = ["missing", "missing_partly_guarded", "missing_guarded", "found"]
GUARD_WINDOW = 12
EVENT_PCALL_LINES = (-1, 8)  # a loop that registers events inside pcall puts the pcall on the next lines

_STRING = re.compile(r'"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\'')
_CHAIN = re.compile(r"(?<![\w.:])([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)(\s*\()?")
_EVENT_NAME = re.compile(r"^[A-Z][A-Z0-9_]{3,}$")
_ALIAS = re.compile(r"\blocal\s+(\w+)\s*=\s*\1\b")
_DECLARE = [re.compile(p) for p in (
    r"\bfunction\s+([A-Za-z_]\w*)", r"\blocal\s+function\s+(\w+)", r"\blocal\s+([\w\s,]+?)\s*(?:=|$)",
    r"\bfor\s+([\w\s,]+?)\s+(?:in|=)", r"^\s*([A-Za-z_]\w*)\s*=[^=]")]
_PARAMS = re.compile(r"\bfunction\s*[\w.:]*\s*\(([^)]*)\)")


def clean_lines(text: str) -> list:
    """[(line number, code with strings emptied and comments removed, string literals)]"""
    out, in_block = [], False
    for n, raw in enumerate(text.splitlines(), 1):
        if in_block:
            in_block = "]]" not in raw
            continue
        strings = _STRING.findall(raw)
        code = _STRING.sub('""', raw)
        if re.search(r"--\[=*\[", code):
            in_block = "]]" not in code.split("--[", 1)[1]
            code = code.split("--[", 1)[0]
        out.append((n, code.split("--", 1)[0], [s[1:-1] for s in strings]))
    return out


def _declared(files: dict) -> set:
    names = set()
    for lines in files.values():
        for _, code, _ in lines:
            alias = {m.group(1) for m in _ALIAS.finditer(code)}
            for pat in _DECLARE:
                for m in pat.finditer(code):
                    names |= {w for w in re.split(r"[\s,]+", m.group(1)) if w and w not in alias}
            for m in _PARAMS.finditer(code):
                names |= {w.strip() for w in m.group(1).split(",") if w.strip() and w.strip() != "..."}
    return names


def _api_name(chain: str) -> tuple:
    """The catalog name a dotted chain stands for, and its group."""
    parts = chain.split(".")
    if parts[0].startswith("C_") and len(parts) >= 2:
        return ".".join(parts[:2]), "function"
    if parts[0] == "Enum" and len(parts) >= 2:
        return ".".join(parts[:2]), "enum"
    return chain, "function"


def _reportable(name: str, group: str, chain: str, is_call: bool, alias: bool, known: dict) -> bool:
    """Names the catalog knows are always listed; unknown ones only where a missing name is a real finding."""
    if name in known[group]:
        return True
    parts = chain.split(".")
    if group == "enum" or (parts[0].startswith("C_") and len(parts) > 1):
        return True
    return len(parts) == 1 and (is_call or alias)  # other dotted names are other addons' tables or libraries


def occurrences(lines: list, declared: set, known: dict) -> list:
    """Every API-looking name in one file: {name, group, line, call, pcall, report}; report=False marks bare mentions kept for guards."""
    out = []
    pcall_lines = {n for n, code, _ in lines if "pcall" in code}
    for n, code, strings in lines:
        alias = {m.group(1) for m in _ALIAS.finditer(code)}
        pcall = "pcall" in code
        for m in _CHAIN.finditer(code):
            chain, is_call = m.group(1), bool(m.group(2))
            chain = chain[3:] if chain.startswith("_G.") else chain
            first = chain.split(".")[0]
            if first in LUA_CORE or first in KEYWORDS or (first in declared and first not in alias):
                continue
            name, group = _api_name(chain)
            report = _reportable(name, group, chain, is_call, first in alias, known)
            if report or "." not in chain:  # a bare mention can be a guard (`X and X()`), so keep it for the guard check
                out.append({"name": name, "group": group, "line": n, "call": is_call or group == "enum", "pcall": pcall, "report": report})
        out += _events(n, code, strings, known, any(n + d in pcall_lines for d in range(EVENT_PCALL_LINES[0], EVENT_PCALL_LINES[1] + 1)))
    return out


def _events(n: int, code: str, strings: list, known: dict, pcall: bool) -> list:
    """Event names in string literals. Only registering them can fail: comparisons (`event == "X"`) never fire, so they are mentions."""
    context = bool(re.search(r"[Ee]vent", code))
    registers = "Register" in code or "pairs(" in code
    return [{"name": s, "group": "event", "line": n, "call": registers, "pcall": pcall, "report": True}
            for s in strings if _EVENT_NAME.match(s) and (s in known["event"] or context)]


def catalog(con) -> dict:
    known = {"function": {}, "event": {}, "enum": {}}
    for kind, group in (("function", "function"), ("ui_function", "function"), ("event", "event"), ("enum", "enum")):
        for r in con.execute("SELECT full_name, kind, documented, summary FROM entries WHERE kind = ?", (kind,)):
            known[group].setdefault(r["full_name"], {"kind": r["kind"], "documented": bool(r["documented"]), "tags": _tags(r["summary"])})
    return known


def _tags(summary: str) -> str:
    m = re.search(r"\[([^\]]+)\]\s*$", summary)
    return m.group(1) if m else ""


def _guarded(uses: list, i: int, group: str) -> bool:
    """A function call is guarded by a pcall on its line or a non-call mention (if X then, X and X()) in the lines just before."""
    here = uses[i]
    if here["pcall"]:
        return True
    return group == "function" and any(
        not u["call"] and u["file"] == here["file"] and here["line"] - GUARD_WINDOW <= u["line"] <= here["line"] for u in uses)


def _status(uses: list) -> str:
    calls = [u for u in uses if u["call"]]
    guarded = sum(u["guarded"] for u in calls)
    if not calls or guarded == len(calls):
        return "missing_guarded"
    return "missing" if guarded == 0 else "missing_partly_guarded"


def check(con, addon_dir: Path) -> list:
    """One row per API name the addon uses: name, group, status, kind, documented, tags, uses (file, line, call, guarded)."""
    addon_dir = Path(addon_dir)
    files = {p.relative_to(addon_dir).as_posix(): clean_lines(p.read_text(encoding="utf-8", errors="replace")) for p in sorted(addon_dir.rglob("*.lua"))}
    declared, known = _declared(files), catalog(con)
    by_name: dict = {}
    for rel, lines in files.items():
        for o in occurrences(lines, declared, known):
            by_name.setdefault((o["name"], o["group"]), []).append({"file": rel, "line": o["line"], "call": o["call"], "pcall": o["pcall"], "guarded": False, "report": o["report"]})
    rows = []
    for (name, group), uses in sorted(by_name.items()):
        if not any(u["report"] for u in uses):
            continue
        info = known[group].get(name)
        for i, u in enumerate(uses):
            u["guarded"] = False if info else _guarded(uses, i, group)
        rows.append({"name": name, "group": group, "status": "found" if info else _status(uses),
                     "kind": info["kind"] if info else "", "documented": info["documented"] if info else False,
                     "tags": info["tags"] if info else "", "uses": [{k: v for k, v in u.items() if k not in ("pcall", "report")} for u in uses]})
    return rows


def sort_rows(rows) -> list:
    """Likely real problems first: missing and unguarded, most calls first; found names last."""
    def key(r):
        unguarded = sum(1 for u in r["uses"] if u["call"] and not u["guarded"])
        return (STATUS_ORDER.index(r["status"]), -unguarded, r["group"], r["name"])
    return sorted(rows, key=key)


def markdown(rows: list, meta: dict, addon: str = "the addon", intro: str = "") -> str:
    """The report: counts, then missing names (problems first), then everything found. `intro` is a reviewer's text placed first."""
    titles = {"missing": "Missing, called without a guard (likely real problems)",
              "missing_partly_guarded": "Missing, some calls guarded and some not",
              "missing_guarded": "Missing, but guarded (or only mentioned, not called)", "found": "Found in the catalog"}
    lines = [f"# API use of {addon} against the Forever catalog", "",
             f"Catalog: UI source build {meta.get('ui_build')}, name lists build {meta.get('lists_build')}. "
             "Heuristic scan of Lua text: a guard is an `if`/`and`/`pcall` mention of the same name within twelve lines before the call.", ""]
    if intro.strip():
        lines += [intro.strip(), ""]
    for status in STATUS_ORDER:
        group = [r for r in rows if r["status"] == status]
        lines += [f"## {titles[status]}: {len(group)}", ""]
        lines += [_row_text(r) for r in group] or ["none"]
        lines.append("")
    return "\n".join(lines)


def _row_text(r: dict) -> str:
    first = r["uses"][0]
    calls = sum(1 for u in r["uses"] if u["call"])
    unguarded = [u for u in r["uses"] if u["call"] and not u["guarded"]]
    where = f"{first['file']}:{first['line']}" if r["status"] == "found" or not unguarded else f"{unguarded[0]['file']}:{unguarded[0]['line']}"
    note = f" [{r['tags']}]" if r["tags"] else ""
    note += "" if r["status"] != "found" or r["documented"] or r["group"] != "function" else " (listed, no documentation)"
    return f"- `{r['name']}` ({r['group']}) x{len(r['uses'])}, {calls} call(s), e.g. {where}{note}"
