"""SQLite layout of the catalog and how entries are written to it."""
import hashlib
import json
import sqlite3
from pathlib import Path

SCHEMA_VERSION = "1"
_DDL = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE entries(
  id INTEGER PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL, full_name TEXT NOT NULL, namespace TEXT NOT NULL,
  documented INTEGER NOT NULL, summary TEXT NOT NULL, detail TEXT NOT NULL, src_file TEXT, src_line INTEGER,
  usage_count INTEGER NOT NULL, sig TEXT NOT NULL);
CREATE INDEX entries_full ON entries(full_name COLLATE NOCASE);
CREATE INDEX entries_name ON entries(name COLLATE NOCASE);
CREATE INDEX entries_kind ON entries(kind, namespace);
CREATE TABLE usage(entry_id INTEGER NOT NULL, file TEXT NOT NULL, line INTEGER NOT NULL);
CREATE INDEX usage_entry ON usage(entry_id);
CREATE VIRTUAL TABLE fts USING fts5(full_name, words, body, tokenize = 'porter unicode61');
"""


def _order(e: dict) -> tuple:
    return (e["kind"], e["full_name"].lower(), e["full_name"])


def content_hash(entries: list) -> str:
    h = hashlib.sha256()
    for e in entries:
        h.update(json.dumps([e["kind"], e["full_name"], e["namespace"], e["documented"], e["detail_json"], e["src_file"],
                             e["src_line"], e["usage"]], sort_keys=True).encode("utf-8"))
    return h.hexdigest()


def write(path: Path, entries: list, meta: dict) -> dict:
    """Write a fresh database file (entries sorted, so the same sources give the same content). Returns counts per kind."""
    entries.sort(key=_order)
    if path.exists():
        path.unlink()
    con = sqlite3.connect(path)
    con.executescript(_DDL)
    counts: dict = {}
    for i, e in enumerate(entries, 1):
        con.execute("INSERT INTO entries VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                    (i, e["kind"], e["name"], e["full_name"], e["namespace"], int(e["documented"]), e["summary"], e["detail_json"],
                     e["src_file"], e["src_line"], e["usage_count"], e["sig"]))
        con.execute("INSERT INTO fts(rowid, full_name, words, body) VALUES (?,?,?,?)", (i, e["full_name"], e["words"], e["body"]))
        con.executemany("INSERT INTO usage VALUES (?,?,?)", [(i, f, ln) for f, ln in e["usage"]])
        counts[e["kind"]] = counts.get(e["kind"], 0) + 1
    meta = {**meta, "schema_version": SCHEMA_VERSION, "content_hash": content_hash(entries)}
    con.executemany("INSERT INTO meta VALUES (?,?)", sorted((k, str(v)) for k, v in meta.items()))
    for kind, n in counts.items():
        con.execute("INSERT INTO meta VALUES (?,?)", (f"count_{kind}", str(n)))
    con.execute("INSERT INTO fts(fts) VALUES('optimize')")
    con.commit()
    con.close()
    return {"counts": counts, "meta": meta}
