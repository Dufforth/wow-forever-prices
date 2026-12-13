-- Dufforth Tweaks Helper, leveling guide: "Find my step" (user, 2026-12-10: "based on the quest i already did ... find
-- which step is the next or where i left over following guide to retake the questing order"). Pure, no game calls: the
-- game's answers come in as `facts`, the route as a RestedXP-engine model (GuideRx.lua), so it is tested with the real
-- route data. It reads the model (RxShown, RxRows, rec, Quest) and never changes it, and it never reorders a route.
--
-- facts = { loaded = bool, level = n, done = {[questId] = true}, log = {[id] = true}, ready = {[id] = true},
--           nDone = n }   (ready = in the log with every objective done, waiting for the hand-in)
--
-- How the step is chosen: each shown step's accept and hand-in lines are "events" that are done or not. Walking the
-- route in order, the place where most events before it are done and most events after it are not is the boundary
-- (a changepoint), so one quest done far ahead cannot drag you there. Grey, optional, group and dungeon quests weigh
-- nothing when not done (never a reason to go back). Several quests in the log and a hand-in ready count as progress.
local Guide = DufforthTweaksHelperGuide
local Find = {}
Guide.Find = Find

Find.MAX_SKIPPED = 200 -- the panel groups them by name
Find.MIN_EVIDENCE = 2 -- done quests needed before a place is offered at all

-- Quest levels at or below this are grey for a character of level L (the game's own formula, XP.GetGrayLevel).
function Find.GreyLevel(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - 5 - math.floor(level / 10) end
    if level <= 59 then return level - 1 - math.floor(level / 5) end
    return level - 9
end

local function Ids(v)
    local out = {}
    for _, x in ipairs(v or {}) do
        local n = tonumber(x)
        if n then out[#out + 1] = n end
    end
    return out
end

-- RestedXP's own quest rules on a step (GuideRx.lua RxCondition, same meaning): the step is skipped when it says so.
-- A step it skips today is not expected of you, so its quests never count against you.
local function QuestRuleSkips(rec, facts)
    for _, c in ipairs(rec.c or {}) do
        local kind, ids = c[1], Ids(c[2] and c[2].v)
        if #ids > 0 then
            local anyDone, allDone, onLog = false, true, false
            for _, id in ipairs(ids) do
                anyDone = anyDone or facts.done[id] == true
                allDone = allDone and facts.done[id] == true
                onLog = onLog or facts.log[id] == true
            end
            if kind == "isQuestTurnedIn" and not anyDone then return true end
            if kind == "isQuestAvailable" and allDone then return true end
            if kind == "isOnQuest" and not onLog then return true end
            if kind == "isNotOnQuest" and onLog then return true end
            if kind == "isQuestComplete" and not (onLog and facts.ready[ids[1]]) then return true end
            if kind == "isQuestNotComplete" and onLog and facts.ready[ids[1]] then return true end
        end
    end
    return false
end

local function PartLevels(name)
    local lo, hi = string.match(tostring(name or ""), "^0*(%d+)%-0*(%d+)")
    return tonumber(lo), tonumber(hi)
end

-- The events of the route in order: { n step, r row, kind, q id, w weight when not done, ready, done }.
function Find.Events(m, facts, skipPart)
    local ev, seen, grey = {}, {}, Find.GreyLevel(facts.level)
    local steps, rx = m.steps, m.route.rx
    for n = 1, #rx do
        local rec = rx[n]
        if rec.a and m:RxShown(n) and (skipPart == nil or rec.p ~= skipPart) then
            local ruled = QuestRuleSkips(rec, facts)
            for _, r in ipairs(m:RxRows(n)) do
                local row = steps[r]
                local kind, q = row[1], tonumber(row[2])
                if (kind == "accept" or kind == "turnin") and q and q > 0 then
                    local data = m:Quest(q)
                    local qtype = data and data[5] or ""
                    local done = facts.done[q] == true
                    local ready = false
                    if kind == "accept" then done = done or facts.log[q] == true
                    elseif not done and facts.log[q] and facts.ready[q] then ready = true end
                    local isGrey = data ~= nil and (tonumber(data[2]) or 99) <= grey
                    -- The same line again later in the route (a repeat, a loop): it is no new evidence either way.
                    local key, dup = q .. kind, false
                    if seen[key] then dup = true else seen[key] = true end
                    local w = dup and 0 or 1
                    if isGrey or ruled or rec.op or rec.hw or rec.g or (qtype ~= "" and qtype ~= nil) then w = 0 end
                    if dup then done = false end
                    ev[#ev + 1] = { n = n, r = r, kind = kind, q = q, zone = row[3], w = w, dup = dup, done = done or ready, ready = ready,
                                    grey = isGrey, sticky = rec.s == 1 or rec.s == true, qtype = qtype, data = data }
                end
            end
        end
    end
    return ev
end

-- Boundary k (0..#ev): events 1..k are behind you. Returns k, the gain and the counts.
function Find.Boundary(ev)
    local K = #ev
    local score, best, bestK, base = 0, -1, 0, 0
    for i = 1, K do if not ev[i].done then base = base + ev[i].w end end
    score = base -- k = 0: every weighted not-done event is ahead
    best, bestK = score, 0
    for k = 1, K do
        local e = ev[k]
        if e.done then score = score + 1 elseif not e.dup then score = score - e.w end
        if score >= best then best, bestK = score, k end -- ties go later: past zero-weight events, never past a weighted one
    end
    -- Stand right after the last done line, not after the grey or optional lines that follow it.
    while bestK > 0 and not ev[bestK].done do bestK = bestK - 1 end
    return bestK, best - base
end

-- The step to stand on once events 1..k are behind you. A ready hand-in is the step itself; otherwise the next
-- step after the last event's (the same step when a later line of it is still open). Never a side step.
local function PositionStep(m, ev, k)
    local last = ev[k]
    local rx = m.route.rx
    if not last then return nil end
    if last.ready then return last.n end
    local nextEv = ev[k + 1]
    if nextEv and nextEv.n == last.n then return last.n end
    local n = last.n + 1
    while rx[n] and not (m:RxShown(n) and not rx[n].s and not rx[n].hw and not rx[n].op) do n = n + 1 end
    if not rx[n] then return nil end
    return n
end

local function Confidence(m, facts, matched, conflicts, n)
    local rec = m.route.rx[n]
    local rank = 1 -- 3 sure, 2 likely, 1 weak
    if matched >= 5 and conflicts * 5 <= matched then rank = 3
    elseif matched >= Find.MIN_EVIDENCE and conflicts * 3 <= matched then rank = 2 end
    local lo, hi = PartLevels(m:RxPartName(rec.p))
    local far = false
    if lo and hi and (facts.level < lo - 2 or facts.level > hi + 3) then
        far = true; rank = math.max(1, rank - 1)
        if facts.level > hi + 10 or facts.level < lo - 10 then rank = 1 end -- ten levels off: never more than weak
    end
    return rank, far
end

-- The quests to catch up on, behind the step found (user, 2026-12-10: "which quest i need to do that are chain worth
-- to do to catchup my current steps"). Pick-ups you don't have, with level and place, in order of worth:
--   1 needed: a quest the next steps of the route need first (it is an earlier link of their quest chain);
--   2 chain: a quest whose chain goes on in the route ahead of you (the next links are still to do);
--   3 can do: at your level, not grey, no chain;  4 later: above your level for now.
-- Grey, group and dungeon quests are only counted ("ignored"); nothing here moves the step.
Find.WINDOW = 1 -- the parts after yours whose quests count as "next steps"

local function Prereqs(m, ev, k, facts, rec)
    local needed, aheadQ = {}, {}
    local lastPart = rec.p + Find.WINDOW
    for i = k + 1, #ev do
        local e = ev[i]
        if m.route.rx[e.n].p > lastPart then break end
        if not e.done and not e.dup then
            aheadQ[e.q] = true
            local q, hops = e.q, 0
            while hops < 20 do
                hops = hops + 1
                local data = m:Quest(q)
                local prev = data and tonumber(data[6]) or 0
                if prev <= 0 or facts.done[prev] or facts.log[prev] then break end
                needed[prev] = (needed[prev] or 0) + 1
                q = prev
            end
        end
    end
    return needed, aheadQ
end

local function ChainAhead(m, q, aheadQ, facts)
    local n, hops = 0, 0
    local data = m:Quest(q)
    local nxt = data and tonumber(data[7]) or 0
    while nxt > 0 and hops < 20 do
        hops = hops + 1
        if aheadQ[nxt] and not facts.done[nxt] then n = n + 1 end
        local d = m:Quest(nxt)
        nxt = d and tonumber(d[7]) or 0
    end
    return n
end

function Find.Skipped(ev, k, facts, m, n)
    local needed, aheadQ = Prereqs(m, ev, k, facts, m.route.rx[n])
    local all, seen, ignored = {}, {}, 0
    local function add(q, data, e)
        local lvl, minLvl = data and tonumber(data[2]) or 0, data and tonumber(data[3]) or 0
        local chain = ChainAhead(m, q, aheadQ, facts)
        local can = minLvl <= facts.level
        local prio = needed[q] and 1 or (chain > 0 and can and 2) or (can and 3) or 4
        local zone = e and e.zone or (data and type(data[9]) == "table" and data[9][1]) or nil
        all[#all + 1] = { q = q, level = lvl, minLevel = minLvl, title = data and data[1] or ("#" .. q), r = e and e.r,
                          n = e and e.n or 0, can = can, zone = zone, needed = needed[q] ~= nil, chain = chain, prio = prio }
    end
    for i = 1, k do
        local e = ev[i]
        if e.kind == "accept" and not e.done and not seen[e.q] then
            if e.w == 1 or (needed[e.q] and not e.grey) then seen[e.q] = true; add(e.q, e.data, e)
            elseif e.grey or e.qtype ~= "" then seen[e.q] = true; ignored = ignored + 1 end
        end
    end
    -- An earlier link the route itself never lists (a chain start you were never sent to): still needed.
    for q in pairs(needed) do
        if not seen[q] then
            local data = m:Quest(q)
            if data and (tonumber(data[2]) or 0) > Find.GreyLevel(facts.level) then seen[q] = true; add(q, data, nil) end
        end
    end
    table.sort(all, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        if a.n ~= b.n then return a.n < b.n end
        return a.q < b.q
    end)
    local out, more = {}, 0
    for _, e in ipairs(all) do
        if #out < Find.MAX_SKIPPED then out[#out + 1] = e else more = more + 1 end
    end
    return out, more, ignored
end

-- Hand-ins that are ready but behind the step found (you can turn them in on the way).
function Find.Waiting(ev, k, n)
    local out = {}
    for i = 1, k do
        local e = ev[i]
        if e.ready and e.n ~= n then
            out[#out + 1] = { q = e.q, n = e.n, r = e.r, title = e.data and e.data[1] or ("#" .. e.q) }
        end
    end
    return out
end

local function Describe(m, ev, k, n)
    -- What the step asks: its first quest line (accept / turn in / do), else its first line.
    local rows = m:RxRows(n)
    local pick
    for _, r in ipairs(rows) do
        local kind = m.steps[r][1]
        if kind == "turnin" or kind == "accept" or kind == "do" then pick = pick or r end
    end
    pick = pick or rows[1]
    local row = pick and m.steps[pick]
    local q = row and tonumber(row[2])
    local data = q and q > 0 and m:Quest(q) or nil
    return { kind = row and row[1] or nil, r = pick, q = q, title = data and data[1] or nil }
end

-- The result for one route: choices (best first, at most two, in different parts).
-- Returns { status = "loading" | "none" | "ok", choices = {...} }.
function Find.Run(m, facts)
    if not facts.loaded then return { status = "loading", choices = {} } end
    local out = { status = "none", choices = {}, level = facts.level }
    local skipPart
    for _ = 1, 2 do
        local ev = Find.Events(m, facts, skipPart)
        local k, gain = Find.Boundary(ev)
        local matched, conflicts = 0, 0
        for i = 1, #ev do
            if i <= k and ev[i].done then matched = matched + 1 end
            if i <= k and not ev[i].done then conflicts = conflicts + ev[i].w end
            if i > k and ev[i].done then conflicts = conflicts + 1 end
        end
        if k == 0 or matched < Find.MIN_EVIDENCE then break end
        local n = PositionStep(m, ev, k)
        if not n then
            out.status = "ok"; out.finished = true
            break
        end
        local rank, far = Confidence(m, facts, matched, conflicts, n)
        local skipped, more, ignored = Find.Skipped(ev, k, facts, m, n)
        local rec = m.route.rx[n]
        out.choices[#out.choices + 1] = { n = n, p = rec.p, part = m:RxPartName(rec.p), number = m:RxNumber(n),
            conf = rank, far = far, matched = matched, conflicts = conflicts, gain = gain - conflicts,
            ask = Describe(m, ev, k, n), waiting = Find.Waiting(ev, k, n), skipped = skipped, moreSkipped = more, ignored = ignored }
        out.status = "ok"
        skipPart = rec.p
    end
    return out
end

-- The answer over several routes. runs[1] is the route the guide is on: its own choices always come first, so the
-- panel never points at a part the guide cannot show (user, 2026-12-12: it named "Desolace", a part of the route
-- without dungeons, while the guide was on the dungeons route). Another route is offered only when it is surer.
function Find.Compare(runs)
    local out = { choices = {}, status = "none" }
    local function take(run, c)
        c.route = run.route
        out.choices[#out.choices + 1] = c
    end
    local mine = runs[1]
    for i, c in ipairs(mine and mine.result.choices or {}) do if i <= 2 then take(mine, c) end end
    local best, from
    for i = 2, #runs do
        local c = runs[i].result.choices[1]
        if c and (not best or c.conf > best.conf or (c.conf == best.conf and c.gain > best.gain)) then best, from = c, runs[i] end
    end
    if best and (#out.choices == 0 or best.conf > out.choices[1].conf) then
        if #out.choices > 1 then table.remove(out.choices) end
        take(from, best)
    end
    if #out.choices > 0 then out.status = "ok" end
    for _, run in ipairs(runs) do
        if run.result.status == "loading" then out.status = "loading" end
        if run.result.finished then out.finished = true end
    end
    return out
end

-- The part the usual join gives for this level, when nothing matches ("No quest of the route is done").
function Find.UsualPart(m)
    local n = m.RxJoin and m:RxJoin() or 1
    local rec = m.route.rx[n]
    return rec and { n = n, p = rec.p, part = m:RxPartName(rec.p) } or nil
end

-- ---- The panel's words (pure; GuideFindUI.lua only draws them) ----
-- One short line per row, the long text in its hover. in = { result, now = {part, number}, L, quest = fn(ask) or nil,
-- rxp = bool }. Returns { rows = { {text, tip, style} }, buttons = { {label, choice} } }.
Find.MAX_CHAINS = 4

function Find.Zone(part) return (string.gsub(tostring(part or "?"), "^%d+%-%d+%s*", "")) end

-- The skipped quests as one row per quest name (a chain lists the same name several times).
function Find.Chains(skipped)
    local out, byName = {}, {}
    for _, s in ipairs(skipped or {}) do
        local g = byName[s.title]
        if not g then
            g = { title = s.title, quests = {}, prio = s.prio }
            byName[s.title] = g
            out[#out + 1] = g
        end
        g.quests[#g.quests + 1] = s
        if s.prio < g.prio then g.prio = s.prio end
    end
    return out
end

local function QuestLine(L, s)
    return string.format(L["level %d, %s"], s.level, s.zone or "?")
end

local function ChainRows(L, c, add)
    local chains = Find.Chains(c.skipped)
    if #chains == 0 and (c.ignored or 0) == 0 then return end
    if #chains > 0 then add(string.format(L["Quests you skipped (%d):"], #chains), nil, "head") end
    local more = {}
    for i, g in ipairs(chains) do
        if i > Find.MAX_CHAINS then
            more[#more + 1] = g.title
        else
            local n = #g.quests
            local text = g.title .. (n > 1 and string.format(" x%d", n) or "")
            if g.prio == 1 then text = text .. " - " .. L["needed next"]
            elseif g.prio == 4 then text = text .. " - " .. L["too low level yet"] end
            local tip = { g.title }
            for _, s in ipairs(g.quests) do tip[#tip + 1] = QuestLine(L, s) end
            if g.prio == 1 then tip[#tip + 1] = L["Your next steps need it: do it first."] end
            add(text, table.concat(tip, "\n"), g.prio <= 2 and "good" or (g.prio == 4 and "dim" or nil))
        end
    end
    if #more > 0 then add(string.format(L["+ %d more quests"], #more), table.concat(more, "\n"), "dim") end
    if (c.ignored or 0) > 0 then add(string.format(L["%d old or group quests left out"], c.ignored), L["Grey quests and group or dungeon quests: not worth going back for."], "dim") end
end

local function Where(L, c) return string.format(L["%s, step %s"], Find.Zone(c.part), tostring(c.number or "?")) end

local function Ask(L, c, quest)
    local kind = c.ask and c.ask.kind
    local title = quest and quest(c.ask) or (c.ask and c.ask.title)
    local word = kind == "turnin" and L["Turn in"] or kind == "accept" and L["Pick up"] or kind == "do" and L["Do"] or nil
    return word and title and (word .. ": " .. title) or nil
end

local SURE = { [3] = "sure", [2] = "fairly sure", [1] = "weak guess" }

function Find.View(inp)
    local L, result, now = inp.L, inp.result, inp.now
    local rows, buttons = {}, {}
    local function add(text, tip, style) rows[#rows + 1] = { text = text, tip = tip or text, style = style } end
    local c, other = result.choices[1], result.choices[2]
    if now and now.part then
        add(string.format(L["Guide is at: %s, step %s"], Find.Zone(now.part), tostring(now.number or "?")),
            string.format(L["Part %s, step %s."], now.part, tostring(now.number or "?")))
    end
    local here = now and c.part == now.part and c.number == now.number and c.route == now.route
    if here then
        add(L["That is where you are."], nil, "good")
    else
        add(string.format(L["You are at: %s"], Where(L, c)), string.format(L["Part %s, step %s."], c.part, tostring(c.number or "?")), "gold")
    end
    add(string.format(L["Why: your finished quests reach here (%s)"], L[SURE[c.conf]]),
        string.format(L["%d route quest steps before it are done, %d are not."], c.matched, c.conflicts), c.conf == 1 and "warn" or nil)
    if c.far then add(L["Your level is far from this part."], nil, "warn") end
    local ask = Ask(L, c, inp.quest)
    if ask and not here then add(string.format(L["There: %s"], ask), ask) end
    local waiting = c.waiting or {}
    if #waiting > 0 then
        local names = {}
        for _, w in ipairs(waiting) do names[#names + 1] = w.title end
        add(string.format(L["Ready to hand in: %d quests"], #waiting), table.concat(names, "\n"), "good")
    end
    ChainRows(L, c, add)
    if inp.rxp and not here then
        add(L["RestedXP is on: pick that step there too."],
            string.format(L["In RestedXP pick part %s, step %s. The button shows it here until RestedXP moves."], c.part, tostring(c.number or "?")), "gold")
    end
    local function button(i, choice)
        local label = string.format(L["Go to %s"], Where(L, choice))
        if choice.conf == 1 then label = inp.confirm == i and L["Press again to go"] or (label .. " (?)") end
        buttons[#buttons + 1] = { label = label, choice = i, tip = string.format(L["Puts the guide on part %s, step %s. Undo puts it back."], choice.part, tostring(choice.number or "?")) }
    end
    if not here then button(1, c) end
    if other and not (now and other.part == now.part and other.number == now.number) then button(2, other) end
    return { rows = rows, buttons = buttons }
end
