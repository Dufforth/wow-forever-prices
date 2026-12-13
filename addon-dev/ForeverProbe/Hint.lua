-- Health hint test (Q16): a secret health percent goes through a curve straight into SetAlpha or
-- SetVertexColor. Our code never reads the value. Draw-only. All 6 variants are drawn at once, numbered,
-- for both hints. The panel opens by itself when a fight starts and hides after it; Screenshot() is the
-- evidence (at most 12 per fight, 2 fights). The real hints would use lower thresholds; 90% and 50% are easy to see.
local ADDON, P = ...
local type, pcall, ipairs, pairs = type, pcall, ipairs, pairs
local concat = table.concat
local G = _G
local H = { rows = {}, seen = {}, healReady = false }
P.hint = H

local THR = { heal = 0.9, finisher = 0.5 }
local UNIT = { heal = "player", finisher = "target" }
local EXPECTED, FULL = 5000, 10000 -- typed constants: the finisher threshold is expected hit / full health
-- id, label, scale of the percent, curve type, color curve?
local VARIANTS = {
  { "step01", "step curve, 0-1 scale, SetAlpha", 1, "Step" },
  { "step100", "step curve, 0-100 scale, SetAlpha", 100, "Step" },
  { "lin01", "steep linear curve, 0-1 scale, SetAlpha", 1, "Linear" },
  { "lin100", "steep linear curve, 0-100 scale, SetAlpha", 100, "Linear" },
  { "color01", "color curve, 0-1 scale, SetVertexColor", 1, "Step", true },
  { "special", nil, 1, "Step" },
}
local LEGEND = "1 step 0-1  2 step 0-100  3 line 0-1  4 line 0-100  5 color  6 special"
local MAXSHOTS, MAXFIGHTS, GAP = 12, 2, 3

---------------------------------------------------------------- curves
local function val(color, on)
  if not color then return on end
  local f = P.get("CreateColor")
  return f(1, 1, 1, on)
end

-- Fill a curve: 1 below the threshold, 0 above it. Returns true or the cleaned error.
local function fill(c, v, thr)
  local scale, kind, color = v[3], v[4], v[5]
  local types = P.get("Enum.LuaCurveType")
  if type(types) == "table" then pcall(c.SetType, c, types[kind]) end
  local ok, e = pcall(c.ClearPoints, c)
  if not ok then return P.cleanErr(e) end
  local x = thr * scale
  local pts
  if kind == "Step" then pts = { { 0, 1 }, { x, 0 } }
  else pts = { { 0, 1 }, { x, 1 }, { x + 0.002 * scale, 0 }, { scale, 0 } } end
  for _, p in ipairs(pts) do
    local okp, ee = pcall(function() return c:AddPoint(p[1], val(color, p[2])) end)
    if not okp then return P.cleanErr(ee) end
  end
  return true
end

local function build(v, thr)
  local mk = P.get(v[5] and "C_CurveUtil.CreateColorCurve" or "C_CurveUtil.CreateCurve")
  if type(mk) ~= "function" then return nil, "nofunc" end
  local ok, c = pcall(mk)
  if not ok then return nil, "err:" .. P.cleanErr(c) end
  local res = fill(c, v, thr)
  if res ~= true then return c, "err:" .. res end
  return c, "ok"
end

local function prepare(row, it)
  local thr = THR[row.hint]
  if it.v[1] == "special" and row.hint == "finisher" then thr = EXPECTED / FULL end
  it.curve, it.build = build(it.v, thr)
end

---------------------------------------------------------------- drawing
local function applyAlpha(frame, res) frame:SetAlpha(res) end
local function applyColor(tex, res)
  local r, g, b, a = res:GetRGBA()
  tex:SetVertexColor(r, g, b, a)
end

local function record(key, o)
  local sig = key .. (o.call or "") .. (o.apply or "") .. (o.rebuild or "") .. (o.build or "")
  if H.seen[sig] then return end
  H.seen[sig] = true
  P.note("q", key, o)
end

local function unitPresent(unit)
  if unit == "player" then return true end
  local f = G.UnitExists
  if type(f) ~= "function" then return true end
  local ok, e = pcall(f, unit)
  return ok and P.isSecret(e) or (ok and e == true)
end

