-- The checklist window and the one slash command. Nothing here is printed to chat.
local ADDON, P = ...
local type, pcall, ipairs = type, pcall, ipairs
local G = _G

local STEPS = {
  { "login", "Log in. The tests run by themselves for about a minute." },
  { "fight", "Fight one normal enemy until it dies. Keep another enemy or NPC in view and point the mouse at it once." },
  { "post", "After the fight, wait 3 seconds. Nothing to press." },
  { "mem", "Press the memory button (not in combat; the game stops about 1 second). It also happens by itself about 5 minutes after login, after the garbage counters finish." },
  { "reload", "Type /reload to save the results." },
}
local GREEN, YELLOW, GREY = "|cff40ff40", "|cffffd100", "|cffa0a0a0"

local function done(key) return P.db and P.db.steps and P.db.steps[key] == true end

local function lines()
  local out, nextText = {}, nil
  for i, s in ipairs(STEPS) do
    local text = s[2]
    if s[1] == "login" and not done("login") and P.walk then
      local total = #(P.names or {}) + #(P.ghosts or {})
      text = text .. " (names " .. P.walk.i .. "/" .. total .. ")"
    end
    if done(s[1]) then out[i] = GREEN .. "DONE  " .. "|r" .. GREY .. text .. "|r"
    elseif not nextText then nextText = s[2]; out[i] = YELLOW .. "NEXT  " .. "|r" .. text
    else out[i] = "TODO  " .. text end
  end
  local opt = done("dungeon") and "DONE  " or "OPTIONAL  "
  out[#out + 1] = GREY .. opt .. "Only if you are in a dungeon anyway: fight once there. Never travel for this.|r"
  local final
  if done("reload") then final = GREEN .. "Done, you can turn this addon off.|r"
  else final = YELLOW .. "Not finished yet. Follow the NEXT line.|r" end
  return out, final
end

function P.uiCreate()
  if P.win then return end
  local f = CreateFrame("Frame", nil, UIParent)
  P.win = f
  f:SetSize(380, 365)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.04, 0.06, 0.14, 0.94)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
  title:SetText("ForeverProbe - read-only test, type /fprobe to reopen")
  f.rows = {}
  for i = 1, #STEPS + 1 do
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -26 - (i - 1) * 32)
    fs:SetWidth(360)
    fs:SetJustifyH("LEFT")
    f.rows[i] = fs
  end
  f.final = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.final:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 12)
  local btn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  btn:SetSize(250, 24)
  btn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 64)
  btn:SetText("Measure memory now (about 1 s freeze)")
  btn:SetScript("OnClick", function()
    if P.count then pcall(P.count, "click|mem|" .. P.state()) end
    if P.inCombat() then return end
    P.job("mem_request", "ooc", P.mem.request, { sticky = true })
  end)
  f.mem = btn
  local hbtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  hbtn:SetSize(250, 24)
  hbtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 36)
  hbtn:SetText("Health hint test (optional, draws only)")
  hbtn:SetScript("OnClick", function() if P.hintOpen then pcall(P.hintOpen) end end)
  local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  close:SetSize(60, 24)
  close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 64)
  close:SetText("Hide")
  close:SetScript("OnClick", function() f:Hide() end)
  P.uiRefresh()
end

function P.uiRefresh()
  local f = P.win
  if not f or not f:IsShown() then return end
  local out, final = lines()
  for i, fs in ipairs(f.rows) do fs:SetText(out[i] or "") end
  f.final:SetText(final)
  f.mem:SetEnabled(not P.inCombat())
  f.mem:SetText(done("mem") and "Measure memory again (about 1 s freeze)" or "Measure memory now (about 1 s freeze)")
end

G.SLASH_FOREVERPROBE1 = "/fprobe"
G.SlashCmdList["FOREVERPROBE"] = function(msg)
  if msg == "auto" and P.db and P.db.shots then -- turn the automatic panel and screenshots on again (needs a /reload to build the panel)
    P.db.shots.auto, P.db.shots.off, P.db.shots.fights = true, false, 0
    if P.hint then pcall(P.hint.ensure) end
    return
  end
  if not P.win then return end
  if P.win:IsShown() then P.win:Hide() else P.win:Show(); P.uiRefresh() end
end
