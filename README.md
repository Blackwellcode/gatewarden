# Gatewarden

**Turns away low-level whispers, stranger invites and duels in World of Warcraft (Retail).** Friends, guild members and your group get through.

![Gatewarden settings](docs/window.png)

## What it does

- **Whispers:** hides whispers from characters below a level you choose, or below maximum level. Messages with words such as "inv" or "lfg" can still get through.
- **Invites:** declines group invites, requests to join your group, guild invites, duels and pet battle duels from strangers. Each one has its own switch.
- **Exceptions:** Battle.net friends, guild members, character friends and a list of players you name. Your group and anyone you whispered this session get through.
- **Always turn away:** a list of players whose whispers, invites and duels never reach you, whatever their level. This beats every exception. Right-click a name in chat or in your friends list, or use the log.
- **Log:** shows everyone turned away since you logged in. Whisper back, let a player through or turn them away for good with one click. The log is never saved to disk.
- **Quiet:** you only hear the invite sound for invites that get through, or never.

## Commands

| Command | Effect |
| --- | --- |
| `/gatewarden` | Open or close the window |
| `/gatewarden log` | Open the log |
| `/gatewarden reset` | Put the window back in the center |
| `/gatewarden debug` | Check that every text in the window was drawn |

`/sb` and `/silentblock` still work.

## Installation

Put the `Gatewarden` folder into `World of Warcraft\_retail_\Interface\AddOns` and restart the game. If you used SilentBlock: start the game once with both active so your settings are taken over, then turn SilentBlock off.

## Limits set by the game

- During boss encounters, Mythic+ and rated PvP the game hides chat content from addons. Whispers are not filtered there.
- The taskbar icon can still flash on an invite.
- The game does not always reveal a sender's level. You decide whether such whispers are hidden.

## Support

Report a problem under [Issues](https://github.com/Blackwellcode/gatewarden/issues). If the addon helps you, you can [buy me a coffee](https://buymeacoffee.com/blackwellcode).

## License

MIT, see [LICENSE](LICENSE). The fonts Barlow and Archivo are under the SIL Open Font License (`src/Media/OFL-Barlow.txt`, `src/Media/OFL-Archivo.txt`). LibStub, CallbackHandler, LibDataBroker and LibDBIcon keep their own licenses.
