"""Read the ForeverProbe saved file and print one short answer per question, the API differences and the memory figures.

  python tools/read_probe.py                     (finds the file under the Forever game folder)
  python tools/read_probe.py path\\ForeverProbe.lua

Reads only. The file holds no names or ids; the report prints none.
"""
import glob
import sys
from datetime import datetime
from pathlib import Path

DEFAULT_GLOB = r"D:\World of Warcraft\_forever_\WTF\Account\*\SavedVariables\ForeverProbe.lua"


def _py(v):
    if hasattr(v, "items"):
        return {k: _py(x) for k, x in v.items()}
    return v


def load_saved(text: str) -> dict:
    """Run the saved-variable text in an empty Lua 5.1 and return ForeverProbeDB as nested dicts."""
    import lupa.lua51 as L
    lua = L.LuaRuntime(register_eval=False, register_builtins=False)
    lua.execute("os, io, debug, package, require, dofile, loadfile = nil")
    lua.execute(text)
    return _py(lua.globals().ForeverProbeDB)


def entries(db, q):
    """Saved samples of one question: (variant, state, context, fields)."""
    out = []
    for key, val in db.get("q", {}).items():
        p = key.split("|")
        if p[0] == q and len(p) == 4:
            out.append((p[1], p[2], p[3], val))
    return sorted(out, key=lambda e: (e[0], e[1], e[2]))


def _secret_split(fields):
    sec = sorted(k for k, v in fields.items() if isinstance(v, str) and v.endswith(":S"))
    err = sorted(k for k, v in fields.items() if isinstance(v, str) and v.startswith("err:"))
    return sec, err


def _short(items, n=7):
    items = list(items)
    return ", ".join(items[:n]) + (f" (+{len(items) - n} more)" if len(items) > n else "") if items else "none"


PLACES = {"none": "open world", "party": "dungeon", "raid": "raid"}


def _where(e):
    return f"{e[1]} {PLACES.get(e[2], e[2])}" + (f" {e[0]}" if e[0] != "-" else "")


def _fields(fields, skip=()):
    return {k: v for k, v in fields.items() if k != "n" and k not in skip}


def _line(label, text):
    return f"{label} {text}"


def q1(db):
    es = entries(db, "Q1")
    if not es:
        return "Q1 no answer saved"
    vals = {e[3].get("has_restrictions") for e in es}
    return "Q1 secret restrictions: " + ("ON" if "true" in vals else "OFF" if "false" in vals else "unknown " + str(vals)) \
        + f" (auras secret: {_short({e[3].get('auras_secret') for e in es})}, cooldowns secret: {_short({e[3].get('cooldowns_secret') for e in es})})"


def q2(db):
    ev = [e for _, e in sorted(db.get("ev", {}).items())]
    if not ev:
        return "Q2 no events saved"
    out = []
    for e in ev[:14]:
        tag = e["e"] if e["e"] != "ARS" else f"ARS(type {e.get('a')}, state {e.get('b')})"
        out.append(f"{tag}[{'combat' if e.get('c') else 'free'}; {e.get('s', '')}]")
    contexts = sorted({PLACES.get(e.get("x"), e.get("x")) for e in ev})
    return f"Q2 order of signals ({len(ev)} saved, places {', '.join(contexts)}; digits are the 6 restriction states, 2 = active): " + " > ".join(out)


def _by_state(es, label):
    parts = []
    for e in es:
        sec, err = _secret_split(_fields(e[3]))
        plain = [f"{k}={v}" for k, v in sorted(_fields(e[3]).items()) if k not in sec and k not in err and isinstance(v, str)
                 and (v in ("true", "false", "nofunc", "noframe") or v.startswith("n"))]
        plain += [f"{k}={v}" for k, v in sorted(_fields(e[3]).items()) if isinstance(v, (int, float)) and not isinstance(v, bool)]
        parts.append(f"{_where(e)}: secret={_short(sec, 5)}" + (f"; errors={_short(err, 3)}" if err else "")
                     + (f"; plain {_short(plain, 6)}" if plain else ""))
    return f"{label} " + " | ".join(parts) if parts else f"{label} no answer saved"


