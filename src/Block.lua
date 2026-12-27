-- Block: Flüsternachrichten, Einladungen, Anfragen, Duelle und Systemzeilen filtern.
-- Blizzards Dialoge werden nur über Blizzards eigene Funktionen geschlossen, nie verändert.
local _, ns = ...

-- Klang „Einladung“ (SoundKit 880). MuteSoundFile verlangt die Datei-ID, nicht die SoundKit-ID.
local INVITE_KIT, INVITE_FILE = 880, 567451

-------------------------------------------------------------------------------
-- Level eines Absenders
-------------------------------------------------------------------------------
local levels = {} -- GUID -> Level; sinkt nie, der Eintrag gilt für die Sitzung

local function ValidLevel(level)
    if ns.IsSecret(level) or type(level) ~= "number" or level < 1 then return nil end
    return level
end

function ns.SenderLevel(guid)
    guid = ns.PlayerGUID(guid)
    if not guid then return nil end
    local level
    if UnitTokenFromGUID then
        local unit = UnitTokenFromGUID(guid)
        if unit and not ns.IsSecret(unit) then level = ValidLevel(UnitLevel(unit)) end
    end
    if not level then level = ValidLevel((select(8, GetPlayerInfoByGUID(guid)))) end -- Stufe seit 12.1.5
    if level and level > (levels[guid] or 0) then levels[guid] = level end
    return levels[guid]
end

-------------------------------------------------------------------------------
-- Flüstern
-------------------------------------------------------------------------------
-- Ganze Wörter vergleichen: „lf“ soll nicht in „golf“ treffen. Bytes ab 128 gehören zu Buchstaben.
local function HasKeyword(message)
    local text = " " .. ns.Lower(message):gsub("[^%w\128-\255]+", " ") .. " "
    for entry in ns.db.whitelistKeywords:gmatch("[^,;]+") do
        local word = ns.Lower(entry):gsub("[^%w\128-\255]+", " "):match("^%s*(.-)%s*$")
        if word ~= "" and text:find(" " .. word .. " ", 1, true) then return true end
    end
    return false
end

local function ShouldDropWhisper(message, sender, flags, guid)
    flags = ns.ReadableText(flags)
    if flags == "GM" or flags == "DEV" then return false end
    message = ns.ReadableText(message)
    if not message or not ns.ReadableText(sender) then return false end
    if ns.IsUnwanted(guid, sender) then return true, ns.SenderLevel(guid) end
    if not ns.db.blockWhispers or ns.IsTrusted(guid, sender) or HasKeyword(message) then return false end
    local level = ns.SenderLevel(guid)
    if level then return level < ns.MinWhisperLevel(), level end
    return ns.db.blockUnknownLevel, nil
end

-- Der Filter läuft einmal je Chatfenster: eine Nachricht wird nur einmal entschieden und protokolliert
local lastLine, lastDrop
local function WhisperFilter(_, _, message, sender, ...)
    local flags, lineID, guid = select(4, ...), select(9, ...), select(10, ...)
    if ns.IsSecret(lineID) then lineID = nil end
    if lineID and lineID ~= 0 and lineID == lastLine then return lastDrop end
    local drop, level = ShouldDropWhisper(message, sender, flags, guid)
    lastLine, lastDrop = lineID, drop
    if drop then ns.AddLog("whisper", sender, message, level) end
    return drop
end

