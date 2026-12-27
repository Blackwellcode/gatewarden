-- Core: Einstellungen, geschützte Werte, Namen, Vertrauen und Protokoll. Keine Oberfläche.
local addonName, ns = ...
local L = ns.L

ns.NAME = addonName
ns.DB_NAME = addonName .. "DB"
ns.LEGACY_DB = "SilentBlockDB" -- Vorgänger-Addon, dessen Einstellungen einmalig übernommen werden

-- Schlüssel wie beim Vorgänger, damit alte Einstellungen ohne Übersetzung passen
ns.DEFAULTS = {
    blockWhispers = true,
    useMaxWhisperLevel = true,
    minWhisperLevel = 10,
    blockUnknownLevel = false,
    whitelistKeywords = "inv,invite,lf,lfg",
    blockGroupInvites = true,
    blockRequestInvites = true,
    blockGuildInvites = true,
    blockDuels = true,
    allowBnet = true,
    allowGuild = true,
    allowCharacterFriends = true,
    allowedPlayers = "",
    blockedPlayers = "",
    muteInviteSound = true,
    suppressJoinMessages = false,
}

-------------------------------------------------------------------------------
-- Einstellungen
-------------------------------------------------------------------------------
local function CopyKnown(target, source)
    for key, default in pairs(ns.DEFAULTS) do
        local value = source[key]
        if type(value) == type(default) then target[key] = value end
    end
end

function ns.LoadDB()
    local db = _G[ns.DB_NAME]
    if type(db) ~= "table" then
        db = {}
        local legacy = _G[ns.LEGACY_DB]
        if type(legacy) == "table" then CopyKnown(db, legacy) end
        _G[ns.DB_NAME] = db
    end
    for key, default in pairs(ns.DEFAULTS) do
        if type(db[key]) ~= type(default) then db[key] = default end
    end
    if type(db.minimap) ~= "table" then db.minimap = {} end
    if type(db.window) ~= "table" then db.window = {} end
    ns.db = db
    return db
end

function ns.MaxLevel()
    local level = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if type(level) == "number" and level > 0 then return level end
    return 90
end

function ns.MinWhisperLevel()
    if ns.db.useMaxWhisperLevel then return ns.MaxLevel() end
    return math.min(ns.db.minWhisperLevel, ns.MaxLevel())
end

-------------------------------------------------------------------------------
-- Geschützte Werte: im Kampf und in Instanzen darf ein Addon manche Werte nicht lesen
-------------------------------------------------------------------------------
function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

local function ReadableText(value)
    if ns.IsSecret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end
ns.ReadableText = ReadableText

-- Spieler-GUID oder nil
function ns.PlayerGUID(value)
    value = ReadableText(value)
    if value and value:sub(1, 7) == "Player-" then return value end
    return nil
end

-------------------------------------------------------------------------------
-- Namen: immer "name-realm" in Kleinbuchstaben, Realm ohne Leerzeichen, Bindestrich und Apostroph
-------------------------------------------------------------------------------
-- string.lower kennt nur ASCII; Umlaute, Akzente (UTF-8 C3 80 bis C3 9E) und Kyrillisch (D0 81, D0 90 bis D0 AF) von Hand
local function Lower(text)
    text = text:lower():gsub("\195([\128-\158])", function(c)
        if c == "\151" then return nil end -- C3 97 ist das Malzeichen
        return "\195" .. string.char(c:byte() + 32)
    end)
    return (text:gsub("\208([\129\144-\175])", function(c)
        local byte = c:byte()
        if byte == 129 then return "\209\145" end
        if byte < 160 then return "\208" .. string.char(byte + 32) end
        return "\209" .. string.char(byte - 32)
    end))
end
ns.Lower = Lower

local function HomeRealm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName and GetRealmName() or ""
    return (realm:gsub("[%s%-]", ""))
end

-- Ereignisse nennen Spieler fremder Realms manchmal ohne Realm; über die GUID ist er bekannt
function ns.FullName(guid, name)
    name, guid = ReadableText(name), ns.PlayerGUID(guid)
    if not name or not guid or name:find("-", 1, true) then return name end
    local realm = select(7, GetPlayerInfoByGUID(guid))
    if ns.IsSecret(realm) or type(realm) ~= "string" then return name end
    if realm == "" then realm = HomeRealm() end
    return realm ~= "" and name .. "-" .. realm or name
end

