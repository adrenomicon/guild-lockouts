# Guild Lockouts

A guild manager add-on for World of Warcraft: Forever, made for our guild
&lt;Gentlemen Take Polaroids&gt; by [adrenomicon](https://github.com/adrenomicon).

See who is saved to which raid, line up resets, organize events with signups and roles,
check your roster before you invite, plan raid groups and loot rules, answer and manage
whisper requests, and keep a private player book with auto-invite / auto-decline lists.

## Features

**Guild and group overview**
- **Lockouts**: raid and dungeon saves of everyone with the add-on, with reset times and a "New event" button when resets line up.
- **Guild**: the whole roster with add-on status, level, role, iLvl, GS, attunement, zone and saves; sort by column; filter by class, level 60 only, attunement, role and "Saved to" a raid; invite from the list.
- **Group**: your party or raid in the same detail, with Food and Flask pass/fail columns, a Ready check (level, GS under your minimum, already saved, attunement, online), buttons to post problems and buffs to the group, and a Remove button for players under your minimum GS.
- **Professions**: professions and skill levels of everyone with the add-on.
- **Gear**: iLvl and GS everywhere, read from the add-on, from tooltips you hover over, or by inspecting.
- Class and role icons throughout the lists.

**Events**
- Create events and sign up as Tank, Healer or DPS; the organizer accepts, sets standby or declines, posts the roster to guild or group chat and invites accepted players.
- Roster with column headers, buttons greyed out for the current status, roster warnings, reminders 30 and 5 minutes before the start, a "new event" popup with a counter on the tab.
- Attendance recorded 10 minutes after the start, with a reliability score per player.
- **Recurring events**: the **Recurring...** button sets up a schedule (raid, weekday, time in server time, 1 to 7 days ahead, optional guild announcement). The add-on creates the next event by itself while you play. Schedules can be paused or removed; no duplicates, and an event you cancelled is not made again.
- **Attunement announcement**: when you complete an attunement, `[Guild Lockouts] Name has completed the Onyxia attunement!` is posted to guild chat, once per attunement and character, and quietly skipped at login.

**Raid manager**
- Group planner with 8 groups of 5 (role, class, GS and marks per slot): click to swap, auto-fill, apply to the game, reset layout.
- Right-click assignments: assistant, main tank, main assist, leader, master looter, remove.
- Raid size and wanted tanks / healers / damage as drop-downs; common setups for Barrow Deeps, Hyjal Summit and Onyxia's Lair with an info line for the loaded setup; your own templates.
- Loot rules (MS>OS, soft reserve, hard reserve, loot council), a minimum GS with flagging, and a left panel with members, roles, gear, loot, what is still needed and filled spots.
- Auto-response to whispers asking for a spot, with placeholders, and a "filled" reply for classes or roles you closed under Open spots.
- LFM announcer: one message with placeholders, posted by button or on a timer to guild, say, yell, group or any joined channel.
- Buff check, and a backup of all Raid manager settings (copy as text, paste to restore or share).

**Whispers and players**
- **Whispers**: one line per player with older messages nested under it, Invite / Decline buttons, a Locate button, a decline reply, reliability and GS next to the name, and a popup with a sound for new requests.
- **Players** (private): a player book filled from your groups, 3-star ratings you click, tags and a note, reliability, class and role; auto-invite and auto-decline lists with export, import and sharing to the guild or group (the receiver confirms first); name suggestions from friends, guild, group and your book.

**Loot**
- **Loot log**: what your group members receive, with item tooltips; a per-player view totals epics, rares and uncommons.
- **Soft reserves**: add by player and item with name and item suggestions, import / export, post the list to the group, a message when a reserved item appears in a loot window, reserved drops marked green or red in the log.
- **Wishlist**: items for your own character and for friends, with where they drop; they tick themselves off when looted or when they land in your bags, or by hand.

**Quality of life**
- Ways in: `/glk`, a minimap button (its tooltip shows the next event, waiting requests and your next reset), a side tab on the game's Looking For Group window and a button on its Guild window.
- Info tab with status, commands, a short guide, the download link, diagnostics, data reset and settings backup; a Classic look you can switch on; a Share button with the download link; a notice when a guildmate runs a newer version.
- Distributed through GitHub releases that build the zip automatically.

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
3. Start the game (or type `/reload`) and open it with `/glk`, the minimap button, the side tab on the game's Looking For Group window, or the **Guild Lockouts** button at the bottom left of its Guild window.

## Update

Download the newest zip the same way, replace the `GuildLockouts` folder and `/reload`.
The add-on prints a chat message when a guildmate runs a newer version. The **Share**
button (bottom bar) and the **Info** tab show the download link to copy or post to guild chat.

## Tabs

| Tab | What it does |
| --- | --- |
| **Lockouts** | Raid and dungeon saves of everyone with the add-on, with reset times. Aligned resets can be turned into an event. Filter: all, raids, dungeons. |
| **Events** | Create events, sign up as Tank, Healer or DPS. The organizer accepts, declines or sets standby, invites accepted players and can post the roster to guild or group chat. Shows roster warnings. A popup and a green "(n new)" counter on the tab announce events created by others. The **Recurring...** button sets up schedules (for example Onyxia's Lair every Wednesday at 20:00 server time): the add-on then creates the next event by itself a few days ahead, optionally announcing it in guild chat, as long as you are playing. |
| **Guild** | Whole guild roster with add-on status, level, role, item level, gear score, attunement, zone and saves. Click a column to sort. Filter by class, level 60 only, attunement, role and **Saved to** a raid. Invite from here. |
| **Group** | Your current party or raid in the same detail, with item level and gear score (inspected for players without the add-on), averages, and whether each player is saved (SAVED) or free for a chosen raid. A **Ready** column checks level, gear score against your minimum, "already saved", attunement and online state for the raid picked under *Saved to*; **Post problems to group** tells the group who is not ready, and **Buff check** tells it who has no food or flask/elixir (only players close enough to be seen are checked; `/glk buffs` shows the result to you only). |
| **Raid** | Raid manager, see below. |
| **Whispers** | Inbox of players who whispered you for a spot ("inv", "raid", "spot"...), one line per player, newest first, with class, gear score if known and their latest message. Every further whisper from the same player is added under that line (the **+ 3** button unfolds the whole conversation) instead of creating new lines. **Locate** looks the player up with the game's /who and shows their level and zone. **Invite** (turns a full party into a raid first) or **Decline** (sends your decline reply, which you edit in the bar on top) sit right next to the line. The tab shows a green count of unanswered requests, and a popup with a sound announces a new request when you are not looking at this tab (click it to jump here). |
| **Players** | Your private player book, stored only on your computer. People you group with are noted automatically (class, role, level, where, when). Rate them 0 to 3 stars, add tags (Good tank, Reliable, Late, No-show, ...) and a short note with the **Note** button, see their **Reliability** (how often they came to the events you organized, from the attendance record), put them on an **auto-invite** or **auto-decline** list, or add a name by hand. See below. |
| **Loot** | Log of what your group members receive (uncommon and better), newest first, with the item shown as in chat. *Per player* totals the items, epics and rares each person got; the sidebar sets the lowest quality shown and clears the log. **Soft reserves** is your reserve list: type a player and an item and press *Add reserve*; names are suggested while you type, and so are item names (from the Dungeon Journal add-on's loot lists if you have it, and from your own loot log). You can also shift-click an item into the item box. **Import / Export** pastes a whole list (one "Player, Item" line each, also two spreadsheet columns) or copies yours, and **Post reserves to group** tells the group the list. When a loot window opens, the add-on says which of its items are reserved and by whom (to the group chat if you lead, else only to you), and the loot log marks each reserved drop green when a reserving player got it and red with "!" when somebody else did. |
| **Wishlist** | Items you want, for your own character and for friends or alts: type who it is for and the item (names are suggested while you type; the Dungeon Journal add-on's loot lists show where an item drops). Items tick themselves off as "Got it" when the owner is seen looting them or, for your own character, when they appear in your bags or on your character; you can also tick them by hand. Filter: everything, my character, friends and others, still missing, got it. |
| **Professions** | Professions and skill levels of everyone with the add-on, filterable by profession. Green means maxed. |
| **Info** | Add-on status, commands, a short guide, the download link, diagnostics, a data reset button, **Settings backup** (copy all Raid manager settings and templates as one line of text, or paste a backup to restore or share them) and the **Look** switch (flat dark style, or the game's classic panel, button and tab artwork; needs a reload). |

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
- **LFM announcer** (bottom of the tab): one message with placeholders (`%raid%`, `%wanted%`, `%loot_rules%`, `%size%`, `%current%`, `%min_gs%`, `%closed%`), a channel (guild, say, yell, party/raid or any channel you joined) and a **Post now** button. *Repeat* posts it again every 1 to 10 minutes while Raid manager is ON and spots are still open. The game may refuse automatic posts to some channels; Post now always works from a click.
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
- Attunement checks for Onyxia (others shown as "soon"); only active attunements are announced in guild chat.

## Commands

| Command | Does |
| --- | --- |
| `/glk` | Open or close the window |
| `/glk role tank\|healer\|dps` | Set your role (also the buttons in the window) |
| `/glk minimap` | Show or hide the minimap button (drag it to move; hover it for the next event, waiting requests and your next reset) |
| `/glk remind` | Turn event reminders, new-event popups and new-request popups on or off |
| `/glk attune` | Turn the guild chat announcement of a completed attunement on or off (on by default; one message per attunement and character) |
| `/glk attuneinfo` | Show how each attunement was detected (for bug reports) |
| `/glk attunetest` | Post a test attunement message |
| `/glk attunereset` | Forget announced attunements so they can be announced again |
| `/glk buffs` | Show the food / flask check to you only |
| `/glk gs` | Gear score diagnostics (what was read from tooltips and inspects) |
| `/glk alerttest`, `/glk testrel`, `/glk testloot` | Test the request popup, reliability and loot messages |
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
