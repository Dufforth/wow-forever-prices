#!/usr/bin/env python3
"""Build catalog/rank_trainers.json: who gives each profession's next rank (the cap you're at ->
Journeyman, Expert, Artisan): trainers, and where it's a book or a quest instead (Cooking, First Aid).

Data: the CMaNGOS Classic 1.12 database (github.com/cmangos/classic-db, GPL-3.0), places computed like
catalog/build_leveling_sources.py. Forever's moves are cross-checked against QuestieDB by hand.

    python catalog/build_rank_trainers.py --cache DIR [--commit SHA]
"""
import argparse
import csv
import gzip
import json
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_farm  # noqa: E402
import build_leveling_sources as sources  # noqa: E402

TABLES = ("creature_template", "creature", "npc_trainer", "npc_trainer_template", "npc_vendor", "item_template",
          "quest_template", "creature_questrelation", "creature_involvedrelation", "gossip_menu", "conditions")
CAP_OF = {50: 75, 125: 150, 200: 225}  # skill a rank asks for -> the cap you're leaving
# Rank spells the database gives no level requirement (First Aid Journeyman, Artisan Tailor).
NO_LEVEL = {3280, 12181}
# Ranks that aren't taught: {profession: {cap: (how, level, skill, name, who)}}; who = item sold or quest giver.
OTHER = {
    "Cooking": {150: ("b", 0, 125, "Expert Cookbook", ()),
                225: ("q", 35, 225, "Clamlette Surprise", ("Dirge Quikcleave",))},
    "First Aid": {150: ("b", 0, 125, "Expert First Aid - Under Wraps", ()),
                  225: ("q", 35, 225, "Triage", ("Doctor Gregory Victor", "Doctor Gustaf VanHowzen"))},
}


def build(tables, wago):
    as_dicts, num = build_farm.as_dicts, build_farm.num
    find = build_farm.zone_finder(wago["UiMapAssignment"], wago["UiMap"],
                                  {int(r["ID"]): r["MapName_lang"] for r in wago["Map"]},
                                  build_farm.labelled_spots(tables, build_farm.area_zones(wago["AreaTable"])))
    maps = {}
    for r in wago["UiMap"]:
        name, map_id = r["Name_lang"], int(r["ID"])
        if 1400 <= map_id < 1500:  # the Classic world maps
            maps.setdefault(name, map_id)
    factions = {int(r["ID"]): r for r in wago["FactionTemplate"]}
    templates = {int(r["Entry"]): r for r in as_dicts(tables["creature_template"])}
    spawns = defaultdict(list)
    for r in as_dicts(tables["creature"]):
        spawns[int(r["id"])].append((int(num(r["map"])), num(r["position_x"]), num(r["position_y"])))

    def place(entry, cost=0):
        t = templates[entry]
        spot = spawns.get(entry) and build_farm.place_of(
            spawns[entry], lambda m, x, y, level=None: find(m, x, y, level, prefer_city=True),
            (num(t["MinLevel"]) + num(t["MaxLevel"])) / 2)
        if not spot:
            return None
        zone, x, y = spot[0], spot[1], spot[2]
        return {"npc": entry, "name": t["Name"], "side": sources.side_of(factions.get(int(num(t["Faction"])))),
                "zone": zone or "", "x": x, "y": y, "map": maps.get(zone, 0), "cost": cost}

    rows = defaultdict(list)
    for r in as_dicts(tables["npc_trainer"]):
        rows[int(r["entry"])].append(r)
    template_rows = defaultdict(list)
    for r in as_dicts(tables["npc_trainer_template"]):
        template_rows[int(r["entry"])].append(r)
    ranks = defaultdict(dict)
    for entry, t in sorted(templates.items()):
        template = int(num(t.get("TrainerTemplateId")))
        for r in rows.get(entry, []) + (template_rows.get(template, []) if template else []):
            profession = sources.PROFESSIONS.get(int(num(r["reqskill"])))
            skill, level = int(num(r["reqskillvalue"])), int(num(r.get("reqlevel")))
            cap = CAP_OF.get(skill)
            if not profession or not cap or not (level > 0 or int(num(r["spell"])) in NO_LEVEL):
                continue
            spot = place(entry, int(num(r["spellcost"])))
            if not spot:
                continue
            level = level or {75: 10, 150: 20, 225: 35}[cap] if int(num(r["spell"])) != 3280 else 0
            rank = ranks[profession].setdefault(str(cap), {"how": "t", "level": level, "skill": skill, "places": []})
            if all(p["npc"] != entry for p in rank["places"]):
                rank["places"].append(spot)

    items = {r["name"]: r for r in as_dicts(tables["item_template"])}
    by_name = {t["Name"]: entry for entry, t in sorted(templates.items(), reverse=True)}
    for profession, caps in OTHER.items():
        for cap, (how, level, skill, name, who) in caps.items():
            if how == "b":
                item = items[name]
                found = [place(int(r["entry"]), int(num(item["BuyPrice"]))) for r in as_dicts(tables["npc_vendor"])
                         if int(num(r["item"])) == int(item["entry"])]
            else:
                found = [place(by_name[n]) for n in who]
            ranks[profession][str(cap)] = {"how": how, "level": level, "skill": skill, "name": name,
                                           "places": [p for p in found if p]}
    return {p: dict(sorted(c.items(), key=lambda kv: int(kv[0]))) for p, c in sorted(ranks.items())}


