"""Build or compare the local WoW Forever API catalog.

  python tools/apidb_build.py build                  read the two source folders, write the database
  python tools/apidb_build.py compare OLD.sqlite NEW.sqlite   what a new game build added, removed or changed
Sources: WOWF_API_SOURCES or ~/wow-forever-dev/sources, holding wow-ui-source and blizzard-interface-resources
(shallow clones of the 'forever' branches of Gethe/wow-ui-source and Ketho/BlizzardInterfaceResources).
To refresh for a new build: `git pull` in both folders (or clone again), then run build again.
"""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from apidb import build, compare, paths  # noqa: E402


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="apidb_build.py", description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="build the database")
    b.add_argument("--sources", help="folder holding the two clones")
    b.add_argument("--out", help="database file to write")
    c = sub.add_parser("compare", help="compare two databases")
    c.add_argument("old")
    c.add_argument("new")
    c.add_argument("--limit", type=int, default=15, help="names listed per group")
    args = p.parse_args(argv)
    if args.cmd == "compare":
        print(compare.render(compare.compare_dbs(Path(args.old), Path(args.new)), args.limit))
        return 0
    out = paths.db_path(args.out)
    try:
        summary = build.build_db(paths.sources_path(args.sources), out)
    except build.SourceError as exc:
        print(f"Build stopped, nothing written: {exc}", file=sys.stderr)
        return 1
    m = summary["meta"]
    print(f"wrote {out}\nui build {m['ui_build']}, lists build {m['lists_build']}, content hash {m['content_hash'][:12]}")
    print(", ".join(f"{k} {v}" for k, v in sorted(summary["counts"].items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
