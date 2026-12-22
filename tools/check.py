#!/usr/bin/env python3
"""Run the tests for what you changed, and print only a summary and the failures (user, 2026-11-13: save tokens).

    python tools/check.py            tests for files changed since the last commit (git)
    python tools/check.py guide gear tests whose names contain these words
    python tools/check.py addon/DufforthTweaksHelper/Money.lua   tests for the files you edited (use this while
                                     much work is uncommitted: git diff would select nearly every test)
    python tools/check.py all        every test (only before pushing; takes 10+ minutes)
    -v                               also list the passing files

Prints only failing files (plus up to 8 failing lines each) and a summary; exit code 1 on any failure.
Two quick gates run first, on the edited files only (on everything with `all`; not with test-name words):
  lint        tools/lint.py on edited .lua files of the addon and of addon-dev/Template (3 s a file, 25 s all)
  mock_check  tools/mock_check.py on edited tests: no faked game function that Forever lacks (under 1 s)
Each prints its findings, or one line saying it was skipped (no ~/wow-forever-dev); a skip never fails.
Missing test libraries (lupa, pandas, beautifulsoup4) are installed with pip first.
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SIMS = ROOT / "tests" / "addon"
UNIT = ROOT / "tests"

# Changed file (or folder prefix) -> test files to run. Addon files without a match run the full-load test.
MAP = {
    "addon/DufforthTweaksHelper/Guide": ["guide_sim", "flight_sim", "guide_box_sim", "rxp_sim", "rxp_parity_sim", "rxp_same_view_sim", "guide_find_sim", "guide_find_ui_sim", "guide_find_layout_sim", "alloc_sim"], "tests/addon/alloc": ["alloc_sim"], "catalog/rxp_": ["rxp_sim", "rxp_parity_sim", "rxp_same_view_sim", "test_rxp_steps", "test_route_from_rxp"], "addon/DufforthTweaksHelper/Cooldowns": ["rested_sim", "menu_sim", "locale_sim", "full_load_sim"], "addon/DufforthTweaksHelper/Auctions": ["rested_sim", "menu_sim", "locale_sim", "full_load_sim"], "addon/DufforthTweaksHelper/Rested": ["rested_sim", "guide_sim", "locale_sim"], "addon/DufforthTweaksHelper/QuestAuto": ["quest_auto_sim"],
    "addon/DufforthTweaksHelper/Warrior": ["warrior_sim", "warrior_fight_sim", "warrior_arms_sim", "druid_sim", "druid_fight_sim", "hunter_sim"],
    "addon/DufforthTweaksHelper/Druid": ["druid_sim", "druid_fight_sim", "druid_balance_sim", "full_load_sim", "locale_sim"],
    "addon/DufforthTweaksHelper/FightStore": ["fight_store_sim", "test_sv_thaw", "full_load_sim"], "tools/sv_thaw": ["test_sv_thaw"], "tools/build_addon_guide": ["test_guide_lazy"], "tests/test_guide_lazy": ["test_guide_lazy"], "tests/addon/fight_store": ["fight_store_sim"], "tests/test_sv_thaw": ["test_sv_thaw"],
    "addon/DufforthTweaksHelper/Paladin": ["paladin_sim", "full_load_sim", "menu_sim"],
    "tools/analyze_paladin": ["paladin_sim"],
    "addon/DufforthTweaksHelper/Shaman": ["shaman_sim", "full_load_sim", "menu_sim"],
    "tools/analyze_shaman": ["shaman_sim"],
    "addon/DufforthTweaksHelper/ClassButton": ["class_button_sim", "full_load_sim", "menu_sim", "locale_sim"], "addon/DufforthTweaksHelper/Rogue": ["class_button_sim", "full_load_sim", "menu_sim", "locale_sim"],
    "addon/DufforthTweaksHelper/Priest": ["class_button_sim", "full_load_sim", "menu_sim", "locale_sim"], "addon/DufforthTweaksHelper/Warlock": ["class_button_sim", "full_load_sim", "menu_sim", "locale_sim"], "tests/addon/class_button": ["class_button_sim"],
    "addon/DufforthTweaksHelper/Gameplay": ["gameplay_sim", "gameplay_advisor_sim", "full_load_sim", "locale_sim"],
    "tools/gameplay_report": ["gameplay_advisor_sim"],
    "addon/DufforthTweaksHelper/Hunter": ["hunter_sim", "full_load_sim", "menu_sim"],
    "addon/DufforthTweaksHelper/LevelLog": ["levellog_sim", "full_load_sim", "menu_sim"],
    "tools/analyze_leveling_log": ["test_analyze_leveling"], "tests/data/leveling_saved": ["test_analyze_leveling"],
    "addon/DufforthTweaksHelper/Pet": ["pets_sim", "full_load_sim", "menu_sim"],
    "addon/DufforthTweaksHelper/Mining": ["mining_sim", "full_load_sim", "menu_sim", "locale_sim"], "tools/mining_value": ["test_mining_value", "mining_sim", "test_tools"], "addon/MiningData": ["mining_sim", "full_load_sim", "locale_sim", "test_tools"],
    "addon/DufforthTweaksHelper/Money": ["money_sim", "full_load_sim", "menu_sim"], "tools/money_finder": ["test_money_finder", "money_sim"],
    "tools/build_addon_money": ["test_money_finder", "money_sim"], "catalog/build_pets": ["test_build_pets"],
    "addon/DufforthTweaksHelper/Consumables": ["consumables_sim"], "addon/DufforthTweaksHelper/Gear": ["gear_sim", "quest_auto_sim", "full_load_sim", "locale_sim"], "addon/DufforthTweaksHelper/GearSpec": ["gear_sim", "druid_balance_sim", "class_button_sim", "quest_auto_sim", "full_load_sim", "locale_sim"],
    "addon/DufforthTweaksHelper/Zone": ["zone_sim"], "addon/DufforthTweaksHelper/Grind": ["grind_sim", "gear_sim", "druid_balance_sim"], "addon/DufforthTweaksHelper/Fishing": ["fishing_sim"], "catalog/build_fishing": ["fishing_sim"],
    "catalog/build_grind": ["test_grind"], "addon/DufforthTweaksHelper/Leveling": ["leveling_sim", "buy_sim"], "catalog/build_enchants": ["test_leveling", "leveling_sim"], "catalog/enchants": ["test_leveling", "leveling_sim"],
    "addon/DufforthTweaksHelper/Craft": ["crafting_sim", "crafting_alts_sim"], "addon/DufforthTweaksHelper/Disenchant": ["de_sim"],
    "addon/DufforthTweaksHelper/AutoDisenchant": ["de_sim", "autode_list_sim", "menu_sim", "full_load_sim"],
    "addon/DufforthTweaksHelper/Menu": ["menu_sim", "settings_sim", "locale_sim", "full_load_sim"], "addon/DufforthTweaksHelper/Settings": ["settings_sim", "menu_sim", "guide_box_sim", "locale_sim"], "addon/DufforthTweaksHelper/Locale": ["locale_sim", "full_load_sim"], "addon/DufforthTweaksHelper/Core": ["menu_sim", "full_load_sim"],
    "addon/DufforthTweaksHelper/DufforthTweaksHelper.toc": ["full_load_sim"],
    "addon/DufforthTweaksHelper/OneButton": ["generic_button_sim", "class_button_sim", "spell_values_sim", "warrior_sim", "druid_sim", "hunter_sim", "paladin_sim", "shaman_sim", "settings_sim", "full_load_sim"],
    "addon/DufforthTweaksHelper/Spell": ["spell_values_sim", "secret_combat_sim", "full_load_sim", "locale_sim"], "tests/addon/secret_combat": ["secret_combat_sim"],
    "addon/DufforthTweaksHelper/HealthHint": ["health_hint_sim", "spell_values_sim", "full_load_sim", "locale_sim"], "tests/addon/health_hint": ["health_hint_sim"], "addon/DufforthTweaksHelper/ActionBarValues": ["spell_values_sim", "full_load_sim"], "tests/addon/spell_values": ["spell_values_sim"], "tests/addon/generic_button": ["generic_button_sim"],
    "catalog/route_questie": ["test_route_questie"], "catalog/route_forever": ["test_route_forever", "test_route_questie"],
    "tools/extract_questie": ["test_route_questie"],
    "catalog/route_data": ["test_route_data"], "catalog/route_planner": ["test_route_planner"],
    "catalog/route_travel": ["test_route_travel"], "catalog/route_guides": ["test_route_guides"],
    "catalog/route_model": ["test_route_data", "test_route_planner"], "catalog/build_route": ["test_route_travel", "test_route_guides"],
    "catalog/build_farm": ["test_farm", "test_route_data"], "tools/": ["test_tools"],
    "tools/lint": ["test_lint", "test_lint_taint", "test_gates_red"], "tests/lint_faults": ["test_lint"], "tools/mock_check": ["test_gates_red", "template_sim"],
    "addon-dev/Template": ["template_sim"], "tests/addon/forever_mock": ["template_sim"],
    "tools/meta": ["test_meta", "test_meta_aotc", "test_meta_tuning", "test_meta_demand", "test_meta_report", "test_meta_notes", "test_meta_warcraftlogs"], "tests/data/meta": ["test_meta", "test_meta_aotc"],
    "tools/meta/fetch_forum": ["test_meta_tuning"], "tools/meta/parse_forum": ["test_meta_tuning"], "tools/meta/tuning": ["test_meta_tuning"], "tests/test_meta_tuning": ["test_meta_tuning"], "tests/data/meta/forum": ["test_meta_tuning"],
}
# Addon folders the lint gate checks, each against its own baseline ("none": every problem is new).
LINT_ADDONS = {"addon/DufforthTweaksHelper/": None, "addon-dev/Template/": "none"}


def all_tests():
    return sorted(p.stem for p in SIMS.glob("*_sim.py")) + sorted(p.stem for p in UNIT.glob("test_*.py"))


def targets(changed):
    """Test names for changed paths (repo-relative, forward slashes)."""
    out = []
    for path in changed:
        # Every addon or layout-mock change also runs the layout check (nothing overlaps or leaves its box).
        if path.startswith(("addon/DufforthTweaksHelper/", "tests/addon/layout_", "tests/addon/forever_mock")) and "layout_sim" not in out:
            out.append("layout_sim")
        if path.startswith("tests/addon/") and path.endswith("_sim.py") or path.startswith("tests/test_") and path.endswith(".py"):
            hits = [Path(path).stem]
        else:
            hits = [t for prefix, tests in MAP.items() if path.startswith(prefix) for t in tests]
            if not hits and path.startswith("addon/"):
                hits = ["full_load_sim"]
        out += [h for h in hits if h not in out]
    return out


def changed_files():
    run = lambda *a: subprocess.run(["git", *a], cwd=ROOT, capture_output=True, text=True).stdout.split()
    return sorted(set(run("diff", "--name-only", "HEAD") + run("ls-files", "--others", "--exclude-standard")))


def pick(args):
    """Test names for arguments: file paths (contain a slash or a file extension) map through MAP, words match names."""
    paths = [a.replace("\\", "/") for a in args if "/" in a or "\\" in a or Path(a).suffix]
    words = [a for a in args if not ("/" in a or "\\" in a or Path(a).suffix)]
    out = targets(paths)
    out += [t for t in all_tests() if any(w in t for w in words) and t not in out]
    return out


def gates(args, changed):
    """[(gate, exit code, printed text)] for the lint and mock gates. `changed`: repo-relative paths, or None for all."""
    out = []
    for folder, baseline in LINT_ADDONS.items():
        if changed is None:
            files = []  # the whole addon
        else:
            files = [f for f in changed if f.startswith(folder) and f.endswith(".lua") and (ROOT / f).exists()]
            if not files:
                continue
        extra = ["--addon", str(ROOT / folder)] + (["--baseline", baseline] if baseline else [])
        out.append(("lint " + folder.rstrip("/"), *_tool("lint.py", extra + [str(ROOT / f) for f in files])))
    sims = None if changed is None else [f for f in changed if f.startswith("tests/addon/") and f.endswith(".py") and (ROOT / f).exists()]
    if sims is None or sims:
        out.append(("mock_check", *_tool("mock_check.py", [str(ROOT / f) for f in sims or []])))
    return out


def _tool(script, argv):
    p = subprocess.run([sys.executable, str(ROOT / "tools" / script), *argv], cwd=ROOT, capture_output=True, text=True,
                       encoding="utf-8", errors="replace", env={**__import__("os").environ, "PYTHONIOENCODING": "utf-8"})
    return p.returncode, (p.stdout + p.stderr).strip()


def report(results, verbose=False):
    """Lines to print for [(name, ok, failing lines)]: failures only unless verbose, then the summary."""
    lines = []
    for name, ok, bad in results:
        if ok:
            if verbose:
                lines.append("ok   " + name)
            continue
        lines.append("FAIL " + name)
        lines += ["     " + l[:200] for l in bad[:8]]
    passed = sum(1 for _, ok, _ in results if ok)
    lines.append(f"{passed}/{len(results)} test files passed")
    return lines


def ensure_libs():
    libs = {"lupa": "lupa", "pandas": "pandas", "bs4": "beautifulsoup4"}  # import name: package; keep update.yml the same
    missing = [libs[m] for m in libs if subprocess.run([sys.executable, "-c", f"import {m}"], capture_output=True).returncode]
    if missing:
        print("installing " + ", ".join(missing))
        subprocess.run([sys.executable, "-m", "pip", "install", "--quiet", *missing], check=True)


def run(name):
    """(ok, failing lines) for one test file."""
    if name.endswith("_sim"):
        cmd = [sys.executable, str(SIMS / f"{name}.py")]
    else:
        cmd = [sys.executable, "-m", "unittest", "-q", f"tests.{name}"]
    p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
                       env={**__import__("os").environ, "PYTHONIOENCODING": "utf-8"})
    text = p.stdout + p.stderr
    bad = [l for l in text.splitlines() if l.startswith(("FAIL", "ERROR")) or "Error:" in l or l.startswith("Traceback")]
    return p.returncode == 0 and not any(l.startswith("FAIL") for l in text.splitlines()), bad


def main(args):
    verbose = "-v" in args
    args = [a for a in args if a != "-v"]
    ensure_libs()
    paths = [a.replace("\\", "/") for a in args if "/" in a or "\\" in a or Path(a).suffix]
    if args == ["all"]:
        names, checked = all_tests(), gates(args, None)
    elif args:
        names, checked = pick(args), gates(args, [_relative(p) for p in paths])
    else:
        changed = changed_files()
        names, checked = targets(changed), gates(args, changed)
    for gate, code, text in checked:
        if text:
            print(("FAIL " if code else "") + text)
    if not names:
        print("no changed files with tests (use: python tools/check.py all)")
        return 1 if any(code for _, code, _ in checked) else 0
    results = [(name, *run(name)) for name in names]
    print("\n".join(report(results, verbose)))
    return 0 if all(ok for _, ok, _ in results) and not any(code for _, code, _ in checked) else 1


def _relative(path):
    """A path as given (absolute or relative) -> repo-relative with forward slashes."""
    p = Path(path)
    try:
        return (p if p.is_absolute() else (Path.cwd() / p)).resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return path


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
