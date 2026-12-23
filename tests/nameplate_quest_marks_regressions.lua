-- Run from the repository root. Nameplate quest marks: readable objectives,
-- secret tooltip fallback, forbidden plates and settings.
local SECRET = {}
function issecretvalue(v) return v == SECRET end
local created = 0
local function Region()
    local r = { shown = false, alpha = 1, points = {} }
    function r:SetAllPoints(target) self.allPoints = target end
    function r:GetObjectType() return "Texture" end
    function r:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function r:ClearAllPoints() self.points = {}; self.allPoints = nil end
    function r:SetSize(w) self.size = w end
    function r:SetHeight() end
    function r:SetWidth() end
    function r:SetFrameLevel(level) self.level = level end
    function r:SetColorTexture(cr, cg, cb, ca) self.color = { cr, cg, cb, ca } end
    function r:SetAtlas(atlas) self.atlas = atlas end
    function r:SetText(text) self.text = text end
    function r:Show() self.shown = true end
    function r:Hide() self.shown = false end
    function r:SetShown(v) assert(type(v) == "boolean", "SetShown needs a public boolean"); self.shown = v end
    function r:SetAlpha(a) self.alpha = a end
    function r:SetAlphaFromBoolean(v, t, f) self.alphaFrom = v; self.alpha = (v == SECRET) and "secret" or (v and t or f) end
    function r:SetScript(_, fn) self.onUpdate = fn end
    function r:CreateTexture() return Region() end
    function r:CreateFontString() return Region() end
    return r