-------------------------------------------------------------------------------
-- Systemzeilen im Chat
-------------------------------------------------------------------------------
local INVITE_LINES = { -- Zeile verschwindet nur, wenn auch die Einladung abgelehnt wird
    ERR_INVITED_TO_GROUP_SS = "blockGroupInvites",
    ERR_INVITED_ALREADY_IN_GROUP_SS = "blockGroupInvites",
    ERR_INVITED_TO_GUILD_SSS = "blockGuildInvites",
    ERR_REQUESTED_INVITE_TO_GROUP_SS = "blockRequestInvites",
}
local NOISE_LINES = {
    "ERR_JOINED_GROUP_S", "ERR_LEFT_GROUP_S", "ERR_RAID_MEMBER_ADDED_S", "ERR_RAID_MEMBER_REMOVED_S",
    "ERR_BG_PLAYER_JOINED_SS", "ERR_BG_PLAYER_LEFT_S", "ERR_PLAYER_JOINED_BATTLE_D", "ERR_PLAYER_LEFT_BATTLE_D",
    "ERR_PLAYERS_JOINED_BATTLE_D", "ERR_PLAYERS_LEFT_BATTLE_D", "ERR_PLAYERLIST_JOINED_BATTLE", "ERR_PLAYERLIST_LEFT_BATTLE",
    "ERR_DUNGEON_DIFFICULTY_CHANGED_S", "ERR_RAID_DIFFICULTY_CHANGED_S", "ERR_LEGACY_RAID_DIFFICULTY_CHANGED_S",
    "ERR_PLAYER_DIFFICULTY_CHANGED_S", "ERR_LOOT_SPEC_CHANGED_S",
}
local invitePatterns, noisePatterns = {}, {}

-- Spieltext mit Platzhaltern (%s, %d, %1$s) in ein Suchmuster verwandeln
local function ToPattern(text)
    text = text:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. text:gsub("\1", ".-"):gsub("\2", "%%d+") .. "$"
end

