"""Generate the Lua language server settings for WoW Forever from the API catalog (not from retail lists).

  python tools/lint_gen.py            write <dev>/lint/{luarc.json,forever_api.lua,forever_names.json}
  python tools/lint_gen.py --stats    print counts only

<dev> is $WOWF_DEV or ~/wow-forever-dev. Re-run after a new game build and a rebuilt catalog (tools/apidb_build.py).
  forever_names.json  every global name, event, and namespace function the Forever catalog knows (used by lint.py)
  forever_api.lua     typed stubs for the 5000+ documented functions: argument count, nil-able returns, secret returns
  luarc.json          language server settings: Lua 5.1, the catalog's globals, our diagnostic levels
Catalog kinds that become globals: function, ui_function, constant, frame, mixin, string, enum, plus Lua 5.1 itself.
"""
import argparse
import json
import os
import re
import sqlite3
import sys
from pathlib import Path

DEV = Path(os.environ.get("WOWF_DEV") or Path.home() / "wow-forever-dev")
LUA51 = """assert collectgarbage dofile error getfenv getmetatable ipairs load loadfile loadstring module next pairs pcall print
rawequal rawget rawset require select setfenv setmetatable tonumber tostring type unpack xpcall _G _VERSION arg
coroutine debug io math os package string table bit jit newproxy gcinfo""".split()
# Names the game's Lua adds that the catalog may carry only as 'lua_library' entries or not at all (checked at build).
EXTRA = "bit strlen strsub strfind strlower strupper strtrim strsplit strjoin strmatch strgmatch strgsub strrep strbyte strchar strrev strlenutf8 tinsert tremove wipe tContains format date time difftime sort ceil floor abs max min mod random sqrt exp log log10 sin cos tan asin acos atan atan2 fmod frexp ldexp deg rad pow squareroot tostringall issecure issecurevariable hooksecurefunc securecall forceinsecure geterrorhandler seterrorhandler SlashCmdList SLASH_ DEFAULT_CHAT_FRAME".split()

PRIM = {"bool": "boolean", "number": "number", "luaIndex": "number", "BigUInteger": "number", "fileID": "number", "time_t": "number",
        "string": "string", "cstring": "string", "stringView": "string", "table": "table", "WOWGUID": "string"}


def _con(dev: Path):
    db = Path(os.environ.get("WOWF_API_DB") or dev / "apidb.sqlite")
    if not db.exists():
        sys.exit(f"API catalog not found at {db}. Build it with: python tools/apidb_build.py build")
    return sqlite3.connect(db)


def _lua_type(t, structs, enums):
    if t in PRIM:
        return PRIM[t]
    if t.startswith("UnitToken") or t == "uiUnit":
        return "string"
    if t in enums:
        return "number"
    if t in structs:
        return "table"
    return "any"


def _is_secret(flags):
    return any(k.startswith("Secret") and k not in ("SecretArguments", "SecretArgumentsAddAspect") for k in flags)


def _stub(name, d, structs, enums):
    flags, args, rets = d.get("flags", {}), d.get("args", []), d.get("returns", [])
    out = []
    documented = "system" in d
    if not documented:
        return [f"---@param ... any", "---@return any ...", f"function {name}(...) end"]
    names = []
    for a in args:
        nm = re.sub(r"\W", "_", a["name"] or "arg")
        if nm in ("end", "function", "local", "nil", "not", "or", "and", "then", "repeat", "until", "in", "do", "if", "else", "for", "while", "true", "false", "return", "break"):
            nm += "_"
        opt = a.get("nilable") or "Default" in (a.get("fields") or {})
        out.append(f"---@param {nm}{'?' if opt else ''} {_lua_type(a['type'], structs, enums)}")
        names.append(nm)
    nothing = flags.get("MayReturnNothing")
    secret = _is_secret(flags)
    for r in rets:
        ty = _lua_type(r["type"], structs, enums)
        if secret and ty in ("number", "string", "boolean", "any"):
            ty = f"{ty}|secretvalue" if ty != "any" else "any"
        if r.get("nilable") or nothing:
            ty += "?"
        out.append(f"---@return {ty} {re.sub(chr(92) + 'W', '_', r['name'] or 'ret')}")
    out.append(f"function {name}({', '.join(names)}) end")
    return out


