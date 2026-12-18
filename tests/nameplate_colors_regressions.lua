function wipe(t)for k in pairs(t)do t[k]=nil end end
local handlers = {}
local function Fire(event, ...)
    for _, fn in ipairs(handlers[event] or {}) do fn(event, ...) end
end
local addon = {EventBus={ Call = function(fn, ...) fn(...); return true end, Register=function(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
end}, ConfigHelpers={}}
-- Minimal frame stub: Show() queues the coalesced refresh, Pump() runs it.
local frames = {}
function CreateFrame()
    local f = {shown=false}
    function f:Show() self.shown=true end
    function f:Hide() self.shown=false end
    function f:SetScript(_, fn) self.onUpdate=fn end
    frames[#frames+1] = f
    return f
end
local function Pump()
    for _, f in ipairs(frames) do
        if f.shown and f.onUpdate then f.onUpdate(f, 1) end
    end
end
local secret = {}
function issecretvalue(v) return v == secret end
local combat, attackable, isPlayer = false, true, false
local roles, threat = {player="TANK",party1="TANK"}, {}
function UnitCanAttack() return attackable end
function UnitIsPlayer() return isPlayer end
function UnitAffectingCombat() return combat end
local reaction = 2 -- hostile
function UnitReaction() return reaction end
local tapDenied=false
function UnitIsTapDenied() return tapDenied end
function UnitGroupRolesAssigned(u) return roles[u] or "DAMAGER" end
function UnitThreatSituation(u) return threat[u] end
function GetNumSubgroupMembers() return 2 end
function GetNumGroupMembers() return 3 end
local raid=false
function IsInRaid() return raid end
function UnitIsUnit(a,b) return a==b end
local hook
local nativeAllowed=false
local nativeCalls=0
function hooksecurefunc(_, f) hook=f end
LunaUITweaksAPI={RegisterConfigPanel=function(key,_,_,setup)
    assert(key=="nameplateColors"); assert(type(setup)=="function")
end}
local bar={color={.5,.5,.5},r=.5,g=.5,b=.5,SetStatusBarColor=function(self,r,g,b) self.color={r,g,b} end}
bar.GetStatusBarColor=function(self) return table.unpack(self.color) end
local frame={unit="nameplate1",healthBar=bar,IsForbidden=function() return false end}
local plate={UnitFrame=frame,IsForbidden=function() return false end}
C_NamePlate={
    GetNamePlateForUnit=function(u) assert(u:match("^nameplate%d+$"),"invalid token"); if u=="nameplate1" then return plate end end,
    GetNamePlates=function() return {plate} end,
}
function CompactUnitFrame_UpdateHealthColor(f)
    assert(nativeAllowed, "addon must never invoke native updater")
    nativeCalls=nativeCalls+1
    f.healthBar.r,f.healthBar.g,f.healthBar.b=.5,.5,.5
    f.healthBar:SetStatusBarColor(.5,.5,.5)
    if hook then hook(f) end
end
LunaNameplatesDB={
    enabled=true,idle={r=.65,g=.55,b=.18},noTank={r=.85,g=.2,b=.2},selfThreat={r=1,g=.5,b=.1},
    otherTank={r=.25,g=.5,b=.9},selfTank={r=.25,g=.75,b=.35},
}
assert(loadfile('utils/Secret.lua'))('test',addon)
assert(loadfile("NameplateColors.lua"))("LunaUITweaks",addon)
local c=addon.NameplateColors
c.Refresh()
local function NativeUpdate(f)
    nativeAllowed=true;CompactUnitFrame_UpdateHealthColor(f);nativeAllowed=false
end
NativeUpdate(frame)
local function Expect(key)
    -- Tests change roles/group in place; the game fires these events for that.
    Fire("PLAYER_ROLES_ASSIGNED"); Pump()
    assert(c.State("nameplate1")==key, "unexpected state: "..tostring((c.State("nameplate1"))))
    c.Refresh()
    local expected=key and LunaNameplatesDB[key].r or .5
    assert(bar.color[1]==expected,"wrong colour")
end
Expect("idle")
LunaNameplatesDB.idleNeutral={r=.9,g=.82,b=.45}
reaction=4; Expect("idleNeutral")
combat=true; Expect("noTank") -- in combat, neutral mobs use the normal threat colours
combat=false; reaction=2
combat=true
Expect("noTank")
threat.player=3; Expect("selfTank")
threat.player=2; Expect("selfTank")
threat.player=1;threat.party1=3;Expect("otherTank")
roles.player="DAMAGER";threat.player=3;threat.party1=0;Expect("selfThreat") -- non-tank with threat beats no-tank
threat.player=0;threat.party1=secret;Expect(nil) -- player not holding: other tanks decide
threat.party1=3;Expect("otherTank")
roles.party1=secret;Expect(nil)
roles.party1="TANK";threat.party1=nil;Expect("noTank")
combat=secret;Expect(nil)
combat=false;isPlayer=true;Expect(nil)
isPlayer=false;attackable=false;Expect(nil)
attackable=true
LunaNameplatesDB.enabled=false;c.Refresh();assert(bar.color[1]==.5)
LunaNameplatesDB.enabled=true;c.Refresh();assert(bar.color[1]==.65)
LunaNameplatesDB.idle.r=.4;c.Refresh();assert(bar.color[1]==.4)
frame.unit=secret;bar:SetStatusBarColor(.5,.5,.5);c.Refresh();assert(bar.color[1]==.5)
frame.unit="nameplate1"
-- Shared hooks must reject all non-nameplate units before API lookup.
for _,unit in ipairs({"arena1","party1","raid1","player","target"}) do
    hook({unit=unit,IsForbidden=frame.IsForbidden})
end
local old=plate.UnitFrame
plate.UnitFrame={unit="nameplate1",healthBar=bar,IsForbidden=frame.IsForbidden}
hook(old);assert(bar.color[1]==.5,"must not recolour a different frame")
plate.UnitFrame=old
raid=true;combat=true;roles.raid1="TANK";threat.raid1=3;Expect("otherTank")
-- Native events refresh the restoration colour, including opaque components.
NativeUpdate(frame)
local opaque=secret
bar.r=opaque;bar.g=.3;bar.b=.4;hook(frame)
LunaNameplatesDB.enabled=false;c.Refresh();assert(bar.color[1]==opaque)
LunaNameplatesDB.enabled=true
combat=false;NativeUpdate(frame);assert(bar.color[1]==.4)
local before=nativeCalls
c.Refresh();assert(nativeCalls==before)
print("Nameplate colours regressions passed")

raid=false;combat=true;threat.party1=0;threat.raid1=0;threat.player=3
roles.player="NONE"
local specRole="TANK"
GetSpecialization=function() return 1 end
GetSpecializationInfo=function() return 250,"Blood",nil,nil,specRole end
Expect("selfTank")
specRole="DAMAGER";Expect("selfThreat")
roles.player="DAMAGER";specRole="TANK";Expect("selfThreat")
roles.player="NONE";roles.party1="NONE";threat.party1=3;threat.player=0;Expect("noTank")
roles.player=secret;threat.player=3;Expect("selfTank")
addon.Client={isForever=true};Expect(nil)
addon.Client=nil;roles.player="NONE"
C_SpecializationInfo={GetSpecialization=function() return 1 end,GetSpecializationInfo=GetSpecializationInfo}
GetSpecialization=nil;GetSpecializationInfo=nil
Expect("selfTank")
print("PASS player spec fallback, explicit-role priority, other-player roles, secret role and Forever guard")

roles.player=secret
C_SpecializationInfo.GetSpecializationInfo=function() return nil end
Expect(nil)
print("PASS inaccessible assigned role remains unknown when spec data is unavailable")

-- Event routing: enemy-unit events recolour that plate immediately; group
-- threat events are coalesced into one full refresh on the next frame.
roles.player="TANK"; C_SpecializationInfo=nil
combat=true; threat.player=3; Expect("selfTank")
threat.player=0; roles.party1="TANK"; threat.party1=0
Fire("PLAYER_ROLES_ASSIGNED"); Pump(); assert(bar.color[1]==.85, "noTank after role change")
threat.party1=3
Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); assert(bar.color[2]==.5, "enemy event must recolour its plate")
threat.party1=0; threat.player=3
Fire("UNIT_THREAT_SITUATION_UPDATE", "player"); assert(bar.color[2]==.5, "group threat event is deferred")
Pump(); assert(bar.color[2]==.75, "deferred refresh applies selfTank")
Fire("UNIT_FLAGS", "party1") -- not an enemy plate: ignored, no lookup
Fire("UNIT_THREAT_LIST_UPDATE", secret) -- secret unit token: ignored
-- Role changes are picked up through the roster/role events.
threat.player=0; roles.party1="DAMAGER"; threat.party1=3
Fire("GROUP_ROSTER_UPDATE"); Pump(); assert(c.State("nameplate1")=="noTank")
print("PASS nameplate event routing, coalescing and candidate rebuild")

-- A mob tagged by someone else is grey, whatever the threat; untagged mobs colour normally again.
combat=true; tapDenied=true
Fire("UNIT_THREAT_LIST_UPDATE","nameplate1")
assert(c.State("nameplate1")=="tapped" and bar.color[1]==.55 and bar.color[2]==.55,"tapped mob is grey")
tapDenied=false; Fire("UNIT_THREAT_LIST_UPDATE","nameplate1")
assert(c.State("nameplate1")=="noTank" and bar.color[1]==.85,"threat colour returns when no longer tapped")
print("PASS tapped nameplates are grey")

-- Disabling restores native colours once, then event/native paths are inert.
LunaNameplatesDB.enabled=false;c.Refresh()
local lookups,enumerations=0,0
local lookup,enumerate=C_NamePlate.GetNamePlateForUnit,C_NamePlate.GetNamePlates
C_NamePlate.GetNamePlateForUnit=function(...)lookups=lookups+1;return lookup(...)end
C_NamePlate.GetNamePlates=function(...)enumerations=enumerations+1;return enumerate(...)end
for i=1,20 do
    Fire("UNIT_THREAT_SITUATION_UPDATE","player")
    Fire("UNIT_FLAGS","nameplate1")
    Fire("GROUP_ROSTER_UPDATE")
    NativeUpdate(frame)
end
Pump();c.Refresh()
assert(lookups==0 and enumerations==0,"disabled feature must not look up or enumerate plates")
LunaNameplatesDB.enabled=true;combat=false;c.Refresh()
assert(bar.color[1]==.4,"re-enable must immediately recolour from fresh native cache")
print("PASS disabled nameplates restore once, skip all plate work, and resume on enable")
