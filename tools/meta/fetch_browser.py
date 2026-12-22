"""aotc.gg pages through a real browser (plain HTTP gets a Vercel bot checkpoint, HTTP 429).

    python tools/meta/fetch_browser.py [--date YYYY-MM-DD]

Headless first. If the checkpoint shows, the script never clicks or solves it: it opens a window with a
persistent profile and waits (5 min) for the owner to pass the check by hand. If nobody does, the run
goes on without the missing pages. A page saved from the owner's browser (Ctrl+S, "Web page, HTML only")
as state/meta/import/<name>.html (names in PAGES) is used instead when under 7 days old.
Needs: pip install playwright (uses the installed Chrome, no browser download).
"""
import argparse
import datetime
import sys
import time

from fetch import STATE

BASE = "https://www.aotc.gg/forever"
RAIDS = ("barrow-deeps", "hyjal-summit", "onyxias-lair")
PAGES = {"aotc-pop-all": "/population/live", "aotc-pop-us-pvp": "/population/live/us/us--pvp",
         **{f"aotc-raid-{raid}": f"/raids/{raid}" for raid in RAIDS}}
CHECKPOINT = "Security Checkpoint"
IMPORT_MAX_AGE = 7 * 86400
PAUSE = 3  # seconds between pages, to stay polite


class Blocked(RuntimeError):
    pass


def save(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(path.name + ".part")
    part.write_text(text, encoding="utf-8")
    part.replace(path)


def imported(name, raw_dir, import_dir):
    """Copy a page the owner saved by hand, if recent. True when used."""
    source = import_dir / f"{name}.html"
    if not source.exists() or time.time() - source.stat().st_mtime > IMPORT_MAX_AGE:
        return False
    save(raw_dir / f"{name}.html", source.read_text(encoding="utf-8", errors="replace"))
    return True


def load(page, url, headed):
    response = page.goto(url, wait_until="networkidle", timeout=60000)
    if CHECKPOINT in page.title():
        if not headed:
            raise Blocked(f"{url}: bot checkpoint")
        print("aotc.gg shows its check: pass it in the open window (5 min).", file=sys.stderr)
        try:
            page.wait_for_function(f"!document.title.includes('{CHECKPOINT}')", timeout=300000)
            page.wait_for_load_state("networkidle")
        except Exception as error:  # playwright's TimeoutError, or the window was closed
            raise Blocked(f"{url}: check not passed") from error
    elif not response or response.status != 200:
        raise Blocked(f"{url}: HTTP {response.status if response else 'no response'}")
    return page.content()


def browse(names, raw_dir, headed):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as play:
        if headed:
            context = play.chromium.launch_persistent_context(
                str(STATE / "browser-profile"), channel="chrome", headless=False)
        else:
            context = play.chromium.launch(channel="chrome", headless=True).new_context()
        page = context.new_page()
        for name in names:
            save(raw_dir / f"{name}.html", load(page, BASE + PAGES[name], headed))
            time.sleep(PAUSE)
        context.close()


def fetch_aotc(raw_dir, import_dir=None, browser=browse):
    """The PAGES present in raw_dir after fetching; a file that exists is never fetched again.

    A blocked page does not fail the run: it is reported on stderr and left out.
    """
    import_dir = import_dir or STATE / "import"
    for headed in (False, True):
        missing = [n for n in PAGES if not (raw_dir / f"{n}.html").exists() and not imported(n, raw_dir, import_dir)]
        if not missing:
            break
        try:
            browser(missing, raw_dir, headed)
        except Exception as error:  # blocked, timed out, or no browser: the other sources must still run
            print(f"aotc ({'window' if headed else 'headless'}): {error}", file=sys.stderr)
    return [raw_dir / f"{name}.html" for name in PAGES if (raw_dir / f"{name}.html").exists()]


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    args.add_argument("--date", default=datetime.date.today().isoformat())
    args = args.parse_args()
    for path in fetch_aotc(STATE / "raw" / args.date):
        print(path.name, path.stat().st_size)
