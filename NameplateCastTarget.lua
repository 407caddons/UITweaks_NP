-- NameplateCastTarget.lua
-- Outlines the nameplate of an enemy while it is casting at you. Retail and
-- Forever. Settings in LunaNameplatesDB.castTarget.
--
-- UnitIsSpellTarget(unit, "player") says whether the unit's current cast is aimed
-- at the player; it may be a secret boolean in combat, so it drives the outline
-- through SetAlphaFromBoolean without ever being branched on. Ground-targeted and
-- area casts have no target and are never highlighted.
--
-- Plates with Blizzard's selection-border art share one glow box with the quest
-- marks (NameplateQuestMarks.SetCastTarget): it turns red while the cast targets
-- you and falls back to the quest colour (or nothing) when it ends. Other plates
-- get this module's own line outline, outside the quest-mark outline.
--
-- Taint safety: the line outline is an addon-owned, unprotected child frame of a
-- non-forbidden plate; Blizzard frames are only read to anchor it. The glow's
-- handling of Blizzard's selection border is described in NameplateQuestMarks.
local _, addon = ...
if addon.disabled then return end
local Cast = {}
addon.NameplateCastTarget = Cast
local Public = addon.Secret.IsPublic

local OUTSET = 4 -- quest outline covers 1px outside the bar; ours starts 2px further out
local owned = {}
local outlines = {} -- [plate] = frame (plates are pooled, never destroyed)

local function DB()
    local db = LunaNameplatesDB
    return db and db.castTarget
end
local function Enabled()
    local db = DB()
    return db and db.enabled and UnitIsSpellTarget ~= nil
end

local function PlateFor(unit)
    if not Public(unit) or type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end
    local forbidden = plate:IsForbidden()
    if not Public(forbidden) or forbidden then return end
    return plate
end

-- The plate's health bar, or the plate itself when it cannot be read.
local function BarOf(plate)
    local frame = plate.UnitFrame
    if type(frame) ~= "table" or not frame.IsForbidden then return plate end
    local forbidden = frame:IsForbidden()
    if not Public(forbidden) or forbidden then return plate end
    local bar = frame.HealthBarsContainer or frame.healthBar
    if type(bar) ~= "table" or not bar.GetObjectType then return plate end
    return bar
end

-- True while the unit has a cast or channel in progress. The spell name may be
-- secret in combat; a secret name still means a cast exists (nil is public).
local function HasCast(info, unit)
    local ok, name = pcall(info, unit)
    return ok and (not Public(name) or name ~= nil)
end
local function IsCasting(unit)
    return HasCast(UnitCastingInfo, unit) or HasCast(UnitChannelInfo, unit)
end
Cast.IsCasting = IsCasting

-- UnitIsSpellTarget can still report the old target after a cast is kicked, so
-- a shown outline also hides itself as soon as its unit stops casting.
local function Watch(self, elapsed)
    self.elapsed = (self.elapsed or 0) + elapsed
    if self.elapsed < 0.2 then return end
    self.elapsed = 0
    if not self.unit or not IsCasting(self.unit) then self:Hide() end
end

local function GetOutline(plate)
    local outline = outlines[plate]
    if outline then return outline end
    outline = CreateFrame("Frame", nil, plate)
    outline.lines = {}
    for i = 1, 4 do outline.lines[i] = outline:CreateTexture(nil, "OVERLAY") end
    outline:SetScript("OnUpdate", Watch)
    outline:Hide()
    outlines[plate] = outline
    return outline
end

local function Place(outline, plate)
    local db = DB()
    local thickness = tonumber(db.thickness) or 3
    local c = db.color or {}
    local cr, cg, cb = c.r or 1, c.g or 0.15, c.b or 0.15
    local bar = BarOf(plate)
    -- Layout only changes with the settings or the bar it is anchored to.
    if outline.placed and outline.bar == bar and outline.thickness == thickness
        and outline.cr == cr and outline.cg == cg and outline.cb == cb then
        return
    end
    outline.placed, outline.bar, outline.thickness = true, bar, thickness
    outline.cr, outline.cg, outline.cb = cr, cg, cb
    local top, bottom, left, right = unpack(outline.lines)
    for _, line in ipairs(outline.lines) do line:ClearAllPoints() end
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(thickness)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(thickness)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(thickness)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(thickness)
    for _, line in ipairs(outline.lines) do line:SetColorTexture(cr, cg, cb, 1) end
    local out = OUTSET + thickness - 1
    outline:ClearAllPoints()
    -- Anchoring to Blizzard's bar only reads it; fall back to the plate if refused.
    local placed = pcall(outline.SetPoint, outline, "TOPLEFT", bar, "TOPLEFT", -out, out)
    placed = placed and pcall(outline.SetPoint, outline, "BOTTOMRIGHT", bar, "BOTTOMRIGHT", out, -out)
    if not placed then
        outline:ClearAllPoints()
        outline:SetAllPoints(plate)
    end
    local ok, level = pcall(bar.GetFrameLevel, bar)
    if ok and Public(level) and type(level) == "number" then outline:SetFrameLevel(level + 4) end
end

-- The shared glow box (NameplateQuestMarks); nil targeted clears the cast.
local function Glow(unit, targeted)
    local Marks = addon.NameplateQuestMarks
    return Marks and Marks.SetCastTarget and Marks.SetCastTarget(unit, targeted) or false
