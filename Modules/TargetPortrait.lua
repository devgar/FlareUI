local _, ns = ...

--------------------------------------------------
-- TARGET PORTRAIT
-- A frame of its own with only the target's portrait and, for rogues and druids in cat form, the
-- combo points round it. No health bar: put it anywhere. Shown while you have a target.
-- Placed with FlareUI's Edit Mode when FlareUI is there; /fup portrait pos X Y otherwise.
--------------------------------------------------
local TP = {}
ns:RegisterModule("portrait", TP)

local canaccess = ns.canaccess
local floor, min, max = math.floor, math.min, math.max

local MAX_PIPS = 10            -- as FlareUI's strip
local FALLBACK_MAX = 5         -- when the client won't say
local PREVIEW_POINTS = 3       -- Edit Mode and /fup portrait preview
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local DEFAULT_POSITION = { point = "CENTER", x = 0, y = -140 }
local PIP_FILLED = { 1, 0.85, 0.2, 1 }
local PIP_EMPTY = { 0, 0, 0, 0.6 }
local ARC_STEP = 24            -- degrees between points on a round portrait
local ARC_SPAN = 160           -- ... and the most the whole arc may cover

local holder, LEM
local pips = {}
local previewing = false

local function Db() return ns.db and ns.db.targetPortrait end

--------------------------------------------------
-- 1. POSITION (one per Edit Mode layout)
--------------------------------------------------
local function LayoutName(layoutName)
    return layoutName or (LEM and LEM.GetActiveLayoutName and LEM:GetActiveLayoutName()) or "default"
end

local function ApplyPosition(layoutName)
    local db = Db()
    if not (db and holder) then return end
    local pos = db.positions[LayoutName(layoutName)] or DEFAULT_POSITION
    holder:ClearAllPoints()
    holder:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 0)
end

local function SavePosition(layoutName, point, x, y)
    local db = Db()
    if not db then return end
    db.positions[LayoutName(layoutName)] = { point = point, x = floor(x + 0.5), y = floor(y + 0.5) }
end

--------------------------------------------------
-- 2. COMBO POINTS
--------------------------------------------------
-- How many points are up and how many there can be, or nil when none are to be shown: rogues, and
-- druids in cat form, with an attackable target.
local function ComboState()
    local _, class = UnitClass("player")
    if not (canaccess(class) and (class == "ROGUE" or class == "DRUID")) then return nil end
    if class == "DRUID" then
        local powerType = UnitPowerType("player")
        if not (canaccess(powerType) and powerType == Enum.PowerType.Energy) then return nil end
    end
    local exists = UnitExists("target")
    if not (canaccess(exists) and exists) then return nil end
    local hostile = UnitCanAttack("player", "target")
    if not (canaccess(hostile) and hostile) then return nil end
    local total = UnitPowerMax("player", Enum.PowerType.ComboPoints)
    if not (canaccess(total) and total and total >= 1) then total = FALLBACK_MAX end
    local count = GetComboPoints("player", "target")
    if not (canaccess(count) and count) then count = 0 end
    return count, min(total, MAX_PIPS)
end

function TP.PipSize(size) return max(6, floor(size / 9)) end

-- Where point i of n goes, from the portrait's centre: an arc under a round portrait, a row under a
-- square one. Left to right: the points are yours, whichever way the portrait faces.
function TP.PipPosition(i, n, size, shape, pip)
    local mid = (n + 1) / 2
    if shape == "round" then
        local radius = size / 2 + pip / 2 + 2
        local step = min(ARC_STEP, ARC_SPAN / max(n - 1, 1))
        local angle = math.rad(270 + (i - mid) * step)   -- 270: straight down
        return radius * math.cos(angle), radius * math.sin(angle)
    end
    return (i - mid) * (pip + 2), -(size / 2 + pip / 2 + 3)
end

local function GetPip(i)
    local pip = pips[i]
    if not pip then
        pip = holder.Pips:CreateTexture(nil, "OVERLAY")
        pip:SetTexture(WHITE)
        -- round points: the same mask as the portrait's
        pip.Mask = holder.Pips:CreateMaskTexture()
        pip.Mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        pip.Mask:SetAllPoints(pip)
        pip:AddMaskTexture(pip.Mask)
        pips[i] = pip
    end
    return pip
