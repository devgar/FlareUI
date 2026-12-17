-- Run from the addon's folder:  luajit tests/rangelogic.lua
-- Modules/RangeLogic.lua has no game API: it is loaded as a whole, as the client loads it.

local ns = {}
assert(loadfile("Modules/RangeLogic.lua"))("FlareUIPlus", ns)
local R = ns.RangeLogic

local cases = 0
local function case(name, fn)
    local ok, err = pcall(fn)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    cases = cases + 1
end

-- readings for a target at distance d, from checks { yards, minYards }; `silent` checks don't answer
local function readAt(d, list, silent)
    local out = {}
    for _, c in ipairs(list) do
        local yards, least = c[1], c[2] or 0
        local result
        if not (silent and silent[yards]) then result = d <= yards and d >= least end
        out[#out + 1] = { yards = yards, minYards = least, result = result }
    end
    return out
end

local DRUID = { { 5 }, { 8 }, { 9 }, { 10 }, { 25, 8 }, { 28 }, { 30 } }

case("a target between two reaches lies in that stretch", function()
    local lo, hi = R.Bracket(readAt(20, DRUID))
    assert(lo == 10 and hi == 25, ("got %s-%s"):format(lo, tostring(hi)))
end)

case("beyond every check: open-ended above the furthest", function()
    local lo, hi = R.Bracket(readAt(44, DRUID))
    assert(lo == 30 and hi == nil)
end)

case("nothing answered: 0 and nil", function()
    local lo, hi = R.Bracket({ { yards = 30, result = nil } })
    assert(lo == 0 and hi == nil)
end)

case("a minimum-range check that says out, past the others, means too far", function()
    -- 27 yards: 25-yard Feral Charge is out, 28 is in: lo 25 from it
    local lo, hi = R.Bracket(readAt(27, DRUID))
    assert(lo == 25 and hi == 28, ("got %s-%s"):format(lo, tostring(hi)))
end)

case("a minimum-range check that says out, close up, means too close", function()
    -- 6 yards: within 10 but not in 8-25, so closer than 8
    local list = { { yards = 25, minYards = 8, result = false }, { yards = 10, minYards = 0, result = true } }
    local lo, hi = R.Bracket(list)
    assert(lo == 0 and hi == 8, ("got %s-%s"):format(lo, tostring(hi)))
    -- within 30 only: closer than 8 or past 25, it can.t tell
    list = { { yards = 25, minYards = 8, result = false }, { yards = 30, minYards = 0, result = true } }
    lo, hi = R.Bracket(list)
    assert(lo == 0 and hi == 30)
end)

case("two checks that disagree on an edge: the in-range one wins", function()
    local list = { { yards = 10, result = false }, { yards = 10, result = true }, { yards = 5, result = false } }
    local lo, hi = R.Bracket(list)
    assert(hi == 10 and lo == 5, ("got %s-%s"):format(lo, tostring(hi)))
end)

case("the short check is the nearest one at or below reach minus margin", function()
    local list = readAt(20, DRUID)
    local yards, r = R.ShortStep(list, 25)
    assert(yards == 25 and r.minYards == 8, "a check with a minimum range counts: " .. tostring(yards))
    assert(R.ShortStep(list, 24) == 10)
    yards = R.ShortStep(list, 29)
    assert(yards == 28)
    assert(R.ShortStep(list, 4) == nil)
end)

case("a check that doesn't answer is never the short check", function()
    local list = readAt(20, DRUID, { [28] = true })
    assert(R.ShortStep(list, 29) == 25)
end)

local WRATH = { max = 30, min = 0, warn = 5 }

case("zone states: safe, warn, out", function()
    local function stateAt(d)
        local list = readAt(d, DRUID)
        local lo, hi = R.Bracket(list)
        return (R.ZoneState(lo, hi, WRATH, list))
    end
    -- reach 30 minus 5 = 25: the 8-25 check (Feral Charge) is the short one
    assert(stateAt(9) == "safe", stateAt(9))
    assert(stateAt(20) == "safe", stateAt(20))
    assert(stateAt(26) == "warn", stateAt(26))
    assert(stateAt(29) == "warn")
    assert(stateAt(31) == "out")
end)

case("the short check used is returned", function()
    local list = readAt(29, DRUID)
    local lo, hi = R.Bracket(list)
    local st, yards, short = R.ZoneState(lo, hi, { max = 30, warn = 2 }, list)
    assert(st == "warn" and yards == 28 and short.yards == 28)
    list = readAt(27, DRUID)
    lo, hi = R.Bracket(list)
    assert((R.ZoneState(lo, hi, { max = 30, warn = 2 }, list)) == "safe")
end)

case("no margin: in range is safe", function()
    local list = readAt(29, DRUID)
    local lo, hi = R.Bracket(list)
    assert((R.ZoneState(lo, hi, { max = 30, warn = 0 }, list)) == "safe")
end)

case("inside a minimum range is close", function()
    local list = readAt(6, DRUID)
    local lo, hi = R.Bracket(list)
    assert((R.ZoneState(lo, hi, { max = 25, min = 8, warn = 3 }, list)) == "close")
    -- at 15 only "10 to 25" is known and no check reaches 22 (25 minus 3): warn, never a guessed safe
    list = readAt(15, DRUID)
    lo, hi = R.Bracket(list)
    assert((R.ZoneState(lo, hi, { max = 25, min = 8, warn = 3 }, list)) == "warn")
    assert((R.ZoneState(lo, hi, { max = 25, min = 8, warn = 0 }, list)) == "safe")
end)

case("a zone with no check at its reach: a stretch across the edge is warn", function()
    -- 35-yard zone, target at 33: only "past 30" is known
    local list = readAt(33, DRUID)
    local lo, hi = R.Bracket(list)
    assert((R.ZoneState(lo, hi, { max = 35, warn = 5 }, list)) == "warn")
end)

case("nothing answered is unknown", function()
    assert(R.ZoneState(0, nil, WRATH, {}) == "unknown")
end)

case("center of the stretch, on the scale", function()
    assert(R.Center(10, 25) == 17.5)
    assert(R.Center(30, nil) == 40)
    assert(R.Center(0, 5) == 2.5)
    assert(R.Center(48, 60) == 49)
    assert(R.Center(55, nil) == 50)
end)

case("hold: the first state shows at once", function()
    local h = R.NewHold(0.25)
    local shown, changed = R.Hold(h, "safe", 10)
    assert(shown == "safe" and changed)
end)

case("hold: a flicker shorter than the hold never shows", function()
    local h = R.NewHold(0.25)
    R.Hold(h, "safe", 10)
    assert(R.Hold(h, "warn", 10.1) == "safe")
    assert(R.Hold(h, "safe", 10.2) == "safe")
    assert(R.Hold(h, "warn", 10.3) == "safe")
    assert(R.Hold(h, "safe", 10.4) == "safe")
end)

case("hold: a state that lasts shows, and says it changed once", function()
    local h = R.NewHold(0.25)
    R.Hold(h, "safe", 10)
    R.Hold(h, "warn", 10.1)
    assert(R.Hold(h, "warn", 10.3) == "safe")      -- 0.2 s: not yet
    local shown, changed = R.Hold(h, "warn", 10.4)
    assert(shown == "warn" and changed)
    shown, changed = R.Hold(h, "warn", 10.5)
    assert(shown == "warn" and not changed)
end)

case("motion: climbing stretches give a speed away", function()
    local m = R.NewMotion()
    R.Motion(m, 0, 5, 0)           -- center 2.5
    R.Motion(m, 5, 10, 0.5)        -- center 7.5: 10 yd/s
    assert(math.abs(m.speed - 10) < 1e-9, m.speed)
end)

case("motion: a target that stays put slows to zero", function()
    local m = R.NewMotion()
    R.Motion(m, 0, 5, 0)
    R.Motion(m, 5, 10, 0.5)
    R.Motion(m, 5, 10, 1.0)
    assert(m.speed > 0)
    R.Motion(m, 5, 10, 2.1)
    assert(m.speed == 0)
end)

case("lead: safe but leaving soon becomes warn", function()
    local m = R.NewMotion()
    R.Motion(m, 10, 25, 0)         -- 17.5
    R.Motion(m, 25, 28, 0.6)       -- 26.5: 15 yd/s; 30 - 26.5 = 3.5 yd, about 0.23 s
    local st, early = R.WithLead("safe", m, 30, 1.5)
    assert(st == "warn" and early)
end)

case("lead: slow drift or coming closer stays safe", function()
    local m = R.NewMotion()
    R.Motion(m, 0, 5, 0)
    R.Motion(m, 5, 10, 4)          -- 1.25 yd/s: 22.5 yd to go, 18 s
    assert(R.WithLead("safe", m, 30, 1.5) == "safe")
    local back = R.NewMotion()
    R.Motion(back, 10, 25, 0)
    R.Motion(back, 5, 10, 0.5)
    assert(R.WithLead("safe", back, 30, 1.5) == "safe")
end)

case("lead: off with 0, and never turns out or close into warn", function()
    local m = R.NewMotion()
    R.Motion(m, 10, 25, 0)
    R.Motion(m, 25, 28, 0.6)
    assert(R.WithLead("safe", m, 30, 0) == "safe")
    assert(R.WithLead("out", m, 30, 1.5) == "out")
    assert(R.WithLead("close", m, 30, 1.5) == "close")
end)

print(("PASS: rangelogic.lua (%d cases)"):format(cases))
