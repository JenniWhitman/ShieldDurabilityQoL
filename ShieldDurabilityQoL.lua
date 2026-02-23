local addonName = ...
local f = CreateFrame("Frame")

-- =========================================================
-- SavedVariables (per character)
-- =========================================================
ShieldDurabilityQoLDB = ShieldDurabilityQoLDB or {}
local DB
local INITIALIZED = false

local DEFAULTS = {
    thresholdPct = 30,               -- default 30%
    topText = "SHIELD LOW",          -- user-editable top line
    onlyInInstances = true,          -- checkbox
    hideWhileMounted = true,         -- requested earlier vibe
    playSound = true,
    soundKey = "anvil",
    soundCooldown = 8,               -- seconds; prevents spam
    fontSizeTop = 42,
    fontSizeBottom = 24,
    x = 0,
    y = 170,
}

local function CopyDefaults(dst, src)
    if type(dst) ~= "table" or type(src) ~= "table" then return end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = dst[k] or {}
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function InitializeSV()
    ShieldDurabilityQoLDB = ShieldDurabilityQoLDB or {}
    CopyDefaults(ShieldDurabilityQoLDB, DEFAULTS)

    -- Hardening for “fresh alt” / corrupted SV
    if type(ShieldDurabilityQoLDB.thresholdPct) ~= "number" then ShieldDurabilityQoLDB.thresholdPct = DEFAULTS.thresholdPct end
    if type(ShieldDurabilityQoLDB.topText) ~= "string" then ShieldDurabilityQoLDB.topText = DEFAULTS.topText end
    if type(ShieldDurabilityQoLDB.onlyInInstances) ~= "boolean" then ShieldDurabilityQoLDB.onlyInInstances = DEFAULTS.onlyInInstances end
    if type(ShieldDurabilityQoLDB.hideWhileMounted) ~= "boolean" then ShieldDurabilityQoLDB.hideWhileMounted = DEFAULTS.hideWhileMounted end
    if type(ShieldDurabilityQoLDB.playSound) ~= "boolean" then ShieldDurabilityQoLDB.playSound = DEFAULTS.playSound end
    if type(ShieldDurabilityQoLDB.soundCooldown) ~= "number" then ShieldDurabilityQoLDB.soundCooldown = DEFAULTS.soundCooldown end
    if type(ShieldDurabilityQoLDB.soundKey) ~= "string" then ShieldDurabilityQoLDB.soundKey = DEFAULTS.soundKey end

    DB = ShieldDurabilityQoLDB
    INITIALIZED = true
end

local SOUND_OPTIONS = {
    { key = "anvil", name = "Anvil Impact", path = "Sound\\Interface\\AnvilImpact.ogg" },
    { key = "chime", name = "Sonic Chime",  path = "Sound\\Interface\\SonicChime.ogg" },
    { key = "alarm", name = "Alarm Clock",  path = "Sound\\Interface\\AlarmClockWarning3.ogg" },
    { key = "bell",  name = "Alliance Bell",path = "Sound\\Doodad\\BellTollAlliance.ogg" },
}

local function GetSoundPathByKey(key)
    for _, opt in ipairs(SOUND_OPTIONS) do
        if opt.key == key then
            return opt.path
        end
    end
    return SOUND_OPTIONS[1].path
end

-- =========================================================
-- Constants / Helpers
-- =========================================================
local PROT_WARRIOR_SPEC_ID = 73
local SHIELD_SLOT = 17 -- offhand

local function IsProtWarrior()
    local _, classTag = UnitClass("player")
    if classTag ~= "WARRIOR" then return false end
    local specIndex = GetSpecialization and GetSpecialization()
    if not specIndex then return false end
    local specID = GetSpecializationInfo(specIndex)
    return specID == PROT_WARRIOR_SPEC_ID
end

local function ShouldWarnInThisContext()
    if not DB.onlyInInstances then
        return true
    end
    local inInstance, instanceType = IsInInstance()
    if not inInstance then return false end
    return (instanceType == "party" or instanceType == "raid" or instanceType == "scenario")
end

local function IsTraveling()
    if UnitOnTaxi and UnitOnTaxi("player") then return true end
    if DB.hideWhileMounted and IsMounted and IsMounted() then return true end
    return false
end

local function GetShieldDurability()
    local itemID = GetInventoryItemID("player", SHIELD_SLOT)
    if not itemID then return nil end

    local cur, max = GetInventoryItemDurability(SHIELD_SLOT)
    if not cur or not max or max == 0 then return nil end

    local tex = GetInventoryItemTexture("player", SHIELD_SLOT)
    local name = GetItemInfo(itemID)
    return cur / max, cur, max, tex, name
