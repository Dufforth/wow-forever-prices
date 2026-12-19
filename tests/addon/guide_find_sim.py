"""Find my step (GuideFind.lua) on the REAL route data (user, 2026-12-10: "based on the quest i already did ... find
which step is the next or where i left over"). Characters are made up: each one is "someone who followed the RestedXP
Durotar route and stopped / skipped / did one quest far ahead ...", built from the route's own quest lines, so the
expected step is known from the route and not from the matcher. Also the loading case and the second choice."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rxp_sim import ADDON, check, runtime  # noqa: E402
import rxp_sim  # noqa: E402

HELPERS = r'''
D = DufforthTweaksHelperGuideData
F = DufforthTweaksHelperGuide.Find
function MODEL(route, level, race, class)
  local T = NEWT({ level = level or 20, race = race or "Orc", class = class or "WARRIOR" })
  return G.NewModel(D, route or "Durotar", GAME(T), { skipped = {} })
end
-- Every quest line of the route, in order, with the step it is in: { n, q, kind }.
function LINES(m)
  local out = {}
  for n = 1, #m.route.rx do
    if m:RxShown(n) and m.route.rx[n].a then
      for _, r in ipairs(m:RxRows(n)) do
        local row = m.steps[r]
        if (row[1] == "accept" or row[1] == "turnin") and tonumber(row[2]) and row[2] > 0 then
          out[#out + 1] = { n = n, q = row[2], kind = row[1], r = r }
        end
      end
    end
  end
  return out
end
function FACTS(level) return { loaded = true, level = level, done = {}, log = {}, ready = {}, nDone = 0 } end
-- Someone who did the route up to line i: accepts are "in the log" or done, turn-ins done.
function FOLLOWED(lines, upto, level)
  local f = FACTS(level)
  for i = 1, upto do
    local l = lines[i]
    if l.kind == "turnin" then f.done[l.q] = true; f.log[l.q] = nil; f.nDone = f.nDone + 1
    elseif not f.done[l.q] then f.log[l.q] = true end
  end
  return f
end
function LVL(m, line) local lo = string.match(m:RxPartName(m.route.rx[line.n].p), "^0*(%d+)") return (tonumber(lo) or 1) + 1 end
function POS(res) local c = res.choices[1] return c and c.n or -1 end
'''


def lua():
    lu = runtime()
    lu.execute((ADDON / "GuideData.lua").read_text(encoding="utf-8"))
    lu.execute((ADDON / "GuideFind.lua").read_text(encoding="utf-8"))
    lu.execute(HELPERS)
    return lu


def real_character(lu):
    """The character the game last saved in the addon's guide probe (completed quests, log, level): read with a script
    only, no names printed. Skipped when the file is not there."""
    import glob
    import lupa.lua51 as L
    files = glob.glob(r"D:/World of Warcraft/_forever_/WTF/Account/*/SavedVariables/DufforthTweaksHelper.lua")
    if not files:
        print("SKIP real character (no SavedVariables)")
        return
    sv = L.LuaRuntime()
    sv.execute(Path(files[0]).read_text(encoding="utf-8", errors="replace"))
    probe = sv.eval("DufforthTweaksHelperDB and DufforthTweaksHelperDB.guideProbe")
    if not probe or not probe["completed"]:
        print("SKIP real character (no probe)")
        return
    done = [int(x) for x in str(probe["completed"]).split(",") if x.strip().isdigit()]
    log = [int(str(x).split(":")[0]) for x in str(probe["log"]).split(";") if str(x).split(":")[0].isdigit()]
    level, cls, race = int(probe["level"]), str(probe["class"]), str(probe["race"])
    lu.execute(f'RM = MODEL("Durotar", {level}, "{race}", "{cls}"); RF = FACTS({level})')
    for q in done:
        lu.execute(f"RF.done[{q}] = true")
    for q in log:
        lu.execute(f"RF.log[{q}] = true")
    lu.execute("RR = F.Run(RM, RF); RC = RR.choices[1]")
    st = lu.eval("RR.status")
    check(f"real character (level {level}): a step is found", st == "ok", st)
    if st != "ok":
        return
    part, num, conf = lu.eval("RC.part"), lu.eval("RC.number"), lu.eval("RC.conf")
    lo = int(part.split("-")[0]) if part[:1].isdigit() else 0
    hi = int(part.split("-")[1].split(" ")[0]) if part[:1].isdigit() else 99
    print(f"  real: part '{part}' step {num}, conf {conf}, skipped {lu.eval('#RC.skipped')}, ignored {lu.eval('RC.ignored')}")
    # The save changes as the character plays: levels gained before the next hand-in put it past the part, and the
    # finder then has to say so ("far", never "sure") instead of moving the step. Same limits as GuideFind.lua.
    far = level < lo - 2 or level > hi + 3
    check("  ...in a part that fits the level, or flagged far and not 'sure'",
          bool(lu.eval("RC.far")) == far and (not far or conf < 3), (part, level, conf))
    check("  ...a second choice is offered or the first is sure", lu.eval("#RR.choices") == 2 or conf >= 2, conf)


def main():
    lu = lua()
    ev = lu.eval
    lu.execute('M = MODEL("Durotar", 20); L = LINES(M); NL = #L')
    nl = ev("NL")
    check("real Durotar route has plenty of quest lines", nl > 400, nl)

    # 1. Followed the route and stopped: after quest line i, the next shown step is where you are.
    for frac in (0.15, 0.4, 0.7):
        i = int(nl * frac)
        lu.execute(f'''I = {i}; local lines = L; local f = FOLLOWED(L, I, LVL(M, L[I])); R = F.Run(M, f)
          LAST = L[I]; NEXT = L[I + 1]''')
        n, last_n = ev("POS(R)"), ev("LAST.n")
        nxt_n = ev("NEXT.n")
        ok = last_n <= n <= nxt_n
        check(f"followed the route and stopped at line {i}: step {n} between {last_n} and {nxt_n}", ok)
        check(f"  ...sure about it (conf 3)", ev("R.choices[1].conf") == 3, ev("R.choices[1].conf"))
    # Same part as the stop point.
    lu.execute('I = math.floor(NL * 0.4); R = F.Run(M, FOLLOWED(L, I, LVL(M, L[I])))')
    check("stop point's part is the part found", ev("R.choices[1].p") == ev("M.route.rx[L[I].n].p"))

    lu.execute('F.MAX_SKIPPED = 500')
    # 2. Skipped quests: three pick-ups in the stretch behind are not done.
    lu.execute('''
      I = math.floor(NL * 0.5); local f = FOLLOWED(L, I, LVL(M, L[I])); SK = {}
      for j = I - 120, I - 1 do
        local l = L[j]
        if l.kind == "accept" and #SK < 3 then
          local d = M:Quest(l.q)
          if d and d[2] > F.GreyLevel(LVL(M, L[I])) then SK[#SK + 1] = l.q; f.done[l.q] = nil; f.log[l.q] = nil end
        end
      end
      R = F.Run(M, f); C = R.choices[1]''')
    check("skipped quests: same step as with none skipped (within 3 steps)",
          abs(ev("C.n") - ev("POS(F.Run(M, FOLLOWED(L, I, LVL(M, L[I]))))")) <= 3, ev("C.n"))
    listed = ev("(function() local n = 0 for _, s in ipairs(C.skipped) do for _, q in ipairs(SK) do if s.q == q then n = n + 1 end end end return n end)()")
    check("skipped quests are listed (3 of 3, with level and place)", listed == 3, listed)
    check("a skipped quest at your level is marked can-do",
          ev("(function() for _, s in ipairs(C.skipped) do if s.q == SK[1] then return s.can and s.level > 0 end end end)()"))

    # 2b. Grey quests are not listed as skipped and never move you back.
    lu.execute('''
      local f = FOLLOWED(L, I, 60)
      for j = 1, I do local l = L[j]
        if l.kind == "accept" then f.done[l.q] = nil; f.log[l.q] = nil end end
      R2 = F.Run(M, f); C2 = R2.choices[1]; GREYLISTED = 0
      for _, s in ipairs(C2 and C2.skipped or {}) do if s.level <= F.GreyLevel(60) then GREYLISTED = GREYLISTED + 1 end end''')
    check("level 60: grey quests never listed as skipped", ev("GREYLISTED") == 0, ev("GREYLISTED"))

    # 3. One-off far ahead: one quest done 1000+ lines ahead changes nothing.
    lu.execute('''
      I = math.floor(NL * 0.3); local f = FOLLOWED(L, I, LVL(M, L[I])); BASE = POS(F.Run(M, f))
      f.done[L[math.min(NL, I + 600)].q] = true; AHEAD = POS(F.Run(M, f))''')
    check("one quest done far ahead does not move the answer", ev("BASE") == ev("AHEAD"), (ev("BASE"), ev("AHEAD")))
    lu.execute('''
      local f = FOLLOWED(L, I, LVL(M, L[I]))
      for k = 1, 3 do f.done[L[I + 250 + k].q] = true end
      THREE = POS(F.Run(M, f))''')
    check("three quests done far ahead (a different zone) still do not", ev("THREE") == ev("BASE"), (ev("THREE"), ev("BASE")))

    # 4. Quest ready to hand in: the answer is the hand-in step.
    lu.execute('''
      I = math.floor(NL * 0.4)
      while L[I].kind ~= "turnin" do I = I + 1 end
      local f = FOLLOWED(L, I - 1, LVL(M, L[I]))
      local q = L[I].q
      f.log[q] = true; f.ready[q] = true
      R = F.Run(M, f); HAND = L[I].n''')
    check("hand-in ready: step is the turn-in step", ev("POS(R)") == ev("HAND"), (ev("POS(R)"), ev("HAND")))
    check("  ...it asks to turn that quest in", ev("R.choices[1].ask.kind") == "turnin" or ev("R.choices[1].ask.q") == ev("L[I].q"))

    # 4b. Accepted, objectives open (in the log, not ready): after the accept, never past it.
    lu.execute('''
      I = math.floor(NL * 0.4)
      while L[I].kind ~= "accept" do I = I + 1 end
      local f = FOLLOWED(L, I - 1, LVL(M, L[I])); f.log[L[I].q] = true
      R = F.Run(M, f); ACC = L[I].n''')
    check("quest in the log, open: answer is at or after its pick-up, before the next not-done line",
          ev("POS(R)") >= ev("ACC") and ev("POS(R)") <= ev("L[I + 1].n") + 1, (ev("POS(R)"), ev("ACC")))

    # 5. Two possible routes / parts.
    lu.execute('''
      MA = MODEL("Durotar", 20); MB = MODEL("Durotar (dungeons)", 20)
      local la, lb = LINES(MA), LINES(MB)
      local fa = FOLLOWED(la, math.floor(#la * 0.4), LVL(MA, la[math.floor(#la * 0.4)]))
      CMP = F.Compare({ { route = "Durotar", result = F.Run(MA, fa) }, { route = "Durotar (dungeons)", result = F.Run(MB, fa) } })''')
    check("two routes fit: best two choices offered, not one guess", ev("#CMP.choices") == 2, ev("#CMP.choices"))
    lu.execute('''
      MC = MODEL("Mulgore", 20, "Tauren"); LC = LINES(MC)
      CMP2 = F.Compare({ { route = "Durotar", result = F.Run(MA, FOLLOWED(LINES(MA), math.floor(#LINES(MA) * 0.4), 24)) },
                         { route = "Mulgore", result = F.Run(MC, FACTS(20)) } })''')
    check("a route with no match is not offered as a choice", ev("(function() for _, c in ipairs(CMP2.choices) do if c.route == 'Mulgore' then return false end end return #CMP2.choices > 0 end)()"))

    # 5b. Level far from the matched part: weaker and flagged.
    lu.execute('''
      local f = FOLLOWED(L, math.floor(NL * 0.3), 58); R = F.Run(M, f); FAR = R.choices[1]''')
    check("level 58 on an early part: flagged far, not 'sure'", ev("FAR.far") == True and ev("FAR.conf") < 3,
          (ev("FAR.far"), ev("FAR.conf")))
    # 5c. Just past the part (2026-12-19: level 21 still on 12-17 The Barrens): the step stays, the flag starts at 21.
    lu.execute('''
      local NM = MODEL("Durotar", 20); local NL, NI = LINES(NM), 0
      for i, l in ipairs(NL) do if string.find(NM:RxPartName(NM.route.rx[l.n].p), "12-17 The Barrens", 1, true) then NI = i end end
      N20 = F.Run(NM, FOLLOWED(NL, NI - 20, 20)).choices[1]
      N21 = F.Run(NM, FOLLOWED(NL, NI - 20, 21)).choices[1]''')
    check("level 20 on 12-17: in that part, not far", "12-17" in ev("N20.part") and not ev("N20.far"), ev("N20.part"))
    check("level 21 on 12-17: same step, flagged far, not 'sure'",
          ev("N21.n") == ev("N20.n") and ev("N21.far") == True and ev("N21.conf") < 3, (ev("N21.part"), ev("N21.conf")))

    # 6. Completed list not loaded / empty / nothing matches.
    lu.execute('f0 = FACTS(20); f0.loaded = false; RL = F.Run(M, f0)')
    check("list not loaded: status loading, no choices", ev("RL.status") == "loading" and ev("#RL.choices") == 0)
    lu.execute('f1 = FACTS(20); RN = F.Run(M, f1); UP = F.UsualPart(M)')
    check("loaded but nothing done: status none", ev("RN.status") == "none")
    check("  ...the usual part for the level is offered", ev("UP ~= nil") and ev("UP.part ~= ''"))
    lu.execute('f2 = FACTS(20); f2.done[99999] = true; f2.done[88888] = true; RX = F.Run(M, f2)')
    check("quests that are in no route: status none", ev("RX.status") == "none")
    lu.execute('f3 = FOLLOWED(L, 3, 20); R3 = F.Run(M, f3)')
    check("one or two quests only: not enough to offer a step", ev("R3.status") == "none" or ev("R3.choices[1].conf") == 1)

    # 7. Steps without quests, side steps: never the answer.
    lu.execute('''
      I = math.floor(NL * 0.5); local f = FOLLOWED(L, I, LVL(M, L[I])); R = F.Run(M, f); SN = M.route.rx[POS(R)]''')
    check("the step found is a plain step, not a side step", not ev("SN.s"))

    # 7b. Catch-up quests: a quest behind you that the next steps' chain needs comes first and is marked needed.
    lu.execute('''
      I = math.floor(NL * 0.45); local f = FOLLOWED(L, I, LVL(M, L[I])); NEEDQ = nil
      local doneq = {}
      for j = 1, I do doneq[L[j].q] = L[j] end
      for j = I + 1, I + 120 do
        local d = M:Quest(L[j].q); local pq = d and tonumber(d[6]) or 0
        if L[j].kind == "accept" and pq > 0 and doneq[pq] and doneq[pq].kind == "accept" and not f.done[L[j].q] then
          local pd = M:Quest(pq)
          if pd and pd[2] > F.GreyLevel(LVL(M, L[I])) then NEEDQ = pq; break end
        end
      end
      if NEEDQ then f.done[NEEDQ] = nil; f.log[NEEDQ] = nil end
      RN2 = F.Run(M, f); CN = RN2.choices[1]; FIRST = CN and CN.skipped[1]''')
    if ev("NEEDQ") is not None:
        check("a chain start the next steps need is listed, marked needed (first group)",
              ev("(function() for _, s in ipairs(CN.skipped) do if s.q == NEEDQ then return s.needed == true and s.prio == 1 end end return false end)()"), ev("FIRST and FIRST.title"))
    else:
        print("SKIP no chain pair found in this stretch")
    lu.execute('''
      local nonneeded, order = true, true
      for i, s in ipairs(CN and CN.skipped or {}) do if i > 1 and s.prio < CN.skipped[i - 1].prio then order = false end end
      ORDER = order''')
    check("catch-up list is ordered needed, chain, can do, later", ev("ORDER") == True)

    # 8. Class and race limits: a Mage does not get the Warrior's class quests as skipped.
    lu.execute('''
      MM = MODEL("Durotar", 20, "Orc", "MAGE"); LM = LINES(MM)
      local fm = FOLLOWED(LM, math.floor(#LM * 0.4), LVL(MM, LM[math.floor(#LM * 0.4)])); RM = F.Run(MM, fm); WARQ = {}
      for _, l in ipairs(LINES(M)) do WARQ[l.q] = true end
      local mine = {} for _, l in ipairs(LM) do mine[l.q] = true end
      BAD = 0
      for _, s in ipairs(RM.choices[1].skipped) do if not mine[s.q] then BAD = BAD + 1 end end''')
    check("a Mage's list holds only quests on a Mage's route", ev("BAD") == 0)

    real_character(lu)
    return 1 if rxp_sim.failed else 0


if __name__ == "__main__":
    sys.exit(main())