end
local byParent = {} -- the module keeps markers private; find them by parent plate
local timers = {} -- the module's parentless frames: delayed refresh and update queue
function CreateFrame(_, _, parent)
    created = created + 1
    local f = Region(); f.parent = parent
    if parent then byParent[parent] = f else timers[#timers + 1] = f end
    return f
end
-- Next game frames: a delayed refresh fills the queue, the queue then empties and goes idle.
local function Pump()
    for _ = 1, 3 do
        for _, f in ipairs(timers) do
            if f.shown and f.onUpdate then f.onUpdate(f, 1) end
        end
    end
end

local plates, units = {}, {}
local function Plate(unit, forbidden)
    local p = { namePlateUnitToken = unit, UnitFrame = { healthBar = { GetObjectType = function() return "StatusBar" end },
        IsForbidden = function() return false end } }
    function p:IsForbidden() return forbidden or false end
    plates[unit] = p
    return p
end
C_NamePlate = { GetNamePlateForUnit = function(unit) return plates[unit] end,
    GetNamePlates = function() local list = {} for _, p in pairs(plates) do list[#list + 1] = p end return list end }
local tooltipLines, related, tooltipError = {}, nil, false
Enum = { TooltipDataLineType = { QuestObjective = 8 } }
C_TooltipInfo = { GetUnit = function(unit)
    if tooltipError then error("tooltip unavailable") end
    return { lines = tooltipLines[unit] or {} }
end }
local objectives = {}
C_QuestLog = { GetNumQuestLogEntries = function() return 1 end,
    GetInfo = function() return { questID = 1, isOnMap = true } end,
    GetQuestObjectives = function() return objectives end,
    UnitIsRelatedToActiveQuest = function() return related end }
local isPlayer, inInstance = false, false
function UnitIsPlayer(unit) return unit == "nameplate9" or isPlayer end
function IsInInstance() return inInstance, inInstance and "party" or "none" end

local handlers = {}
local addon = { Font = function(n) return "GameFont" .. n end, EventBus = { Call = function(fn, ...) fn(...); return true end,
    Register = function(event, fn) handlers[event] = fn end,
    Unregister = function(event) handlers[event] = nil end,
    RegisterUnitEvent = function(event, _, fn) handlers[event] = fn end,
    UnregisterUnitEvent = function(event) handlers[event] = nil end } }
LunaNameplatesDB = { questMarks = { enabled = true, icon = true, border = true, progress = true,
    size = 20, anchor = "RIGHT", borderColor = { r = 0.2, g = 0.9, b = 0.4, a = 1 } } }
assert(loadfile("utils/Secret.lua"))("test", addon)
assert(loadfile("NameplateQuestMarks.lua"))("test", addon)
local marks = addon.NameplateQuestMarks
marks.UpdateSettings()
assert(handlers.NAME_PLATE_UNIT_ADDED and handlers.UNIT_QUEST_LOG_CHANGED, "events registered when enabled")

-- Earlier work finishes first, so each plate starts with a fresh per-frame budget.
local function Add(unit) Pump(); handlers.NAME_PLATE_UNIT_ADDED("NAME_PLATE_UNIT_ADDED", unit) end
local baseline = created

-- Readable kill objective: kill icon and progress.
objectives = { { text = "Boar slain: 3/8", type = "monster", finished = false } }
local boar = Plate("nameplate1")
tooltipLines.nameplate1 = { { type = 8, leftText = "Boar slain: 3/8" } }
Add("nameplate1")
assert(created == baseline + 2, "marker and outline frames created")
local marker = byParent[boar]
local outline = byParent[marker]
assert(marker and marker.shown and marker.tex.atlas == "Crosshair_Attack_32" and marker.text.text == "3/8", "kill mark with progress")
assert(marker.points[1][1] == "LEFT" and marker.points[1][3] == "RIGHT", "right of the health bar")
-- Outline: Luna's own frame over the bar, in the configured colour; Blizzard's bar is untouched.
local bar = boar.UnitFrame.healthBar
assert(outline and outline.shown and outline.points[1][2] == bar and outline.points[2][2] == bar, "outline anchored to the bar")
assert(outline.parent == marker, "outline shares the marker's quest visibility")
for _, edge in ipairs(outline.lines) do
    assert(edge.color[1] == 0.2 and edge.color[2] == 0.9 and edge.color[3] == 0.4, "outline uses the configured colour")
end
assert(not bar.color and not bar.SetStatusBarColor, "health bar colour (threat) never touched")
-- Plates with Blizzard's edge border (Forever/classic): each line covers its edge, so only one border shows.
local edges = { Top = Region(), Bottom = Region(), Left = Region(), Right = Region() }
bar.border = edges
Add("nameplate1")
for i, key in ipairs({ "Top", "Bottom", "Left", "Right" }) do
    assert(outline.lines[i].allPoints == edges[key], "outline line covers Blizzard's " .. key .. " edge")
end
bar.border = nil
Add("nameplate1")
assert(outline.lines[1].allPoints == nil and outline.points[1][2] == bar, "plates without that border keep the bar outline")

-- Loot objective (count first, different punctuation) uses the loot icon.
objectives = { { text = "Boar Tusk: 2/5", type = "item", finished = false } }
handlers.QUEST_LOG_UPDATE()
tooltipLines.nameplate1 = { { type = 8, leftText = "2/5 Boar Tusk" } }
Add("nameplate1")
assert(marker.shown and marker.tex.atlas == "Crosshair_pickup_32" and marker.text.text == "2/5", "loot mark")

-- Finished objective (or no objective line): hidden.
tooltipLines.nameplate1 = { { type = 8, leftText = "Boar Tusk: 5/5" } }
Add("nameplate1"); assert(not marker.shown, "finished objective hidden")
tooltipLines.nameplate1 = { { type = 1, leftText = "Boar" } }
Add("nameplate1"); assert(not marker.shown, "non-quest unit hidden")

-- World quest (task quest, not a quest log entry) with percent progress.
C_Map = { GetBestMapForUnit = function() return 2393 end }
C_TaskQuest = { GetQuestsOnMap = function(map) assert(map == 2393); return { { questID = 500 } } end,
    IsActive = function(id) return id == 500 end }
local questLogObjectives = objectives
C_QuestLog.GetQuestObjectives = function(id)
    if id == 500 then return { { text = "Lightbloom creatures slain", type = "monster", finished = false } } end
    return questLogObjectives
end
handlers.ZONE_CHANGED_NEW_AREA()
tooltipLines.nameplate1 = { { type = 17, leftText = "Battling the Bloom" }, { type = 8, leftText = "Lightbloom creatures slain (35%)" } }
Add("nameplate1")
assert(marker.shown and marker.tex.atlas == "Crosshair_Attack_32" and marker.text.text == "35%", "world quest kill mark with percent")
tooltipLines.nameplate1 = { { type = 8, leftText = "Lightbloom creatures slain (100%)" } }
Add("nameplate1"); assert(not marker.shown, "100% is complete")
assert(marks.ProgressOf("Area 52 thugs slain (10%)") == true and select(2, marks.ProgressOf("Area 52 thugs slain (10%)")) == "10%")

-- Outline colour follows the setting; icon and outline can be turned off independently.
LunaNameplatesDB.questMarks.icon = false
tooltipLines.nameplate1 = { { type = 8, leftText = "Boar Tusk: 2/5" } }
Add("nameplate1")
assert(marker.shown and not marker.tex.shown and not marker.text.shown and outline.shown, "outline only")
LunaNameplatesDB.questMarks.icon = true
LunaNameplatesDB.questMarks.border = false
Add("nameplate1"); assert(marker.shown and marker.tex.shown and not outline.shown, "icon only")
LunaNameplatesDB.questMarks.border = true
Add("nameplate1"); assert(outline.shown)

-- Progress off keeps the icon but no text.
LunaNameplatesDB.questMarks.progress = false
tooltipLines.nameplate1 = { { type = 8, leftText = "Boar Tusk: 2/5" } }
Add("nameplate1"); assert(marker.shown and marker.text.text == "", "progress hidden")
LunaNameplatesDB.questMarks.progress = true

-- Secret tooltip line (instances): public yes/no from the quest log, no progress.
tooltipLines.nameplate1 = { { type = 8, leftText = SECRET } }
related = true; Add("nameplate1")
assert(marker.shown and marker.alpha == 1 and marker.text.text == "", "public related shows mark")
related = false; Add("nameplate1"); assert(not marker.shown, "public unrelated hides mark")
-- Secret yes/no: never branched on; drives alpha through SetAlphaFromBoolean.
related = SECRET; Add("nameplate1")
assert(marker.shown and marker.alphaFrom == SECRET, "secret boolean passed to SetAlphaFromBoolean")
assert(outline.parent == marker and outline.shown, "outline follows the secret-driven marker alpha")
-- Back to readable: alpha restored.
tooltipLines.nameplate1 = { { type = 8, leftText = "Boar Tusk: 2/5" } }
Add("nameplate1"); assert(marker.alpha == 1 and marker.shown, "alpha restored for readable marks")

-- Tooltip API errors are caught and fall back.
tooltipError = true; related = true; Add("nameplate1"); assert(marker.shown, "pcall fallback")
tooltipError = false

-- Forbidden plates, players and secret unit tokens are never touched.
local before = created
Plate("nameplate2", true); Add("nameplate2")
Plate("nameplate9"); Add("nameplate9")
Add(SECRET)
assert(created == before, "no frames for forbidden plates, players or secret units")

-- Hide in instances, removal and disabling.
LunaNameplatesDB.questMarks.hideInInstances = true; inInstance = true
Add("nameplate1"); assert(not marker.shown, "hidden in instances when chosen")
LunaNameplatesDB.questMarks.hideInInstances = false; inInstance = false
Add("nameplate1"); assert(marker.shown)
handlers.NAME_PLATE_UNIT_REMOVED("NAME_PLATE_UNIT_REMOVED", "nameplate1"); assert(not marker.shown, "hidden on removal")
Add("nameplate1"); assert(marker.shown)
LunaNameplatesDB.questMarks.enabled = false; marks.UpdateSettings()
assert(not marker.shown and not handlers.NAME_PLATE_UNIT_ADDED, "disabled: hidden and unregistered")
print("PASS nameplate quest marks: kill/loot/progress, secret fallback, forbidden plates and settings")
