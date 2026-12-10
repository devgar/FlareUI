-- Run from the addon's folder:  luajit tests/targetportrait.lua
-- Stubs just enough of the client to load Core.lua and the module and drive them with events.

local realPrint = print
local function near(a, b) return math.abs(a - b) < 0.001 end

--------------------------------------------------
-- The client, as little of it as the addon touches
--------------------------------------------------
local world
local allFrames
local printed

local function widget(kind, parent)
    local w = { kind = kind, parent = parent, shown = true, points = {}, scripts = {}, events = {}, masks = {},
                texcoord = { 0, 1, 0, 1 }, level = parent and parent.level or 0 }
    local methods = {}
    function methods:SetSize(width, height) self.width, self.height = width, height end
    function methods:GetWidth() return self.width end
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:ClearAllPoints() self.points = {} end
    function methods:SetAllPoints() self.allPoints = true end
    function methods:Show() self.shown = true end
    function methods:Hide() self.shown = false end
    function methods:SetShown(value) self.shown = value and true or false end
    function methods:IsShown() return self.shown end
    function methods:IsVisible() return self.shown end
    function methods:SetScript(name, fn) self.scripts[name] = fn end
    function methods:GetScript(name) return self.scripts[name] end
    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:GetParent() return self.parent end
    function methods:SetFrameLevel(level) self.level = level end
    function methods:GetFrameLevel() return self.level end
    function methods:CreateTexture() return widget("Texture", self) end
    function methods:CreateMaskTexture() return widget("MaskTexture", self) end
    function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function methods:SetTexture(path) self.texture = path end
    function methods:SetVertexColor(r, g, b, a) self.vertex = { r, g, b, a } end
    function methods:SetTexCoord(...) self.texcoord = { ... } end
    function methods:GetTexCoord() return unpack(self.texcoord) end
    function methods:AddMaskTexture(mask) self.masks[mask] = true end
    function methods:RemoveMaskTexture(mask) self.masks[mask] = nil end
    function methods:IsMasked() return next(self.masks) ~= nil end
    -- the rest of the widget API (CamelCase methods) does nothing here; a field nobody set stays nil,
    -- as in the client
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

-- an Edit Mode library that records what the addon asks of it
local function newLibrary()
    local lib = { frames = {}, settings = {}, callbacks = {} }
    lib.SettingType = { Slider = "slider", Dropdown = "dropdown", Checkbox = "checkbox" }
    function lib:AddFrame(frame, onMoved, default, name) self.frames[frame] = { onMoved = onMoved, default = default, name = name } end
    function lib:AddFrameSettings(frame, rows) self.settings[frame] = rows end
    function lib:RegisterCallback(event, fn) self.callbacks[event] = fn end
    function lib:GetActiveLayoutName() return world.layout end
    return lib
end

