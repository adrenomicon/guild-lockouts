# Guild Lockouts

A guild manager add-on for World of Warcraft: Forever, made for our guild
&lt;Gentlemen Take Polaroids&gt; by [adrenomicon](https://github.com/adrenomicon).

See who is saved to which raid, line up resets, organize events with signups and roles,
check your roster before you invite, plan raid groups and loot rules, answer and manage
whisper requests, and keep a private player book with auto-invite / auto-decline lists.

## How it works

The game cannot show you other players' lockouts, attunement or professions. Guild Lockouts
solves that by letting players who run the add-on share their own data through a hidden
add-on channel (guild, plus party or raid when grouped). Nothing leaves the game and nothing
is sent to any website.

- Everyone who should show up in the lists needs the add-on. A grey **?** means that
  player does not run it (or runs an older version), so the data is unknown.
- Item level and gear score of players without the add-on are estimated by inspecting them
  (they have to be in range) and shown with a **~**.
- Please keep your version up to date: some columns (for example gear score) only appear for
  players on a recent version.

## Install

1. Download the newest `GuildLockouts-vX.Y.Z.zip` from the
   [Releases page](https://github.com/adrenomicon/guild-lockouts/releases).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns\` so that the folder
   `GuildLockouts` sits directly inside `AddOns`.
3. Start the game (or type `/reload`) and open it with `/glk` or the minimap button.

## Update

Download the newest zip the same way, replace the `GuildLockouts` folder and `/reload`.
The add-on prints a chat message when a guildmate runs a newer version. The **Share**
button (bottom bar) and the **Info** tab show the download link to copy or post to guild chat.

## Tabs

| Tab | What it does |
| --- | --- |
| **Lockouts** | Raid and dungeon saves of everyone with the add-on, with reset times. Aligned resets can be turned into an event. Filter: all, raids, dungeons. |
| **Events** | Create events, sign up as Tank, Healer or DPS. The organizer accepts, declines or sets standby, invites accepted players and can post the roster to guild or group chat. Shows roster warnings. A popup and a green "(n new)" counter on the tab announce events created by others. |
| **Guild** | Whole guild roster with add-on status, level, role, item level, gear score, attunement, zone and saves. Click a column to sort. Filter by class, level 60 only, attunement, role and **Saved to** a raid. Invite from here. |
| **Group** | Your current party or raid in the same detail, with item level and gear score (inspected for players without the add-on), averages, and whether each player is saved (SAVED) or free for a chosen raid. |
| **Raid** | Raid manager, see below. |
| **Whispers** | Inbox of players who whispered you for a spot ("inv", "raid", "spot"...), one line per player, newest first, with class, gear score if known and their latest message. Every further whisper from the same player is added under that line (the **+ 3** button unfolds the whole conversation) instead of creating new lines. **Locate** looks the player up with the game's /who and shows their level and zone. **Invite** (turns a full party into a raid first) or **Decline** (sends your decline reply, which you edit in the bar on top) sit right next to the line. The tab shows a green count of unanswered requests. |
| **Players** | Your private player book, stored only on your computer. People you group with are noted automatically (class, role, level, where, when). Rate them 0 to 3 stars, put them on an **auto-invite** or **auto-decline** list, or add a name by hand. See below. |
| **Professions** | Professions and skill levels of everyone with the add-on, filterable by profession. Green means maxed. |
| **Info** | Add-on status, commands, a short guide, the download link, diagnostics, a data reset button and the **Look** switch (flat dark style, or the game's classic panel, button and tab artwork; needs a reload). |

Raids known by the **Saved to** filters: Onyxia's Lair, Hyjal Summit, Barrow Deeps, plus any
other raid that shows up in a member's saves.

## Raid manager

- **Group planner**: 8 groups of 5 with role, class color and gear score in every slot and an
  average gear score under each group. Click a player, then another slot, to swap or move.
  *Auto-fill* puts tanks in group 1, spreads healers and fills the rest with damage.
  *Apply groups* moves players in the game (raid leader or assist needed). *Reset layout*
  takes over the groups as they are now. Orange slots are not in their planned group yet.
- **Loot rules**: MS>OS, Soft reserve, Hard reserve, Loot council. *Send loot rules* posts
  them to raid or party chat; as leader it also sets master looter or group loot.
- **Raid size and roles**: drop-downs for the raid size (Auto, 10, 20, 25, 40) and for how many
  tanks, healers and damage dealers you want (0 to 40 each). The left panel shows what is still needed.
- **Auto-response**: while *Raid manager* is ON and you are grouped, the add-on answers
  whispers such as "inv", "raid" or "spot" once per player every 15 minutes. The text is yours,
  with the placeholders `%wanted%`, `%loot_rules%`, `%size%`, `%current%` and `%closed%`.
- **Minimum GS**: type a number next to the raid size (0 = off). Nobody is declined for it. Players in your group below it are flagged in red, with a chat warning, as soon as their gear score is known: from the add-on, from a tooltip you hovered, or by inspecting them (they have to be close). Shown as "!" on the Group and Raid tabs; the Group tab also has a **Remove** button (asks first) for flagged players.
- **Open spots**: switch a class (Hunter, Mage, ...) or a role (Tank, Healer, DPS) to "filled".
  Players asking as that class or role get your *Filled reply* (for example "Sorry, %class%
  spots are filled right now.") instead. The class is read from the game, so "inv" is enough.
- **Templates**: save the group layout, loot rules, size, ratios and reply texts under a name
  and load it again later, even before the raid has formed.

## Players: ratings, auto-invite and auto-decline

- **Rating**: the *Rate* button cycles 0 to 3 stars. Ratings are private and never shared.
- **Lists**: the list button cycles *No list*, *Invite*, *Decline*. While **Raid manager is ON**:
  - a listed *auto-invite* player who whispers a request is invited right away (a full party
    is converted to a raid, up to 40 players, leader or assist needed);
  - a listed *auto-decline* player's request gets your decline reply, and their group invites
    to you are declined.
  - Each player is handled at most once per 15 minutes, and plain chat from a listed friend
    is left alone.
- **Add by name**: the sidebar adds a name to either list without having grouped with them. While you type, your friends and guild members matching the letters are suggested; click one to fill it in.
- **Export / Share**: copies the two lists as one line of text (`GLP1:...`) or sends them to the
  guild or your group. **Import** pastes such a line. Receivers get a confirmation question
  and only entries they do not have yet are added, so nobody can overwrite your lists.
  Only the lists are shared, never ratings.

## Event extras

- Roster warnings: missing tank or healer, players not attuned, players below level 60.
- Reminders as a chat line, popup and sound 30 and 5 minutes before the start.
- Attendance for organizers, recorded 10 minutes after the start when you are in a group.
- Attunement checks for Onyxia (others shown as "soon").

## Commands

| Command | Does |
| --- | --- |
| `/glk` | Open or close the window |
| `/glk role tank\|healer\|dps` | Set your role (also the buttons in the window) |
| `/glk minimap` | Show or hide the minimap button (drag it to move) |
| `/glk remind` | Turn event reminders and new-event popups on or off |
| `/glk attendance` | Print attendance of players on your events |
| `/glk share` | Show the download link to give to guildmates |
| `/glk refresh` | Ask everyone for fresh data |
| `/glk reset` | Clear cached data of other players and ask for it again |
| `/glk debug`, `/glk skills` | Diagnostics for bug reports |

## Reporting a problem

Turn on Lua errors with `/console scriptErrors 1`, `/reload`, repeat what went wrong and
send the error text together with the output of `/glk debug`.

## Releasing a new version (maintainers)

1. Bump the version in `Core.lua` (`GL.VERSION`) and in `GuildLockouts.toc`.
2. Check that every `.lua` file compiles with real Lua 5.1 (WoW's version; it allows at most
   60 upvalues per function and 200 locals per function).
3. Commit, then `git tag vX.Y.Z` and `git push origin main vX.Y.Z`.
4. GitHub Actions builds `GuildLockouts-vX.Y.Z.zip` and publishes the release.

The share link shown in the add-on is fixed in `Extras.lua` (`GL.SHARE_URL`).
