-- Statische Prüfung in tools/build.sh. Das Spiel läuft mit Lua 5.1.
std = "lua51"
max_line_length = false
unused_args = false
exclude_files = { "src/Libs/**" }
globals = { "SlashCmdList" }
read_globals = {
    "Menu",
    "GetPlayerInfoByGUID",
    "BNGetNumFriends", "C_AddOns", "C_BattleNet", "C_DuelInfo", "C_FriendList", "C_GuildInfo", "C_PartyInfo", "C_PetBattles",
    "C_SocialQueue", "C_Timer", "C_TooltipInfo", "CancelDuel", "ChatFrameUtil", "ChatFrame_AddMessageEventFilter", "ChatFrame_SendTell",
    "CreateFrame", "DeclineGroup", "DeclineGuild", "ERR_DUEL_CANCELLED", "Enum", "GameTooltip", "GetGuildRosterInfo",
    "GetInviteConfirmationInfo", "GetLocale", "GetMaxPlayerLevel", "GetNextPendingInviteConfirmation", "GetNormalizedRealmName",
    "GetNumGuildMembers", "GetRealmName", "GetTime", "GuildInviteFrame", "IsGUIDInGroup", "IsGuildMember", "IsInGuild", "IsShiftKeyDown",
    "LEVEL", "LE_INVITE_CONFIRMATION_QUEUE_WARNING", "LFGInvitePopup", "LibStub", "MuteSoundFile", "PixelUtil", "PlaySound", "QuestSessionManager", "RespondToInviteConfirmation",
    "STANDARD_TEXT_FONT", "Settings", "StaticPopupSpecial_Hide", "StaticPopup_Hide", "UIParent", "UISpecialFrames", "UnitInParty",
    "UnitInRaid", "UnitLevel", "UnitTokenFromGUID", "UnmuteSoundFile", "UpdateInviteConfirmationDialogs", "date", "hooksecurefunc", "issecretvalue", "wipe",
}
