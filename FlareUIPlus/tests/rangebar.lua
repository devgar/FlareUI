-- Run from the addon's folder:  luajit tests/rangebar.lua
-- Loads Core.lua and the modules as the client does, with a stub client: a druid whose spells, items and
-- interaction distances answer for a target at world.distance yards. Then drives it with events and
-- OnUpdate ticks.

local realPrint = print

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })

local world, allFrames, printed, played

local function widget(kind, parent)
    local w = { kind = kind, parent = parent, shown = kind ~= "Frame", points = {}, scripts = {}, events = {} }
    local methods = {}
    function methods:SetSize(width, height) self.width, self.height = width, height end
    function methods:SetWidth(width) self.width = width end
    function methods:SetHeight(height) self.height = height end
    function methods:GetWidth() return self.width or 0 end
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:ClearAllPoints() self.points = {} end
    function methods:Show() self.shown = true end
    function methods:Hide() self.shown = false end
    function methods:SetShown(value) self.shown = value and true or false end
    function methods:IsShown() return self.shown end
    function methods:SetScript(name, fn) self.scripts[name] = fn end
    function methods:GetScript(name) return self.scripts[name] end
    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:CreateTexture() return widget("Texture", self) end
    function methods:CreateFontString() return widget("FontString", self) end
    function methods:SetText(text) self.text = text end
    function methods:GetText() return self.text end
    function methods:SetTextColor(r, g, b) self.textColor = { r, g, b } end
    function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function methods:SetVertexColor(r, g, b, a) self.vertex = { r, g, b, a } end
    function methods:SetAlpha(a) self.alpha = a end
    function methods:SetMovable(v) self.movable = v end
    function methods:EnableMouse(v) self.mouse = v end
    function methods:GetCenter() return self.cx, self.cy end
    return setmetatable(w, { __index = function(_, key)
        if methods[key] then return methods[key] end
        if type(key) == "string" and key:match("^[A-Z]") then return function() end end
    end })
end

