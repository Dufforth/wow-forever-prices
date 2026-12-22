"""tools/apidb + tools/api.py: the API catalog built from a tiny made-up source tree (no download needed)."""
import contextlib
import io
import json
import os
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import api  # noqa: E402
import apidb_fixture as fx  # noqa: E402
from apidb import build, compare, query  # noqa: E402


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.root = Path(cls.tmp.name)
        cls.src = fx.make_sources(cls.root / "src")
        cls.db = cls.root / "api.sqlite"
        cls.summary = build.build_db(cls.src, cls.db)
        cls.con = query.connect(cls.db)

    @classmethod
    def tearDownClass(cls):
        cls.con.close()
        cls.tmp.cleanup()

    def entry(self, name, kind=None):
        e = query.get(self.con, name, kind)
        self.assertIsNotNone(e, name)
        return e


class CatalogContent(Base):
    def test_counts_per_kind(self):
        c = self.summary["counts"]
        self.assertEqual(c["function"], 5)  # 3 documented + 2 listed without documentation
        self.assertEqual(c["method"], 5)
        self.assertEqual(c["event"], 2)
        self.assertEqual(c["enum"], 2)
        self.assertEqual(c["struct"], 1)
        self.assertEqual(c["constant"], 4)
        self.assertEqual(c["command"], 1)
        self.assertEqual(c["callback"], 1)
        self.assertEqual(c["cvar"], 1)
        self.assertEqual(c["template"], 2)
        self.assertEqual(c["mixin"], 2)
        self.assertEqual(c["frame"], 1)
        self.assertEqual(c["ui_function"], 2)
        self.assertEqual(c["string"], 2)

    def test_documented_function_keeps_everything_as_written(self):
        e = self.entry("C_Widgets.GetWidgetCount")
        d = e["detail"]
        self.assertEqual(e["namespace"], "C_Widgets")
        self.assertTrue(e["documented"])
        self.assertEqual([a["name"] for a in d["args"]], ["kind", "owner"])
        self.assertEqual(d["args"][0]["type"], "WidgetKind")
        self.assertIs(d["args"][0]["nilable"], False)
        self.assertEqual(d["args"][0]["fields"]["Default"], "Round")
        self.assertIs(d["args"][1]["nilable"], True)
        self.assertIs(d["returns"][0]["nilable"], True)
        self.assertEqual(d["flags"], {"SecretArguments": "AllowedWhenUntainted", "SecretWhenUnitPowerRestricted": True, "MayReturnNothing": True})
        self.assertEqual(d["doc"], ["Counts the widgets of one kind."])

    def test_protected_flag_and_empty_lists(self):
        d = self.entry("C_Widgets.PingWidgets")["detail"]
        self.assertEqual(d["flags"], {"IsProtectedFunction": True})
        self.assertEqual(d["args"], [])
        self.assertEqual(d["returns"], [])

    def test_global_function_without_namespace(self):
        e = self.entry("GizmoSpin")
        self.assertEqual(e["namespace"], "")
        self.assertEqual(e["detail"]["returns"][0]["type"], "bool")

    def test_undocumented_globals_are_marked(self):
        for name in ("GizmoUndocumented", "C_Widgets.SecretlyAdded"):
            e = self.entry(name)
            self.assertFalse(e["documented"], name)
            self.assertEqual(e["kind"], "function")
        self.assertTrue(self.entry("GizmoSpin")["documented"])

    def test_event_payload_and_flags(self):
        e = self.entry("WIDGET_SPUN")
        self.assertEqual(e["kind"], "event")
        self.assertEqual([p["name"] for p in e["detail"]["payload"]], ["widgetID", "speed"])
        self.assertEqual(e["detail"]["flags"]["SecretWhenUnitSpellCastRestricted"], True)
        self.assertEqual(e["detail"]["flags"]["SynchronousEvent"], True)
        self.assertFalse(self.entry("WIDGET_UNDOCUMENTED")["documented"])

    def test_enum_values_documented_and_listed_only(self):
        e = self.entry("Enum.WidgetKind")
        self.assertEqual(e["detail"]["values"], {"Round": 0, "Square": 1})
        self.assertTrue(e["documented"])
        only = self.entry("Enum.OnlyListed")
        self.assertEqual(only["detail"]["values"], {"Alpha": 1, "Beta": 2})
        self.assertFalse(only["documented"])

    def test_struct_constants_callback(self):
        self.assertEqual([f["name"] for f in self.entry("WidgetInfo")["detail"]["fields"]], ["label", "weight"])
        self.assertEqual(self.entry("Constants.WidgetConstants.MAX_WIDGETS")["detail"]["value"], 40)
        self.assertTrue(self.entry("Constants.WidgetConstants.MAX_WIDGETS")["documented"])
        self.assertEqual(self.entry("Constants.WidgetConstants.FIRST_KIND")["detail"]["value"], "Enum.WidgetKind.Round")
        self.assertFalse(self.entry("Constants.WidgetConstants.ONLY_LISTED")["documented"])
        self.assertEqual(self.entry("ActionCam")["kind"], "command")
        self.assertEqual(self.entry("LE_WIDGET_FLAG_A")["detail"]["value"], 1)
        self.assertEqual(self.entry("WidgetDoneCallback")["kind"], "callback")

    def test_widget_and_script_object_methods(self):
        click = self.entry("Button:Click")
        self.assertEqual(click["kind"], "method")
        self.assertIn("Frame", click["detail"]["inherits"])
        self.assertEqual(self.entry("Frame:SetShown")["namespace"], "Frame")
        spin = self.entry("SpinnerAPI:Spin")
        self.assertTrue(spin["documented"])
        self.assertFalse(self.entry("SpinnerAPI:Stop")["documented"])

    def test_templates_mixins_cvars_frames_strings(self):
        t = self.entry("WidgetButtonTemplate")["detail"]
        self.assertEqual((t["type"], t["mixin"], t["inherits"]), ("Button", "WidgetButtonMixin", "WidgetBaseTemplate"))
        self.assertEqual(self.entry("WidgetPanelMixin")["kind"], "mixin")
        cv = self.entry("widgetQuality")["detail"]
        self.assertEqual((cv["default"], cv["account"], cv["help"]), ("2", True, "How nice widgets look"))
        self.assertIsNone(query.get(self.con, "ptrOnly"))
        s = self.entry("WIDGET_GREETING")["detail"]
        self.assertEqual((s["en"], s["esES"], s["esMX"]), ("Hello widget", "Hola artilugio (ES)", "Hola artilugio (MX)"))
        self.assertEqual(self.entry("WidgetUtil.Shuffle")["kind"], "ui_function")

    def test_source_file_and_line(self):
        lines = fx.WIDGETS_DOC.splitlines()
        want = next(i for i, ln in enumerate(lines, 1) if 'Name = "PingWidgets"' in ln)
        e = self.entry("C_Widgets.PingWidgets")
        self.assertTrue(e["src_file"].endswith("WidgetsDocumentation.lua"))
        self.assertEqual(e["src_line"], want)
        ev = next(i for i, ln in enumerate(lines, 1) if 'Name = "WidgetSpun"' in ln)
        self.assertEqual(self.entry("WIDGET_SPUN")["src_line"], ev)
        listed = self.entry("GizmoUndocumented")
        self.assertEqual((listed["src_file"].split("/")[-1], listed["src_line"]), ("GlobalAPI.lua", 6))
        self.assertEqual(self.entry("Button:Click")["src_line"], 12)

    def test_usage_in_blizzard_code(self):
        u = {(x["file"].split("/")[-1], x["line"]) for x in query.usage(self.con, self.entry("C_Widgets.GetWidgetCount"))}
        self.assertEqual(u, {("Sample.lua", 2)})  # the comment line does not count
        self.assertEqual({(x["file"].split("/")[-1], x["line"]) for x in query.usage(self.con, self.entry("WIDGET_SPUN"))}, {("Sample.lua", 3)})
        self.assertEqual({x["file"].split("/")[-1] for x in query.usage(self.con, self.entry("GizmoSpin"))}, {"Sample.lua", "Sample.xml"})
        self.assertEqual(self.entry("GizmoSpin")["usage_count"], 2)
        self.assertEqual(len(query.usage(self.con, self.entry("Enum.WidgetKind"))), 1)
        self.assertEqual(len(query.usage(self.con, self.entry("Frame:SetShown"))), 1)

    def test_meta_records_builds(self):
        m = self.summary["meta"]
        self.assertEqual(m["ui_build"], "9.9.9.12345")
        self.assertIn("lists_build", m)
        self.assertIn("content_hash", m)


