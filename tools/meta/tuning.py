"""Rules that turn staff forum posts into change lines, plus the report lines. Pure functions, no network."""
import datetime
import json
import re
from html.parser import HTMLParser
from pathlib import Path

CLASSES = ("Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior")
SPECS = {
    "Druid": ("Balance", "Feral", "Restoration"), "Hunter": ("Beast Mastery", "Marksmanship", "Survival"),
    "Mage": ("Arcane", "Fire", "Frost"), "Paladin": ("Holy", "Protection", "Retribution"),
    "Priest": ("Discipline", "Holy", "Shadow"), "Rogue": ("Assassination", "Combat", "Subtlety"),
    "Shaman": ("Elemental", "Enhancement", "Restoration"), "Warlock": ("Affliction", "Demonology", "Destruction"),
    "Warrior": ("Arms", "Fury", "Protection"),
}
RAIDS = ("Hyjal Summit", "Barrow Deeps", "Onyxia")
MONTHS = ("January", "February", "March", "April", "May", "June", "July", "August", "September",
          "October", "November", "December")
DATE_RE = re.compile(r"\b(%s) (\d{1,2})(?:, (\d{4}))?" % "|".join(MONTHS))
BLOCKS = ("p", "li", "h1", "h2", "h3", "h4", "ul", "ol", "aside", "div", "br", "hr")


class _Outline(HTMLParser):
    """cooked HTML -> entries (ancestor li texts, own text, is_list_item, has_children)."""

    def __init__(self):
        super().__init__()
        self.stack, self.entries, self.text, self.quote = [], [], [], 0

    def flush(self):
        text = " ".join("".join(self.text).split())
        self.text = []
        if not text or self.quote:
            return
        if self.stack and self.stack[-1][0] is None:
            self.stack[-1][0] = text
        else:
            self.entries.append([[s[0] or "" for s in self.stack], text, False, False])

    def handle_starttag(self, tag, attrs):
        if tag in BLOCKS:
            self.flush()
        if tag == "aside":
            self.quote += 1
        if tag == "li":
            if self.stack:
                self.stack[-1][1] = True
            self.stack.append([None, False, len(self.entries)])

    def handle_endtag(self, tag):
        if tag in BLOCKS:
            self.flush()
        if tag == "aside":
            self.quote -= 1
        if tag == "li" and self.stack:
            text, children, at = self.stack.pop()
            if text:
                self.entries.insert(at, [[s[0] or "" for s in self.stack], text, True, children])

    def handle_data(self, data):
        self.text.append(data)


def outline(cooked):
    p = _Outline()
    p.feed(cooked)
    p.close()
    p.flush()
    return p.entries


def same(text):
    """Key that matches a line repeated by the hotfix post (curly quotes, spacing, final period)."""
    return " ".join(text.lower().replace("\u2019", "'").split()).rstrip(".")


def direction(line):
    """'buff', 'nerf' or 'neutral' for the thing the line describes (for a boss: nerf = easier boss)."""
    s = line.lower()
    if re.search(r"now generates .*\(was [^)]*cost", s):
        return "buff"
    if re.search(r"\(was (a )?\d+-point", s):
        return "neutral"  # a talent was rebuilt; the numbers don't compare
    if re.search(r"no longer (has a [\w ]*cost|costs|has charges|shares)", s) and not re.search(r"(increased|reduced) by", s):
        return "buff"
    if re.search(r"shares a cooldown|now has a [\d.]+ second cooldown", s):
        return "nerf"
    # For costs, cooldowns, cast times and reagents, a smaller number is good.
    inverted = bool(re.search(r"\b(cost|cooldown|cast time|impact time)s?( to [\w ]+?)? (is |now |has been )?(increased|reduced|decreased|lowered)"
                              r"|\b(reduces|increases|decreases|reduced|increased|decreased) the ([\w ]+ )?(cast time|cooldown|cost)\b"
                              r"|now requires|\bcooldown (is )?(now )?[\d.]+", s))
    word = re.search(r"\b(increas|reduc|decreas|lower)\w*", s)
    was = re.search(r"\(was ([^)]*)\)", s)
    up = None
    if was:
        new, old = re.findall(r"\d+(?:\.\d+)?", s[:was.start()]), re.findall(r"\d+(?:\.\d+)?", was.group(1))
        if new and old and float(new[-1]) != float(old[-1]):
            up = float(new[-1]) > float(old[-1])
    if up is None and word:
        up = word.group(1) == "increas"
    if up is not None:
        return "buff" if up != inverted else "nerf"
    if re.search(r"now also|now receives|now has an initial|can now|now (also )?always", s):
        return "buff"
    return "neutral"


def ability_of(line, spec_or_class):
    cut = re.split(r"\s+(?=\(|(?:base|damage|mana|threat|cooldown|bonus|now|is|are|increased|reduced|decreased|grants|"
                   r"no longer|generates|weapon|armor|healing|periodic|health|cast time)\b)", line, maxsplit=1)[0]
    return (cut if len(cut) <= 50 else cut[:50]).strip(" .:") or spec_or_class


def _date(month_day, year):
    m = DATE_RE.search(month_day or "")
    if not m:
        return None
    return datetime.date(int(m.group(3) or year), MONTHS.index(m.group(1)) + 1, int(m.group(2)))


def _named(text, names):
    text = text.strip(" :.")
    return next((n for n in names if text.lower() == n.lower()), None)