end

-- =========================================================
-- UI
-- =========================================================
local warn = CreateFrame("Frame", "ShieldDurabilityQoLWarningFrame", UIParent)
warn:SetSize(1100, 140)
warn:SetPoint("CENTER", UIParent, "CENTER", DEFAULTS.x, DEFAULTS.y)
warn:SetClampedToScreen(true)
warn:SetMovable(true)
warn:EnableMouse(false)
warn:RegisterForDrag("LeftButton")
warn:Hide()

-- Row 1 container so icon+text can be centered as a unit
local row1 = CreateFrame("Frame", nil, warn)
row1:SetSize(900, 70)
row1:SetPoint("TOP", warn, "TOP", 0, -10)

local icon = row1:CreateTexture(nil, "OVERLAY")
icon:SetSize(58, 58)

local crack = row1:CreateTexture(nil, "OVERLAY")
crack:SetSize(74, 74)
crack:SetPoint("CENTER", icon, "CENTER", 0, 0)
crack:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
crack:SetVertexColor(1, 0.15, 0.15, 0.85)
crack:Hide()

local topLine = row1:CreateFontString(nil, "OVERLAY")
topLine:SetJustifyH("LEFT")
topLine:SetJustifyV("MIDDLE")
topLine:SetShadowColor(0, 0, 0, 1)
topLine:SetShadowOffset(2, -2)
topLine:SetTextColor(1.0, 0.35, 0.35, 1.0)

-- Row 2 centered under row 1
local bottomLine = warn:CreateFontString(nil, "OVERLAY")
bottomLine:SetPoint("TOP", row1, "BOTTOM", 0, -6)
bottomLine:SetJustifyH("CENTER")
bottomLine:SetJustifyV("MIDDLE")
bottomLine:SetShadowColor(0, 0, 0, 1)
bottomLine:SetShadowOffset(1, -1)
bottomLine:SetTextColor(1, 1, 1, 1)

local function CenterRow1()
    -- Call after topLine text/font is set
    local spacing = 16
    local textW = topLine:GetStringWidth() or 0
    local iconW = icon:GetWidth() or 58
    local totalW = iconW + spacing + textW

    icon:ClearAllPoints()
    icon:SetPoint("CENTER", row1, "CENTER", -totalW / 2 + iconW / 2, 0)

    topLine:ClearAllPoints()
    topLine:SetPoint("LEFT", icon, "RIGHT", spacing, 0)
end

local function ApplyUI()
    warn:ClearAllPoints()
    warn:SetPoint("CENTER", UIParent, "CENTER", DB.x, DB.y)

    topLine:SetFont("Fonts\\FRIZQT__.TTF", DB.fontSizeTop or DEFAULTS.fontSizeTop, "OUTLINE")
    bottomLine:SetFont("Fonts\\FRIZQT__.TTF", DB.fontSizeBottom or DEFAULTS.fontSizeBottom, "OUTLINE")
end

-- Dragging / move mode
warn:SetScript("OnDragStart", function(self)
    if self.isMoving then
        self:StartMoving()
    end
end)

warn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local _, _, _, xOfs, yOfs = self:GetPoint(1)
    DB.x = math.floor((xOfs or 0) + 0.5)
    DB.y = math.floor((yOfs or 0) + 0.5)
    print(string.format("|cffb58cff[ShieldCheck]|r Moved to x=%d y=%d", DB.x, DB.y))
end)

local function SetMoveMode(enabled)
    warn.isMoving = enabled
    warn:EnableMouse(enabled)

    if enabled then
        warn:Show()
        topLine:SetText("Drag me (left-click)")
        bottomLine:SetText("Type /shieldcheck lock when done")
        CenterRow1()
    end
end
-- =========================================================
-- Sound (anti-spam)
-- =========================================================
local lastSoundAt = 0
local wasBelow = false

local function TryPlaySound()
    if not DB.playSound then return end
    local now = GetTime and GetTime() or 0
    if now - lastSoundAt < (DB.soundCooldown or 8) then return end
    lastSoundAt = now

    local path = GetSoundPathByKey(DB.soundKey)
    if path and path ~= "" then
        pcall(PlaySoundFile, path, "Master")
    end
end

