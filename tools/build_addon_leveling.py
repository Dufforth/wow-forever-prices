#!/usr/bin/env python3
"""Write the addon's LevelingData.lua: every profession recipe with its skill colors, materials
and how to learn it, plus the trainers and recipe vendors (catalog/leveling_sources.json).

    python tools/build_addon_leveling.py addon/DufforthTweaksHelper/LevelingData.lua
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_addon_crafts  # noqa: E402

PROFESSIONS = build_addon_crafts.PROFESSIONS
lua_string = build_addon_crafts.lua_string


def load_sources():
    sources = json.loads((ROOT / "catalog" / "leveling_sources.json").read_text(encoding="utf-8"))
    sources["enchants"] = json.loads((ROOT / "catalog" / "enchants.json").read_text(encoding="utf-8"))
    return sources


def enchant_rows(enchants, taken):
    """Enchanting recipes that make no item (catalog/enchants.json): product 0, cast on gear. Forever's data
    names no trainer for them, so only a starter or a formula item is a known source."""
    rows = []
    for e in enchants:
        if e["gray"] <= 0 or e["s"] in taken:
            continue
        learn = max(1, e["ri_skill"])
        yellow = max(e["yellow"], learn)
        rows.append({"spell": e["s"], "prof": PROFESSIONS.index("Enchanting") + 1, "learn": learn, "yellow": yellow,
                     "gray": max(e["gray"], yellow), "product": 0, "count": 1, "sell": 0, "name": e["n"],
                     "how": "s" if e["acquire"] == 1 else "i" if e["ri"] else "?", "ri": e["ri"],
                     "mats": e["reagents"], "rod": e["rod"]})
    return rows


def how_to_learn(recipe, sources):
    """t: trainer, s: comes with the profession, v: recipe sold by a vendor, i: recipe item
    (drop, quest...), ?: not known. Forever's own client data decides what comes with the profession (user,
    2026-11-14: the guess "a skill-1 trainer recipe is a starter" made Elixir of Minor Strength free in Forever)."""
    spell, item = str(recipe["s"]), recipe.get("ri")
    acquire = (sources.get("forever", {}).get(spell) or [None])[0]
    if acquire == 1:
        return "s"  # learned with the profession in Forever
    if acquire == 3:
        return "?"  # not a recipe you learn in Forever (an on-use effect, or taken out)
    # Forever's own source beats a Classic trainer matched by name (user, 2026-11-29: "yelmak is not teaching me the
    # recipe": Troll's Blood Elixir is a recipe item in Forever).
    origin = recipe.get("o") or []
    item_only = bool(item and origin and "trainer" not in origin and "unknown" not in origin)
    if spell in sources["trainers"] and not item_only:
        return "t"
    if item and str(item) in sources["vendors"]:
        return "v"
    if item:
        return "i"
    if "trainer" in recipe["o"]:
        return "t"
    return "?"


def recipe_rows(catalog, sources):
    """{spell, prof, learn, yellow, gray, product, count, sell, name, how, recipe item, materials}"""
    rows = []
    for r in catalog["recipes"]:
        if r["p"] not in PROFESSIONS:
            continue
        gray = sources["gray"].get(str(r["s"])) or 0
        yellow = r.get("y") or 0
        if gray <= 0:
            continue  # gives no skill
        learn = max(1, r["sk"] or 1)
        f = sources.get("forever", {}).get(str(r["s"]))
        if f:  # Forever's own learn skill and colours win over Classic's
            learn = f[1] if f[1] > 1 else learn
            yellow = f[2] or yellow
        yellow = max(yellow, learn)
        gray = max(gray, yellow)
        product = catalog["items"].get(str(r["i"]), {})
        rows.append({"spell": r["s"], "prof": PROFESSIONS.index(r["p"]) + 1, "learn": learn, "yellow": yellow, "gray": gray,
                     "product": r["i"], "count": r.get("c") or 1, "sell": int(product.get("sell") or 0), "name": r["n"],
                     "how": how_to_learn(r, sources), "ri": r.get("ri") or 0, "mats": r["r"]})
    rows.extend(enchant_rows(sources.get("enchants") or [], {row["spell"] for row in rows}))
    rows.sort(key=lambda row: (row["prof"], row["learn"], row["spell"]))
    return rows


def leveling_ids(catalog=None, sources=None):
    """Items the Leveling tab wants auction prices for: materials, products and recipe items."""
    catalog = catalog or build_addon_crafts.load_catalog()
    sources = sources or load_sources()
    ids = set()
    for row in recipe_rows(catalog, sources):
        if row["product"]:
            ids.add(row["product"])
        if row["ri"]:
            ids.add(row["ri"])
        ids.update(m[0] for m in row["mats"])
    return ids


def load_ranks():
    return json.loads((ROOT / "catalog" / "rank_trainers.json").read_text(encoding="utf-8"))["ranks"]


def rank_lines(ranks):
    """The next rank at each cap, by profession (catalog/rank_trainers.json)."""
    out = ["-- [profession] = {[cap] = {how (t trainer, b book, q quest), level, skill, book or quest,",
           "--   {name, side, zone, x, y, map, cost}, ...}}",
           "DufforthTweaksHelperLevelRanks = {"]
    for profession, caps in ranks.items():
        rows = []
        for cap, r in caps.items():
            places = ",".join(
                f'{{{lua_string(p["name"])},"{p["side"]}",{lua_string(p["zone"])},{"nil" if p["x"] is None else p["x"]},'
                f'{"nil" if p["y"] is None else p["y"]},{p["map"]},{p["cost"]}}}' for p in r["places"])
            rows.append(f'[{cap}]={{"{r["how"]}",{r["level"]},{r["skill"]},{lua_string(r.get("name", ""))},{places}}}')
        out.append(f'[{lua_string(profession)}]={{{",".join(rows)}}},')
    out.append("}")
    return out


def lua(catalog, sources):
    out = ["-- Generated by tools/build_addon_leveling.py from the Forever Prices page's game data.",
           "-- Recipes: {spell, profession, learn skill, yellow, gray, product, count, product vendor price,",
           "--   name, how to learn (t trainer, s with the profession, v vendor recipe, i recipe item, ? unknown),",
           "--   recipe item, {material, count, ...}, rod}. Product 0: an enchant cast on gear. Trainers and vendors: Classic estimates (CMaNGOS).",
           "DufforthTweaksHelperLevelRecipes = {"]
    for row in recipe_rows(catalog, sources):
        mats = ",".join(f"{m},{c}" for m, c in row["mats"])
        rod = f',{row["rod"]}' if row.get("rod") else ""
        out.append(f'{{{row["spell"]},{row["prof"]},{row["learn"]},{row["yellow"]},{row["gray"]},{row["product"]},{row["count"]},'
                   f'{row["sell"]},{lua_string(row["name"])},"{row["how"]}",{row["ri"]},{{{mats}}}{rod}}},')
    out.append("}")
    out.append("-- {name, title, side (A, H or both), zone, x, y}")
    out.append("DufforthTweaksHelperLevelNPCs = {")
    for name, title, side, zone, x, y in sources["npcs"]:
        out.append(f'{{{lua_string(name)},{lua_string(title)},"{side}",{lua_string(zone or "")},{x if x is not None else "nil"},{y if y is not None else "nil"}}},')
    out.append("}")
    out.append("-- [recipe spell] = {npc, training cost, skill needed, ...}")
    out.append("DufforthTweaksHelperLevelTrainers = {")
    for spell, rows in sources["trainers"].items():
        out.append(f"[{spell}]={{" + ",".join(f"{npc + 1},{cost},{skill}" for npc, cost, skill in rows) + "},")
    out.append("}")
    out.append("-- [recipe item] = {npc, price, limited supply (1/0), ...}")
    out.append("DufforthTweaksHelperLevelVendors = {")
    for item, rows in sources["vendors"].items():
        out.append(f"[{item}]={{" + ",".join(f"{npc + 1},{price},{limited}" for npc, price, limited in rows) + "},")
    out.append("}")
    out.extend(rank_lines(load_ranks()))
    talk = json.loads((ROOT / "catalog" / "rank_trainers.json").read_text(encoding="utf-8")).get("talkFrom", {})
    out.append("-- Trainers who only train from this skill: {[name] = skill}")
    out.append("DufforthTweaksHelperLevelTalk = {" + ",".join(f"[{lua_string(n)}]={s}" for n, s in sorted(talk.items())) + "}")
    return "\n".join(out) + "\n"


def main(path):
    catalog, sources = build_addon_crafts.load_catalog(), load_sources()
    text = lua(catalog, sources)
    Path(path).write_text(text, encoding="utf-8", newline="\n")
    print(f"{path}: {len(recipe_rows(catalog, sources))} recipes, {len(sources['trainers'])} trained, "
          f"{len(sources['vendors'])} recipe items sold, {len(text) // 1024} KB")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "addon" / "DufforthTweaksHelper" / "LevelingData.lua"))
