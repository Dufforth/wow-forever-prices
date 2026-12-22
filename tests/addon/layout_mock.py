"""Geometry on top of forever_mock: anchors become rectangles, so a test can see what overlaps or sticks out.

    game = layout_mock.Game(locale="enUS", token="WARRIOR")      the whole addon loaded on a 1366x768 screen
    layout_mock.problems(game, "DufforthTweaksHelperMenu")       visible overlaps / overflows under that frame

Font sizes are estimates (half the font size per letter), so a margin of TOL pixels is allowed.
"""
import os
from pathlib import Path

import forever_mock

ROOT = Path(__file__).resolve().parents[2]
ADDON = ROOT / "addon" / "DufforthTweaksHelper"

GEOMETRY = r"""
local M = MOCK_METHODS
local W, H = 1366, 768
UIParent.width, UIParent.height, UIParent.isScreen = W, H, true

local FONT = { GameFontNormal = 12, GameFontHighlight = 12, GameFontNormalSmall = 10, GameFontHighlightSmall = 10,
    GameFontDisableSmall = 10, GameFontNormalLarge = 16, GameFontHighlightLarge = 16, GameFontDisable = 12 }
local rawSetText = M.SetText

function M:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y = self.parent, point, 0, 0
    if type(a) == "number" then x, y = a, b or 0
    elseif a ~= nil then
        rel = type(a) == "string" and _G[a] or a
        if type(b) == "string" then relPoint, x, y = b, c or 0, d or 0 else x, y = b or 0, c or 0 end
    end
    self.points = self.points or {}
    for i, p in ipairs(self.points) do
        if p[1] == point then self.points[i] = { point, rel, relPoint, x, y }; return end
    end
    self.points[#self.points + 1] = { point, rel, relPoint, x, y }
end
function M:ClearAllPoints() self.points = {} end
function M:SetAllPoints(other)
    other = type(other) == "table" and other or self.parent
    self.points = { { "TOPLEFT", other, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", other, "BOTTOMRIGHT", 0, 0 } }
end
function M:SetSize(w, h) self.width, self.height = w, h end
function M:SetWidth(w) self.width = w end
function M:SetHeight(h) self.height = h end
function M:SetScale(s) self.scale = s end
function M:GetScale() return self.scale or 1 end
function M:GetEffectiveScale() return 1 end
function M:SetFont(_, size) self.size = size; return true end
function M:GetFont() return "Fonts\\FRIZQT__.TTF", self.size or 12, "" end
function M:SetFontObject(o) self.size = FONT[o] or self.size end
function M:SetNormalFontObject(o) self.size = FONT[o] or self.size end
function M:SetWordWrap(v) self.nowrap = not v end
function M:SetJustifyH(v) self.justify = v end
function M:SetNormalTexture() end
function M:SetParent(parent)
    local old = self.parent and rawget(self.parent, "children")
    if old then for i = #old, 1, -1 do if old[i] == self then table.remove(old, i) end end end
    self.parent = parent
    local new = parent and rawget(parent, "children")
    if new then new[#new + 1] = self end
end
function M:GetParent() return self.parent end
function M:IsVisible() local o = self while o do if not o.shown then return false end o = o.parent end return true end
function M:IsMouseOver() return false end
function M:HookScript(name, fn)
    local old = self.scripts[name]
    self.scripts[name] = old and function(...) old(...); fn(...) end or fn
end
function M:GetChildren()
    local out = {}
    for _, f in ipairs(MOCK_FRAMES) do
        if f.parent == self and f.kind ~= "Texture" and f.kind ~= "FontString" then out[#out + 1] = f end
    end
    return unpack(out)
end
function M:SetFrameStrata(s) self.strata = s end
function M:SetFrameLevel(n) self.level = n end
function M:GetFrameLevel() return self.level or 1 end
function M:SetClipsChildren(v) self.clips = v end

local function Plain(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "@@"):gsub("|A.-|a", "@@")
    return text
end
local function Chars(s) return #(s:gsub("[\128-\191]", "")) end
local function Size(o) return o.size or FONT[o.template or ""] or 12 end
local function TextWidth(o, text) return math.ceil(Chars(Plain(text)) * Size(o) * 0.5) end

function M:GetUnboundedStringWidth()
    local widest = 0
    for line in (Plain(self.text) .. "\n"):gmatch("(.-)\n") do widest = math.max(widest, TextWidth(self, line)) end
    return widest
end

local function FX(p) return p:find("LEFT") and 0 or p:find("RIGHT") and 1 or 0.5 end
local function FY(p) return p:find("BOTTOM") and 0 or p:find("TOP") and 1 or 0.5 end

local Rect
local function Axis(o, pts, frac, coord, natural)
    local got = {}
    for _, p in ipairs(pts) do
        local r = Rect(p[2] or UIParent)
        if r then
            local at = frac(p[3])
            local v = coord == "x" and (r.l + (r.r - r.l) * at + p[4]) or (r.b + (r.t - r.b) * at + p[5])
            got[frac(p[1])] = v
        end
    end
    local lo, hi, mid = got[0], got[1], got[0.5]
    if lo and hi then return lo, hi end
    local size = natural()
    if lo then return lo, lo + size end
    if hi then return hi - size, hi end
    if mid then return mid - size / 2, mid + size / 2 end
    return nil
end

local DEFAULTS = { CheckButton = { 26, 26 }, Button = { 40, 22 }, Texture = { 16, 16 }, EditBox = { 100, 20 }, StatusBar = { 100, 14 } }

function M:Lines(width)
    local n = 0
    for line in (Plain(self.text) .. "\n"):gmatch("(.-)\n") do
        local w = TextWidth(self, line)
        n = n + ((self.nowrap or not width or width <= 0) and 1 or math.max(1, math.ceil((w - 1) / width)))
    end
    return math.max(1, n)
end

-- A line is as tall as its font; wrapped lines get 2 px between them.
local function Tall(o, width) local n = o:Lines(width); return n * Size(o) + (n - 1) * 2 end

local BUSY = {}
Rect = function(o)
    if o.isScreen then return { l = 0, r = W, b = 0, t = H } end
    if BUSY[o] then return nil end
    BUSY[o] = true
    local pts = o.points or {}
    local d = DEFAULTS[o.kind] or { 0, 0 }
    local l, r = Axis(o, pts, FX, "x", function()
        if o.width then return o.width end
        if o.kind == "FontString" then return o:GetUnboundedStringWidth() end
        return d[1]
    end)
    local width = l and (r - l) or o.width
    local b, t = Axis(o, pts, FY, "y", function()
        if o.kind == "FontString" then
            if o.height and o.height > 0 then return o.height end
            return Tall(o, width)
        end
        return o.height or d[2]
    end)
    BUSY[o] = nil
    if not l or not b then
        if #pts == 0 and o.kind == "Frame" and not o.parent then return { l = 0, r = W, b = 0, t = H } end
        return nil
    end
    return { l = l, r = r, b = b, t = t }
end

function M:GetWidth() if self.width then return self.width end local r = Rect(self); return r and (r.r - r.l) or 0 end
function M:GetHeight() if self.height then return self.height end local r = Rect(self); return r and (r.t - r.b) or 0 end
function M:GetStringWidth()
    local w = self:GetUnboundedStringWidth()
    local r = self.width and self.width > 0 and self.width
    return r and math.min(w, r) or w
end
function M:GetStringHeight()
    local r = Rect(self)
    return Tall(self, r and (r.r - r.l) or self.width)
end
function M:GetLeft() local r = Rect(self); return r and r.l end
function M:GetRight() local r = Rect(self); return r and r.r end
function M:GetTop() local r = Rect(self); return r and r.t end
function M:GetBottom() local r = Rect(self); return r and r.b end
function M:GetCenter() local r = Rect(self); if r then return (r.l + r.r) / 2, (r.b + r.t) / 2 end return 683, 384 end

-- ---- The check ----
local TOL = 3
local CONTROL = { Button = true, CheckButton = true, EditBox = true, Slider = true }

local function Visible(o, root)
    while o do
        if not o.shown or o.alpha == 0 then return false end
        if o == root then return true end
        o = o.parent
    end
    return false
end

local function Name(o)
    local t = o.text
    if (not t or t == "") and o.kind ~= "FontString" then
        for _, f in ipairs(MOCK_FRAMES) do
            if f.parent == o and f.kind == "FontString" and f.text and f.text ~= "" then t = f.text; break end
        end
    end
    t = Plain(t):gsub("\n", " / ")
    if #t > 44 then t = t:sub(1, 44) .. "..." end
    return o.kind .. ' "' .. t .. '"'
end

-- A bare button laid over a text only to give it a hover: it draws nothing.
local function HoverArea(a, b)
    local o = a.o
    if o.kind ~= "Button" or (o.text and o.text ~= "") or b.o.kind ~= "FontString" or o.template then return false end
    for _, f in ipairs(MOCK_FRAMES) do if f.parent == o then return false end end
    return a.r.l <= b.r.l + TOL and a.r.r >= b.r.r - TOL and a.r.b <= b.r.b + TOL and a.r.t >= b.r.t - TOL
end

local function Ancestor(a, b) -- is a above b?
    b = b.parent
    while b do
        if b == a then return true end
        b = b.parent
    end
    return false
end

function MOCK_LAYOUT(root)
    local items, out = {}, {}
    local box = Rect(root)
    if not box then return "the frame has no place on screen" end
    for _, o in ipairs(MOCK_FRAMES) do
        local text = o.kind == "FontString" and o.text and Plain(o.text) ~= "" and not o.isLabel
        if (text or CONTROL[o.kind]) and o ~= root and Visible(o, root) then
            local r = Rect(o)
            if r and r.r - r.l > 0 and r.t - r.b > 0 then
                if text then -- only the letters, not the empty rest of a wide text box
                    local w = math.min(o:GetUnboundedStringWidth(), r.r - r.l)
                    local j = o.justify
                    if not j then
                        local p = o.points and o.points[1] and o.points[1][1] or "LEFT"
                        j = p:find("LEFT") and "LEFT" or p:find("RIGHT") and "RIGHT" or "CENTER"
                    end
                    local h = Tall(o, r.r - r.l)
                    local x = j == "LEFT" and r.l or j == "RIGHT" and r.r - w or (r.l + r.r - w) / 2
                    r = { l = x, r = x + w, b = r.t - h, t = r.t }
                end
                items[#items + 1] = { o = o, r = r }
                local cut = o.label and o.label.nowrap and o.label.width -- cut on purpose, whole text on hover
                if o.kind == "Button" and not cut and o.text and o.text ~= "" and TextWidth(o, o.text) > r.r - r.l + TOL then
                    out[#out + 1] = "text wider than its button: " .. Name(o)
                end
            end
        end
    end
    for _, it in ipairs(items) do
        local r = it.r
        if r.l < box.l - TOL or r.r > box.r + TOL or r.b < box.b - TOL or r.t > box.t + TOL then
            out[#out + 1] = string.format("outside its box by %d px: %s",
                math.ceil(math.max(box.l - r.l, r.r - box.r, box.b - r.b, r.t - box.t)), Name(it.o))
        end
        local p = it.o.parent
        while p and p ~= root and not CONTROL[p.kind] do p = p.parent end
        if p and p.kind == "CheckButton" then p = nil end -- its label sits beside the box
        if p and p ~= root and it.o.kind == "FontString" then
            local q = Rect(p)
            if q and (r.r > q.r + TOL or r.l < q.l - TOL) then out[#out + 1] = "text wider than its row: " .. Name(it.o) end
        end
    end
    for i = 1, #items do
        for j = i + 1, #items do
            local a, b = items[i], items[j]
            local x = math.min(a.r.r, b.r.r) - math.max(a.r.l, b.r.l)
            local y = math.min(a.r.t, b.r.t) - math.max(a.r.b, b.r.b)
            if x > TOL and y > TOL and not Ancestor(a.o, b.o) and not Ancestor(b.o, a.o) and not HoverArea(a, b) and not HoverArea(b, a) then
                out[#out + 1] = string.format("overlap %dx%d: %s on %s", x, y, Name(a.o), Name(b.o))
            end
        end
    end
    return table.concat(out, "\n")
end
"""

