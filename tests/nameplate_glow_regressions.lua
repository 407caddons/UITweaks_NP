-- Run from the repository root. Shared nameplate glow (NameplateQuestMarks +
-- NameplateCastTarget): one box per plate using Blizzard's selection-border art;
-- red while the cast targets you, else the quest colour, else none. On your
-- target Blizzard's own border is tinted instead and restored afterwards.
local SECRET = setmetatable({}, { __name = "secret" })
function issecretvalue(v) return v == SECRET end
local all = {}
local function Region()
    local r = { shown = false, alpha = 1, points = {}, children = {} }
    function r:SetAllPoints(t) self.allPoints = t end
    function r:GetObjectType() return "Texture" end
    function r:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function r:ClearAllPoints() self.points = {}; self.allPoints = nil end
    function r:SetSize(w, h) self.w, self.h = w, h end
    function r:SetHeight() end
    function r:SetWidth() end
    function r:SetFrameLevel(l) self.level = l end
    function r:SetColorTexture(...) self.color = { ... } end
    function r:SetAtlas(a) self.atlas = a end
    function r:SetText(t) self.text = t end
    function r:Show() self.shown = true end
    function r:Hide() self.shown = false end
    function r:IsShown() return self.shown end
    function r:SetShown(v) assert(type(v) == "boolean", "SetShown needs a public boolean"); self.shown = v end
    function r:SetAlpha(a) self.alpha = a end
    function r:SetAlphaFromBoolean(v, t, f) self.alpha = (v == SECRET) and "secret" or (v and t or f) end
    function r:SetDesaturated(v) self.desat = v end
    function r:SetVertexColor(cr, cg, cb) self.vc = { cr, cg, cb } end
    function r:SetVertexColorFromBoolean(v, on, off) self.vc = "fromBoolean"; self.vcOn, self.vcOff = on, off end
    function r:GetEffectiveScale() return 1 end
    function r:GetFrameLevel() return 2 end
    function r:SetScript(k, fn) self["on" .. k] = fn end
    function r:CreateTexture() local t = Region(); self.children[#self.children + 1] = t; return t end
    function r:CreateFontString() return Region() end
    return r
end
function CreateFrame(_, _, parent)
    local f = Region(); f.parent = parent
    all[#all + 1] = f
    if parent then parent.children[#parent.children + 1] = f end
    return f
end
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function GetTime() return 0 end

local plates = {}
local function Plate(unit)
    local sel = Region()
    sel.GetAtlas = function() return "UI-HUD-CoolDownManager-Selected-yellow" end
    sel.GetWidth = function() return 218 end; sel.GetHeight = function() return 25 end
    local hb = Region(); hb.selectedBorder = sel; hb.GetEffectiveScale = function() return 0.64 end
    local container = Region(); container.healthBar = hb
    local p = Region()
    local badge = Region(); badge.selectedBorder = Region(); badge.IsForbidden = function() return false end
    p.UnitFrame = { HealthBarsContainer = container, PlayerLevelDiffFrame = badge, IsForbidden = function() return false end }
    function p:IsForbidden() return false end
    p.sel, p.container, p.badgeSel = sel, container, badge.selectedBorder
    plates[unit] = p
    return p
end
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end,
    GetNamePlates = function() local l = {} for _, p in pairs(plates) do l[#l + 1] = p end return l end }
local tooltip = {}
Enum = { TooltipDataLineType = { QuestObjective = 8 } }
C_TooltipInfo = { GetUnit = function(u) return { lines = tooltip[u] or {} } end }
local objectives = { { text = "Boar slain: 3/8", type = "monster", finished = false } }
C_QuestLog = { GetNumQuestLogEntries = function() return 1 end, GetInfo = function() return { questID = 1, isOnMap = true } end,
    GetQuestObjectives = function() return objectives end }
function UnitIsPlayer() return false end
function IsInInstance() return false, "none" end
local target
function UnitIsUnit(a, b) return b == "target" and a == target end
local casting, spellTarget = {}, {}
function UnitCastingInfo(u) return casting[u] end
function UnitChannelInfo() return nil end
function UnitIsSpellTarget(u) return spellTarget[u] end
function UnitCanAttack() return true end

local handlers = {}
local function Bus(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end
local addon = { Font = function(n) return "GameFont" .. n end, EventBus = { Call = function(fn, ...) fn(...); return true end,  Register = Bus, Unregister = function() end, RegisterUnitEvent = Bus, UnregisterUnitEvent = function() end } }
local function Fire(event, ...) for _, fn in ipairs(handlers[event] or {}) do fn(event, ...) end end
LunaNameplatesDB = {
    questMarks = { enabled = true, icon = true, border = true, progress = true, size = 20, anchor = "RIGHT",
        borderColor = { r = 0.8, g = 0.3, b = 1, a = 1 } },
    castTarget = { enabled = true, color = { r = 1, g = 0.15, b = 0.15, a = 1 }, thickness = 3 } }
assert(loadfile("utils/Secret.lua"))("test", addon)
assert(loadfile("NameplateQuestMarks.lua"))("test", addon)
assert(loadfile("NameplateCastTarget.lua"))("test", addon)
local Marks, Cast = addon.NameplateQuestMarks, addon.NameplateCastTarget
Marks.UpdateSettings(); Cast.UpdateSettings()
-- Next game frame: runs the modules' active timers (parentless shown frames), as the client does.
local function Pump()
    for _, f in ipairs(all) do
        if not f.parent and f.shown and f.onOnUpdate then f.onOnUpdate(f, 1) end
    end
end
local function TargetChanged() Fire("PLAYER_TARGET_CHANGED"); Pump() end
local function GlowOf(p) for _, c in ipairs(p.children) do if c.art then return c end end end
local function Near(a, b) return math.abs(a - b) < 1e-6 end
local PURPLE, RED = { 0.8, 0.3, 1 }, { 1, 0.15, 0.15 }
local function Is(vc, c) return type(vc) == "table" and Near(vc.r or vc[1], c[1]) and Near(vc.g or vc[2], c[2]) and Near(vc.b or vc[3], c[3]) end
local function Plain(sel) return sel.desat ~= true and (sel.vc == nil or Is(sel.vc, { 1, 1, 1 })) end

-- Quest mob, not targeted: Luna's purple copy of Blizzard's art.
local boar = Plate("nameplate1")
tooltip.nameplate1 = { { type = 8, leftText = "Boar slain: 3/8" } }
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
local g = GlowOf(boar)
assert(g and g.shown and g.art.shown and g.art.atlas == "UI-HUD-CoolDownManager-Selected-yellow", "quest glow drawn")
assert(g.art.points[1][2] == boar.container and Near(g.art.w, 218 * 0.64), "same centre and size as Blizzard's border")
assert(g.art.desat and Is(g.art.vc, PURPLE) and g.art.alpha == 1, "quest colour")
assert(Plain(boar.sel), "Blizzard's border untouched when not targeted")

-- Casting at you: same box turns red; cast ends: back to purple.
casting.nameplate1, spellTarget.nameplate1 = "Fireball", true
Fire("UNIT_SPELLCAST_START", "nameplate1")
assert(g.art.shown and Is(g.art.vc, RED), "cast at you overrides to red")
local cnt = 0; for _, c in ipairs(boar.children) do if c.art then cnt = cnt + 1 end end
assert(cnt == 1, "one shared box per plate")
casting.nameplate1 = nil
Fire("UNIT_SPELLCAST_STOP", "nameplate1")
assert(g.art.shown and Is(g.art.vc, PURPLE), "back to purple after the cast")

-- Your target: Luna's copy hidden, Blizzard's own border tinted purple / red.
target = "nameplate1"; TargetChanged()
assert(not g.art.shown and boar.sel.desat and Is(boar.sel.vc, PURPLE), "target: Blizzard border tinted purple")
assert(boar.badgeSel.desat and Is(boar.badgeSel.vc, PURPLE), "level border tinted too")
casting.nameplate1 = "Fireball"; Fire("UNIT_SPELLCAST_START", "nameplate1")
assert(not g.art.shown and Is(boar.sel.vc, RED) and Is(boar.badgeSel.vc, RED), "target casting at you: red (bar and level)")
casting.nameplate1 = nil; Fire("UNIT_SPELLCAST_STOP", "nameplate1")
assert(Is(boar.sel.vc, PURPLE), "target back to purple")
target = nil; TargetChanged()
assert(g.art.shown and Plain(boar.sel) and Plain(boar.badgeSel), "deselect: Luna copy again, Blizzard borders restored")

-- Non-quest mob: nothing until it casts at you, then a red box; not at you: none.
local wolf = Plate("nameplate2")
Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
assert(not GlowOf(wolf) or not GlowOf(wolf).shown, "no glow on a plain mob")
casting.nameplate2, spellTarget.nameplate2 = "Bite", false
Fire("UNIT_SPELLCAST_START", "nameplate2")
assert(not GlowOf(wolf) or not GlowOf(wolf).shown, "cast at someone else: no glow")
spellTarget.nameplate2 = true; Fire("UNIT_SPELLCAST_START", "nameplate2")
local wg = GlowOf(wolf)
assert(wg.shown and wg.art.shown and Is(wg.art.vc, RED) and wg.art.alpha == 1, "plain mob casting at you: red box")
-- Targeted plain mob casting at you: Blizzard's yellow art with a red vertex (not desaturated).
target = "nameplate2"; TargetChanged()
assert(not wg.art.shown and wolf.sel.desat == false and Is(wolf.sel.vc, RED), "target plain mob: Blizzard border red")
-- Kicked without a stop event: the watch clears it.
casting.nameplate2 = nil; wg.onOnUpdate(wg, 0.3)
assert(not wg.shown and Plain(wolf.sel) and Plain(wolf.badgeSel), "cast gone: glow off, Blizzard borders restored")
target = nil; TargetChanged()

-- Secret cast target (combat): colour and visibility from the boolean, never branched on.
casting.nameplate2, spellTarget.nameplate2 = "Bite", SECRET
Fire("UNIT_SPELLCAST_START", "nameplate2")
assert(wg.shown and wg.art.vc == "fromBoolean" and wg.art.alpha == "secret", "secret: plain mob box via FromBoolean")
casting.nameplate1, spellTarget.nameplate1 = "Fireball", SECRET
Fire("UNIT_SPELLCAST_START", "nameplate1")
assert(g.art.vc == "fromBoolean" and g.art.alpha == 1 and Is(g.art.vcOff, PURPLE), "secret: quest box red/purple via FromBoolean")
casting.nameplate1, casting.nameplate2 = nil, nil
Fire("UNIT_SPELLCAST_STOP", "nameplate1"); Fire("UNIT_SPELLCAST_STOP", "nameplate2")

-- Plate released, or features off: Blizzard's border always restored.
target = "nameplate1"; TargetChanged(); assert(boar.sel.desat)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
assert(Plain(boar.sel) and Plain(boar.badgeSel) and not g.shown, "released plate restored")
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); TargetChanged(); assert(boar.sel.desat)
LunaNameplatesDB.questMarks.border = false; Marks.UpdateSettings()
assert(Plain(boar.sel) and not g.shown, "outline off restores")
LunaNameplatesDB.questMarks.border = true; Marks.UpdateSettings(); assert(boar.sel.desat)
LunaNameplatesDB.questMarks.enabled = false; Marks.UpdateSettings()
assert(Plain(boar.sel) and Plain(boar.badgeSel) and not g.shown, "quest marks off restores")
-- Casts still glow with quest marks off.
target = nil; TargetChanged()
casting.nameplate1, spellTarget.nameplate1 = "Fireball", true; Fire("UNIT_SPELLCAST_START", "nameplate1")
assert(g.shown and g.art.shown and Is(g.art.vc, RED), "cast glow without quest marks")
LunaNameplatesDB.castTarget.enabled = false; Cast.UpdateSettings()
assert(not g.shown, "cast target off clears the glow")
print("PASS shared nameplate glow: quest purple, cast red override, Blizzard border tint/restore, secret-safe")
