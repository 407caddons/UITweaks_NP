local addonName, addon = ...
if addon.disabled then return end

-- Settings page. The same builder serves two hosts: this addon's own window (/lunanameplates,
-- also under Settings > AddOns) and, when Luna's UI Tweaks is installed, a "Nameplates" tab in
-- Luna's config window. Controls keep a refresh function so Reset Defaults can update them.

local MINT = { .35, .9, .76 }
local instances = 0

-- Returns a function that runs fn once, `delay` seconds after its last call. Colour
-- pickers and sliders change many times a second while dragged; each apply rescans plates.
local function Debounced(fn, delay)
    local frame, wait = CreateFrame("Frame"), 0
    frame:Hide()
    frame:SetScript("OnUpdate", function(self, elapsed)
        wait = wait - (elapsed or 0)
        if wait > 0 then return end
        self:Hide()
        fn()
    end)
    return function()
        wait = delay
        frame:Show()
    end
end

-- The page is taller than both hosts, so it scrolls. Returns the frame to build on.
local PAGE_HEIGHT = 805
local function ScrollContent(host)
    local scroll = CreateFrame("ScrollFrame", nil, host, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT", -28, 0)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(624, PAGE_HEIGHT)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(_, width) content:SetWidth(math.max(1, width)) end)
    return content
end

local function BuildPage(host, opts)
    opts = opts or {}
    local panel = ScrollContent(host)
    instances = instances + 1
    local id = instances
    local Colors, Marks, Cast = addon.NameplateColors, addon.NameplateQuestMarks, addon.NameplateCastTarget
    local ThreatText = addon.NameplateThreatText
    local RefreshColorsSoon = Debounced(function() Colors.Refresh() end, 0.15)
    local db = LunaNameplatesDB
    local refreshers = {}
    -- Reset Defaults replaces the sub-tables, so they are looked up on every access.
    local function Section(name)
        return setmetatable({}, {
            __index = function(_, key) return db[name][key] end,
            __newindex = function(_, key, value) db[name][key] = value end,
        })
    end

    local function Font(name) return addon.Font(name) end
    local function Text(text, template, x, y, width)
        local fs = panel:CreateFontString(nil, "ARTWORK", Font(template))
        fs:SetPoint("TOPLEFT", x, y)
        if width then fs:SetWidth(width); fs:SetJustifyH("LEFT") end
        fs:SetText(text)
        return fs
    end
    local function Header(text, y)
        local header = Text(text, "NormalLarge", 16, y)
        header:SetTextColor(unpack(MINT))
        local line = panel:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
        line:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
        line:SetHeight(1)
        line:SetColorTexture(.5, .5, .5, .5)
    end
    local function Note(text, y, x, width)
        return Text(text, "HighlightSmall", x or 20, y, width or 540)
    end
    local function Check(text, x, y, get, set)
        local check = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
        check:SetPoint("TOPLEFT", x, y)
        check.Text:SetText(text)
        check:SetScript("OnClick", function(self) set(not not self:GetChecked()) end)
        refreshers[#refreshers + 1] = function() check:SetChecked(get()) end
        return check
    end
    local function ColorPicker(label, x, y, get, set)
        local button = CreateFrame("Button", nil, panel)
        button:SetSize(260, 24)
        button:SetPoint("TOPLEFT", x, y)
        button:RegisterForClicks("AnyUp")
        local border = button:CreateTexture(nil, "BACKGROUND")
        border:SetSize(24, 24)
        border:SetPoint("LEFT")
        border:SetColorTexture(1, 1, 1)
        local swatch = button:CreateTexture(nil, "OVERLAY")
        swatch:SetSize(20, 20)
        swatch:SetPoint("LEFT", 2, 0)
        local text = button:CreateFontString(nil, "OVERLAY", Font("Highlight"))
        text:SetPoint("LEFT", border, "RIGHT", 10, 0)
        text:SetText(label)
        local function Show() swatch:SetColorTexture(get()) end
        refreshers[#refreshers + 1] = Show
        button:SetScript("OnClick", function()
            local r, g, b = get()
            local function Swatch()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                set(nr, ng, nb); Show()
            end
            local function Cancel(previous)
                if previous then set(previous.r, previous.g, previous.b) else set(r, g, b) end
                Show()
            end
            if ColorPickerFrame.SetupColorPickerAndShow then
                ColorPickerFrame:SetupColorPickerAndShow({ swatchFunc = Swatch, cancelFunc = Cancel,
                    r = r, g = g, b = b, hasOpacity = false })
            else
                ColorPickerFrame.func = Swatch
                ColorPickerFrame.hasOpacity = false
                ColorPickerFrame.cancelFunc = Cancel
                ColorPickerFrame:SetColorRGB(r, g, b)
                ColorPickerFrame:Show()
            end
        end)
        return button
    end
    -- A slider over whole numbers, shown as "N px".
    local function SizeSlider(label, name, y, low, high, get, set)
        Text(label, "Normal", 20, y)
        name = name .. id
        local slider = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
        slider:SetPoint("TOPLEFT", 110, y)
        slider:SetWidth(180)
        slider:SetMinMaxValues(low, high)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        _G[name .. "Low"]:SetText(tostring(low))
        _G[name .. "High"]:SetText(tostring(high))
        local function SizeText(value) _G[name .. "Text"]:SetText(string.format("%d px", value)) end
        local refreshing = false
        slider:SetScript("OnValueChanged", function(_, value)
            value = math.floor(value + 0.5)
            SizeText(value)
            if refreshing then return end -- showing the saved value is not a change
            set(value)
        end)
        refreshers[#refreshers + 1] = function()
            refreshing = true
            slider:SetValue(get())
            refreshing = false
            SizeText(get())
        end
    end
    -- Position: three check buttons used as a radio group. (Blizzard's dropdown menu
    -- template is a well-known taint source, so none is used.) taken(), when given, returns
    -- a position that cannot be chosen. Returns a function that shows the current state.
    local function PositionRadios(y, get, set, taken)
        Text("Position:", "Normal", 20, y)
        local positions = { { "RIGHT", "Right of health bar" }, { "LEFT", "Left of health bar" }, { "TOP", "Above health bar" } }
        local radios = {}
        local function Show()
            local current, blocked = get(), taken and taken()
            for _, radio in ipairs(radios) do
                radio.check:SetChecked(radio.value == current)
                radio.check:SetEnabled(radio.value ~= blocked)
                radio.check:SetAlpha(radio.value == blocked and .4 or 1)
            end
        end
        for i, option in ipairs(positions) do
            local check = Check(option[2], 90 + (i - 1) * 170, y + 6, function() return false end, function()
                set(option[1])
                Show()
            end)
            check.Text:SetWidth(130)
            radios[i] = { check = check, value = option[1] }
        end
        refreshers[#refreshers + 1] = Show
        return Show
    end

    if not opts.hideTitle then Text("Nameplates", "NormalHuge", 16, -16) end

    -- Reset Defaults: a second click within 3 seconds confirms (no popup dialogs).
    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(120, 22)
    reset:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -36, -6)
    reset:SetText("Reset Defaults")
    local armed
    reset:SetScript("OnClick", function(self)
        if armed then
            armed = nil
            self:SetText("Reset Defaults")
            addon.ResetDefaults()
            for _, refresh in ipairs(refreshers) do refresh() end
            return
        end
        armed = true
        self:SetText("Click to confirm")
        C_Timer.After(3, function()
            if armed then armed = nil; self:SetText("Reset Defaults") end
        end)
    end)

    -- Threat colours ------------------------------------------------------------
    Header("Threat Colours", -50)
    Check("Colour enemy nameplates by tank threat", 20, -75,
        function() return db.enabled end,
        function(value) db.enabled = value; Colors.Refresh() end)
    local entries = {
        { "idle", "Out of combat" },
        { "idleNeutral", "Out of combat: neutral" },
        { "noTank", "In combat: no tank has threat" },
        { "selfThreat", "In combat: you have threat (not a tank)" },
        { "otherTank", "In combat: another tank has threat" },
        { "selfTank", "In combat: you have threat as a tank" },
    }
    for i, entry in ipairs(entries) do
        local key = entry[1]
        ColorPicker(entry[2], 20, -105 - (i - 1) * 24, function()
            local c = db[key] or {}
            return c.r or 1, c.g or 1, c.b or 1
        end, function(r, g, b)
            db[key] = { r = r, g = g, b = b }
            RefreshColorsSoon()
        end)
    end

    -- Casts at you (right column) -------------------------------------------------
    local cast = Section("castTarget")
    local function ApplyCast() Cast.UpdateSettings() end
    local ApplyCastSoon = Debounced(ApplyCast, 0.15)
    local castHeading = Text("Casts targeting you", "Normal", 360, -80)
    castHeading:SetTextColor(unpack(MINT))
    Check("Outline enemies casting at you", 356, -100,
        function() return cast.enabled end,
        function(value) cast.enabled = value; ApplyCast() end)
    ColorPicker("Outline colour", 362, -130, function()
        local c = cast.color or { r = 1, g = 0.15, b = 0.15 }
        return c.r, c.g, c.b
    end, function(r, g, b)
        cast.color = { r = r, g = g, b = b, a = 1 }
        ApplyCastSoon()
    end)
    Note("Only casts aimed at you (not area or ground casts). Shares the quest outline's box and overrides its colour while the cast lasts.", -162, 362, 260)

    Note("Uses Blizzard's existing nameplates. Tank roles come from the group role assignment. If you pull threat "
        .. "as DPS or healer (or solo as a non-tank), the not-a-tank colour applies. When threat information is "
        .. "restricted or unavailable, Blizzard's normal colours are used.", -258, 20, 320)

    -- Sounds: each event picks one of the bundled sounds (a button that cycles; Blizzard's
    -- dropdown template is avoided).
    local soundHeading = Text("Sounds", "Normal", 360, -208)
    soundHeading:SetTextColor(unpack(MINT))
    local soundRows = {
        { "cast", "Cast at you", "Plays when an enemy starts a cast aimed at you. Needs the game to report the target; some content hides it." },
        { "kick", "Kickable cast", "Plays when your target starts a cast you can interrupt." },
        { "threat", "Threat change", "Plays when you pull threat off a tank (as a non-tank), or lose it to a non-tank (as a tank)." },
    }
    for i, row in ipairs(soundRows) do
        local event, y = row[1], -228 - (i - 1) * 24
        Text(row[2] .. ":", "Normal", 362, y - 4, 125)
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetSize(90, 22)
        button:SetPoint("TOPLEFT", 492, y)
        local function Show() button:SetText(addon.Sound.LABELS[db.sounds and db.sounds[event]] or "None") end
        button:SetScript("OnClick", function()
            if type(db.sounds) ~= "table" then db.sounds = {} end
            db.sounds[event] = addon.Sound.Next(db.sounds[event])
            Show()
            addon.Sound.Preview(db.sounds[event])
        end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(row[3], 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        refreshers[#refreshers + 1] = Show
    end

    -- Quest marks ---------------------------------------------------------------
    local marks = Section("questMarks")
    local ShowThreatPosition -- set by the threat percentage section
    -- The threat percentage gives way to the quest marks' position.
    local function Apply()
        Marks.UpdateSettings()
        ThreatText.UpdateSettings()
        ShowThreatPosition()
    end
    local ApplySoon = Debounced(Apply, 0.15)
    Header("Quest Marks", -335)
    Note("A kill or loot icon and objective progress (e.g. 3/8) beside nameplates of units your active quests need. "
        .. "Inside dungeons and raids quest details are hidden from addons, so only a yes/no mark is shown there.", -360)
    Check("Show quest marks on nameplates", 20, -395,
        function() return marks.enabled end,
        function(value) marks.enabled = value; Apply() end)
    Check("Show kill/loot icon", 20, -418,
        function() return marks.icon ~= false end,
        function(value) marks.icon = value; Apply() end)
    Check("Show objective progress beside the icon", 20, -441,
        function() return marks.progress end,
        function(value) marks.progress = value; Apply() end)
    Check("Outline quest mobs' health bars (bar colour still shows threat)", 20, -464,
        function() return marks.border ~= false end,
        function(value) marks.border = value; Apply() end)
    ColorPicker("Quest outline colour", 20, -490, function()
        local c = marks.borderColor or { r = 1, g = 0.82, b = 0 }
        return c.r, c.g, c.b
    end, function(r, g, b)
        marks.borderColor = { r = r, g = g, b = b, a = 1 }
        ApplySoon()
    end)
    Check("Hide quest marks inside instances", 20, -518,
        function() return marks.hideInInstances end,
        function(value) marks.hideInInstances = value; Apply() end)

    SizeSlider("Icon size:", "LunaNameplatesQuestMarkSize", -558, 12, 40,
        function() return marks.size or 20 end,
        function(value) marks.size = value; ApplySoon() end)
    PositionRadios(-600, function() return marks.anchor or "RIGHT" end,
        function(value) marks.anchor = value; Apply() end)

    -- Threat percentage ---------------------------------------------------------
    local threat = Section("threatText")
    local ApplyThreatSoon = Debounced(function() ThreatText.UpdateSettings() end, 0.15)
    Header("Threat Percentage", -640)
    Note("Your threat on each enemy; 100% has or pulls aggro. The position used by quest marks cannot be chosen.", -665)
    Check("Show your threat percentage on nameplates", 20, -690,
        function() return threat.enabled end,
        function(value) threat.enabled = value; ThreatText.UpdateSettings() end)
    SizeSlider("Font size:", "LunaNameplatesThreatFontSize", -730, 8, 24,
        function() return threat.fontSize or 10 end,
        function(value) threat.fontSize = value; ApplyThreatSoon() end)
    ShowThreatPosition = PositionRadios(-772, ThreatText.Anchor,
        function(value) threat.anchor = value; ThreatText.UpdateSettings() end, ThreatText.TakenAnchor)

    for _, refresh in ipairs(refreshers) do refresh() end
    -- Show current values whenever the page is opened (Reset in another host changes them).
    panel:HookScript("OnShow", function() for _, refresh in ipairs(refreshers) do refresh() end end)
end
addon.BuildPage = BuildPage

-- Own window ---------------------------------------------------------------------
local window
local function Window()
    if window then return window end
    local WIDTH, HEIGHT = 676, 680
    window = CreateFrame("Frame", "LunaNameplatesConfigWindow", UIParent, "BackdropTemplate")
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    window:SetBackdropColor(.055, .075, .095, 1)
    window:SetBackdropBorderColor(.19, .25, .29, 1)
    local function Fit()
        local height = UIParent:GetHeight()
        if height and height > 0 then window:SetScale(math.min(1, (height - 24) / HEIGHT)) end
    end
    window:HookScript("OnShow", Fit)
    Fit()
    local title = window:CreateFontString(nil, "OVERLAY", addon.Font("NormalLarge"))
    title:SetPoint("TOPLEFT", 20, -17)
    title:SetText("LUNA  /  NAMEPLATES")
    title:SetTextColor(.45, .95, .8)
    local close = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    close:SetSize(28, 24)
    close:SetPoint("TOPRIGHT", -12, -10)
    close:SetText("x")
    close:SetScript("OnClick", function() window:Hide() end)
    -- Escape closes it through our own key handler; adding the frame to UISpecialFrames would
    -- make Blizzard's CloseAllWindows read an addon-written entry and taint that call chain.
    window:EnableKeyboard(true)
    window:SetPropagateKeyboardInput(true)
    -- Propagation is already on; only Escape changes it, and that is blocked in combat.
    window:SetScript("OnKeyDown", function(self, key)
        if key ~= "ESCAPE" then return end
        if InCombatLockdown() then
            self:Hide()
        else
            self:SetPropagateKeyboardInput(false)
            self:Hide()
        end
    end)
    window:HookScript("OnShow", function(self) self:SetPropagateKeyboardInput(true) end)
    local content = CreateFrame("Frame", nil, window)
    content:SetPoint("TOPLEFT", 12, -44)
    content:SetPoint("BOTTOMRIGHT", -12, 12)
    BuildPage(content, { hideTitle = true })
    window:Hide()
    return window
end

function addon.ToggleWindow()
    local w = Window()
    if w:IsShown() then w:Hide() else w:Show() end
end

SLASH_LUNANAMEPLATES1 = "/lunanameplates"
SLASH_LUNANAMEPLATES2 = "/lnp"
SlashCmdList["LUNANAMEPLATES"] = function(message)
    local command = (message or ""):lower():match("^%s*(%S+)")
    if command == "debug" then
        if addon.NameplateQuestMarks and addon.NameplateQuestMarks.DebugTarget then addon.NameplateQuestMarks.DebugTarget() end
    elseif command == "minimap" then
        if addon.ToggleMinimapButton then addon.ToggleMinimapButton() end
    else
        addon.ToggleWindow()
    end
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    -- Settings > AddOns entry that opens our window.
    if Settings and Settings.RegisterCanvasLayoutCategory then
        -- A button that opens our window; Blizzard's settings panel is not touched.
        local stub = CreateFrame("Frame")
        local label = stub:CreateFontString(nil, "ARTWORK", addon.Font("Normal"))
        label:SetPoint("TOPLEFT", 16, -16)
        label:SetText("Luna's Nameplates has its own settings window.")
        local open = CreateFrame("Button", nil, stub, "UIPanelButtonTemplate")
        open:SetSize(180, 24)
        open:SetPoint("TOPLEFT", 16, -44)
        open:SetText("Open settings (/lnp)")
        open:SetScript("OnClick", function() addon.ToggleWindow() end)
        local category = Settings.RegisterCanvasLayoutCategory(stub, "Luna's Nameplates")
        category.ID = addonName
        Settings.RegisterAddOnCategory(category)
    end
end)

-- A tab in Luna's config window, when Luna's UI Tweaks is installed.
if _G.LunaUITweaksAPI and LunaUITweaksAPI.RegisterConfigPanel then
    local ready = CreateFrame("Frame")
    ready:RegisterEvent("ADDON_LOADED")
    ready:SetScript("OnEvent", function(self, _, name)
        if name ~= addonName then return end
        self:UnregisterAllEvents()
        LunaUITweaksAPI.RegisterConfigPanel("nameplateColors", "Nameplates",
            "Interface\\Icons\\Ability_Warrior_DefensiveStance", function(panel) BuildPage(panel) end)
    end)
end
