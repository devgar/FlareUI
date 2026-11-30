-- Extension points of Modules/Visibility.lua for companion addons (this fork; kept out of
-- visibility-fades.lua so syncing with upstream never conflicts there). The setup is that file's.
local H = dofile("tools/tests/perf-helpers.lua")
local ui = dofile("tools/tests/fixtures/settings-ui.lua").new()
local env = ui.env
local noop = function() end
local state = { health = 1, mana = 1 }
local db = {
    petFollowsPlayer = true,
    elements = {
        bar1 = { show = "ingroup", group = 1 },
        bar2 = { show = "always", group = 1 },
        capLeft = { show = "bar1" },
        uf_player = { show = "health", minAlpha = 15 },
        uf_target = { show = "never" },
        cdm_buffs = { show = "combat" },
    },
    groups = { { show = "combat", fadeSpeed = "fast", minAlpha = 20 }, {}, {}, {}, {} },
}
local profile = { visibility = db, actionbars = { enabled = true }, unitframes = { enabled = true },
    objectivetracker = { enabled = true }, damagemeter = { enabled = true, visibility = "hidden", showOnMouseover = true },
    chat = { enabled = true, visibility = "combat", minAlpha = 0.2, fadeSpeed = "slow" } }
local ns = {
    L = setmetatable({}, { __index = function(_, key) return key end }),
    db = { profile = profile },
    modules = {},
    -- the gryphons follow Quality of Life (Gryphons.lua), not Action Bars
    Gryphons = { On = function() return GRYPHONS_ON ~= false end },
    RawHide = function(frame) frame:Hide() end,
    HideFrameSecurely = function(frame, on) frame.FlareUI_Hidden = on or nil end,
}
env.ns = ns
env.UnitExists = function(unit) return unit == "player" or unit == "target" and state.target end
env.UnitIsDead = function() return state.targetDead end
env.UnitCanAttack = function() return state.hostile end
env.UnitAffectingCombat = function() return false end
env.IsInGroup = function() return state.group end
env.IsInInstance = function() return state.instance end
env.IsMounted = function() return state.mounted end
env.UnitOnTaxi = function() return state.taxi end
env.GetShapeshiftFormID = function() return state.form end
env.C_Map = { GetBestMapForUnit = function() return state.map end }
env.canaccessvalue = function() return true end
env.Enum = {
    PowerType = { Mana = 0 }, LuaCurveType = { Step = 1 },
    EditModeCooldownViewerSetting = { Opacity = 1 },
    EditModeSystem = { ActionBar = 1, CooldownViewer = 2, DamageMeter = 3, ChatFrame = 4 },
    EditModeActionBarSystemIndices = { MainBar = 1, Bar2 = 2 },
    EditModeCooldownViewerSystemIndices = { BuffIcon = 3 },
}
env.C_AddOns.IsAddOnLoaded = function() return false end
-- a step curve: the value of the last point at or below the percent
env.C_CurveUtil = { CreateCurve = function()
    return { points = {}, SetType = noop,
        ClearPoints = function(curve) curve.points = {} end,
        AddPoint = function(curve, x, alpha) curve.points[#curve.points + 1] = { x, alpha } end }
end }
local function Step(curve, pct)
    local value
    for _, p in ipairs(curve.points) do if pct >= p[1] then value = p[2] end end
    return value
end
env.UnitHealthPercent = function(_, _, curve) return Step(curve, state.health) end
-- power types: 0 mana, 1 rage, 3 energy
env.UnitPowerType = function() return state.powerType or 0 end
env.UnitPowerPercent = function(_, kind, _, curve)
    local pct = ({ [0] = state.mana, [1] = state.rage, [3] = state.energy })[kind] or 1
    return Step(curve, pct)
end
env.UnitPowerMax = function() return 100 end
env.tContains = function(values, want)
    for _, value in ipairs(values) do if value == want then return true end end
    return false
end
H.loadCore(env, ns)
ns.OrderEditSettings = noop
local edit = { SettingType = { Dropdown = 1, Slider = 2, Checkbox = 3, Expander = 4 }, settings = {} }
function edit:RegisterCallback(event, callback) self[event] = callback end
function edit:Defer() return false end
function edit:RefreshOpenSettings() self.refreshed = true end
function edit:AddSystemSettings(system, rows, index) self.settings[system .. "/" .. (index or 0)] = rows end
function env.LibStub(name)
    if name == "FlareEditMode" then return edit end
    if name == "AceEvent-3.0" then return { Embed = noop } end
    error("unexpected library " .. name)
end
env.HelpTip = { Show = noop, framePool = { EnumerateActive = function() return function() end end } }
env.EventUtil = { ContinueOnAddOnLoaded = noop }
env.CompactRaidFrameManager_UpdateShown = noop
env.EditModeManagerFrame = env.CreateFrame("Frame", nil, env.UIParent)
env.EditModeManagerFrame:Hide()
env.QuickKeybindFrame = env.CreateFrame("Frame", nil, env.UIParent)
env.QuickKeybindFrame:Hide()
local Widget = getmetatable(env.UIParent)
function Widget:SetIgnoreParentAlpha(on) self.ignoreParentAlpha = on end
function Widget:SetDrawBling(on) self.bling = on end
function Widget:GetDrawBling() return self.bling end

local function frame(name, parent)
    return env.CreateFrame("Frame", name, parent or env.UIParent)
end
local a, b = frame("MainActionBar"), frame("MultiBarBottomLeft")
local cap = frame(nil, a)
a.EndCaps = { LeftEndCap = cap }
local aButton, bButton = frame(nil, a), frame(nil, b)
aButton.cooldown, bButton.cooldown = frame(nil, aButton), frame(nil, bButton)
aButton.cooldown:SetDrawBling(true)
bButton.cooldown:SetDrawBling(false)
a.actionButtons, b.actionButtons = { aButton }, { bButton }
local blizzViewer = frame("BuffIconCooldownViewer")
function blizzViewer:GetSettingValue(setting) assert(setting == 1); return 60 end
ns.CooldownManager = { Started = function() return true end, Enabled = function() return true end }
local holders, unitButtons = {}, {}
for _, unit in ipairs({ "player", "target", "pet" }) do
    holders[unit] = frame()
    unitButtons[unit] = frame(nil, holders[unit])
end
ns.UnitFrames = {
    initialized = true,
    GetFadeFrame = function(_, unit) return holders[unit] end,
    GetUnitButton = function(_, unit) return unitButtons[unit] end,
    IsMouseOverUnit = function(_, unit) return unitButtons[unit]:IsMouseOver() end,
}
local rbHolders = { power = frame(), mana = frame() }
ns.ResourceBars = { initialized = true, GetHolder = function(_, bar) return rbHolders[bar] end }
local quest = frame()
ns.ObjectiveTracker ={ GetFrame = function() return quest end, SetNever = function(self, on) self.never = on end }
local meter = frame("DamageMeter")
ns.DamageMeter = { ApplyVisibility = function(self) self.updated = (self.updated or 0) + 1 end }
local chat = frame("ChatFrame1")
ns.Chat = {
    fadeAlpha = 1,
    FadeApply = function(self, alpha) self.fadeAlpha = alpha; chat:SetAlpha(alpha) end,
    FadeHold = function(show) return show or state.typing end,
}
ui:load("Modules/Visibility.lua", ns)
local vis, moduleEvents = ns.Visibility, {}
function vis:RegisterEvent(event, method) moduleEvents[event] = method end
assert(vis:ShouldLoad())
vis:Init()
assert(db.mouseToken and db.fadesMoved and db.capsBar1Moved and cap.ignoreParentAlpha)
assert(vis:GetGroup("capLeft") == 1 and vis:GetShow("bar1") == "mouseover,combat")
assert(vis:GetShow("meter") == "mouseover" and vis:GetShow("chat") == "mouseover,combat,messages")
assert(vis:GetMinAlpha("chat") == 20 and vis:GetFadeIn("bar1") == "fast")
assert(not unitButtons.target:IsMouseEnabled() and holders.target:GetAlpha() == 0)
assert(holders.player:GetAlpha() == 0.15 and holders.pet:GetAlpha() == 0.15 and blizzViewer:GetAlpha() == 0)
assert(#vis:EditSystems("ab") == 2 and edit.settings["1/1"] and edit.settings["2/3"])
ui:flushTimers()
assert(ns.DamageMeter.updated and meter:IsShown())

local driver = assert(ui:find(function(widget) return widget.groups and widget.groupOf end))
local function tick(dt)
    ui.time = env.GetTime() + dt
    driver:RunScript("OnUpdate", dt)
end
local function near(value, expected) return math.abs(value - expected) < 0.001 end
local function run(seconds)
    for _ = 1, math.floor(seconds / 0.05 + 0.5) do tick(0.05) end
    return b:GetAlpha()
end

-- Extension points (Visibility.lua): GroupRule is one more reason to hold a group shown; GroupMembers and
-- PointerOver let an extension look at a group's members. Nothing is set by default.
do
    -- (an extension loaded in this run is put aside meanwhile and back at the end)
    local savedRule, savedRow = vis.GroupRule, vis.LinkRow
    vis.GroupRule, vis.LinkRow = nil, nil
    assert(type(vis.PointerOver) == "function" and type(vis.GroupMembers) == "function")
    vis:SetFadeDelay("bar1", 0)
    vis:SetShow("bar1", "mouseover")
    vis:SetElementFade("bar1", "fadeIn", "instant")
    vis:SetElementFade("bar1", "fadeOut", "instant")
    vis:SetElementFade("bar1", "minAlpha", 20)
    vis:SetGroup("bar2", 2)
    vis:SetShow("bar2", "mouseover")
    vis:SetElementFade("bar2", "minAlpha", 5)
    local members = assert(vis.GroupMembers("group1"))
    assert(#members >= 1 and vis.GroupMembers("group9") == nil)
    assert(vis.PointerOver(members[1]) == false)
    a.mouseOver = true
    assert(vis.PointerOver(members[1]) == true, "the pointer on a member")
    a.mouseOver = false

    local hold = false
    vis.GroupRule = function(groupName) return groupName == "group2" and hold end
    assert(near(run(0.5), 0.05), "faded")
    hold = true
    assert(vis:ElementShown("bar2") == true, "asked before the next pass: the rule counts")
    run(0.2)
    assert(b:GetAlpha() == 1 and near(a:GetAlpha(), 0.2), "the rule holds only its own group")
    hold = false
    run(0.5)
    assert(near(b:GetAlpha(), 0.05) and vis:ElementShown("bar2") == false, "and lets it go")
    vis.GroupRule, vis.LinkRow = savedRule, savedRow
    vis:SetGroup("bar2", 0)
end

print("PASS: visibility extension points (GroupRule, GroupMembers, PointerOver) hold and query fade groups")