def talk_from(tables):
    """{NPC name: skill} for trainers who only talk training from that skill: their greeting changes at nothing but
    1 and 200 (Rogvar; user, 2026-11-29: "i cannot interact with him due my alchemy lvel 195")."""
    as_dicts, num = build_farm.as_dicts, build_farm.num
    conditions = {c["condition_entry"]: c for c in as_dicts(tables["conditions"])}
    menus = defaultdict(set)
    for g in as_dicts(tables["gossip_menu"]):
        c = conditions.get(g.get("condition_id"))
        if c and c["type"] == "7" and int(num(c["value1"])) in sources.PROFESSIONS:
            menus[g["entry"]].add(int(num(c["value2"])))
    return {t["Name"]: 200 for t in as_dicts(tables["creature_template"]) if menus.get(t.get("GossipMenuId")) == {1, 200}}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--cache", type=Path, required=True, help="folder with (or for) the downloads")
    parser.add_argument("--commit", help="classic-db commit (default: the one leveling_sources.json used)")
    args = parser.parse_args()
    used = json.loads((ROOT / "catalog" / "leveling_sources.json").read_text(encoding="utf-8"))["source"]
    commit, version = args.commit or used["commit"], used["build"]
    raw = build_farm.fetch(f"https://raw.githubusercontent.com/{build_farm.DB_REPO}/{commit}/{build_farm.DB_FILE}",
                           args.cache / f"classicdb-{commit[:10]}.sql.gz", binary=True)
    tables = build_farm.read_dump(gzip.decompress(raw).decode("utf-8", errors="replace"), TABLES)
    wago = {}
    for name in ("FactionTemplate", "UiMapAssignment", "UiMap", "Map", "AreaTable"):
        text = build_farm.fetch(f"{build_farm.WAGO}/db2/{name}/csv?build={version}", args.cache / f"{name}-{version}.csv")
        wago[name] = list(csv.DictReader(text.splitlines()))
    ranks = build(tables, wago)
    out = ROOT / "catalog" / "rank_trainers.json"
    data = {"source": {"db": build_farm.DB_REPO, "commit": commit, "build": version}, "ranks": ranks, "talkFrom": talk_from(tables)}
    out.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    for profession, caps in ranks.items():
        print(profession, {cap: (r["how"], r["level"], r["skill"], len(r["places"])) for cap, r in caps.items()})


if __name__ == "__main__":
    main()