end

-- Which alerts already played for the unit's current cast ([unit] = {cast=, kick=}).
local played = {}
-- Units currently casting at the player: the Inc sound plays for the first one only.
local atYou = {}
local function OthersAtYou(unit)
    for other in pairs(atYou) do
        if other ~= unit then return true end
    end
end

local function Play(event)
    local Sound = addon.Sound
    if Sound then Sound.Play(event) end
end

-- True when the unit's cast or channel can be interrupted and the game says so openly
-- (in some content the flag is secret; then no kick sound plays).
local function Interruptible(info, index, unit)
    local result = { pcall(info, unit) }
    if not result[1] then return false end
    local flag = result[index + 1]
    return Public(flag) and flag == false
end
local function Kickable(unit)
    local ok, isTarget = pcall(UnitIsUnit, unit, "target")
    if not ok or not Public(isTarget) or not isTarget then return false end
    -- UnitCastingInfo returns notInterruptible 8th, UnitChannelInfo 7th.
    return Interruptible(UnitCastingInfo, 8, unit) or Interruptible(UnitChannelInfo, 7, unit)
end

local function Hide(unit)
    played[unit], atYou[unit] = nil, nil
    local plate = PlateFor(unit)
    if plate and outlines[plate] then outlines[plate]:Hide() end
    Glow(unit, nil)
end

-- Shows the outline when this unit's current cast targets the player.
local function Update(unit)
    local plate = PlateFor(unit)
    if not plate then return end
    if not Enabled() then
        Hide(unit)
        return
    end
    -- Hostile casters only: friendly plates casting heals at you stay plain.
    local ok, hostile = pcall(UnitCanAttack, "player", unit)
    if ok and Public(hostile) and not hostile then
        Hide(unit)
        return
    end
    local readOk, targeted = pcall(UnitIsSpellTarget, unit, "player")
    if not readOk or not IsCasting(unit) then
        Hide(unit)
        return
    end
    local flags = played[unit]
    if not flags then flags = {}; played[unit] = flags end
    local isAtYou = Public(targeted) and targeted == true
    local kick = not flags.kick and Kickable(unit)
    if kick then flags.kick = true end
    if isAtYou and not flags.cast then
        flags.cast = true
        -- Kick replaces Inc for the same cast; Inc is for the first caster only.
        if not kick and not OthersAtYou(unit) then Play("cast") end
    end
    atYou[unit] = isAtYou or nil
    if kick then Play("kick") end
    if Glow(unit, targeted) then
        if outlines[plate] then outlines[plate]:Hide() end
        return
    end
    local outline = GetOutline(plate)
    outline.unit = unit
    Place(outline, plate)
    if Public(targeted) then
        outline:SetAlpha(1)
        outline:SetShown(targeted == true)
    elseif outline.SetAlphaFromBoolean then
        outline:Show()
        outline:SetAlphaFromBoolean(targeted, 1, 0)
    else
        outline:Hide()
    end
end

local START = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_EMPOWER_START",
    "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_TARGET", "NAME_PLATE_UNIT_ADDED" }
local STOP = { "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_STOP",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "NAME_PLATE_UNIT_REMOVED" }
-- Empower events exist on Retail only; registering an unknown event errors.
local function Valid(event)
    return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event)
end
local function OnStart(event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        local plate = PlateFor(unit)
        if plate then
            for token, previous in pairs(owned) do
                if previous == plate then owned[token] = nil end
            end
            if outlines[plate] then outlines[plate]:Hide() end
            owned[unit] = plate
        end
    end
    Update(unit)
end
local function OnStop(event, unit)
    if event == "NAME_PLATE_UNIT_REMOVED" and Public(unit) then
        local plate = owned[unit]
        owned[unit] = nil
        if plate and outlines[plate] then outlines[plate]:Hide() end
        local Marks = addon.NameplateQuestMarks
        if Marks and Marks.ClearPlate then Marks.ClearPlate(plate) end
    end
    Hide(unit)
end

-- Spell-cast events fire for every unit token; nameplate tokens are filtered in
-- PlateFor (the same events also fire under each enemy's nameplate token).
local registered = false
local function SyncEvents()
    local want = Enabled() and true or false
    if want == registered then return end
    registered = want
    local bus = addon.EventBus
    for _, event in ipairs(START) do
        if not Valid(event) then
        elseif want then bus.Register(event, OnStart, "NameplateCastTarget") else bus.Unregister(event, OnStart) end
    end
    for _, event in ipairs(STOP) do
        if not Valid(event) then
        elseif want then bus.Register(event, OnStop, "NameplateCastTarget") else bus.Unregister(event, OnStop) end
    end
end

function Cast.UpdateSettings()
    SyncEvents()
    for _, outline in pairs(outlines) do outline:Hide() end
    local Marks = addon.NameplateQuestMarks
    if Marks and Marks.ClearCastTargets then Marks.ClearCastTargets() end
    if Enabled() then
        -- By unit token: Forever plates carry no namePlateUnitToken.
        for i = 1, 40 do addon.EventBus.Call(Update, "nameplate" .. i) end
    end
end

addon.EventBus.Register("PLAYER_LOGIN", Cast.UpdateSettings, "NameplateCastTarget")