def q3(db): return _by_state(entries(db, "Q3"), "Q3 player values:")
def q4(db): return _by_state(entries(db, "Q4"), "Q4 target health by kind:")
def q5(db): return _by_state(entries(db, "Q5"), "Q5 cooldowns:")
def q6(db): return _by_state(entries(db, "Q6"), "Q6 auras:")
def q7(db): return _by_state(entries(db, "Q7"), "Q7 units, names:")
def q11(db): return _by_state(entries(db, "Q11"), "Q11 duration objects:")
def q13(db): return _by_state(entries(db, "Q13"), "Q13 protected frames:")


def q8(db):
    items = {k: v for k, v in db.get("cnt", {}).items() if k.startswith("q8|")}
    if not items:
        return "Q8 no cast events from other units were counted"
    return "Q8 cast events (state|unit|id): " + _short((f"{k[3:]}={v}" for k, v in sorted(items.items())), 9)


def q9(db):
    es = entries(db, "Q9")
    parts = [f"{_where(e)}: chat_lockdown={e[3].get('chat_lockdown')}, log_restricted={e[3].get('combatlog_restricted')}, eventinfo={e[3].get('eventinfo_type')}" for e in es]
    cnt = {k[3:]: v for k, v in db.get("cnt", {}).items() if k.startswith("q9|")}
    return "Q9 chat and combat log: " + (" | ".join(parts) or "none") + f"; counts: {_short((f'{k}={v}' for k, v in sorted(cnt.items())), 8)}"


def q10(db):
    es = entries(db, "Q10")
    if not es:
        return "Q10 no answer saved"
    out = []
    for e in es:
        f = _fields(e[3], skip=("source",))
        if e[3].get("source") == "nosecret":
            out.append(f"{_where(e)}: no secret value available")
            continue
        bad = sorted(k for k, v in f.items() if str(v).startswith("err:"))
        good = sorted(k for k, v in f.items() if str(v).startswith("ok:"))
        out.append(f"{_where(e)} (from {e[3].get('source')}): fail={_short(bad, 20)}; allowed={_short(good, 20)}")
    return "Q10 operations on a secret: " + " | ".join(out)


def q12(db):
    parts = []
    for key, val in sorted(db.get("q", {}).items()):
        if key.startswith("Q12|"):
            p = key.split("|")
            parts.append(f"{p[1]} {PLACES.get(p[2], p[2])}: available={val.get('available')}, session={val.get('session')}, total={val.get('total')}")
    return "Q12 damage meter: " + (" | ".join(parts) or "no answer saved")


def q14(db): return _by_state(entries(db, "Q14"), "Q14 map position:").replace("secret=", "secret fields=")


def q15(db):
    sp = db.get("spells", {})
    if not sp:
        return "Q15 no spell secrecy saved (no spells found on the bars)"
    names = {"n0": "never", "n1": "always", "n2": "contextual"}
    out = []
    for i, what in enumerate(("cast", "aura", "cooldown")):
        counts = {}
        for v in sp.values():
            c = names.get(v.split(",")[i], v.split(",")[i])
            counts[c] = counts.get(c, 0) + 1
        out.append(f"{what}: " + ", ".join(f"{k} {n}" for k, n in sorted(counts.items())))
    return f"Q15 spell secrecy on the bars ({len(sp)} spells; 0 never, 1 always, 2 contextual): " + "; ".join(out)