-- Liefert vollen Namen, Kurznamen und ob ein Realm dabeistand
function ns.SplitName(name)
    name = ReadableText(name)
    if not name then return nil end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
    if name == "" then return nil end
    local short, realm = name:match("^([^%-]-)%s*%-(.+)$")
    local hasRealm = realm ~= nil
    short = Lower(short or name)
    realm = Lower(realm or HomeRealm()):gsub("[%s%-']", "")
    return short .. "-" .. realm, short, hasRealm
end

-------------------------------------------------------------------------------
-- Vertrauen: wer kommt immer durch?
-------------------------------------------------------------------------------
local contacts = {}      -- Spieler, die in dieser Sitzung selbst angeschrieben oder um Einladung gebeten wurden
local bnetNames, bnetGuids, guildNames, allowed, blocked = {}, {}, {}, {}, {}
local dirty = { bnet = true, guild = true, listed = true }

function ns.MarkDirty(what) dirty[what] = true end

function ns.NoteContact(name)
    local full = ns.SplitName(name)
    if full then contacts[full] = true end
end

local function RefreshBnet()
    dirty.bnet = false
    wipe(bnetNames)
    wipe(bnetGuids)
    if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendGameAccountInfo) then return end
    for i = 1, BNGetNumFriends() or 0 do
        for j = 1, C_BattleNet.GetFriendNumGameAccounts(i) or 0 do
            local info = C_BattleNet.GetFriendGameAccountInfo(i, j)
            if info then
                local guid = ns.PlayerGUID(info.playerGuid)
                if guid then bnetGuids[guid] = true end
                local name, realm = ReadableText(info.characterName), ReadableText(info.realmName)
                if name and realm then
                    local full = ns.SplitName(name .. "-" .. realm)
                    if full then bnetNames[full] = true end
                end
            end
        end
    end
end

local function RefreshGuild()
    dirty.guild = false
    wipe(guildNames)
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return end
    for i = 1, GetNumGuildMembers() or 0 do
        local full = ns.SplitName((GetGuildRosterInfo(i)))
        if full then guildNames[full] = true end
    end
end

local function ReadList(set, text)
    wipe(set)
    for entry in text:gmatch("[^,;\n]+") do
        local full = ns.SplitName(entry)
        if full then set[full] = true end
    end
end

local function RefreshListed()
    if not dirty.listed then return end
    dirty.listed = false
    ReadList(allowed, ns.db.allowedPlayers)
    ReadList(blocked, ns.db.blockedPlayers)
end

function ns.IsAllowed(name)
    RefreshListed()
    local full = ns.SplitName(name)
    return full ~= nil and allowed[full] == true
end

function ns.IsBlocked(name)
    RefreshListed()
    local full = ns.SplitName(name)
    return full ~= nil and blocked[full] == true
end