local function boot(options)
    options = options or {}
    allFrames, printed = {}, {}
    world = { class = "ROGUE", powerType = 3, hasTarget = true, hostile = true, combo = 3, maxCombo = 5,
              secret = {}, time = 100, layout = "Modern", portraits = {} }
    if not options.noLibrary then world.lib = newLibrary() end
    _G.FlareUIPlusDB = options.saved
    _G.SlashCmdList, _G.SLASH_FLAREUIPLUS1 = {}, nil
    _G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    _G.UIParent = widget("Frame")
    _G.CreateFrame = function(kind, name, parent)
        local w = widget(kind, parent)
        allFrames[#allFrames + 1] = w
        if name then _G[name] = w end
        return w
    end
    _G.Enum = { PowerType = { Energy = 3, ComboPoints = 4 } }
    _G.GetTime = function() return world.time end
    -- a value marked secret can't be read by the addon
    _G.canaccessvalue = function(value) return not world.secret[value == nil and "nil" or tostring(value)] end
    _G.UnitExists = function(unit) if unit == "target" then return world.hasTarget end return true end
    _G.UnitClass = function() return "Name", world.class, 4 end
    _G.UnitPowerType = function() return world.powerType end
    _G.UnitPowerMax = function() return world.maxCombo end
    _G.UnitCanAttack = function() return world.hostile end
    _G.GetComboPoints = function() return world.combo end
    _G.SetPortraitTexture = function(texture, unit, unmasked)
        world.portraits[#world.portraits + 1] = { texture = texture, unit = unit, unmasked = unmasked }
    end
    _G.LibStub = world.lib and function(name) if name == "FlareEditMode" then return world.lib end end or nil

    local ns = {}
    assert(loadfile("Core.lua"))("FlareUIPlus", ns)
    assert(loadfile("Modules/TargetPortrait.lua"))("FlareUIPlus", ns)
    fire("ADDON_LOADED", "FlareUIPlus")
    fire("PLAYER_LOGIN")
    return ns, _G.FlareUIPlus_TargetPortrait
end

--------------------------------------------------
-- 1. Saved variables and start
--------------------------------------------------
do
    local ns, holder = boot({ saved = { targetPortrait = { size = 90, extra = "kept" } } })
    local db = _G.FlareUIPlusDB.targetPortrait
    assert(db.size == 90 and db.extra == "kept", "what the user set stays")
    assert(db.shape == "round" and db.combo == true and db.enabled == true and db.flip == false, "the rest is filled in")
    assert(holder and holder:IsShown(), "target: shown")
    assert(holder.width == 90 and holder.height == 90)
    assert(holder.masked, "round: masked")
end

--------------------------------------------------
-- 2. Shown while there is a target; the picture is the target's
--------------------------------------------------
do
    local ns, holder = boot()
    assert(holder:IsShown())
    local last = world.portraits[#world.portraits]
    assert(last and last.unit == "target" and last.unmasked == true and last.texture == holder.Tex)

    world.hasTarget = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not holder:IsShown(), "no target: hidden")

    world.hasTarget = true
    fire("PLAYER_TARGET_CHANGED")
    assert(holder:IsShown())

    local before = #world.portraits
    fire("UNIT_PORTRAIT_UPDATE", "target")
    fire("UNIT_MODEL_CHANGED", "target")
    assert(#world.portraits == before + 2, "a portrait change repaints")
    fire("UNIT_PORTRAIT_UPDATE", "player")
    assert(#world.portraits == before + 2, "another unit's doesn't")

    local db = _G.FlareUIPlusDB.targetPortrait
    db.enabled = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not holder:IsShown(), "switched off")
end

--------------------------------------------------
-- 3. Flip keeps the turn, as FlareUI does
--------------------------------------------------
do
    local ns, holder = boot()
    local db = _G.FlareUIPlusDB.targetPortrait
    assert(holder.Tex.texcoord[1] == 0, "not turned")
    db.flip = true
    fire("PLAYER_TARGET_CHANGED")
    assert(holder.Tex.texcoord[1] == 1 and holder.scripts.OnUpdate, "turned, and held a second")
    holder.Tex:SetTexCoord(0, 1, 0, 1)   -- Blizzard's render resets it
    holder.scripts.OnUpdate(holder)
    assert(holder.Tex.texcoord[1] == 1, "put back")
    world.time = world.time + 2
    holder.scripts.OnUpdate(holder)
    assert(holder.scripts.OnUpdate == nil, "and let go after a second")
end

--------------------------------------------------
-- 4. Combo points: rogues, druids in cat form, an attackable target
--------------------------------------------------
do
    local ns, holder = boot()
    local TP = ns.modules.portrait
    local function pips()
        local shown, filled = 0, 0
        for _, texture in ipairs(TP.debugPips()) do
            if texture.shown then
                shown = shown + 1
                if texture.vertex[1] == 1 then filled = filled + 1 end
            end
        end
        return shown, filled
    end
    local shown, filled = pips()
    assert(shown == 5 and filled == 3, "rogue, 3 of 5: " .. shown .. "/" .. filled)

    world.combo = 5
    fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    assert(select(2, pips()) == 5, "a point gained")
    world.combo = 1
    fire("UNIT_POWER_FREQUENT", "player", "ENERGY")
    assert(select(2, pips()) == 5, "another power's change is ignored")
    fire("UNIT_POWER_FREQUENT", "party1", "COMBO_POINTS")
    assert(select(2, pips()) == 5, "another unit's too")
    fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    assert(select(2, pips()) == 1)

    world.maxCombo = 7
    fire("UNIT_MAXPOWER", "player")
    assert(pips() == 7, "a talent for more points")

    world.hostile = false
    fire("PLAYER_TARGET_CHANGED")
    assert(pips() == 0, "a friendly target: none")
    world.hostile = true

    world.class = "MAGE"
    fire("PLAYER_TARGET_CHANGED")
    assert(pips() == 0, "other classes: none")

    world.class = "DRUID"
    world.powerType = 0   -- mana: caster form
    fire("UNIT_DISPLAYPOWER", "player")
    assert(pips() == 0, "druid out of cat form: none")
    world.powerType = 3
    fire("UPDATE_SHAPESHIFT_FORM")
    assert(pips() == 7, "druid in cat form")

    world.class = "ROGUE"
    _G.FlareUIPlusDB.targetPortrait.combo = false
    fire("PLAYER_TARGET_CHANGED")
    assert(pips() == 0, "switched off")
    _G.FlareUIPlusDB.targetPortrait.combo = true

    world.hasTarget = false
    fire("PLAYER_TARGET_CHANGED")
    assert(pips() == 0, "no target: none")
end

--------------------------------------------------
-- 5. Secret values never reach a comparison
--------------------------------------------------
do
    local ns, holder = boot()
    local TP = ns.modules.portrait
    world.secret["ROGUE"] = true
    fire("PLAYER_TARGET_CHANGED")
    local shown = 0
    for _, texture in ipairs(TP.debugPips()) do if texture.shown then shown = shown + 1 end end
    assert(shown == 0, "a class the client hides: no points, no error")
    world.secret["ROGUE"] = nil

    world.secret["true"] = true   -- the target's existence is hidden
    fire("PLAYER_TARGET_CHANGED")
    assert(not holder:IsShown(), "target unreadable: hidden, no error")
end

--------------------------------------------------
-- 6. Points: an arc under a round portrait, a row under a square one
--------------------------------------------------
do
    local ns = boot()
    local TP = ns.modules.portrait
    local pip = TP.PipSize(64)
    assert(pip == 7)
    local xs, ys = {}, {}
    for i = 1, 5 do xs[i], ys[i] = TP.PipPosition(i, 5, 64, "round", pip) end
    assert(near(xs[3], 0) and ys[3] < -(32 + pip / 2), "the middle one straight under")
    assert(near(xs[1], -xs[5]) and near(ys[1], ys[5]), "symmetrical")
    assert(xs[1] < xs[2] and xs[2] < xs[3] and xs[3] < xs[4] and xs[4] < xs[5], "left to right")
    assert(ys[1] > ys[3], "the ends rise up the sides")
    -- ten points never wrap round the portrait
    local x1 = TP.PipPosition(1, 10, 64, "round", pip)
    local x10 = TP.PipPosition(10, 10, 64, "round", pip)
    assert(near(x1, -x10) and math.abs(x1) < 64)
    local rx = {}
    for i = 1, 5 do local x, y = TP.PipPosition(i, 5, 64, "square", pip); rx[i] = x; assert(y < -32) end
    assert(near(rx[3], 0) and near(rx[2] - rx[1], pip + 2) and near(rx[1], -rx[5]))
end

--------------------------------------------------
-- 7. Shape and size
--------------------------------------------------
do
    local ns, holder = boot()
    SlashCmdList.FLAREUIPLUS("portrait shape square")
    assert(_G.FlareUIPlusDB.targetPortrait.shape == "square" and not holder.masked and not holder.Tex:IsMasked())
    SlashCmdList.FLAREUIPLUS("portrait shape round")
    assert(holder.masked and holder.Tex:IsMasked() and holder.bg:IsMasked())
    SlashCmdList.FLAREUIPLUS("portrait shape banana")
    assert(_G.FlareUIPlusDB.targetPortrait.shape == "round", "an unknown shape is refused")
    SlashCmdList.FLAREUIPLUS("portrait size 96")
    assert(holder.width == 96 and _G.FlareUIPlusDB.targetPortrait.size == 96)
    SlashCmdList.FLAREUIPLUS("portrait size 999")
    assert(holder.width == 160, "capped")
    SlashCmdList.FLAREUIPLUS("portrait size 1")
    assert(holder.width == 32, "and floored")
end

--------------------------------------------------
-- 8. Edit Mode: one position per layout, rows for what you can change, a preview
--------------------------------------------------
do
    local ns, holder = boot()
    local lib = world.lib
    local entry = assert(lib.frames[holder], "registered")
    assert(entry.default.point == "CENTER")
    local rows = assert(lib.settings[holder])
    local byName = {}
    for _, row in ipairs(rows) do byName[row.name] = row end
    assert(byName["Size"] and byName["Shape"] and byName["Combo Points"] and byName["Flip Portrait"])
    assert(byName["Size"].kind == "slider" and byName["Shape"].kind == "dropdown" and byName["Combo Points"].kind == "checkbox")

    byName["Size"].set("Modern", 80)
    assert(holder.width == 80 and byName["Size"].get() == 80)
    byName["Shape"].set("Modern", "square")
    assert(byName["Shape"].get() == "square" and not holder.masked)
    byName["Combo Points"].set("Modern", false)
    assert(_G.FlareUIPlusDB.targetPortrait.combo == false)
    byName["Flip Portrait"].set("Modern", true)
    assert(_G.FlareUIPlusDB.targetPortrait.flip == true)

    -- moved in one layout, another keeps its own
    entry.onMoved(holder, "Modern", "TOPLEFT", 100.4, -50.6)
    entry.onMoved(holder, "Classic", "CENTER", 5, 6)
    local saved = _G.FlareUIPlusDB.targetPortrait.positions
    assert(saved.Modern.point == "TOPLEFT" and saved.Modern.x == 100 and saved.Modern.y == -51)
    assert(saved.Classic.x == 5)
    lib.callbacks.layout("Modern")
    local p = holder.points[#holder.points]
    assert(p[1] == "TOPLEFT" and p[4] == 100 and p[5] == -51, "the layout's own spot")
    lib.callbacks.layout("Classic")
    p = holder.points[#holder.points]
    assert(p[1] == "CENTER" and p[4] == 5)
    lib.callbacks.layout("Brand new")
    p = holder.points[#holder.points]
    assert(p[1] == "CENTER" and p[4] == 0 and p[5] == -140, "a layout never moved: the default")

    -- the preview: always there, with you in it and some points
    world.hasTarget = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not holder:IsShown())
    _G.FlareUIPlusDB.targetPortrait.combo = true
    lib.callbacks.enter()
    assert(holder:IsShown() and world.portraits[#world.portraits].unit == "player", "preview: you")
    local shown = 0
    for _, texture in ipairs(ns.modules.portrait.debugPips()) do if texture.shown then shown = shown + 1 end end
    assert(shown == 5, "preview points")
    lib.callbacks.exit()
    assert(not holder:IsShown(), "and gone again")
end

--------------------------------------------------
-- 9. Without FlareUI: no error, and a position by command
--------------------------------------------------
do
    local ns, holder = boot({ noLibrary = true })
    assert(holder and holder:IsShown())
    SlashCmdList.FLAREUIPLUS("portrait pos -200 40")
    local p = holder.points[#holder.points]
    assert(p[1] == "CENTER" and p[4] == -200 and p[5] == 40)
    assert(_G.FlareUIPlusDB.targetPortrait.positions.default.x == -200)
    SlashCmdList.FLAREUIPLUS("portrait help")
    assert(printed[#printed]:find("size N"), "help")
    SlashCmdList.FLAREUIPLUS("nonsense")
    assert(printed[#printed]:find("/fup portrait"), "unknown module: where to look")
end

--------------------------------------------------
-- 10. No write to a global of the game's: assigning SlashCmdList (even "SlashCmdList = SlashCmdList or
-- {}", the same table) taints it, and the secure macros that read it (/tm, /target) are then blocked
-- and blamed on this addon (ADDON_ACTION_FORBIDDEN with Polestar's mark buttons)
--------------------------------------------------
do
    boot()
    local GAME = { SlashCmdList = true, UIParent = true, CreateFrame = true, LibStub = true, print = true }
    local written = {}
    -- Core.lua loaded again, with every global write (through _G too) seen on the way to the real one
    local env = {}
    setmetatable(env, {
        __index = function(_, key) if key == "_G" then return env end return _G[key] end,
        __newindex = function(_, key, value) written[key] = true; _G[key] = value end,
    })
    local slash = _G.SlashCmdList
    local chunk = assert(loadfile("Core.lua"))
    setfenv(chunk, env)
    chunk("FlareUIPlus", {})
    for key in pairs(written) do
        assert(not GAME[key], "Core.lua assigns the game's global " .. key)
    end
    assert(_G.SlashCmdList == slash and type(slash.FLAREUIPLUS) == "function", "/fup is a key of its own in the game's table")
end

realPrint("PASS: target portrait loads, follows the target, draws combo points, survives secret values and Edit Mode")