-- =========================================================
-- Core
-- =========================================================
local function UpdateWarning()
    if not INITIALIZED then return end
    if not UnitExists("player") then warn:Hide(); return end
    if IsTraveling() then warn:Hide(); return end
    if not IsProtWarrior() then warn:Hide(); return end
    if not ShouldWarnInThisContext() then warn:Hide(); return end

    local pct, cur, max, tex = GetShieldDurability()
    if not pct then warn:Hide(); return end

    local threshold = (DB.thresholdPct or 30) / 100
    local below = (pct <= threshold)

    if below then
        local percentInt = math.floor(pct * 100 + 0.5)

        if tex then icon:SetTexture(tex) end
        icon:SetDesaturated(true)
        icon:SetVertexColor(1, 0.35, 0.35, 1)
        crack:Show()

        topLine:SetText(DB.topText or DEFAULTS.topText)
        bottomLine:SetText(string.format("%d%% (%d/%d)", percentInt, cur, max))
        CenterRow1()

        warn:Show()

        -- play sound on transition
        if not wasBelow then
            TryPlaySound()
        end
    else
        warn:Hide()
        crack:Hide()
        icon:SetDesaturated(false)
        icon:SetVertexColor(1, 1, 1, 1)
    end

    wasBelow = below
end

-- =========================================================
-- Options panel
-- =========================================================
local optionsPanel
local optionsCategoryID

local function CreateLabel(parent, text, anchorTo, x, y)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", x, y)
    label:SetText(text)
    return label
end

local function CreateInput(parent, width, anchorTo, x, y)
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    input:SetSize(width, 22)
    input:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", x, y)
    input:SetAutoFocus(false)
    input:SetMaxLetters(256)
    return input
end

local function CreateDropdown(parent, width, anchorTo, x, y)
    local dropdown = CreateFrame("Frame", nil, parent, "UIDropDownMenuTemplate")
    dropdown:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", x - 16, y + 8)
    UIDropDownMenu_SetWidth(dropdown, width)
    return dropdown
end

