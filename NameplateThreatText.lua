-- NameplateThreatText.lua
-- Your threat on each enemy as a percentage beside its health bar, never in the
-- position the quest marks use. 100% means you have (or are about to pull) aggro.
-- Retail and Forever. Settings in LunaNameplatesDB.threatText.
--
-- The percentage may be secret in combat: it is only handed to SetFormattedText,
-- never compared or branched on. The text is an addon-owned child of a
-- non-forbidden plate; Blizzard frames are only read to anchor it.
local _, addon = ...
if addon.disabled then return end
local Threat = {}
addon.NameplateThreatText = Threat
local Public = addon.Secret.IsPublic
local Marks = addon.NameplateQuestMarks

-- point on the text, point on the bar, x, y
local ANCHORS = {
    RIGHT = { "LEFT", "RIGHT", 4, 0 },
    LEFT  = { "RIGHT", "LEFT", -4, 0 },
    TOP   = { "BOTTOM", "TOP", 0, 4 },
}
-- Where the text goes when the quest marks use its chosen position.
local FALLBACK = { RIGHT = "LEFT", LEFT = "RIGHT", TOP = "RIGHT" }
local texts = {} -- [plate] = holder frame (plates are pooled, never destroyed)

local function Enabled()
    local db = LunaNameplatesDB
    return db and db.threatText and db.threatText.enabled and UnitDetailedThreatSituation ~= nil
end

-- The position the quest marks occupy, or nil when they show nothing beside the bar.
function Threat.TakenAnchor()
    local marks = LunaNameplatesDB.questMarks
    if marks and marks.enabled and marks.icon ~= false then return marks.anchor or "RIGHT" end
end
-- The position in use. The saved choice is kept, so it returns once the quest marks move away.
function Threat.Anchor()
    local anchor = LunaNameplatesDB.threatText.anchor
    if not ANCHORS[anchor] then anchor = "LEFT" end
    if anchor == Threat.TakenAnchor() then return FALLBACK[anchor] end
    return anchor
end

local function GetText(plate)
    local holder = texts[plate]
    if holder then return holder end
    holder = CreateFrame("Frame", nil, plate)
    holder:SetAllPoints(plate)
    holder.text = holder:CreateFontString(nil, "OVERLAY", addon.Font("HighlightSmall"))
    holder:Hide()
    texts[plate] = holder
    return holder
end

local function Place(holder, plate)
    local spec = ANCHORS[Threat.Anchor()]
    local size = tonumber(LunaNameplatesDB.threatText.fontSize) or 10
    local bar, badge = Marks.AnchorsOf(plate)
    -- Forever's level badge sits right of the bar: go outside it.
    local relative = (spec[2] == "RIGHT" and badge) or bar
    if holder.spec == spec and holder.relative == relative and holder.size == size then return end
    holder.spec, holder.relative, holder.size = spec, relative, size
    local text = holder.text
    local face, _, flags = _G[addon.Font("HighlightSmall")]:GetFont()
    if face then text:SetFont(face, size, flags) end
    text:ClearAllPoints()
    -- Anchoring to Blizzard's bar only reads it; fall back to the plate if refused.
    if not pcall(text.SetPoint, text, spec[1], relative, spec[2], spec[3], spec[4]) then
        text:ClearAllPoints()
        text:SetPoint(spec[1], plate, spec[2], spec[3], spec[4])
    end
end

local function Update(unit)
    local plate = Marks.PlateFor(unit)
    if not plate then return end
    -- Third return: scaled percentage, nil when you are not on the enemy's threat list.
    local ok, _, _, percent = pcall(UnitDetailedThreatSituation, "player", unit)
    if not ok or (Public(percent) and type(percent) ~= "number") then
        if texts[plate] then texts[plate]:Hide() end
        return
    end
    local holder = GetText(plate)
    holder.unit = unit
    Place(holder, plate)
    holder.text:SetFormattedText("%.0f%%", percent)
    holder:Show()
end

-- Threat events fire many times a second in group content: changed units are
-- collected and each is redrawn at most once per UPDATE_DELAY.
local UPDATE_DELAY = 0.1
local pending = {}
local updateFrame = CreateFrame("Frame")
updateFrame:Hide()
updateFrame:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - (elapsed or 0)
    if self.wait > 0 then return end
    self:Hide()
    for unit in pairs(pending) do
        pending[unit] = nil
        addon.EventBus.Call(Update, unit)
    end
end)

local function OnThreatChanged(_, unit)
    -- Also fires for "target" and similar tokens; the nameplate token is enough.
    if not Marks.PlateFor(unit) then return end
    pending[unit] = true
    if not updateFrame:IsShown() then
        updateFrame.wait = UPDATE_DELAY
        updateFrame:Show()
    end
end

local function UpdateAll()
    for i = 1, 40 do addon.EventBus.Call(Update, "nameplate" .. i) end
end

-- Pooled plates must not carry the previous unit's percentage.
local function OnPlateAdded(_, unit)
    local plate = Marks.PlateFor(unit)
    if not plate then return end
    if texts[plate] then texts[plate]:Hide() end
    Update(unit)
end
local function OnPlateRemoved(_, unit)
    if not Public(unit) or type(unit) ~= "string" then return end
    pending[unit] = nil
    for _, holder in pairs(texts) do
        if holder.unit == unit then
            holder.unit = nil
            holder:Hide()
        end
    end
end

local EVENTS = {
    UNIT_THREAT_LIST_UPDATE = OnThreatChanged,
    NAME_PLATE_UNIT_ADDED = OnPlateAdded,
    NAME_PLATE_UNIT_REMOVED = OnPlateRemoved,
    PLAYER_REGEN_ENABLED = UpdateAll, -- combat over: clears whatever is left
}
local registered = false
local function SyncEvents()
    local want = Enabled() and true or false
    if want == registered then return end
    registered = want
    local bus = addon.EventBus
    for event, handler in pairs(EVENTS) do
        if want then bus.Register(event, handler, "NameplateThreatText") else bus.Unregister(event, handler) end
    end
end

function Threat.UpdateSettings()
    SyncEvents()
    if Enabled() then
        UpdateAll()
    else
        wipe(pending)
        for _, holder in pairs(texts) do holder:Hide() end
    end
end

addon.EventBus.Register("PLAYER_LOGIN", Threat.UpdateSettings, "NameplateThreatText")
