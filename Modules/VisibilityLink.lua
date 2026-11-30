local _, ns = ...
local L = ns.L

--------------------------------------------------
-- VISIBILITY LINK
-- Linked Group: pointing at either group of a pair shows both, and each keeps its own Visibility,
-- speeds and Faded Opacity. A group links to one other. The pair is held on one of the two
-- (groups[n].link) and read both ways, so it is never stored twice. Nothing here is Visibility.lua's:
-- it plugs in through Visibility.GroupRule, GroupMembers, PointerOver and LinkRow.
--------------------------------------------------
local Visibility = ns.Visibility
local LEM = LibStub("FlareEditMode")

local GROUPS = 5   -- fade groups 1-5

local function GetGroups()
    local db = ns.db and ns.db.profile and ns.db.profile.visibility
    return db and db.groups
end

-- Whether the pointer is on a member of a group with Mouseover ticked. The chat holds itself up with
-- its own rules (Chat.lua FadeHold) and Fake CM bars follow Fake CM's, so neither counts here.
local function Pointed(number)
    for _, data in ipairs(Visibility.GroupMembers("group" .. number) or {}) do
        if not (data.hold or data.fcm) and Visibility.PointerOver(data) then return true end
    end
    return false
end

-- one more reason to hold a group shown: the pointer on the group it is linked to
function Visibility.GroupRule(groupName)
    local number = tonumber(groupName:match("^group(%d+)$"))
    local groups = number and GetGroups()
    if not groups then return false end
    local own = groups[number]
    local other = type(own) == "table" and own.link
    if other and Pointed(other) then return true end
    for i = 1, GROUPS do
        local entry = groups[i]
        if i ~= number and type(entry) == "table" and entry.link == number and Pointed(i) then return true end
    end
    return false
end

local function Unlink(groups, number)
    for _, entry in pairs(groups) do
        if type(entry) == "table" and entry.link == number then entry.link = nil end
    end
    local own = groups[number]
    if type(own) == "table" then own.link = nil end
end

-- the group linked to an element's group (0: none), from either side of the pair
function Visibility:GetLinkedGroup(key)
    local groups, number = GetGroups(), self:GetGroup(key)
    if not (groups and number > 0) then return 0 end
    local own = groups[number]
    if type(own) == "table" and own.link then return own.link end
    for i, entry in pairs(groups) do
        if type(entry) == "table" and entry.link == number then return i end
    end
    return 0
end

-- other: a group's number, or 0 to unlink (a group can't link to itself). A new link replaces the old
-- one on both sides.
function Visibility:SetLinkedGroup(key, other)
    local groups, number = GetGroups(), self:GetGroup(key)
    if not (groups and number > 0 and groups[number]) then return end
    other = tonumber(other) or 0
    if other == number or not groups[other] then other = 0 end
    Unlink(groups, number)
    if other > 0 then
        Unlink(groups, other)
        groups[number].link = other
    end
    self:Refresh()
end

-- the Fading section's row (Visibility.lua puts it last): hidden while the element isn't in a fade group
local VALUES
function Visibility.LinkRow(key)
    if not VALUES then
        VALUES = {}
        for value = 0, GROUPS do
            VALUES[#VALUES + 1] = { text = value == 0 and L["None"] or tostring(value), value = value, isRadio = true }
        end
    end
    return {
        name = L["Linked Group"], kind = LEM.SettingType.Dropdown, default = 0, values = VALUES,
        get = function() return Visibility:GetLinkedGroup(key) end,
        set = function(_, value) Visibility:SetLinkedGroup(key, value) end,
        hidden = function() return Visibility:GetGroup(key) == 0 end,
        desc = L["Pointing at this group also shows the linked group, and the other way round. Each group keeps its own Visibility, Show Speed, Hide Speed and Faded Opacity."],
    }
end
