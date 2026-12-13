"""Find the line of each entry in a source file without running it (the Lua evaluator gives no line numbers)."""
import re

_NAME = re.compile(r'^\s*Name = "([^"]+)",?\s*(?:Type = "([^"]+)")?')
_TYPE = re.compile(r'^\s*Type = "([^"]+)"')
_QUOTED = re.compile(r'^\s*(?:_G)?\[?"([^"]+)"\]?')
_TOP = re.compile(r"^\t(\w+) = \{")
_GLOBAL = re.compile(r"^(\w+) = ")
_MEMBER = re.compile(r"^\t\t(\w+) = ")


def doc_index(text: str) -> dict:
    """{(type, name): line} for every `Name = "X", Type = "T"` entry of a documentation file; first one wins."""
    lines = text.splitlines()
    index = {}
    for i, line in enumerate(lines):
        m = _NAME.match(line)
        if not m:
            continue
        kind = m.group(2)
        if kind is None:
            for nxt in lines[i + 1:i + 3]:
                t = _TYPE.match(nxt)
                if t:
                    kind = t.group(1)
                    break
        index.setdefault((kind, m.group(1)), i + 1)
        index.setdefault((None, m.group(1)), i + 1)
    return index


def list_index(text: str) -> dict:
    """{(group, name): line} for list files: `group` is the table the entry sits in ('' when the file is one flat list)."""
    index, top = {}, ""
    for i, line in enumerate(text.splitlines(), 1):
        m = _TOP.match(line)
        if m:
            top = m.group(1)
            index.setdefault((None, top), i)
            continue
        g = _GLOBAL.match(line)
        if g:
            index.setdefault((None, g.group(1)), i)
            continue
        member = _MEMBER.match(line)
        if member:
            index.setdefault((top, member.group(1)), i)
            continue
        q = _QUOTED.match(line)
        if q:
            index.setdefault((top, q.group(1)), i)
            index.setdefault((None, q.group(1)), i)
    return index


def lookup(index: dict, group, name: str) -> int:
    return index.get((group, name)) or index.get((None, name)) or 0
