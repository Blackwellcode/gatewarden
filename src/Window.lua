-- Window: das Fenster mit Schiene, Seitenleiste, Einstellungen und Protokoll.
-- Schiene links: ein blauer Strich je Abgewiesenem dieser Sitzung, der breite zeigt den neuesten.
local _, ns = ...
local L, TH, K = ns.L, ns.Theme, ns.Kit
local C, W, ROW = TH.color, TH.window, TH.row

local PAGE_WIDTH = W.width - W.rail - W.sidebar - 2 * W.pad
local CARD_WIDTH = PAGE_WIDTH - 2 * ROW.inset
local PAGE_HEIGHT = W.height - W.header - W.footer
local window, current
local pages, tabs = {}, {}

-- Jede Seite: Titel, ein Satz dazu, darunter Karten mit Zeilen. keep: „Seite zurücksetzen“ lässt den Wert stehen.
local PAGES = {
    { key = "whispers", label = "Whispers", intro = "Low-level strangers cannot reach you.", cards = {
        {
            { type = "switch", key = "blockWhispers", label = "Hide whispers from low levels", hint = "Friends, guild and your group get through." },
            { type = "switch", key = "useMaxWhisperLevel", label = "Only maximum level gets through", needs = "blockWhispers" },
            { type = "level", key = "minWhisperLevel", label = "Lowest level that gets through", needs = "blockWhispers", unless = "useMaxWhisperLevel" },
            { type = "switch", key = "blockUnknownLevel", label = "Hide whispers when the level is unknown", hint = "The game does not always reveal a sender's level.", needs = "blockWhispers" },
        },
        { { type = "text", key = "whitelistKeywords", label = "Words that always get through", hint = "Separate with commas. Whole words only.", needs = "blockWhispers" } },
    } },
    { key = "invites", label = "Invites", intro = "Declined for you when they come from strangers.", cards = {
        {
            { type = "switch", key = "blockGroupInvites", label = "Group invites" },
            { type = "switch", key = "blockRequestInvites", label = "Requests to join your group", hint = "Suggestions from friends and group members stay." },
            { type = "switch", key = "blockGuildInvites", label = "Guild invites" },
            { type = "switch", key = "blockDuels", label = "Duels and pet battle duels" },
        },
    } },
    { key = "exceptions", label = "Players", intro = "Your group and anyone you whispered this session get through.", cards = {
        {
            { type = "switch", key = "allowBnet", label = "Battle.net friends get through" },
            { type = "switch", key = "allowGuild", label = "Guild members get through" },
            { type = "switch", key = "allowCharacterFriends", label = "Character friends get through" },
        },
        { { type = "text", key = "allowedPlayers", label = "Always let through", hint = "Name or Name-Realm, separated by commas.", keep = true } },
        { { type = "text", key = "blockedPlayers", label = "Always turn away", hint = "Also by right-clicking a name in chat.", keep = true } },
    } },
    { key = "general", label = "General", intro = "Sound, chat and minimap.", cards = {
        {
            { type = "switch", key = "muteInviteSound", label = "Silence every invite sound", hint = "Off: you only hear invites that get through." },
            { type = "switch", key = "suppressJoinMessages", label = "Hide join and leave lines in chat", hint = "Also difficulty and loot specialization changes." },
            { type = "switch", key = "minimapShown", label = "Minimap button" },
        },
    } },
    { key = "log", label = "Log", intro = "Everyone turned away since you logged in." },
}

-------------------------------------------------------------------------------
-- Werte lesen und setzen
-------------------------------------------------------------------------------
local function Read(key)
    if key == "minimapShown" then return not ns.db.minimap.hide end
    return ns.db[key]
end

local function Write(key, value)
    if key == "minimapShown" then
        ns.db.minimap.hide = not value
        ns.ApplyMinimap()
    else
        ns.db[key] = value
        ns.Apply()
    end
    if current then current:Refresh() end
end

local function Active(row)
    return (not row.needs or Read(row.needs)) and not (row.unless and Read(row.unless))
end

-------------------------------------------------------------------------------
-- Zeilen der Einstellungsseiten
-------------------------------------------------------------------------------
local BUILD = {}

