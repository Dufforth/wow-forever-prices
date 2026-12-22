# Plan: Forever meta analyzer (class distribution, raid demand, tuning diff)

Status: plan only (2026-12-13). Nothing built yet. Owner decides open questions (end of file) before step 1.

## Goal

One local command, `python tools/meta/run.py`, answers weekly and cheaply:
1. Class/spec/role distribution at level 60 (Horde PvP if a filter exists, else server-wide, labelled).
2. What raid logs say about spec performance (Barrow Deeps 10, Hyjal Summit 20, Onyxia 40).
3. Most demanded class/spec for the next weeks: raid mechanics need vs spec supply, with week-over-week trend.
4. Class and raid tuning since the 2026-12-10 baseline, and a check of the predictions in `answers.md`.

Only the short report (`reports/meta/<date>.md`, under ~60 lines of counts and conclusions) enters a conversation. Raw pages stay on disk.

## Probe results (2026-12-13, small source probe)

| Source | Plain fetch | Data shape | Use |
|---|---|---|---|
| `aotc.gg/forever/population/live`, `/raids/<raid>` | **429, Vercel Security Checkpoint** (bot challenge). Plain HTTP blocked, also `/api/...` | unknown until rendered | Needs a real browser page load (headless Playwright, no challenge solving) or the user saving the page. Faction/ruleset filter not yet seen: check in the pilot. Never solve a challenge or CAPTCHA |
| `timesaver.gg/guides/wow-forever/tier-list/dps/<hyjal-summit\|barrow-deeps>` | 200, ~350 KB | Next.js flight data (`self.__next_f`), rows with `Spec`, `Score`, `Parses`, `relative` | Log-based DPS ranking per raid (100 = typical); refreshed every 3 h |
| `timesaver.gg/guides/wow-forever/patch-notes` | 200, ~630 KB | Next.js flight data | Secondary patch digest (cross-check only) |
| Blizzard forums, WoW Forever General Discussion (Discourse, category 347) | 200, JSON: `us.forums.blizzard.com/en/wow/t/<id>.json`, `/c/347.json`, `/search.json` | Posts with `staff: true`, `created_at`, `cooked` HTML | **Official Forever-only tuning source** (e.g. topic 2447984 "WoW Forever Class Tuning Incoming - December 15", Kaivax, 2026-12-12: Holy Paladin / Priest / third class healing buffs) |
| `news.blizzard.com` hotfix articles | 200 | shared with retail; the probed one had no "Forever" text | Use only sections titled WoW: Forever; second choice after the forum |
| `forever.warcraftlogs.com` | human check | - | Never click. Path: WCL v2 API with the user's own client (open question 1) or user export |

No Classic sources anywhere (wow-forever rule 2026-11-29).

