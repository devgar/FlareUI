-- FlareUIPlus's Mirror Bars on the Player frame (FlareUIPlus/Modules/PlayerMirror.lua) against the real
-- Modules/UnitFrames.lua: it leans on parts of FlareUI that are no public API, so a sync that moves them
-- fails here. The setup is unitframes-live.lua's (this fork; kept out of that file).
local H = dofile("tools/tests/perf-helpers.lua")
local playerDb = {
    enabled = true, width = 220, height = 46, powerHeight = 12, showLevel = true,
    castbar = false, gcd = true, fsr = true, combatGlow = true, smoothBars = true,
    healthText = "valuemaxpct", nameAbove = "left:fullname", valuesOnHover = true,
    buffs = "TOPLEFT", debuffs = "OFF", onlyMyBuffs = true,
}
local targetDb = {
    enabled = true, width = 200, height = 42, powerHeight = 12, showLevel = true, castbar = true,
    mirror = true, showThreat = true, icons = { threatGlow = { shown = false } },
    buffs = "TOP", debuffs = "TOPLEFT", onlyMyDebuffs = true, hideBuffs = "PERMANENT", debuffAmount = 9,
}
local focusDb = { enabled = false, hideAuras = true }
local db = {
    styleStart = true, frameFontsSeeded = true, castTimeSeeded = true,
    visibility = { player = { condCombat = true, minAlpha = 15 } },
    party = { enabled = true, showPlayer = true, hidePlayerInParty = true },
    playerCastbar = { enabled = true, width = 240, height = 21, pushback = true },
    units = { player = playerDb, target = targetDb, focus = focusDb },
    layouts = { Modern = { player = { point = "CENTER", x = 100, y = 22 } } },
}
local ui, ns = dofile("tools/tests/fixtures/unitframes-ui.lua")(db)
local env = ui.env
ns.db.profile.visibility = { elements = {} }
local UF = ns.UnitFrames
local state = {
    player = { name = "Juniper", health = 95, power = 48, class = "MAGE", level = 43, player = true, online = true },
    target = { name = "Forest Spider", health = 92, power = 65, level = 41, online = true, hostile = true },
}
ns.defaults.profile.unitframes.units = { player = {}, target = {}, focus = {} }
local functions = {
    UnitExists = function(unit) return state[unit] ~= nil end,
    UnitIsVisible = function(unit) return not (state[unit] and state[unit].outOfSight) end,
    UnitIsPlayer = function(unit) return state[unit] and state[unit].player end,
    UnitIsConnected = function(unit) return state[unit] and state[unit].online end,
    UnitIsDeadOrGhost = function(unit) return state[unit] and state[unit].dead end,
    UnitIsDead = function(unit) return state[unit] and state[unit].dead end,
    UnitIsGhost = function(unit) return state[unit] and state[unit].ghost end,
    UnitHealth = function(unit) return state[unit].health end,
    UnitHealthMax = function() return 100 end,
    UnitPower = function(unit) return state[unit].power end,
    UnitPowerType = function() return 0, "MANA" end,
    UnitPowerMax = function() return 100 end,
    UnitPowerPercent = function(unit) return state[unit].power end,
    UnitHealthPercent = function(unit) return state[unit].health end,
    UnitHealthMissing = function(unit) return 100 - state[unit].health end,
    UnitCanAttack = function(_, unit) return state[unit] and state[unit].hostile end,
    UnitCanAssist = function(_, unit) return state[unit] and not state[unit].hostile and not state[unit].unflagged or false end,
    UnitIsTapDenied = function(unit) return state[unit] and state[unit].tapped end,
    UnitReaction = function() return 2 end,
    UnitIsUnit = function(a, b) return a == b end,
    UnitInParty = function() return false end,
    UnitInRaid = function() return false end,
    UnitClass = function(unit) return nil, state[unit] and state[unit].class end,
    UnitLevel = function(unit) return state[unit] and state[unit].level end,
    UnitClassification = function(unit) return state[unit] and state[unit].classification end,
    UnitThreatSituation = function(_, unit) return state[unit or "player"].threat end,
    UnitDetailedThreatSituation = function() return false, 1, 35 end,
    UnitAffectingCombat = function() return ui.combat end,
    UnitIsGroupLeader = function(unit) return unit == "player" end,
    UnitIsGroupAssistant = function() return false end,
    UnitIsPVPFreeForAll = function() return false end,
    UnitIsPVP = function(unit) return state[unit] and state[unit].pvp end,
    UnitFactionGroup = function() return "Alliance" end,
    UnitIsQuestBoss = function() return false end,
    UnitGetIncomingHeals = function() return 9 end,
    UnitGetTotalAbsorbs = function() return 12 end,
    UnitCastingInfo = function(unit)
        local cast = state[unit] and state[unit].casting
        if cast then return "Shadow Bolt", "Shadow Bolt", 21, 100000, 103000, false, "Cast-1", cast.noInterrupt, 686, 1 end
    end,
    UnitCastingDuration = function(unit) return state[unit].casting.duration end,
    UnitChannelInfo = function() end,
    GetRaidTargetIndex = function(unit) return state[unit] and state[unit].raid end,
    SetRaidTargetIconTexture = function(tex, raid) tex.raid = raid end,
    GetReadyCheckStatus = function(unit) return state[unit] and state[unit].ready end,
    IsResting = function() return state.player.resting end,
    RegisterStateDriver = function(frame, attr, driver) frame:SetAttribute(attr, driver) end,
    UnregisterStateDriver = function(frame, attr) frame:SetAttribute(attr, nil) end,
    tContains = function(values, want)
        for _, value in ipairs(values) do if value == want then return true end end
        return false
    end,
    securecallfunction = function(func, ...) return func(...) end,
}
for name, callback in pairs(functions) do env[name] = callback end
env.C_AddOns.DoesAddOnExist, env.C_AddOns.IsAddOnLoaded = function() return false end, function() return false end
local castFormatter
env.C_StringUtil = { CreateNumericRuleFormatter = function()
    castFormatter = castFormatter or { SetBreakpoints = function(self, list) self.rules = list end }
    return castFormatter
end }
env.C_DurationUtil = {
    CreateDurationTextBinding = function()
        local b = {}
        for _, m in ipairs({ "SetFontString", "SetZeroDurationText", "SetUpdateInterval", "Enable", "SetDuration" }) do b[m] = function() end end
        function b:SetFormatter(fmt) self.formatter = fmt end
        return b
    end,
    CreateDuration = function()
        return { SetTimeFromStart = function(self, start, duration) self.start, self.duration = start, duration end }
    end,
}
env.C_Spell = { GetSpellPowerCost = function(id) return id == 10 and { { type = 0, cost = 8 } } or {} end,
    GetSpellCooldown = function() return state.gcd end,
    GetSpellSubtext = function() return "Rank 2" end,
}
env.C_ActionBar = { IsHighestSpellRank = function() return false end }
env.GetTimePreciseSec = env.GetTime
env.GetNetStats = function() return 0, 0, 95, 120 end
env.C_QuestLog = { UnitIsRelatedToActiveQuest = function() return false end }
env.Enum = {
    PowerType = { Mana = 0 },
    StatusBarInterpolation = { Immediate = 0 },
    StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 },
}
local function timer(_, callback)
    local entry = { callback = callback }
    function entry:Cancel() self.cancelled = true end
    ui.timers[#ui.timers + 1] = entry
    return entry
end
env.C_Timer.NewTimer = timer
function env.canaccessallvalues() return true end
local Widget = getmetatable(env.UIParent)
function Widget:SetTimerDuration(duration, interpolation, direction)
    self.timerDuration, self.timerInterpolation, self.timerDirection = duration, interpolation, direction
end
function Widget:SetResizeBounds(...) self.bounds = {...} end
function Widget:SetPropagateMouseClicks(on) self.propagateClicks = on end
function Widget:SetMouseClickEnabled(on) self.mouseClick = on end
function Widget:GetShadowOffset() return 1, -1 end
function Widget:GetShadowColor() return 0, 0, 0, 1 end

ns.SetBarValue = function(bar, value, glide) bar.testGlide = glide; bar:SetValue(value) end
ns.UnitShownLevel, ns.UnitLevelColor = env.UnitLevel, function() return { r = 1, g = 0.7, b = 0 } end
ns.UnitDisplayName = function(unit, _, full)
    return state[unit] and (unit == "player" and full and "Juniper Vale" or state[unit].name)
end
ns.OnEditFight = function(callback) ui.editFightCallback = callback end
ns.IsGamepadUI = function() return false end
ns.RawHide = function(frame) frame:Hide() end
ns.SetFont = ns.SetFontFamily
ns.GLOBAL_FONT = "_global"
ns.AuraSize = function(unit, debuff, fallback) return (debuff and unit.debuffSize or unit.buffSize) or unit.auraSize or fallback end
ns.EditPreviewing = function() return ui.editing == true end
env.L = ns.L
env.CopyTable = function(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end
ns.SetAuraDurationText = function(button, text) button:SetDurationText(text) end
dofile("tools/tests/fixtures/aura-containers.lua")(env)
for _, method in ipairs({ "SetReverse", "SetDrawSwipe", "SetUseCircularEdge", "SetEdgeTexture" }) do
    Widget[method] = function(self, value) self[method .. "Value"] = value end
end
ns.OrderEditSettings = function() end
local editMode = env.LibStub("FlareEditMode")
editMode.SettingType = { Slider = 1, Checkbox = 2, Dropdown = 3, Expander = 4 }
local settings, moves, callbacks = {}, {}, {}
function editMode:AddFrame(frame, moved) moves[frame] = moved end
function editMode:AddFrameSettings(frame, rows)
    if type(rows) == "function" then rows = rows(frame) end -- builders, as the library builds them
    settings[frame] = rows
end
function editMode:ExtendFrameSettings(frame, rows)
    if not settings[frame] then return false end
    for _, row in ipairs(type(rows) == "function" and rows(frame) or rows) do table.insert(settings[frame], row) end
    return true
end
function editMode:AddSelectionArea() end
function editMode:GetActiveLayoutName() return "Modern" end
function editMode:RegisterCallback(event, callback) callbacks[event] = callback end
function editMode:Defer() return false end
local moduleEvents = {}
function UF:RegisterEvent(event) moduleEvents[event] = true end
function env.print(message) error(message, 0) end
env.PlayerFrame = env.CreateFrame("Frame", nil, env.UIParent)
env.TargetFrame = env.CreateFrame("Frame", nil, env.UIParent)
env.PlayerCastingBarFrame = env.CreateFrame("StatusBar", nil, env.UIParent)
env.PlayerBottomManagedFrameContainer = env.CreateFrame("Frame", nil, env.PlayerFrame)
targetDb.rangeCheck = false
ns.db.profile.auras = {}
ui:load("Modules/Auras.lua", ns)

-- the party frames' Dispel Highlight, on the player and the target: the shared row, and the saved choice passed on
local dispelDrawn = {}
ns.PartyFrames = {
    DispelParts = function(value) return value == "all", value == "bar,mine", "mine" end,
    NewDispelHighlight = function(f) f.AuraHighlight = f.AuraHighlight or {} return f.AuraHighlight end,
    DispelHighlight = function(f, value) dispelDrawn[f.fuiUnit] = value end,
    DispelHighlightSetting = function(default, get, set) return { name = "Dispel Highlight", kind = 3, default = default, get = get, set = set } end,
}
targetDb.dispelHighlight = "bar,mine"
UF:Init()
local player, target = UF:GetUnitButton("player"), UF:GetUnitButton("target")
assert(UF.initialized and moduleEvents.PLAYER_REGEN_ENABLED and not UF:GetUnitButton("focus"))

-- the addon, as the game loads it after FlareUI
local plus, said = { modules = {} }, nil
function plus:RegisterModule(name, module) self.modules[name] = module end
function plus.Print(message) said = message end
do
    for _, row in ipairs(settings[player]) do
        assert(row.name ~= "Mirror Bars", "FlareUI offers it on the Player frame itself now: PlayerMirror.lua can go")
    end
    env.FlareUI = ns
    env._G = env._G or env
    local chunk = assert(loadfile("FlareUIPlus/Modules/PlayerMirror.lua"))
    setfenv(chunk, env)
    chunk("FlareUIPlus", plus)
    plus.modules.mirror:Init()
end

-- Mirror Bars on the player frame: off to start (nothing changes for a saved layout); on, the bars fill
-- from the right and both sparks cross the other way
do
    local function row(frame, name)
        for _, setting in ipairs(settings[frame]) do if setting.name == name then return setting end end
    end
    local mirror = assert(row(player, "Mirror Bars"), "the player frame offers Mirror Bars")
    local portrait = assert(row(player, "Mirror Portrait"))
    assert(portrait.hidden() and portrait.get() == true, "no portrait: no Mirror Portrait")
    assert(mirror.default == false and mirror.get() == false and playerDb.mirror == nil)
    assert(not player.Health:GetReverseFill() and not player.Power:GetReverseFill())
    assert(row(target, "Mirror Bars").get() == true, "the target frame keeps its own")
    local saved = ui.time
    mirror.set("Modern", true)
    assert(playerDb.mirror == true and mirror.get() == true)
    assert(player.Health:GetReverseFill() and player.Power:GetReverseFill(), "the bars fill from the right")
    local function near(a, b) return math.abs(a - b) < 0.001 end
    ui.time = 120
    state.gcd = { startTime = 120, duration = 1.5 }
    UF.Gcd.events:RunScript("OnEvent", "SPELL_UPDATE_COOLDOWN")
    ui.time = 120.375
    player.GcdSpark:RunScript("OnUpdate", 0.375)
    assert(near(select(4, player.GcdSpark.Spark:GetPoint()), player.Power:GetWidth() * 0.75), "the GCD spark starts at the right")
    ui.time = 125
    player.GcdSpark:RunScript("OnUpdate", 4.625)
    assert(not player.GcdSpark:IsShown())
    ui.time = 130
    ui:emit("UNIT_SPELLCAST_SUCCEEDED", "player", "instant", 10)
    assert(player.FsrSpark:IsShown())
    ui.time = 132.5
    player.FsrSpark:RunScript("OnUpdate", 2.5)
    assert(near(select(4, player.FsrSpark.Spark:GetPoint()), player.Power:GetWidth() * 0.5))
    ui.time = 133.5
    player.FsrSpark:RunScript("OnUpdate", 1)
    assert(near(select(4, player.FsrSpark.Spark:GetPoint()), player.Power:GetWidth() * 0.3), "the Five-Second Rule spark too")
    ui.time = 140
    player.FsrSpark:RunScript("OnUpdate", 6.5)
    assert(not player.FsrSpark:IsShown())
    mirror.set("Modern", false)
    assert(playerDb.mirror == false and not player.Health:GetReverseFill() and not player.Power:GetReverseFill())
    -- /fup mirror, and not in a fight
    local mirrorSlash = plus.modules.mirror
    mirrorSlash:Slash("on")
    assert(playerDb.mirror == true and player.Health:GetReverseFill() and said:find("now on", 1, true))
    ui.combat = true
    mirrorSlash:Slash("off")
    assert(playerDb.mirror == true and said:find("combat"), "left alone in a fight")
    ui.combat = false
    mirrorSlash:Slash("off")
    assert(playerDb.mirror == false and not player.Health:GetReverseFill())
    -- the portrait row: on is saved as nothing, as FlareUI saves it
    mirror.set("Modern", true)
    playerDb.portrait = "3d"
    assert(not portrait.hidden())
    portrait.set("Modern", false)
    assert(playerDb.mirrorPortrait == false and portrait.get() == false)
    portrait.set("Modern", true)
    assert(playerDb.mirrorPortrait == nil and portrait.get() == true)
    -- attached once, however often the world loads
    local count = #settings[player]
    ui:emit("PLAYER_ENTERING_WORLD")
    assert(#settings[player] == count, "no second row")
    ui.time = saved
end

-- without FlareUI, or with its unit frames off: no error, and it says so
do
    local saved = env.FlareUI
    for _, flare in ipairs({ false, { UnitFrames = {} } }) do
        env.FlareUI = flare or nil
        plus.modules.mirror:Init()
        plus.modules.mirror:Slash("on")
        assert(said:find("not on"))
    end
    env.FlareUI = saved
end

print("PASS: the Player frame offers Mirror Bars: bars and sparks run from the right")
