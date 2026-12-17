local _, ns = ...

--------------------------------------------------
-- RANGE BAR
-- A bar under FlareUI's target frame (or anywhere, without it) that shows how far a hostile target is,
-- from 0 to 50 yards, with coloured sections for the first zone: too close (its minimum range), safe,
-- warning (within reach but not within reach minus a margin) and out of range. The game only answers
-- "within this range or not" for a handful of ranges, so the bar shows the stretch between two of
-- them (a band) with a pointer in its middle, never an exact distance.
--
-- A zone: { spell = spell ID or name | yards = N, warn = yards of margin, name = optional, color = {r,g,b} }.
-- Several zones: one mark per reach on the same bar; the first one colours the sections.
-- /frz (or /fup range) sets it up.
--------------------------------------------------
local R = ns.RangeLogic
local RB = {}
ns:RegisterModule("range", RB)

local canaccess = ns.canaccess
local floor, max, min = math.floor, math.max, math.min

RB.PERIOD = 0.1          -- measured ten times a second, only while a hostile target is selected
RB.MELEE_YARDS = 5       -- a melee spell's reach (the game reports 0 for "Melee Range")
RB.COLORS = {
    close = { 1, 0.5, 0.1 }, safe = { 0.2, 0.8, 0.25 }, warn = { 1, 0.75, 0.1 },
    out = { 0.85, 0.15, 0.15 }, unknown = { 0.5, 0.5, 0.5 },
}
RB.SECTION_ALPHA = 0.5
RB.FLASH_TIME = 0.9
RB.WHITE = "Interface\\Buttons\\WHITE8X8"