end

local function UpdateCombo()
    if not holder then return end
    local db = Db()
    local count, total
    if previewing then
        count, total = PREVIEW_POINTS, FALLBACK_MAX
    elseif db and db.combo then
        count, total = ComboState()
    end
    if not total then
        for _, pip in ipairs(pips) do pip:Hide() end
        holder.pipKey = nil
        return
    end
    -- laid out again only when something that moves them changed; a point gained is a colour
    local key = total .. ":" .. db.size .. ":" .. db.shape
    local size = TP.PipSize(db.size)
    for i = 1, total do
        local pip = GetPip(i)
        if holder.pipKey ~= key then
            local x, y = TP.PipPosition(i, total, db.size, db.shape, size)
            pip:ClearAllPoints()
            pip:SetPoint("CENTER", holder, "CENTER", x, y)
            pip:SetSize(size, size)
        end
        local c = i <= count and PIP_FILLED or PIP_EMPTY
        pip:SetVertexColor(c[1], c[2], c[3], c[4])
        pip:Show()
    end
    for i = total + 1, #pips do pips[i]:Hide() end
    holder.pipKey = key
end

--------------------------------------------------
-- 3. PORTRAIT
--------------------------------------------------
-- Blizzard's render can reset the coordinates just after SetPortraitTexture (FlareUI holds a flip
-- the same way): the turn is kept for a second
local function KeepFlipped(self)
    if self.Tex:GetTexCoord() ~= 1 then self.Tex:SetTexCoord(1, 0, 0, 1) end
    if GetTime() > self.flipUntil then self:SetScript("OnUpdate", nil) end
end

local function UpdatePortrait()
    if not (holder and holder:IsShown()) then return end
    local db = Db()
    local unit = previewing and "player" or "target"
    local exists = UnitExists(unit)
    if not (canaccess(exists) and exists) then return end
    -- the 2D picture, unmasked: the mask below makes it round when it is to be
    SetPortraitTexture(holder.Tex, unit, true)
    if db.flip then
        holder.Tex:SetTexCoord(1, 0, 0, 1)
        holder.flipUntil = GetTime() + 1
        holder:SetScript("OnUpdate", KeepFlipped)
    else
        holder:SetScript("OnUpdate", nil)
        holder.Tex:SetTexCoord(0, 1, 0, 1)
    end
end

local function UpdateVisibility()
    if not holder then return end
    local db = Db()
    local exists = UnitExists("target")
    local show = db and db.enabled and (previewing or (canaccess(exists) and exists)) or false
    holder:SetShown(show)
end

local function UpdateAll()
    UpdateVisibility()
    UpdatePortrait()
    UpdateCombo()
end

-- size and shape
local function ApplyLayout()
    local db = Db()
    if not (db and holder) then return end
    holder:SetSize(db.size, db.size)
    local round = db.shape == "round"
    if round and not holder.masked then
        holder.Tex:AddMaskTexture(holder.Mask)
        holder.bg:AddMaskTexture(holder.Mask)
        holder.masked = true
    elseif not round and holder.masked then
        holder.Tex:RemoveMaskTexture(holder.Mask)
        holder.bg:RemoveMaskTexture(holder.Mask)
        holder.masked = false
    end
    holder.pipKey = nil
    UpdateCombo()
end

--------------------------------------------------
-- 4. EVENTS
--------------------------------------------------
local function OnEvent(_, event, unit, powerType)
    if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
        UpdateAll()
    elseif event == "UNIT_PORTRAIT_UPDATE" or event == "UNIT_MODEL_CHANGED" then
        if unit == "target" then UpdatePortrait() end
    elseif event == "UNIT_POWER_FREQUENT" then
        -- only the combo points matter here
        if unit == "player" and not (canaccess(powerType) and powerType ~= "COMBO_POINTS") then UpdateCombo() end
    elseif event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
        if unit == "player" then UpdateCombo() end
    elseif event == "UPDATE_SHAPESHIFT_FORM" then
        UpdateCombo()
    end
end

local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD", "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED",
    "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UPDATE_SHAPESHIFT_FORM" }