local function BuildPatterns()
    wipe(invitePatterns)
    wipe(noisePatterns)
    for key, option in pairs(INVITE_LINES) do
        if type(_G[key]) == "string" then invitePatterns[ToPattern(_G[key])] = option end
    end
    for _, key in ipairs(NOISE_LINES) do
        if type(_G[key]) == "string" then noisePatterns[#noisePatterns + 1] = ToPattern(_G[key]) end
    end
end

local duelBlockedAt = -10
local expectInviteUntil = 0 -- selbst über „Schnellbeitritt“ angefragt: die nächste fremde Einladung ist gewollt

-- Fremd ist die Zeile nur, wenn keiner der genannten Spieler (auch der Empfehlende) bekannt ist.
-- Zweiter Wert: der Erstgenannte, also der Einladende, steht auf „Immer abweisen“
local function OnlyStrangersIn(message)
    local first, known
    for name in message:gmatch("|Hplayer:([^:|]+)") do
        first = first or name
        known = known or ns.IsTrusted(nil, name)
    end
    return first ~= nil and not known, first ~= nil and ns.IsUnwanted(nil, first)
end

local function ShouldDropSystem(message)
    message = ns.ReadableText(message)
    if not message then return false end
    for pattern, option in pairs(invitePatterns) do
        if message:find(pattern) then
            local strangers, listed = OnlyStrangersIn(message)
            if listed then return true end
            if option == "blockGroupInvites" and GetTime() < expectInviteUntil then return false end
            return ns.db[option] and strangers
        end
    end
    if message == ERR_DUEL_CANCELLED and GetTime() - duelBlockedAt < 2 then return true end
    if ns.db.suppressJoinMessages then
        for _, pattern in ipairs(noisePatterns) do
            if message:find(pattern) then return true end
        end
    end
    return false
end

local function SystemFilter(_, _, message) return ShouldDropSystem(message) end

-------------------------------------------------------------------------------
-- Einladungen, Anfragen und Duelle
-------------------------------------------------------------------------------
-- Blizzards Dialog kann vor oder nach unserem Ereignis entstehen: sofort schließen und im nächsten Bild
-- noch einmal, außer inzwischen kam eine Anfrage derselben Art, die durch darf.
local generation = {}
local function CloseNowAndNext(kind, close)
    generation[kind] = (generation[kind] or 0) + 1
    local mine = generation[kind]
    close()
    C_Timer.After(0, function()
        if generation[kind] == mine then close() end
    end)
end

local function LetThrough(kind)
    generation[kind] = (generation[kind] or 0) + 1
    ns.PlayInviteSound()
end

local function CloseGroupInvite()
    DeclineGroup()
    StaticPopup_Hide("PARTY_INVITE")
    if LFGInvitePopup and LFGInvitePopup:IsShown() then StaticPopupSpecial_Hide(LFGInvitePopup) end
    local quest = QuestSessionManager and QuestSessionManager.ConfirmInviteToGroupReceivedDialog
    if quest and quest:IsShown() then quest:HideImmediate() end
end

local function CloseGuildInvite()
    DeclineGuild()
    if GuildInviteFrame and GuildInviteFrame:IsShown() then StaticPopupSpecial_Hide(GuildInviteFrame) end
end

local function CloseDuel()
    CancelDuel()
    StaticPopup_Hide("DUEL_REQUESTED")
end

local function ClosePetDuel()
    C_PetBattles.CancelPVPDuel()
    StaticPopup_Hide("PET_BATTLE_PVP_DUEL_REQUESTED")
end

local events = {}

-- name, Rollen (3), Realm-Angaben (2), Mehrfachrollen, GUID, Quest-Sitzung
function events.PARTY_INVITE_REQUEST(name, _, _, _, _, _, _, guid)
    if not ns.TurnsAway("blockGroupInvites", guid, name) then
        LetThrough("group")
        return
    end
    if GetTime() < expectInviteUntil and not ns.IsUnwanted(guid, name) then
        expectInviteUntil = 0
        LetThrough("group")
        return
    end
    CloseNowAndNext("group", CloseGroupInvite)
    ns.AddLog("group", ns.FullName(guid, name))
end

function events.GUILD_INVITE_REQUEST(name, guildName)
    if not ns.TurnsAway("blockGuildInvites", nil, name) then
        generation.guild = (generation.guild or 0) + 1 -- Gildeneinladung hat keinen Klang
        return
    end
    CloseNowAndNext("guild", CloseGuildInvite)
    ns.AddLog("guild", name, ns.ReadableText(guildName))
end

function events.DUEL_REQUESTED(name)
    local guid = C_DuelInfo and C_DuelInfo.GetDuelerInfo and C_DuelInfo.GetDuelerInfo()
    if not ns.TurnsAway("blockDuels", guid, name) then
        LetThrough("duel")
        return
    end
    duelBlockedAt = GetTime()
    CloseNowAndNext("duel", CloseDuel)
    ns.AddLog("duel", ns.FullName(guid, name))
end

function events.PET_BATTLE_PVP_DUEL_REQUESTED(name)
    if not ns.TurnsAway("blockDuels", nil, name) then
        LetThrough("pet")
        return
    end
    CloseNowAndNext("pet", ClosePetDuel)
    ns.AddLog("pet", name)
end

-- Jemand will in die eigene Gruppe. Empfehlungen von Gruppenmitgliedern und Freunden bleiben sichtbar, ebenso
-- die Warnung, dass eine Warteschlange verloren geht (keine Anfrage, sondern Folge der eigenen Einladung).
local announced
function events.GROUP_INVITE_CONFIRMATION()
    local previous
    for _ = 1, 10 do
        local invite = GetNextPendingInviteConfirmation()
        if not invite or invite == previous then return end
        previous = invite
        local kind, name, guid = GetInviteConfirmationInfo(invite)
        local warning = kind == (LE_INVITE_CONFIRMATION_QUEUE_WARNING or 3)
        local viaGuid, viaName = C_PartyInfo.GetInviteReferralInfo(invite)
        local vouched = ns.IsTrusted(viaGuid, viaName) and not ns.IsUnwanted(guid, name)
        if warning or vouched or not ns.TurnsAway("blockRequestInvites", guid, name) then
            if announced ~= invite then ns.PlayInviteSound() end
            announced = invite
            return
        end
        RespondToInviteConfirmation(invite, false)
        local function Close()
            StaticPopup_Hide("GROUP_INVITE_CONFIRMATION", invite)
            local quest = QuestSessionManager and QuestSessionManager.ConfirmJoinGroupRequestDialog
            if quest and quest:IsShown() and quest.inviteConfirmation == invite then quest:HideImmediate() end
        end
        Close()
        C_Timer.After(0, Close)
        ns.AddLog("request", ns.FullName(guid, name))
    end
end

function events.CHAT_MSG_WHISPER_INFORM(_, name) ns.NoteContact(name) end
function events.CHANNEL_INVITE_REQUEST() ns.PlayInviteSound() end
function events.GUILD_ROSTER_UPDATE() ns.MarkDirty("guild") end
function events.PLAYER_GUILD_UPDATE() ns.MarkDirty("guild") end
function events.BN_FRIEND_INFO_CHANGED() ns.MarkDirty("bnet") end
function events.BN_FRIEND_LIST_SIZE_CHANGED() ns.MarkDirty("bnet") end

-------------------------------------------------------------------------------
-- Einladungsklang. Blizzards Dialog spielt ihn, bevor wir ablehnen können. Darum ist die Datei stumm, und
-- für Einladungen, die durchkommen, spielt das Addon ihn selbst im nächsten Bild.
-------------------------------------------------------------------------------
local muted = false
local function SetMuted(on)
    if on == muted then return end
    muted = on
    if on then MuteSoundFile(INVITE_FILE) else UnmuteSoundFile(INVITE_FILE) end
end

local function WantsMute()
    local db = ns.db
    return db.muteInviteSound or db.blockedPlayers ~= "" or db.blockGroupInvites or db.blockRequestInvites or db.blockDuels
end

local soundUntil = 0
function ns.PlayInviteSound()
    -- ganz stumm gewünscht, oder nichts ist stumm geschaltet und Blizzard hat ihn schon gespielt
    if ns.db.muteInviteSound or not WantsMute() or GetTime() < soundUntil then return end
    soundUntil = GetTime() + 2
    C_Timer.After(0, function()
        SetMuted(false)
        PlaySound(INVITE_KIT)
        C_Timer.After(2, ns.Apply)
    end)
end

-- Einstellungen wirksam machen; läuft nach jeder Änderung
function ns.Apply()
    ns.CompleteLists()
    ns.MarkDirty("listed")
    SetMuted(WantsMute())
end

-------------------------------------------------------------------------------
-- Start
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
ns.eventFrame = frame

function ns.StartBlocking()
    BuildPatterns()
    for event in pairs(events) do frame:RegisterEvent(event) end
    local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    add("CHAT_MSG_WHISPER", WhisperFilter)
    for _, event in ipairs({ "CHAT_MSG_SYSTEM", "CHAT_MSG_BG_SYSTEM_NEUTRAL", "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE" }) do
        add(event, SystemFilter)
    end
    -- selbst um eine Einladung gebeten: die Antwort nicht ablehnen
    if C_PartyInfo and C_PartyInfo.RequestInviteFromUnit then
        hooksecurefunc(C_PartyInfo, "RequestInviteFromUnit", function(name) ns.NoteContact(name) end)
    end
    if C_SocialQueue and C_SocialQueue.RequestToJoin then
        hooksecurefunc(C_SocialQueue, "RequestToJoin", function() expectInviteUntil = GetTime() + 120 end)
    end
    -- Blizzard zeigt nach jeder Antwort die nächste wartende Anfrage, ohne neues Ereignis
    if type(UpdateInviteConfirmationDialogs) == "function" then
        hooksecurefunc("UpdateInviteConfirmationDialogs", function() C_Timer.After(0, events.GROUP_INVITE_CONFIRMATION) end)
    end
    ns.Apply()
    if C_GuildInfo and C_GuildInfo.GuildRoster and IsInGuild() then C_GuildInfo.GuildRoster() end
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ns.NAME then
            self:UnregisterEvent("ADDON_LOADED")
            ns.LoadDB()
        end
    elseif event == "PLAYER_LOGIN" then
        ns.StartBlocking()
        if ns.StartUI then ns.StartUI() end
        if C_AddOns.IsAddOnLoaded("SilentBlock") then ns.Print(ns.L["SilentBlock is still active. Turn it off in the addon list, this addon replaces it."]) end
    elseif event == "PLAYER_LOGOUT" then
        SetMuted(false) -- die Stummschaltung überlebt sonst das Neuladen, auch wenn das Addon abgeschaltet wird
    elseif events[event] then
        events[event](...)
    end
end)
