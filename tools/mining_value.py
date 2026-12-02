"""Where to stand and mine on WoW Forever: places with many ore spawn points close together, valued at auction house
prices. Writes reports/mining-spots.md and one picture per listed spot. WoW Forever data only:

- spawn points, node contents and Mining skill: the WoW Forever object pages of wowhead.com, saved to a local JSON
  {object id: {mapper: {area: [{uiMapId, uiMapName, coords}]}, skill, total, loot: [{id, name, count, lo, hi, outof}]}}.
  It is Wowhead's data: keep that file, and the addon's
  MiningData.lua built from it, out of the repository and the download (user, 2026-11-30).
- zone sizes and Alliance zones: the Forever client tables (wago.tools).
- prices: the `data` branch's Forever house files.

Usage: python tools/mining_value.py <wowhead json> <wago csv folder> <prices.json> [more prices.json ...]
The first price file ranks the spots. Add `--addon <MiningData.lua>` for the addon's spot list, and `--guides <RXPGuides/Guides/forever>` so it has zone
levels.
"""
import csv
import json
import math
import re
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
REPORT = ROOT / "reports" / "mining-spots.md"
PICTURES = ROOT / "reports" / "mining-spots"
BUILD = "1.60.1.71139"
RADII = (60, 100, 150)
RANK_RADIUS = 100
SAME_NODE = 15  # yards: players report one node a few yards apart
APART = 250  # yards between two listed spots of a zone
TOP = 5
# The client calls these contested, but their town is Alliance (user, 2026-11-29: "too many alliance places")
ALLIANCE_TOWNS = ("Redridge Mountains", "Duskwood", "Wetlands")
# zone: words RestedXP's guide names use for it, where they differ from the zone's name
ZONE_WORDS = {
    "Hillsbrad Foothills": ("Hillsbrad",), "Arathi Highlands": ("Arathi",), "Redridge Mountains": ("Redridge",),
    "Alterac Mountains": ("Alterac",), "Stranglethorn Vale": ("Stranglethorn", "STV"), "The Barrens": ("Barrens",),
    "Silverpine Forest": ("Silverpine",), "Elwynn Forest": ("Elwynn",), "Dustwallow Marsh": ("Dustwallow",),
    "Thousand Needles": ("Thousand Needles", "Shimmering Flats"),
    "Western Plaguelands": ("Western PL", "Western Plaguelands", "Western/Eastern", "WPL"),
    "Eastern Plaguelands": ("Eastern PL", "Eastern Plaguelands", "Western/Eastern"),
}
ADDON_TOP = 12  # spots per skill band in the addon's list
AH_CUT = 0.95
# ore: object ids; the first is the ordinary node, whose contents and skill are used
ORES = {
    "Copper": (1731, 2055, 3763, 103713, 562111),
    "Tin": (1732, 2054, 3764, 103711),
    "Silver": (1733, 105569, 73940),
    "Iron": (1735,),
    "Gold": (1734, 150080, 73941),
    "Mithril": (2040, 150079, 176645, 123310),
    "Truesilver": (2047, 150081, 123309),
    "Dark Iron": (165658,),
    "Thorium": (324, 150082, 176643, 123848),
    "Rich Thorium": (175404, 177388),
    "Heavy Thorium": (566779,),
}
SKILL_BANDS = (124, 174, 229, 244, 300)


def item_price(row, vendor):
    """Copper one item brings: the 7-day average (else today's market) minus the cut, or the vendor if better.
    A price row is [lowest, market, listed, -, day avg, 7-day avg, sold in 7 days]."""
    auction = 0
    if row and row[6]:
        auction = round((row[5] or row[1] or row[0] or 0) * AH_CUT)
    return max(auction, vendor or 0)


def node_value(loot, prices):
    """Average copper from mining a node once. loot rows: item id, times seen, stack range, out of how many mines."""
    return round(sum(r["count"] / r["outof"] * (r["lo"] + r["hi"]) / 2 * prices.get(r["id"], 0)
                     for r in loot if r["count"] > 0 and r["outof"]))


def point_value(ores, values, mined, skill):
    """Expected worth, to a miner of `skill`, of the node at a point that can hold any of `ores`. Each ore is as
    likely as how often players mined it; `skills` come with the values: values[ore] = (copper, skill needed)."""
    total = sum(mined[o] for o in ores)
    return round(sum(mined[o] / total * values[o][0] for o in ores if values[o][1] <= skill))


