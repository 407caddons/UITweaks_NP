local addonName, addon = ...
if addon.disabled then return end

-- Three alert sounds, each assignable to three events: "cast" (an enemy starts casting at
-- you), "kick" (your target starts a cast you can interrupt) and "threat" (you pull threat
-- as a non-tank, or lose it as a tank). Choices live in LunaNameplatesDB.sounds.

local Sound = {}
addon.Sound = Sound

Sound.OPTIONS = { "none", "threat", "inc", "kick" }
Sound.LABELS = { none = "None", threat = "Threat", inc = "Inc", kick = "Kick" }

local MIN_GAP = 1      -- seconds between repeats of the same event
local ANY_GAP = 0.3    -- seconds between any two alerts, so they never stack
local last, lastAny = {}, 0

local function File(name)
    return "Interface\\AddOns\\" .. addonName .. "\\sounds\\" .. name .. ".ogg"
end

-- The option after `name` in the list (wraps around).
function Sound.Next(name)
    for i, option in ipairs(Sound.OPTIONS) do
        if option == name then return Sound.OPTIONS[i % #Sound.OPTIONS + 1] end
    end
    return Sound.OPTIONS[1]
end

-- Plays one sound for the settings screen.
function Sound.Preview(name)
    if Sound.LABELS[name] and name ~= "none" then pcall(PlaySoundFile, File(name), "Master") end
end

function Sound.Play(event)
    local db = LunaNameplatesDB
    local name = type(db) == "table" and type(db.sounds) == "table" and db.sounds[event]
    if not name or name == "none" or not Sound.LABELS[name] then return end
    local now = GetTime()
    if last[event] and now - last[event] < MIN_GAP then return end
    if now - lastAny < ANY_GAP then return end
    last[event], lastAny = now, now
    pcall(PlaySoundFile, File(name), "Master")
end