def parse_topic(topic, today):
    """(changes, raid lines) of one topic: staff posts only. `today` is a date; it decides live/pending."""
    title, tid = topic["title"], topic["id"]
    url = f"https://us.forums.blizzard.com/en/wow/t/{topic.get('slug') or 'topic'}/{tid}"
    posts = [p for p in topic["post_stream"]["posts"] if p.get("staff")]
    if not posts or posts[0]["post_number"] != 1:
        return [], []
    changes, raid = [], []
    for post in posts:
        created = datetime.date.fromisoformat(post["created_at"][:10])
        entries = outline(post["cooked"])
        if post["post_number"] > 1 and not any(e[2] for e in entries):
            continue  # a chat reply, not a change list
        due = None
        if "incoming" in title.lower() and not title.lower().startswith("wow: forever hotfixes"):
            body = " ".join(e[1] for e in entries)
            due = _date(title, created.year) or _date(body, created.year)
        live = "pending" if due and due > today else "live"
        date, klass, section, place = created, None, None, []
        for ancestors, text, is_item, has_children in entries:
            if not is_item:
                day = _date(text, created.year) if DATE_RE.fullmatch(text) else None
                if day:
                    date, klass, section, place = day, None, None, []
                elif _named(text, CLASSES):
                    klass = _named(text, CLASSES)
                elif len(text) <= 40:  # a section heading: Classes, Dungeons and Raids, a raid name...
                    klass, section, place = None, text, []
                continue
            if has_children or text.startswith(("Developers’ notes", "Developers' notes")):
                continue
            path = ancestors + ([section] if section else [])
            raid_name = next((r for r in RAIDS for p in path + [text] if r.lower() in p.lower()), None)
            line_class = next((_named(a, CLASSES) for a in ancestors if _named(a, CLASSES)), klass)
            if _named(text, CLASSES) or (line_class and _named(text, SPECS[line_class])):
                continue
            base = {"date": date.isoformat(), "live": live, "topic_url": url, "direction": direction(text), "text": text}
            if line_class:
                spec = next((_named(a, SPECS[line_class]) for a in ancestors if _named(a, SPECS[line_class])), None)
                changes.append({"class": line_class, "spec": spec, "ability": ability_of(text, line_class), **base})
            elif raid_name:
                boss = next((a for a in reversed(ancestors) if a and not any(r in a for r in RAIDS)), None)
                raid.append({"raid": raid_name, "boss": boss, **base})
    return changes, raid


SUBTLETY_ABILITIES = ("Hemorrhage", "Shadowstep", "Premeditation", "Preparation", "Ghostly Strike", "Shadow Dance")
# (prediction, class, spec expected to lose, specs expected to gain)
SHIFTS = (("Combat -> Subtlety/Assassination", "Rogue", "Combat", ("Subtlety", "Assassination")),
          ("Beast Mastery -> Marksmanship/Survival", "Hunter", "Beast Mastery", ("Marksmanship", "Survival")))


def predictions(changes, since="2026-12-10"):
    """[{prediction, status, url, note}] for the 2026-12-10 predictions, from tuning alone."""
    new = [c for c in changes if c["date"] >= since]

    def link(klass):
        return next((c["topic_url"] for c in new if c["class"] == klass), None)

    subt = [c for c in new if c["class"] == "Rogue" and (c["spec"] == "Subtlety" or c["ability"] in SUBTLETY_ABILITIES)]
    nerf = next((c for c in subt if c["direction"] == "nerf"), None)
    status = "confirmed" if nerf else "wrong" if subt else "not yet"
    out = [{"prediction": "Subtlety Rogue nerf", "status": status,
            "url": (nerf or (subt[0] if subt else {})).get("topic_url") or link("Rogue"),
            "note": "no Subtlety line yet" if not subt else f"{len(subt)} Subtlety line(s)"}]
    for name, klass, loser, winners in SHIFTS:
        hit = [c for c in new if c["class"] == klass and
               ((c["spec"] == loser and c["direction"] == "nerf") or (c["spec"] in winners and c["direction"] == "buff"))]
        out.append({"prediction": name, "status": "not yet", "url": hit[0]["topic_url"] if hit else link(klass),
                    "note": "tuning favours it; needs population data" if hit else "needs population data"})
    heals = [c for c in new if c["class"] in ("Paladin", "Priest", "Shaman", "Druid") and c["direction"] == "buff"]
    out.append({"prediction": "Hybrids heal as second spec", "status": "not yet",
                "url": heals[0]["topic_url"] if heals else None,
                "note": "healer buffs announced; needs population data" if heals else "needs population data"})
    return out


def tuning_summary(snap_dir):
    """Markdown lines (at most ~25) for the report, from <snap_dir>/tuning.json."""
    data = json.loads((Path(snap_dir) / "tuning.json").read_text(encoding="utf-8"))
    out = [f"## Tuning since {data['since']}", "", "| Class | buff | nerf | other | state |", "|---|---|---|---|---|"]
    for klass in CLASSES:
        rows = [c for c in data["changes"] if c["class"] == klass]
        if not rows:
            continue
        n = {d: sum(c["direction"] == d for c in rows) for d in ("buff", "nerf", "neutral")}
        state = "/".join(sorted({c["live"] for c in rows}))
        out.append(f"| {klass} | {n['buff']} | {n['nerf']} | {n['neutral']} | {state} |")
    if data["raid"]:
        counts = []
        for name in RAIDS:
            rows = [r for r in data["raid"] if r["raid"] == name]
            if rows:
                counts.append(f"{name} {sum(r['direction'] == 'nerf' for r in rows)} easier / "
                              f"{sum(r['direction'] == 'buff' for r in rows)} harder of {len(rows)}")
        out += ["", "Raids: " + "; ".join(counts)]
    out += ["", "| Prediction (12-10) | Status | Source |", "|---|---|---|"]
    for p in data["predictions"]:
        source = f"[post]({p['url']})" if p["url"] else "-"
        out.append(f"| {p['prediction']} | {p['status']} ({p['note']}) | {source} |")
    return out
