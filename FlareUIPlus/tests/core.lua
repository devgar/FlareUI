-- Run from the addon's folder:  luajit tests/core.lua
-- Core.lua alone: saved variables, /fup, and no write to a global of the game's.
local realPrint = print
local printed, listener = {}, nil
_G.print = function(message) printed[#printed + 1] = message end
_G.CreateFrame = function()
    listener = { RegisterEvent = function() end, SetScript = function(self, _, fn) self.fn = fn end }
    return listener
end

local function boot(saved)
    _G.FlareUIPlusDB, _G.SlashCmdList = saved, {}
    local ns = {}
    assert(loadfile("Core.lua"))("FlareUIPlus", ns)
    listener.fn(listener, "ADDON_LOADED", "FlareUIPlus")
    return ns
end

do  -- what the user set stays, a key this version doesn't know too (the removed target portrait's); the rest is filled in
    boot({ rangeBar = { gap = 7 }, targetPortrait = { size = 90 } })
    local db = _G.FlareUIPlusDB
    assert(db.rangeBar.gap == 7 and db.rangeBar.height == 8 and db.manaOnly.enabled == true)
    assert(db.targetPortrait.size == 90, "unknown keys are left alone")
    boot(nil)
    assert(_G.FlareUIPlusDB.targetPortrait == nil, "and not made anew")
end

do  -- /fup: a module gets the rest of the line; anything else says where to look
    local ns, got = boot(), nil
    ns:RegisterModule("thing", { Slash = function(_, rest) got = rest end })
    SlashCmdList.FLAREUIPLUS("  thing size 72 ")
    assert(got == "size 72")
    SlashCmdList.FLAREUIPLUS("nonsense")
    assert(printed[#printed]:find("/fup mana", 1, true) and printed[#printed]:find("/frz", 1, true))
end

-- No write to a global of the game's: assigning SlashCmdList (even "SlashCmdList = SlashCmdList or {}", the
-- same table) taints it, and the secure macros that read it (/tm, /target) are then blocked and blamed on
-- this addon (ADDON_ACTION_FORBIDDEN with Polestar's mark buttons)
do
    boot()
    local GAME = { SlashCmdList = true, UIParent = true, CreateFrame = true, LibStub = true, print = true }
    local written, env = {}, {}
    -- every global write (through _G too) is seen on its way to the real one
    setmetatable(env, {
        __index = function(_, key) if key == "_G" then return env end return _G[key] end,
        __newindex = function(_, key, value) written[key] = true; _G[key] = value end,
    })
    local slash = _G.SlashCmdList
    local chunk = assert(loadfile("Core.lua"))
    setfenv(chunk, env)
    chunk("FlareUIPlus", {})
    assert(written.SLASH_FLAREUIPLUS1, "the writes are being seen")
    for key in pairs(written) do assert(not GAME[key], "Core.lua assigns the game's global " .. key) end
    assert(_G.SlashCmdList == slash and type(slash.FLAREUIPLUS) == "function", "/fup is a key of its own")
end

realPrint("PASS: core fills in saved variables, routes /fup and writes no global of the game's")
