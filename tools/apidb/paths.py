"""Where the catalog and its sources live. Both can be moved with environment variables or command options."""
import os
from pathlib import Path

DB_ENV = "WOWF_API_DB"
SOURCES_ENV = "WOWF_API_SOURCES"


def home_dir() -> Path:
    return Path.home() / "wow-forever-dev"


def db_path(explicit: str | None = None) -> Path:
    return Path(explicit or os.environ.get(DB_ENV) or home_dir() / "apidb.sqlite")


def sources_path(explicit: str | None = None) -> Path:
    return Path(explicit or os.environ.get(SOURCES_ENV) or home_dir() / "sources")
