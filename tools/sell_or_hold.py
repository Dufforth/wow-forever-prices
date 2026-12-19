#!/usr/bin/env python3
"""Says whether to sell or hold an item on PvP Horde, from its past prices.

    python tools/sell_or_hold.py                     Arcanite Bar and Refined Deeprock Salt
    python tools/sell_or_hold.py "Arcane Crystal"    any other item in the catalog
    python tools/sell_or_hold.py --check             also tests the rule on past days
    --offline                                        use the prices already downloaded

It finds past days that followed a similar three-day move, for the item and for all busy items, and
looks at what the price did next. The item's own cases weigh more the more of them there are.
A price far above its last 24 hours is always a sale: such spikes rarely last.
"""
import argparse
import json
import subprocess
import sys
import time
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "collector"))
import collect  # noqa: E402

MARKET = "forever.pvp.horde.us"
DEFAULT_ITEMS = ["Arcanite Bar", "Refined Deeprock Salt"]
DAY = collect.DAY
FIRST_DAY = 1794873600  # 2026-11-17: the first days after launch were too wild to learn from.
LOOK_BACK = 3  # days in the move before
HORIZONS = (1, 3, 7)
DECIDE_ON = 3  # the horizon, in days, that decides
GROUP_EDGES = (-0.15, -0.05, 0.05, 0.15)
MARKET_WEIGHT = 4  # separate own cases needed to count as much as the market
RECENT_WAITS = 14  # past waits of the item itself that must not have mostly lost before holding
SPIKE = 0.10  # above the 24-hour middle price
FALL, RISE, RISE_CHANCE = -0.02, 0.05, 0.55
STALE_HOURS = 3


def daily_prices(times, values):
    """One price per calendar day from FIRST_DAY, keeping the last price on missing days."""
    known = {t: v for t, v in zip(times, values) if v and t >= FIRST_DAY}
    if not known:
        return []
    prices, last = [], None
    for day in range(min(known), max(known) + 1, DAY):
        last = known.get(day, last)
        prices.append(last)
    return prices


def move_group(prices, at):
    """The size of the move before: -2 is a big fall, 0 is flat and 2 is a big rise."""
    move = prices[at] / prices[at - LOOK_BACK] - 1
    return sum(move > edge for edge in GROUP_EDGES) - 2


def past_outcomes(prices, horizon):
    """[(group of the move before, change over the next horizon days)], oldest first."""
    return [(move_group(prices, at), prices[at + horizon] / prices[at] - 1)
            for at in range(LOOK_BACK, len(prices) - horizon)]


def by_group(outcomes):
    groups = {}
    for group, change in outcomes:
        groups.setdefault(group, []).append(change)
    return groups


def forecast(own, market, group, horizon):
    """(expected change, chance of a rise) after a move of this group, or None without cases."""
    mine = [change for g, change in own if g == group]
    others = market.get(group, [])
    if not mine and not others:
        return None
    separate = len(mine) / horizon  # Overlapping days aren't separate evidence.
    weight = separate / (separate + MARKET_WEIGHT) if others else 1

    def blend(measure):
        return (weight * measure(mine) if mine else 0) + ((1 - weight) * measure(others) if others else 0)

    return blend(median), blend(lambda changes: sum(c > 0 for c in changes) / len(changes))


def recent_waits(own):
    """The share of the item's last waits that ended in a higher price, or None without any."""
    last = [change for _, change in own[-RECENT_WAITS:]]
    return sum(change > 0 for change in last) / len(last) if last else None


def verdict(expected, above_day, waits_paid=None):
    """(what to do, why) from the forecast, how far the price is above its last 24 hours and recent_waits()."""
    if above_day >= SPIKE:
        return "SELL NOW", f"the price is {above_day:.0%} above its last 24 hours, and spikes rarely last"
    if expected is None:
        return "NO CLEAR EDGE", "there are no similar past days to learn from"
    change, chance = expected
    if change <= FALL:
        return "SELL", "after similar moves the price usually kept falling"
    if waits_paid is not None and waits_paid < 0.5:
        return "LEAN SELL", "no clear rise is expected, and waiting on this item has mostly lost lately"
    if change >= RISE and chance >= RISE_CHANCE:
        return "HOLD", "after similar moves the price usually recovered"
    return "NO CLEAR EDGE", "past days don't favor waiting or selling; sell what you need to and keep the rest small"


def busy_items(house, history):
    """Items with enough listings and trade to have a real price."""
    return [key for key, row in house["items"].items()
            if row[2] >= 50 and row[1] >= 5000 and row[6] >= 100 and key in history["days"]["i"]]


def backtest(series, keys):
    """{verdict: [change over the next DECIDE_ON days]}, deciding each day only with what was known then."""
    results = {}
    longest = max(len(prices) for prices in series.values())
    outcomes = {key: past_outcomes(prices, DECIDE_ON) for key, prices in series.items()}
    for back in range(longest - 14, DECIDE_ON - 1, -1):  # days before the last one
        market = {}
        for key, cases in outcomes.items():
            for group, change in cases[:max(0, len(cases) - back)]:
                market.setdefault(group, []).append(change)
        for key in keys:
            prices, cases = series[key], outcomes[key]
            at = len(prices) - 1 - back
            if at < LOOK_BACK:
                continue
            group = move_group(prices, at)
            known = cases[:max(0, len(cases) - back)]
            action, _ = verdict(forecast(known, market, group, DECIDE_ON), 0, recent_waits(known))
            results.setdefault(action, []).append(prices[at + DECIDE_ON] / prices[at] - 1)
    return results


