local _, addon = ...
if addon.disabled then return end
local Colors = {}
addon.NameplateColors = Colors

local Public = addon.Secret.IsPublic
local function Enabled()
    return LunaNameplatesDB and LunaNameplatesDB.enabled
end

-- No target-of-target guesses: a mob can target someone temporarily while a
-- tank still holds threat. Status 2/3 means that unit is actually tanking.
local function HasThreat(unit, enemy)
    if not UnitThreatSituation then return nil end
    local status = UnitThreatSituation(unit, enemy)
    if not Public(status) then return nil end
    return type(status) == "number" and status >= 2
end

-- The player's role (assigned, else inferred from the spec) is the same for every
-- plate, so it is read once and again only after a roster, role, spec or combat event.
local playerRole, playerRoleDirty = nil, true
local function PlayerRole()
    if not playerRoleDirty then return playerRole end
    playerRoleDirty = false
    local role = UnitGroupRolesAssigned("player")
    if not Public(role) or role == nil or role == "NONE" then
        -- Only infer our own role. Other group members retain assigned roles.
        -- Forever's talent trees do not expose Retail specialisations.
        if not (addon.Client and addon.Client.isForever) then
            local specAPI = C_SpecializationInfo
            local getSpec = specAPI and specAPI.GetSpecialization or GetSpecialization
            local getInfo = specAPI and specAPI.GetSpecializationInfo or GetSpecializationInfo
            if getSpec and getInfo then
                local index = getSpec()
                if Public(index) and type(index) == "number" and index > 0 then
                    local _, _, _, _, specRole = getInfo(index)
                    if not Public(specRole) or specRole == "TANK" or specRole == "HEALER" or specRole == "DAMAGER" then
                        role = specRole
                    end
                end
            end
        end
    end
    playerRole = role
    return role
end

-- Returns holding (true/false), uncertain (true when role or threat is unreadable).
local function CheckTank(token, enemy)
    local role
    if token == "player" then role = PlayerRole() else role = UnitGroupRolesAssigned(token) end
    if not Public(role) then return false, true end
    if role ~= "TANK" then return false, false end
    local holding = HasThreat(token, enemy)
    if holding == nil then return false, true end
    return holding, false
end

