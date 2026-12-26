local _, ns = ...

--------------------------------------------------
-- MANA ONLY
-- While FlareUI's Druid Mana bar is up (Bear and Cat Form), its Power Bar (rage, energy) is hidden: only the
-- mana shows. Back in caster form the Power Bar returns. FlareUI shows and hides both bars itself; this only
-- follows them: whenever one of the two changes, the Power Bar is put right in the same frame.
-- In Edit Mode both show, so both can be placed.
--------------------------------------------------
local MO = {}
ns:RegisterModule("mana", MO)

local power, mana, LEM
local hiding = false       -- the Power Bar is down because of us
local working = false      -- our own Show and Hide run the hooks too

local function Db() return ns.db and ns.db.manaOnly end

local function Editing()
    return LEM and LEM.IsInEditMode and LEM:IsInEditMode() or false
end

local function Sync()
    if working or not (power and mana) then return end
    working = true
    -- IsShown, not IsVisible: with the whole interface hidden (Alt+Z) nothing changes
    if Db().enabled and mana:IsShown() and not Editing() then
        if power:IsShown() then
            power:Hide()
            hiding = true
        end
    elseif hiding then
        -- only a bar we hid comes back: one FlareUI keeps hidden stays so
        hiding = false
        power:Show()
    end
    working = false
end

-- FlareUI makes its bars at login; nil when its resource bars (or one of these two) are off
local function Attach()
    if power or not Db() then return end
    local p, m = _G.FlareUI_Resource_power, _G.FlareUI_Resource_mana
    if not (p and m) then return end
    power, mana = p, m
    LEM = LibStub and LibStub("FlareEditMode", true)
    power:HookScript("OnShow", Sync)
    mana:HookScript("OnShow", Sync)
    mana:HookScript("OnHide", Sync)
    if LEM then
        LEM:RegisterCallback("enter", Sync)
        LEM:RegisterCallback("exit", Sync)
    end
    Sync()
end

function MO:Init()
    Attach()
    -- (again as the world loads, should FlareUI's bars come after us)
    local listener = CreateFrame("Frame")
    listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    listener:SetScript("OnEvent", Attach)
end

-- /fup mana on | off
function MO:Slash(args)
    local db = Db()
    if not db then ns.Print("not ready yet") return end
    if args == "on" or args == "off" then
        db.enabled = args == "on"
        Sync()
    end
    ns.Print("/fup mana on | off   (now " .. (db.enabled and "on" or "off") .. ": FlareUI's Power Bar "
        .. (db.enabled and "hides" or "stays") .. " while its Druid Mana bar shows)")
end
