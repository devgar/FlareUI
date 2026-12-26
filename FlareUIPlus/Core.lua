local ADDON, ns = ...

--------------------------------------------------
-- CORE
-- Saved variables, a module list and one slash command. Every feature is a module (Modules/).
--------------------------------------------------
ns.name = ADDON
ns.modules = {}
ns.order = {}

-- "Secret values": a value the client won't let an addon read must not be compared or used.
-- FlareUI checks the same way; without the function everything is readable.
ns.canaccess = canaccessvalue or function() return true end

-- Saved defaults: what is missing is filled in, what the user set (and any key this version doesn't
-- know) is left as it is.
local DEFAULTS = {
    targetPortrait = {
        enabled = true,
        size = 64,
        shape = "round",   -- round | square
        combo = true,      -- rogues, and druids in cat form
        flip = false,      -- the picture turned the other way round
        positions = {},    -- Edit Mode layout name -> { point, x, y }
    },
    manaOnly = {
        enabled = true,    -- FlareUI's Power Bar hides while its Druid Mana bar shows
    },
    rangeBar = {
        enabled = true,
        anchor = "target", -- under FlareUI's target frame when there is one; "free": where you drag it
        locked = true,
        gap = 2,           -- space below the target frame, in pixels
        width = 200,       -- when not under the target frame
        height = 8,
        position = { point = "CENTER", x = 0, y = -190 },
        lead = 1.5,        -- seconds: warn early when the target would leave the zone this soon (0: off)
        hold = 0.25,       -- seconds a new state must last before it shows
        sound = false,
        flash = true,
        classes = {},      -- class -> { preset = name, zones = {...} }; no zones here: Fill would refill a removed one
        presets = {},      -- class -> { name -> zones }, saved with /frz save
    },
}

local function Fill(saved, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if type(saved[key]) ~= "table" then saved[key] = {} end
            Fill(saved[key], value)
        elseif saved[key] == nil then
            saved[key] = value
        end
    end
    return saved
end
ns.Fill = Fill

function ns.Print(message)
    print("|cff66ccffFlareUI Plus:|r " .. tostring(message))
end

function ns:RegisterModule(name, module)
    module.name = name
    self.modules[name] = module
    self.order[#self.order + 1] = module
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        _G.FlareUIPlusDB = Fill(_G.FlareUIPlusDB or {}, DEFAULTS)
        ns.db = _G.FlareUIPlusDB
    elseif event == "PLAYER_LOGIN" then
        for _, module in ipairs(ns.order) do
            if module.Init then module:Init() end
        end
    end
end)

-- /fup <module> <what>   e.g. /fup portrait size 72
_G.SLASH_FLAREUIPLUS1 = "/fup"
-- Only a key of our own in SlashCmdList: never assign the global itself (not even "SlashCmdList =
-- SlashCmdList or {}"). That write taints the variable, the secure macro code reads it to run /tm and
-- /target, and the game then blocks those protected calls and blames this addon (ADDON_ACTION_FORBIDDEN,
-- seen with Polestar's mark buttons).
SlashCmdList["FLAREUIPLUS"] = function(message)
    local name, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local module = ns.modules[name or ""]
    if module and module.Slash then
        module:Slash(rest or "")
        return
    end
    ns.Print("/fup portrait ...   (/fup portrait help)   |   /fup mana on | off")
end
