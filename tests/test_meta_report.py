"""Meta analyzer end to end on the fixtures: offline reruns give the same report; a blocked aotc is noted."""
import contextlib
import io
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "meta"))

import fetch  # noqa: E402
import run  # noqa: E402

FIXTURES = ROOT / "tests" / "data" / "meta"


def raw(state, date, sources):
    folder = state / "raw" / date
    folder.mkdir(parents=True)
    for source in sources:
        for path in (FIXTURES / source).iterdir():  # forum fixtures are named by topic id only
            shutil.copy(path, folder / (f"forum-{path.name}" if source == "forum" else path.name))


class ReportTest(unittest.TestCase):
    def test_offline_rerun_is_identical_and_blocked_aotc_is_noted(self):
        with tempfile.TemporaryDirectory() as tmp:
            state, reports = Path(tmp) / "state", Path(tmp) / "reports"
            raw(state, "2026-12-13", ("timesaver", "aotc", "forum"))
            out = io.StringIO()
            with mock.patch.object(fetch, "STATE", state), mock.patch.object(run, "REPORTS", reports), \
                    contextlib.redirect_stdout(out):
                run.main(["--offline"])
                first = (reports / "latest.md").read_bytes()
                run.main(["--offline"])
            self.assertEqual((reports / "latest.md").read_bytes(), first)
            self.assertEqual((reports / "meta-2026-12-13.md").read_bytes(), first)
            text = first.decode("utf-8")
            for head in ("## 1.", "## 2.", "## 3.", "## 4.", "## 5.", "## 6.", "## 7.", "First snapshot",
                         "**estimates**", "Pending (announced, not live)"):
                self.assertIn(head, text)
            self.assertEqual(len(out.getvalue().splitlines()), 2 * 6)  # path + five lines per run

            raw(state, "2026-12-20", ("timesaver", "forum"))
            path, _ = run.build_report(state, "2026-12-20", True, reports)
            later = path.read_text(encoding="utf-8")
            self.assertIn("Population not refreshed (aotc blocked): using 2026-12-13.", later)
            self.assertIn("Index change since 2026-12-13", later)
            self.assertEqual((state / "run.log").read_text(encoding="utf-8").count("== "), 2)


if __name__ == "__main__":
    unittest.main()