def q16(db):
    out = ["Q16 Health hint test (secret health percent -> curve -> SetAlpha/SetVertexColor; our code never reads it):"]
    q = db.get("q", {})
    answers = db.get("hint", {})
    seen = {}
    for key, val in sorted(q.items()):
        p = key.split("|")
        if p[0] == "Q16" and len(p) == 4 and "." in p[1] and not p[1].startswith("curve."):
            seen.setdefault(p[1], {})[f"{p[2]} {PLACES.get(p[3], p[3])}"] = val
    for name, states in sorted(seen.items()):
        hint, var = name.split(".")
        if var == "bar":
            out.append(f"  {hint} bar and the game's percent as text: " + " | ".join(
                f"{st}: bar={v.get('bar')}, percent={v.get('pct')}, text via format={v.get('text_format', '-')}"
                + (f", text direct={v['text_direct']}" if v.get("text_direct") else "") for st, v in sorted(states.items())))
            continue
        parts = [f"{st}: call={v.get('call')}, draw={v.get('apply')}, bar={v.get('bar')}" + (f", rebuild={v['rebuild']}" if v.get("rebuild") else "")
                 for st, v in sorted(states.items())]
        ans = [f"{k.split('|')[2]}: appeared right {v.get('yes')}, not {v.get('no')}" for k, v in sorted(answers.items())
               if k.startswith(f"{hint}|{var}|")]
        out.append(f"  {name}: " + " | ".join(parts) + (" || user: " + "; ".join(ans) if ans else " || user: no answer"))
    for key, val in sorted(q.items()):
        p = key.split("|")
        if p[0] == "Q16" and len(p) == 4 and p[1].startswith("curve."):
            out.append(f"  {p[1]} {p[2]} {PLACES.get(p[3], p[3])}: points at 0, just below, at, just above, top of scale = {val.get('edges', '-')}; "
                       f"new curve={val.get('build_new')}; clear={val.get('edit_clear')}; add point={val.get('edit_add')}; evaluate secret={val.get('evaluate_secret')}")
        if p[0] == "Q16" and p[1] == "mouse":
            out.append(f"  mouse on icon ({p[2]}): enabled={val.get('icon_mouse_enabled')}")
    cnt = db.get("cnt", {})
    clicks = {k[len("q16|click_under|"):]: v for k, v in cnt.items() if k.startswith("q16|click_under|")}
    if clicks:
        out.append("  clicks that reached the button under the icon: " + ", ".join(f"{k} {v}" for k, v in sorted(clicks.items())))
    sh = db.get("shots") or {}
    lst = sorted((sh.get("list") or {}).values(), key=lambda e: e.get("n", 0))
    if lst:
        out.append(f"  screenshots ({sh.get('n', 0)} taken, {sh.get('fights', 0)} fights; time = game clock HHMMSS, match the file names in the Screenshots folder"
                   + ("; test turned off by the user" if sh.get("off") else "") + "):")
        for e in lst:
            out.append(f"    #{e.get('n')} fight {e.get('f')} {e.get('k')} {'in combat' if e.get('c') else 'out of combat'} at {e.get('at')}: {e.get('r')}")
    else:
        out.append("  screenshots: none taken")
    ev = {k[len("q16|event|"):]: v for k, v in cnt.items() if k.startswith("q16|event|")}
    out.append("  events seen: " + (", ".join(f"{k}={v}" for k, v in sorted(ev.items())) or "none"))
    return "\n".join(out) if len(out) > 3 or seen else "Q16 Health hint test: not run (it opens by itself in the first fight)"


def api_part(db):
    r = db.get("api", {}).get("result")
    if not r:
        return ["API names: the walk did not finish"]
    miss = sorted(r.get("missing", {}).values())
    lines = [f"API names checked {r.get('checked')} (catalog {r.get('build')}): {len(miss)} documented but missing live, "
             f"{len(r.get('wrong', {}))} of another type, {len(r.get('extra', {}))} undocumented ones exist live."]
    if miss:
        lines.append("  missing: " + ", ".join(miss[:60]) + (" ..." if len(miss) > 60 else ""))
    if r.get("wrong"):
        lines.append("  other type: " + ", ".join(f"{k}={v}" for k, v in sorted(r["wrong"].items())))
    if r.get("extra"):
        lines.append("  catalog says absent, live has: " + ", ".join(f"{k}={v}" for k, v in sorted(r["extra"].items())))
    return lines


def _mb(kb):
    return "?" if kb is None else f"{kb / 1024:.1f} MB"