local function fire(event, ...)
    for _, frame in ipairs(allFrames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

-- The druid's spellbook: { id, name, rank, maxRange, minRange, helpful }
local SPELLS = {
    { 1082, "Claw", 1, 0, 0 },
    { 5176, "Wrath", 1, 30, 0 },
    { 5177, "Wrath", 2, 30, 0 },
    { 8921, "Moonfire", 1, 30, 0 },
    { 339, "Entangling Roots", 1, 30, 0 },
    { 16979, "Feral Charge", 1, 25, 8 },
    { 5185, "Healing Touch", 1, 40, 0, true },
    { 6807, "Maul", 1, 5, 0 },   -- "next swing": in range at any distance
}
local BY_ID = {}
for _, s in ipairs(SPELLS) do BY_ID[s[1]] = s end
local NAMES = { [1082] = "Claw", [779] = "Swipe", [78] = "Heroic Strike", [845] = "Cleave", [6807] = "Maul",
    [2973] = "Raptor Strike", [16979] = "Feral Charge", [5176] = "Wrath", [339] = "Entangling Roots" }

local function boot(options)
    options = options or {}
    allFrames, printed, played = {}, {}, {}
    world = { class = "DRUID", distance = 20, hasTarget = true, hostile = true, dead = false, combat = false,
              time = 100, secretSpells = false }
    _G.FlareUIPlusDB = options.saved
    _G.SlashCmdList, _G.SLASH_FLAREUIPLUS1, _G.SLASH_FLAREUIPLUSRANGE1 = {}, nil, nil
    _G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    _G.UIParent = widget("Frame")
    UIParent.cx, UIParent.cy = 500, 400
    _G.CreateFrame = function(kind, name, parent)
        local w = widget(kind, parent)
        allFrames[#allFrames + 1] = w
        if name then _G[name] = w end
        return w
    end
    _G.LibStub = nil
    _G.Enum = { PowerType = { Energy = 3, ComboPoints = 4 }, SpellBookSpellBank = { Player = 0 } }
    _G.GetTime = function() return world.time end
    _G.canaccessvalue = function(v) return v ~= SECRET end
    _G.InCombatLockdown = function() return world.combat end
    _G.UnitExists = function(unit) if unit == "target" then return world.hasTarget end return true end
    _G.UnitClass = function() return "Name", world.class, 11 end
    _G.UnitCanAttack = function() return world.hostile end
    _G.UnitIsDeadOrGhost = function() return world.dead end
    _G.UnitPosition = function(unit) if unit == "target" then return nil end return 1, 2, 0, 0 end
    _G.GetShapeshiftFormID = function() return nil end
    _G.UnitPower, _G.UnitPowerMax, _G.UnitPowerType = function() return 0 end, function() return 5 end, function() return 0 end
    _G.SetPortraitTexture = function() end
    _G.PlaySound = function(kit) played[#played + 1] = kit end
    _G.SOUNDKIT = { RAID_WARNING = 8959 }
    _G.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #SPELLS } end,
        GetSpellBookItemInfo = function(index) return { spellID = SPELLS[index][1] } end,
        IsSpellKnown = function(id) return BY_ID[id] ~= nil end,
    }
    local function inRange(s)
        local d = world.distance
        if s[2] == "Maul" then return true end
        if s[6] then return nil end   -- a heal on an enemy: no answer
        local reach = s[4] > 0 and s[4] or 5
        return d <= reach and d >= s[5]
    end
    _G.C_Spell = {
        GetSpellName = function(id) return BY_ID[id] and BY_ID[id][2] or NAMES[id] end,
        GetSpellSubtext = function(id) return BY_ID[id] and ("Rank " .. BY_ID[id][3]) or nil end,
        GetSpellInfo = function(id)
            local s = BY_ID[id]
            if not s then return nil end
            return { name = s[2], spellID = id, maxRange = s[4], minRange = s[5] }
        end,
        IsSpellHelpful = function(id) return BY_ID[id] and BY_ID[id][6] or false end,
        IsSpellHarmful = function(id) return not (BY_ID[id] and BY_ID[id][6]) end,
        IsSpellInRange = function(id, unit)
            local s = BY_ID[id]
            if not s or unit ~= "target" then return nil end
            world.asked = world.asked or {}
            world.asked[s[2]] = true
            if world.secretSpells then return SECRET end
            return inRange(s)
        end,
    }
    _G.IsSpellInRange = nil
    local ITEM_RANGE = { [8149] = 8, [17626] = 10 }
    _G.C_Item = {
        IsItemInRange = function(id)
            if world.secretItems then return SECRET end
            return world.distance <= ITEM_RANGE[id]
        end,
        RequestLoadItemDataByID = function() end,
    }
    _G.CheckInteractDistance = function(_, index)
        if world.combat then error("blocked") end
        return world.distance <= (index == 3 and 9.9 or 28)
    end
    _G.FlareUI_UnitFramesAPI = options.api

    local ns = {}
    -- (the target portrait has a test of its own: tests/targetportrait.lua)
    for _, file in ipairs({ "Core.lua", "Modules/RangeLogic.lua", "Modules/RangeBar.lua" }) do
        assert(loadfile(file))("FlareUIPlus", ns)
    end
    fire("ADDON_LOADED", "FlareUIPlus")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD")
    return ns, ns.modules.range
end

local function bar() return _G.FlareUIPlus_RangeBar end

-- n measuring ticks of 0.1 s
local function tick(n)
    for _ = 1, n or 1 do
        world.time = world.time + 0.1
        local f = bar()
        if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.1) end
    end
end

local function slash(text) SlashCmdList.FLAREUIPLUSRANGE(text) end

local function printedHas(pattern)
    for _, line in ipairs(printed) do
        if line:find(pattern) then return true end
    end
    return false
end

local cases = 0
local function case(name, fn)
    local ok, err = pcall(fn)
    if not ok then
        _G.print = realPrint
        error(name .. ": " .. tostring(err), 0)
    end
    cases = cases + 1
end

--------------------------------------------------

case("loads with its defaults and the class preset", function()
    local ns, RB = boot()
    local db = FlareUIPlusDB.rangeBar
    assert(db.enabled and db.locked and db.anchor == "target" and db.lead == 1.5)
    tick()
    local zones = db.classes.DRUID.zones
    assert(#zones == 1 and zones[1].spell == 5176 and zones[1].warn == 5, "PvE: Wrath with 5 yards")
    assert(SLASH_FLAREUIPLUSRANGE1 == "/frz")
end)

case("no target: hidden and not measuring", function()
    boot()
    world.hasTarget = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not bar():IsShown() and bar().scripts.OnUpdate == nil)
end)

case("a friendly target: hidden", function()
    boot()
    world.hostile = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not bar():IsShown() and bar().scripts.OnUpdate == nil)
end)

case("a hostile target at 20 yards: the 10-25 stretch, safe for Wrath", function()
    local _, RB = boot()
    fire("PLAYER_TARGET_CHANGED")
    assert(bar():IsShown() and bar().scripts.OnUpdate)
    tick()
    local state = RB.debugState()
    assert(state.lo == 10 and state.hi == 25, ("%s-%s"):format(state.lo, tostring(state.hi)))
    assert(state.shown == "safe", state.shown)
    assert(bar().text.text == "10-25 yd", bar().text.text)
end)

case("the pointer slides to the middle of the stretch", function()
    local _, RB = boot()
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local state = RB.debugState()
    assert(state.targetYards == 17.5)
    tick(20)
    assert(math.abs(state.shownYards - 17.5) < 0.01)
    world.distance = 29
    tick()
    assert(state.targetYards == 29 and state.shownYards < 29 and state.shownYards > 17.5, "moving, not jumping")
end)