**aotc.gg probe in a browser (2026-12-13):** the Playwright MCP browser loaded it with no checkpoint shown (plain HTTP still gets 429). Filters exist:
- Ruleset pages by URL: `/forever/population/live/us/us--pvp`, `/eu/eu--pvp` (also normal, roleplay, roleplay PvP; KR, TW). US PvP = 1,428,106 characters, 50.7% Horde.
- Sections on a ruleset page: "Level 60 by class", "Level 60 by role" (specs ranked inside Tank/Healer/DPS), "Classes by faction" (Alliance/Horde), level distribution. Toggles "All levels / Level 60" and "All / Alliance / Horde" are client-side buttons (URL doesn't change).
- Data arrives in the page itself (Next.js flight data `self.__next_f`), no separate data API seen (only `/api/region`, `/api/geo`).
- Still to check in step 3: does the Horde toggle also filter the level-60 spec/role numbers, or only the class counts? If only class counts, Horde spec supply = (Horde class count at 60) x (ruleset spec share within class), labelled as an estimate.
- No per-realm pages were seen; the finest grain is region + ruleset.

## Layout

```
tools/meta/
  run.py            one command: fetch -> parse -> compute -> report (flags: --offline, --only <source>, --date)
  fetch.py          one fetcher per source; writes state/meta/raw/<date>/<source>.<ext>; skips if the file exists (idempotent)
  fetch_browser.py  aotc.gg via headless Playwright page load (only if pilot shows it passes without a challenge)
  parse_timesaver.py, parse_aotc.py, parse_forum.py, parse_wcl.py   raw -> state/meta/snap/<date>/<source>.json (schema below)
  mechanics.json    hand-written: per raid and boss, needed roles and utilities (source URL per line, Forever only)
  demand.py         need vs supply -> ranked list; compares with previous snapshot
  tuning.py         new staff posts since last run -> per class/spec change list (buff/nerf/neutral, keyword rules)
  report.py         snapshots -> reports/meta/<date>.md
tests/test_meta.py  fixtures in tests/data/meta/ with expected numbers
```
`state/` is already gitignored (raw pages and snapshots stay local). Reports under `reports/meta/` are small and may be committed.

Snapshot schema (one per source per date): `{"source","fetched_at","url","rows":[{"class","spec","role","value","n"}],"notes":[]}`. Role map class+spec -> tank/healer/dps lives in one place (`roles.json`).

## Demand model

For each raid R with size S and boss list B:
- `need[R][x]` per utility x (tank slots, healers, magic/poison/disease/curse dispel, interrupts, fire/frost/nature resist totem or aura, fear ward/tremor, kite, raid buffs from `answers.md` buff rules), from `mechanics.json`, max over bosses (a boss with 3 tanks sets tanks=3).
- Expected slots per spec = composition actually used in real rosters (aotc rosters; 2026-12-10 baseline: Barrow 2/2/6, Hyjal 3/5/12, Onyxia 3/7/30) adjusted by `need` and by DPS score (timesaver, 100 = typical).
- Raid demand per week = sum over raids of slots x expected raid groups (from population at 60 / S, weight 10:20:40 by attendance assumption, configurable).
- Supply = level-60 count per spec (aotc population; Horde PvP if filterable).
- **Demand index = demanded share / supply share** per spec; >1 = scarce. Ranked top 5 + bottom 3. Week-over-week: same index from the previous snapshot, arrow and delta.
- Tuning adjusts the forecast: a pending buff to a healer spec (e.g. Holy Paladin Dec 15) raises its expected slots by a configurable factor, shown separately as "after announced changes".
Ranking is a heuristic, stated as such in the report; class counts are never read as role counts (user correction 2026-12-10).

## Tuning section

- Pull staff topics/posts in category 347 since 2026-12-10 (search `tuning OR hotfix category:347 order:latest`, keep `staff: true` first posts). Cache each topic JSON per date.
- Split by class heading, classify each line buff/nerf by keywords ("increased", "reduced", "no longer has a cost"), store per class/spec with date and live/pending (title "Incoming" + date in future = pending).
- Raid changes: lines naming a raid or boss (e.g. Dec 11 "Anara Chillwind in Hyjal Summit").
- Prediction check table from `answers.md` 2026-12-10: Subtlety nerf; Combat -> Subtlety/Assassination; Beast Mastery -> Marksmanship/Survival; hybrids heal as second spec. Each: confirmed / not yet / wrong, with the post link and the timesaver score change. Note already seen on search: Dec 4 hotfix nerfed Hunters; Dec 7 buffed Rogues (verify in pilot, not yet confirmed from official posts).

## Steps (model + effort each)

| # | Step | Model, effort | Done when |
|---|---|---|---|
| 0 | Owner answers open questions 1-4 | - | answers recorded in this file |
| 1 | **Pilot: timesaver only.** `fetch.py` + `parse_timesaver.py` + fixture test (save today's raw Hyjal page as fixture, expected: Subtlety Rogue row present, row count, top spec score). One run prints the top 5 per raid | Sonnet, medium | `python tools/check.py tools/meta` passes; report shows 2 raids; cost noted |
| 2 | Forum tuning fetch + `parse_forum.py` + `tuning.py`; fixture = topic 2447984 JSON, expected Paladin/Priest change counts | Sonnet, medium | Done 2026-12-13: `fetch_forum.py`, `parse_forum.py`, `tuning.py`, 6 tests OK. Staff posts come from the forum's Blizzard tracker plus the running hotfix topic 2403040 (category 352, holds Dec 4/7/11 dated sections); Dec 15 is topic 2447984. |
| 3 | aotc.gg path (owner 2026-12-13: "ill pass the robot test manualy"): `fetch_browser.py` tries a **headless** Playwright load first (hub 2026-12-13); if the Vercel checkpoint shows, it reopens **headed** with a persistent profile (`state/meta/browser-profile/`, gitignored) and, it prints "pass the check in the open window" and waits (timeout 5 min) until the page content appears; the script never clicks or solves the check. Then it reads the page's own data (XHR JSON if any, else rendered DOM) into raw files. Fallback: user-saved page (`--import <file>`). Check for faction/ruleset filter in the page and its XHR | Sonnet, medium (browser script, one pilot page) | population + one raid roster parsed into the schema; filter yes/no recorded |
| 4 | `mechanics.json` for Barrow Deeps (8), Hyjal (13), Onyxia (1) from Forever-only guides, URL per boss | Opus, medium (design/analysis); Sonnet may draft the JSON from Opus notes | every boss has needs + source; unknowns marked "unverified" |
| 5 | `demand.py` + test on a fixture with hand-computed expected index for 3 specs | Opus, high for the formula review; Sonnet, medium to code it | test matches hand numbers |
| 6 | `report.py` + `run.py` end to end on 2026-12-13 data; compare with 2026-12-10 baseline in `answers.md` | Sonnet, low | report under ~60 lines; `--offline` reruns give identical output |
| 7 | ~~WCL v2~~ DROPPED (owner 2026-12-13: skip, use timesaver): `parse_wcl.py` reads rankings by spec per boss, key from env var `WCL_CLIENT_ID`/`WCL_CLIENT_SECRET` or OS keyring, never in files | Sonnet, medium | one boss ranked; nothing secret on disk or in logs |
| 8 | Weekly schedule (owner 2026-12-13: yes). Windows Task Scheduler, Wednesday 10:00 local (after the US Tuesday reset), "run only when user is logged on" so the headed aotc window can show if the check returns; runs `python tools/meta/run.py`, writes `reports/meta/<date>.md` and a log. The session gives the owner a one-line `schtasks /Create` command to run in their own terminal (app sandbox writes are invisible to the user); verified only by the owner's first scheduled run | Haiku, low | owner sees the task in Task Scheduler and a new report after its first run |
| 9 | First real analysis read: Opus reads only the report and answers the user's questions; record conclusions in `answers.md` | Opus, medium | answers.md updated |

Step 1 status (2026-12-13): built (`fetch.py`, `parse_timesaver.py`, `run.py`, `roles.json`, `tests/test_meta.py`); `python tools/meta/run.py --offline` prints both raids (Hyjal 15 ranked specs, Barrow 19). Not committed.

Steps 1 and 2 can run in parallel (different files; shared file `run.py` owned by step 1, step 2 adds one line after). Step 3 after 1 (same `fetch.py`). Tests via `python tools/check.py`; add `tools/meta` -> `test_meta` mapping in `check.py` (owned by step 1).

Pilot cost target: step 1 run should cost ~0 tokens beyond the printed table (raw 350 KB never read by an assistant).

## Open questions for the owner

1. ~~Warcraft Logs~~ Answered 2026-12-13: **skip WCL, use timesaver's log-derived ranking.** Step 7 is dropped. Original question: do you want to create your own WCL v2 API client (free, on warcraftlogs.com, you sign in and keep the secret in a Windows env var/keyring)? Or export/save pages yourself? Or skip WCL and rely on timesaver's log-derived ranking?
2. ~~aotc.gg bot check~~ Answered 2026-12-13: the owner passes the check by hand in a headed window; the script waits. Consequence: the weekly run (step 8) can't be fully unattended when the check reappears; it opens the window and waits, or skips aotc and reports "population not refreshed".
3. ~~Region~~ Answered 2026-12-13: **US PvP**, Horde. Population source = `https://www.aotc.gg/forever/population/live/us/us--pvp` with the Horde toggle (aotc has no per-realm pages). Report: US PvP Horde is the main table; all realms (`/forever/population/live`) is a second comparison column (hub 2026-12-13).
4. ~~Weekly run~~ Answered 2026-12-13: **yes, weekly** (step 8, after steps 1-6 pass).

**Step 3 as built (2026-12-13):** `fetch_browser.py` loads aotc headless with no checkpoint seen; if one appears it opens a window and waits for the owner to pass it, and goes on without aotc if nobody does (a saved page in `state/meta/import/<name>.html` also works). Both the all-realms page and US PvP are captured, the report uses US PvP Horde (owner, hub 2026-12-13). aotc filters: region/ruleset by URL; faction only for level-60 class counts, so Horde spec counts are an estimate; no realm pages. Raid pages give average composition per spec, used instead of single rosters.

