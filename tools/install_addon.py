#!/usr/bin/env python3
"""Copy the addon from this project into the game. The project's copy is the source of truth.

    python tools/install_addon.py "D:\\World of Warcraft\\_forever_"

Files no longer in the project are deleted from the game's copy. It also moves anyone on
an old name over (Dufforth AH Scanner, and before that TentTimer): the old folder is removed
so both don't load, and each account's saved settings are copied to the new name, newest
old name first. The old settings file stays in place, so nothing is lost.

The Mining tab's spot list (MiningData.lua) is not in git or the download: it is built here, into the game's copy,
from the Wowhead and client table files saved under %LOCALAPPDATA%\\Claude-Data\\wowhead-forever and the `data`
branch's prices. Without them the game gets the empty list and the tab says so.
"""
import contextlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ADDON = Path(__file__).resolve().parents[1] / "addon" / "DufforthTweaksHelper"
STUB = ADDON.parent / "MiningData.stub.lua"
SOURCES = Path(os.environ.get("LOCALAPPDATA") or Path.home()) / "Claude-Data" / "wowhead-forever"
PRICES = "forever.pvp.horde"  # ranks the spots; the game prices them live
NEW_VARIABLE = "DufforthTweaksHelperDB"
OLD_NAMES = [("DufforthAHScanner", "DufforthAHScannerDB"), ("TentTimer", "TentTimerDB")]  # newest first


def migrate_settings(game):
    moved = 0
    for account in (game / "WTF" / "Account").glob("*/SavedVariables"):
        new = account / f"{ADDON.name}.lua"
        if new.exists():
            continue
        for old_name, old_variable in OLD_NAMES:
            old = account / f"{old_name}.lua"
            if old.exists():
                new.write_text(old.read_text(encoding="utf-8").replace(old_variable, NEW_VARIABLE), encoding="utf-8")
                moved += 1
                break
    return moved


def mining_data(game, target, sources=None):
    """Build the spot list into the game's copy. Returns why it could not (the empty list is installed), else None."""
    sources = Path(sources or SOURCES)
    out = target / "MiningData.lua"
    try:
        if not (sources / "nodes.json").exists():
            raise FileNotFoundError(f"no saved Wowhead node data in {sources}")
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import mining_value
        shown = subprocess.run(["git", "show", f"origin/data:h{PRICES}.us.json"], cwd=ADDON.parents[1],
                               capture_output=True, check=True).stdout
        guides = game / "Interface" / "AddOns" / "RXPGuides" / "Guides" / "forever"
        with tempfile.TemporaryDirectory() as temp, contextlib.redirect_stdout(io.StringIO()):
            prices = Path(temp) / f"{PRICES}.json"
            prices.write_bytes(shown)
            mining_value.build_addon(sources / "nodes.json", sources, prices, out,
                                     guides if guides.exists() else None)
    except Exception as error:  # whatever is missing, the addon still installs
        shutil.copy(STUB, out)
        return str(error)
    return None


def install(game):
    game = Path(game)
    addons = game / "Interface" / "AddOns"
    target = addons / ADDON.name
    target.mkdir(parents=True, exist_ok=True)
    # Files removed from the project are removed from the game too, so nothing stale lingers. Subfolders
    # (Media: the guide icon) are copied too.
    wanted = {path.relative_to(ADDON) for path in ADDON.rglob("*") if path.is_file()} | {Path("MiningData.lua")}
    for path in sorted(target.rglob("*"), reverse=True):
        if path.is_file() and path.relative_to(target) not in wanted:
            path.unlink()
    for rel in wanted:
        (target / rel).parent.mkdir(parents=True, exist_ok=True)
        if rel.name != "MiningData.lua":
            shutil.copy(ADDON / rel, target / rel)
    why = mining_data(game, target)
    if why:
        print(f"Mining: no spot data installed ({why})")
    moved = migrate_settings(game)
    for old_name, _ in OLD_NAMES:
        old = addons / old_name
        if old.exists():
            shutil.rmtree(old)
    return target, moved


if __name__ == "__main__":
    print("Installed to %s, moved settings for %d accounts" % install(sys.argv[1]))
