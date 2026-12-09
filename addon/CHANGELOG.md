# Mankrik's Fluffers Guildhall: what changed

## 0.9.0 - 2026-12-10

- The raid window (`/gh raid`) draws the loaded roster as its groups. Each player has a role icon and their name in their class colour. A player in the wrong group is on amber, with the group they are in; one who is not in the raid is on grey. Anyone here who is not on the roster is listed underneath.
- Change the groups in the window: click a player to pick them up, then click another player to have the two change places, or a group's name to move them into it. If they are in the raid they are moved in game at once. The change stays in the game; the website keeps the groups it was given.
- Right-click a player on grey to invite them. Shift-right-click any player to open a whisper to them.
- "Groups" now lists the moves it would make first, and makes them when pressed again. `/gh raid groups` does the same in chat. Anyone can see the list; only the raid leader or an assistant can make the moves.
- `/gh raid demo` shows the window with a made-up raid of 40, to see how it works without a group. Nothing real is invited or moved; Clear ends it.
- The "Missing" button is gone, since the window shows who is missing. `/gh raid missing` still prints it in chat.

## 0.8.1 - 2026-12-10

- Saves the guild's message of the day with the roster, for the website's front page.

## 0.8.0 - 2026-12-08

- Shares the professions and recipes of the character you are playing with guildmates who have the addon, so the website knows who can make what without anyone uploading a file. `/gh share off` stops it.
- `/gh who <recipe>` lists guildmates the addon has heard from who can make something.
- `/gh status` opens a window showing what is saved and what the addon is doing.

## 0.7.1 - 2026-12-08

- The guild profession read includes members who are offline.

## 0.7.0 - 2026-12-08

- Reads every guild member's professions from the game's guild window when the roster is saved.
- Listens for recipes that guildmates with the OneForAll addon send to the guild.

## 0.6.0 - 2026-12-06

- Writes its version into the saved file, so the website can say when an upload came from an old copy.

## 0.5.0 - 2026-12-06

- A "Save professions" button appears when a profession has changed since the game last saved.

## 0.4.0 - 2026-12-06

- Raid night: `/gh raid` takes the roster from the website's Events page and notes who came.

## 0.3.0 - 2026-11-21

- Renamed from Guildhall to Mankrik's Fluffers Guildhall. Files saved by the old name are still read.

## 0.2.0 - 2026-11-21

- Saves your professions and the recipes you know when you open a profession window.

## 0.1.0 - 2026-11-19

- First version: saves the guild roster and the guild bank for the website.
