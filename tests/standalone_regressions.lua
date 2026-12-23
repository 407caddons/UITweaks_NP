-- Run from the addon root. Loads every file the way the TOC does, with no Luna's UI Tweaks
-- (no LunaUITweaksAPI, no LunaFont* objects).
local frames = {}
local function NewFrame()
    local f = { events = {}, scripts = {} }
    return setmetatable(f, { __index = function(t, k)
        if k == "RegisterEvent" then return function(self, e) self.events[e] = true end end
        if k == "UnregisterEvent" then return function(self, e) self.events[e] = nil end end
        if k == "RegisterUnitEvent" then return function(self, e) self.events[e] = true end end
        if k == "UnregisterAllEvents" then return function(self) self.events = {} end end
        if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
        if k == "HookScript" or k == "IsShown" then return function() end end
        return function(self) return self end
    end })
end
CreateFrame = function() local f = NewFrame(); frames[#frames + 1] = f; return f end
GetBuildInfo = function() return "1.15.0", "1", "d", 16001 end
wipe = function(t) for k in pairs(t) do t[k] = nil end end
issecretvalue = function() return false end
UIParent = NewFrame()
SlashCmdList = {}
local printed, realprint = nil, print
print = function(...) printed = table.concat({...}, " ") end

local addon = {}
local function Load(file) assert(loadfile(file))("LunaUITweaks_Nameplates", addon) end
local function Fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
-- Old Luna settings are taken over on first run.
UIThingsDB = { nameplateColors = { enabled = false, idle = { r = .1, g = .2, b = .3 }, questMarks = { size = 30 } } }
for _, file in ipairs({ "utils/Secret.lua", "Client.lua", "EventBus.lua", "Core.lua", "NameplateColors.lua",
    "NameplateQuestMarks.lua", "NameplateCastTarget.lua", "NameplateThreatText.lua", "Config.lua" }) do Load(file) end
assert(not addon.disabled and addon.Client.isForever and addon.Client.flavor == "forever")
assert(addon.Font("Normal") == "GameFontNormal", "falls back to Blizzard fonts without Luna")
Fire("ADDON_LOADED", "LunaUITweaks_Nameplates")
assert(LunaNameplatesDB.enabled == false and LunaNameplatesDB.idle.g == .2 and LunaNameplatesDB.questMarks.size == 30)
assert(LunaNameplatesDB.questMarks.anchor == "RIGHT" and LunaNameplatesDB.castTarget.thickness == 3, "defaults fill the gaps")
assert(LunaNameplatesDB.threatText.enabled == false, "threat percentage is opt-in")
assert(LunaNameplatesDB.threatText.anchor == "LEFT" and LunaNameplatesDB.threatText.fontSize == 10, "font size is not clamped to 0-1")
assert(LunaNameplatesDB ~= UIThingsDB.nameplateColors and LunaNameplatesDB.idle ~= UIThingsDB.nameplateColors.idle, "copied, not shared")
addon.ResetDefaults()
assert(LunaNameplatesDB.enabled == true and LunaNameplatesDB.idle.r == 0.65)

-- Event bus: delivery, unregistering while firing, unit events, Unregister removes unit registrations.
local Bus, log = addon.EventBus, {}
local function A(e, x) log[#log + 1] = "A" .. tostring(x); Bus.Unregister("TEST_EVENT", A) end
local function B(e, x) log[#log + 1] = "B" .. tostring(x) end
Bus.Register("TEST_EVENT", A); Bus.Register("TEST_EVENT", B); Bus.Register("TEST_EVENT", B)
Fire("TEST_EVENT", 1); Fire("TEST_EVENT", 2)
assert(table.concat(log, ",") == "A1,B1,B2", table.concat(log, ","))
local got
local function U(e, unit) got = e .. unit end
Bus.RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player", U)
Fire("UNIT_QUEST_LOG_CHANGED", "player"); assert(got == "UNIT_QUEST_LOG_CHANGEDplayer")
got = nil; Bus.Unregister("UNIT_QUEST_LOG_CHANGED", U)
Fire("UNIT_QUEST_LOG_CHANGED", "player"); assert(got == nil)

-- An older Luna that still carries the nameplate code makes this addon stand down.
local addon2 = {}
_G.LunaUITweaks = { NameplateColors = {} }
assert(loadfile("Core.lua"))("LunaUITweaks_Nameplates", addon2)
assert(addon2.disabled and printed and printed:find("older Luna"))
realprint("PASS standalone nameplates")
