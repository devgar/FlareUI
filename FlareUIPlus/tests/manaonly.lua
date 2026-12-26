-- Run from the addon's folder:  luajit tests/manaonly.lua
-- FlareUI's two bars as frames that run their OnShow / OnHide hooks, driven as FlareUI drives them.
local realPrint = print
local frames, editing, callbacks, printed

local function Frame(name)
    local f = { shown = true, hooks = {}, events = {}, scripts = {} }
    local function Run(script) for _, fn in ipairs(f.hooks[script] or {}) do fn(f) end end
    function f:IsShown() return self.shown end
    function f:Show() if not self.shown then self.shown = true Run("OnShow") end end
    function f:Hide() if self.shown then self.shown = false Run("OnHide") end end
    function f:SetShown(on) if on then self:Show() else self:Hide() end end
    function f:HookScript(script, fn) self.hooks[script] = self.hooks[script] or {} table.insert(self.hooks[script], fn) end
    function f:SetScript(script, fn) self.scripts[script] = fn end
    function f:RegisterEvent(event) self.events[event] = true end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

local function MakeBars()
    local power, mana = Frame("FlareUI_Resource_power"), Frame("FlareUI_Resource_mana")
    mana.shown = false
    return power, mana
end

local function boot(options)
    options = options or {}
    frames, editing, callbacks, printed = {}, false, {}, {}
    _G.FlareUI_Resource_power, _G.FlareUI_Resource_mana = nil, nil
    _G.FlareUIPlusDB, _G.SlashCmdList = options.saved, {}
    _G.print = function(message) printed[#printed + 1] = message end
    _G.CreateFrame = function() return Frame() end
    local lib = { IsInEditMode = function() return editing end,
        RegisterCallback = function(_, event, fn) callbacks[event] = fn end }
    _G.LibStub = function() return lib end
    local power, mana
    if not options.noBars then power, mana = MakeBars() end
    local ns = {}
    assert(loadfile("Core.lua"))("FlareUIPlus", ns)
    assert(loadfile("Modules/ManaOnly.lua"))("FlareUIPlus", ns)
    fire("ADDON_LOADED", "FlareUIPlus")
    fire("PLAYER_LOGIN")
    return power, mana
end

-- FlareUI's own pass: the Power Bar is always to show, the mana only in a form; power first (BAR_ORDER)
local function pass(power, mana, form) power:SetShown(true) mana:SetShown(form) end

do  -- in and out of a form, more than once, with FlareUI asking for the Power Bar all the while
    local power, mana = boot()
    assert(power:IsShown() and not mana:IsShown(), "caster form: untouched")
    for _ = 1, 3 do
        pass(power, mana, true)
        assert(mana:IsShown() and not power:IsShown(), "in a form only the mana")
        pass(power, mana, true)
        assert(not power:IsShown(), "FlareUI showing it again doesn't bring it back")
        pass(power, mana, false)
        assert(power:IsShown() and not mana:IsShown(), "caster form: the Power Bar is back")
    end
    -- the mana gone with no pass over the Power Bar
    pass(power, mana, true)
    mana:Hide()
    assert(power:IsShown())
end

do  -- a Power Bar FlareUI keeps hidden is not shown by us
    local power, mana = boot()
    power:Hide()
    mana:Show()
    mana:Hide()
    assert(not power:IsShown())
end

do  -- Edit Mode shows both, and leaving it in a form hides the Power Bar again
    local power, mana = boot()
    pass(power, mana, true)
    editing = true
    pass(power, mana, true)
    callbacks.enter()
    assert(power:IsShown() and mana:IsShown(), "both to place")
    editing = false
    pass(power, mana, true)
    callbacks.exit()
    assert(mana:IsShown() and not power:IsShown(), "and back to the mana")
end

do  -- the command, at once and saved
    local power, mana = boot()
    pass(power, mana, true)
    SlashCmdList.FLAREUIPLUS("mana off")
    assert(power:IsShown() and _G.FlareUIPlusDB.manaOnly.enabled == false)
    pass(power, mana, true)
    assert(power:IsShown(), "off: both, as FlareUI has them")
    SlashCmdList.FLAREUIPLUS("mana on")
    assert(not power:IsShown() and _G.FlareUIPlusDB.manaOnly.enabled == true)
    power, mana = boot({ saved = { manaOnly = { enabled = false } } })
    pass(power, mana, true)
    assert(power:IsShown(), "off stays off")
end

do  -- no FlareUI bars: no error; bars made after us are found as the world loads, and hooked once
    boot({ noBars = true })
    fire("PLAYER_ENTERING_WORLD")
    SlashCmdList.FLAREUIPLUS("mana on")
    local power, mana = MakeBars()
    mana.shown = true
    fire("PLAYER_ENTERING_WORLD")
    fire("PLAYER_ENTERING_WORLD")
    assert(not power:IsShown() and #mana.hooks.OnHide == 1)
end

realPrint("PASS: mana only hides FlareUI's Power Bar while Druid Mana shows, and gives it back")
