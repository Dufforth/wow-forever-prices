"""Extra checks for tools/lint.py: code that makes the game block the addon later (taint), translations whose %s/%d
do not match the English text, and functions nothing uses. They read text, not types, and need no downloads; the catalog
only adds more frame and function names. What each taint pattern breaks: wow-addon-dev skill, addon-dev.md R27.
"""
import re
from collections import Counter
from pathlib import Path

from apidb import addoncheck

GAME_FRAMES = frozenset("""UIParent WorldFrame GameTooltip ItemRefTooltip ShoppingTooltip1 ShoppingTooltip2 PlayerFrame TargetFrame
Minimap WorldMapFrame MerchantFrame BankFrame MailFrame AuctionHouseFrame CharacterFrame ContainerFrameCombinedBags GameMenuFrame
QuestFrame GossipFrame ProfessionsFrame TradeSkillFrame ChatFrame1 MainMenuBar MainActionBar StaticPopup1""".split())
GAME_TABLES = r"(?:StaticPopupDialogs|UIPanelWindows)"
_OPEN_BAGS = r"(?:OpenAllBags|ToggleAllBags|OpenBag|ToggleBag|OpenBackpack|ToggleBackpack)"
_NOT_MEMBER = r"(?<![\w.:])"
_CALLS = (
    (re.compile(_NOT_MEMBER + GAME_TABLES + r"\s*[.\[][^=]*=(?!=)"), "writes into a table the game's own windows read; use an own frame"),
    (re.compile(_NOT_MEMBER + r"StaticPopup_Show\w*\s*\("), "uses the game's shared popups, which can block its own questions; use an own frame"),
    (re.compile(_NOT_MEMBER + r"HelpTip:Show\s*\("), "uses the game's shared tip boxes; use an own frame"),
    (re.compile(_NOT_MEMBER + _OPEN_BAGS + r"\s*\("), "opens the bags from addon code; using an item on another is then blocked"),
    (re.compile(_NOT_MEMBER + r"RegisterGameMenuEscHandler\s*\("), "puts addon code in the game's Escape list; use UISpecialFrames"),
)
_EVENT_CALL = re.compile(r"Register\w*Event")
_SPEC = re.compile(r"%(?:(%)|(?:(\d+)\$)?[-+#0]*\d*(?:\.\d+)?([cdeEfgGiouqsxX]))")
_ES_LINE = re.compile(r'^ES\["((?:[^"\\]|\\.)*)"\]\s*=\s*"((?:[^"\\]|\\.)*)"')
_KIND = {**dict.fromkeys("diouxXc", "whole number"), **dict.fromkeys("eEfgG", "number"), **dict.fromkeys("sq", "text")}


def _finding(file, line, check, message, text):
    return (str(file), line, check, message, text.strip())


def _locals(lines):
    """Names a file declares as local: they are its own, even when the game has a global of that name."""
    found = set()
    for _, code, _ in lines:
        for m in re.finditer(r"\blocal\s+(?:function\s+)?([\w\s,]+)", code):
            found.update(w for w in re.split(r"[\s,]+", m.group(1)) if w)
    return found


def _writes(code, frames, functions, own, in_table):
    """Messages for a line that changes one of the game's frames or replaces one of its functions."""
    for m in re.finditer(_NOT_MEMBER + r"([A-Za-z_]\w*)(?:\.\w+)+\s*=(?!=)", code):
        if m.group(1) in frames - own:
            yield f"writes a field on the game's {m.group(1)}; keep it in an own table instead"
    for m in re.finditer(_NOT_MEMBER + r"([A-Za-z_]\w*):SetScript\s*\(", code):
        if m.group(1) in frames - own:
            yield f"replaces a script of the game's {m.group(1)}; use HookScript"
    for m in re.finditer(r"^\s*(?:function\s+([A-Za-z_]\w*)\s*\(|_G\.([A-Za-z_]\w*)\s*=(?!=)|([A-Za-z_]\w*)\s*=(?!=))", code):
        name = m.group(1) or m.group(2) or (not in_table and m.group(3))  # `time = x` inside { } is only a table key
        if name in functions - own:
            yield f"replaces the game's function {name}; use hooksecurefunc"


def check_taint(files, frames=GAME_FRAMES, functions=frozenset()):
    out = []
    for f in files:
        src = Path(f).read_text(encoding="utf-8", errors="replace")
        raw, lines = src.splitlines(), addoncheck.clean_lines(src)
        own, depth = _locals(lines), 0
        for n, code, strings in lines:
            messages = [msg for pattern, msg in _CALLS if pattern.search(code)]
            messages += _writes(code, frames, functions, own, depth > 0)
            depth += code.count("{") - code.count("}")
            m = re.match(r"\s*_G\[\s*\"\"\s*\]\s*=(?!=)", code)
            if m and strings and strings[0] in functions:
                messages.append(f"replaces the game's function {strings[0]}; use hooksecurefunc")
            if _EVENT_CALL.search(code) and any(s.startswith("COMBAT_LOG_EVENT") for s in strings):
                messages.append("registers the combat log, which Forever closes to addons")
            out += [_finding(f, n, "taint", msg, raw[n - 1]) for msg in messages]
    return out


def format_kinds(text):
    """What a format text takes, in argument order: ['text', 'whole number']; %% takes nothing."""
    kinds, at = {}, 0
    for m in _SPEC.finditer(text):
        if m.group(1):
            continue
        at += 1
        kinds[int(m.group(2) or at)] = _KIND[m.group(3)]
    return [kinds[k] for k in sorted(kinds)]


def check_formats(addon):
    path = Path(addon) / "LocaleES.lua"
    if not path.exists():
        return []
    out = []
    for n, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        m = _ES_LINE.match(line)
        if m and format_kinds(m.group(1)) != format_kinds(m.group(2)):
            out.append(_finding(path, n, "format", f'the Spanish text takes other values or another order than "{m.group(1)[:50]}"', line))
    return out


def find_unused(addon):
    """Functions of the addon's tables whose name appears nowhere else in its code or strings. A hint to review, not a gate:
    tests, macros or other addons may still call them."""
    words, defined = Counter(), []
    for p in sorted(Path(addon).glob("*.lua")):
        if p.name.endswith("Data.lua") or p.name == "LocaleES.lua":
            continue
        src = p.read_text(encoding="utf-8", errors="replace")
        raw = src.splitlines()
        for n, code, strings in addoncheck.clean_lines(src):
            for text in (code, *strings):
                words.update(re.findall(r"[A-Za-z_]\w*", text))
            m = re.match(r"\s*(?:function\s+[\w.]+[.:](\w+)\s*\(|[\w.]+\.(\w+)\s*=\s*function\b)", code)
            if m:
                defined.append((p, n, m.group(1) or m.group(2), raw[n - 1]))
    times = Counter(name for _, _, name, _ in defined)
    return [_finding(p, n, "unused", f"{name} is not used anywhere else in the addon", text)
            for p, n, name, text in defined if words[name] <= times[name]]
