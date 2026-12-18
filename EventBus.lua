local _, addon = ...
-- Small event dispatcher with the same calls as Luna's EventBus, so the nameplate modules run
-- unchanged. Callbacks get (event, ...). The listener lists are copied on change, so a callback
-- may register or unregister (even itself) while an event is being delivered.
local Bus = {}
addon.EventBus = Bus

local listeners = {} -- [event] = array of callbacks

-- Runs one listener; an error is reported through the normal error handler and the
-- remaining listeners for the event still run.
local reported = {}
function Bus.ReportError(err)
    local key = tostring(err)
    local now = GetTime and GetTime() or 0
    if reported[key] and now - reported[key] < 5 then return end
    reported[key] = now
    if geterrorhandler then
        local ok, handler = pcall(geterrorhandler)
        if ok and type(handler) == "function" then pcall(handler, err) end
    end
end
function Bus.Call(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then Bus.ReportError(err) end
    return ok
end
local Call = Bus.Call

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do Call(list[i], event, ...) end
end)

local function Without(list, callback)
    local out = {}
    for _, fn in ipairs(list) do if fn ~= callback then out[#out + 1] = fn end end
    return out
end

-- moduleName is accepted for compatibility (Luna uses it for its profiler) and ignored.
function Bus.Register(event, callback)
    local list = listeners[event]
    if list then
        for _, fn in ipairs(list) do if fn == callback then return end end
    else
        -- An event this client does not know (e.g. a 12.0-only one on Forever) raises
        -- an error; skip it so the registrations after it still happen.
        if not pcall(frame.RegisterEvent, frame, event) then return end
        list = {}
    end
    local out = {}
    for i, fn in ipairs(list) do out[i] = fn end
    out[#out + 1] = callback
    listeners[event] = out
end

-- Unit events: one frame per event and unit, so only the listed units are delivered.
local unitEvents = {} -- ["EVENT\0unit"] = {frame = f, list = {callbacks}, event = event, unit = unit}

function Bus.RegisterUnitEvent(event, units, callback)
    for _, unit in ipairs(type(units) == "table" and units or { units }) do
        local key = event .. "\0" .. unit
        local entry = unitEvents[key]
        if not entry then
            local f = CreateFrame("Frame")
            if pcall(f.RegisterUnitEvent, f, event, unit) then
                entry = { list = {}, event = event, unit = unit, frame = f }
                f:SetScript("OnEvent", function(_, name, ...)
                    local list = entry.list
                    for i = 1, #list do Call(list[i], name, ...) end
                end)
                unitEvents[key] = entry
            end
        end
        local found = not entry
        if entry then
            for _, fn in ipairs(entry.list) do if fn == callback then found = true end end
        end
        if not found then
            local out = {}
            for i, fn in ipairs(entry.list) do out[i] = fn end
            out[#out + 1] = callback
            entry.list = out
        end
    end
end

-- units == nil removes the callback from every unit of that event.
function Bus.UnregisterUnitEvent(event, units, callback)
    local wanted
    if units ~= nil then
        wanted = {}
        for _, unit in ipairs(type(units) == "table" and units or { units }) do wanted[unit] = true end
    end
    for key, entry in pairs(unitEvents) do
        if entry.event == event and (not wanted or wanted[entry.unit]) then
            entry.list = Without(entry.list, callback)
            if #entry.list == 0 then
                entry.frame:UnregisterAllEvents()
                unitEvents[key] = nil
            end
        end
    end
end

-- Also removes the callback's unit-filtered registrations, like Luna's.
function Bus.Unregister(event, callback)
    Bus.UnregisterUnitEvent(event, nil, callback)
    local list = listeners[event]
    if not list then return end
    list = Without(list, callback)
    if #list == 0 then
        listeners[event] = nil
        frame:UnregisterEvent(event)
    else
        listeners[event] = list
    end
end
