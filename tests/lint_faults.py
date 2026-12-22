"""Seeded-fault addon for measuring code checkers: a small addon with 18 known mistakes of the kinds this project really had,
and one clean file that must stay quiet.

    python tests/lint_faults.py <folder>      write the addon into <folder> (created)
Every fault line ends with a marker comment `-- Fnn`; FAULTS maps each marker to what it is. A checker "catches" a fault when
it reports a problem on that line (or, for faults that are not one line, on the named file).
"""
import sys
from pathlib import Path

FAULTS = {
    "F01": "misspelled global (UnitNmae)",
    "F02": "API Forever does not have (GetNumTalentTabs, unguarded)",
    "F03": "leaked global (assignment without local)",
    "F04": "unused local",
    "F05": "shadowed local (same name declared twice in one scope)",
    "F06": "wrong argument count to a Forever API (C_Spell.GetSpellInfo with 3)",
    "F07": "nil-able return used directly (C_Spell.GetSpellInfo(id).name)",
    "F08": "arithmetic on a secret value (UnitHealth / UnitHealthMax)",
    "F09": "comparison on a secret value (UnitHealth < 100)",
    "F10": "upvalue used before it is defined (local function used above its definition)",
    "F11": "missing translation key (L[...] with no Spanish text)",
    "F12": "more than 200 locals in one function",
    "F13": "syntax error",
    "F14": "file missing from the .toc",
    "F15": "the game's shared popups used from addon code (taint)",
    "F16": "a field written on one of the game's frames (taint)",
    "F17": "one of the game's functions replaced (taint)",
    "F18": "a translation that takes its values in another order",
}

FILES = {}

FILES["Locale.lua"] = '''DufforthTweaksHelperLocale = DufforthTweaksHelperLocale or {}
DufforthTweaksHelperLocale.ES = DufforthTweaksHelperLocale.ES or {}
DufforthTweaksHelperL = setmetatable({}, { __index = function(_, k) return DufforthTweaksHelperLocale.ES[k] or k end })
'''
FILES["LocaleES.lua"] = '''local ES = DufforthTweaksHelperLocale.ES
ES["Hello"] = "Hola"
ES["Good bye"] = "Adios"
ES["%s has %d"] = "%d tiene %s" -- F18
'''
FILES["Clean.lua"] = '''-- A clean file: every check must stay quiet here.
local L = DufforthTweaksHelperL
local M = {}
local function Percent(a, b)
    if not b or b == 0 then return 0 end
    return a / b * 100
end
function M.Name(unit)
    local name = UnitName(unit)
    return name and L["Hello"] .. " " .. name or L["Good bye"]
end
function M.SpellName(id)
    local info = C_Spell.GetSpellInfo(id)
    if info then return info.name end
end
function M.Frame()
    local f = CreateFrame("Frame", nil, UIParent)
    f:RegisterEvent("PLAYER_LOGIN")
    return f
end
M.Percent = Percent
DufforthTweaksHelperClean = M
'''
FILES["Faults1.lua"] = '''local L = DufforthTweaksHelperL
local M = {}
function M.Misspelled()
    return UnitNmae("player") -- F01
end
function M.Talents()
    local tabs = GetNumTalentTabs() -- F02
    return tabs
end
function M.Leak()
    counter = 5 -- F03
    return 1
end
function M.Unused()
    local never = 3 -- F04
    return 1
end
function M.Shadow()
    local a = 1
    local a = 2 -- F05
    return a
end
function M.Args(id)
    return C_Spell.GetSpellInfo(id, 2, 3) -- F06
end
function M.NilReturn(id)
    return C_Spell.GetSpellInfo(id).name -- F07
end
function M.Secret()
    return UnitHealth("target") / UnitHealthMax("target") -- F08
end
function M.SecretCompare()
    if UnitHealth("target") < 100 then return true end -- F09
end
local function First()
    return Second() -- F10
end
local function Second() return 1 end
function M.Text()
    return L["This text has no Spanish"] -- F11
end
M.First = First
DufforthTweaksHelperFaults1 = M
'''
FILES["Faults2.lua"] = "local M = {}\nfunction M.Many()\n" + "".join(f"    local v{i} = {i}\n" for i in range(1, 202)) + "    return v1 -- F12\nend\nDufforthTweaksHelperFaults2 = M\n"
FILES["Faults3.lua"] = '''local M = {}
function M.Broken()
    local x = = 5 -- F13
    return x
end
'''
FILES["Faults4.lua"] = '''local M = {}
function M.Ask()
    StaticPopup_Show("DTH_FAULT") -- F15
end
function M.Page()
    MerchantFrame.page = 2 -- F16
end
function M.Replace()
    _G.MerchantFrame_Update = M.Page -- F17
end
DufforthTweaksHelperFaults4 = M
'''
FILES["Orphan.lua"] = '''-- F14: this file is not in the .toc
DufforthTweaksHelperOrphan = { ok = true }
'''
TOC = "## Interface: 16001\n## Title: Fault Addon\n## SavedVariables: DufforthTweaksHelperFaultDB\n\nLocale.lua\nLocaleES.lua\nClean.lua\nFaults1.lua\nFaults2.lua\nFaults3.lua\nFaults4.lua\n"


def build(folder) -> Path:
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    for name, text in FILES.items():
        (folder / name).write_text(text, encoding="utf-8")
    (folder / "FaultAddon.toc").write_text(TOC, encoding="utf-8")
    return folder


def fault_lines(folder):
    """{fault id: (file name, line number)} read from the markers."""
    out = {}
    for name in FILES:
        for n, line in enumerate((Path(folder) / name).read_text(encoding="utf-8").splitlines(), 1):
            for fid in FAULTS:
                if line.rstrip().endswith("-- " + fid) or line.startswith("-- " + fid):
                    out[fid] = (name, n)
    return out


if __name__ == "__main__":
    print(build(sys.argv[1]))