local function Caption(row, def, width)
    local text = K.Label(row, TH.size.body, C.ink)
    text:SetPoint("TOPLEFT", 0, -12)
    K.SetText(text, L[def.label], width)
    if def.hint then
        local hint = K.Label(row, TH.size.small, C.muted)
        hint:SetPoint("TOPLEFT", 0, -33)
        K.SetText(hint, L[def.hint], width)
    end
    row.height = def.hint and ROW.hint or ROW.plain
end

function BUILD.switch(row, def)
    Caption(row, def, CARD_WIDTH - 64)
    local switch = K.Switch(row, function() Write(def.key, not Read(def.key)) end)
    switch:SetPoint("RIGHT")
    row.control = switch
    function row:Refresh() switch:SetOn(Read(def.key)) end
end

function BUILD.level(row, def)
    Caption(row, def, CARD_WIDTH - 130)
    local function Move(step)
        if IsShiftKeyDown() then step = step * 10 end
        Write(def.key, math.max(1, math.min(ns.MaxLevel(), ns.MinWhisperLevel() + step)))
    end
    local plus = K.IconButton(row, "plus", 26)
    plus:SetPoint("RIGHT")
    plus:SetScript("OnClick", function() Move(1) end)
    local value = K.Label(row, TH.size.value, C.accent, "display")
    value:SetJustifyH("CENTER")
    value:SetPoint("RIGHT", plus, "LEFT", -4, 0)
    local minus = K.IconButton(row, "minus", 26)
    minus:SetPoint("RIGHT", value, "LEFT", -4, 0)
    minus:SetScript("OnClick", function() Move(-1) end)
    row.plus, row.minus, row.value = plus, minus, value
    function row:Refresh() K.SetText(value, tostring(ns.MinWhisperLevel()), 44) end
end

function BUILD.text(row, def)
    Caption(row, def, CARD_WIDTH)
    row.height = ROW.hint + ROW.field
    local field = K.Field(row, CARD_WIDTH, function() return Read(def.key) end, function(text) Write(def.key, text) end)
    field:SetPoint("TOPLEFT", 0, -ROW.hint + 2)
    row.field = field
    function row:Refresh() field:Reload() end
end

