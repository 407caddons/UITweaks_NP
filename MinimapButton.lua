local _, addon = ...
if addon.disabled then return end

-- A minimap button that opens the settings window. Luna's UI Tweaks has its own button and
-- its own settings tab, so when it is installed this addon creates none.
-- Position (an angle in degrees) and the hidden flag live in LunaNameplatesDB.minimap.

local function LunaInstalled()
    if _G.LunaUITweaks or _G.LunaUITweaksAPI then return true end
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return isLoaded and isLoaded("LunaUITweaks") and true or false
end

local button

local function Settings()
    local db = LunaNameplatesDB
    if type(db) ~= "table" then return end
    if type(db.minimap) ~= "table" then db.minimap = {} end
    local m = db.minimap
    if type(m.angle) ~= "number" or m.angle ~= m.angle then m.angle = 215 end
    return m
end

local function Place()
    local m = Settings()
    if not button or not m then return end
    local radius = Minimap:GetWidth() / 2 + 5
    local rad = math.rad(m.angle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

local function DragUpdate()
    local m = Settings()
    if not m then return end
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    if not mx or not scale or scale == 0 then return end
    m.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
    Place()
end

local function Create()
    if button then return end
    button = CreateFrame("Button", "LunaNameplatesMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture("Interface\\Icons\\Ability_Warrior_DefensiveStance")
    icon:SetTexCoord(.08, .92, .08, .92)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function() addon.ToggleWindow() end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Luna's Nameplates")
        GameTooltip:AddLine("Click: open settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Shows or hides the button; creates it only when Luna's UI Tweaks is absent.
function addon.UpdateMinimapButton()
    local m = Settings()
    if not m or LunaInstalled() or not Minimap then return end
    if m.hide then
        if button then button:Hide() end
        return
    end
    Create()
    Place()
    button:Show()
end

function addon.ToggleMinimapButton()
    local m = Settings()
    if not m then return end
    if LunaInstalled() then
        print("|cff00ff96Luna Nameplates:|r Luna's UI Tweaks provides the minimap button.")
        return
    end
    m.hide = not m.hide or nil
    addon.UpdateMinimapButton()
    print("|cff00ff96Luna Nameplates:|r minimap button " .. (m.hide and "hidden. /lnp minimap shows it again." or "shown."))
end

addon.EventBus.Register("PLAYER_LOGIN", function() addon.UpdateMinimapButton() end, "MinimapButton")
