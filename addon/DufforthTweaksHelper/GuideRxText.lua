-- RestedXP step engine, part 3: RestedXP's numbers, names and text.

local Guide = DufforthTweaksHelperGuide
local Model = Guide.Model
local Rx = Guide.Rx
local Rs = Rx._

-- ---- RestedXP's numbers, names and text (user, 2026-11-27: "compair this is not looking the same") ----
-- RestedXP numbers the steps of each part from 1, counting the steps that are for you (GuideLoader.lua drops the
-- others; GuideWindow.lua ProcessGuideTable keeps the shown ones).
function Rx:RxNumber(n)
    local route = self.route
    local key = self:RxWhoKey()
    route.rxNumbers = route.rxNumbers or {}
    local nums = route.rxNumbers[key]
    if not nums then
        nums = {}
        local count, part = 0, nil
        for i, rec in ipairs(route.rx) do
            if rec.p ~= part then part, count = rec.p, 0 end
            if self:RxShown(i) then count = count + 1; nums[i] = count end
        end
        route.rxNumbers[key] = nums
    end
    return nums[n]
end

function Rx:RxWhoKey()
    local who = (self.game.who and self.game.who()) or {}
    return tostring(who.class) .. ":" .. tostring(who.race) .. ":" .. tostring(who.faction) .. ":" .. tostring(self:RxGroupOn())
end

function Rx:RxPartName(p) return (self.route.parts or {})[p + 1] or "" end
function Rx:RxSubName(p) return (self.route.subs or {})[p + 1] or "" end

-- "01-06 Mulgore" and "1-6 Mulgore" are the same part.
local function PartKey(name) return (string.gsub(tostring(name or ""), "%f[%d]0+(%d)", "%1")) end

-- RestedXP's own place (its saved RXPCData: currentGuideGroup, currentGuideName, currentStep, currentStepId and the
-- guide's id in guideMetaData): the step of ours it is on, or nil. A step id is the guide's id plus the step's line.
function Rx:RxFind(where)
    if not (where and where.name) then return nil end
    local want = PartKey(where.name)
    local part
    for p, name in ipairs(self.route.parts or {}) do
        if PartKey(name) == want then part = p - 1; break end
    end
    if not part then return nil end
    local line = where.stepId and where.guideId and (where.stepId - where.guideId) or nil
    local byNumber
    for n, rec in ipairs(self.route.rx) do
        if rec.p == part then
            if line and rec.ln == line and self:RxShown(n) then return n end
            if where.step and self:RxNumber(n) == where.step then byNumber = byNumber or n end
        end
    end
    return byNumber
end

-- Follow RestedXP while it runs next to us: the pointer is always on RestedXP's step (user, 2026-11-28: "our guide
-- must follow exact same steps ... as rested xp"; ours had run 6 steps past RestedXP's group step and stayed there
-- because RestedXP's place hadn't changed). Skip or go back in RestedXP; "Previous step" keeps the place we left.
function Rx:RxSync(where)
    if not (where and where.name) then return false end
    local key = PartKey(where.name) .. "#" .. tostring(where.stepId or where.step)
    local st = self:RxState()
    local n = self:RxFind(where)
    if not n then return false end
    local changed = st.synced ~= key
    st.synced = key
    if st.manual and not changed then return false end -- you're looking elsewhere until RestedXP moves
    st.manual, st.look = nil, nil
    if st.at == n then return false end
    if changed then st.back[#st.back + 1] = st.at end
    st.at, st.held, st.finished = n, nil, nil
    for j = n, #self.route.rx do st.skip[j] = nil end
    -- Side steps: earlier parts' are over; in this part, the ones RestedXP closed (its stepSkip, by its numbers).
    local part = self:Rec(n).p
    for j = 1, n - 1 do
        local rec = self:Rec(j)
        if rec.s then
            if rec.p ~= part then st.skip[j] = true
            elseif where.skip and where.skip[self:RxNumber(j) or 0] then st.skip[j] = true end
        end
    end
    self.rxActive = nil
    return true
end

-- RestedXP's colour names (Themes.lua guideTextColors.default) as the game's colour codes.
Rx.COLORS = { RXP_FRIENDLY_ = "FF00FF25", RXP_ENEMY_ = "FFFF5722", RXP_LOOT_ = "FF00BCD4", RXP_WARN_ = "FFFCDC00",
              RXP_PICK_ = "FFDB2EEF", RXP_BUY_ = "FF0E8312" }
function Rx.Colorize(text)
    text = string.gsub(tostring(text or ""), "|c(RXP_[%u_]-_)", function(k) return "|c" .. (Rx.COLORS[k] or "FFFFFFFF") end)
    return (string.gsub(text, "\\n", "\n"))
end

-- Hovers, the arrow and menus read Describe: no raw "|cRXP_WARN_" there either (user, 2026-11-28: "broken").
local describe = DufforthTweaksHelperGuide.Describe
if describe then
    DufforthTweaksHelperGuide.Describe = function(...)
        local d = describe(...)
        if d then
            for _, key in ipairs({ "action", "tip", "note", "quest" }) do
                if type(d[key]) == "string" then d[key] = Rx.Colorize(d[key]) end
            end
        end
        return d
    end
end

-- Hovers, the arrow and menus read Describe: no raw "|cRXP_WARN_" there either (user, 2026-11-28: "broken").
local describe = DufforthTweaksHelperGuide.Describe
if describe then
    DufforthTweaksHelperGuide.Describe = function(...)
        local d = describe(...)
        if d then
            for _, key in ipairs({ "action", "tip", "note", "quest" }) do
                if type(d[key]) == "string" then d[key] = Rx.Colorize(d[key]) end
            end
        end
        return d
    end
end

-- What a step's card and list row show, in RestedXP's order: { text = "..." } for its text lines, { row = r } for its
-- lines you act on (with RestedXP's text in .said when it has one); lines RestedXP shows no text for are left out.
function Rx:RxDisplay(n)
    local rec = self:Rec(n)
    if not rec then return {} end
    local out, k = {}, 0
    local texts = rec.x or {}
    local t = 1
    local function textsUpTo(pos)
        while texts[t] and texts[t][1] <= pos do
            if self:RxApplies(texts[t][3]) then out[#out + 1] = { text = Rx.Colorize(texts[t][2]) } end
            t = t + 1
        end
    end
    textsUpTo(0)
    if rec.a then
        for r = rec.a, rec.b do
            k = k + 1
            local a = self:Arg(r)
            if self:RxApplies(a.lt) and not a.h then
                out[#out + 1] = { row = r, said = a.rt and Rx.Colorize(a.rt) or nil }
            end
            textsUpTo(k)
        end
    end
    textsUpTo(1e9)
    return out
end