local function RegisterOptions()
    if optionsPanel then return end
    optionsPanel = CreateFrame("Frame", "ShieldDurabilityQoLOptionsPanel", UIParent)

    local title = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Shield Durability QoL")

    local subtitle = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetText("Prot Warrior: warn when shield durability falls below the threshold.")

    local cb = CreateFrame("CheckButton", nil, optionsPanel, "InterfaceOptionsCheckButtonTemplate")
    cb:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -16)
    cb.Text:SetText("Only warn in dungeons/raids/scenarios")
    cb:SetScript("OnClick", function(self)
        DB.onlyInInstances = self:GetChecked() and true or false
        UpdateWarning()
    end)

    local cbMount = CreateFrame("CheckButton", nil, optionsPanel, "InterfaceOptionsCheckButtonTemplate")
    cbMount:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 0, -6)
    cbMount.Text:SetText("Hide while mounted")
    cbMount:SetScript("OnClick", function(self)
        DB.hideWhileMounted = self:GetChecked() and true or false
        UpdateWarning()
    end)

    local cbSound = CreateFrame("CheckButton", nil, optionsPanel, "InterfaceOptionsCheckButtonTemplate")
    cbSound:SetPoint("TOPLEFT", cbMount, "BOTTOMLEFT", 0, -6)
    cbSound.Text:SetText("Play sound when crossing threshold")
    cbSound:SetScript("OnClick", function(self)
        DB.playSound = self:GetChecked() and true or false
    end)

    local thresholdLabel = CreateLabel(optionsPanel, "Threshold percent (1–99)", cbSound, 0, -16)
    local thresholdInput = CreateInput(optionsPanel, 80, thresholdLabel, 0, -8)
    thresholdInput:SetNumeric(true)
    thresholdInput:SetMaxLetters(2)
    thresholdInput:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    local thresholdApply = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
    thresholdApply:SetSize(100, 24)
    thresholdApply:SetPoint("LEFT", thresholdInput, "RIGHT", 10, 0)
    thresholdApply:SetText("Apply")
    thresholdApply:SetScript("OnClick", function()
        local n = tonumber(thresholdInput:GetText() or "")
        if not n then
            print("|cffb58cff[ShieldCheck]|r Threshold must be a number.")
            return
        end
        n = math.floor(n + 0.5)
        if n < 1 then n = 1 end
        if n > 99 then n = 99 end
        DB.thresholdPct = n
        UpdateWarning()
        thresholdInput:SetText(tostring(DB.thresholdPct))
    end)

    local textLabel = CreateLabel(optionsPanel, "Top line text", thresholdLabel, 0, -18)
    local textInput = CreateInput(optionsPanel, 260, textLabel, 0, -8)
    textInput:SetMaxLetters(64)
    textInput:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    local textApply = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
    textApply:SetSize(100, 24)
    textApply:SetPoint("LEFT", textInput, "RIGHT", 10, 0)
    textApply:SetText("Apply")
    textApply:SetScript("OnClick", function()
        local t = (textInput:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if t == "" then t = DEFAULTS.topText end
        DB.topText = t
        UpdateWarning()
        textInput:SetText(DB.topText)
    end)

        local soundLabel = CreateLabel(optionsPanel, "Sound", textLabel, 0, -18)
    local soundDropdown = CreateDropdown(optionsPanel, 220, soundLabel, 0, -10)

    local function GetSoundLabel()
        for _, opt in ipairs(SOUND_OPTIONS) do
            if opt.key == DB.soundKey then
                return opt.name
            end
        end
        return "Anvil Impact"
    end

    UIDropDownMenu_Initialize(soundDropdown, function(self, level)
        local info
        for _, opt in ipairs(SOUND_OPTIONS) do
            info = UIDropDownMenu_CreateInfo()
            info.text = opt.name
            info.func = function()
                DB.soundKey = opt.key
                UIDropDownMenu_SetSelectedName(soundDropdown, opt.name)
                TryPlaySound()
            end
            info.checked = (DB.soundKey == opt.key)
            UIDropDownMenu_AddButton(info, level)
        end
    end)

    local soundTest = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
    soundTest:SetSize(100, 24)
    soundTest:SetPoint("TOPLEFT", soundDropdown, "BOTTOMLEFT", 20, -8)
    soundTest:SetText("Test Sound")
    soundTest:SetScript("OnClick", function() TryPlaySound() end)

    optionsPanel:SetScript("OnShow", function()
        cb:SetChecked(DB.onlyInInstances)
        cbMount:SetChecked(DB.hideWhileMounted)
        cbSound:SetChecked(DB.playSound)
        thresholdInput:SetText(tostring(DB.thresholdPct or DEFAULTS.thresholdPct))
        textInput:SetText(DB.topText or DEFAULTS.topText)
        UIDropDownMenu_SetText(soundDropdown, GetSoundLabel())
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(optionsPanel, "Shield Durability QoL")
        Settings.RegisterAddOnCategory(category)
        optionsCategoryID = category:GetID()
    elseif InterfaceOptions_AddCategory then
        optionsPanel.name = "Shield Durability QoL"
        InterfaceOptions_AddCategory(optionsPanel)
    end
end

local function OpenOptions()
    if Settings and Settings.OpenToCategory and optionsCategoryID then
        Settings.OpenToCategory(optionsCategoryID)
        return
    end
    if InterfaceOptionsFrame_OpenToCategory and optionsPanel then
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
    end
end

-- =========================================================
-- Events
-- =========================================================
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
f:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
f:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
f:RegisterEvent("GROUP_ROSTER_UPDATE")

f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        InitializeSV()
        RegisterOptions()
        ApplyUI()
        C_Timer.After(1.0, UpdateWarning)
        return
    end
    if not INITIALIZED then return end
    UpdateWarning()
end)

-- =========================================================
-- Slash commands
-- =========================================================
SLASH_SHIELDCHECK1 = "/shieldcheck"
SlashCmdList["SHIELDCHECK"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")

    if msg == "test" then
        icon:SetTexture("Interface\\Icons\\INV_Shield_06")
        icon:SetDesaturated(true)
        icon:SetVertexColor(1, 0.35, 0.35, 1)
        crack:Show()
        topLine:SetText(DB.topText or DEFAULTS.topText)
        bottomLine:SetText("29% (dummy)")
        warn:Show()
        TryPlaySound()
        C_Timer.After(3, UpdateWarning)
        return
    end

    if msg == "options" then
        OpenOptions()
        return
    end

    if msg == "status" then
        local okSpec = IsProtWarrior() and "YES" or "NO"
        local pct, cur, max = GetShieldDurability()
        if pct then
            print(string.format(
                "|cffb58cff[ShieldCheck]|r Prot=%s Durability=%d/%d (%.1f%%) Threshold=%d OnlyInstances=%s",
                okSpec, cur, max, pct * 100, DB.thresholdPct or DEFAULTS.thresholdPct, tostring(DB.onlyInInstances)))
        else
            print(string.format("|cffb58cff[ShieldCheck]|r Prot=%s No shield durability available.", okSpec))
        end
        return
    end

    if msg == "move" then
        SetMoveMode(true)
        return
    end

    if msg == "lock" then
        SetMoveMode(false)
        UpdateWarning()
        return
    end

    print("|cffb58cff[ShieldCheck]|r Commands:")
    print("  /shieldcheck test")
    print("  /shieldcheck options")
    print("  /shieldcheck status")
    print("  /shieldcheck move")
    print("  /shieldcheck lock")
end