def _ui_source_names(dev: Path):
    """Globals Blizzard's own Lua assigns (SOUNDKIT, GameFontNormal, RAID_CLASS_COLORS ...): the catalog lists functions only."""
    root = dev / "sources" / "wow-ui-source" / "Interface"
    names = set()
    if not root.exists():
        return names
    lua_re = re.compile(r"^([A-Za-z_]\w*)\s*=[^=]|^function ([A-Za-z_]\w*)[.:(]|^local function", re.M)
    xml_re = re.compile(r'<[A-Za-z]\w*\s[^>]*?\bname="([A-Za-z_]\w*)"')
    for path in root.rglob("*"):
        if path.suffix == ".lua":
            for m in lua_re.finditer(path.read_text(encoding="utf-8", errors="replace")):
                names.add(m.group(1) or m.group(2) or "")
        elif path.suffix == ".xml":
            names.update(xml_re.findall(path.read_text(encoding="utf-8", errors="replace")))
    names.discard("")
    return names


def generate(dev: Path = DEV, stats=False):
    con = _con(dev)
    rows = con.execute("select kind, full_name, namespace, detail from entries").fetchall()
    structs = {r[1] for r in rows if r[0] == "struct"}
    enums = {r[1].split(".", 1)[-1] for r in rows if r[0] == "enum"}
    globals_, funcs, events, namespaces = set(LUA51) | set(EXTRA), {}, set(), set()
    for kind, full, ns, detail in rows:
        top = full.split(".")[0].split(":")[0]
        if kind in ("function", "ui_function", "constant", "frame", "mixin", "string", "enum"):
            if re.fullmatch(r"[A-Za-z_]\w*", top):
                globals_.add(top)
        if kind == "event":
            events.add(full)
        if kind == "function":
            funcs[full] = json.loads(detail)
            if "." in full:
                namespaces.add(full.split(".")[0])
    globals_ |= _ui_source_names(dev)
    build = dict(con.execute("select key, value from meta where key in ('ui_build','lists_build')").fetchall())
    if stats:
        print(f"globals {len(globals_)}, functions {len(funcs)}, events {len(events)}, namespaces {len(namespaces)}", build)
        return
    out = dev / "lint"
    out.mkdir(parents=True, exist_ok=True)
    lines = ["---@meta", f"-- generated by tools/lint_gen.py from the Forever catalog {build}; do not edit",
             "---@class secretvalue", ""]
    for ns in sorted(namespaces):
        lines.append(f"{ns} = {{}}")
    for full in sorted(funcs):
        d = funcs[full]
        if d.get("lua_library"):
            continue
        if full.split(".")[0] in ("string", "table", "math", "os", "bit"):
            continue
        lines += _stub(full, d, structs, enums) + [""]
    (out / "forever_api.lua").write_text("\n".join(lines), encoding="utf-8")
    (out / "forever_names.json").write_text(json.dumps({
        "build": build, "globals": sorted(globals_), "events": sorted(events),
        "functions": sorted(funcs), "secret_numbers": sorted(n for n, d in funcs.items() if _is_secret(d.get("flags", {})) and any(r["type"] in ("number", "BigUInteger") for r in d.get("returns", []))),
        "nilable": sorted(n for n, d in funcs.items() if d.get("flags", {}).get("MayReturnNothing") or (d.get("returns") and d["returns"][0].get("nilable")))}, indent=0), encoding="utf-8")
    sev = {"undefined-global": "Error", "lowercase-global": "Warning", "unused-local": "Warning", "redefined-local": "Warning",
           "missing-parameter": "Warning", "redundant-parameter": "Warning", "need-check-nil": "Warning", "undefined-field": "Warning",
           "param-type-mismatch": "Warning", "unknown-operator": "Warning", "cast-local-type": "None", "assign-type-mismatch": "None",
           "duplicate-set-field": "None", "inject-field": "None", "undefined-doc-name": "None", "incomplete-signature-doc": "None",
           "missing-fields": "None", "return-type-mismatch": "None", "count-down-loop": "None", "lowercase-global-x": "None"}
    sev.pop("lowercase-global-x")
    cfg = {"runtime": {"version": "Lua 5.1", "nonstandardSymbol": []}, "workspace": {"library": [str(out / "forever_api.lua")], "checkThirdParty": False},
           "diagnostics": {"globals": sorted(globals_), "severity": sev, "disable": ["lowercase-global"] if False else []},
           "completion": {"enable": False}, "hint": {"enable": False}, "telemetry": {"enable": False}}
    (out / "luarc.json").write_text(json.dumps(cfg), encoding="utf-8")
    print(f"wrote {out}: globals {len(globals_)}, stubs {len(funcs)}, events {len(events)}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--dev", help="dev folder (default $WOWF_DEV or ~/wow-forever-dev)")
    a = ap.parse_args()
    generate(Path(a.dev) if a.dev else DEV, a.stats)