def merge_nodes(by_ore):
    """[(x, y)], [set of ores] from {ore: [(x, y) yards]}: reports within SAME_NODE are one spawn point."""
    places, ores = [], []
    for ore, points in by_ore.items():
        for p in points:
            for i, o in enumerate(places):
                if math.hypot(p[0] - o[0], p[1] - o[1]) <= SAME_NODE:
                    ores[i].add(ore)
                    break
            else:
                places.append((float(p[0]), float(p[1])))
                ores.append({ore})
    return places, ores


def _centre(points):
    """About the centre of the smallest circle around the points (the shortest farthest walk)."""
    c = points.mean(axis=0)
    for i in range(1, 200):
        far = points[np.argmax(((points - c) ** 2).sum(axis=1))]
        c = c + (far - c) / (i + 1)
    return c


def best_spots(places, values, top=TOP):
    """Standing places in one zone, most valuable first. places: spawn points in yards; values: their worth."""
    places, values = np.array(places, float).reshape(-1, 2), np.array(values, float)

    def near(c):
        return np.hypot(*(places - c).T) <= RANK_RADIUS

    candidates = {}
    for i, a in enumerate(places):
        for b in places[i + 1:]:
            if math.hypot(*(a - b)) <= 2 * RANK_RADIUS:
                for start in ((a + b) / 2, a):
                    inside = near(start)
                    if inside.sum() >= 2:
                        candidates.setdefault(inside.tobytes(), inside)
    ranked = []
    for inside in candidates.values():
        c = _centre(places[inside])
        reach = near(c)
        if reach.sum() >= 2:
            walk = np.hypot(*(places[reach] - c).T).max()
            ranked.append((float(values[reach].sum()), -float(walk), float(c[0]), float(c[1])))
    spots = []
    for value, walk, x, y in sorted(ranked, reverse=True):
        if len(spots) == top or value <= 0:
            break
        if any(math.hypot(x - o["x"], y - o["y"]) < APART for o in spots):
            continue
        d = np.hypot(*(places - (x, y)).T)
        spots.append({"x": x, "y": y, "value": value, "walk": -walk,
                      "points": {r: int((d <= r).sum()) for r in RADII}, "inside": d <= RANK_RADIUS})
    return spots


# ---- the addon's spot list ----------------------------------------------------------

def zone_levels(zones, guide_names, quests):
    """{zone: (low, high)} from RestedXP's Forever guide names ("30-33 Hillsbrad/Arathi", CC BY-NC-SA), else the
    levels of Forever's own quests there (QuestieDB, GPL-3.0). Zones neither names are left out."""
    guides = []
    for name in guide_names:
        m = re.match(r"(\d+)-(\d+) (.+)", name)
        if m and not re.search(r"AoE|ADV|LAUNCH", name):
            guides.append((int(m[1]), int(m[2]), m[3]))
    out = {}
    for zone in zones:
        words = ZONE_WORDS.get(zone, (zone,))
        found = [(lo, hi) for lo, hi, text in guides if any(w in text for w in words)]
        if not found:
            found = [(q["level"], q["level"]) for q in quests if q.get("zone") == zone and q.get("level")]
        if found:
            out[zone] = (min(f[0] for f in found), max(f[1] for f in found))
    return out


def read_levels(zones, guides):
    names = []
    for f in Path(guides).rglob("*.lua"):
        names += re.findall(r"^#name (.+?)\s*$", f.read_text(encoding="utf-8", errors="replace"), re.M)
    quests = json.loads((ROOT / "catalog" / "forever_questie_quests.json").read_text(encoding="utf-8"))["quests"]
    return zone_levels(zones, names, quests)


def zone_side(zone, alliance, horde):
    """"A" or "H" for one faction's zones, None for the rest."""
    if zone in alliance or zone in ALLIANCE_TOWNS:
        return "A"
    return "H" if zone in horde else None


def best_per_side(found, top, side_of):
    """The best `top` of all, plus the best `top` each faction can use without the other's zones (best first in,
    best first out)."""
    keep = set(range(min(top, len(found))))
    for enemy in ("A", "H"):
        keep.update([i for i, f in enumerate(found) if side_of(f) != enemy][:top])
    return [found[i] for i in sorted(keep)]