def memory_part(db):
    out = ["Memory (before and after one full collection, in MB):"]
    for m in sorted(db.get("mem", {}).values(), key=lambda s: (s.get("ts") if isinstance(s.get("ts"), (int, float)) else 0, s.get("at", 0))):
        o0, o1 = m.get("o0"), m.get("o1")
        garbage = _mb(o0 - o1) if o0 is not None and o1 is not None else "n/a"
        ts = m.get("ts")
        when = datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M") if isinstance(ts, (int, float)) else "time not found"
        out.append(f"  {when}, our addon version {m.get('ver', 'not found')}, {m.get('k')}, collection {m.get('gc')}: our addon {_mb(o0)} -> {_mb(o1)}, garbage {garbage}; "
                   f"all addons {_mb(m.get('t0'))} -> {_mb(m.get('t1'))}; Lua heap {_mb(m.get('l0'))} -> {_mb(m.get('l1'))}; "
                   f"this probe {_mb(m.get('p1', m.get('p0')))}")
    fr = db.get("census", {}).get("frames")
    if fr:
        out.append(f"  frames in the game: {fr.get('total')}; created by our addon: {fr.get('ours')} (regions {fr.get('regions')}, types {_py_str(fr.get('types'))})")
    tb = db.get("census", {}).get("tables", {})
    rows = tb.get("rows", {})
    if tb and not rows:
        out.append("  our addon's global tables: not found")
    for _, r in sorted(rows.items()):
        out.append(f"  table {r['l']}: {r['t']} tables, {r['e']} entries, {r['b'] / 1024:.0f} KB of text")
    cpu = db.get("cpu", {}).get("info")
    if cpu:
        out.append("  CPU per addon: " + (f"{cpu.get('ours_ms')} ms" if cpu.get("ours_ms") is not None else
                   f"not available. {cpu.get('note', '')} (functions {cpu.get('functions')}, scriptProfile={cpu.get('script_profile')})"))
    return out


def prof_part(db):
    """Who makes the garbage: ranked table in MB per minute, and how much of the growth the counters explain."""
    p = db.get("prof")
    if not p or not p.get("ents"):
        return ["Garbage counters: not run (they start 10 s after login and stop after 5 minutes)"]
    m, mem = p.get("meta") or {}, sorted((p.get("mem") or {}).values(), key=lambda s: s.get("t", 0))
    secs = max(float(m.get("secs") or 0), 1.0)
    per_min = 60.0 / secs / 1024.0
    ents = p["ents"]
    rows = sorted(ents.items(), key=lambda kv: -kv[1].get("x", 0))
    total_x = sum(e.get("x", 0) for e in ents.values())
    out = [f"Garbage counters (main addon {m.get('ver', '?')}, {secs:.0f} s, {m.get('calls', 0)} wrapped calls, "
           f"{m.get('wrapped_scripts', 0)} frame scripts and {m.get('wrapped_funcs', 0)} functions wrapped, "
           f"{m.get('skipped', 0)} frames skipped as protected or not ours; stop reason {m.get('reason', 'still running')}):",
           f"  probe cost: about {m.get('us_per_call', '?')} microseconds per wrapped call, {m.get('overhead_ms', '?')} ms in total"]
    out.append("  rank  MB/min(own)  MB/min(incl)  calls   KB/call  largest KB  collections  entry")
    for i, (k, e) in enumerate(rows[:25], 1):
        n = max(e.get("n", 0), 1)
        out.append(f"  {i:>4}  {e.get('x', 0) * per_min:>11.3f}  {e.get('i', 0) * per_min:>12.3f}  {e.get('n', 0):>6}  {e.get('x', 0) / n:>7.2f}  "
                   f"{e.get('m', 0):>10.1f}  {e.get('g', 0):>11}  {k}")
    if len(rows) > 25:
        out.append(f"  ... {len(rows) - 25} more entries saved")
    if "other" in ents:
        o = ents["other"]
        out.append(f"  'other' = {o.get('cnt', '?')} small entries summed: {o.get('x', 0) * per_min:.3f} MB/min, {o.get('n', 0)} calls, largest call {o.get('m', 0):.1f} KB")
    callers = [(k, e) for k, e in rows if e.get("cl")][:10]
    if callers:
        out.append("  who calls the top entries (every 32nd call sampled; '-' = the game itself) and who made the largest single call:")
        for k, e in callers:
            out.append(f"    {k}: callers {e['cl']}; largest call ({e.get('m', 0):.1f} KB) from {e.get('mc', '?')}")
    if mem:
        first, last = mem[0], mem[-1]
        span = max(last.get("t", 0) - first.get("t", 0), 1)
        net = (last.get("a") or 0) - (first.get("a") or 0) if first.get("a") is not None and last.get("a") is not None else None
        gross = (last.get("gr") or 0) - (first.get("gr") or 0)
        own = (last.get("s") or 0) - (first.get("s") or 0)
        out.append("  addon memory every 30 s without a collection (MB): " + ", ".join(
            f"{s.get('t')}s {(s.get('a') or 0) / 1024:.1f}" for s in mem))
        if net is not None:
            out.append(f"  net growth of the addon over {span} s: {net / 1024:.2f} MB = {net / 1024 * 60 / span:.2f} MB/min "
                       f"(collections that ran in between make this smaller than what was allocated)")
        out.append(f"  allocated by all wrapped entries (own, no double count): {own / 1024:.2f} MB = {own / 1024 * 60 / span:.2f} MB/min")
        if gross > 0:
            out.append(f"  all allocation in the client between frames (every addon and the game): {gross / 1024:.2f} MB = {gross / 1024 * 60 / span:.2f} MB/min; "
                       f"the wrapped entries explain {min(own / gross, 1) * 100:.0f}% of it, {max(1 - own / gross, 0) * 100:.0f}% is unexplained "
                       f"(other code, other addons, the game itself)")
        # window open or closed in each 30 s step (open if it was open at either end of the step)
        acc = {True: [0.0, 0.0, 0.0], False: [0.0, 0.0, 0.0]}
        for a, b in zip(mem, mem[1:]):
            dt = b.get("t", 0) - a.get("t", 0)
            if dt <= 0:
                continue
            op = (a.get("o") or 0) > 0 or (b.get("o") or 0) > 0
            acc[op][0] += dt
            acc[op][1] += (b.get("s") or 0) - (a.get("s") or 0)
            acc[op][2] += (b.get("gr") or 0) - (a.get("gr") or 0)
        for op, label in ((True, "window open"), (False, "window closed")):
            secs_, own_, gr_ = acc[op]
            if secs_ > 0:
                out.append(f"  {label}: {secs_:.0f} s, wrapped entries {own_ / 1024 * 60 / secs_:.2f} MB/min, all allocation {gr_ / 1024 * 60 / secs_:.2f} MB/min")
            else:
                out.append(f"  {label}: no step")
        names = sorted({s.get("ow") for s in mem if s.get("ow")})
        if names:
            out.append("  windows seen open: " + "; ".join(names))
        if net and net > 0:
            out.append(f"  wrapped entries versus the addon's net growth: {own / net * 100:.0f}% (over 100% means collections freed part of it)")
    out.append("  not covered: " + str(m.get("timers", "C_Timer callbacks")) + "; local functions and HookScript handlers; frames not reachable from the main addon's global tables")
    return out


