"""Snapshots of one date -> the Markdown report. Pure: same inputs, same text (no clock)."""
from demand import scarce

RAID_NAMES = {"barrow-deeps": "Barrow Deeps (10)", "hyjal-summit": "Hyjal Summit (20)", "onyxias-lair": "Onyxia (40)"}
NEEDS = {"curse": "curse removal", "magic": "magic dispel", "poison": "poison removal", "disease": "disease removal",
         "dispel_unknown": "dispel (type unverified)", "fear": "fear protection (unverified)", "kite": "kiting"}
NAMES_PER_LINE = 6


def boss_name(slug):
    return slug.replace("-", " ").title()


def spec_name(row):
    return f"{row['spec']} {row['class']}"


def table(head, rows):
    return ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)] + ["| " + " | ".join(r) + " |" for r in rows]


def distribution(aotc):
    horde = {r["class"]: r for r in aotc["pop-us-pvp-horde-class"]["rows"]}
    every = {r["class"]: r["value"] for r in aotc.get("pop-all-horde-class", {}).get("rows", [])}
    specs = aotc["pop-us-pvp-horde-spec"]["rows"]
    total = sum(r["n"] for r in horde.values())
    lines = []
    for cls, row in sorted(horde.items(), key=lambda kv: -kv[1]["n"]):
        parts = [f"{r['spec']} ~{r['n']:,}" for r in specs if r["class"] == cls]
        lines.append([cls, f"{row['n']:,}", f"{row['value']:.1f}%",
                      f"{every[cls]:.1f}%" if cls in every else "-", ", ".join(parts)])
    spec_total = sum(r["n"] for r in specs)
    roles = {role: 100 * sum(r["n"] for r in specs if r["role"] == role) / spec_total
             for role in ("tank", "healer", "dps")}
    return (["## 1. Level 60 classes and specs: US PvP Horde", "",
             f"{total:,} Horde level 60s. Class counts are real; spec counts (~) are **estimates** "
             "(Horde class count x the spec's share inside its class on the whole ruleset).", ""]
            + table(["Class", "Horde 60s", "Share", "All realms (Horde)", "Specs (estimate)"], lines)
            + ["", "Roles (estimate): " + ", ".join(f"{r} {v:.1f}%" for r, v in roles.items())])


def reason(row, needs, slots):
    """One line: average players per raid group and the boss needs this class covers."""
    out = []
    for utility, need in sorted(needs.items()):
        covers = (row["class"] in need["classes"]) if utility != "tanks" else need["role"] == "tank"
        if covers:
            label = f"{need['count']} tanks" if utility == "tanks" else NEEDS.get(utility, utility)
            out.append(f"{label}: {', '.join(boss_name(b) for b in need['bosses'][:2])}")
    text = f"{slots:.1f} per group in logged clears"
    return text + ("; " + "; ".join(out) if out else "; no boss need listed, raids field more than exist")


def raid_needs(raid, mechanics, row_role):
    return {u: {**n, "classes": mechanics["providers"].get(u, ()), "role": row_role} for u, n in raid["needs"].items()}


def demand_table(ranking, why):
    rows = [[spec_name(r), f"{r['index']:.2f}", f"{r['forecast_index']:.2f}" + (" (buff)" if r["pending_buff"] else ""),
             why(r)] for r in scarce(ranking)]
    return table(["Spec", "Now", "After Dec 15", "Reason"], rows)


def demand_section(demand, mechanics, roles):
    lines = ["## 2. Most demanded", "",
             "Index = share of raid slots / share of Horde level 60s; above 1 = scarce. A heuristic, not a count "
             "of open raid spots. \"After Dec 15\" includes announced healer and other buffs that are not live yet."]

    def raid_reason(raid):
        def why(r):
            role = roles[r["class"]][r["spec"]]
            return reason(r, raid_needs(raid, mechanics, role), raid["slots"].get(f"{r['class']}/{r['spec']}", 0))
        return why

    for name, raid in demand["raids"].items():
        lines += ["", f"### {RAID_NAMES.get(name, name)}", ""] + demand_table(raid["ranking"], raid_reason(raid))

    def overall(r):
        parts = [f"{RAID_NAMES[n].split(' (')[0]} {x['index']:.2f}" for n, raid in demand["raids"].items()
                 for x in raid["ranking"] + raid["low_data"] if (x["class"], x["spec"]) == (r["class"], r["spec"])]
        covers = dict.fromkeys(NEEDS.get(u, u) for raid in demand["raids"].values() for u in raid["needs"]
                               if r["class"] in mechanics["providers"].get(u, ()))
        return "by raid: " + ", ".join(parts) + (f"; class covers {', '.join(covers)}" if covers else "")

    lines += ["", "### Overall", ""] + demand_table(demand["overall"], overall)
    lines += ["", "Least wanted: " + ", ".join(f"{spec_name(r)} {r['index']:.2f}" for r in demand["overall"][-3:])]
    return lines + [f"Note: {n}" for n in demand["notes"]]