def spot_ores(ores, inside, mined):
    """{ore: [nodes of it to expect if every point in the circle held one, spawn points that can hold it]}."""
    out = {}
    for here, near in zip(ores, inside):
        if not near:
            continue
        total = sum(mined[o] for o in here)
        for o in here:
            entry = out.setdefault(o, [0.0, 0])
            entry[0] += mined[o] / total
            entry[1] += 1
    return {o: [round(w, 2), n] for o, (w, n) in out.items()}


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, dict):
        return "{" + ",".join(f"[{lua_value(k)}]={lua_value(x)}" for k, x in v.items()) + "}"
    return "{" + ",".join(lua_value(x) for x in v) + "}"


def write_addon(path, main_node, mined, merged, size_of, ui_of, alliance, horde, values, guides):
    """MiningData.lua: per skill band the best spots, node contents (priced in game) and the ore object ids."""
    spots = {}
    for level in SKILL_BANDS:
        found = []
        for zone, (places, ores) in merged.items():
            worth = [point_value(o, values, mined, level) for o in ores]
            found += [(s["value"], zone, s) for s in best_spots(places, worth, top=3)]
        ranked = sorted(found, key=lambda f: -f[0])
        for _, zone, s in best_per_side(ranked, ADDON_TOP, lambda f: zone_side(f[1], alliance, horde)):
            if any(z == zone and math.hypot(s["x"] - o["x"], s["y"] - o["y"]) < APART / 2 for z, o in spots.values()):
                continue
            spots[zone, round(s["x"]), round(s["y"])] = (zone, s)
    rows = []
    levels = read_levels({zone for zone, _ in spots.values()}, guides) if guides else {}
    for zone, s in spots.values():
        (w, h), ores = size_of[zone], merged[zone][1]
        row = {"zone": zone, "map": ui_of[zone], "x": round(s["x"] / w * 100, 1), "y": round(s["y"] / h * 100, 1),
               "points": s["points"][RANK_RADIUS], "ores": spot_ores(ores, s["inside"], mined)}
        side = zone_side(zone, alliance, horde)
        if side:
            row["side"] = side
        if zone in levels:
            row["low"], row["high"] = levels[zone]
        rows.append(row)
    ore_rows = [{"name": ore, "skill": node["skill"], "icon": max((r for r in node["loot"] if r["name"].endswith("Ore")),
                                                              key=lambda r: r["count"])["id"],
                 "loot": [[r["id"], round(r["count"] / r["outof"] * (r["lo"] + r["hi"]) / 2, 4)]
                          for r in node["loot"] if r["outof"] and r["count"] / r["outof"] >= 0.005]}
                for ore, node in main_node.items()]
    data = {"objects": {i: ore for ore, ids in ORES.items() for i in ids}, "ores": ore_rows, "spots": rows}
    Path(path).write_text(ADDON_HEADER + "DufforthTweaksHelperMiningData = " + lua_value(data)
                          .replace("},{", "},\n{") + "\n", encoding="utf-8")
    print(path, len(rows), "spots")


ADDON_HEADER = """-- Built on this PC by tools/install_addon.py: do not edit, commit or publish. Spawn points, node contents and
-- skill come from the WoW Forever pages of wowhead.com (Wowhead's data, for personal use); zone levels from RestedXP
-- Guides' guide names and QuestieDB.
"""


# ---- loading ------------------------------------------------------------------------

