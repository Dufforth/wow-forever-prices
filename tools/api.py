"""Look things up in the local WoW Forever API catalog.

  python tools/api.py UnitHealth                 one entry in full (short)
  python tools/api.py cooldown --kind function   search by part of a name or topic words
  python tools/api.py C_Spell.GetSpellCooldown -x 3   plus 3 usage examples from Blizzard's UI code
Build the catalog first with tools/apidb_build.py. The database location: --db, or WOWF_API_DB.
"""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from apidb import paths, query, render  # noqa: E402


def _parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="api.py", description="Look up WoW Forever API entries.")
    p.add_argument("term", nargs="*", help="exact name, part of a name, or topic words")
    p.add_argument("-k", "--kind", help="function, method, event, enum, struct, constant, callback, cvar, template, mixin, frame, ui_function, string")
    p.add_argument("-n", "--ns", help="namespace or system, e.g. C_Spell")
    p.add_argument("-l", "--limit", type=int, default=15, help="most rows in a list (default 15)")
    p.add_argument("--list", action="store_true", help="always list matches, never show one entry in full")
    p.add_argument("-x", "--examples", nargs="?", type=int, const=3, default=0, metavar="N", help="show N usage examples from Blizzard UI code (default 3)")
    p.add_argument("--all", action="store_true", help="no length limits in the full view")
    p.add_argument("--info", action="store_true", help="show which game builds the catalog was built from")
    p.add_argument("--db", help="database file (default: $WOWF_API_DB or ~/wow-forever-dev/apidb.sqlite)")
    return p


def _enum_member(con, name: str):
    """Enum.Group.Member -> 'Member = value' text, or None."""
    parts = name.split(".")
    if len(parts) != 3 or parts[0] != "Enum":
        return None
    parent = query.get(con, ".".join(parts[:2]), "enum")
    if parent:
        for key, value in parent["detail"]["values"].items():
            if key.lower() == parts[2].lower():
                return f"enum {name}\n  {key} = {value}\n  source: {parent['src_file']}:{parent['src_line']}"
    return None


def _show(con, entry: dict, args, sources: Path) -> None:
    print(render.entry_text(entry, args.all))
    if args.examples:
        places = query.usage(con, entry, args.examples)
        print(render.examples_text(places, sources, args.examples) if places else "  no usage found in Blizzard UI code")


def _lookup(con, args, sources: Path) -> int:
    name = " ".join(args.term)
    if not args.list:
        member = _enum_member(con, name)
        exact = query.get(con, name, args.kind) if not args.ns else None
        if member:
            print(member)
            return 0
        if exact:
            _show(con, exact, args, sources)
            others = [e for e in query.same_name(con, name) if e["id"] != exact["id"]]
            if others:
                print("  same name also: " + ", ".join(e["kind"] for e in others) + " (use --kind)")
            return 0
    rows = query.find(con, name, args.kind, args.ns, args.limit)
    if not rows:
        close = query.suggest(con, name)
        print(f"'{name}' not found in the Forever catalog" + (f". Did you mean: {', '.join(close)}" if close else ""))
        return 1
    if len(rows) == 1 and not args.list:
        _show(con, rows[0], args, sources)
        return 0
    print(render.rows_text(rows))
    print(f"-- {len(rows)} shown (limit {args.limit}); name one exactly for the full entry")
    return 0


def main(argv=None) -> int:
    args = _parser().parse_args(argv)
    db = paths.db_path(args.db)
    try:
        con = query.connect(db)
    except query.MissingDatabase:
        print(f"API catalog not found at {db}.\nBuild it with: python tools/apidb_build.py build\n"
              f"(sources default to {paths.sources_path()}; set WOWF_API_DB or use --db to put the database elsewhere)", file=sys.stderr)
        return 2
    try:
        meta = query.meta(con)
        if args.info or not (args.term or args.ns or args.kind):
            print(render.info_text(meta))
            return 0
        return _lookup(con, args, Path(meta.get("sources_dir", ".")))
    finally:
        con.close()


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