def rare_section(demand):
    lines = ["## 3. Rare specs (few players, index less reliable)", "",
             f"Under {demand['min_supply']:,} Horde level 60s; not ranked."]
    for r in demand["low_data"]:
        buff = f"; after announced buffs {r['forecast_index']:.2f}" if r["pending_buff"] else ""
        lines.append(f"- {spec_name(r)}: index {r['index']:.2f}, {r['supply']:,} players{buff}")
    return lines


def names(changes):
    found = list(dict.fromkeys("bug fixes" if c["ability"].startswith("Fixed") else c["ability"] for c in changes))
    more = f" +{len(found) - NAMES_PER_LINE} more" if len(found) > NAMES_PER_LINE else ""
    return ", ".join(found[:NAMES_PER_LINE]) + more


def tuning_section(tuning):
    lines = [f"## 4. Nerfs and buffs since {tuning['since']}", "",
             "Official forum staff posts only. Anything seen only on news sites is unconfirmed and not listed.", ""]
    for state, title in (("live", "Live"), ("pending", "Pending (announced, not live)")):
        rows = [c for c in tuning["changes"] if c["live"] == state]
        lines.append(f"**{title}**" + ("" if rows else ": none"))
        for cls in sorted({c["class"] for c in rows}):
            parts = []
            for direction, word in (("buff", "buffs"), ("nerf", "nerfs"), ("neutral", "other")):
                hit = [c for c in rows if c["class"] == cls and c["direction"] == direction]
                if hit:
                    parts.append(f"{word} ({len(hit)}): {names(hit)}")
            lines.append(f"- {cls}: " + "; ".join(parts))
        lines.append("")
    raids = []
    for raid in sorted({r["raid"] for r in tuning["raid"]}):
        rows = [r for r in tuning["raid"] if r["raid"] == raid]
        raids.append(f"{raid}: {sum(r['direction'] == 'nerf' for r in rows)} easier, "
                     f"{sum(r['direction'] == 'buff' for r in rows)} harder, {len(rows)} changes")
    return lines + ["Raid changes: " + ("; ".join(raids) if raids else "none")]


def prediction_section(tuning):
    rows = [[p["prediction"], p["status"], p["note"], f"[post]({p['url']})" if p["url"] else "-"]
            for p in tuning["predictions"]]
    return ["## 5. Predictions of Dec 10", ""] + table(["Prediction", "Status", "Note", "Source"], rows)


def week_section(demand):
    lines = ["## 6. Week over week", ""]
    if not demand["previous"]:
        return lines + ["First snapshot: nothing to compare yet."]
    moved = sorted((r for r in demand["overall"] if r["delta"]), key=lambda r: -abs(r["delta"]))[:5]
    lines.append(f"Index change since {demand['previous']}:" + ("" if moved else " none."))
    return lines + [f"- {spec_name(r)}: {r['index']:.2f} ({r['delta']:+.2f})" for r in moved]


def sources_section(aotc, scores, tuning, mechanics):
    lines = ["## 7. Sources", ""]
    seen = {}
    for snap in list(aotc.values()) + list(scores.values()):
        seen.setdefault(snap["url"], snap["fetched_at"][:10])
    lines += [f"- {url} ({day})" for url, day in sorted(seen.items())]
    lines += [f"- [{p['title']}]({p['url']}) ({p['date']})" for p in tuning["posts"]]
    lines += [f"- Boss mechanics: draft from Forever guide pages, {mechanics['checked_on']}; 3 locked Barrow Deeps "
              "bosses have no guide, and which class removes which debuff is unverified."]
    return lines


def render(date, aotc, scores, tuning, demand, mechanics, roles, notes=()):
    """aotc: parse_aotc snapshots; scores: log score snapshots by raid."""
    out = [f"# WoW Forever meta, {date}", ""] + [f"**{n}**" for n in notes]
    for part in (distribution(aotc), demand_section(demand, mechanics, roles), rare_section(demand),
                 tuning_section(tuning), prediction_section(tuning), week_section(demand),
                 sources_section(aotc, scores, tuning, mechanics)):
        out += part + [""]
    return "\n".join(out).rstrip("\n") + "\n"


def summary(demand, aotc, tuning):
    """Five lines for the console."""
    classes = aotc["pop-us-pvp-horde-class"]["rows"]
    top = scarce(demand["overall"], 3)
    pending = sum(c["live"] == "pending" for c in tuning["changes"])
    count = {d: sum(c["direction"] == d for c in tuning["changes"]) for d in ("buff", "nerf")}
    return [f"Horde level 60s (US PvP): {sum(r['n'] for r in classes):,}; most: "
            + ", ".join(r["class"] for r in classes[:3]),
            "Scarcest now: " + ", ".join(f"{spec_name(r)} {r['index']:.2f}" for r in top),
            "After Dec 15: " + ", ".join(f"{spec_name(r)} {r['forecast_index']:.2f}" for r in top),
            "Per raid: " + ", ".join(f"{RAID_NAMES[n].split(' (')[0]} {spec_name(scarce(r['ranking'], 1)[0])}"
                                     for n, r in demand["raids"].items()),
            f"Tuning since {tuning['since']}: {count['buff']} buffs, {count['nerf']} nerfs, {pending} lines pending"]
