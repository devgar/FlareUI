local _, ns = ...

--------------------------------------------------
-- RANGE LOGIC (for Modules/RangeBar.lua)
-- No game API in this file: the tests load it on its own.
--
-- The game never tells an addon how far the target is. It only answers yes or no to "is it within this
-- spell's (or item's, or interaction's) range?". Every answer narrows the distance down to a stretch
-- between two of those ranges, a "step": the bar shows that stretch, never a number of yards it
-- doesn't know.
--------------------------------------------------
local R = {}
ns.RangeLogic = R

R.SCALE = 50   -- the bar runs from 0 to 50 yards

-- A reading: { yards = the check's reach, minYards = its minimum range (0 or nil: none),
-- result = true (in range), false (out of range) or nil (no answer) }.
--
-- R.Bracket(readings) -> lo, hi: the target is further than lo and no further than hi. hi is nil
-- when no check reaches it (beyond every check that answered). lo is 0 when nothing says it's further.
function R.Bracket(readings)
    local lo, hi = 0, nil
    for _, r in ipairs(readings) do
        if (r.minYards or 0) <= 0 then
            if r.result == true then
                if not hi or r.yards < hi then hi = r.yards end
            elseif r.result == false then
                if r.yards > lo then lo = r.yards end
            end
        end
    end
    -- A check with a minimum range (a hunter's shots, Charge) says "out" both too close and too far:
    -- the other checks tell which.
    for _, r in ipairs(readings) do
        local m = r.minYards or 0
        if m > 0 then
            if r.result == true then
                if m > lo then lo = m end
                if not hi or r.yards < hi then hi = r.yards end
            elseif r.result == false then
                if lo >= m then
                    if r.yards > lo then lo = r.yards end      -- not too close, so too far
                elseif hi and hi <= r.yards then
                    if m < hi then hi = m end                  -- within its reach, so too close
                end
            end
        end
    end
    -- two checks at the same reach can disagree right on the edge: trust the "in range" one
    if hi and lo >= hi then lo = R.StepBelow(readings, hi) end
    return lo, hi
end

-- the largest reach below yards among the readings that answered (0 if none)
function R.StepBelow(readings, yards)
    local best = 0
    for _, r in ipairs(readings) do
        if r.result ~= nil and r.yards < yards and r.yards > best then best = r.yards end
    end
    return best
end

-- The check to measure "short of the edge" with: the one whose reach is the largest at or below yards,
-- among the readings that answered (a check with a minimum range counts too: the stretch already knows
-- which side of it the target is). Returns its reach and the reading, or nil
-- when no check is that short.
function R.ShortStep(readings, yards)
    local best
    for _, r in ipairs(readings) do
        if r.result ~= nil and r.yards <= yards and (not best or r.yards > best.yards) then
            best = r
        end
    end
    if best then return best.yards, best end
    return nil
end

-- where the pointer goes: the middle of the stretch, on the bar's scale
function R.Center(lo, hi)
    local top = hi or R.SCALE
    if top > R.SCALE then top = R.SCALE end
    if lo >= top then return top end
    return (lo + top) / 2
end

-- A zone: { max = its reach, min = its minimum range (or 0), warn = yards of margin }.
-- R.ZoneState(lo, hi, zone, readings) -> state, shortYards, shortReading
--   "unknown": nothing answered
--   "close":   inside the minimum range
--   "out":     beyond the reach
--   "warn":    within the reach but not within reach minus margin (or can't tell which side of the reach)
--   "safe":    within reach minus margin
-- shortYards is the check used for "reach minus margin" (the nearest one at or below it).
function R.ZoneState(lo, hi, zone, readings)
    if lo == 0 and not hi then return "unknown" end
    local max = zone.max
    if lo >= max then return "out" end
    if (zone.min or 0) > 0 and hi and hi <= zone.min then return "close" end
    local shortYards, short = R.ShortStep(readings, max - (zone.warn or 0))
    if not hi or hi > max then return "warn", shortYards, short end   -- the stretch crosses the edge
    if not shortYards or hi <= shortYards then return "safe", shortYards, short end
    return "warn", shortYards, short
end

--------------------------------------------------
-- Holding a state a moment (so it doesn't flicker on an edge)
--------------------------------------------------
-- A new state shows once it has lasted `hold` seconds. The first one shows at once.
function R.NewHold(hold)
    return { hold = hold or 0.25 }
end

-- -> the state to show, and true when that changed now
function R.Hold(h, raw, now)
    if raw ~= h.raw then h.raw, h.since = raw, now end
    if h.shown == nil or (raw ~= h.shown and now - h.since >= h.hold) then
        local changed = h.shown ~= raw
        h.shown = raw
        return raw, changed
    end
    return h.shown, false
end

--------------------------------------------------
-- How fast the target moves away (from how quickly the stretch climbs)
--------------------------------------------------
R.STILL_AFTER = 1.5   -- seconds in the same stretch: it has stopped

function R.NewMotion()
    return { speed = 0 }
end

-- note the stretch at time now; speed is yards a second (negative: coming closer)
function R.Motion(m, lo, hi, now)
    local c = R.Center(lo, hi)
    if m.center == nil then
        m.center, m.t, m.speed = c, now, 0
    elseif c ~= m.center then
        local dt = now - m.t
        m.speed = dt > 0 and (c - m.center) / dt or 0
        m.center, m.t = c, now
    elseif now - m.t > R.STILL_AFTER then
        m.speed = 0
    end
    return m.speed
end

-- seconds until the target is past `max` at this speed, or nil when it isn't moving away
function R.TimeToLeave(m, max)
    if not (m.center and m.speed > 0) then return nil end
    local left = max - m.center
    if left <= 0 then return 0 end
    return left / m.speed
end

-- The state with the early warning: safe, but leaving within `lead` seconds, is warn.
function R.WithLead(state, m, max, lead)
    if state ~= "safe" or not lead or lead <= 0 then return state, false end
    local t = R.TimeToLeave(m, max)
    if t and t <= lead then return "warn", true end
    return state, false
end
