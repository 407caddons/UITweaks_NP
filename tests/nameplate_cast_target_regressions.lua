-- Run from the addon root. Outline on enemy nameplates casting at the player.
local secret = {}
issecretvalue = function(v) return rawequal(v, secret) end
local target, hostile = {}, {}
UnitIsSpellTarget = function(unit, who) assert(who == "player"); return target[unit] end
UnitCanAttack = function(_, unit) return hostile[unit] ~= false end
local casting = {}
UnitCastingInfo = function(unit) return casting[unit] end
UnitChannelInfo = function() return nil end
unpack = unpack or table.unpack
local valid = { UNIT_SPELLCAST_EMPOWER_START = false, UNIT_SPELLCAST_EMPOWER_STOP = false }
C_EventUtils = { IsEventValid = function(e) return valid[e] ~= false end }
local function region()
    return setmetatable({ shown = false }, { __index = function(t, k)
        local f
        if k == "Show" then f = function(s) s.shown = true end
        elseif k == "Hide" then f = function(s) s.shown = false end
        elseif k == "SetShown" then f = function(s, v) s.shown = v end
        elseif k == "SetAlpha" then f = function(s, a) s.alpha = a end
        elseif k == "SetAlphaFromBoolean" then f = function(s, v, a, b) s.alpha = "bool"; s.bool = v end
        elseif k == "SetScript" then f = function(s, name, fn) rawset(s, "on" .. name, fn) end
        elseif k == "CreateTexture" then f = function() return region() end
        elseif k == "GetFrameLevel" then f = function() return 5 end
        elseif k == "IsForbidden" then f = function() return false end
        else f = function() end end
        rawset(t, k, f); return f
    end })
end
local created = {} -- plate -> outline frame
CreateFrame = function(_, _, parent) local f = region(); f.parent = parent; if parent then created[parent] = f end; return f end
local plates = {}
for i = 1, 3 do
    local p = region(); p.namePlateUnitToken = "nameplate" .. i
    p.UnitFrame = region(); p.UnitFrame.healthBar = region(); p.UnitFrame.healthBar.GetObjectType = function() return "StatusBar" end
    plates["nameplate" .. i] = p
end
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end,
    GetNamePlates = function() return { plates.nameplate1, plates.nameplate2, plates.nameplate3 } end }
LunaNameplatesDB = { castTarget = { enabled = true, color = { r = 1, g = 0, b = 0 }, thickness = 3 } }
local handlers = {}
local addon = { EventBus = { Call = function(fn, ...) fn(...); return true end,
    Register = function(e, cb) handlers[e] = cb end,
    Unregister = function(e) handlers[e] = nil end } }
assert(loadfile("utils/Secret.lua"))("t", addon)
assert(loadfile("NameplateCastTarget.lua"))("t", addon)
handlers.PLAYER_LOGIN()
assert(handlers.UNIT_SPELLCAST_START and handlers.UNIT_SPELLCAST_STOP and handlers.UNIT_TARGET)
assert(not handlers.UNIT_SPELLCAST_EMPOWER_START, "events missing on this client are skipped")
target.nameplate1, casting.nameplate1, casting.nameplate2 = true, "Fireball", "Heal"
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate1")
local o = created[plates.nameplate1]
assert(o and o.shown and o.alpha == 1, "cast at me shows the outline")
handlers.UNIT_SPELLCAST_STOP("UNIT_SPELLCAST_STOP", "nameplate1")
assert(not o.shown, "cast end hides it")
target.nameplate1 = false
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate1")
assert(not o.shown, "cast at someone else stays plain")
target.nameplate1 = secret
handlers.UNIT_SPELLCAST_CHANNEL_START("UNIT_SPELLCAST_CHANNEL_START", "nameplate1")
assert(o.shown and o.alpha == "bool" and o.bool == secret, "secret answer goes through SetAlphaFromBoolean")
target.nameplate2, hostile.nameplate2 = true, false
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate2")
assert(not created[plates.nameplate2] or not created[plates.nameplate2].shown, "friendly casters ignored")
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "target")
assert(not created[plates.target], "non-nameplate tokens ignored")
LunaNameplatesDB.castTarget.enabled = false
addon.NameplateCastTarget.UpdateSettings()
assert(not o.shown and not handlers.UNIT_SPELLCAST_START, "disabling hides outlines and unregisters")
-- Kick: the game may still report the old target; no cast in progress means no outline.
LunaNameplatesDB.castTarget.enabled = true
addon.NameplateCastTarget.UpdateSettings()
target.nameplate1, casting.nameplate1 = true, "Fireball"
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate1")
assert(o.shown)
casting.nameplate1 = nil
handlers.UNIT_TARGET("UNIT_TARGET", "nameplate1")
assert(not o.shown, "stale spell target after a kick must not re-show the outline")
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate1"); assert(not o.shown)
casting.nameplate1 = secret
handlers.UNIT_SPELLCAST_START("UNIT_SPELLCAST_START", "nameplate1")
assert(o.shown, "secret cast name still counts as casting")
-- Watchdog: a shown outline hides itself once the unit stops casting.
casting.nameplate1 = nil
rawset(o, "elapsed", 0) -- the stub frame answers unknown keys with functions
o.onOnUpdate(o, 0.1); assert(o.shown, "throttled")
o.onOnUpdate(o, 0.15); assert(not o.shown, "watchdog hides the outline once the cast ends")
print("PASS cast-target outline: shows/hides on cast, ignores other targets, friendlies and non-plate tokens, secret-safe, skips unknown events")