local function drawItem(row, it)
  local v = it.v
  local o = { build = it.build }
  if v[1] == "special" and row.hint == "heal" then it.parent:SetAlpha(H.healReady and 1 or 0) else it.parent:SetAlpha(1) end
  if v[1] == "special" and row.hint == "finisher" then
    local r = fill(it.curve, v, EXPECTED / FULL)
    o.rebuild = r == true and "ok" or ("err:" .. r)
  end
  local f = P.get("UnitHealthPercent")
  if type(f) ~= "function" then o.call = "nofunc"
  elseif not it.curve then o.call = "nocurve"
  else
    local ok, res = pcall(f, row.unit, true, it.curve)
    if not ok then o.call = "err:" .. P.cleanErr(res)
    else
      o.call = P.shape(res)
      local ok2, e2 = pcall(v[5] and applyColor or applyAlpha, v[5] and it.tex or it.icon, res)
      o.apply = ok2 and "ok" or ("err:" .. P.cleanErr(e2))
    end
  end
  record(P.key("Q16", row.hint .. "." .. v[1]), o)
end

-- The bar and the game's own percent as text. The text takes the secret straight into SetText.
local function drawBar(row)
  local o = {}
  local ok3, e3 = pcall(function()
    row.bar:SetMinMaxValues(0, G.UnitHealthMax(row.unit))
    row.bar:SetValue(G.UnitHealth(row.unit))
  end)
  o.bar = ok3 and "ok" or ("err:" .. P.cleanErr(e3))
  local pf = P.get("UnitHealthPercent")
  if type(pf) == "function" then
    local ok, res = pcall(pf, row.unit, true)
    if ok then
      o.pct = P.shape(res)
      local ok2, e2 = pcall(function() row.pct:SetText(string.format("%.2f", res)) end)
      o.text_format = ok2 and "ok" or ("err:" .. P.cleanErr(e2))
      if not ok2 then
        local ok4, e4 = pcall(function() row.pct:SetText(res) end)
        o.text_direct = ok4 and "ok" or ("err:" .. P.cleanErr(e4))
      end
    else o.pct = "err:" .. P.cleanErr(res) end
  else o.pct = "nofunc" end
  record(P.key("Q16", row.hint .. ".bar"), o)
end

local function drawRow(row)
  if not unitPresent(row.unit) then
    for _, it in ipairs(row.items) do it.icon:SetAlpha(0) end
    pcall(row.pct.SetText, row.pct, "no target")
    return
  end
  for _, it in ipairs(row.items) do pcall(drawItem, row, it) end
  pcall(drawBar, row)
end

function H.refresh()
  local w = P.hwin
  if not w or not w:IsShown() then return end
  for _, hint in ipairs({ "heal", "finisher" }) do
    local row = H.rows[hint]
    if row then pcall(drawRow, row) end
  end
end

function H.onEvent() H.refresh() end