class Safety(unittest.TestCase):
    def build(self, docs):
        with tempfile.TemporaryDirectory() as t:
            src = fx.make_sources(Path(t) / "src", docs)
            return build.build_db(src, Path(t) / "a.sqlite")

    def test_file_and_os_access_is_blocked(self):
        with self.assertRaises(build.SourceError):
            self.build({"EvilDocumentation.lua": fx.EVIL_DOC})
        self.assertFalse(Path("evil.txt").exists())

    def test_endless_loop_is_stopped(self):
        with self.assertRaises(build.SourceError):
            self.build({"LoopDocumentation.lua": fx.LOOP_DOC})


class Repeatable(unittest.TestCase):
    def test_same_sources_same_result_and_compare(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            src = fx.make_sources(t / "src")
            a = build.build_db(src, t / "a.sqlite")
            b = build.build_db(src, t / "b.sqlite")
            self.assertEqual(a["meta"]["content_hash"], b["meta"]["content_hash"])
            same = compare.compare_dbs(t / "a.sqlite", t / "b.sqlite")
            self.assertEqual(sum(len(v) for part in (same["added"], same["removed"], same["changed"]) for v in part.values()), 0)
            doc = (src / fx.DOC_DIR / "WidgetsDocumentation.lua")
            doc.write_text(doc.read_text(encoding="utf-8").replace('Name = "PingWidgets"', 'Name = "PongWidgets"').replace('Type = "number", Nilable = true },\n\t\t\t},', 'Type = "string", Nilable = true },\n\t\t\t},', 1), encoding="utf-8")
            build.build_db(src, t / "c.sqlite")
            diff = compare.compare_dbs(t / "a.sqlite", t / "c.sqlite")
            self.assertIn("C_Widgets.PingWidgets", diff["changed"]["function"])  # still listed by name, no longer documented
            self.assertIn("C_Widgets.PongWidgets", diff["added"]["function"])
            self.assertIn("C_Widgets.GetWidgetCount", diff["changed"]["function"])
            text = compare.render(diff)
            self.assertIn("PongWidgets", text)
            addon = t / "addon"
            addon.mkdir()
            (addon / "A.lua").write_text("local x = 1\nC_Widgets.PingWidgets()\n-- C_Widgets.GetWidgetCount\n", encoding="utf-8")
            mine = compare.only_used(diff, compare.used_names(addon))
            self.assertEqual((mine["added"], mine["removed"]), ({}, {}))
            self.assertEqual(mine["changed"], {"function": ["C_Widgets.PingWidgets (A.lua:2)"]})


class Lookup(Base):
    def names(self, rows):
        return [r["full_name"] for r in rows]

    def test_exact_part_and_topic(self):
        self.assertEqual(self.names(query.find(self.con, "GizmoSpin")), ["GizmoSpin"])
        self.assertIn("C_Widgets.GetWidgetCount", self.names(query.find(self.con, "WidgetCount")))
        self.assertIn("C_Widgets.GetWidgetCount", self.names(query.find(self.con, "counts widgets")))
        self.assertIn("C_Widgets.GetWidgetCount", self.names(query.find(self.con, "widget count")))

    def test_filters(self):
        rows = query.find(self.con, "widget", kind="event")
        self.assertTrue(rows and all(r["kind"] == "event" for r in rows))
        rows = query.find(self.con, "widget", namespace="C_Widgets")
        self.assertTrue(rows and all(r["namespace"] == "C_Widgets" for r in rows))

    def test_exact_name_ranks_first_and_limit(self):
        rows = query.find(self.con, "GizmoSpin", limit=1)
        self.assertEqual(len(rows), 1)
        self.assertEqual(self.names(query.find(self.con, "widgetquality", kind="cvar")), ["widgetQuality"])

    def test_unknown_name(self):
        self.assertIsNone(query.get(self.con, "NoSuchThing"))
        self.assertEqual(query.find(self.con, "NoSuchThingAnywhere"), [])
        self.assertIn("GizmoSpin", query.suggest(self.con, "GizmoSpinn"))


class Cli(Base):
    def run_cli(self, *argv, db=None):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = api.main(["--db", str(db or self.db), *argv])
        return code, out.getvalue(), err.getvalue()

    def test_exact_name_shows_full_entry_short(self):
        code, out, _ = self.run_cli("C_Widgets.GetWidgetCount")
        self.assertEqual(code, 0)
        for need in ("C_Widgets.GetWidgetCount", "kind: WidgetKind", "SecretWhenUnitPowerRestricted", "AllowedWhenUntainted", "WidgetsDocumentation.lua"):
            self.assertIn(need, out)
        self.assertLess(len(out), 1500)

    def test_list_and_options(self):
        code, out, _ = self.run_cli("widget", "--kind", "function", "--limit", "2")
        self.assertEqual(code, 0)
        self.assertLessEqual(len(out.strip().splitlines()), 4)
        code, out, _ = self.run_cli("GizmoSpin", "--examples", "5")
        self.assertIn("Sample.lua:4", out)
        self.assertIn("GizmoSpin(3)", out)

    def test_enum_value_and_missing_name(self):
        code, out, _ = self.run_cli("Enum.WidgetKind.Square")
        self.assertEqual(code, 0)
        self.assertIn("Square = 1", out)
        code, out, err = self.run_cli("Nope")
        self.assertEqual(code, 1)
        self.assertIn("not found", (out + err).lower())
        self.assertIn("not found in", (out + err).lower())

    def test_missing_database_message(self):
        code, out, err = self.run_cli("GizmoSpin", db=self.root / "none.sqlite")
        self.assertEqual(code, 2)
        self.assertIn("apidb_build.py", out + err)

    def test_location_from_environment(self):
        os.environ["WOWF_API_DB"] = str(self.db)
        try:
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                code = api.main(["GizmoSpin"])
            self.assertEqual(code, 0)
        finally:
            del os.environ["WOWF_API_DB"]

    def test_json_columns_are_valid(self):
        c = sqlite3.connect(self.db)
        try:
            for (d,) in c.execute("select detail from entries"):
                json.loads(d)
        finally:
            c.close()


if __name__ == "__main__":
    unittest.main()
