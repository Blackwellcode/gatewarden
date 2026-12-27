local unpack = table.unpack or unpack
-- Offline-Testlauf fuer src/Core.lua und src/Block.lua (Lua 5.1-kompatibel).
local Wow = assert(loadfile("tests/wow.lua"))()

local passed, failed = 0, 0

local function assertTrue(cond, msg)
    if not cond then error(msg or "Erwartet: true", 2) end
end

local function assertFalse(cond, msg)
    if cond then error(msg or "Erwartet: false", 2) end
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error((msg and (msg .. ": ") or "") .. "erwartet=" .. tostring(expected) .. ", erhalten=" .. tostring(actual), 2)
    end
end

local function makeNS()
    local printed = {}
    local ns = {
        L = setmetatable({}, { __index = function(_, k) return k end }),
        Print = function(_, msg) printed[#printed + 1] = msg end,
        _printed = printed,
    }
    return ns
end

local function boot(preLoad, preLogin)
    local wow = Wow.new()
    if preLoad then preLoad(wow) end
    local ns = makeNS()
    assert(loadfile("src/Core.lua"))("TestAddon", ns)
    assert(loadfile("src/Block.lua"))("TestAddon", ns)
    wow.fireEvent("ADDON_LOADED", "TestAddon")
    if preLogin then preLogin(wow, ns) end
    wow.fireEvent("PLAYER_LOGIN")
    return wow, ns
end

local function setLevel(wow, guid, level)
    local unit = "unit_" .. guid
    wow.state.unitTokens[guid] = unit
    wow.state.unitLevels[unit] = level
end

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("PASS " .. name)
    else
        failed = failed + 1
        print("FAIL " .. name .. " - " .. tostring(err))
    end
end

-- 1. Uebernahme alter Einstellungen aus SilentBlockDB
test("1a_legacy_db_migration_filters_unknown_and_wrong_types", function()
    local _, ns = boot(function()
        _G.SilentBlockDB = {
            blockWhispers = false,
            minWhisperLevel = 25,
            whitelistKeywords = "raid,mythic",
            unknownKey = "wegdamit",
            blockDuels = "nicht-boolean",
            allowBnet = 123,
        }
    end)
    assertEq(ns.db.blockWhispers, false, "blockWhispers uebernommen")
    assertEq(ns.db.minWhisperLevel, 25, "minWhisperLevel uebernommen")
    assertEq(ns.db.whitelistKeywords, "raid,mythic", "whitelistKeywords uebernommen")
    assertEq(ns.db.unknownKey, nil, "unbekannter Schluessel verworfen")
    assertEq(ns.db.blockDuels, true, "falscher Typ blockDuels auf Default")
    assertEq(ns.db.allowBnet, true, "falscher Typ allowBnet auf Default")
end)

test("1b_legacy_db_not_overwritten_on_second_start", function()
    local wow = Wow.new()
    _G.SilentBlockDB = {
        blockWhispers = false,
        minWhisperLevel = 30,
    }
    local ns1 = makeNS()
    assert(loadfile("src/Core.lua"))("TestAddon", ns1)
    assert(loadfile("src/Block.lua"))("TestAddon", ns1)
    wow.fireEvent("ADDON_LOADED", "TestAddon")
    assertEq(ns1.db.blockWhispers, false)

    -- Spieler aendert Einstellung; SilentBlockDB hat weiterhin alten Wert
    ns1.db.blockWhispers = true
    ns1.db.minWhisperLevel = 55

    -- Zweiter Start mit bereits bestehender TestAddonDB
    local ns2 = makeNS()
    assert(loadfile("src/Core.lua"))("TestAddon", ns2)
    assert(loadfile("src/Block.lua"))("TestAddon", ns2)
    wow.fireEvent("ADDON_LOADED", "TestAddon")
    assertEq(ns2.db.blockWhispers, true, "bestehende Einstellung darf nicht ueberschrieben werden")
    assertEq(ns2.db.minWhisperLevel, 55, "bestehendes minWhisperLevel darf nicht ueberschrieben werden")
end)

-- 2. Fluestern
test("2a_whisper_levels_and_unknown", function()
    local wow, ns = boot(nil, function(w, n)
        w.state.maxLevel = 80
        n.db.useMaxWhisperLevel = true
        n.db.blockUnknownLevel = false
        setLevel(w, "Player-1-LOW", 10)
        setLevel(w, "Player-1-MAX", 80)
    end)

    assertTrue(wow.fireWhisper("CF1", "hallo", "Low-Blackhand", "", 1, "Player-1-LOW"), "niedriges Level geblockt")
    assertFalse(wow.fireWhisper("CF1", "hallo", "Max-Blackhand", "", 2, "Player-1-MAX"), "Hoechstlevel durch")
    assertFalse(wow.fireWhisper("CF1", "hallo", "Unk-Blackhand", "", 3, "Player-1-UNK"), "unbekanntes Level durch wenn Option aus")

    ns.db.blockUnknownLevel = true
    assertTrue(wow.fireWhisper("CF1", "hallo", "Unk-Blackhand", "", 4, "Player-1-UNK"), "unbekanntes Level geblockt wenn Option an")
end)

test("2b_whisper_gm_flag_passes", function()
    local wow = boot(nil, function(w)
        setLevel(w, "Player-1-GM", 1)
    end)
    assertFalse(wow.fireWhisper("CF1", "test", "Gm-Blackhand", "GM", 10, "Player-1-GM"), "GM-Flag durch")
end)

test("2c_whisper_bnet_guild_char_friends_options", function()
    local wow, ns = boot(nil, function(w)
        setLevel(w, "Player-1-BN", 1)
        setLevel(w, "Player-1-GU", 1)
        setLevel(w, "Player-1-CF", 1)
        w.state.bnetFriends = { { guid = "Player-1-BN", characterName = "Bnet", realmName = "Blackhand" } }
        w.state.bnetByGuid["Player-1-BN"] = { isFriend = true }
        w.state.inGuild = true
        w.state.guildMembers = { "Gilde-Blackhand" }
        w.state.guildGuids["Player-1-GU"] = true
        w.state.charFriendGuids["Player-1-CF"] = true
        w.state.charFriendNames["Char-Blackhand"] = true
    end)

    -- Alle an -> durch
    assertFalse(wow.fireWhisper("CF1", "hi", "Bnet-Blackhand", "", 1, "Player-1-BN"), "BNet-Freund an -> durch")
    assertFalse(wow.fireWhisper("CF1", "hi", "Gilde-Blackhand", "", 2, "Player-1-GU"), "Gilde an -> durch")
    assertFalse(wow.fireWhisper("CF1", "hi", "Char-Blackhand", "", 3, "Player-1-CF"), "Charakterfreund an -> durch")

    -- Alle aus -> geblockt
    ns.db.allowBnet = false
    ns.db.allowGuild = false
    ns.db.allowCharacterFriends = false
    assertTrue(wow.fireWhisper("CF1", "hi", "Bnet-Blackhand", "", 4, "Player-1-BN"), "BNet-Freund aus -> geblockt")
    assertTrue(wow.fireWhisper("CF1", "hi", "Gilde-Blackhand", "", 5, "Player-1-GU"), "Gilde aus -> geblockt")
    assertTrue(wow.fireWhisper("CF1", "hi", "Char-Blackhand", "", 6, "Player-1-CF"), "Charakterfreund aus -> geblockt")
end)

test("2d_whisper_group_contact_and_allowed_players", function()
    local wow, ns = boot(nil, function(w, n)
        setLevel(w, "Player-1-GRP", 1)
        setLevel(w, "Player-1-CON", 1)
        setLevel(w, "Player-1-ALL", 1)
        w.state.groupGuids["Player-1-GRP"] = true
        n.db.allowedPlayers = "Erlaubt-Blackhand"
    end)

    assertFalse(wow.fireWhisper("CF1", "hi", "Gruppen-Blackhand", "", 1, "Player-1-GRP"), "Gruppenmitglied durch")
    wow.fireEvent("CHAT_MSG_WHISPER_INFORM", "hallo du", "Kontakt-Blackhand")
    assertFalse(wow.fireWhisper("CF1", "hi", "Kontakt-Blackhand", "", 2, "Player-1-CON"), "selbst angeschriebener Spieler durch")
    assertFalse(wow.fireWhisper("CF1", "hi", "Erlaubt-Blackhand", "", 3, "Player-1-ALL"), "allowedPlayers durch")
end)

-- 3. Stichwoerter als ganzes Wort, Gross-/Kleinschreibung inkl. Umlaute
test("3_whisper_keywords_whole_word_and_umlauts", function()
    local wow = boot(nil, function(w, n)
        setLevel(w, "Player-1-S", 1)
        n.db.whitelistKeywords = "lf,h\195\164ndler,gr\195\188n" -- lf, händler, grün
    end)

    assertFalse(wow.fireWhisper("CF1", "LF tank", "S-Blackhand", "", 1, "Player-1-S"), "LF trifft lf")
    assertTrue(wow.fireWhisper("CF1", "golf spielen", "S-Blackhand", "", 2, "Player-1-S"), "golf trifft nicht lf")
    assertFalse(wow.fireWhisper("CF1", "H\195\132NDLER gesucht", "S-Blackhand", "", 3, "Player-1-S"), "HÄNDLER trifft händler")
    assertFalse(wow.fireWhisper("CF1", "alles GR\195\156N hier", "S-Blackhand", "", 4, "Player-1-S"), "GRÜN trifft grün")
    assertTrue(wow.fireWhisper("CF1", "gr\195\188ner baum", "S-Blackhand", "", 5, "Player-1-S"), "grüner trifft nicht grün")
end)

-- 4. Derselbe lineID in mehreren Chatfenstern
test("4_same_line_id_deduplicated_across_chat_frames", function()
    local wow, ns = boot(nil, function(w)
        setLevel(w, "Player-1-S", 1)
    end)

    local d1 = wow.fireWhisper("ChatFrame1", "spam", "Spam-Blackhand", "", 777, "Player-1-S")
    local d2 = wow.fireWhisper("ChatFrame2", "spam", "Spam-Blackhand", "", 777, "Player-1-S")
    assertTrue(d1, "erstes Fenster geblockt")
    assertEq(d2, d1, "zweites Fenster gleiche Entscheidung")
    assertEq(#ns.log, 1, "nur ein Protokolleintrag")
    assertEq(ns.blockedCount, 1, "blockedCount nur einmal erhoeht")
end)

-- 5. Geheime Werte
test("5_secret_text_or_sender_visible_without_error", function()
    local wow, ns = boot()
    local secText = wow.secret("text")
    local secSender = wow.secret("sender")

    local d1 = wow.fireWhisper("CF1", secText, "Fremd-Blackhand", "", 101, "Player-1-X")
    local d2 = wow.fireWhisper("CF1", "hallo", secSender, "", 102, "Player-1-X")
    assertFalse(d1, "geheimer Text bleibt sichtbar")
    assertFalse(d2, "geheimer Name bleibt sichtbar")
    assertEq(#ns.log, 0, "kein Protokolleintrag bei geheimem Wert")
end)

-- 6. PARTY_INVITE_REQUEST
test("6a_party_invite_stranger_declined_now_and_after_timer", function()
    local wow, ns = boot()
    wow.fireEvent("PARTY_INVITE_REQUEST", "Fremd-Blackhand", true, false, false, false, false, false, "Player-1-STR", false)
    assertEq(wow.countCalls("DeclineGroup"), 1, "sofort DeclineGroup")
    local popups = wow.callsOf("StaticPopup_Hide")
    assertEq(#popups, 1, "sofort StaticPopup_Hide")
    assertEq(popups[1].args[1], "PARTY_INVITE", "Popup-Name PARTY_INVITE")
    assertEq(#ns.log, 1, "Protokolleintrag erstellt")

    wow.runImmediateTimers()
    assertEq(wow.countCalls("DeclineGroup"), 2, "nach Timer erneut DeclineGroup")
    assertEq(wow.countCalls("StaticPopup_Hide"), 2, "nach Timer erneut StaticPopup_Hide")
end)

test("6b_party_invite_friend_not_declined_and_cancels_pending_close_timer", function()
    local wow = boot(nil, function(w)
        w.state.charFriendGuids["Player-1-FRD"] = true
    end)

    -- Zuerst Freund allein
    wow.fireEvent("PARTY_INVITE_REQUEST", "Freund-Blackhand", true, false, false, false, false, false, "Player-1-FRD", false)
    wow.runImmediateTimers()
    assertEq(wow.countCalls("DeclineGroup"), 0, "Freund nicht abgelehnt")

    -- Fremder, danach Freund vor Ablauf des Timers
    wow.fireEvent("PARTY_INVITE_REQUEST", "Fremd-Blackhand", true, false, false, false, false, false, "Player-1-STR", false)
    assertEq(wow.countCalls("DeclineGroup"), 1, "Fremder sofort abgelehnt")
    assertEq(wow.countCalls("StaticPopup_Hide"), 1, "Fremder sofort geschlossen")

    wow.fireEvent("PARTY_INVITE_REQUEST", "Freund-Blackhand", true, false, false, false, false, false, "Player-1-FRD", false)
    wow.runImmediateTimers()
    assertEq(wow.countCalls("DeclineGroup"), 1, "Timer darf erlaubte Einladung nicht schliessen")
    assertEq(wow.countCalls("StaticPopup_Hide"), 1, "Timer darf Popup erlaubter Einladung nicht schliessen")
end)

test("6c_party_invite_block_disabled_does_nothing", function()
    local wow = boot(nil, function(_, n)
        n.db.blockGroupInvites = false
    end)
    wow.fireEvent("PARTY_INVITE_REQUEST", "Fremd-Blackhand", true, false, false, false, false, false, "Player-1-STR", false)
    wow.runImmediateTimers()
    assertEq(wow.countCalls("DeclineGroup"), 0, "Block aus: nichts abgelehnt")
    assertEq(wow.countCalls("StaticPopup_Hide"), 0, "Block aus: kein Popup geschlossen")
end)

-- 7. Duell, Haustierduell, Gildeneinladung, Beitrittsanfrage
test("7a_duel_pet_guild_request_block_strangers_even_without_group_block", function()
    local wow, ns = boot(nil, function(w, n)
        n.db.blockGroupInvites = false
        w.state.pendingInvites = { 42 }
        w.state.inviteInfo[42] = { type = 1, name = "Fremd-Blackhand", guid = "Player-1-REQ" }
    end)

    wow.fireEvent("DUEL_REQUESTED", "Fremd-Blackhand")
    wow.fireEvent("PET_BATTLE_PVP_DUEL_REQUESTED", "Fremd-Blackhand")
    wow.fireEvent("GUILD_INVITE_REQUEST", "Fremd-Blackhand", "SpamGilde")
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")

    assertEq(wow.countCalls("CancelDuel"), 1, "Duell abgelehnt")
    assertEq(wow.countCalls("C_PetBattles.CancelPVPDuel"), 1, "Haustierduell abgelehnt")
    assertEq(wow.countCalls("DeclineGuild"), 1, "Gildeneinladung abgelehnt")
    local resp = wow.callsOf("RespondToInviteConfirmation")
    assertEq(#resp, 1, "Beitrittsanfrage beantwortet")
    assertEq(resp[1].args[1], 42, "richtige Anfrage-ID")
    assertEq(resp[1].args[2], false, "Anfrage abgelehnt")
    assertEq(#ns.log, 4, "4 Eintraege im Protokoll")
end)

test("7b_duel_pet_guild_request_allow_friends_and_friend_referral", function()
    local wow, ns = boot(nil, function(w, n)
        n.db.blockGroupInvites = false
        w.state.charFriendNames["Freund-Blackhand"] = true
        w.state.charFriendGuids["Player-1-FRD"] = true
        w.state.pendingInvites = { 77, 88 }
        w.state.inviteInfo[77] = { type = 1, name = "Freund-Blackhand", guid = "Player-1-FRD" }
        w.state.inviteInfo[88] = { type = 1, name = "Fremd-Blackhand", guid = "Player-1-STR" }
        w.state.inviteReferral[88] = { guid = "Player-1-FRD", name = "Freund-Blackhand" }
    end)

    wow.fireEvent("DUEL_REQUESTED", "Freund-Blackhand")
    wow.fireEvent("PET_BATTLE_PVP_DUEL_REQUESTED", "Freund-Blackhand")
    wow.fireEvent("GUILD_INVITE_REQUEST", "Freund-Blackhand", "FreundeGilde")
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")

    assertEq(wow.countCalls("CancelDuel"), 0, "Freund-Duell durch")
    assertEq(wow.countCalls("C_PetBattles.CancelPVPDuel"), 0, "Freund-Haustierduell durch")
    assertEq(wow.countCalls("DeclineGuild"), 0, "Freund-Gilde durch")
    assertEq(wow.countCalls("RespondToInviteConfirmation"), 0, "Freund-Anfrage und Empfehlung durch")
    assertEq(#ns.log, 0, "keine Protokolleintraege")
end)

test("7c_repeated_pending_invite_confirmation_logs_only_once", function()
    local wow, ns = boot(nil, function(w)
        w.state.nextInviteFn = function() return 99 end
        w.state.inviteInfo[99] = { type = 1, name = "Fremd-Blackhand", guid = "Player-1-REP" }
    end)

    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    assertEq(wow.countCalls("RespondToInviteConfirmation"), 1, "nur einmal abgelehnt")
    assertEq(#ns.log, 1, "nur ein Protokolleintrag")
end)

-- 8. Systemzeilen
test("8a_system_invite_and_join_lines_english", function()
    local wow, ns = boot(nil, function(w, n)
        w.state.charFriendNames["Freund-Blackhand"] = true
        n.db.suppressJoinMessages = false
    end)

    local strangerInvite = "|Hplayer:Fremd-Blackhand|h[Fremd-Blackhand]|h has invited you to join a group."
    local friendInvite = "|Hplayer:Freund-Blackhand|h[Freund-Blackhand]|h has invited you to join a group."
    local joinLine = "Jemand joins the party."

    assertTrue(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", strangerInvite), "Einladungszeile Fremder weg")
    assertFalse(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", friendInvite), "Einladungszeile Freund sichtbar")
    assertFalse(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", joinLine), "Beitrittszeile sichtbar wenn Option aus")

    ns.db.suppressJoinMessages = true
    assertTrue(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", joinLine), "Beitrittszeile weg wenn Option an")
end)

test("8b_system_lines_german_positional_format", function()
    local wow, ns = boot(function()
        _G.ERR_INVITED_TO_GROUP_SS = "|Hplayer:%1$s|h[%2$s]|h hat Euch eingeladen, einer Gruppe beizutreten."
        _G.ERR_JOINED_GROUP_S = "%1$s hat sich der Gruppe angeschlossen."
    end, function(w)
        w.state.charFriendNames["Freund-Blackhand"] = true
    end)

    local strangerDe = "|Hplayer:Fremd-Blackhand|h[Fremd-Blackhand]|h hat Euch eingeladen, einer Gruppe beizutreten."
    local friendDe = "|Hplayer:Freund-Blackhand|h[Freund-Blackhand]|h hat Euch eingeladen, einer Gruppe beizutreten."
    local joinDe = "Spieler hat sich der Gruppe angeschlossen."

    assertTrue(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", strangerDe), "deutsches %1$s Format blockt Fremden")
    assertFalse(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", friendDe), "deutsches %1$s Format laesst Freund durch")
    assertFalse(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", joinDe), "deutsche Beitrittszeile sichtbar wenn Option aus")
    ns.db.suppressJoinMessages = true
    assertTrue(wow.fireChat("CF1", "CHAT_MSG_SYSTEM", joinDe), "deutsche Beitrittszeile weg wenn Option an")
end)

-- 9. Klang
test("9a_sound_unmutes_plays_and_remutes_on_allowed_invite", function()
    local wow = boot(nil, function(w, n)
        n.db.muteInviteSound = false
        n.db.blockGroupInvites = true
        w.state.charFriendGuids["Player-1-FRD"] = true
    end)

    local mutes = wow.callsOf("MuteSoundFile")
    assertTrue(#mutes >= 1, "initial stummgeschaltet")
    for _, c in ipairs(mutes) do
        assertEq(c.args[1], 567451, "nur Datei 567451 stummgeschaltet")
    end

    wow.clearCalls()
    wow.fireEvent("PARTY_INVITE_REQUEST", "Freund-Blackhand", true, false, false, false, false, false, "Player-1-FRD", false)
    wow.runImmediateTimers()

    local unmutes = wow.callsOf("UnmuteSoundFile")
    local plays = wow.callsOf("PlaySound")
    assertEq(#unmutes, 1, "entstummt")
    assertEq(unmutes[1].args[1], 567451, "nur Datei 567451 entstummt")
    assertEq(#plays, 1, "PlaySound abgespielt")
    assertEq(plays[1].args[1], 880, "SoundKit 880")
    assertEq(wow.countCalls("MuteSoundFile"), 0, "noch nicht wieder stummgeschaltet")

    wow.flushTimers(wow.getTime() + 2)
    local remutes = wow.callsOf("MuteSoundFile")
    assertEq(#remutes, 1, "danach wieder stummgeschaltet")
    assertEq(remutes[1].args[1], 567451, "wieder Datei 567451")
end)

test("9b_sound_never_plays_when_mute_invite_sound_true", function()
    local wow = boot(nil, function(w, n)
        n.db.muteInviteSound = true
        w.state.charFriendGuids["Player-1-FRD"] = true
    end)

    wow.fireEvent("PARTY_INVITE_REQUEST", "Freund-Blackhand", true, false, false, false, false, false, "Player-1-FRD", false)
    wow.flushTimers(wow.getTime() + 10)
    assertEq(wow.countCalls("PlaySound"), 0, "nie PlaySound bei muteInviteSound=true")
    for _, c in ipairs(wow.callsOf("MuteSoundFile")) do
        assertEq(c.args[1], 567451, "nur Datei 567451")
    end
end)

test("9c_sound_not_muted_when_all_blocks_and_mute_off", function()
    local wow = boot(nil, function(_, n)
        n.db.blockWhispers = false
        n.db.blockGroupInvites = false
        n.db.blockRequestInvites = false
        n.db.blockGuildInvites = false
        n.db.blockDuels = false
        n.db.muteInviteSound = false
    end)

    assertEq(wow.countCalls("MuteSoundFile"), 0, "nichts stumm wenn alle Blocks und muteInviteSound aus")
end)

-- 10. Protokoll
test("10_log_limit_40_dedupe_count_and_clear", function()
    local _, ns = boot()

    ns.AddLog("whisper", "A-Blackhand", "hi", 1)
    ns.AddLog("whisper", "A-Blackhand", "hi", 1)
    assertEq(#ns.log, 1, "Wiederholung erzeugt keinen neuen Eintrag")
    assertEq(ns.log[1].count, 2, "count erhoeht")

    for i = 1, 45 do
        ns.AddLog("whisper", "S" .. i .. "-Blackhand", "msg" .. i, 1)
    end
    assertEq(#ns.log, 40, "hoechstens 40 Eintraege")
    assertEq(ns.log[1].name, "S45-Blackhand", "neuester Eintrag oben")

    ns.ClearLog()
    assertEq(#ns.log, 0, "ClearLog leert log")
    assertEq(ns.blockedCount, 0, "ClearLog setzt blockedCount zurueck")
end)

-- 11. AllowPlayer
test("11_allow_player_adds_once_no_duplicate", function()
    local _, ns = boot()

    assertTrue(ns.AllowPlayer("Alice-Blackhand"), "erster Eintrag true")
    assertEq(ns.db.allowedPlayers, "Alice-Blackhand")
    assertTrue(ns.AllowPlayer("Alice-Blackhand"), "Wiederholung true")
    assertEq(ns.db.allowedPlayers, "Alice-Blackhand", "kein Doppel bei exakter Wiederholung")
    assertTrue(ns.AllowPlayer("alice-blackhand"), "Kleinschreibung true")
    assertEq(ns.db.allowedPlayers, "Alice-Blackhand", "kein Doppel bei anderer Gross-/Kleinschreibung")
    assertTrue(ns.AllowPlayer("Bob-Blackhand"), "zweiter Spieler")
    assertEq(ns.db.allowedPlayers, "Alice-Blackhand, Bob-Blackhand")
    assertTrue(ns.AllowPlayer("Bob-Blackhand"))
    assertEq(ns.db.allowedPlayers, "Alice-Blackhand, Bob-Blackhand", "kein Doppel fuer zweiten Spieler")
end)

-- 9. Faelle aus der unabhaengigen Pruefung
local STRANGER_INVITE = { "Fremd-Blackhand", true, false, false, false, false, false, "Player-1-STR", false }
local FRIEND_INVITE = { "Freund-Blackhand", true, false, false, false, false, false, "Player-1-FRD", false }
local function invite(wow, args) wow.fireEvent("PARTY_INVITE_REQUEST", unpack(args, 1, 9)) end
local function befriend(wow)
    wow.state.charFriendNames["Freund-Blackhand"] = true
    wow.state.charFriendGuids["Player-1-FRD"] = true
end

test("9a_queue_warning_is_never_declined", function()
    local wow, ns = boot(nil, function(w)
        w.state.pendingInvites = { 5 }
        w.state.inviteInfo[5] = { type = 3, name = "Fremd-Blackhand", guid = "Player-1-STR" }
    end)
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    assertEq(wow.countCalls("RespondToInviteConfirmation"), 0, "Warnung bleibt stehen")
    assertEq(#ns.log, 0, "kein Protokolleintrag")
end)

test("9b_stranger_behind_friend_is_declined_after_friend_answered", function()
    local wow = boot(function(w)
        _G.UpdateInviteConfirmationDialogs = function() end
        befriend(w)
    end)
    local queue = { 1, 2 }
    wow.state.inviteInfo[1] = { type = 1, name = "Freund-Blackhand", guid = "Player-1-FRD" }
    wow.state.inviteInfo[2] = { type = 1, name = "Fremd-Blackhand", guid = "Player-1-STR" }
    wow.state.nextInviteFn = function() return queue[1] end
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    assertEq(wow.countCalls("RespondToInviteConfirmation"), 0, "Freund wartet")
    table.remove(queue, 1)
    UpdateInviteConfirmationDialogs()
    wow.runImmediateTimers()
    local resp = wow.callsOf("RespondToInviteConfirmation")
    assertEq(#resp, 1, "Fremder abgelehnt")
    assertEq(resp[1].args[1], 2, "richtige Anfrage")
end)

test("9c_requested_invite_survives_a_friends_invite_and_counts_once", function()
    local wow = boot(befriend)
    C_SocialQueue.RequestToJoin("group", true, false, false)
    invite(wow, FRIEND_INVITE)
    invite(wow, STRANGER_INVITE)
    assertEq(wow.countCalls("DeclineGroup"), 0, "angefragte Einladung durch")
    invite(wow, STRANGER_INVITE)
    assertEq(wow.countCalls("DeclineGroup"), 1, "die naechste fremde wieder abgelehnt")
end)

test("9d_requested_invite_window_expires", function()
    local wow = boot()
    C_SocialQueue.RequestToJoin("group", true, false, false)
    wow.advance(121)
    invite(wow, STRANGER_INVITE)
    assertEq(wow.countCalls("DeclineGroup"), 1, "nach 121 s abgelehnt")
end)

test("9e_hidden_inviter_is_not_declined", function()
    local wow, ns = boot()
    invite(wow, { wow.secret("name"), true, false, false, false, false, false, wow.secret("guid"), false })
    assertEq(wow.countCalls("DeclineGroup"), 0, "Verborgenes nie ablehnen")
    assertEq(#ns.log, 0, "kein Protokolleintrag")
end)

test("9f_secret_flags_and_line_id_cause_no_error", function()
    local wow = boot()
    setLevel(wow, "Player-1-LOW", 5)
    wow.fireWhisper(nil, "hallo", "Klein-Blackhand", wow.secret("flags"), wow.secret("line"), "Player-1-LOW")
end)

test("9g_level_from_player_info_for_unseen_sender", function()
    local wow, ns = boot()
    ns.db.useMaxWhisperLevel, ns.db.minWhisperLevel, ns.db.blockUnknownLevel = false, 50, false
    wow.state.playerInfoLevels = { ["Player-1-LOW"] = 12, ["Player-1-HIGH"] = 60, ["Player-1-ZERO"] = 0, ["Player-1-SEC"] = wow.secret("Stufe") }
    assertTrue(wow.fireWhisper(nil, "hallo", "Klein-Blackhand", "", 900, "Player-1-LOW"), "Stufe 12 geblockt")
    assertEq(ns.log[1].level, 12, "Stufe im Protokoll")
    assertFalse(wow.fireWhisper(nil, "hallo", "Gross-Blackhand", "", 901, "Player-1-HIGH"), "Stufe 60 durch")
    assertFalse(wow.fireWhisper(nil, "hallo", "Null-Blackhand", "", 902, "Player-1-ZERO"), "0 gilt als unbekannt")
    assertFalse(wow.fireWhisper(nil, "hallo", "Geheim-Blackhand", "", 903, "Player-1-SEC"), "geheime Stufe gilt als unbekannt")
end)

-- 12. „Immer abweisen“
test("12a_blocked_player_never_gets_through", function()
    local wow, ns = boot(nil, function(w, n)
        w.state.charFriendGuids["Player-1-BAD"] = true
        w.state.duelerGuid = "Player-1-BAD"
        setLevel(w, "Player-1-BAD", 80)
        for _, key in ipairs({ "blockWhispers", "blockGroupInvites", "blockRequestInvites", "blockGuildInvites", "blockDuels" }) do n.db[key] = false end
        w.state.pendingInvites = { 5 }
        w.state.inviteInfo[5] = { type = 2, name = "Boese-Blackhand", guid = "Player-1-BAD" }
        w.state.inviteReferral[5] = { guid = "Player-1-BAD", name = "Boese-Blackhand" }
    end)
    assertFalse(wow.fireWhisper(nil, "inv", "Boese-Blackhand", "", 1, "Player-1-BAD"), "vorher durch")
    assertTrue(ns.BlockPlayer("Boese"), "ohne Realm = eigener Realm")
    assertTrue(wow.fireWhisper(nil, "inv", "Boese-Blackhand", "", 2, "Player-1-BAD"), "trotz Freund, Stufe und Stichwort")
    wow.fireEvent("PARTY_INVITE_REQUEST", "Boese-Blackhand", false, false, false, false, false, false, "Player-1-BAD")
    wow.fireEvent("GUILD_INVITE_REQUEST", "Boese-Blackhand", "Gilde")
    wow.fireEvent("DUEL_REQUESTED", "Boese-Blackhand")
    wow.fireEvent("PET_BATTLE_PVP_DUEL_REQUESTED", "Boese-Blackhand")
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    for _, call in ipairs({ "DeclineGroup", "DeclineGuild", "CancelDuel", "C_PetBattles.CancelPVPDuel", "RespondToInviteConfirmation" }) do
        assertEq(wow.countCalls(call), 1, call)
    end
    assertFalse(wow.fireWhisper(nil, "hallo", "Boese-Andererrealm", "", 3, "Player-2-OK"), "gleicher Name, anderer Realm")
end)

test("12b_lists_are_exclusive_and_mute_follows", function()
    local wow, ns = boot(nil, function(_, n)
        for _, key in ipairs({ "muteInviteSound", "blockGroupInvites", "blockRequestInvites", "blockDuels" }) do n.db[key] = false end
    end)
    assertEq(wow.countCalls("MuteSoundFile"), 0, "nichts stumm")
    ns.BlockPlayer("Alice-Blackhand")
    assertEq(wow.countCalls("MuteSoundFile"), 1, "stumm, sobald jemand auf der Liste steht")
    assertTrue(ns.IsBlocked("alice"), "Schreibweise egal")
    ns.AllowPlayer("Alice")
    assertFalse(ns.IsBlocked("Alice"), "nicht mehr geblockt")
    assertTrue(ns.IsAllowed("Alice"), "jetzt erlaubt")
    assertEq(ns.db.blockedPlayers, "", "Liste leer")
    assertEq(wow.countCalls("UnmuteSoundFile"), 1, "wieder hörbar")
    assertFalse(ns.BlockPlayer(nil), "kein Name")
end)

test("12c_logout_unmutes", function()
    local wow = boot()
    assertEq(wow.countCalls("UnmuteSoundFile"), 0, "Start")
    wow.fireEvent("PLAYER_LOGOUT")
    assertEq(wow.countCalls("UnmuteSoundFile"), 1, "nach Logout hörbar")
end)

test("12d_lists_survive_a_realm_change", function()
    local wow, ns = boot()
    ns.BlockPlayer("Bob")
    ns.AllowPlayer("Eva")
    assertEq(ns.db.blockedPlayers, "Bob-Blackhand", "mit Realm gespeichert")
    wow.state.realm, wow.state.normalizedRealm = "Antonidas", "Antonidas"
    ns.Apply()
    assertTrue(ns.IsBlocked("Bob-Blackhand"), "derselbe Bob")
    assertFalse(ns.IsBlocked("Bob"), "Bob von Antonidas ist ein anderer")
    assertTrue(ns.IsAllowed("Eva-Blackhand"), "Eva bleibt erlaubt")
end)

test("12e_name_without_realm_from_another_realm", function()
    local wow, ns = boot(nil, function(_, n) n.db.blockDuels = false end)
    ns.BlockPlayer("Troll-Ferne")
    wow.fireEvent("DUEL_REQUESTED", "Troll")
    assertEq(wow.countCalls("CancelDuel"), 1, "Realm unbekannt: Kurzname genügt")
    wow.state.duelerGuid = "Player-1-HOME"
    wow.state.playerInfoRealms["Player-1-HOME"] = ""
    wow.fireEvent("DUEL_REQUESTED", "Troll")
    assertEq(wow.countCalls("CancelDuel"), 1, "gleichnamiger Spieler vom eigenen Realm bleibt")
    wow.state.duelerGuid = "Player-2-FAR"
    wow.state.playerInfoRealms["Player-2-FAR"] = "Ferne"
    wow.fireEvent("DUEL_REQUESTED", "Troll")
    assertEq(wow.countCalls("CancelDuel"), 2, "Realm aus der GUID")
    assertEq(ns.log[1].name, "Troll-Ferne", "Protokoll nennt den Realm")
end)

test("12f_typed_names_are_forgiving", function()
    local _, ns = boot()
    ns.db.blockedPlayers = "Troll - Ferne; Вася-Гордунни, ,Ärger"
    ns.Apply()
    assertTrue(ns.IsBlocked("Troll-Ferne"), "Leerzeichen am Bindestrich")
    assertTrue(ns.IsBlocked("вася-гордунни"), "kyrillisch klein")
    assertTrue(ns.IsBlocked("ärger-Blackhand"), "Umlaut, Realm ergänzt")
end)

-- 13. Blizzards weitere Fenster
local function FakeDialog(shown)
    local d = { shown = shown, hidden = 0 }
    function d:IsShown() return self.shown end
    function d:HideImmediate() self.shown = false; self.hidden = self.hidden + 1 end
    return d
end

test("13a_lfg_guild_and_quest_dialogs_close", function()
    local wow = boot(nil, function(w)
        w.state.pendingInvites = { 7 }
        w.state.inviteInfo[7] = { type = 2, name = "Fremd-Blackhand", guid = "Player-1-STR" }
    end)
    LFGInvitePopup, GuildInviteFrame = FakeDialog(true), FakeDialog(true)
    local invite, request = FakeDialog(true), FakeDialog(true)
    request.inviteConfirmation = 7
    QuestSessionManager = { ConfirmInviteToGroupReceivedDialog = invite, ConfirmJoinGroupRequestDialog = request }
    wow.fireEvent("PARTY_INVITE_REQUEST", "Fremd-Blackhand", false, false, false, false, false, false, "Player-1-STR")
    wow.fireEvent("GUILD_INVITE_REQUEST", "Fremd-Blackhand", "Gilde")
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    local special = wow.callsOf("StaticPopupSpecial_Hide")
    assertEq(#special, 2, "zwei Sonderfenster")
    assertTrue(special[1].args[1] == LFGInvitePopup and special[2].args[1] == GuildInviteFrame, "die richtigen")
    assertEq(invite.hidden, 1, "Quest-Einladung zu")
    assertEq(request.hidden, 1, "Quest-Anfrage zu")
end)

test("13b_quest_dialog_of_another_request_stays", function()
    local wow = boot(nil, function(w)
        w.state.pendingInvites = { 7 }
        w.state.inviteInfo[7] = { type = 1, name = "Fremd-Blackhand", guid = "Player-1-STR" }
    end)
    local request = FakeDialog(true)
    request.inviteConfirmation = 8
    QuestSessionManager = { ConfirmJoinGroupRequestDialog = request }
    wow.fireEvent("GROUP_INVITE_CONFIRMATION")
    assertEq(request.hidden, 0, "fremder Dialog bleibt")
end)

test("13c_own_invite_request_lets_the_answer_through", function()
    local wow = boot()
    C_PartyInfo.RequestInviteFromUnit("Leiter")
    wow.fireEvent("PARTY_INVITE_REQUEST", "Leiter-Blackhand", false, false, false, false, false, false, "Player-1-LEAD")
    assertEq(wow.countCalls("DeclineGroup"), 0, "selbst angefragt")
end)

test("13d_secret_names_in_duel_and_guild_are_left_alone", function()
    local wow, ns = boot()
    wow.fireEvent("DUEL_REQUESTED", wow.secret("Name"))
    wow.fireEvent("GUILD_INVITE_REQUEST", wow.secret("Name"), wow.secret("Gilde"))
    wow.fireEvent("PET_BATTLE_PVP_DUEL_REQUESTED", wow.secret("Name"))
    assertEq(#ns.log, 0, "nichts abgelehnt")
    wow.fireEvent("GUILD_INVITE_REQUEST", "Fremd-Blackhand", wow.secret("Gilde"))
    assertEq(#ns.log, 1, "geheimer Gildenname stört nicht")
end)

print(string.format("%d bestanden, %d fehlgeschlagen", passed, failed))
os.exit(failed > 0 and 1 or 0)
