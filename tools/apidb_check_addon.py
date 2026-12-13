"""List the API names an addon uses (C_ functions, global functions, events, enums) as found, missing or missing but guarded.

  python tools/apidb_check_addon.py addon/<AddonFolder> --out api-usage.md
Reads the Lua files as text and the catalog database; changes nothing in the addon.
"""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from apidb import addoncheck, paths, query  # noqa: E402


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="apidb_check_addon.py", description=__doc__.split("\n")[0])
    p.add_argument("addon", help="addon folder")
    p.add_argument("--db", help="catalog database (default: $WOWF_API_DB or ~/wow-forever-dev/apidb.sqlite)")
    p.add_argument("--out", help="write the report here instead of printing it")
    p.add_argument("--intro", help="a text file with a reviewer's notes, placed at the top of the report")
    args = p.parse_args(argv)
    try:
        con = query.connect(paths.db_path(args.db))
    except query.MissingDatabase as exc:
        print(f"API catalog not found at {exc}. Build it with: python tools/apidb_build.py build", file=sys.stderr)
        return 2
    rows = addoncheck.sort_rows(addoncheck.check(con, Path(args.addon)))
    intro = Path(args.intro).read_text(encoding="utf-8") if args.intro else ""
    text = addoncheck.markdown(rows, query.meta(con), Path(args.addon).name, intro)
    con.close()
    if args.out:
        Path(args.out).write_text(text, encoding="utf-8")
        print(f"wrote {args.out}: " + ", ".join(f"{s} {sum(1 for r in rows if r['status'] == s)}" for s in addoncheck.STATUS_ORDER))
    else:
        print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