-- Group members that could be "another tank": assigned tanks, plus members
-- whose role or identity is unreadable (they must still count as uncertain).
-- Members with a readable non-tank role can never change the result, so they
-- are skipped. Rebuilt on roster, role and spec changes.
local candidates = {}
local candidateUnsure = {} -- [i] = true when that member's role cannot be read
local candidatesDirty = true
local function RebuildCandidates()
    candidatesDirty = false
    wipe(candidates)
    wipe(candidateUnsure)
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    for i = 1, count do
        local token = prefix .. i
        local isSelf = UnitIsUnit(token, "player")
        if not Public(isSelf) then
            candidates[#candidates + 1] = token
            candidateUnsure[#candidates] = true
        elseif not isSelf then
            local role = UnitGroupRolesAssigned(token)
            if not Public(role) then
                candidates[#candidates + 1] = token
                candidateUnsure[#candidates] = true
            elseif role == "TANK" then
                candidates[#candidates + 1] = token
            end
        end
    end
end

function Colors.State(unit)
    local attackable, player = UnitCanAttack("player", unit), UnitIsPlayer(unit)
    if not Public(attackable) or not Public(player) then return end
    if not attackable or player then return end
    -- Tagged by someone else (exclusive tags, e.g. Forever): grey, whatever the threat.
    if UnitIsTapDenied then
        local tapped = UnitIsTapDenied(unit)
        if Public(tapped) and tapped then return "tapped" end
    end
    local combat = UnitAffectingCombat(unit)
    if not Public(combat) then return end
    if not combat then
        -- Neutral (yellow-named) mobs get their own, lighter out-of-combat colour.
        local reaction = UnitReaction and UnitReaction(unit, "player")
        if Public(reaction) and reaction == 4 then return "idleNeutral" end
        return "idle"
    end

    local holding, uncertain = CheckTank("player", unit)
    if holding then return "selfTank" end
    -- You (not a tank) have pulled threat: takes priority over "no tank".
    if not uncertain and HasThreat("player", unit) then return "selfThreat" end
    if candidatesDirty then RebuildCandidates() end
    -- Roles were read when the list was built; only threat is read here.
    for i = 1, #candidates do
        if candidateUnsure[i] then
            uncertain = true
        else
            local held = HasThreat(candidates[i], unit)
            if held then return "otherTank" end
            if held == nil then uncertain = true end
        end
    end
    -- Unknown threat must not be advertised as "no tank".
    if not uncertain then return "noTank" end
end

local hooked = false
local TAPPED_COLOR = { r = 0.55, g = 0.55, b = 0.55 }
-- Keep native colours in our own table. Values may be secret: store and pass
-- them directly to the status bar, never inspect or compare the components.
local nativeColors = setmetatable({}, {__mode = "k"})
local function NameplateUnit(frame)
    if frame:IsForbidden() then return end
    local unit = frame.unit
    -- The shared CompactUnitFrame hook also receives raid, party and arena
    -- frames. GetNamePlateForUnit rejects those tokens.
    if not Public(unit) or type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or plate:IsForbidden() or plate.UnitFrame ~= frame then return end
    return unit
end

local function Apply(frame, unit)
    local native = nativeColors[frame]
    if not native or native.unit ~= unit then return end
    local db = LunaNameplatesDB
    local key = db and db.enabled and Colors.State(unit)
    -- Threat alert, two cases: as a non-tank you pulled threat off a tank (otherTank ->
    -- selfThreat), or as a tank you lost it to a non-tank (selfTank -> noTank). A plate's
    -- first state is not compared (zoning in must stay quiet).
    local previous = native.key
    native.key = key or nil
    if addon.Sound and ((previous == "otherTank" and key == "selfThreat")
        or (previous == "selfTank" and key == "noTank")) then
        addon.Sound.Play("threat")
    end
    local color = key and (db[key] or (key == "tapped" and TAPPED_COLOR))
    if color then
        -- Same colour as already on the bar: nothing to set (Blizzard's hook clears
        -- native.cr when it recolours the bar itself).
        local r, g, b = color.r, color.g, color.b
        if native.applied and native.cr == r and native.cg == g and native.cb == b then return end
        frame.healthBar:SetStatusBarColor(r, g, b)
        native.applied = true
        native.cr, native.cg, native.cb = r, g, b
    elseif native.applied then
        frame.healthBar:SetStatusBarColor(native.r, native.g, native.b)
        native.applied = false
        native.cr = nil
    end
end

local hookFired = false -- the hook has run for a nameplate at least once
local function AfterNativeColor(frame, fromHook)
    if not Enabled() or not C_NamePlate then return end
    local unit = NameplateUnit(frame)
    if not unit or not frame.healthBar then return end
    if fromHook then hookFired = true end
    -- Blizzard caches its intended colour on healthBar.r/g/b and skips
    -- SetStatusBarColor when unchanged, so after an override GetStatusBarColor
    -- would return our colour. Prefer the cache; fall back if absent.
    local bar = frame.healthBar
    local r, g, b = bar.r, bar.g, bar.b
    if Public(r) and r == nil then r, g, b = bar:GetStatusBarColor() end
    local native = nativeColors[frame]
    if native then
        if native.unit ~= unit then native.key = nil end
        native.unit, native.r, native.g, native.b = unit, r, g, b
    else
        nativeColors[frame] = {unit=unit, r=r, g=g, b=b}
    end
    Apply(frame, unit)
end

-- Blizzard just coloured this bar itself, so what we applied is gone.
local function OnNativeColor(frame)
    local native = nativeColors[frame]
    if native then native.cr = nil end
    return AfterNativeColor(frame, true)
end

-- Threat colours depend on one Blizzard function. If it is missing or never runs for a
-- nameplate, say so once instead of silently doing nothing.
function Colors.HookStatus() return hooked, hookFired end
local warned = false
local function CheckHook()
    if warned or not Enabled() then return end
    local plates = C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
    if not hooked then
        warned = true
        print("|cffff8800Luna Nameplates:|r threat colours are unavailable: Blizzard's nameplate colour function was not found.")
    elseif not hookFired and plates and #plates > 0 then
        warned = true
        print("|cffff8800Luna Nameplates:|r threat colours are not updating: Blizzard's nameplate colour function has not run for any plate.")
    end
end
addon.EventBus.Register("PLAYER_LOGIN", function()
    if C_Timer and C_Timer.After then C_Timer.After(15, CheckHook) end
end, "NameplateColors")

function Colors.Refresh()
    if not Enabled() then
        -- Restore once on disable; subsequent events and native hooks do no
        -- plate lookups until the setting is enabled again.
        for frame,native in pairs(nativeColors) do
            if native.applied and C_NamePlate and NameplateUnit(frame)==native.unit then
                frame.healthBar:SetStatusBarColor(native.r,native.g,native.b)
            end
        end
        wipe(nativeColors)
        candidatesDirty=true
        playerRoleDirty=true
        return
    end
    if not C_NamePlate or not C_NamePlate.GetNamePlates then return end
    if not hooked and type(CompactUnitFrame_UpdateHealthColor) == "function" then
        hooksecurefunc("CompactUnitFrame_UpdateHealthColor", OnNativeColor)
        hooked = true
    end
    if not hooked then return end
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        if not plate:IsForbidden() then
            local frame = plate.UnitFrame
            if frame then
                local unit = NameplateUnit(frame)
                if unit then addon.EventBus.Call(AfterNativeColor, frame) end
            end
        end
    end
    -- Never call Blizzard's colour updater here. An addon call executes it
    -- tainted, where its class-colour lookup cannot consume secret class keys.
    -- Native events supply fresh colours through the post-hook above.
end

-- Full refreshes are coalesced to at most one per REFRESH_DELAY; threat events can
-- fire many times per frame in group content.
local REFRESH_DELAY = 0.1
local refreshFrame = CreateFrame("Frame")
refreshFrame:Hide()
refreshFrame:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - (elapsed or 0)
    if self.wait > 0 then return end
    self.pending = false
    self:Hide()
    Colors.Refresh()
end)
local function QueueRefresh()
    if Enabled() and not refreshFrame.pending then
        refreshFrame.pending = true
        refreshFrame.wait = REFRESH_DELAY
        refreshFrame:Show()
    end
end

-- Recolour only the plate showing this unit (unit events about an enemy).
local function RefreshUnit(unit)
    if not Enabled() or not hooked or not Public(unit) or type(unit) ~= "string" then return end
    -- These events also fire under the enemy's nameplate token, so aliases
    -- such as "target" and group tokens need no lookup.
    if not unit:match("^nameplate%d+$") then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or plate:IsForbidden() then return end
    local frame = plate.UnitFrame
    if not frame then return end
    local token = NameplateUnit(frame)
    if token then Apply(frame, token) end
end

local function OnGroupChanged()
    candidatesDirty = true
    playerRoleDirty = true
    QueueRefresh()
end

-- Events naming a group member (whose threat moved), or changing roles or
-- combat state, can change any plate's colour: refresh every plate.
addon.EventBus.Register("UNIT_THREAT_SITUATION_UPDATE", QueueRefresh, "NameplateColors")
-- Combat and restriction transitions can change which roles are readable, so
-- they also rebuild the candidate list.
for _, event in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
    "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "ADDON_RESTRICTION_STATE_CHANGED",
}) do
    addon.EventBus.Register(event, OnGroupChanged, "NameplateColors")
end
-- Events naming the enemy: only its own plate can change.
for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "UNIT_THREAT_LIST_UPDATE", "UNIT_FLAGS" }) do
    addon.EventBus.Register(event, function(_, unit) RefreshUnit(unit) end, "NameplateColors")
end
-- Pooled nameplate frames must not carry a previous unit's native colour.
addon.EventBus.Register("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    if not Enabled() or not Public(unit) then return end
    for frame, native in pairs(nativeColors) do
        if native.unit == unit then
            -- Blizzard skips SetStatusBarColor when its cached colour is unchanged, so
            -- put the native colour back or the next unit on this pooled frame keeps ours.
            if native.applied and frame.healthBar and not frame:IsForbidden() then
                frame.healthBar:SetStatusBarColor(native.r, native.g, native.b)
            end
            nativeColors[frame] = nil
        end
    end
end, "NameplateColors")
addon.EventBus.Register("ADDON_LOADED", function(_, name)
    if name == "Blizzard_NamePlates" or name == "Blizzard_UnitFrame" then Colors.Refresh() end
end, "NameplateColors")
