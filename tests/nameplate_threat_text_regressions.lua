-- Run from the addon root. Threat percentage beside enemy health bars.
local SECRET = setmetatable({}, { __name = "secret" }) -- any comparison, maths or tostring on it is a bug
function issecretvalue(v) return rawequal(v, SECRET) end
function wipe(t) for k in pairs(t) do t[k] = nil end end
local timers, holders = {}, {} -- parentless frames; [plate] = the module's text holder
local function Region()
    local r = { shown = true, points = {} }
    function r:SetAllPoints() end
    function r:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function r:ClearAllPoints() self.points = {} end
    function r:Show() self.shown = true end
    function r:Hide() self.shown = false end
    function r:IsShown() return self.shown end
    function r:SetShown(v) self.shown = v end
    function r:GetObjectType() return "StatusBar" end
    function r:IsForbidden() return false end
    function r:SetScript(_, fn) self.onUpdate = fn end
    function r:CreateTexture() return Region() end
    function r:SetFormattedText(fmt, v) self.sets = (self.sets or 0) + 1; self.value = v
        self.text = rawequal(v, SECRET) and "secret" or fmt:format(v) end
    function r:CreateFontString() return Region() end
    function r:SetFont(face, size, flags) self.font = { face, size, flags } end
    return r
end
function CreateFrame(_, _, parent)
    local f = Region()
    if parent then holders[parent] = f else timers[#timers + 1] = f end
    return f
end
local function Pump() for _, f in ipairs(timers) do if f.shown and f.onUpdate then f.onUpdate(f, 1) end end end

local plates, threat, calls = {}, {}, 0
local function Plate(unit, forbidden)
    local p = { UnitFrame = Region(), IsForbidden = function() return forbidden or false end }
    p.UnitFrame.healthBar = Region()
    plates[unit] = p
    return p
end
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end }
function UnitDetailedThreatSituation(who, mob)
    assert(who == "player"); calls = calls + 1
    if threat[mob] == "error" then error("bad unit") end
    return false, 1, threat[mob], 50, 1234
end

local handlers = {}
local addon = { Font = function(n) return "GameFont" .. n end, EventBus = { Call = function(fn, ...) fn(...); return true end,
    Register = function(e, fn) handlers[e] = handlers[e] or {}; handlers[e][fn] = true end,
    Unregister = function(e, fn) if handlers[e] then handlers[e][fn] = nil end end } }
local function Fire(e, ...) for fn in pairs(handlers[e] or {}) do fn(e, ...) end end
LunaNameplatesDB = { questMarks = { enabled = false, icon = true, anchor = "RIGHT" },
    threatText = { enabled = false, anchor = "LEFT", fontSize = 10 } }
GameFontHighlightSmall = { GetFont = function() return "face.ttf", 10, "" end }
assert(loadfile("utils/Secret.lua"))("t", addon)
assert(loadfile("NameplateQuestMarks.lua"))("t", addon)
assert(loadfile("NameplateThreatText.lua"))("t", addon)
local Text = addon.NameplateThreatText

-- Off by default: no events, no threat reads.
local boar = Plate("nameplate1")
threat.nameplate1 = 84.6
Text.UpdateSettings()
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); Pump()
assert(calls == 0 and not holders[boar], "disabled does no work")

-- Enabled: rounded percentage in the chosen position.
LunaNameplatesDB.threatText.enabled = true; Text.UpdateSettings()
local holder = holders[boar]
assert(holder.shown and holder.text.text == "85%", "percentage shown")
local function At(point, relative, relPoint)
    local p = holder.text.points
    return #p == 1 and p[1][1] == point and p[1][2] == relative and p[1][3] == relPoint
end
local bar = boar.UnitFrame.healthBar
assert(At("RIGHT", bar, "LEFT"), "left of the bar")

