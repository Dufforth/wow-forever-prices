"""tools/lint.py on the seeded-fault addon (tests/lint_faults.py): all 18 known mistakes found, the clean file quiet,
only new problems reported against a baseline, and no failure when the tools folder is missing."""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import lint  # noqa: E402
import lint_faults as faults  # noqa: E402

HAVE_TOOLS = (lint.DEV / "tools" / "lua-language-server" / "bin" / "bin" / "lua-language-server.exe").exists() \
    and (lint.DEV / "lint" / "forever_names.json").exists() and (lint.DEV / "apidb.sqlite").exists()
FILE_LEVEL = {"F12", "F13", "F14"}  # no single line to point at: matched by file
EXPECT = {"F01": "api", "F02": "api", "F03": "luals/lowercase-global", "F04": "luals/unused-local", "F05": "luals/redefined-local",
          "F06": "luals/redundant-parameter", "F07": "nilable", "F08": "secret", "F09": "secret", "F10": "luals/undefined-global",
          "F11": "locale", "F12": "syntax", "F13": "syntax", "F14": "toc", "F15": "taint", "F16": "taint",
          "F17": "taint", "F18": "format"}
NEEDS_TOOLS = {"F01", "F02", "F03", "F04", "F05", "F06", "F07", "F08", "F09", "F10", "F17"}


def run_lint(addon, baseline, *args):
    out = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        code = lint.main(["--addon", str(addon), "--baseline", str(baseline), *args])
    return code, out.getvalue()


class SeededFaults(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addon = faults.build(Path(cls.tmp.name) / "FaultAddon")
        cls.none = Path(cls.tmp.name) / "none.json"
        cls.code, cls.text = run_lint(cls.addon, cls.none)
        cls.lines = faults.fault_lines(cls.addon)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def found(self, fid):
        name, n = self.lines[fid]
        for row in self.text.splitlines():
            if not row.startswith("FaultAddon/" + name + ":") and not row.startswith(name + ":"):
                continue
            tag = row.split("[", 1)[1].split("]", 1)[0] if "[" in row else ""
            at = int(row.split(":")[1])
            if tag == EXPECT[fid] and (fid in FILE_LEVEL or at == n):
                return True
        return False

    def test_every_fault_is_found(self):
        missing = []
        for fid in faults.FAULTS:
            if fid in NEEDS_TOOLS and not HAVE_TOOLS:
                continue
            if not self.found(fid):
                missing.append(fid + " " + faults.FAULTS[fid])
        self.assertEqual(missing, [], self.text[-1500:])

    def test_clean_file_is_quiet(self):
        self.assertNotIn("Clean.lua", self.text)

    def test_a_clean_file_alone_exits_zero(self):
        code, text = run_lint(self.addon, self.none, str(self.addon / "Clean.lua"))
        self.assertEqual((code, text), (0, "") if HAVE_TOOLS else (0, text))

    def test_exit_code_is_one_with_problems(self):
        self.assertEqual(self.code, 1)

    def test_baseline_hides_known_problems_and_shows_new_ones(self):
        base = Path(self.tmp.name) / "base.json"
        code, text = run_lint(self.addon, base, "--update-baseline")
        self.assertEqual(code, 0)
        # Without the local tools (CI) only the built-in checks run, so fewer entries.
        self.assertGreater(len(json.loads(base.read_text(encoding="utf-8"))), 5 if HAVE_TOOLS else 0)
        code, text = run_lint(self.addon, base)
        self.assertEqual(code, 0, text)
        self.assertNotIn("new problem", text)
        extra = self.addon / "Faults3.lua"
        original = extra.read_text(encoding="utf-8")
        try:
            extra.write_text("local M = {}\nfunction M.Broken()\n    return 1\nend\nfunction M.Second()\n    local y = = 2\nend\n", encoding="utf-8")
            code, text = run_lint(self.addon, base, str(extra))
            self.assertEqual(code, 1)
            self.assertIn("[syntax]", text)
        finally:
            extra.write_text(original, encoding="utf-8")

    def test_missing_tools_folder_says_so_and_does_not_fail(self):
        old = lint.DEV
        lint.DEV = Path(self.tmp.name) / "no-such-folder"
        try:
            code, text = run_lint(self.addon, self.none, str(self.addon / "Clean.lua"))
        finally:
            lint.DEV = old
        self.assertEqual(code, 0, text)
        self.assertIn("skipped", text)


if __name__ == "__main__":
    unittest.main()