# Game functions the addon reads at build time. Each must exist on Forever (the mock refuses others).
API = {
    "UnitName": "function() return 'Testchar' end",
    "GetRealmName": "function() return 'Forever PvP' end",
    "UnitFactionGroup": "function() return 'Horde' end",
    "UnitLevel": "function() return 42 end",
    "UnitRace": "function() return 'Orc', 'Orc', 2 end",
    "UnitGUID": "function() return 'Player-1-00000001' end",
    "GetProfessions": "function() return 1, nil, nil, nil, 5 end",
    "GetProfessionInfo": "function(i) if i == 1 then return 'Tailoring', nil, 87, 150, 0, 0, 197, 0 end return 'Cooking', nil, 40, 75, 0, 0, 185, 0 end",
}
EXTRA = r"""
time = function() return 1000000 end
date = os.date
tinsert, tremove = table.insert, table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strsplit = function(sep, s) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = p end return unpack(out) end
math.atan2 = math.atan2 or math.atan
UISpecialFrames = {}
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
CLASS_ICON_TCOORDS = setmetatable({}, { __index = function() return { 0, 1, 0, 1 } end })
DEFAULT_CHAT_FRAME = CreateFrame("Frame")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140); Minimap:SetPoint("TOPRIGHT", -10, -10)
UIDropDownMenu_Initialize = function() end
"""