def _table(folder, name):
    with open(Path(folder) / f"{name}-{BUILD}.csv", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def zone_sizes(tables):
    """{UiMap id: (name, (width, height) in yards)} for outdoor zone maps."""
    names = {int(r["ID"]): r["Name_lang"] for r in _table(tables, "UiMap") if r["Type"] == "3"}
    out = {}
    for r in sorted(_table(tables, "UiMapAssignment"), key=lambda r: int(r["OrderIndex"])):
        ui = int(r["UiMapID"])
        width = float(r["Region_4"]) - float(r["Region_1"])
        height = float(r["Region_3"]) - float(r["Region_0"])
        if ui in names and ui not in out and width > 0 and height > 0:
            out[ui] = (names[ui], (width, height))
    return out


def faction_zones(tables, mask):
    """Zones the client gives one faction (AreaTable FactionGroupMask: 2 Alliance, 4 Horde)."""
    return {r["AreaName_lang"] for r in _table(tables, "AreaTable")
            if r["ParentAreaID"] == "0" and r["FactionGroupMask"] == mask}


def read_nodes(objects, sizes):
    """{zone: {ore: [(x, y) yards]}} and {zone: size}."""
    zones, size_of = {}, {}
    for ore, ids in ORES.items():
        for id_ in ids:
            mapper = (objects.get(str(id_)) or {}).get("mapper") or {}
            for floors in mapper.values():
                for floor in floors if isinstance(floors, list) else floors.values():
                    if floor.get("uiMapId") not in sizes:
                        continue  # dungeons and maps without a zone map
                    zone, (w, h) = sizes[floor["uiMapId"]]
                    size_of[zone] = (w, h)
                    zones.setdefault(zone, {}).setdefault(ore, []).extend(
                        (x * w / 100, y * h / 100) for x, y in floor.get("coords") or [])
    return zones, size_of


# ---- report ---------------------------------------------------------------------------

def money(copper):
    if copper >= 10000:
        return f"{copper / 10000:.1f}g"
    return f"{copper / 100:.0f}s"


def picture(path, title, spot, places):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(4, 4), dpi=100)
    reach = RADII[-1] + 30
    p = np.array(places) - (spot["x"], spot["y"])
    p = p[(np.abs(p) <= reach).all(axis=1)]
    ax.scatter(p[:, 0], p[:, 1], c="#2a78d6", marker="s", s=40, label="ore spawn point")
    ax.scatter([0], [0], c="black", marker="X", s=70, label="stand here")
    for r in RADII:
        ax.add_patch(plt.Circle((0, 0), r, fill=False, color="#bbbbbb", lw=0.8))
        ax.text(0, r, f"{r} yd", fontsize=6, ha="center", va="bottom", color="#777777")
    ax.set_xlim(-reach, reach)
    ax.set_ylim(reach, -reach)  # map north is up
    ax.set_aspect("equal")
    ax.set_title(title, fontsize=9)
    ax.tick_params(labelsize=6)
    ax.legend(fontsize=6, loc="upper left")
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


def load(wowhead, tables, price_files):
    """Everything both the report and the addon's list are made from."""
    objects = json.loads(Path(wowhead).read_text(encoding="utf-8"))
    if isinstance(objects, str):
        objects = json.loads(objects)
    zones, size_of = read_nodes(objects, zone_sizes(tables))
    alliance, horde = faction_zones(tables, "2"), faction_zones(tables, "4")
    catalog = json.loads((ROOT / "site" / "catalog.json").read_text(encoding="utf-8"))["items"]
    main_node = {ore: objects[str(ids[0])] for ore, ids in ORES.items()}
    skill = {ore: node["skill"] for ore, node in main_node.items()}
    mined = {ore: sum((objects.get(str(i)) or {}).get("total") or 0 for i in ids) for ore, ids in ORES.items()}

    markets = []
    for f in price_files:
        rows = json.loads(Path(f).read_text(encoding="utf-8-sig"))["items"]
        prices = {r["id"]: item_price(rows.get(str(r["id"])), (catalog.get(str(r["id"])) or {}).get("sell"))
                  for node in main_node.values() for r in node["loot"]}
        values = {ore: (node_value(node["loot"], prices), skill[ore]) for ore, node in main_node.items()}
        markets.append((Path(f).stem.split(".")[1], prices, values))
    merged = {zone: merge_nodes(by_ore) for zone, by_ore in zones.items()}
    return {"size_of": size_of, "alliance": alliance, "horde": horde, "main_node": main_node, "skill": skill,
            "mined": mined, "markets": markets, "merged": merged,
            "ui_of": {name: ui for ui, (name, _) in zone_sizes(tables).items()}}


def build_addon(wowhead, tables, prices, addon, guides=None, data=None):
    """Write only the addon's spot list."""
    d = data or load(wowhead, tables, [prices])
    write_addon(addon, d["main_node"], d["mined"], d["merged"], d["size_of"], d["ui_of"], d["alliance"], d["horde"],
                d["markets"][0][2], guides)