-- Die Namenslisten gelten für alle Charaktere: ein Name ohne Realm bekommt den Realm, auf dem er eingetragen wurde
function ns.CompleteLists()
    local realm = HomeRealm()
    if realm == "" then return end
    for _, key in ipairs({ "allowedPlayers", "blockedPlayers" }) do
        local names, changed = {}, false
        for entry in ns.db[key]:gmatch("[^,;\n]+") do
            entry = entry:match("^%s*(.-)%s*$")
            if entry ~= "" and not entry:find("-", 1, true) then entry, changed = entry .. "-" .. realm, true end
            if entry ~= "" then names[#names + 1] = entry end
        end
        if changed then ns.db[key] = table.concat(names, ", ") end
    end
end

local function InSet(set, full, short, hasRealm)
    if not full then return false end
    if set[full] then return true end
    if hasRealm then return false end
    -- Ohne Realm-Angabe (z. B. Duell) kann der Spieler von einem anderen Realm sein: Kurzname genügt
    for name in pairs(set) do
        if name:match("^[^%-]+") == short then return true end
    end
    return false
end

-- Für Entscheidungen: steht der Absender auf „Immer abweisen“?
function ns.IsUnwanted(guid, name)
    RefreshListed()
    return InSet(blocked, ns.SplitName(ns.FullName(guid, name)))
end

local function InMyGroup(guid, name)
    if guid and IsGUIDInGroup and IsGUIDInGroup(guid) == true then return true end
    name = ReadableText(name)
    if not name then return false end
    local party = UnitInParty and UnitInParty(name)
    local raid = UnitInRaid and UnitInRaid(name)
    if ns.IsSecret(party) or ns.IsSecret(raid) then return false end
    return (party or raid) and true or false
end

local function IsBnetFriend(guid, full, short, hasRealm)
    if guid then
        local info = C_BattleNet and C_BattleNet.GetAccountInfoByGUID and C_BattleNet.GetAccountInfoByGUID(guid)
        -- Der Client kennt auch „zuletzt getroffene“ Spieler ohne Freundschaft
        if info and not ns.IsSecret(info.isFriend) and info.isFriend ~= false then return true end
    end
    if dirty.bnet then RefreshBnet() end
    return (guid and bnetGuids[guid]) or InSet(bnetNames, full, short, hasRealm)
end

local function IsGuildMate(guid, full, short, hasRealm)
    if guid and IsGuildMember then
        local member = IsGuildMember(guid)
        if not ns.IsSecret(member) and member then return true end
    end
    if dirty.guild then RefreshGuild() end
    return InSet(guildNames, full, short, hasRealm)
end

local function IsCharacterFriend(guid, name)
    if not C_FriendList then return false end
    if guid and C_FriendList.IsFriend and C_FriendList.IsFriend(guid) == true then return true end
    name = ReadableText(name)
    return name ~= nil and C_FriendList.GetFriendInfo ~= nil and C_FriendList.GetFriendInfo(name) ~= nil
end

function ns.IsTrusted(guid, name)
    guid = ns.PlayerGUID(guid)
    local full, short, hasRealm = ns.SplitName(ns.FullName(guid, name))
    if not guid and not full then return false end
    if ns.IsUnwanted(guid, name) then return false end -- „Immer abweisen“ schlägt jede Ausnahme
    if InSet(contacts, full, short, hasRealm) or InMyGroup(guid, name) then return true end
    if InSet(allowed, full, short, hasRealm) then return true end
    local db = ns.db
    if db.allowBnet and IsBnetFriend(guid, full, short, hasRealm) then return true end
    if db.allowGuild and IsGuildMate(guid, full, short, hasRealm) then return true end
    if db.allowCharacterFriends and IsCharacterFriend(guid, name) then return true end
    return false
end

-- Fremd ist nur, wer erkennbar ist: verbirgt das Spiel Name und GUID, wird nichts abgelehnt
function ns.IsStranger(guid, name)
    if not ns.PlayerGUID(guid) and not ReadableText(name) then return false end
    return not ns.IsTrusted(guid, name)
end

-- Entscheidet für Einladungen und Duelle; option: Schlüssel des Schalters
function ns.TurnsAway(option, guid, name)
    return ns.IsUnwanted(guid, name) or ns.db[option] and ns.IsStranger(guid, name)
end

local function Remove(key, full)
    local kept = {}
    for entry in ns.db[key]:gmatch("[^,;\n]+") do
        entry = entry:match("^%s*(.-)%s*$")
        if entry ~= "" and ns.SplitName(entry) ~= full then kept[#kept + 1] = entry end
    end
    ns.db[key] = table.concat(kept, ", ")
end

-- Ein Spieler steht immer nur auf einer der beiden Listen
local function Move(name, from, to)
    local full = ns.SplitName(name)
    if not full then return false end
    RefreshListed()
    local present = (to == "allowedPlayers" and allowed or blocked)[full]
    Remove(from, full)
    if not present then ns.db[to] = ns.db[to] == "" and name or ns.db[to] .. ", " .. name end
    ns.Apply()
    if ns.OnListsChanged then ns.OnListsChanged() end
    return true
end

function ns.AllowPlayer(name) return Move(name, "blockedPlayers", "allowedPlayers") end
function ns.BlockPlayer(name) return Move(name, "allowedPlayers", "blockedPlayers") end

-------------------------------------------------------------------------------
-- Protokoll: nur im Speicher dieser Sitzung, neuestes zuerst. Fremde Nachrichten landen nie auf der Platte.
-------------------------------------------------------------------------------
ns.LOG_LIMIT = 40
ns.log = {}
ns.blockedCount = 0

function ns.AddLog(kind, name, text, level)
    ns.blockedCount = ns.blockedCount + 1
    name = ReadableText(name) or L["Unknown"]
    local newest = ns.log[1]
    if newest and newest.kind == kind and newest.name == name and newest.text == text then
        newest.count = newest.count + 1
        newest.time = date("%H:%M")
    else
        table.insert(ns.log, 1, { kind = kind, name = name, text = text, level = level, time = date("%H:%M"), count = 1 })
        ns.log[ns.LOG_LIMIT + 1] = nil
    end
    if ns.OnLogChanged then ns.OnLogChanged() end
end

function ns.ClearLog()
    wipe(ns.log)
    ns.blockedCount = 0
    if ns.OnLogChanged then ns.OnLogChanged() end
end
