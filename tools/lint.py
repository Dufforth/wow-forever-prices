#!/usr/bin/env python3
"""Code checks for the addon: prints only NEW problems (not in tools/lint_baseline.json); prints nothing when clean.

    python tools/lint.py                      whole addon
    python tools/lint.py addon/DufforthTweaksHelper/Zone.lua ...    only these files (faster)
    python tools/lint.py --update-baseline    accept today's problems as known (review the diff of lint_baseline.json first)
    python tools/lint.py --all                also show known problems;  -v  say what ran
    python tools/lint.py --unused             functions nothing in the addon uses: a list to review, never a failure

Checks (all use the Forever catalog, never retail lists):
  syntax      Lua 5.1 compile: syntax errors, more than 200 locals, more than 60 upvalues (real Lua 5.1 via lupa)
  toc         .lua files missing from the .toc, .toc lines with no file
  locale      L["text"] with no Spanish text in LocaleES.lua
  api         calls to functions or events Forever does not have, not guarded by an `if X then` / pcall (catalog + guard scan)
  nilable     a call that may return nothing, indexed directly:  C_Spell.GetSpellInfo(id).name
  secret      arithmetic or ordering (+ - * / < >) on a value a secret-returning function gave, without issecretvalue
  taint       code that makes the game block the addon later: shared popups, opening bags, writes into the game's frames
  format      a Spanish text whose %s / %d differ in kind or order from the English one
  luals       Lua language server: misspelled and leaked globals, unused/shadowed locals, wrong argument count, nil use
Needs ~/wow-forever-dev (or $WOWF_DEV): tools/ (language server), lint/ (made by tools/lint_gen.py), apidb.sqlite.
When that folder is missing the checks that need it are skipped with one line, and the rest still run. Exit 1 only for new problems.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_ADDON = ROOT / "addon" / "DufforthTweaksHelper"
BASELINE = Path(__file__).resolve().parent / "lint_baseline.json"
DEV = Path(os.environ.get("WOWF_DEV") or Path.home() / "wow-forever-dev")
BIG_FILE = 100_000  # generated data files (*Data.lua, LocaleES.lua, big tables) are not analysed by the language server
sys.path.insert(0, str(Path(__file__).resolve().parent))
import lint_taint  # noqa: E402

LUALS_KEEP = {"undefined-global", "lowercase-global", "unused-local", "redefined-local", "missing-parameter", "redundant-parameter",
              "param-type-mismatch", "local-limit", "miss-exp", "unknown-symbol", "exp-in-action", "unbalanced-assignments",
              "undefined-field-forever"}
SECRET_OPS = r"(?:\+|-|\*|/|%|<=|>=|<|>)"


def find(file, line, check, message, text=""):
    return (str(file), int(line), check, message, text.strip())


def read(path):
    return Path(path).read_text(encoding="utf-8", errors="replace")


# ---------------------------------------------------------------- checks that need nothing downloaded
def check_syntax(files):
    try:
        import lupa.lua51 as lupa
    except ImportError:
        return [], "syntax check skipped: lupa is not installed"
    lua = lupa.LuaRuntime()
    compile_ = lua.eval("loadstring")
    out = []
    for f in files:
        res = compile_(read(f), "@" + Path(f).name)
        err = res[1] if isinstance(res, tuple) else None
        if err:
            m = re.match(r"^.*?:(\d+): (.*)$", str(err))
            at = int(m.group(1)) if m else 1
            out.append(find(f, at, "syntax", m.group(2) if m else str(err), _line(f, at)))
    return out, None


def check_toc(addon, files):
    toc = next(iter(sorted(Path(addon).glob("*.toc"))), None)
    if not toc:
        return [], None
    listed = [l.strip().replace("\\", "/") for l in read(toc).splitlines() if l.strip() and not l.startswith("#")]
    out = []
    names = {Path(f).name for f in files}
    for p in sorted(Path(addon).glob("*.lua")):
        if p.name not in listed and (p.name in names or not files):
            out.append(find(p, 1, "toc", f"{p.name} is not listed in {toc.name}, so the game never loads it"))
    if not files:
        for name in listed:
            if name.endswith(".lua") and not (Path(addon) / name).exists():
                out.append(find(toc, 1, "toc", f"{name} is listed but the file does not exist"))
    return out, None


def check_locale(addon, files):
    es_file = Path(addon) / "LocaleES.lua"
    if not es_file.exists():
        return [], None
    es = set(re.findall(r'^ES\["((?:[^"\\]|\\.)*)"\]\s*=', read(es_file), re.M))
    out = []
    for f in files:
        if Path(f).name.startswith("Locale"):
            continue
        for n, line in enumerate(read(f).splitlines(), 1):
            for key in re.findall(r'\bL\["((?:[^"\\\n]|\\.)*)"\]', line):
                if key not in es:
                    out.append(find(f, n, "locale", f'no Spanish text for "{key[:60]}"', line))
    return out, None


# ---------------------------------------------------------------- checks that use the catalog
def load_names():
    p = DEV / "lint" / "forever_names.json"
    if not p.exists():
        return None
    return json.loads(p.read_text(encoding="utf-8"))


def _calls(code):
    """[(name, args text, end index)] for every `name(...)` in a code line (strings and comments already removed)."""
    out = []
    for m in re.finditer(r"(?<![\w.:])([A-Za-z_][\w]*(?:\.[A-Za-z_]\w*)*)\s*\(", code):
        depth, i = 1, m.end()
        while i < len(code) and depth:
            depth += {"(": 1, ")": -1}.get(code[i], 0)
            i += 1
        if depth == 0:
            out.append((m.group(1), code[m.end():i - 1], i, m.start()))
    return out


def check_catalog_calls(files, names):
    from apidb import addoncheck
    nilable, secret = set(names["nilable"]), set(names["secret_numbers"])
    out = []
    for f in files:
        src = read(f)
        lines = addoncheck.clean_lines(src)
        raw = src.splitlines()
        for idx, (n, code, _) in enumerate(lines):
            text = raw[n - 1] if n - 1 < len(raw) else ""
            for name, args, end, start in _calls(code):
                rest = code[end:]
                if name in nilable and re.match(r"\s*[.:\[]", rest):
                    out.append(find(f, n, "nilable", f"{name}() may return nothing but its result is indexed directly", text))
                if name in secret:
                    if re.match(r"\s*" + SECRET_OPS + r"(?!-)", rest) or re.search(SECRET_OPS + r"\s*$", code[:start]):
                        out.append(find(f, n, "secret", f"{name}() can return a secret value in combat; arithmetic or comparison on it is an error", text))
        out += _secret_locals(f, lines, raw, secret)
        out += _nilable_locals(f, lines, raw, nilable)
    return out


def _nilable_locals(f, lines, raw, nilable):
    """local x = MayReturnNothing(...); then x.field or x:Method() within 15 lines with no check of x."""
    out = []
    for i, (n, code, _) in enumerate(lines):
        m = re.match(r"\s*local\s+([A-Za-z_]\w*)\s*=\s*([A-Za-z_][\w.]*)\s*\([^()]*\)\s*$", code)
        if not (m and m.group(2) in nilable):
            continue
        var = m.group(1)
        q = re.escape(var)
        check = re.compile(rf"\bif\s+(?:not\s+)?{q}\b|\b{q}\s+(?:and|or)\b|\b(?:and|or|not)\s+{q}\b|\b{q}\s*[~=]=\s*nil|type\(\s*{q}|assert\(\s*{q}|{q}\s*=[^=]")
        for n2, c2, _ in lines[i + 1:i + 16]:
            if check.search(c2):
                break
            if re.search(rf"(?<![\w.]){q}\s*[.:\[]", c2):
                out.append(find(f, n2, "nilable", f"{var} comes from {m.group(2)}(), which may return nothing; it is used here without a check", raw[n2 - 1]))
                break
    return out


def _secret_locals(f, lines, raw, secret):
    out = []
    for i, (n, code, _) in enumerate(lines):
        m = re.match(r"\s*local\s+([A-Za-z_]\w*)\s*(?:,[\w\s,]*)?=\s*([A-Za-z_][\w.]*)\s*\(", code)
        if not (m and m.group(2) in secret):
            continue
        var = m.group(1)
        window = lines[i + 1:i + 31]
        guard = re.compile(r"issecret(?:value)?\s*\(\s*" + re.escape(var) + r"\b|canaccessvalue|pcall")
        if any(guard.search(c) for _, c, _ in lines[i:i + 31]):
            continue
        use = re.compile(r"(?<![\w.])" + re.escape(var) + r"\s*" + SECRET_OPS + r"(?!-)|" + SECRET_OPS + r"\s*" + re.escape(var) + r"(?![\w.(\[:])")
        for n2, c2, _ in window:
            if re.match(r"\s*(?:local\s+)?" + re.escape(var) + r"\s*=[^=]", c2):
                break  # reassigned
            if use.search(c2):
                out.append(find(f, n2, "secret", f"{var} comes from {m.group(2)}(), which can be secret in combat; arithmetic or comparison on it is an error", raw[n2 - 1]))
                break
    return out


def api_rows(addon, con):
    """addoncheck over the code files only (the generated data tables are skipped: they are 15 MB and hold no calls)."""
    from apidb import addoncheck
    con.row_factory = sqlite3.Row
    with tempfile.TemporaryDirectory(prefix="wowapi_") as tmp:
        for f in Path(addon).glob("*.lua"):
            if analysable(f):
                shutil.copy(f, Path(tmp) / f.name)
        return addoncheck.check(con, Path(tmp))


def analysable(f):
    return Path(f).stat().st_size < BIG_FILE and not Path(f).name.endswith("Data.lua")


def check_api(addon, files, rows):
    wanted = {Path(f).resolve() for f in files}
    out = []
    for r in rows:
        if r["status"] in ("found", "missing_guarded"):
            continue
        for u in r["uses"]:
            p = (Path(addon) / u["file"]).resolve()
            if p in wanted and u["call"] and not u["guarded"]:
                kind = {"function": "function", "event": "event", "enum": "enum"}[r["group"]]
                out.append(find(p, u["line"], "api", f"{r['name']}: Forever has no such {kind}, and the call is not guarded", _line(p, u["line"])))
    return out


def _line(path, n):
    try:
        return read(path).splitlines()[n - 1]
    except (IndexError, OSError):
        return ""


# ---------------------------------------------------------------- the language server
def own_globals(addon):
    names = set(load_settings().get("third_party_globals", []))
    for p in Path(addon).glob("*.lua"):
        text = read(p)
        for m in re.finditer(r"^(?:function\s+([A-Za-z_]\w*)\b|([A-Za-z_]\w*)\s*=[^=])", text, re.M):
            names.add(m.group(1) or m.group(2))
        names.update(re.findall(r'\b_G(?:\.|\[")([A-Za-z_]\w*)"?\]?\s*=[^=]', text))
        names.update(re.findall(r"\b(DufforthTweaksHelper\w*)\s*=[^=]", text))
        names.update(re.findall(r'CreateFrame\(\s*"[^"]+"\s*,\s*"([A-Za-z_]\w*)"', text))  # a named frame is a global
    return names


def load_settings():
    p = Path(__file__).resolve().parent / "lint_settings.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}


def guarded_mention(name, code_lines, n):
    """A guard for a name the catalog lacks: `X or Y`, `if X then`, pcall(X, ...), or a bare mention in the 12 lines before."""
    here = code_lines.get(n, "")
    q = re.escape(name)
    if re.search(rf"\b(?:or|and|if|elseif|not)\s+\(?{q}\b(?!\s*\()|(?<![\w.]){q}\s+(?:or|and|then)\b|pcall\(\s*{q}\b|type\(\s*{q}\s*\)", here):
        return True
    return any(re.search(rf"(?<![\w.:]){q}\b(?!\s*\()", code_lines.get(k, "")) for k in range(n - 12, n))


def run_luals(addon, files, known_missing):
    exe = DEV / "tools" / "lua-language-server" / "bin" / "bin" / "lua-language-server.exe"
    cfg_src = DEV / "lint" / "luarc.json"
    if not exe.exists() or not cfg_src.exists():
        return [], f"language server skipped: {exe if not exe.exists() else cfg_src} not found"
    out = []
    with tempfile.TemporaryDirectory(prefix="wowlint_") as tmp:
        tmp = Path(tmp)
        work, log = tmp / "src", tmp / "log"
        work.mkdir()
        chosen = [Path(f) for f in files if analysable(f)]
        for f in chosen:
            shutil.copy(f, work / Path(f).name)
        cfg = json.loads(cfg_src.read_text(encoding="utf-8"))
        cfg["diagnostics"]["globals"] = sorted(set(cfg["diagnostics"]["globals"]) | own_globals(addon))
        (tmp / "luarc.json").write_text(json.dumps(cfg), encoding="utf-8")
        proc = subprocess.run([str(exe), "--check", str(work), "--configpath", str(tmp / "luarc.json"), "--checklevel", "Hint",
                               "--check_format", "json", "--logpath", str(log)], capture_output=True, text=True, timeout=600)
        report = log / "check.json"
        if not report.exists():
            return [], "language server produced no report: " + (proc.stderr or proc.stdout)[-200:]
        data = json.loads(report.read_text(encoding="utf-8"))
        by_name = {Path(f).name: Path(f) for f in chosen}
        for uri, items in (data.items() if isinstance(data, dict) else ()):  # no problem at all: the server writes a list, []
            name = Path(re.sub(r"^file:///?", "", uri)).name
            src = by_name.get(name)
            if not src:
                continue
            lines = read(src).splitlines()
            from apidb import addoncheck
            code_lines = {n: c for n, c, _ in addoncheck.clean_lines(read(src))}
            for it in items:
                code, ln = it["code"], it["range"]["start"]["line"] + 1
                if code not in LUALS_KEEP:
                    continue
                msg = it["message"].split("\n")[0]
                if code == "param-type-mismatch" and "secretvalue" not in it["message"]:
                    continue  # type guesses on our own tables are mostly wrong; only a secret flowing into a typed call is kept
                m = re.match(r"Undefined global `(.+)`", msg)
                if m:
                    after = (lines[ln - 1] if ln - 1 < len(lines) else "")[it["range"]["end"]["character"]:].lstrip()
                    reads_only = not after[:1] in ("(", ".", ":", "[", "{", '"', "'")  # reading a nil global is harmless; calling or indexing it is not
                    if reads_only or m.group(1) in known_missing or guarded_mention(m.group(1), code_lines, ln):
                        continue  # reported (guard-aware) by the api check, or guarded here
                out.append(find(src, ln, "luals/" + code, msg, lines[ln - 1] if ln - 1 < len(lines) else ""))
    return out, None


# ---------------------------------------------------------------- baseline and report
def key(f):
    return "|".join((Path(f[0]).name, f[2], f[3][:80], re.sub(r"\s+", " ", f[4])))


def load_baseline(path):
    return Counter(json.loads(path.read_text(encoding="utf-8"))) if path.exists() else Counter()


def new_only(findings, baseline):
    seen, out = Counter(), []
    for f in sorted(findings, key=lambda x: (x[0], x[1])):
        k = key(f)
        seen[k] += 1
        if seen[k] > baseline.get(k, 0):
            out.append(f)
    return out


def game_names():
    """(frame names, function names) of the game for the taint check; only the built-in frame list without the catalog."""
    if not (DEV / "apidb.sqlite").exists():
        return lint_taint.GAME_FRAMES, frozenset()
    con = sqlite3.connect(DEV / "apidb.sqlite")
    try:
        frames = {r[0] for r in con.execute("SELECT full_name FROM entries WHERE kind = 'frame'")}
        functions = {r[0] for r in con.execute("SELECT full_name FROM entries WHERE kind IN ('function', 'ui_function')")}
    finally:
        con.close()
    return lint_taint.GAME_FRAMES | frames, functions


def run(addon, files, verbose=False):
    notes, findings = [], []
    addon = Path(addon)
    whole = not files
    files = [Path(f).resolve() for f in files] or sorted(addon.glob("*.lua"))
    for found, note in (check_syntax(files), check_toc(addon, [] if whole else files), check_locale(addon, files)):
        findings += found
        notes.append(note)
    if whole or any(f.name == "LocaleES.lua" for f in files):
        findings += lint_taint.check_formats(addon)
    names = load_names()
    frames, functions = game_names()
    findings += lint_taint.check_taint([f for f in files if analysable(f)], frames, functions)
    if names is None or not (DEV / "apidb.sqlite").exists():
        notes.append(f"catalog checks skipped: {DEV} is missing (needs lint/forever_names.json and apidb.sqlite; see tools/lint_gen.py)")
        missing = set()
    else:
        con = sqlite3.connect(DEV / "apidb.sqlite")
        findings += check_catalog_calls(files, names)
        rows = api_rows(addon, con)
        findings += check_api(addon, files, rows)
        missing = {r["name"] for r in rows if r["status"] != "found"}
        con.close()
        found, note = run_luals(addon, files, missing)
        findings += found
        notes.append(note)
    if verbose:
        print(f"lint: {len(files)} file(s), {len(findings)} problem(s) before the baseline")
    return findings, [n for n in notes if n]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("files", nargs="*", help="Lua files (default: the whole addon)")
    ap.add_argument("--addon", default=str(DEFAULT_ADDON), help="addon folder (default: the repository's addon)")
    ap.add_argument("--update-baseline", action="store_true")
    ap.add_argument("--baseline", default=str(BASELINE))
    ap.add_argument("--all", action="store_true", help="also show problems already in the baseline")
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("--unused", action="store_true", help="list functions nothing in the addon uses, then stop")
    a = ap.parse_args(argv)
    if a.unused:
        for f in lint_taint.find_unused(a.addon):
            print(f"{Path(f[0]).name}:{f[1]}: [{f[2]}] {f[3]}")
        return 0
    baseline = Path(a.baseline)
    files = [f for f in a.files if f.endswith(".lua")]
    findings, notes = run(a.addon, files, a.verbose)
    for n in notes:
        print("lint: " + n)
    if a.update_baseline:
        if files:
            sys.exit("lint: --update-baseline needs the whole addon (run without file names)")
        baseline.write_text(json.dumps(dict(sorted(Counter(key(f) for f in findings).items())), indent=0, ensure_ascii=False), encoding="utf-8")
        print(f"lint: baseline written, {len(findings)} known problem(s) in {baseline}")
        return 0
    shown = findings if a.all else new_only(findings, load_baseline(baseline))
    root = Path(a.addon).resolve().parent
    for f in shown:
        try:
            rel = Path(f[0]).resolve().relative_to(root).as_posix()
        except ValueError:
            rel = f[0]
        print(f"{rel}:{f[1]}: [{f[2]}] {f[3]}")
    if shown:
        print(f"lint: {len(shown)} new problem(s). Fix them, or accept them with --update-baseline.")
    return 1 if shown else 0


if __name__ == "__main__":
    sys.exit(main())
