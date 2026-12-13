-- The only file that deals with missing functions, refused calls and secret (hidden) values. Everything else uses these.
local _, ns = ...

-- A secret value may be drawn, never used: + < == # and table keys on it raise an error.
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Results(ok, ...)
    if ok then return ... end
end

-- The raw results, or nothing when the function is missing or the game refuses. They may be secret: only draw them.
function ns.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Results(pcall(fn, ...))
end

-- The first result as a plain value; nil means UNKNOWN (missing, refused or hidden), never "zero", "none" or "ready".
function ns.Read(fn, ...)
    return ns.Plain((ns.Call(fn, ...)))
end

-- A curve that gives 1 under the limit (0-1 scale) and 0 from it up. UnitHealthPercent(unit, true, curve) answers with
-- it, still secret, and SetAlpha takes the answer: the picture shows at low health and our code never learns the number.
function ns.BelowCurve(limit)
    local curve = ns.Call(C_CurveUtil and C_CurveUtil.CreateCurve)
    local step = Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step
    if not (curve and step) then return nil end
    curve:SetType(step)
    curve:AddPoint(0, 1)
    curve:AddPoint(limit, 0)
    return curve
end
