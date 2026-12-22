#!/usr/bin/env python3
"""Write catalog/enchants.json: the Enchanting recipes that make no item (they enchant gear).

build_catalog.py keeps only recipes with a created item, so the Leveling tab never saw these.
From the Forever client's own tables; what a table does not say (a trainer) stays unsaid.

    python catalog/build_enchants.py [--cache DIR] [--build 1.60.1.71139]
"""
import argparse
import json
from pathlib import Path

from build_catalog import newest_build, number, read_table, recipe_items

OUT = Path(__file__).resolve().parent / "enchants.json"
ENCHANTING = 333
ENCHANT_ITEM = 53  # SpellEffect.Effect
TABLES = ("SkillLineAbility", "SpellEffect", "SpellReagents", "SpellTotems", "SpellName", "ItemSparse", "Item",
          "ItemEffect", "ItemXItemEffect")
# The rod of each SpellTotems category, lowest first.
RODS = (6218, 6339, 11130, 11145, 16207)


def enchants(tables):
    items = {number(r, "ID"): {"cl": number(r, "ClassID")} for r in tables["Item"]}
    sparse = {number(r, "ID"): r for r in tables["ItemSparse"]}
    names = {number(r, "ID"): r["Name_lang"] for r in tables["SpellName"]}
    enchanting = {number(r, "SpellID") for r in tables["SpellEffect"] if number(r, "Effect") == ENCHANT_ITEM}
    totems = {number(r, "SpellID"): number(r, "RequiredTotemCategoryID_0") for r in tables["SpellTotems"]}
    reagents = {number(r, "SpellID"): [[number(r, f"Reagent_{i}"), number(r, f"ReagentCount_{i}")]
                                       for i in range(8) if number(r, f"Reagent_{i}") > 0]
                for r in tables["SpellReagents"]}
    formulas = recipe_items(tables, items)
    rods = {number(sparse[r], "TotemCategoryID"): r for r in RODS if r in sparse}
    out = []
    for row in tables["SkillLineAbility"]:
        spell = number(row, "Spell")
        if number(row, "SkillLine") != ENCHANTING or spell not in enchanting or not reagents.get(spell):
            continue
        formula = formulas.get(spell, 0)
        out.append({"s": spell, "n": names.get(spell, ""), "yellow": number(row, "TrivialSkillLineRankLow"),
                    "gray": number(row, "TrivialSkillLineRankHigh"), "reagents": reagents[spell], "ri": formula,
                    "ri_skill": number(sparse.get(formula, {}), "RequiredSkillRank"),
                    "acquire": number(row, "AcquireMethod"), "rod": rods.get(totems.get(spell), 0)})
    return sorted(out, key=lambda e: e["s"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--build")
    args = parser.parse_args()
    if args.cache:
        args.cache.mkdir(parents=True, exist_ok=True)
    build = args.build or newest_build()
    rows = enchants({name: read_table(name, build, args.cache) for name in TABLES})
    OUT.write_text("[\n" + ",\n".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) for r in rows) + "\n]\n",
                   encoding="utf-8", newline="\n")
    print(f"{len(rows)} enchants from build {build} -> {OUT}")


if __name__ == "__main__":
    main()