-- Checks the game can measure with besides spells (as LibRangeCheck does). Items answer whether you own
-- them or not; only Forever's own items do (FlareUI's ns.CLOSE_ITEMS). The interaction distances are
-- blocked in a fight.
RB.ITEMS = {
    { id = 8149, yards = 8, label = "Voodoo Charm (item)" },
    { id = 17626, yards = 10, label = "Frostwolf Muzzle (item)" },
}
RB.INTERACT = {
    { index = 3, yards = 9, label = "duel distance (~9.9)" },
    { index = 4, yards = 28, label = "follow distance (~28)" },
}
-- "Next swing" attacks are in range at any distance (as FlareUI's UF.RANGE_SPELLS notes): never used.
RB.NEXT_SWING = { 78, 845, 6807, 2973 }   -- Heroic Strike, Cleave, Maul, Raptor Strike
-- Melee spells (the game gives them no range): rank-1 IDs, the best rank known is used.
RB.MELEE = {
    WARRIOR = { 772 }, ROGUE = { 1752 }, HUNTER = { 2974 }, DRUID = { 1082, 779 }, PALADIN = {}, SHAMAN = {},
}

-- Built-in presets: rank-1 spell IDs (the best rank you know is used). A class not listed gets FALLBACK.
RB.PRESETS = {
    DRUID   = { PvE = { { spell = 5176, warn = 5 } },                          -- Wrath
                PvP = { { spell = 339, warn = 5 }, { spell = 16979, warn = 3 } } },   -- Entangling Roots, Feral Charge
    MAGE    = { PvE = { { spell = 133, warn = 5 } },                           -- Fireball
                PvP = { { spell = 116, warn = 5 }, { spell = 118, warn = 5 } } },     -- Frostbolt, Polymorph
    HUNTER  = { PvE = { { spell = 75, warn = 5 } },                            -- Auto Shot
                PvP = { { spell = 75, warn = 5 }, { spell = 19503, warn = 3 } } },    -- Scatter Shot
    PRIEST  = { PvE = { { spell = 585, warn = 5 } },                           -- Smite
                PvP = { { spell = 589, warn = 5 }, { spell = 8092, warn = 5 } } },    -- Shadow Word: Pain, Mind Blast
    WARLOCK = { PvE = { { spell = 686, warn = 5 } },                           -- Shadow Bolt
                PvP = { { spell = 5782, warn = 5 }, { spell = 686, warn = 5 } } },    -- Fear
    SHAMAN  = { PvE = { { spell = 403, warn = 5 } },                           -- Lightning Bolt
                PvP = { { spell = 8042, warn = 3 }, { spell = 403, warn = 5 } } },    -- Earth Shock
    PALADIN = { PvE = { { spell = 20271, warn = 2 } },                         -- Judgement
                PvP = { { spell = 853, warn = 2 } } },                         -- Hammer of Justice
    ROGUE   = { PvE = { { spell = 1752 } },                                    -- Sinister Strike
                PvP = { { spell = 2764, warn = 5 }, { spell = 1752 } } },      -- Throw
    WARRIOR = { PvE = { { spell = 772 } },                                     -- Rend
                PvP = { { spell = 100, warn = 3 }, { spell = 772 } } },        -- Charge
}
RB.FALLBACK = { PvE = { { yards = 30, warn = 5 } }, PvP = { { yards = 30, warn = 5 } } }

local bar
local checks, zones           -- built on demand, dropped when the spellbook or the zones change
local readings = {}
local hold, motion
local state = { lo = 0, shownYards = nil, targetYards = nil, flashUntil = 0, acc = 0 }

local function Db() return ns.db and ns.db.rangeBar end

local function PlayerClass()
    local _, class = UnitClass("player")
    return canaccess(class) and class or "UNKNOWN"
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
end

--------------------------------------------------
-- 1. ZONES AND PRESETS (saved per class)
--------------------------------------------------
local function ClassDb()
    local db = Db()
    local class = PlayerClass()
    db.classes[class] = db.classes[class] or {}
    local c = db.classes[class]
    if type(c.zones) ~= "table" then
        c.preset = c.preset or "PvE"
        c.zones = Copy(RB.Presets()[c.preset] or RB.Presets().PvE or {})
    end
    return c
end

-- the built-in presets for your class, with the ones you saved (/frz save) on top
function RB.Presets()
    local out = {}
    for name, list in pairs(RB.PRESETS[PlayerClass()] or RB.FALLBACK) do out[name] = list end
    local saved = Db() and Db().presets[PlayerClass()]
    if type(saved) == "table" then
        for name, list in pairs(saved) do out[name] = list end
    end
    return out
end

--------------------------------------------------
-- 2. THE SPELLBOOK: each spell by name at the best rank known
--------------------------------------------------
local function RankOf(id)
    local ok, subtext = pcall(C_Spell.GetSpellSubtext, id)
    return ok and type(subtext) == "string" and tonumber(subtext:match("(%d+)")) or 0
end

local function IsKnown(id)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        return C_SpellBook.IsSpellKnown(id, bank) and true or false
    end
    return IsPlayerSpell and IsPlayerSpell(id) or false
end

-- name -> best ID, and lower-case name -> name
function RB.Book()
    local best, rank, lower = {}, {}, {}
    if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return best, lower end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        local count = (info and not info.offSpecID) and info.numSpellBookItems or 0
        for offset = 1, count do
            local item = C_SpellBook.GetSpellBookItemInfo(info.itemIndexOffset + offset, bank)
            local id = item and item.spellID
            local name = id and IsKnown(id) and C_Spell.GetSpellName(id)
            if name then
                local r = RankOf(id)
                if not rank[name] or r > rank[name] then best[name], rank[name] = id, r end
                lower[name:lower()] = name
            end
        end
    end
    return best, lower
end

--------------------------------------------------
-- 3. CHECKS: every range the game can answer for, grouped by reach
--------------------------------------------------
local function AddCheck(list, byKey, kind, id, yards, minYards, label)
    local key = kind .. ":" .. yards .. ":" .. minYards
    local c = byKey[key]
    if not c then
        c = { kind = kind, yards = yards, minYards = minYards, ids = {}, labels = {} }
        byKey[key] = c
        list[#list + 1] = c
    end
    c.ids[#c.ids + 1] = id
    c.labels[#c.labels + 1] = label
end

local function Helpful(id)
    if not (C_Spell and C_Spell.IsSpellHelpful and C_Spell.IsSpellHarmful) then return false end
    local okH, helpful = pcall(C_Spell.IsSpellHelpful, id)
    local okX, harmful = pcall(C_Spell.IsSpellHarmful, id)
    return okH and okX and canaccess(helpful) and canaccess(harmful) and helpful and not harmful or false
end

function RB.BuildChecks()
    local list, byKey = {}, {}
    local book = RB.Book()
    local skip = {}
    for _, id in ipairs(RB.NEXT_SWING) do
        local name = C_Spell.GetSpellName(id)
        if name then skip[name] = true end
    end
    local melee = {}
    for _, id in ipairs(RB.MELEE[PlayerClass()] or {}) do
        local name = C_Spell.GetSpellName(id)
        if name then melee[name] = true end
    end
    local names = {}
    for name in pairs(book) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local id = book[name]
        local info = not skip[name] and not Helpful(id) and C_Spell.GetSpellInfo(id)
        local reach, least = info and info.maxRange, info and info.minRange or 0
        if reach and canaccess(reach) and canaccess(least) then
            if reach > 0 then
                AddCheck(list, byKey, "spell", id, reach, least, name)
            elseif melee[name] then
                AddCheck(list, byKey, "spell", id, RB.MELEE_YARDS, 0, name .. " (melee)")
            end
        end
    end
    if C_Item and C_Item.IsItemInRange then
        for _, item in ipairs(RB.ITEMS) do
            if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item.id) end
            AddCheck(list, byKey, "item", item.id, item.yards, 0, item.label)
        end
    end
    if CheckInteractDistance then
        for _, i in ipairs(RB.INTERACT) do AddCheck(list, byKey, "interact", i.index, i.yards, 0, i.label) end
    end
    table.sort(list, function(a, b)
        if a.yards ~= b.yards then return a.yards < b.yards end
        return a.minYards < b.minYards
    end)
    return list
end

local function Bool(v)
    if v == true or v == 1 then return true end
    if v == false or v == 0 then return false end
    return nil
end

local function SpellInRange(id, unit)
    if C_Spell and C_Spell.IsSpellInRange then return C_Spell.IsSpellInRange(id, unit) end
    return IsSpellInRange(C_Spell.GetSpellName(id), unit)
end

-- -> true/false/nil, a word for /frz debug, and the label of what answered
local function Ask(c, unit, combat)
    if c.kind == "interact" then
        if combat then return nil, "blocked in a fight" end
        local ok, v = pcall(CheckInteractDistance, unit, c.ids[1])
        if not ok then return nil, "refused" end
        if not canaccess(v) then return nil, "secret" end
        v = Bool(v)
        if v == nil then return nil, "no answer" end
        return v, v and "in" or "out", c.labels[1]
    end
    local status = "no answer"
    local n = #c.ids
    local first = c.good or 1
    for k = 0, n - 1 do
        local i = (first + k - 1) % n + 1
        local ok, v
        if c.kind == "spell" then
            ok, v = pcall(SpellInRange, c.ids[i], unit)
        else
            ok, v = pcall(C_Item.IsItemInRange, c.ids[i], unit)
        end
        if not ok then
            status = "refused"
        elseif not canaccess(v) then
            status = "secret"
        else
            v = Bool(v)
            if v ~= nil then
                c.good = i
                return v, v and "in" or "out", c.labels[i]
            end
        end
    end
    return nil, status
end

-- the readings for the target now (one per check; the table is reused)
function RB.Read(unit)
    checks = checks or RB.BuildChecks()
    local combat = InCombatLockdown()
    for i, c in ipairs(checks) do
        local r = readings[i] or {}
        readings[i] = r
        r.yards, r.minYards, r.kind = c.yards, c.minYards, c.kind
        r.result, r.status, r.label = Ask(c, unit, combat)
        r.label = r.label or c.labels[1]
    end
    for i = #checks + 1, #readings do readings[i] = nil end
    return readings
end

--------------------------------------------------
-- 4. ZONES, RESOLVED (their reach from the game)
--------------------------------------------------
function RB.ResolveZones()
    local list = {}
    local book, lower = RB.Book()
    for index, z in ipairs(ClassDb().zones) do
        local r = { index = index, entry = z, warn = tonumber(z.warn) or 0, color = z.color }
        if z.spell then
            local name = type(z.spell) == "number" and C_Spell.GetSpellName(z.spell) or tostring(z.spell)
            name = name and (lower[name:lower()] or name)
            local id = name and book[name]
            r.name = z.name or name or tostring(z.spell)
            local info = id and C_Spell.GetSpellInfo(id)
            if info and canaccess(info.maxRange) then
                r.known, r.spellID = true, id
                r.max = info.maxRange > 0 and info.maxRange or RB.MELEE_YARDS
                r.min = canaccess(info.minRange) and info.minRange or 0
            end
        elseif tonumber(z.yards) then
            r.known, r.max, r.min = true, tonumber(z.yards), 0
            r.name = z.name or (tonumber(z.yards) .. " yd")
        end
        list[#list + 1] = r
    end
    return list
end

local function Zones()
    zones = zones or RB.ResolveZones()
    return zones
end

local function Primary()
    for _, z in ipairs(Zones()) do
        if z.known then return z end
    end
end

function RB.Forget()
    checks, zones = nil, nil
    if bar then bar.layoutKey = nil end
end

--------------------------------------------------
-- 5. THE BAR
--------------------------------------------------
local function Width()
    local w = bar:GetWidth()
    if not (w and canaccess(w) and w > 0) then w = Db().width end
    return w
end

local function X(yards)
    return max(0, min(R.SCALE, yards)) / R.SCALE * Width()
end

local function Place(tex, from, to)
    local x0, x1 = X(from), X(to)
    if x1 - x0 < 0.5 then tex:Hide() return end
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", bar, "TOPLEFT", x0, 0)
    tex:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", x0, 0)
    tex:SetWidth(x1 - x0)
    tex:Show()
end

-- the coloured sections and the zone marks (redrawn when the zones, the short check or the size change)
local function Layout(zone, shortYards)
    local key = tostring(zone and zone.max) .. ":" .. tostring(zone and zone.min) .. ":" .. tostring(shortYards)
        .. ":" .. tostring(Width()) .. ":" .. #Zones()
    if bar.layoutKey == key then return end
    bar.layoutKey = key
    local s = bar.sections
    if not zone then
        for _, tex in pairs(s) do tex:Hide() end
    else
        local least, reach = zone.min or 0, zone.max
        local short = shortYards and max(least, min(shortYards, reach)) or reach
        Place(s.close, 0, least)
        Place(s.safe, least, short)
        Place(s.warn, short, reach)
        Place(s.out, reach, R.SCALE)
    end
    local n = 0
    for _, z in ipairs(Zones()) do
        if z.known and z.max <= R.SCALE then
            n = n + 1
            local mark = bar.marks[n]
            if not mark then
                mark = bar:CreateTexture(nil, "OVERLAY")
                mark:SetTexture(RB.WHITE)
                bar.marks[n] = mark
            end
            local c = z.color or { 1, 1, 1 }
            mark:SetVertexColor(c[1], c[2], c[3], 0.9)
            mark:SetSize(1, Db().height + 4)
            mark:ClearAllPoints()
            mark:SetPoint("CENTER", bar, "LEFT", X(z.max), 0)
            mark:Show()
        end
    end
    for i = n + 1, #bar.marks do bar.marks[i]:Hide() end
end

local function Stretch(lo, hi)
    if not hi then return ("> %s yd"):format(lo) end
    if lo <= 0 then return ("0-%s yd"):format(hi) end
    return ("%s-%s yd"):format(lo, hi)
end

local function Draw(lo, hi, shown, zone, shortYards, early)
    Layout(zone, shortYards)
    local c = RB.COLORS[shown] or RB.COLORS.unknown
    -- (no zone known: the stretch still shows, in grey)
    if lo == 0 and not hi then
        bar.band:Hide()
        bar.pointer:Hide()
        bar.text:SetText("?")
        state.targetYards = nil
        return
    end
    Place(bar.band, lo, hi or R.SCALE)
    state.targetYards = R.Center(lo, hi)
    bar.pointer:SetVertexColor(c[1], c[2], c[3], 1)
    bar.pointer:Show()
    bar.text:SetText(Stretch(lo, hi) .. (early and " +" or ""))
    bar.text:SetTextColor(c[1], c[2], c[3])
end

-- the pointer slides between stretches; the flash fades in and out
local function Animate(elapsed, now)
    local goal = state.targetYards
    if goal then
        local at = state.shownYards or goal
        at = at + (goal - at) * min(1, elapsed * 8)   -- about 0.3 s to settle
        if math.abs(goal - at) < 0.05 then at = goal end
        state.shownYards = at
        bar.pointer:ClearAllPoints()
        bar.pointer:SetPoint("CENTER", bar, "LEFT", X(at), 0)
    end
    if now < state.flashUntil then
        local phase = (state.flashUntil - now) / RB.FLASH_TIME
        bar.glow:SetAlpha(0.8 * math.abs(math.sin(phase * math.pi * 3)))
        bar.glow:Show()
    else
        bar.glow:Hide()
    end
end

local function Alert(now)
    local db = Db()
    if db.flash then state.flashUntil = now + RB.FLASH_TIME end
    if db.sound and PlaySound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
end

--------------------------------------------------
-- 6. MEASURING (ten times a second while a hostile target is selected)
--------------------------------------------------
function RB.Hostile()
    local okE, exists = pcall(UnitExists, "target")
    if not (okE and canaccess(exists) and exists) then return false end
    local okA, attack = pcall(UnitCanAttack, "player", "target")
    local okD, dead = pcall(UnitIsDeadOrGhost, "target")
    return okA and okD and canaccess(attack) and canaccess(dead) and attack and not dead or false
end

function RB.Measure(now)
    local db = Db()
    local list = RB.Read("target")
    local lo, hi = R.Bracket(list)
    local zone = Primary()
    local raw, shortYards, early = "unknown", nil, false
    if zone then
        raw, shortYards = R.ZoneState(lo, hi, zone, list)
        if raw ~= "unknown" then
            R.Motion(motion, lo, hi, now)
            raw, early = R.WithLead(raw, motion, zone.max, db.lead)
        end
    end
    local before = hold.shown
    local shown, changed = R.Hold(hold, raw, now)
    if changed and shown == "warn" and before == "safe" then Alert(now) end
    state.lo, state.hi, state.shown, state.short, state.early = lo, hi, shown, shortYards, early
    Draw(lo, hi, shown, zone, shortYards, early)
end

local function OnUpdate(_, elapsed)
    local now = GetTime()
    state.acc = state.acc + elapsed
    if state.acc >= RB.PERIOD then
        state.acc = 0
        if not RB.Hostile() then RB.Refresh() return end
        RB.Measure(now)
    end
    Animate(elapsed, now)
end

-- shows the bar and starts measuring, or hides it and stops
function RB.Refresh()
    local db = Db()
    if not (db and bar) then return end
    local preview = not db.locked and not RB.anchoredTo
    local measuring = db.enabled and RB.Hostile()
    if measuring and not bar:GetScript("OnUpdate") then
        hold, motion = R.NewHold(db.hold), R.NewMotion()
        state.shownYards, state.acc = nil, RB.PERIOD   -- measure on the very next frame
    end
    bar:SetScript("OnUpdate", measuring and OnUpdate or nil)
    if preview and not measuring then
        Layout(Primary(), nil)
        bar.band:Hide()
        bar.pointer:Hide()
        bar.text:SetText("drag me (/frz lock)")
        bar.text:SetTextColor(1, 1, 1)
    end
    bar:SetShown(db.enabled and (measuring or preview) or false)
end

--------------------------------------------------
-- 7. WHERE IT GOES: under FlareUI's target frame, else where you put it
--------------------------------------------------
local function TargetFrame()
    local api = FlareUI_UnitFramesAPI
    if Db().anchor == "free" or not (api and type(api.version) == "number" and api.version >= 1) then return nil end
    local ok, f = pcall(api.GetFrame, api, "target")
    return ok and f or nil
end

function RB.Anchor()
    local db = Db()
    if not (db and bar) then return end
    local f = TargetFrame()
    if f == RB.anchoredTo and bar.placed then return end
    bar.placed = true
    RB.anchoredTo = f
    bar:ClearAllPoints()
    if f then
        bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -db.gap)
        bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -db.gap)
        bar:SetHeight(db.height)
    else
        local p = db.position
        bar:SetSize(db.width, db.height)
        bar:SetPoint(p.point or "CENTER", UIParent, p.point or "CENTER", p.x or 0, p.y or 0)
    end
    local movable = not f and not db.locked
    bar:SetMovable(movable)
    bar:EnableMouse(movable)
    bar.layoutKey = nil
    RB.Refresh()
end

local function Replace()
    if bar then bar.placed = false end
    RB.Anchor()
end

local function OnDragStop(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if x and ux then
        Db().position = { point = "CENTER", x = floor(x - ux + 0.5), y = floor(y - uy + 0.5) }
    end
    Replace()
end

--------------------------------------------------
-- 8. SETUP
--------------------------------------------------
local function Build()
    bar = CreateFrame("Frame", "FlareUIPlus_RangeBar", UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:Hide()
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.6)
    bar.sections = {}
    for _, name in ipairs({ "close", "safe", "warn", "out" }) do
        local tex = bar:CreateTexture(nil, "BORDER")
        local c = RB.COLORS[name]
        tex:SetColorTexture(c[1], c[2], c[3], RB.SECTION_ALPHA)
        tex:Hide()
        bar.sections[name] = tex
    end
    bar.band = bar:CreateTexture(nil, "ARTWORK")
    bar.band:SetColorTexture(1, 1, 1, 0.35)
    bar.band:Hide()
    bar.pointer = bar:CreateTexture(nil, "OVERLAY")
    bar.pointer:SetTexture(RB.WHITE)
    bar.pointer:SetSize(3, Db().height + 8)
    bar.pointer:Hide()
    bar.glow = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    bar.glow:SetPoint("TOPLEFT", -3, 3)
    bar.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    bar.glow:SetColorTexture(RB.COLORS.warn[1], RB.COLORS.warn[2], RB.COLORS.warn[3], 1)
    bar.glow:Hide()
    bar.marks = {}
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -1)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
    bar:SetScript("OnDragStop", OnDragStop)
    bar:SetScript("OnSizeChanged", function(self) self.layoutKey = nil end)
end

local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD", "UNIT_FLAGS", "UNIT_FACTION", "SPELLS_CHANGED" }

local function OnEvent(_, event, unit)
    if event == "SPELLS_CHANGED" then
        RB.Forget()
    elseif event == "UNIT_FLAGS" or event == "UNIT_FACTION" then
        if unit ~= "target" then return end
    elseif event == "PLAYER_TARGET_CHANGED" then
        if bar then bar:SetScript("OnUpdate", nil) end   -- a new target starts afresh
    end
    if not RB.anchoredTo then RB.Anchor() end   -- FlareUI may build its frames after us
    RB.Refresh()
end

function RB:Init()
    if bar or not Db() then return end
    Build()
    local listener = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do listener:RegisterEvent(event) end
    listener:SetScript("OnEvent", OnEvent)
    local api = FlareUI_UnitFramesAPI
    if api and type(api.RegisterCallback) == "function" then
        -- a new style or size: the target frame may be another one now
        pcall(api.RegisterCallback, api, "FlareUIPlus_RangeBar", function(unit)
            if unit == "target" then Replace() end
        end)
    end
    RB.Anchor()
end

--------------------------------------------------
-- 9. /frz (also /fup range)
--------------------------------------------------
local HELP = {
    "/frz on | off",
    "/frz preset <name>  (/frz presets lists them)  |  /frz save <name>",
    "/frz add <spell or N yd> [margin]  |  /frz remove <zone>  |  /frz margin <zone> <yards>  |  /frz zones",
    "/frz lock | unlock  |  /frz anchor target | free  |  /frz gap N",
    "/frz lead <seconds, 0 = off>  |  /frz sound on|off  |  /frz flash on|off  |  /frz debug",
}

local function Toggle(word, current)
    if word == "on" then return true end
    if word == "off" then return false end
    return not current
end

-- a zone by its number or its name (case ignored)
local function FindZone(word)
    local list = ClassDb().zones
    local n = tonumber(word)
    if n and list[n] then return n end
    word = (word or ""):lower()
    for i, z in ipairs(Zones()) do
        if (z.name or ""):lower() == word then return i end
    end
    for i, z in ipairs(list) do
        if tostring(z.spell or ""):lower() == word then return i end
    end
end

local function ZonesChanged()
    zones = nil
    if bar then bar.layoutKey = nil end
    RB.Refresh()
end

local function ListZones()
    for i, z in ipairs(Zones()) do
        if z.known then
            ns.Print(("zone %d: %s, %s yd%s, margin %s"):format(i, z.name, z.max,
                (z.min or 0) > 0 and (" (from " .. z.min .. ")") or "", z.warn))
        else
            ns.Print(("zone %d: %s - not in your spellbook, skipped"):format(i, z.name or "?"))
        end
    end
    if #Zones() == 0 then ns.Print("no zones: /frz add <spell> [margin] or /frz preset <name>") end
end

-- What every check answers for the target now, the stretch, and each zone's short check.
function RB.Debug()
    local p = ns.Print
    local _, class = UnitClass("player")
    local form = GetShapeshiftFormID and GetShapeshiftFormID() or 0
    p(("range: %s, form %s, in a fight %s, hostile target %s"):format(tostring(class), tostring(form),
        tostring(InCombatLockdown()), tostring(RB.Hostile())))
    p(("  C_Spell.IsSpellInRange %s, IsSpellInRange %s, C_Item.IsItemInRange %s, CheckInteractDistance %s"):format(
        tostring(C_Spell and C_Spell.IsSpellInRange ~= nil), tostring(IsSpellInRange ~= nil),
        tostring(C_Item and C_Item.IsItemInRange ~= nil), tostring(CheckInteractDistance ~= nil)))
    if UnitPosition then
        local ok, y, x = pcall(UnitPosition, "target")
        local shown = not ok and "refused" or (not canaccess(y) and "secret") or (y and ("%.1f, %.1f"):format(y, x or 0)) or "nil"
        p("  UnitPosition(target): " .. shown)
    else
        p("  UnitPosition: missing")
    end
    checks = nil   -- rebuilt now, from the spellbook as it is
    local list = RB.Read("target")
    local steps = {}
    for i, r in ipairs(list) do
        local c = checks[i]
        local reach = (r.minYards or 0) > 0 and (r.minYards .. "-" .. r.yards) or tostring(r.yards)
        p(("  %s yd  %s: %s  [%s]"):format(reach, r.label or "?", r.status or "?", table.concat(c.labels, ", ")))
        if r.result ~= nil and steps[#steps] ~= r.yards then steps[#steps + 1] = r.yards end
    end
    p("  steps answering now: " .. (#steps > 0 and table.concat(steps, ", ") or "none"))
    local lo, hi = R.Bracket(list)
    p("  stretch: " .. ((lo == 0 and not hi) and "unknown" or Stretch(lo, hi)))
    zones = nil
    for i, z in ipairs(Zones()) do
        if z.known then
            local st, shortYards, short = R.ZoneState(lo, hi, z, list)
            p(("  zone %d %s: reach %s, margin %s -> short check %s (%s), %s"):format(i, z.name, z.max, z.warn,
                tostring(shortYards or "none"), short and short.label or "-", st))
        else
            p(("  zone %d %s: not in your spellbook"):format(i, z.name or "?"))
        end
    end
end

function RB:Slash(args)
    local db = Db()
    if not (db and bar) then ns.Print("not ready yet") return end
    local command, rest = args:match("^%s*(%S*)%s*(.-)%s*$")
    command = (command or ""):lower()
    local c = ClassDb()
    if command == "on" or command == "off" then
        db.enabled = command == "on"
        RB.Refresh()
    elseif command == "preset" and rest ~= "" then
        local presets = RB.Presets()
        local name
        for key in pairs(presets) do
            if key:lower() == rest:lower() then name = key end
        end
        if not name then ns.Print("no preset " .. rest .. " (/frz presets)") return end
        c.preset, c.zones = name, Copy(presets[name])
        ZonesChanged()
        ns.Print("preset " .. name)
        ListZones()
    elseif command == "presets" then
        local names = {}
        for key in pairs(RB.Presets()) do names[#names + 1] = key end
        table.sort(names)
        ns.Print("presets: " .. table.concat(names, ", ") .. " (now " .. tostring(c.preset) .. ")")
    elseif command == "save" and rest ~= "" then
        local class = PlayerClass()
        db.presets[class] = db.presets[class] or {}
        db.presets[class][rest] = Copy(c.zones)
        c.preset = rest
        ns.Print("saved as preset " .. rest)
    elseif command == "add" and rest ~= "" then
        local what, margin = rest:match("^(.-)%s+(%d+%.?%d*)$")
        if not what then what = rest end
        local yards = what:match("^(%d+%.?%d*)%s*yd$")
        local zone = { warn = tonumber(margin) or 0 }
        if yards then zone.yards = tonumber(yards) else zone.spell = tonumber(what) or what end
        c.zones[#c.zones + 1] = zone
        ZonesChanged()
        ListZones()
    elseif command == "remove" and rest ~= "" then
        local i = FindZone(rest)
        if not i then ns.Print("no zone " .. rest .. " (/frz zones)") return end
        table.remove(c.zones, i)
        ZonesChanged()
        ListZones()
    elseif command == "margin" then
        local which, yards = rest:match("^(.-)%s+(%d+%.?%d*)$")
        local i = which and FindZone(which)
        if not i then ns.Print("/frz margin <zone> <yards>") return end
        c.zones[i].warn = tonumber(yards)
        ZonesChanged()
        ListZones()
    elseif command == "zones" then
        ListZones()
    elseif command == "lock" or command == "unlock" then
        db.locked = command == "lock"
        if RB.anchoredTo and not db.locked then ns.Print("it follows FlareUI's target frame: /frz anchor free to move it") end
        Replace()
    elseif command == "anchor" and (rest == "target" or rest == "free") then
        db.anchor = rest
        Replace()
    elseif command == "gap" and tonumber(rest) then
        db.gap = tonumber(rest)
        Replace()
    elseif command == "lead" and tonumber(rest) then
        db.lead = max(0, tonumber(rest))
    elseif command == "sound" then
        db.sound = Toggle(rest, db.sound)
        ns.Print("sound " .. (db.sound and "on" or "off"))
    elseif command == "flash" then
        db.flash = Toggle(rest, db.flash)
        ns.Print("flash " .. (db.flash and "on" or "off"))
    elseif command == "debug" then
        RB.Debug()
    else
        for _, line in ipairs(HELP) do ns.Print(line) end
    end
end

_G.SLASH_FLAREUIPLUSRANGE1 = "/frz"
SlashCmdList["FLAREUIPLUSRANGE"] = function(message) RB:Slash(message or "") end

-- for the tests
function RB.debugState() return state, bar end