-- Positions, Forever's level badge and font size. Quest marks are off: all three are free.
local db, marks = LunaNameplatesDB.threatText, LunaNameplatesDB.questMarks
db.anchor = "TOP"; Text.UpdateSettings(); assert(At("BOTTOM", bar, "TOP"), "above the bar")
db.anchor = "RIGHT"; Text.UpdateSettings(); assert(At("LEFT", bar, "RIGHT"), "right of the bar")
boar.UnitFrame.PlayerLevelDiffFrame = Region(); Text.UpdateSettings()
assert(At("LEFT", boar.UnitFrame.PlayerLevelDiffFrame, "RIGHT"), "outside the level badge")
boar.UnitFrame.PlayerLevelDiffFrame = nil; Text.UpdateSettings()
db.fontSize = 16; Text.UpdateSettings()
assert(holder.text.font[1] == "face.ttf" and holder.text.font[2] == 16, "font size follows the setting")

-- Never where enabled quest marks are; the saved choice is kept and returns.
marks.enabled = true
for _, quest in ipairs({ "RIGHT", "LEFT", "TOP" }) do
    for _, own in ipairs({ "RIGHT", "LEFT", "TOP" }) do
        marks.anchor, db.anchor = quest, own
        assert(Text.TakenAnchor() == quest and Text.Anchor() ~= quest, "never shares a position")
        assert(own == quest or Text.Anchor() == own, "a free choice is respected")
        assert(db.anchor == own, "saved choice untouched")
    end
end
marks.anchor, db.anchor = "RIGHT", "RIGHT"
Text.UpdateSettings(); assert(At("RIGHT", bar, "LEFT"), "moved off the quest marks")
marks.icon = false; assert(Text.TakenAnchor() == nil and Text.Anchor() == "RIGHT", "outline-only quest marks take no position")
marks.icon, marks.enabled = true, false; Text.UpdateSettings(); assert(At("LEFT", bar, "RIGHT"), "choice returns")
db.anchor = "bogus"; assert(Text.Anchor() == "LEFT")
db.anchor = "LEFT"; Text.UpdateSettings(); assert(At("RIGHT", bar, "LEFT"))

-- A burst of events is one redraw; other tokens and secret units are ignored.
local sets = holder.text.sets
threat.nameplate1 = 100
for _ = 1, 5 do Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1") end
Fire("UNIT_THREAT_LIST_UPDATE", "target"); Fire("UNIT_THREAT_LIST_UPDATE", SECRET)
assert(holder.text.sets == sets, "waits for the delay")
Pump(); Pump()
assert(holder.text.sets == sets + 1 and holder.text.text == "100%", "burst coalesced")

-- Secret percentage: passed straight to the font string.
threat.nameplate1 = SECRET; Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); Pump()
assert(holder.shown and rawequal(holder.text.value, SECRET), "secret percentage displayed")

-- Not on the threat list, or the API refuses: hidden.
threat.nameplate1 = nil; Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); Pump()
assert(not holder.shown, "no threat hides the text")
threat.nameplate1 = 10; Fire("PLAYER_REGEN_ENABLED"); assert(holder.shown)
threat.nameplate1 = "error"; Fire("PLAYER_REGEN_ENABLED"); assert(not holder.shown, "API error hides the text")

-- Pooled plate: removal hides it even with an update pending; the next unit starts clean.
threat.nameplate1 = 40; Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); assert(holder.shown)
Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1"); Pump()
assert(not holder.shown, "hidden on removal")
plates.nameplate1, plates.nameplate2 = nil, boar
Fire("NAME_PLATE_UNIT_ADDED", "nameplate2"); assert(not holder.shown, "new unit without threat stays hidden")

-- Forbidden plates are never touched.
local locked = Plate("nameplate3", true); threat.nameplate3 = 50
Fire("NAME_PLATE_UNIT_ADDED", "nameplate3"); assert(not holders[locked])

-- Turning it off hides everything and stops the events.
threat.nameplate2 = 70; Fire("NAME_PLATE_UNIT_ADDED", "nameplate2"); assert(holder.shown)
LunaNameplatesDB.threatText.enabled = false; Text.UpdateSettings(); assert(not holder.shown)
calls = 0; Fire("UNIT_THREAT_LIST_UPDATE", "nameplate2"); Pump(); assert(calls == 0, "no work when off")
print("PASS threat percentage: opt-in, avoids the quest marks, coalesced, secret-safe, pooled plates")