class Game(forever_mock.Game):
    def __init__(self, locale="enUS", token="WARRIOR", saved=""):
        super().__init__(locale=locale)
        self.lua.execute(GEOMETRY)
        self.lua.execute(EXTRA)
        name = token.title()
        self.api("UnitClass", f"function() return '{name}', '{token}' end")
        for fn, code in API.items():
            try:
                self.api(fn, code)
            except forever_mock.NotOnForever:
                pass
        if saved:
            self.lua.execute(saved)
        self.load_errors = []
        for line in (ADDON / "DufforthTweaksHelper.toc").read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line.endswith(".lua"):
                continue
            path = ADDON / line
            if line == "MiningData.lua" and (ADDON.parent / "MiningData.stub.lua").exists():
                path = ADDON.parent / "MiningData.stub.lua"  # the real one is local to one PC
            try:
                self.lua.globals().MOCK_LOAD(path.read_text(encoding="utf-8"), line, "DufforthTweaksHelper", self.ns)
            except Exception as e:  # reported by the test
                self.load_errors.append(f"{line}: {str(e)[:200]}")


def problems(game, frame):
    """The layout faults under a frame (a Lua expression), one per line."""
    text = game.lua.eval(f"MOCK_LAYOUT({frame})")
    return [l for l in text.splitlines() if l]
