local _, ns = ...

--------------------------------------------------
-- PLAYER MIRROR
-- Mirror Bars (and Mirror Portrait) on FlareUI's Player frame. FlareUI draws any frame mirrored whose saved
-- settings say so, but only offers the switch on other frames: this adds it to the Player frame's Edit Mode
-- dialog. The choice is FlareUI's own (its profile, units.player.mirror), so it follows its profiles and
-- stays as it is without this addon.
-- FlareUI has no public API for this: it goes through its global table (FlareUI.UnitFrames, FlareUI.db) and
-- does nothing where a part is missing. FlareUI's tools/tests/unitframes-player-mirror.lua checks those parts.
--------------------------------------------------
local PM = {}
ns:RegisterModule("mirror", PM)

local added = false

-- the Player frame, its saved settings and FlareUI's unit frames; nil while (or where) there are none
local function Parts()
    local flare = _G.FlareUI
    local UF = type(flare) == "table" and flare.UnitFrames
    if not (UF and UF.GetUnitButton and UF.Redraw) then return end
    local profile = flare.db and flare.db.profile
    local units = profile and profile.unitframes and profile.unitframes.units
    local frame = UF:GetUnitButton("player")
    if frame and units and units.player then return frame, units.player, UF end
end

local function Set(key, value)
    local frame, saved, UF = Parts()
    if not frame then return end
    saved[key] = value
    UF.Redraw(frame)
    if UF.AttachPlayerExtras then UF.AttachPlayerExtras() end
end

local function Rows(LEM)
    local L = _G.FlareUI.L
    local checkbox = LEM.SettingType.Checkbox
    return {
        { name = L["Mirror Bars"], kind = checkbox, default = false,
            desc = L["The bars fill from the other side and their texts swap sides, so the frame faces the other way."],
            get = function() local _, saved = Parts() return saved and saved.mirror or false end,
            set = function(_, value) Set("mirror", value and true or false) end },
        -- as FlareUI's: on unless saved as false, and only where a mirrored frame shows a portrait
        { name = L["Mirror Portrait"], kind = checkbox, default = true,
            desc = L["Turns the portrait to face the bars. Off: it faces the way the game draws it."],
            get = function() local _, saved = Parts() return not (saved and saved.mirrorPortrait == false) end,
            set = function(_, value)
                if value then Set("mirrorPortrait", nil) else Set("mirrorPortrait", false) end
            end,
            hidden = function()
                local frame, saved, UF = Parts()
                return not (frame and UF.LayoutMirrored and UF.LayoutMirrored(frame)
                    and saved.portrait and saved.portrait ~= "none")
            end },
    }
end

-- The rows join the dialog when it is first opened. False until FlareUI has registered its frame.
local function Attach()
    if added then return end
    local frame = Parts()
    local LEM = frame and LibStub and LibStub("FlareEditMode", true)
    if not (LEM and LEM.ExtendFrameSettings) then return end
    added = LEM:ExtendFrameSettings(frame, function() return Rows(LEM) end) and true or false
end

function PM:Init()
    Attach()
    -- (again as the world loads, should FlareUI's frames come after us)
    local listener = CreateFrame("Frame")
    listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    listener:SetScript("OnEvent", Attach)
end

-- /fup mirror on | off
function PM:Slash(args)
    local frame, saved = Parts()
    if not frame then ns.Print("FlareUI's Player frame is not on") return end
    if args == "on" or args == "off" then
        -- (the Player frame is protected: it can't be laid out again in a fight)
        if InCombatLockdown() then ns.Print("not in combat: try again after the fight") return end
        Set("mirror", args == "on")
    end
    ns.Print("/fup mirror on | off   (now " .. (saved.mirror and "on" or "off") .. "; also in Edit Mode, Player frame)")
end