def main(wowhead, tables, *price_files, addon=None, guides=None):
    data = load(wowhead, tables, price_files)
    size_of, alliance, main_node, skill, mined, markets, merged = (
        data[k] for k in ("size_of", "alliance", "main_node", "skill", "mined", "markets", "merged"))
    market, prices, values = markets[0]

    out = [HEADER.format(market=market)]
    out.append("## What mining one node brings\n\n| Node | Mining skill | " + " | ".join(f"{m[0]} Horde" for m in markets)
               + " | Mines counted | Best contents (average per mine) |\n|---|---|" + "---|" * len(markets) + "---|---|")
    for ore, node in main_node.items():
        top = sorted((r for r in node["loot"] if r["outof"]),
                     key=lambda r: -r["count"] / r["outof"] * prices[r["id"]])[:3]
        parts = ", ".join(f"{r['count'] / r['outof'] * (r['lo'] + r['hi']) / 2:.2f} {r['name']}" for r in top)
        row = (f"| {ore} | {skill[ore]} | " + " | ".join(money(m[2][ore][0]) for m in markets)
               + f" | {node['total']:,} | {parts} |")
        out.append(row)
        print(row)

    if addon:
        build_addon(wowhead, tables, None, addon, guides, data)
    drawn = {}
    for old in PICTURES.glob("*.png") if PICTURES.exists() else ():
        old.unlink()
    PICTURES.mkdir(parents=True, exist_ok=True)

    def section(title, level, keep=lambda kinds: True):
        found = []
        for zone, (places, ores) in merged.items():
            worth = [point_value(o, values, mined, level) for o in ores]
            for s in best_spots(places, worth, top=TOP * 3):
                kinds = {}
                for o, here in zip(ores, s["inside"]):
                    for ore in o if here else ():
                        if skill[ore] <= level:
                            kinds[ore] = kinds.get(ore, 0) + 1
                if keep(kinds):
                    found.append(dict(s, zone=zone, kinds=kinds, share=s["value"] / sum(worth), places=places))
        found.sort(key=lambda s: -s["value"])
        out.append(f"\n## {title}\n\n| # | Zone | Stand at | Value in 100 yd | Spawn points 60 / 100 / 150 yd | "
                   "Farthest walk | Ore types (points in 100 yd) | Share of zone's value | Picture |\n"
                   "|---|---|---|---|---|---|---|---|---|")
        print("==", title)
        for n, s in enumerate(found[:TOP], 1):
            zone, (w, h) = s["zone"], size_of[s["zone"]]
            at = f"{s['x'] / w * 100:.1f}, {s['y'] / h * 100:.1f}"
            if (zone, at) not in drawn:
                drawn[zone, at] = f"spot-{len(drawn) + 1}.png"
                picture(PICTURES / drawn[zone, at], f"{zone} {at}", s, s["places"])
            kinds = ", ".join(f"{o} {s['kinds'][o]}" for o in ORES if o in s["kinds"])
            shown = f"{zone} (Alliance zone)" if zone in alliance else zone
            p = s["points"]
            row = (f"| {n} | {shown} | {at} | {money(s['value'])} | {p[60]} / {p[100]} / {p[150]} | "
                   f"{s['walk']:.0f} yd | {kinds} | {s['share']:.0%} |")
            out.append(row + f" [view](mining-spots/{drawn[zone, at]}) |")
            print(row)

    for level in SKILL_BANDS:
        section(f"Best spots with Mining {level}", level)
    section("Most variety: 5 or more ore types", SKILL_BANDS[-1], lambda kinds: len(kinds) >= 5)
    REPORT.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(REPORT, len(drawn), "pictures")


HEADER = """# Mining spots by auction house value (WoW Forever, Horde)

Ranked with **{market} Horde** prices: 7-day average after the 5% cut, or the vendor price when that is higher or the
item did not sell in 7 days.

## Read this first

- **Value in 100 yd** is what the spawn points around you would bring if each held a node once. Use it to compare
  spots; it is **not gold per hour**. Only some points hold a node at a time, and where respawns appear is not known
  for Forever. "Share of zone's value" is how much of the zone's total sits in your circle.
- **Mobs are not in this report.** There is no confirmed Forever source for them here, so look around before settling.
- Spawn points are where Wowhead's players reported a node; reports within 15 yd count as one point. Caves, cliffs
  and other players are not seen. Not checked in game.
- A point that can hold several ores counts each by how often players have mined it.
- "With Mining N" counts only the ores that skill can mine.

Sources: spawn points, node contents and skill from the WoW Forever pages of <https://www.wowhead.com/forever>
(Wowhead's data, for personal use: check their terms before publishing this report); zones from the Forever client
tables (<https://wago.tools>); prices from this project's `data` branch. Rebuild with `tools/mining_value.py`.
"""


if __name__ == "__main__":
    args = sys.argv[1:]
    options = {}
    for flag in ("--addon", "--guides"):
        if flag in args:
            at = args.index(flag)
            options[flag[2:]] = args[at + 1]
            del args[at:at + 2]
    main(*args, **options)
