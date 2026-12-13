"""The analysis scripts read a saved file whose other-class fight logs are stored as text (FightStore.lua)."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

import lupa.lua51 as L

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import analyze_hunter_fights as A  # noqa: E402
import sv_thaw  # noqa: E402

SAMPLE = ROOT / "tests" / "data" / "hunter_saved_sample.lua"


def stored_copy(play):
    """The sample as the game would save it after a login as `play`: the other classes' fights as text."""
    lua = L.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(SAMPLE.read_text(encoding="utf-8"))
    lua.execute(sv_thaw.STORE and Path(sv_thaw.STORE).read_text(encoding="utf-8"))
    lua.execute(f"DufforthTweaksHelperFightStore.Upgrade(DufforthTweaksHelperDB, '{play}')")
    return lua.eval('"DufforthTweaksHelperDB = " .. DufforthTweaksHelperFightStore.Serialize(DufforthTweaksHelperDB)'), lua


class ThawTest(unittest.TestCase):
    def setUp(self):
        self.game = Path(tempfile.mkdtemp())
        self.folder = self.game / "WTF" / "Account" / "A1" / "SavedVariables"
        self.folder.mkdir(parents=True)

    def tearDown(self):
        shutil.rmtree(self.game)

    def test_stored_hunter_log_reads_like_the_original(self):
        text, lua = stored_copy("warrior")
        self.assertEqual(lua.eval("DufforthTweaksHelperDB.hunter.fightsCold.n"), 2)
        self.assertEqual(lua.eval("#DufforthTweaksHelperDB.hunter.fights"), 0)
        (self.folder / "DufforthTweaksHelper.lua").write_text(text, encoding="utf-8")
        fights, _ = A.load(str(self.game))
        shutil.copy(SAMPLE, self.folder / "DufforthTweaksHelper.lua")
        expected, _ = A.load(str(self.game))
        self.assertEqual(len(fights), 2)
        self.assertEqual(fights, expected)

    def test_played_class_log_is_unchanged(self):
        text, _ = stored_copy("hunter")
        (self.folder / "DufforthTweaksHelper.lua").write_text(text, encoding="utf-8")
        fights, _ = A.load(str(self.game))
        self.assertEqual(len(fights), 2)


if __name__ == "__main__":
    unittest.main()
