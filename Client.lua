local _, addon = ...
-- Retail vs WoW Forever (Camelot, interface 16xxx), the same test Luna's own compat/Client.lua uses.
local _, build, _, interface = GetBuildInfo()
local Client = {isForever = type(interface) == "number" and interface >= 16000 and interface < 17000,
    interface = interface, build = build}
Client.flavor = Client.isForever and "forever" or "retail"
addon.Client = Client
