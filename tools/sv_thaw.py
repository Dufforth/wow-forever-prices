"""Reads the addon's SavedVariables file with every class's fight log as tables.

Since 4.38.4 the addon stores the fights of the classes you do not play as one text each (addon/DufforthTweaksHelper/
FightStore.lua). The analysis scripts call execute_saved() instead of running the file themselves: it runs the file,
then the addon's own FightStore.lua, and reads every class back into tables, so the scripts see the same
`DufforthTweaksHelperDB[class].fights` as before. Needs `pip install lupa`.
"""
import os

STORE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     "addon", "DufforthTweaksHelper", "FightStore.lua")


def execute_saved(lua, path):
    """Runs the saved file in `lua`, then reads all stored fight logs back. Returns nothing; use lua.globals()."""
    with open(path, encoding="utf-8", errors="replace") as handle:
        lua.execute(handle.read())
    with open(STORE, encoding="utf-8") as handle:
        lua.execute(handle.read())
    lua.execute("DufforthTweaksHelperFightStore.ThawAll(DufforthTweaksHelperDB)")
