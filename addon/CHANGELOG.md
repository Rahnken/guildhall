# Guildhall Companion: what changed

## 0.12.1 - 2026-12-21

- A death roll challenge to a guildmate by name is matched to the guild roster more loosely, so typing only their first name, or the roster listing them without a surname, still reaches them over the guild channel.
- `/gh dr debug` says whether the player challenged was found in the guild.

## 0.12.0 - 2026-12-21

- A death roll can have a small stake and a long roll: give a number to roll from as well as the stake. `/gh dr 2 1000 Name` plays for 2g rolling from 1000, and the Death roll tab has a Roll from box. Left out, the rolls start from the stake as before. The stake can now be as little as 1g.
- Fixed challenges never reaching a guildmate who is not in your group. Characters here have surnames and a whisper to the first name alone finds nobody, so guildmates are now reached through the guild's addon channel, which needs no whisper. Both players need this version.
- A whisper to someone outside the guild is tried again under the other ways of writing their name when the game says nobody goes by the first one.
- `/gh dr debug` prints what the death roll sends, hears and makes of each roll, and keeps the last 300 lines in the saved file. `/gh dr debug off` stops it.

## 0.11.0 - 2026-12-19

- Death rolling, in a new Death roll tab (`/gh dr`). Two players roll in turn, each from 1 to the number the other just rolled, starting from the stake in gold. Whoever rolls 1 owes the other the stake.
- Challenge a player by name or target (`/gh dr 500 Name`), or make an open offer to your group or the guild that the first taker plays. Either player can cancel, which owes nothing; there is no timer.
- In a party or raid the rolls are real `/roll`, so someone without the addon can play: they accept by typing the first `/roll`, and your addon tells them in chat what to roll next.
- Guildmates who are not grouped can play from anywhere when both have the addon: each addon makes its player's roll and sends it to the other.
- Finished games are saved, and games between guildmates with the addon fill a guild table of wins, losses and gold. `/gh dr demo` plays a made-up player to try it alone.
- `/fluffers` is gone. `/gh` is the command, and `/ghc` works too in case another addon takes `/gh`.

## 0.10.2 - 2026-12-18

- One window with a tab for each part of the addon: Raid, Professions and Loot. `/gh`, `/gh raid` and `/gh loot` open it on their tab, and the loot tab still opens by itself when the master looter's drops arrive.
- The Professions tab sets out what is saved under headings (the guild, professions in the guild, sharing, this character, saving) in place of one block of text.
- Bigger text throughout, rounded corners on windows and buttons, and the addon's icon beside its name.

## 0.10.1 - 2026-12-18

- A new look for every window and the save button: dark panels with a gold edge, gold headings and flat buttons, in the manner of OneForAll.
- The loot window shows each drop's icon, with the game's tooltip on hover and shift-click to link it. A bar counts the roll down, rollers are in their class colour, and the best roll so far is marked.

## 0.10.0 - 2026-12-18

- Master loot that works like Need and Greed (`/gh loot`). When the master looter opens a corpse, everyone in the raid with the addon gets a window listing what dropped.
- Items are rolled for one at a time. The looter picks an item and presses Roll; a countdown starts and you press Main spec, Off spec, Vendor or Pass. A press makes your game do a real roll that everyone sees. Without the addon, type it: `/roll 100` main spec, `/roll 99` off spec, `/roll 98` to take it to sell.
- Main spec beats off spec beats vendor, then the higher roll wins. A first roll is the one that counts. A tie for first is rolled again by those tied. The full list of rolls goes to raid chat, and the window has a Winners panel showing who won what and how, which you can fold away.
- The looter presses Give to hand the item to the winner, or clicks another roller first. Keep takes it themselves. The countdown is 30 seconds and can be changed in the window. Rolling ends early when everyone has answered.
- Hard reserves: `/gh loot reserve <item> = <player>` before the raid, or `= guild` for the guild. A reserved item is not rolled for. `/gh loot reserves post` tells the raid what is reserved.
- A profession recipe is not rolled for: the looter is shown who in the raid has the profession and whether they already know it, and picks. "Vendor" puts anything nobody needs to a vendor roll.
- Who got what is saved. `/gh loot report` shows the night's loot in a box to copy into Discord; `/gh loot report raid` or `guild` says it in chat.
- `/gh loot demo` tries all of it alone: made-up drops and made-up raiders who roll when you put an item up. Nothing is sent to anyone and nothing is kept.
- If the guild's name changes, everything saved under the old name (bank tabs, raid attendance, the loaded roster, loot, professions heard from guildmates) moves to the new one the first time the roster is read.
- The addon is now called Guildhall Companion in game. Nothing needs reinstalling: the folder and the saved file keep their names.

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