case("next-swing attacks and heals are never used to measure", function()
    local _, RB = boot()
    fire("PLAYER_TARGET_CHANGED")
    world.asked = {}
    tick()
    assert(not world.asked.Maul and not world.asked["Healing Touch"])
    -- one spell per reach is enough: the 30-yard group asks Entangling Roots (first by name), not Wrath
    assert(world.asked["Entangling Roots"] and world.asked.Claw and not world.asked.Wrath)
end)

case("29 yards: warn after the hold, with a flash, no sound by default", function()
    local _, RB = boot()
    FlareUIPlusDB.rangeBar.lead = 0
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local state = RB.debugState()
    assert(state.shown == "safe")
    world.distance = 29
    tick()
    assert(state.shown == "safe", "held a moment")
    tick(3)
    assert(state.shown == "warn", state.shown)
    assert(state.flashUntil > world.time and #played == 0)
end)

case("sound on: plays when warn begins", function()
    local _, RB = boot()
    FlareUIPlusDB.rangeBar.lead = 0
    slash("sound on")
    fire("PLAYER_TARGET_CHANGED")
    tick()
    world.distance = 29
    tick(4)
    assert(#played == 1 and played[1] == 8959)
end)

case("31 yards: out", function()
    local _, RB = boot()
    world.distance = 31
    fire("PLAYER_TARGET_CHANGED")
    tick()
    assert(RB.debugState().shown == "out")
    assert(bar().text.text == "> 30 yd")
end)

case("in a fight the interaction distances are skipped", function()
    local _, RB = boot()
    world.combat, world.distance = true, 27
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local state = RB.debugState()
    -- no 28 (follow distance): only 25-30 is known
    assert(state.lo == 25 and state.hi == 30, ("%s-%s"):format(state.lo, tostring(state.hi)))
    assert(state.shown == "warn")
end)

case("a target moving away fast warns early", function()
    local _, RB = boot()
    world.distance = 9
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local state = RB.debugState()
    assert(state.shown == "safe" and not state.early)
    world.distance = 20        -- 8.5 -> 17.5 in 0.1 s
    tick()
    assert(state.early, "leaving Wrath's range in well under 1.5 s")
end)

case("every answer secret: unknown, nothing breaks", function()
    local _, RB = boot()
    world.secretSpells, world.secretItems, world.combat = true, true, true
    fire("PLAYER_TARGET_CHANGED")
    tick(3)
    local state = RB.debugState()
    assert(state.shown == "unknown", state.shown)
    assert(bar().text.text == "?")
end)

case("secret spells, readable items: only what the items know", function()
    local _, RB = boot()
    world.secretSpells, world.combat, world.distance = true, true, 40
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local state = RB.debugState()
    -- past 10 is all that is known: it could be out of Wrath's range, so not safe
    assert(state.shown == "warn" and bar().text.text == "> 10 yd", bar().text.text)
end)

case("the target dies: measuring stops", function()
    boot()
    fire("PLAYER_TARGET_CHANGED")
    tick()
    world.dead = true
    tick()
    assert(bar().scripts.OnUpdate == nil and not bar():IsShown())
end)

case("under FlareUI's target frame, and onto the new one after a style change", function()
    local frameA, frameB = widget("Frame"), widget("Frame")
    local api = { version = 1, current = frameA }
    function api:GetFrame(unit) return unit == "target" and self.current or nil end
    function api:RegisterCallback(owner, fn) self.owner, self.callback = owner, fn end
    boot({ api = api })
    local p = bar().points
    assert(#p == 2 and p[1][1] == "TOPLEFT" and p[1][2] == frameA and p[1][3] == "BOTTOMLEFT")
    assert(p[2][1] == "TOPRIGHT" and p[2][2] == frameA and p[2][3] == "BOTTOMRIGHT")
    assert(api.owner == "FlareUIPlus_RangeBar")
    api.current = frameB
    api.callback("target", nil, nil)
    p = bar().points
    assert(p[1][2] == frameB and p[2][2] == frameB)
end)

case("without FlareUI's frames: placed where saved", function()
    boot()
    local p = bar().points
    assert(#p == 1 and p[1][1] == "CENTER" and p[1][2] == UIParent and p[1][5] == -190)
    assert(bar().width == 200)
end)

case("FlareUI builds its frames later: the bar moves under them", function()
    local frame = widget("Frame")
    local api = { version = 1 }
    function api:GetFrame(unit) return unit == "target" and self.current or nil end
    function api:RegisterCallback() end
    boot({ api = api })
    assert(bar().points[1][2] == UIParent)
    api.current = frame
    fire("PLAYER_TARGET_CHANGED")
    assert(bar().points[1][2] == frame)
end)

case("unlock: shown to be dragged; the spot is saved", function()
    boot()
    world.hasTarget = false
    slash("unlock")
    assert(bar():IsShown() and bar().movable and bar().mouse)
    bar().cx, bar().cy = 600, 300
    bar().scripts.OnDragStop(bar())
    local pos = FlareUIPlusDB.rangeBar.position
    assert(pos.x == 100 and pos.y == -100)
    slash("lock")
    assert(not bar():IsShown() and not bar().movable)
end)

case("unlock under the target frame says how to free it", function()
    local api = { version = 1, current = widget("Frame") }
    function api:GetFrame() return self.current end
    function api:RegisterCallback() end
    boot({ api = api })
    slash("unlock")
    assert(printedHas("anchor free"))
    slash("anchor free")
    assert(bar().points[1][2] == UIParent and bar().movable)
end)

case("presets, add, margin, remove and save", function()
    local _, RB = boot()
    tick()
    local c = FlareUIPlusDB.rangeBar.classes.DRUID
    slash("preset pvp")
    assert(c.preset == "PvP" and #c.zones == 2 and c.zones[1].spell == 339 and c.zones[2].spell == 16979)
    slash("add Moonfire 3")
    assert(c.zones[3].spell == "Moonfire" and c.zones[3].warn == 3)
    slash("add 35 yd")
    assert(c.zones[4].yards == 35 and c.zones[4].warn == 0)
    slash("margin moonfire 4")
    assert(c.zones[3].warn == 4)
    slash("margin 2 1")
    assert(c.zones[2].warn == 1)
    slash("remove entangling roots")
    assert(#c.zones == 3 and c.zones[1].spell == 16979)
    slash("save Mine")
    assert(FlareUIPlusDB.rangeBar.presets.DRUID.Mine[2].spell == "Moonfire")
    printed = {}
    slash("presets")
    assert(printedHas("Mine") and printedHas("PvE") and printedHas("PvP"))
end)

case("the first zone colours the sections; one mark per zone", function()
    local _, RB = boot()
    slash("preset PvP")          -- Entangling Roots 30, Feral Charge 8-25
    fire("PLAYER_TARGET_CHANGED")
    tick()
    local f = bar()
    local shownMarks = 0
    for _, m in ipairs(f.marks) do if m.shown then shownMarks = shownMarks + 1 end end
    assert(shownMarks == 2)
    -- reach 30, margin 5: the short check is Feral Charge's 25; the warn section runs 25-30 (of 200 px)
    assert(f.sections.warn.shown and f.sections.warn.width == 20, tostring(f.sections.warn.width))
    assert(not f.sections.close.shown)
end)

case("a zone you don't know is skipped, the next one leads", function()
    local _, RB = boot()
    slash("preset PvE")
    slash("add Starfall 0")
    slash("remove wrath")
    slash("add Moonfire 0")
    fire("PLAYER_TARGET_CHANGED")
    tick()
    assert(RB.debugState().shown == "safe")
    printed = {}
    slash("zones")
    assert(printedHas("Starfall %- not in your spellbook") and printedHas("zone 2: Moonfire, 30 yd"))
end)

case("/frz debug lists every check, the steps and each zone's short check", function()
    boot()
    fire("PLAYER_TARGET_CHANGED")
    printed = {}
    slash("debug")
    assert(printedHas("C_Spell.IsSpellInRange true"))
    assert(printedHas("UnitPosition%(target%): nil"))
    assert(printedHas("8%-25 yd  Feral Charge: in"))
    assert(printedHas("28 yd  follow distance %(~28%): in"))
    assert(printedHas("steps answering now: 5, 8, 9, 10, 25, 28, 30"), table.concat(printed, "\n"))
    assert(printedHas("stretch: 10%-25 yd"))
    assert(printedHas("zone 1 Wrath: reach 30, margin 5 %-> short check 25 %(Feral Charge%), safe"))
end)

case("a removed zone stays removed after a reload", function()
    boot()
    tick()
    slash("remove 1")
    local saved = FlareUIPlusDB
    boot({ saved = saved })
    assert(#FlareUIPlusDB.rangeBar.classes.DRUID.zones == 0)
end)

case("no zones: the stretch still shows, in grey", function()
    local _, RB = boot()
    slash("remove 1")
    fire("PLAYER_TARGET_CHANGED")
    tick()
    assert(RB.debugState().shown == "unknown")
    assert(bar().text.text == "10-25 yd" and bar().pointer.shown)
end)

case("/fup range reaches the same commands", function()
    boot()
    SlashCmdList.FLAREUIPLUS("range off")
    assert(FlareUIPlusDB.rangeBar.enabled == false)
end)

_G.print = realPrint
print(("PASS: rangebar.lua (%d cases)"):format(cases))