---------------------------------------------------------------- curve tests (edges, edits in combat, mouse)
local function edges(c, scale, thr)
  local x = thr * scale
  local out = {}
  for _, at in ipairs({ 0, x * 0.99, x, x * 1.01, scale }) do
    local ok, y = pcall(c.Evaluate, c, at)
    local n = ok and P.num(y)
    out[#out + 1] = n and string.format("%g", n) or "?"
  end
  return concat(out, ",")
end

local function curveTest()
  if not H.spare then return end
  local secretX = (function()
    local f = G.UnitHealth
    if type(f) ~= "function" then return nil end
    local ok, r = pcall(f, "player")
    return ok and P.isSecret(r) and r or nil
  end)()
  for _, v in ipairs(VARIANTS) do
    local o = {}
    local c = H.spare[v[1]]
    if not c and not P.inCombat() then c = build(v, 0.9); H.spare[v[1]] = c end
    local _, st = build(v, 0.9)
    o.build_new = st
    if c then
      if not P.inCombat() then fill(c, v, 0.9) end -- a fight may have changed the spare
      if not v[5] then o.edges = edges(c, v[3], 0.9) end
      local okc, ec = pcall(c.ClearPoints, c)
      o.edit_clear = okc and "nil" or ("err:" .. P.cleanErr(ec))
      local oka, ea = pcall(c.AddPoint, c, 0, val(v[5], 1))
      o.edit_add = oka and "nil" or ("err:" .. P.cleanErr(ea))
      local okn, n = pcall(c.GetPointCount, c)
      o.points_after = okn and P.shape(n) or "err"
      if secretX then
        local oke, y = pcall(c.Evaluate, c, secretX)
        o.evaluate_secret = oke and P.shape(y) or ("err:" .. P.cleanErr(y))
      end
      if not P.inCombat() then fill(c, v, 0.9) end -- put the spare back as it was
    else o.spare = "none" end
    P.emit("q", P.key("Q16", "curve." .. v[1]), o)
  end
  local m = {}
  for _, hint in ipairs({ "heal", "finisher" }) do
    local row = H.rows[hint]
    if row then P.tryM(m, hint .. "_icon_mouse_enabled", row.items[1].icon, "IsMouseEnabled") end
  end
  m.icon_mouse_enabled = m.heal_icon_mouse_enabled
  P.emit("q", P.key("Q16", "mouse"), m)
end
H.curveTest = curveTest
H.spare = {}

---------------------------------------------------------------- window
local W, ROWH = 330, 66
local function makeRow(w, hint, y)
  local row = { hint = hint, unit = UNIT[hint], items = {} }
  H.rows[hint] = row
  row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.label:SetPoint("TOPLEFT", w, "TOPLEFT", 10, y)
  row.label:SetText(hint == "heal" and "HEAL: your health, limit 90%" or "FINISHER: target health, limit 50%")
  row.bar = CreateFrame("StatusBar", nil, w)
  row.bar:SetSize(W - 20, 12)
  row.bar:SetPoint("TOPLEFT", w, "TOPLEFT", 10, y - 14)
  row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  local bg = row.bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.2, 0.2, 0.2, 0.9)
  local mark = row.bar:CreateTexture(nil, "OVERLAY")
  mark:SetSize(2, 16)
  mark:SetColorTexture(1, 1, 1, 1)
  mark:SetPoint("CENTER", row.bar, "LEFT", (W - 20) * THR[hint], 0)
  row.pct = row.bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.pct:SetPoint("LEFT", row.bar, "LEFT", 4, 0)
  for i, v in ipairs(VARIANTS) do
    local it = { v = v }
    row.items[i] = it
    local x = 10 + (i - 1) * 52
    local slot = w:CreateTexture(nil, "ARTWORK")
    slot:SetSize(26, 26)
    slot:SetPoint("TOPLEFT", w, "TOPLEFT", x, y - 32)
    slot:SetColorTexture(0.35, 0.35, 0.35, 0.8)
    local num = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    num:SetPoint("LEFT", slot, "RIGHT", 4, 0)
    num:SetText(tostring(i))
    it.parent = CreateFrame("Frame", nil, w)
    it.parent:SetSize(26, 26)
    it.parent:SetPoint("TOPLEFT", w, "TOPLEFT", x, y - 32)
    it.icon = CreateFrame("Frame", nil, it.parent)
    it.icon:SetAllPoints(it.parent)
    it.icon:EnableMouse(false)
    it.parent:EnableMouse(false)
    it.tex = it.icon:CreateTexture(nil, "OVERLAY")
    it.tex:SetAllPoints()
    if hint == "heal" then it.tex:SetColorTexture(0.2, 1, 0.3, 1) else it.tex:SetColorTexture(1, 0.8, 0, 1) end
    prepare(row, it)
  end
  return row
end

