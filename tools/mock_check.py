#!/usr/bin/env python3
"""Game functions that addon tests fake although Forever does not have them. Quiet when clean; exit 1 for a NEW one.

    python tools/mock_check.py                    every tests/addon/*.py
    python tools/mock_check.py tests/addon/gear_sim.py ...    only these tests
    python tools/mock_check.py --update-baseline  accept today's as known (tools/mock_baseline.json)
    python tools/mock_check.py --all              also show the known ones

Why: GetTalentTabInfo does not exist on Forever, the addon guarded it (so lint was quiet) and a test faked it (so the
test passed), while every fight log in the game said "?". A new test uses tests/addon/forever_mock.py, which refuses
such a name at once; this check covers the older tests with hand-written fakes.
Reads text, not types: it looks at `Name = function`, `function Name(` and `C_X = { Name = function` outside other code.
"""
import argparse
import ast
import json
import re
import sqlite3
import sys
import warnings
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "tests" / "addon")]
from apidb import addoncheck  # noqa: E402
import lint  # noqa: E402

SIMS = ROOT / "tests" / "addon"
BASELINE = Path(__file__).resolve().parent / "mock_baseline.json"
LIVE_ONLY = {"GetActionText", "IsPlayerSpell", "IsSpellKnown"}  # not in the catalog, seen in the real client by ForeverProbe
TOKEN = re.compile(r"(?P<fn>\bfunction\s+(?P<a>[A-Za-z_][\w.]*)\s*\()|(?P<set>(?<![\w.:])(?P<b>[A-Za-z_][\w.]*)\s*=\s*(?P<what>function\b|\{))"
                   r"|(?P<word>\b(?:function|do|then|repeat|end|until|elseif)\b)|(?P<brace>[{}])")


def fakes(code):
    """Names of the global functions and C_X.Name functions this Lua text defines at its top level."""
    local = {w for m in re.finditer(r"\blocal\s+(?:function\s+)?([\w\s,]+)", code) for w in re.split(r"[\s,]+", m.group(1)) if w}
    stack, out = [], []

    def add(name):
        if all(s.startswith("C_") for s in stack) and len(stack) < 2 and name.split(".")[0] not in local:
            out.append(".".join([*stack, name]))
    for m in TOKEN.finditer(code):
        if m.group("fn"):
            add(m.group("a"))
            stack.append("()")
        elif m.group("set"):
            if m.group("what") == "function":
                add(m.group("b"))
                stack.append("()")
            else:
                stack.append(m.group("b") if not stack else "{}")
        elif m.group("word"):
            word = m.group("word")
            if word in ("function", "do", "then", "repeat"):
                stack.append("()")
            elif stack:  # end, until; elseif closes its `then`, and the next `then` opens again
                stack.pop()
        elif m.group("brace") == "{":
            stack.append("{}")
        elif stack:
            stack.pop()
    return out


def lua_texts(path):
    """The strings of a Python test that look like Lua."""
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")  # odd escapes in a test's strings are that test's business
        tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str) and "function" in node.value and "end" in node.value:
            yield node.lineno, node.value


def known_names():
    db = lint.DEV / "apidb.sqlite"
    if not db.exists():
        return None
    con = sqlite3.connect(db)
    return {r[0] for r in con.execute("select full_name from entries where kind in ('function', 'ui_function')")} | LIVE_ONLY


def invented(files, known):
    """{"test.py|Name": line} for every fake that Forever does not have."""
    out = {}
    other = set(lint.load_settings().get("third_party_globals", []))
    for f in files:
        for line, text in lua_texts(f):
            code = "\n".join(c for _, c, _ in addoncheck.clean_lines(text))
            for name in fakes(code):
                root = name.split(".")[0]
                game_like = root.startswith("C_") or ("." not in name and re.match(r"[A-Z][a-z]", name))  # CAPS and tables: the test's own
                if game_like and name not in known and root not in other and not root.startswith("DufforthTweaksHelper"):
                    out.setdefault(f"{Path(f).name}|{name}", line)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("files", nargs="*")
    ap.add_argument("--baseline", default=str(BASELINE))
    ap.add_argument("--update-baseline", action="store_true")
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args(argv)
    known = known_names()
    if known is None:
        print(f"mock_check: skipped, {lint.DEV / 'apidb.sqlite'} is missing")
        return 0
    found = invented(a.files or sorted(SIMS.glob("*.py")), known)
    base = Path(a.baseline)
    if a.update_baseline:
        if a.files:
            sys.exit("mock_check: --update-baseline needs every test (run without file names)")
        base.write_text(json.dumps(sorted(found), indent=0), encoding="utf-8")
        print(f"mock_check: baseline written, {len(found)} known fake(s)")
        return 0
    old = set(json.loads(base.read_text(encoding="utf-8"))) if base.exists() and not a.all else set()
    new = {k: n for k, n in found.items() if k not in old}
    for k, n in new.items():
        test, name = k.split("|")
        print(f"{test}: [mock] {name}: the test fakes a function Forever does not have (text starting at line {n})")
    return 1 if new else 0


if __name__ == "__main__":
    sys.exit(main())
