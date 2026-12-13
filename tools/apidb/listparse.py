"""Entries from the Ketho list files: names that exist in the client, with or without documentation."""
from pathlib import Path

from . import entries as E
from . import lineindex, sandbox

LOCALES = ("enUS", "esES", "esMX")


class Lists:
    """One list file: its evaluated data and where each name sits."""

    def __init__(self, root: Path, name: str, sub: str = ""):
        self.rel = f"blizzard-interface-resources/Resources/{sub}{name}"
        text = (root / sub / name).read_text(encoding="utf-8")
        self.result = sandbox.run(text, name, "data")
        self.data = self.result["ret"]
        self.index = lineindex.list_index(text)

    def line(self, group, name: str) -> int:
        return lineindex.lookup(self.index, group, name)

    def src(self, group, name: str) -> tuple:
        return (self.rel, self.line(group, name))


def _groups(data) -> list:
    """Some files return one list, others a pair of lists (main list, then a second list for a special group)."""
    return data if data and isinstance(data[0], list) else [data]


def functions(root: Path) -> list:
    """GlobalAPI.lua: the game's C functions; its second list is the Lua standard library as the game ships it."""
    lst = Lists(root, "GlobalAPI.lua")
    out = []
    for n, names in enumerate(_groups(lst.data)):
        for name in names:
            ns = name.rsplit(".", 1)[0] if "." in name else ""
            detail = {"args": [], "returns": [], "flags": {}, "doc": []}
            if n:
                detail["lua_library"] = True
            out.append(E.make("function", name, detail, namespace=ns, documented=False, src=lst.src("", name)))
    return out


def events(root: Path) -> list:
    lst = Lists(root, "Events.lua")
    return [E.make("event", ev, {"payload": [], "flags": {}, "doc": []}, namespace=system, documented=False, src=lst.src(system, ev))
            for system, names in lst.data.items() for ev in names]


def enums(root: Path) -> list:
    lst = Lists(root, "LuaEnum.lua")
    env = lst.result["env"]
    out = []
    for name, values in env.get("Enum", {}).items():
        out.append(E.make("enum", f"Enum.{name}", {"values": values, "min": None, "max": None, "doc": []}, name=name,
                          documented=False, src=lst.src(name, name), body=" ".join(values)))
    for group, values in env.get("Constants", {}).items():
        for name, value in values.items():
            out.append(E.make("constant", f"Constants.{group}.{name}", {"type": None, "value": value, "group": group}, name=name,
                              namespace=group, documented=False, src=lst.src(group, name)))
    for name, value in env.items():
        if name not in ("Enum", "Constants"):
            out.append(E.make("constant", name, {"type": None, "value": value, "group": "legacy global"}, namespace="LE",
                              documented=False, src=lst.src("", name)))
    return out


def cvars(root: Path) -> list:
    lst = Lists(root, "CVars.lua")
    keys = ("default", "category", "account", "character", "secure", "help")
    out = [E.make("cvar", name, dict(zip(keys, row)), src=lst.src("var", name), body=str(row[5])) for name, row in lst.data[0]["var"].items()]
    out += [E.make("command", name, dict(zip(("category", "help"), row)), src=lst.src("command", name), body=str(row[1]))
            for name, row in lst.data[0].get("command", {}).items()]
    return out


def templates(root: Path) -> list:
    lst = Lists(root, "Templates.lua")
    return [E.make("template", name, dict(info), src=lst.src("", name)) for name, info in lst.data.items()]


def plain(root: Path, filename: str, kind: str) -> list:
    """Flat name lists: mixins, frames and the Lua functions Blizzard's own interface code defines."""
    lst = Lists(root, filename)
    out = []
    for n, names in enumerate(_groups(lst.data)):
        out += [E.make(kind, name, {"load_on_demand": True} if n else {}, src=lst.src("", name)) for name in names]
    return out


def methods(root: Path) -> list:
    out = []
    widgets = Lists(root, "WidgetAPI.lua")
    for cls, info in widgets.data.items():
        inherits = E.as_list(info.get("inherits"))
        for m in E.as_list(info.get("methods")):
            out.append(E.make("method", f"{cls}:{m}", {"args": [], "returns": [], "flags": {}, "doc": [], "inherits": inherits},
                              name=m, namespace=cls, documented=False, src=widgets.src(cls, m)))
    objects = Lists(root, "ScriptObjectAPI.lua")
    for cls, names in objects.data.items():
        for m in E.as_list(names):
            out.append(E.make("method", f"{cls}:{m}", {"args": [], "returns": [], "flags": {}, "doc": [], "inherits": []},
                              name=m, namespace=cls, documented=False, src=objects.src(cls, m)))
    return out


def strings(root: Path) -> list:
    per = {loc: Lists(root, f"{loc}.lua", "GlobalStrings/") for loc in LOCALES}
    names = sorted(per["enUS"].result["env"])
    en = per["enUS"]
    out = []
    for name in names:
        detail = {loc[:2] if loc == "enUS" else loc: per[loc].result["env"].get(name, "") for loc in LOCALES}
        out.append(E.make("string", name, detail, src=en.src(None, name),
                          body=" ".join(str(v) for v in detail.values())))
    return out