--------------------------------------------------
-- 5. EDIT MODE (FlareUI's: its library is shared through LibStub)
--------------------------------------------------
local function EditRows()
    local T = LEM.SettingType
    return {
        { name = "Size", kind = T.Slider, default = 64, minValue = 32, maxValue = 160, valueStep = 2,
          get = function() return Db().size end,
          set = function(_, value) Db().size = value; ApplyLayout() end },
        { name = "Shape", kind = T.Dropdown, default = "round",
          values = { { text = "Round", value = "round", isRadio = true }, { text = "Square", value = "square", isRadio = true } },
          get = function() return Db().shape end,
          set = function(_, value) Db().shape = value; ApplyLayout() end },
        { name = "Combo Points", kind = T.Checkbox, default = true,
          get = function() return Db().combo end,
          set = function(_, value) Db().combo = value and true or false; UpdateCombo() end },
        { name = "Flip Portrait", kind = T.Checkbox, default = false,
          get = function() return Db().flip end,
          set = function(_, value) Db().flip = value and true or false; UpdatePortrait() end },
    }
end

local function SetupEditMode()
    LEM = LibStub and LibStub("FlareEditMode", true)
    if not LEM then return end
    LEM:AddFrame(holder, function(_, layoutName, point, x, y) SavePosition(layoutName, point, x, y) end,
        DEFAULT_POSITION, "FlareUI Plus Target Portrait")
    LEM:AddFrameSettings(holder, EditRows())
    LEM:RegisterCallback("layout", function(layoutName) ApplyPosition(layoutName) end)
    -- in Edit Mode the frame is always there, showing you
    LEM:RegisterCallback("enter", function() previewing = true; UpdateAll() end)
    LEM:RegisterCallback("exit", function() previewing = false; UpdateAll() end)
end

--------------------------------------------------
-- 6. SETUP
--------------------------------------------------
function TP:Init()
    if holder or not Db() then return end
    holder = CreateFrame("Frame", "FlareUIPlus_TargetPortrait", UIParent)
    holder:SetFrameStrata("MEDIUM")
    holder:SetClampedToScreen(true)
    holder.bg = holder:CreateTexture(nil, "BACKGROUND")
    holder.bg:SetAllPoints()
    holder.bg:SetColorTexture(0, 0, 0, 0.5)
    holder.Tex = holder:CreateTexture(nil, "ARTWORK")
    holder.Tex:SetAllPoints()
    holder.Mask = holder:CreateMaskTexture()
    holder.Mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    holder.Mask:SetAllPoints()
    holder.Pips = CreateFrame("Frame", nil, holder)
    holder.Pips:SetAllPoints()
    holder.Pips:SetFrameLevel(holder:GetFrameLevel() + 2)
    holder:Hide()

    local listener = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do listener:RegisterEvent(event) end
    listener:SetScript("OnEvent", OnEvent)

    ApplyPosition()
    SetupEditMode()
    ApplyLayout()
    UpdateAll()
end

--------------------------------------------------
-- 7. SLASH: /fup portrait ...
--------------------------------------------------
local HELP = "/fup portrait  on | off | size N | shape round|square | combo on|off | flip on|off | pos X Y | preview"

local function Toggle(word, current)
    if word == "on" then return true end
    if word == "off" then return false end
    return not current
end

function TP:Slash(args)
    local db = Db()
    if not (db and holder) then ns.Print("not ready yet") return end
    local command, a, b = args:match("^(%S*)%s*(%S*)%s*(%S*)")
    if command == "on" or command == "off" then
        db.enabled = command == "on"
        UpdateAll()
    elseif command == "size" and tonumber(a) then
        db.size = max(32, min(160, floor(tonumber(a))))
        ApplyLayout()
    elseif command == "shape" and (a == "round" or a == "square") then
        db.shape = a
        ApplyLayout()
    elseif command == "combo" then
        db.combo = Toggle(a, db.combo)
        UpdateCombo()
    elseif command == "flip" then
        db.flip = Toggle(a, db.flip)
        UpdatePortrait()
    elseif command == "pos" and tonumber(a) and tonumber(b) then
        SavePosition(nil, "CENTER", tonumber(a), tonumber(b))
        ApplyPosition()
    elseif command == "preview" then
        previewing = not previewing
        UpdateAll()
    else
        ns.Print(HELP)
    end
end

-- for the tests
function TP.debugPips() return pips end