---------------------------------------------------------------- screenshots (the evidence)
local function stamp()
  local f = G.date
  if type(f) ~= "function" then return "?" end
  local ok, s = pcall(f, "%H%M%S")
  return (ok and type(s) == "string" and not P.isSecret(s) and #s < 10) and s or "?"
end

local function shot(kind)
  local d = P.db
  local s = d and d.shots
  if not s or s.off then return false end
  if H.fightShots >= MAXSHOTS then return false end
  H.fightShots = H.fightShots + 1
  local ok, e = pcall(G.Screenshot or error)
  s.n = s.n + 1
  local e2 = { n = s.n, f = s.fights, k = kind, c = P.inCombat(), at = stamp(), r = ok and "ok" or ("err:" .. P.cleanErr(e)) }
  if #s.list < 30 then s.list[#s.list + 1] = e2; d.bytes = (d.bytes or 0) + 80 end
  if not ok then H.shotErr = true; if H.ask then H.ask:Show() end end
  return ok
end

local function shotLoop(fight)
  if P.fight ~= fight or not P.inCombat() then return end
  if shot("tick") then P.after(GAP, "hint_shot", "any", function() shotLoop(fight) end, { sticky = true }) end
end

function H.onCombat(start)
  local d = P.db
  local s = d and d.shots
  if not s or s.off or not s.auto or not P.hwin then return end
  H.token = (H.token or 0) + 1
  if start then
    if s.fights >= MAXFIGHTS then return end
    s.fights = s.fights + 1
    H.fightShots = 0
    P.fight = s.fights
    P.hwin:Show()
    H.refresh()
    local fight = P.fight
    P.after(0.6, "hint_shot0", "any", function() if shot("start") then P.after(GAP, "hint_shot", "any", function() shotLoop(fight) end, { sticky = true }) end end, { sticky = true })
  elseif P.fight then
    local tok = H.token
    P.after(1.0, "hint_shot_end", "any", function() shot("end") end, { sticky = true })
    P.after(6, "hint_hide", "any", function()
      if H.token == tok and not P.inCombat() and P.hwin then P.hwin:Hide() end
    end, { sticky = true })
    P.fight = nil
  end
end

local function create()
  local w = CreateFrame("Frame", nil, UIParent)
  P.hwin = w
  w:SetSize(W, 215)
  w:SetPoint("LEFT", UIParent, "LEFT", 20, 120)
  w:SetFrameStrata("DIALOG")
  w:SetClampedToScreen(true)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", w.StopMovingOrSizing)
  local bg = w:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.1, 0.05, 0.14, 0.9)
  local t = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", w, "TOPLEFT", 10, -6)
  t:SetText("ForeverProbe health hint test (draws only)")
  makeRow(w, "heal", -22)
  makeRow(w, "finisher", -92)
  local lg = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  lg:SetPoint("TOPLEFT", w, "TOPLEFT", 10, -158)
  lg:SetWidth(W - 20)
  lg:SetJustifyH("LEFT")
  lg:SetText(LEGEND)
  local ready = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
  ready:SetSize(100, 20)
  ready:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 10, 8)
  ready:SetText("Heal ready: no")
  ready:SetScript("OnClick", function()
    H.healReady = not H.healReady
    ready:SetText("Heal ready: " .. (H.healReady and "yes" or "no"))
    H.refresh()
  end)
  local off = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
  off:SetSize(100, 20)
  off:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -10, 8)
  off:SetText("Turn test off")
  off:SetScript("OnClick", function()
    if P.db and P.db.shots then P.db.shots.off = true end
    w:Hide()
  end)
  -- fallback when Screenshot() fails: the user answers by hand
  local ask = CreateFrame("Frame", nil, w)
  ask:SetSize(100, 20)
  ask:SetPoint("BOTTOM", w, "BOTTOM", 0, 8)
  ask:Hide()
  H.ask = ask
  for i, txt in ipairs({ "Looked right", "Did not" }) do
    local b = CreateFrame("Button", nil, ask, "UIPanelButtonTemplate")
    b:SetSize(50, 20)
    b:SetPoint("LEFT", ask, "LEFT", (i - 1) * 50, 0)
    b:SetText(i == 1 and "OK" or "Bad")
    b:SetScript("OnClick", function()
      local key = "all|" .. P.state()
      local old = P.db and P.db.hint and P.db.hint[key] or { yes = 0, no = 0 }
      P.put("hint", key, { yes = old.yes + (i == 1 and 1 or 0), no = old.no + (i == 2 and 1 or 0) })
    end)
  end
  local acc = 0
  w:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 0.2 then return end
    acc = 0
    H.refresh()
  end)
  w:SetScript("OnShow", function()
    pcall(P.ev.RegisterUnitEvent, P.ev, "UNIT_HEALTH", "player", "target")
    pcall(P.ev.RegisterUnitEvent, P.ev, "UNIT_MAXHEALTH", "player", "target")
    pcall(P.ev.RegisterEvent, P.ev, "PLAYER_TARGET_CHANGED")
  end)
  w:SetScript("OnHide", function()
    pcall(P.ev.UnregisterEvent, P.ev, "UNIT_HEALTH")
    pcall(P.ev.UnregisterEvent, P.ev, "UNIT_MAXHEALTH")
    pcall(P.ev.UnregisterEvent, P.ev, "PLAYER_TARGET_CHANGED")
  end)
  w:Hide()
  H.spare = {}
  if not P.inCombat() then
    for _, v in ipairs(VARIANTS) do H.spare[v[1]] = build(v, 0.9) end -- spare curves, prepared before any fight
  end
  P.job("hint_curves", "ooc", curveTest, { sticky = true })
end

-- Built hidden shortly after login (out of combat) so a fight can show it without building anything.
function H.ensure(force)
  local s = P.db and P.db.shots
  if not P.hwin and not P.inCombat() and (force or (s and s.auto)) then create() end
end
function P.hintOpen()
  H.ensure(true)
  local w = P.hwin
  if not w then return end
  if w:IsShown() then w:Hide() else w:Show(); H.refresh() end
end

function H.reset()
  if P.db and P.db.shots then P.db.shots.off, P.db.shots.fights, P.db.shots.n = false, 0, 0 end
end
