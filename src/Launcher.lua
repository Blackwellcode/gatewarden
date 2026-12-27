-- Launcher: Minimap-Symbol, Addon-Menü des Spiels, Eintrag in den Spieloptionen und Chatbefehle.
local _, ns = ...
local L, TH, K = ns.L, ns.Theme, ns.Kit
local ICON = TH.media .. "icon"
local COMMAND = "/" .. ns.NAME:lower()

function ns.Print(text)
    local c = TH.color.accent
    print(("|cff%02x%02x%02x%s|r: %s"):format(c[1] * 255, c[2] * 255, c[3] * 255, ns.NAME, text))
end

local function OnClick(button) ns.ToggleWindow(button == "RightButton" and "log" or nil) end

local function FillTooltip(tooltip)
    local ink, muted = TH.color.ink2, TH.color.muted
    tooltip:AddLine(ns.NAME, 1, 1, 1)
    tooltip:AddLine(L["Turned away this session: %d"]:format(ns.blockedCount), ink[1], ink[2], ink[3])
    if ns.log[1] then tooltip:AddLine(L["Last: %s"]:format(ns.log[1].name), ink[1], ink[2], ink[3]) end
    tooltip:AddLine(L["Left click: settings"], muted[1], muted[2], muted[3])
    tooltip:AddLine(L["Right click: log"], muted[1], muted[2], muted[3])
end

local function AddMinimap()
    local launcher = LibStub("LibDataBroker-1.1"):NewDataObject(ns.NAME, {
        type = "data source",
        text = "0",
        icon = ICON,
        OnClick = function(_, button) OnClick(button) end,
        OnTooltipShow = FillTooltip,
    })
    local icon = LibStub("LibDBIcon-1.0")
    icon:Register(ns.NAME, launcher, ns.db.minimap)
    function ns.ApplyMinimap()
        if ns.db.minimap.hide then icon:Hide(ns.NAME) else icon:Show(ns.NAME) end
    end
    function ns.RefreshLauncher() launcher.text = tostring(ns.blockedCount) end
end

local function AddSettingsEntry()
    local panel = CreateFrame("Frame")
    panel:Hide()
    panel:SetScript("OnShow", function(self)
        self:SetScript("OnShow", nil)
        local title = K.Label(self, TH.size.title, TH.color.accent, "display")
        title:SetPoint("TOPLEFT", 16, -16)
        K.SetText(title, ns.NAME)
        local text = K.Label(self, TH.size.body, TH.color.ink2)
        text:SetPoint("TOPLEFT", 16, -54)
        K.Paragraph(text, L["All settings are in the addon's own window. You can also type %s."]:format(COMMAND), 560)
        local open = K.TextButton(self, L["Open the window"], function() ns.ToggleWindow() end, true)
        open:SetPoint("TOPLEFT", 16, -100)
        K.Settle()
    end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, ns.NAME))
end

-- Rechtsklick auf einen Namen im Chat oder in der Freundesliste
local function AddMenuEntries(_, root, data)
    local name, realm = ns.ReadableText(data and data.name), ns.ReadableText(data and data.server)
    if not name then return end
    if realm and not name:find("-", 1, true) then name = name .. "-" .. realm end
    root:CreateDivider()
    root:CreateTitle(ns.NAME)
    if not ns.IsAllowed(name) then root:CreateButton(L["Always let through"], function() ns.AllowPlayer(name) end) end
    if not ns.IsBlocked(name) then root:CreateButton(L["Always turn away"], function() ns.BlockPlayer(name) end) end
end

-- Meldet Texte, die das Spiel nicht gezeichnet hat; hilft bei Bildern mit leeren Stellen
local function CheckTexts()
    local shown, empty = K.EmptyTexts()
    ns.Print(L["%d texts checked, %d empty."]:format(shown, #empty))
    for _, text in ipairs(empty) do print("- " .. text) end
end

-- Namen stehen in der TOC (AddonCompartmentFunc…)
_G[ns.NAME .. "_OnCompartmentClick"] = function(_, button) OnClick(button) end
_G[ns.NAME .. "_OnCompartmentEnter"] = function(_, button)
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    FillTooltip(GameTooltip)
    GameTooltip:Show()
end
_G[ns.NAME .. "_OnCompartmentLeave"] = function() GameTooltip:Hide() end

local function OnCommand(text)
    local word = (text or ""):lower():match("^%s*(%S*)")
    if word == "log" or word == "protokoll" then
        ns.ToggleWindow("log")
    elseif word == "reset" then
        ns.ResetWindowPosition()
    elseif word == "debug" then
        CheckTexts()
    else
        ns.ToggleWindow()
    end
end

function ns.StartUI()
    K.Preload()
    AddMinimap()
    AddSettingsEntry()
    if Menu and Menu.ModifyMenu then Menu.ModifyMenu("MENU_UNIT_FRIEND", AddMenuEntries) end
    local id = ns.NAME:upper()
    _G["SLASH_" .. id .. "1"] = COMMAND
    -- Befehle des Vorgängers, solange der nicht selbst läuft
    if not C_AddOns.IsAddOnLoaded("SilentBlock") then
        _G["SLASH_" .. id .. "2"] = "/sb"
        _G["SLASH_" .. id .. "3"] = "/silentblock"
    end
    SlashCmdList[id] = OnCommand
end