local function BuildCard(page, defs, y)
    local card = CreateFrame("Frame", nil, page)
    K.Round(card, "round", TH.radius.panel, C.surface2)
    local height = 0
    for i, def in ipairs(defs) do
        local row = CreateFrame("Frame", nil, card)
        BUILD[def.type](row, def)
        row:SetSize(CARD_WIDTH, row.height)
        row:SetPoint("TOPLEFT", ROW.inset, -height)
        height = height + row.height
        if i < #defs then
            local rule = K.Rule(row)
            rule:SetPoint("BOTTOMLEFT")
            rule:SetPoint("BOTTOMRIGHT")
        end
        row.def = def
        page.rows[#page.rows + 1] = row
    end
    card:SetSize(PAGE_WIDTH, height)
    card:SetPoint("TOPLEFT", 0, -y)
    return y + height + ROW.gap
end

local function BuildSettings(page, def)
    page.rows = {}
    local y = ROW.head
    for _, rows in ipairs(def.cards) do y = BuildCard(page, rows, y) end
    function page:Refresh()
        for _, row in ipairs(self.rows) do
            row:Refresh()
            local on = Active(row.def)
            row:SetAlpha(on and 1 or 0.4)
            for _, child in ipairs({ row:GetChildren() }) do child:EnableMouse(on and true or false) end
        end
    end
end

-------------------------------------------------------------------------------
-- Protokollseite
-------------------------------------------------------------------------------
local LOG_TEXT = PAGE_WIDTH - 54 - 104 -- Platz zwischen Uhrzeit und den drei Knöpfen
local KIND = { whisper = "Whisper", group = "Group invite", request = "Request to join", guild = "Guild invite", duel = "Duel", pet = "Pet battle duel" }

local function Describe(entry)
    local kind = entry.level and L["Whisper, level %d"]:format(entry.level) or L[KIND[entry.kind]]
    if entry.count > 1 then kind = kind .. " (" .. entry.count .. ")" end
    if entry.text then return kind .. ": " .. entry.text end
    return kind
end

local function BuildLogRow(page, index)
    local row = CreateFrame("Frame", nil, page)
    row:SetSize(PAGE_WIDTH, ROW.log)
    row:SetPoint("TOPLEFT", 0, -ROW.head - (index - 1) * ROW.log)
    row:EnableMouse(true)
    local rule = K.Rule(row)
    rule:SetPoint("BOTTOMLEFT")
    rule:SetPoint("BOTTOMRIGHT")
    local time = K.Label(row, TH.size.small, C.muted)
    time:SetPoint("TOPLEFT", 0, -9)
    local name = K.Label(row, TH.size.body, C.accent)
    name:SetPoint("TOPLEFT", 54, -7)
    local text = K.Label(row, TH.size.small, C.ink2)
    text:SetPoint("TOPLEFT", 54, -28)
    local ban = K.IconButton(row, "ban", 28, L["Always turn away"], L["Nothing from this player reaches you, whatever the level."])
    ban:SetPoint("RIGHT")
    ban:SetScript("OnClick", function()
        ns.BlockPlayer(row.entry.name)
    end)
    local allow = K.IconButton(row, "check", 28, L["Always let through"], L["Adds this player to your exceptions."])
    allow:SetPoint("RIGHT", ban, "LEFT", -4, 0)
    allow:SetScript("OnClick", function()
        ns.AllowPlayer(row.entry.name)
    end)
    local answer = K.IconButton(row, "talk", 28, L["Whisper back"], L["Opens a whisper to this player."])
    answer:SetPoint("RIGHT", allow, "LEFT", -4, 0)
    answer:SetScript("OnClick", function()
        local send = ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
        send(row.entry.name)
    end)
    row.allow, row.ban, row.answer = allow, ban, answer
    row:SetScript("OnEnter", function(self) -- ganzer Text, wenn die Zeile ihn kürzt
        if not (self.entry and text:IsTruncated()) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.entry.name, 1, 1, 1, 1, true)
        GameTooltip:AddLine(Describe(self.entry), C.ink2[1], C.ink2[2], C.ink2[3], true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function row:SetEntry(entry)
        self.entry = entry
        self:SetShown(entry ~= nil)
        if not entry then return end
        K.SetText(time, entry.time, 48)
        K.SetText(name, entry.name, LOG_TEXT)
        K.SetText(text, Describe(entry), LOG_TEXT)
        local known = entry.name ~= L["Unknown"]
        answer:SetShown(known)
        allow:SetShown(known and not ns.IsAllowed(entry.name))
        ban:SetShown(known and not ns.IsBlocked(entry.name))
    end
    return row
end

local function BuildLog(page)
    local visible = math.floor((PAGE_HEIGHT - ROW.head) / ROW.log)
    page.offset, page.rows = 0, {}
    for i = 1, visible do page.rows[i] = BuildLogRow(page, i) end
    local empty = CreateFrame("Frame", nil, page)
    empty:SetSize(PAGE_WIDTH, 92)
    empty:SetPoint("TOPLEFT", 0, -ROW.head)
    K.Round(empty, "round", TH.radius.panel, C.surface2)
    local head = K.Label(empty, TH.size.value, C.ink, "display")
    head:SetPoint("TOPLEFT", ROW.inset, -14)
    K.SetText(head, L["Nobody turned away yet"], CARD_WIDTH)
    local explain = K.Label(empty, TH.size.body, C.ink2)
    explain:SetPoint("TOPLEFT", ROW.inset, -40)
    K.Paragraph(explain, L["Whispers and invites the addon stops appear here until you log out."], CARD_WIDTH)
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta
        self:Refresh()
    end)
    function page:Refresh()
        self.offset = math.max(0, math.min(self.offset, #ns.log - visible))
        for i, row in ipairs(self.rows) do row:SetEntry(ns.log[i + self.offset]) end
        empty:SetShown(#ns.log == 0)
    end
end

-------------------------------------------------------------------------------
-- Schiene
-------------------------------------------------------------------------------
local function BuildRail()
    local rail = CreateFrame("Frame", nil, window)
    rail:SetPoint("TOPLEFT")
    rail:SetPoint("BOTTOMLEFT")
    rail:SetWidth(W.rail)
    local rule = K.Rule(rail, true)
    rule:SetPoint("TOPRIGHT")
    rule:SetPoint("BOTTOMRIGHT")
    local edge = rail:CreateTexture(nil, "ARTWORK") -- blaue Kante, das Erkennungszeichen des Fensters
    edge:SetTexture(TH.white)
    edge:SetWidth(TH.rail.edge)
    edge:SetPoint("TOPLEFT", 0, -TH.radius.panel)
    edge:SetPoint("BOTTOMLEFT", 0, TH.radius.panel)
    K.Tint(edge, C.accent)
    local span = (W.height - 2 * TH.rail.inset) / (ns.LOG_LIMIT - 1)
    local ticks = {}
    for i = 1, ns.LOG_LIMIT do -- unten der erste Eintrag, nach oben wachsend
        local tick = rail:CreateTexture(nil, "ARTWORK")
        tick:SetTexture(TH.white)
        PixelUtil.SetSize(tick, TH.rail.tick, 1, 1, 1)
        tick:SetPoint("CENTER", rail, "BOTTOM", 0, TH.rail.inset + (i - 1) * span)
        ticks[i] = tick
    end
    local mark = rail:CreateTexture(nil, "OVERLAY")
    mark:SetTexture(TH.white)
    mark:SetSize(TH.rail.mark, TH.rail.markHeight)
    K.Tint(mark, C.accent)
    function rail:Refresh()
        local count = #ns.log
        for i, tick in ipairs(ticks) do K.Tint(tick, i < count and C.accentPress or C.control) end
        mark:SetShown(count > 0)
        if count > 0 then mark:SetPoint("CENTER", ticks[count], "CENTER") end
    end
    return rail
end

-------------------------------------------------------------------------------
-- Fenster
-------------------------------------------------------------------------------
local function Select(key)
    for _, def in ipairs(PAGES) do
        local on = def.key == key
        pages[def.key]:SetShown(on)
        tabs[def.key].bg:SetShown(on)
        K.Tint(tabs[def.key].text, on and C.accentInk or C.ink2)
        if on then current = pages[def.key] end
    end
    ns.db.window.page = key
    window.action:SetLabel(key == "log" and L["Clear the log"] or L["Reset this page"])
    current:Refresh()
end

local function ResetPage()
    if current == pages.log then
        ns.ClearLog()
        return
    end
    for _, row in ipairs(current.rows) do
        local key = row.def.key
        if row.field then row.field:ClearFocus() end
        if key == "minimapShown" then
            Write(key, true)
        elseif not row.def.keep then -- mühsam gesammelte Namenslisten bleiben
            Write(key, ns.DEFAULTS[key])
        end
    end
end

local function Place()
    local p = ns.db.window
    window:ClearAllPoints()
    if type(p.x) == "number" and type(p.y) == "number" then
        window:SetPoint("CENTER", UIParent, "CENTER", p.x, p.y)
    else
        window:SetPoint("CENTER")
    end
end

local function Build()
    local name = ns.NAME .. "Window"
    window = CreateFrame("Frame", name, UIParent)
    window:Hide()
    window:SetSize(W.width, W.height)
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local px, py = UIParent:GetCenter()
        ns.db.window.x, ns.db.window.y = math.floor(x - px + 0.5), math.floor(y - py + 0.5)
        Place()
    end)
    table.insert(UISpecialFrames, name) -- Escape schließt
    K.Round(window, "shadow", 24, C.shadow, "BACKGROUND", -2, 14)
    K.Round(window, "round", TH.radius.panel, C.surface, "BACKGROUND", 0)
    K.Round(window, "ring", TH.radius.panel, C.rule, "BORDER")

    window.rail = BuildRail()

    local left = W.rail + W.pad
    local icon = window:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(TH.media .. "icon")
    icon:SetSize(W.icon, W.icon)
    icon:SetPoint("TOPLEFT", left - 6, -(W.header - W.icon) / 2)
    local title = K.Label(window, TH.size.title, C.accent, "display")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    K.SetText(title, ns.NAME)
    local close = K.IconButton(window, "close", 32, L["Close"])
    close:SetPoint("TOPRIGHT", -W.pad, -(W.header - 32) / 2)
    close:SetScript("OnClick", function() window:Hide() end)
    local figure = K.Label(window, TH.size.figure, C.accent, "display")
    figure:SetPoint("RIGHT", close, "LEFT", -18, 0)
    local caption = K.Label(window, TH.size.small, C.ink2)
    caption:SetPoint("RIGHT", figure, "LEFT", -10, 0)
    K.SetText(caption, L["turned away"])
    function window:RefreshCount()
        K.SetText(figure, tostring(ns.blockedCount))
        self.rail:Refresh()
    end
    local headRule = K.Rule(window)
    headRule:SetPoint("TOPLEFT", W.rail, -W.header)
    headRule:SetPoint("TOPRIGHT", 0, -W.header)

    local sideRule = K.Rule(window, true)
    sideRule:SetPoint("TOPLEFT", W.rail + W.sidebar, -W.header)
    sideRule:SetPoint("BOTTOMLEFT", W.rail + W.sidebar, 0)

    window.action = K.TextButton(window, L["Reset this page"], ResetPage)
    window.action:SetPoint("BOTTOMRIGHT", -W.pad, 14)
    local version = K.Label(window, TH.size.small, C.muted)
    version:SetPoint("BOTTOMLEFT", left, 22)
    K.SetText(version, tostring(C_AddOns.GetAddOnMetadata(ns.NAME, "Version")), W.sidebar - 2 * W.pad)

    for i, def in ipairs(PAGES) do
        local tab = CreateFrame("Button", nil, window)
        tab:SetSize(W.sidebar - 20, 36)
        tab:SetPoint("TOPLEFT", W.rail + 10, -W.header - 16 - (i - 1) * 40)
        tab.bg = K.Round(tab, "round", TH.radius.control, C.accent)
        tab.text = K.Label(tab, TH.size.body, C.ink2)
        tab.text:SetPoint("LEFT", 12, 0)
        K.SetText(tab.text, L[def.label], W.sidebar - 44)
        tab:SetScript("OnEnter", function() if current ~= pages[def.key] then K.Tint(tab.text, C.accent) end end)
        tab:SetScript("OnLeave", function() if current ~= pages[def.key] then K.Tint(tab.text, C.ink2) end end)
        tab:SetScript("OnClick", function() Select(def.key) end)
        tabs[def.key] = tab

        local page = CreateFrame("Frame", nil, window)
        page:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
        page:SetPoint("TOPLEFT", W.rail + W.sidebar + W.pad, -W.header)
        page:Hide()
        local heading = K.Label(page, TH.size.page, C.ink, "display")
        heading:SetPoint("TOPLEFT", 0, -16)
        K.SetText(heading, L[def.label], PAGE_WIDTH)
        local intro = K.Label(page, TH.size.small, C.ink2)
        intro:SetPoint("TOPLEFT", 0, -42)
        K.SetText(intro, L[def.intro], PAGE_WIDTH)
        if def.cards then BuildSettings(page, def) else BuildLog(page) end
        pages[def.key] = page
    end
    ns.pages, ns.tabs = pages, tabs

    local fade = window:CreateAnimationGroup()
    local alpha = fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(TH.motion.base)
    alpha:SetSmoothing("IN_OUT")
    window:SetScript("OnShow", function()
        fade:Play()
        K.Settle()
    end)
    Place()
end

-- key: Seite; ohne Angabe die zuletzt offene. Ein zweiter Aufruf derselben Seite schließt das Fenster.
function ns.ToggleWindow(key)
    if not window then Build() end
    if not pages[key] then key = nil end
    if window:IsShown() and (not key or current == pages[key]) then
        window:Hide()
        return
    end
    window:RefreshCount()
    Select(key or pages[ns.db.window.page] and ns.db.window.page or PAGES[1].key)
    window:Show()
end

function ns.OnListsChanged()
    if current then current:Refresh() end
end

function ns.OnLogChanged()
    if ns.RefreshLauncher then ns.RefreshLauncher() end
    if not (window and window:IsShown()) then return end
    window:RefreshCount()
    if current == pages.log then current:Refresh() end
end

function ns.ResetWindowPosition()
    ns.db.window.x, ns.db.window.y = nil, nil
    if window then Place() end
end
