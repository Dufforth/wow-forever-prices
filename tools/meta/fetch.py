"""Download each source's raw pages into state/meta/raw/<date>/. A file that exists is never fetched again.

A new source is one function (raw_dir) -> [paths] added to FETCHERS. Failures raise; nothing partial is left.
"""
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STATE = ROOT / "state" / "meta"
USER_AGENT = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/140.0 Safari/537.36")
RAIDS = ("hyjal-summit", "barrow-deeps")
TIMESAVER_URL = "https://timesaver.gg/guides/wow-forever/tier-list/dps/{raid}"


def download(url, path):
    """Save url to path unless it exists. Raises on any status other than 200."""
    if path.exists():
        return path
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:  # 4xx and 5xx raise HTTPError
        if response.status != 200:
            raise RuntimeError(f"{url}: HTTP {response.status}")
        body = response.read()
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(path.name + ".part")
    part.write_bytes(body)
    part.replace(path)
    return path


def fetch_timesaver(raw_dir):
    return [download(TIMESAVER_URL.format(raid=raid), raw_dir / f"timesaver-{raid}.html") for raid in RAIDS]


FETCHERS = {"timesaver": fetch_timesaver}
