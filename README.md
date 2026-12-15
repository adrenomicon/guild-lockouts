# Guild Lockouts

A World of Warcraft: Forever add-on for our guild &lt;Gentlemen Take Polaroids&gt;.
Shows raid and dungeon lockouts of guild members, lines up resets, and helps organize
events: signups, roles, item level, attunement, professions, and a roster check
before you invite.

Every guild member must run the add-on. The game has no way to see other players'
lockouts, so players share their own data with each other through the add-on channel.

## Install

1. Download the newest `GuildLockouts-vX.Y.Z.zip` from the
   [Releases page](https://github.com/adrenomicon/guild-lockouts/releases/latest).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns\` so that the folder
   `GuildLockouts` sits directly inside `AddOns`.
3. Start the game (or type `/reload`) and open it with `/glk` or the minimap button.

## Update

Download the newest zip the same way and replace the `GuildLockouts` folder.
The add-on prints a chat message when a guildmate runs a newer version.

## What it does

| Tab | Shows |
| --- | --- |
| Lockouts | Saves of everyone with the add-on; aligned resets can become an event |
| Events | Create events, sign up as Tank/Healer/DPS, organizer accepts, declines or sets standby |
| Guild | Roster with add-on status, level, role, attunement, zone, saves; sort, filter, invite |
| Group | Your party or raid with the same details, so nobody has to be asked one by one |
| Raid | Raid manager: plan the 8 raid groups (auto-fill by role, apply to the game), loot rules, auto-reply to whispers, templates |
| Professions | Professions and skill levels of everyone running the add-on |
| Info | Add-on status, commands and the download link |

Event extras: roster warnings (missing tank/healer, not attuned, below level 60),
post the roster to guild or group chat, reminders 30 and 5 minutes before the start,
attendance tracking for organizers.

## Commands

| Command | Does |
| --- | --- |
| `/glk` | Open or close the window |
| `/glk role tank\|healer\|dps` | Set your role (also possible with the buttons in the window) |
| `/glk minimap` | Show or hide the minimap button |
| `/glk remind` | Turn event reminders on or off |
| `/glk attendance` | Print attendance of players on your events |
| `/glk share` | Show the download link to give to guildmates |
| `/glk reset` | Clear cached data of other players and ask for it again |
| `/glk debug`, `/glk skills` | Diagnostics for bug reports |

## Releasing a new version (maintainers)

1. Bump the version in `Core.lua` (`GL.VERSION`) and in `GuildLockouts.toc`.
2. Commit, then `git tag vX.Y.Z` and `git push origin main vX.Y.Z`.
3. GitHub Actions builds the zip and publishes the release.