def _py_str(d):
    return ", ".join(f"{k} {v}" for k, v in sorted((d or {}).items())) or "none"


def status_part(db):
    s = db.get("steps", {})
    names = {"login": "login tests", "fight": "fight samples", "post": "after-fight reads", "mem": "memory on request",
             "reload": "reload", "other": "another unit seen in combat", "dungeon": "dungeon fight (optional)"}
    got = [f"{v}={'yes' if s.get(k) else 'no'}" for k, v in names.items()]
    extra = []
    for k in ("raced", "capHit", "trunc"):
        if db.get(k):
            extra.append(f"{k}={db[k]}")
    errs = db.get("err", {})
    if errs:
        extra.append("failed checks: " + ", ".join(f"{k} x{v.get('n')} ({v.get('m')})" for k, v in sorted(errs.items())))
    b = db.get("build", {}).get("info", {})
    head = f"Build {b.get('version')}/{b.get('build')} toc {b.get('toc')}; sessions {db.get('sessions')}; saved data about {db.get('bytes', 0) // 1024} KB"
    return [head, "Steps: " + "; ".join(got)] + (["Notes: " + "; ".join(extra)] if extra else [])


def report(db: dict) -> str:
    lines = status_part(db)
    lines += [f(db) for f in (q1, q2, q3, q4, q5, q6, q7, q8, q9, q10, q11, q12, q13, q14, q15, q16)]
    lines += api_part(db)
    lines += memory_part(db)
    lines += prof_part(db)
    return "\n".join(lines)


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    path = argv[0] if argv else None
    if not path:
        found = glob.glob(DEFAULT_GLOB)
        if not found:
            print("ForeverProbe.lua not found. Log out or /reload in game first, or pass the file path.", file=sys.stderr)
            return 2
        path = max(found, key=lambda p: Path(p).stat().st_mtime)
    db = load_saved(Path(path).read_text(encoding="utf-8", errors="replace"))
    if not db:
        print("The file has no probe data yet.", file=sys.stderr)
        return 2
    print(report(db))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