def spike_backtest(history, keys):
    """Changes over the 24 hourly prices after a spike."""
    changes = []
    for key in keys:
        prices = [v for v in history["hours"]["i"].get(key, []) if v]
        for at in range(23, len(prices) - 24):
            if prices[at] / median(prices[at - 23:at + 1]) - 1 >= SPIKE:
                changes.append(prices[at + 24] / prices[at] - 1)
    return changes


def load(name):
    shown = subprocess.run(["git", "show", f"origin/data:{name}"], cwd=ROOT, capture_output=True, check=True)
    return json.loads(shown.stdout.decode("utf-8"))


def gold(copper):
    return f"{copper / 10000:.1f}g"


def summary(changes):
    if not changes:
        return "no cases"
    return f"{len(changes)} cases, typical change {median(changes):+.1%}, rose {sum(c > 0 for c in changes) / len(changes):.0%} of the time"


def report(name, key, house, history, series, markets):
    row, prices = house["items"][key], series[key]
    hourly = [v for v in history["hours"]["i"].get(key, []) if v][-24:]
    above = row[1] / median(hourly) - 1 if hourly else 0
    forecasts = {}
    if len(prices) > LOOK_BACK:
        group = move_group(prices, len(prices) - 1)
        forecasts = {h: forecast(past_outcomes(prices, h), markets[h], group, h) for h in HORIZONS}
    waits = past_outcomes(prices, DECIDE_ON)
    action, why = verdict(forecasts.get(DECIDE_ON), above, recent_waits(waits))
    print(f"\n{name}: {action}\n  Why: {why}.")
    moved = f", {prices[-1] / prices[-1 - LOOK_BACK] - 1:+.0%} in {LOOK_BACK} days" if len(prices) > LOOK_BACK else ""
    print(f"  Now: {gold(row[1])}{moved}; {row[2]} listed, about {row[6] / 7:.0f} a day leave the auction house")
    for h, expected in forecasts.items():
        if expected:
            print(f"  In {h} day{'s' if h > 1 else ''}: about {gold(row[1] * (1 + expected[0]))} ({expected[0]:+.0%}), {expected[1]:.0%} chance of a rise")
    if waits:
        last = waits[-RECENT_WAITS:]
        print(f"  Waiting {DECIDE_ON} days paid off {sum(c > 0 for _, c in last)} of the last {len(last)} times")
    if action != "SELL NOW":
        print(f"  Sell at once if it reaches {gold(median(hourly or [row[1]]) * (1 + SPIKE))} today")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("items", nargs="*", default=DEFAULT_ITEMS)
    parser.add_argument("--check", action="store_true", help="also test the rule on past days")
    parser.add_argument("--offline", action="store_true", help="use the prices already downloaded")
    args = parser.parse_args()
    if not args.offline:
        subprocess.run(["git", "fetch", "-q", "origin", "data"], cwd=ROOT, check=True)
    house, history = load(f"h{MARKET}.json"), collect.drop_out_of_order(load(f"hist{MARKET}.json"))
    catalog = json.loads((ROOT / "site/catalog.json").read_text(encoding="utf-8"))["items"]
    ids = {item["n"].lower(): key for key, item in catalog.items()}
    wanted = {}
    for name in args.items:
        key = ids.get(name.lower())
        if key not in house["items"] or key not in history["days"]["i"]:
            sys.exit(f"No PvP Horde price history for '{name}'. Use the full item name.")
        wanted[key] = catalog[key]["n"]

    age = (time.time() - house["ts"]) / 3600
    print(f"PvP Horde prices from {age:.1f} hours ago" + (" - TOO OLD, check again later" if age > STALE_HOURS else ""))
    busy = busy_items(house, history)
    series = {key: daily_prices(history["days"]["t"], history["days"]["i"][key]) for key in {*busy, *wanted}}
    series = {key: prices for key, prices in series.items() if prices}
    markets = {h: by_group(case for key in busy if key in series for case in past_outcomes(series[key], h)) for h in HORIZONS}
    for key, name in wanted.items():
        report(name, key, house, history, series, markets)
    if args.check:
        for label, keys in [("All busy items", [k for k in busy if k in series])] + [(n, [k]) for k, n in wanted.items()]:
            print(f"\nTest on past days, {label}: change {DECIDE_ON} days after each answer")
            for action, changes in sorted(backtest(series, keys).items()):
                print(f"  {action}: {summary(changes)}")
            print(f"  SELL NOW (spike), one day later: {summary(spike_backtest(history, keys))}")
    print("\nThis is a guess from a few weeks of prices. A patch or one big seller can break it.")


if __name__ == "__main__":
    main()
