local addonName, addon = ...

-- Luna's UI Tweaks ships this addon's code in older versions. If that code is still loaded, stand
-- down so plates are not coloured twice; every module file checks addon.disabled.
if _G.LunaUITweaks and _G.LunaUITweaks.NameplateColors then
    addon.disabled = true
    print("|cffff8800Luna Nameplates:|r an older Luna's UI Tweaks already has nameplates built in. Update Luna's UI Tweaks, or disable this addon.")
    return
end

-- Font objects: Luna's (global font) when Luna is installed, Blizzard's otherwise.
function addon.Font(name)
    return _G["LunaFont" .. name] and ("LunaFont" .. name) or ("GameFont" .. name)
end

-- Settings are one account-wide table (LunaNameplatesDB) laid out like the old
-- UIThingsDB.nameplateColors, so every module reads it directly.
local DEFAULTS = {
    enabled = true,
    idle = { r = 0.65, g = 0.55, b = 0.18 },
    idleNeutral = { r = 0.90, g = 0.82, b = 0.45 }, -- out of combat, neutral mobs
    noTank = { r = 0.85, g = 0.20, b = 0.20 },
    selfThreat = { r = 1.00, g = 0.50, b = 0.10 }, -- you (not a tank) have threat
    otherTank = { r = 0.25, g = 0.50, b = 0.90 },
    selfTank = { r = 0.25, g = 0.75, b = 0.35 },
    tapped = { r = 0.55, g = 0.55, b = 0.55 }, -- mob tagged by someone else
    questMarks = {
        enabled = true,
        icon = true,
        border = true,
        borderColor = { r = 1, g = 0.82, b = 0, a = 1 },
        progress = true,
        size = 20,
        anchor = "RIGHT",
        hideInInstances = false,
    },
    -- NameplateCastTarget.lua: outline enemies casting at you
    -- SoundAlerts.lua: which sound plays for each event (none, threat, inc or kick)
    sounds = { cast = "inc", kick = "kick", threat = "threat" },
    castTarget = { enabled = true, color = { r = 1, g = 0.15, b = 0.15, a = 1 }, thickness = 3 },
    threatText = { enabled = false, anchor = "LEFT", fontSize = 10 }, -- NameplateThreatText.lua: your threat percentage
}
addon.DEFAULTS = DEFAULTS

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

-- Repair malformed saved values before any module reads them.
local function ApplyDefaults(db, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if type(db[key]) ~= "table" then db[key] = {} end
            ApplyDefaults(db[key], value)
        elseif type(db[key]) ~= type(value) then
            db[key] = value
        elseif type(value) == "number" then
            local n = db[key]
            if n ~= n or n == math.huge or n == -math.huge then n = value end
            if key == "size" then n = math.max(12, math.min(40, n))
            elseif key == "thickness" then n = math.max(1, math.min(10, n))
            elseif key == "fontSize" then n = math.max(8, math.min(24, n))
            else n = math.max(0, math.min(1, n)) end
            db[key] = n
        end
    end
    if defaults.anchor and db.anchor ~= "RIGHT" and db.anchor ~= "LEFT" and db.anchor ~= "TOP" then
        db.anchor = defaults.anchor
    end
end

-- Puts every setting back to its default and re-applies it live.
function addon.ResetDefaults()
    local minimap = LunaNameplatesDB.minimap -- button position is not a setting to reset
    wipe(LunaNameplatesDB)
    LunaNameplatesDB.minimap = minimap
    ApplyDefaults(LunaNameplatesDB, DEFAULTS)
    addon.ApplyAll()
end

function addon.ApplyAll()
    if addon.NameplateColors then addon.EventBus.Call(addon.NameplateColors.Refresh) end
    if addon.NameplateQuestMarks then addon.EventBus.Call(addon.NameplateQuestMarks.UpdateSettings) end
    if addon.NameplateCastTarget then addon.EventBus.Call(addon.NameplateCastTarget.UpdateSettings) end
    if addon.NameplateThreatText then addon.EventBus.Call(addon.NameplateThreatText.UpdateSettings) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, name)
    if name ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    if type(LunaNameplatesDB) ~= "table" then
        LunaNameplatesDB = {}
        -- First run: take over the settings Luna's UI Tweaks used to keep (its saved
        -- variables are already loaded when it is installed, it is an optional dependency).
        local old = _G.UIThingsDB and _G.UIThingsDB.nameplateColors
        if type(old) == "table" then
            for key, value in pairs(old) do LunaNameplatesDB[key] = Copy(value) end
        end
    end
    ApplyDefaults(LunaNameplatesDB, DEFAULTS)
end)
