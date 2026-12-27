-- Nachgebildete WoW-API fuer Offline-Tests (Lua 5.1-kompatibel).
local unpack = unpack or table.unpack

local function pack(...)
    return { n = select("#", ...), ... }
end

local baseGlobals = {}
for k, v in pairs(_G) do
    baseGlobals[k] = v
end

local function restoreGlobals()
    for k in pairs(_G) do
        if baseGlobals[k] == nil then
            _G[k] = nil
        end
    end
    for k, v in pairs(baseGlobals) do
        if _G[k] ~= v then
            _G[k] = v
        end
    end
end

local M = {}

function M.new()
    restoreGlobals()

    local secrets = {}
    local calls = {}
    local timers = {}
    local frames = {}
    local chatFilters = {}
    local now = 100

    local state = {
        maxLevel = 80,
        realm = "Blackhand",
        normalizedRealm = "Blackhand",
        inGuild = false,
        guildMembers = {},
        guildGuids = {},
        bnetFriends = {},
        bnetByGuid = {},
        charFriendGuids = {},
        charFriendNames = {},
        groupGuids = {},
        partyNames = {},
        raidNames = {},
        unitTokens = {},
        unitLevels = {},
        playerInfoLevels = {},
        playerInfoRealms = {},
        duelerGuid = nil,
        pendingInvites = {},
        nextInviteFn = nil,
        inviteInfo = {},
        inviteReferral = {},
        loadedAddons = {},
        dateValue = "12:34",
    }

    local function logCall(name, ...)
        local args = pack(...)
        calls[#calls + 1] = { name = name, args = args, n = args.n }
    end

    local function makeSecret(label)
        local obj = {}
        local function forbid(op)
            return function()
                error("Verbotene Operation (" .. op .. ") auf geheimem Wert: " .. tostring(label), 2)
            end
        end
        setmetatable(obj, {
            __index = forbid("index"),
            __newindex = forbid("newindex"),
            __concat = forbid("concat"),
            __lt = forbid("lt"),
            __le = forbid("le"),
            __eq = forbid("eq"),
            __add = forbid("add"),
            __sub = forbid("sub"),
            __mul = forbid("mul"),
            __div = forbid("div"),
            __mod = forbid("mod"),
            __pow = forbid("pow"),
            __unm = forbid("unm"),
            __call = forbid("call"),
            __tostring = forbid("tostring"),
        })
        secrets[obj] = true
        return obj
    end

    -- Basis-Helfer
    _G.wipe = function(t)
        for k in pairs(t) do
            t[k] = nil
        end
        return t
    end

    _G.date = function(fmt)
        if state.dateValue ~= nil then
            return state.dateValue
        end
        return os.date(fmt)
    end

    _G.issecretvalue = function(v)
        return secrets[v] == true
    end

    _G.GetTime = function()
        return now
    end

    _G.GetMaxPlayerLevel = function()
        return state.maxLevel
    end

    _G.GetRealmName = function()
        return state.realm
    end

    _G.GetNormalizedRealmName = function()
        return state.normalizedRealm
    end

    _G.LEVEL = "Level"
    _G.Enum = {
        TooltipDataLineType = {
            UnitLevel = 42,
        },
    }

    -- Systemnachrichten (Standard EN, in Tests ueberschreibbar)
    _G.ERR_INVITED_TO_GROUP_SS = "|Hplayer:%s|h[%s]|h has invited you to join a group."
    _G.ERR_INVITED_ALREADY_IN_GROUP_SS = "|Hplayer:%s|h[%s]|h invited you to join a group, but you are already in one."
    _G.ERR_INVITED_TO_GUILD_SSS = "|Hplayer:%s|h[%s]|h invites you to join %s."
    _G.ERR_REQUESTED_INVITE_TO_GROUP_SS = "|Hplayer:%s|h[%s]|h has requested to join your group."
    _G.ERR_DUEL_CANCELLED = "Duel cancelled."
    _G.ERR_JOINED_GROUP_S = "%s joins the party."
    _G.ERR_LEFT_GROUP_S = "%s leaves the party."
    _G.ERR_RAID_MEMBER_ADDED_S = "%s has joined the raid group."
    _G.ERR_RAID_MEMBER_REMOVED_S = "%s has left the raid group."
    _G.ERR_BG_PLAYER_JOINED_SS = "|Hplayer:%s|h[%s]|h has joined the battle."
    _G.ERR_BG_PLAYER_LEFT_S = "%s has left the battle."
    _G.ERR_PLAYER_JOINED_BATTLE_D = "%d player has joined the battle."
    _G.ERR_PLAYER_LEFT_BATTLE_D = "%d player has left the battle."
    _G.ERR_PLAYERS_JOINED_BATTLE_D = "%d players have joined the battle."
    _G.ERR_PLAYERS_LEFT_BATTLE_D = "%d players have left the battle."
    _G.ERR_PLAYERLIST_JOINED_BATTLE = "Joined battle."
    _G.ERR_PLAYERLIST_LEFT_BATTLE = "Left battle."
    _G.ERR_DUNGEON_DIFFICULTY_CHANGED_S = "Dungeon Difficulty set to %s."
    _G.ERR_RAID_DIFFICULTY_CHANGED_S = "Raid Difficulty set to %s."
    _G.ERR_LEGACY_RAID_DIFFICULTY_CHANGED_S = "Legacy Raid Difficulty set to %s."
    _G.ERR_PLAYER_DIFFICULTY_CHANGED_S = "Difficulty set to %s."
    _G.ERR_LOOT_SPEC_CHANGED_S = "Loot specialization set to %s."

    -- Frames
    _G.CreateFrame = function(frameType, name)
        logCall("CreateFrame", frameType, name)
        local registered = {}
        local scripts = {}
        local shown = false
        local f = {
            _registered = registered,
            _scripts = scripts,
        }
        function f:RegisterEvent(event)
            registered[event] = true
        end
        function f:UnregisterEvent(event)
            registered[event] = nil
        end
        function f:IsEventRegistered(event)
            return registered[event] == true
        end
        function f:SetScript(scriptName, fn)
            scripts[scriptName] = fn
        end
        function f:GetScript(scriptName)
            return scripts[scriptName]
        end
        function f:Show()
            shown = true
        end
        function f:Hide()
            shown = false
        end
        function f:HideImmediate()
            shown = false
        end
        function f:IsShown()
            return shown
        end
        frames[#frames + 1] = f
        return f
    end

    -- Timer
    _G.C_Timer = {
        After = function(delay, fn)
            local d = delay or 0
            logCall("C_Timer.After", d, fn)
            timers[#timers + 1] = { at = now + d, delay = d, fn = fn, ran = false }
        end,
    }

    -- Chatfilter
    _G.ChatFrameUtil = {
        AddMessageEventFilter = function(event, fn)
            logCall("ChatFrameUtil.AddMessageEventFilter", event, fn)
            if not chatFilters[event] then
                chatFilters[event] = {}
            end
            chatFilters[event][#chatFilters[event] + 1] = fn
        end,
    }

    -- hooksecurefunc
    _G.hooksecurefunc = function(arg1, arg2, arg3)
        if type(arg1) == "table" then
            local orig = arg1[arg2]
            arg1[arg2] = function(...)
                local results
                if orig then
                    results = pack(orig(...))
                end
                arg3(...)
                if results then
                    return unpack(results, 1, results.n)
                end
            end
        else
            local orig = _G[arg1]
            _G[arg1] = function(...)
                local results
                if orig then
                    results = pack(orig(...))
                end
                arg2(...)
                if results then
                    return unpack(results, 1, results.n)
                end
            end
        end
    end

    -- Klang, Popups, Einladungen, Duelle
    _G.MuteSoundFile = function(fileID)
        logCall("MuteSoundFile", fileID)
    end
    _G.UnmuteSoundFile = function(fileID)
        logCall("UnmuteSoundFile", fileID)
    end
    _G.PlaySound = function(kitID)
        logCall("PlaySound", kitID)
    end
    _G.StaticPopup_Hide = function(which, data)
        logCall("StaticPopup_Hide", which, data)
    end
    _G.StaticPopupSpecial_Hide = function(frame)
        logCall("StaticPopupSpecial_Hide", frame)
    end
    _G.DeclineGroup = function()
        logCall("DeclineGroup")
    end
    _G.DeclineGuild = function()
        logCall("DeclineGuild")
    end
    _G.CancelDuel = function()
        logCall("CancelDuel")
    end
    _G.C_PetBattles = {
        CancelPVPDuel = function()
            logCall("C_PetBattles.CancelPVPDuel")
        end,
    }
    _G.RespondToInviteConfirmation = function(invite, accept)
        logCall("RespondToInviteConfirmation", invite, accept)
    end
    _G.GetNextPendingInviteConfirmation = function()
        logCall("GetNextPendingInviteConfirmation")
        if state.nextInviteFn then
            return state.nextInviteFn()
        end
        return table.remove(state.pendingInvites, 1)
    end
    _G.GetInviteConfirmationInfo = function(invite)
        local info = state.inviteInfo[invite]
        if not info then return nil end
        return info.type or 1, info.name, info.guid
    end
    _G.C_PartyInfo = {
        GetInviteReferralInfo = function(invite)
            local info = state.inviteReferral[invite]
            if not info then return nil, nil end
            return info.guid, info.name
        end,
        RequestInviteFromUnit = function(name)
            logCall("C_PartyInfo.RequestInviteFromUnit", name)
        end,
    }
    _G.C_SocialQueue = {
        RequestToJoin = function(...)
            logCall("C_SocialQueue.RequestToJoin", ...)
        end,
    }
    _G.C_DuelInfo = {
        GetDuelerInfo = function()
            return state.duelerGuid
        end,
    }

    -- Einheiten & Tooltip
    _G.UnitTokenFromGUID = function(guid)
        return state.unitTokens[guid]
    end
    _G.UnitLevel = function(unit)
        return state.unitLevels[unit]
    end
    _G.GetPlayerInfoByGUID = function(guid) -- gibt nichts zurück, solange der Client den Spieler nicht kennt
        local level = state.playerInfoLevels[guid]
        local realm = state.playerInfoRealms[guid] -- "" heißt eigener Realm
        if level == nil and realm == nil then return end
        return "Magier", "MAGE", "Mensch", "Human", 2, "Klein", realm or "", level
    end

    -- Freunde, Gilde, Gruppe
    _G.BNGetNumFriends = function()
        return #state.bnetFriends
    end
    _G.C_BattleNet = {
        GetFriendNumGameAccounts = function(i)
            return state.bnetFriends[i] and 1 or 0
        end,
        GetFriendGameAccountInfo = function(i, j)
            if j ~= 1 then return nil end
            local f = state.bnetFriends[i]
            if not f then return nil end
            return {
                playerGuid = f.guid,
                characterName = f.characterName,
                realmName = f.realmName,
            }
        end,
        GetAccountInfoByGUID = function(guid)
            return state.bnetByGuid[guid]
        end,
    }
    _G.IsInGuild = function()
        return state.inGuild
    end
    _G.GetNumGuildMembers = function()
        return #state.guildMembers
    end
    _G.GetGuildRosterInfo = function(i)
        return state.guildMembers[i]
    end
    _G.IsGuildMember = function(guid)
        return state.guildGuids[guid] == true
    end
    _G.C_GuildInfo = {
        GuildRoster = function()
            logCall("C_GuildInfo.GuildRoster")
        end,
    }
    _G.C_FriendList = {
        IsFriend = function(guid)
            return state.charFriendGuids[guid] == true
        end,
        GetFriendInfo = function(name)
            if state.charFriendNames[name] then
                return { name = name }
            end
            return nil
        end,
    }
    _G.IsGUIDInGroup = function(guid)
        return state.groupGuids[guid] == true
    end
    _G.UnitInParty = function(name)
        return state.partyNames[name] == true
    end
    _G.UnitInRaid = function(name)
        return state.raidNames[name] == true
    end
    _G.C_AddOns = {
        IsAddOnLoaded = function(name)
            return state.loadedAddons[name] == true
        end,
    }

    -- Steuerungsobjekt fuer Tests
    local wow = {
        calls = calls,
        timers = timers,
        frames = frames,
        state = state,
        secret = makeSecret,
    }

    function wow.getTime()
        return now
    end

    function wow.setTime(t)
        now = t
    end

    function wow.advance(dt)
        now = now + dt
    end

    function wow.clearCalls()
        _G.wipe(calls)
    end

    function wow.callsOf(name)
        local out = {}
        for _, c in ipairs(calls) do
            if c.name == name then
                out[#out + 1] = c
            end
        end
        return out
    end

    function wow.countCalls(name)
        local n = 0
        for _, c in ipairs(calls) do
            if c.name == name then
                n = n + 1
            end
        end
        return n
    end

    function wow.fireEvent(event, ...)
        for _, f in ipairs(frames) do
            local onEvent = f:GetScript("OnEvent")
            if onEvent and f:IsEventRegistered(event) then
                onEvent(f, event, ...)
            end
        end
    end

    function wow.fireChat(chatFrame, event, ...)
        local list = chatFilters[event]
        if not list then return false end
        local dropped = false
        for _, fn in ipairs(list) do
            if fn(chatFrame, event, ...) then
                dropped = true
            end
        end
        return dropped
    end

    function wow.fireWhisper(chatFrame, text, sender, flags, lineID, guid)
        return wow.fireChat(
            chatFrame,
            "CHAT_MSG_WHISPER",
            text,
            sender,
            "",
            "",
            "",
            flags or "",
            0,
            0,
            "",
            0,
            lineID or 0,
            guid or "",
            false,
            false
        )
    end

    function wow.runImmediateTimers()
        local ran = 0
        local snapshot = {}
        for _, t in ipairs(timers) do
            if not t.ran and t.at <= now then
                snapshot[#snapshot + 1] = t
            end
        end
        for _, t in ipairs(snapshot) do
            if not t.ran then
                t.ran = true
                ran = ran + 1
                t.fn()
            end
        end
        return ran
    end

    function wow.flushTimers(maxAt)
        local limit = maxAt or math.huge
        local ran = 0
        while ran < 1000 do
            local best
            for _, t in ipairs(timers) do
                if not t.ran and t.at <= limit then
                    if not best or t.at < best.at then
                        best = t
                    end
                end
            end
            if not best then break end
            best.ran = true
            if best.at > now then
                now = best.at
            end
            ran = ran + 1
            best.fn()
        end
        return ran
    end

    function wow.pendingTimers()
        local n = 0
        for _, t in ipairs(timers) do
            if not t.ran then
                n = n + 1
            end
        end
        return n
    end

    return wow
end

return M
