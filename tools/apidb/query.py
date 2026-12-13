"""Read-only lookups in the catalog database."""
import difflib
import json
import re
import sqlite3
from pathlib import Path

from . import entries as E

KIND_ORDER = {k: i for i, k in enumerate(E.KINDS)}


class MissingDatabase(Exception):
    pass


def connect(path: Path) -> sqlite3.Connection:
    if not Path(path).is_file():
        raise MissingDatabase(str(path))
    con = sqlite3.connect(f"file:{Path(path).as_posix()}?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    return con


def _entry(row: sqlite3.Row) -> dict:
    d = dict(row)
    d["detail"] = json.loads(d["detail"])
    d["documented"] = bool(d["documented"])
    return d


def meta(con) -> dict:
    return dict(con.execute("SELECT key, value FROM meta").fetchall())


def get(con, name: str, kind: str | None = None):
    """The entry whose full name equals `name` (any letter case), or None. Functions come before other kinds."""
    sql = "SELECT * FROM entries WHERE full_name = ? COLLATE NOCASE" + (" AND kind = ?" if kind else "")
    rows = [_entry(r) for r in con.execute(sql, (name, kind) if kind else (name,))]
    rows.sort(key=lambda e: (e["full_name"] != name, KIND_ORDER.get(e["kind"], 99)))
    return rows[0] if rows else None


def same_name(con, name: str) -> list:
    """Every other entry with this exact full name, for entries that share a name across kinds."""
    return [_entry(r) for r in con.execute("SELECT * FROM entries WHERE full_name = ? COLLATE NOCASE ORDER BY kind", (name,))]


def _like(term: str, prefix: bool = False) -> str:
    esc = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return esc + "%" if prefix else "%" + esc + "%"


def _filters(kind, namespace, alias: str = "") -> tuple:
    sql, args = "", []
    if kind:
        sql += f" AND {alias}kind = ?"
        args.append(kind)
    if namespace:
        sql += f" AND {alias}namespace = ? COLLATE NOCASE"
        args.append(namespace)
    return sql, args


def _fts_query(term: str) -> str:
    return " ".join(f'"{t.lower()}"*' for t in E._CAMEL.findall(term))


def find(con, term: str, kind=None, namespace=None, limit: int = 15) -> list:
    """Entries matching `term`: exact name first, then part of a name, then topic words (full-text). Documented first."""
    extra, fargs = _filters(kind, namespace)
    found: dict = {}
    if not term:
        sql = "SELECT * FROM entries WHERE 1=1" + extra + " ORDER BY documented DESC, full_name LIMIT ?"
        return [_entry(r) for r in con.execute(sql, fargs + [limit])]

    def add(sql, args, rank):
        for r in con.execute(sql, args):
            found.setdefault(r["id"], (rank, r))

    add("SELECT * FROM entries WHERE (full_name = ? COLLATE NOCASE OR name = ? COLLATE NOCASE)" + extra, [term, term] + fargs, 0)
    add("SELECT * FROM entries WHERE full_name LIKE ? ESCAPE '\\' COLLATE NOCASE" + extra, [_like(term)] + fargs, 1)
    q = _fts_query(term)
    if q:
        ex, fa = _filters(kind, namespace, "e.")
        try:
            add("SELECT e.* FROM fts JOIN entries e ON e.id = fts.rowid WHERE fts MATCH ?" + ex + " ORDER BY bm25(fts, 4.0, 2.0, 1.0) LIMIT 200",
                [q] + fa, 2)
        except sqlite3.OperationalError:
            pass
    rows = sorted(found.values(), key=lambda t: (t[0], not t[1]["documented"], KIND_ORDER.get(t[1]["kind"], 99), len(t[1]["full_name"]), t[1]["full_name"]))
    return [_entry(r) for _, r in rows[:limit]]


def suggest(con, name: str, limit: int = 5) -> list:
    """Names that look like a mistyped `name`."""
    if len(name) < 3:
        return []
    sql = "SELECT full_name FROM entries WHERE full_name LIKE ? ESCAPE '\\' COLLATE NOCASE LIMIT 5000"
    pool = [r[0] for r in con.execute(sql, (_like(name[:3], prefix=True),))]
    return difflib.get_close_matches(name, pool, n=limit, cutoff=0.7)


def usage(con, entry: dict, limit: int = 8) -> list:
    return [dict(r) for r in con.execute("SELECT file, line FROM usage WHERE entry_id = ? ORDER BY rowid LIMIT ?", (entry["id"], limit))]
