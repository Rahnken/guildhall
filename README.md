<p align="center"><img src="public/logo.svg" alt="Guildhall logo" width="120" /></p>

# Guildhall

A website and Discord bot for a WoW Forever guild. An in-game addon records the guild roster and guild bank; an upload sends them to the site; members sign in with Discord to browse them, or ask the bot from Discord.

Stack: TanStack Start (React 19, Vite), Tailwind CSS v4, Prisma 7 with SQLite. It runs as one small machine on Fly.io with the database on a volume.

The guild's name, description and invite link are data: officers edit them on the Settings page, and `GUILD_NAME`, `GUILD_TAGLINE` and `DISCORD_INVITE_URL` only apply until they first save. The Discord server comes from environment variables.

## How the data gets there

```
companion addon  ->  SavedVariables/MankriksFluffers.lua  ->  sync script or upload page  ->  site  ->  web pages
   (in game)          (written on logout or /reload)                                        ->  Discord slash commands
                                                                                            ->  Discord channel posts
```

Only one person with the addon is needed. Everyone else just uses the site or Discord.

## What is in it

| Page or command      | Who             | What it does                                                                                         |
| -------------------- | --------------- | ---------------------------------------------------------------------------------------------------- |
| `/`                  | Anyone          | Public page: guild name, tagline, "Request to join" (your Discord invite) and sign in                |
| `/` (signed in)      | Members         | Member count, classes, highest levels                                                                |
| `/roster`            | Members         | Every character: level, class, rank, zone, last seen, public note. Search and sort                   |
| `/characters`        | Members         | Say which characters are yours and which is your main; officers remove a wrong claim                 |
| `/crafting`          | Members         | Browse every recipe by profession: materials, what the bank has, who can make it                     |
| `/characters`        | Members         | Upload your own addon file so the site knows your professions and recipes                            |
| `/requests`          | Members         | Ask for something to be made; crafters take requests and mark them done                              |
| `/bank`              | Members         | Guild bank by tab, with search, and the bank's gold                                                  |
| `/events`            | Members         | What is planned and when; reply going, maybe or can't, with the characters and roles you could bring |
| `/events`            | Officers        | Add, change, cancel and delete events, including weekly ones and raids                               |
| `/events/<id>`       | Members         | One event: its replies and your own answer; for officers, the raid planner board                     |
| `/sync`              | Officers        | Upload the addon's saved file from the browser; recent upload history                                |
| `/settings`          | Officers        | Edit the guild name, description and Discord invite shown on the public page, and the raid templates |
| `/roster` in Discord | Server members  | Roster summary                                                                                       |
| `/claim` in Discord  | Guild members   | Say a character is yours; also `/unclaim`, `/main`, `/characters`                                    |
| `/who <name>`        | Server members  | Look up a character                                                                                  |
| `/bank [item]`       | Server members  | Search the bank, or list its tabs                                                                    |
| `/events` in Discord | Server members  | What is planned, when, and how many are coming in each role                                          |
| `/event` in Discord  | Officers        | A link that opens the new-event form on the site                                                     |
| Channel posts        | Updates channel | Who joined, who left, and who passed a multiple of 10 levels, after each upload                      |

Slash command replies are only visible to the person who asked. Change `EPHEMERAL` in `src/routes/api/discord/interactions.ts` to make them public.

## Claiming characters

On the roster, a member clicks "This is mine" on each of their characters. The first becomes their main and the others show as "alt of" it; "Make main" changes which. `/who` in Discord says who plays a character. A character missing from a roster upload is not deleted at once: it is kept for 30 days, out of the roster, crafting lists and raid pickers, and shown only to its owner on "My characters". If it is back within that time its claim, professions and recipes are as they were; its places in raids still to come open up the moment it leaves.

Nothing can prove who owns a character, so claims are taken on trust: each one is posted to the updates channel, the member can undo it with "Not mine", and officers see "Remove claim" on everyone's. A claim lasts as long as the character is in the guild.

## Crafting

The Crafting page answers "who can make this?". It lists every recipe by profession, and for each one shows what the item does, the materials, how many of them are in the guild bank, and the guild characters who know it. The address holds the profession and the open recipe (`/crafting?p=Tailoring&r=3755`), so a recipe can be linked to.

**Where the recipes come from.** `src/data/recipes.json` is built by `npm run recipes:import` from the profession data that ships with the [OneForAll](https://www.curseforge.com/wow/addons/oneforall) addon (GPL-3.0-or-later, by Smoergi), which extracted it from the WoW Forever client database. OneForAll must be installed in the game folder to run the import. Rerun it after a game patch, once OneForAll has updated.

**Where "who knows it" comes from.** Three places, and only the third needs the member to do anything:

- **The game's guild profession list.** The addon of whoever uploads the roster reads every guild character's professions from the game, online or not. It has no recipes, and in the Forever client no levels either: it reports every level as 1, so the site records those as not known and never lets them replace a real level.
- **Guild sharing.** Each copy of the addon tells the guild's other copies what the character being played has: each profession's level, and its recipes when a listener does not already hold the same list. It uses the guild's hidden addon channel (prefix `MFGH1`), sends only the played character, and `/gh share off` stops a copy sending. Whoever uploads then carries what their copy heard, so a member only needs the addon on while an uploader is online. `/gh who <part of a recipe name>` answers from what a copy has heard.
- **OneForAll.** Guild members who use the [OneForAll](https://www.curseforge.com/wow/addons/oneforall) addon already send the recipes they know to the guild; the uploader's addon records what it hears while they are both online.
- **A member's own file.** The companion addon saves each character's professions when they log in, and the recipes of a profession when its window is opened. Any member can then upload their own `MankriksFluffers.lua` on the Crafting page; `npm run sync` sends it too.

A recipe shows two lists: who is known to have it, and who "may be able to": characters with the profession at the recipe's level or above whose recipes the site has not seen. A recipe that is bought or found is not learned by reaching the level, so the second list is who to ask.

Each fact keeps its date and the newest wins. The level comes from the member's file or from guild sharing, which is that character's own copy of the addon speaking (the guild list would supply it only in a client that reports real levels). The recipes come from those two or from OneForAll, and a list from OneForAll only replaces one that was read before it was heard. Within the professions the guild list covers, a character it does not name has dropped that profession. Neither the guild list nor OneForAll claims a character for anyone.

Rules for a member's own file:

- Only characters on the guild roster are stored.
- A member's upload claims the characters in it that nobody has claimed, and skips characters someone else has claimed.
- Recipes are only ever added to by the addon, because a search or filter in the profession window hides part of the list. Dropping a profession removes it.
- The upload reports recipes the site's list does not have. A lot of those means `recipes.json` is out of date.

**The save button.** The game only writes the addon's data when the interface reloads or the character logs out. When a character's professions have changed since then (a level went up, a recipe was learned, a profession was picked up or dropped), the addon shows a small "Save professions" button; its tooltip lists what changed. Clicking it reloads the interface, as `/gh sync` does, and a line in chat afterwards says to upload the file unless the sync script is running. The addon cannot send anything to the site itself. Right-click hides the button until the next change, dragging moves it, and `/gh button` turns it off or back on.

**Where the icons and item descriptions come from.** The game itself. This only needs redoing after a game patch or a recipe re-import:

1. `npm run icons:ids` writes the list of items and spells to look up into the addon (`RecipeIds.lua`); then `npm run addon:install`.
2. In game, `/gh icons` saves each one's icon number, and the tooltip and quality of every item a recipe makes. Repeat it until it says every tooltip is saved, then `/reload`.
3. `npm run icons:read` writes those to `src/data/icons.json`.
4. Export the game's icon pictures once with [wow.export](https://github.com/Kruithne/wow.export): open the local installation, Textures tab, search `interface/icons`, select all, Export as PNG.
5. `npm run icons:build` copies the pictures the recipe list needs into `public/icons`, shrunk to 56 pixels, and names any it could not find.

## Requests

A member asks for something to be made with "Request this" on a recipe: how many, which of their characters it goes to, whether they will send the materials, and optionally one crafter to ask. The Requests page lists what is waiting. Any member can take a request with "I'll make it", give it back, and mark it done; the requester can cancel, and officers can finish or cancel anyone's.

The requester or an officer can put a taken request back for anyone to make ("Reopen"), and can close one nobody took. A finished request can also be marked "I received it" by the requester; that is optional, thanks the crafter in the updates channel, and is set automatically when the requester is the one who finishes it. Like claims, this runs on trust, and each step is posted to the updates channel. Those posts notify only the person concerned: the crafter who was asked, the requester when their request is taken, given back or done, and the crafter when a request they took is cancelled. A member can have 10 requests waiting at once, and finished ones stay listed for 14 days.

## Events

Officers add events on the Events page: a name, a start time, details, and whether it repeats every week. Members reply going, maybe or can't make it, with one of their claimed characters and the role it would play (tank, healer or damage), so each event shows who is coming in each role. A reply can list up to five of these in order of preference ("healer on my priest, or else damage on my mage"); it is counted under the first. A member has one reply per event and can change or remove it. An event stays listed, and open to replies, until three hours after it starts.

Times are stored in UTC and shown in each visitor's own time zone; `/events` in Discord does the same. Nothing about events is posted to the updates channel.

**Raids.** An event can have a raid setup: how many tanks, healers and damage the group needs, and a minimum level. The event then shows each role as "2 of 5", and characters below the minimum level cannot be offered. The setup is copied from a raid template when the event is added and can be changed for that event alone; templates are edited on the Settings page, and changing or deleting one leaves existing events as they are. The site starts with templates for 5, 10, 20 and 40 players. A group's size is its three role counts added up, 40 at most.

**Picking a raid's roster.** Replying to a raid means "I'm available"; an officer then picks who is in. Every event has a page of its own (`/events/<id>`, reached from its title or "Plan roster"), and for a raid that page is the planner board: the raid's places in groups of five on the left, and on the right everyone available, with one entry for each character and role they offered. Drag an entry onto a place, a placed player onto another to swap them, or back to the right to bench them. Everything can also be done by pressing, for a phone or a keyboard: pressing an entry puts that player in the selected place, or the first open one, and pressing two places swaps them. Each placed player shows their class and level, has a role menu (the roles they offered are ticked, and any role can be set) and a button to take them off. Each group shows how many of each role it has and how many places are open, and the raid shows its class mix. The right side filters by role and class, and its search also finds guild characters who have not replied (marked "no reply" once placed). "Auto-fill" makes a first pass from everyone going, in the order they replied, in their first choice of role, while that role has room. A guest from outside the guild is added by name. One player gets one place.

The roster is a draft only officers see until it is published: "Save draft" keeps it, "Publish" shows it. Once published, each change on the board is saved as it is made. Members then see the groups, whether they are in, and the bench: everyone available who was not picked, in the order they replied. Anyone replying after that joins the bench. A picked player who changes to "can't make it", or removes their reply, comes off the roster at once and leaves the place open; nobody is moved up from the bench automatically. A weekly raid starts each week with no roster, and "Copy last week's roster" fills the board from the week before, leaving out anyone who has left the guild or said they can't make it.

**First come, first served.** Replies are kept in the order they were given, and that order decides who Auto-fill takes and how the bench is listed. Changing the characters, roles or note of a reply keeps its place in line. Changing the answer itself (say from "can't make it" to "going"), or removing the reply and replying again, goes to the back. Hovering a name shows when its place in line dates from, and the roster builder shows it beside each player.

**Any event in Discord.** An event that is not a raid gets the same kind of post when "Post in Discord" is ticked on its form, in the usual channel for events or another picked from the list on its form (a raid can be given another channel too). The list of signup channels is on the Settings page under "Events in Discord": channels are added by ID, the bot looks each one up as it is added (a voice channel, or one the bot cannot see, is refused there with the reason), and two menus say where raids and where other events go unless told otherwise. A channel where only the bot and officers can post works: the buttons need no permission to post. For such an event one press of Going, Maybe or Can't make it is the whole reply: no character is needed, so someone who has never opened the site can answer, and "Say which character" is an optional second step. On the site, too, a reply to an event that is not a raid needs no character, and people are listed by name.

**No date yet.** Ticking "Date not decided yet" on the form makes an event with no date, to see who is interested first. It is listed after the dated events until it is given a date or removed, takes replies as any other does, gets no reminder, and cannot repeat weekly. When an officer gives it a date, everyone who said going or maybe is told in a reply to its Discord post, if it has one.

**Raids in Discord.** With a bot token and a raids channel set (see Discord setup), each raid gets one post in that channel, which the site edits as replies and the roster change. Its buttons reply from Discord: Going or Maybe asks, privately, which character and which role, and "Can't make it" is saved at once. Someone who has replied before keeps what they offered, and only the answer changes. A second choice or a note is added on the site. The buttons only work for someone who has signed in to the site and claimed a character, since that is what ties a Discord account to characters; anyone else is sent to the site.

Editing a post notifies nobody, so four things are said in a new message under it: the roster being published (a line for each picked player with their character, role and group, and the start time, which Discord shows in each reader's own time zone), a change to a published roster (a line for each player added, given another role or character, or taken off; sent once the planner has been left alone for two minutes, so changes that are undone in the meantime are never mentioned, and a move to another group alone is not news), someone picked dropping out after that (mentioning the officer roles), and a reminder before the raid (mentioning the picked roster, or everyone going when none is published; 60 minutes before unless changed in Settings). A plain event gets no post. The post loses its buttons once the raid is over, and goes when the event is deleted. The site has no scheduler of its own: reminders are checked on the health check Fly makes every 30 seconds, so they can be up to a minute late.

**Raid night in game.** The raid leader needs the addon; nobody else does. "Copy roster string" on a raid with a roster copies it in a form the addon reads. In game, `/gh raid` opens a window to paste it into. The window then draws the roster as its groups, each player with a role icon and their name in their class colour (taken from the raid, or from the saved guild roster for someone not here), on amber when in the wrong group (with the group they are in now) and on grey when not in the group; anyone here who is not on the roster is listed underneath. A right press on a player on grey invites them, and with shift a right press on anyone opens a whisper to them. The groups can be changed in the window: a press picks a player up, and a press on another player then has the two change places, or a press on a group's name moves them into it if it has a place open. That changes the loaded roster only (the site keeps the groups it was given, since the game cannot send anything back), and players who are in the raid are moved in game at once when the one pressing is the raid leader or an assistant. "Invite" (or `/gh raid invite`) invites everyone on grey. "Groups" (or `/gh raid groups`) first lists the moves that would put raid members into the groups picked on the site and makes them when pressed again; anyone can see the list, and only the raid leader or an assistant can make the moves. `/gh raid missing` says in chat who is not here and who is here without being on the roster. The addon does nothing on its own: every invite and move is a press. `/gh raid demo` fills the window with a made-up raid of 40 to try all of this alone; nothing real is invited or moved, and Clear ends it. A party holds five, so for a bigger raid invite once, wait for someone to join, and invite again: the second press makes it a raid and invites the rest. While a roster is loaded the addon notes everyone it sees in the group. After the leader's next upload the roster shows "came" or "no-show" beside each player, to officers only. Guests are not tracked.

**Weekly events.** A weekly event is one row at a time. Once it starts, a copy a week later is made and becomes the repeating one, with no replies yet and the same raid setup, so members can only reply to the next occurrence. Changing the upcoming one changes those after it; "Cancel this week" skips one week; unticking "Repeats every week", or deleting it, ends the series. The copy keeps the same hour on the clock of the officer who set the time, including across a clock change. There is no scheduler: the copy is made the next time anyone opens the page or runs `/events`.

After deploying this, run `npm run discord:register` so Discord knows about `/events`.

## Colours

Officers can set the site's colour scheme on the Settings page from the three colours of the guild tabard: the background tints the page and panels, the emblem colours buttons and selection, and the border colours links. `/gh status` in game prints the tabard's colours to copy in. Buttons and the band across the top of the page use the colours exactly as picked. Every other shade is the tabard colour mixed with white or black (CSS `color-mix`) until it is as light as the page was designed to be there, so text remains readable. `src/lib/theme.ts` does the conversion.

The logo in the header can be the tabard's emblem too. After `/gh status` and `/reload` in game, `npm run emblem:build` makes `public/emblem.webp` from the emblem picture exported with wow.export; it names the search to export if the picture is missing. Without it the header shows `public/logo.svg`.

## Local setup

Needs Node 22 or newer.

```bash
npm install
cp .env.example .env.local      # then set SESSION_SECRET (at least 32 characters)
npm run db:migrate              # creates dev.db
npm run db:generate
npm run dev                     # http://localhost:3000
```

With `DEV_LOGIN="1"` in `.env.local`, the sign-in button becomes two, "Dev officer sign in" and "Dev member sign in", which sign you in as an officer or as a member who is not one, without Discord. This only works outside production; with `DEV_LOGIN="0"` the one "Member sign in" button goes through Discord as on the live site.

After any change to `prisma/schema.prisma`, run `npm run db:migrate -- --name <change>` and restart `npm run dev`.

## The addon

The addon is called **Guildhall Companion** in game; that name is the `## Title` line of `addon/MankriksFluffers/MankriksFluffers.toc`, and the addon's windows, the site's pages and the CurseForge release all read it from there, so that line is the one place to change it. Its folder is `MankriksFluffers` and its saved file `MankriksFluffers.lua`, the names it had while it was called after the guild; they are kept so nobody who has it installed loses what is saved or has to install it again. Its command is `/gh`, with `/ghc` in case another addon takes `/gh`. A `Guildhall.lua` saved by the first version is still read by the scripts and upload pages.

**If the guild's name changes in game.** Nothing has to be done by hand. The addon keys what it saves by the guild's name, so the first full roster it reads under a new name is compared with the one saved under the old: when at least half of the old members are in it, everything saved (bank tabs, raid attendance, the loaded roster, loot, professions heard from guildmates) moves to the new name. The site does the same with an upload: one under another name is taken as the guild renamed when its roster is newer than the one held and still has at least half of the members held, and is refused otherwise, as an alt's other guild always was. The site's public name follows unless officers had set their own on the Settings page. If an upload is refused all the same ("This site is for …"), an officer types the new name under **Guild name in game** on the Settings page; it can be set there ahead of the rename too, and uploads under the old name go on being taken until the game changes.

`addon/MankriksFluffers` records these:

- **Roster**: every member, online or not. It saves at most once every five minutes. If "show offline members" is off, it switches it on for a moment to read the full list and then puts it back.
- **Guild bank**: each tab, as you click on it. The game only knows a tab's contents once you have opened it.
- **Professions**: the levels of the character you are playing, at login, and the recipes of each profession window you open.
- **The guild's professions**: every character's professions and levels, read with the roster from the game's own list.
- **Recipes from OneForAll**: what guild members with that addon send to the guild while you are online. The addon only listens to OneForAll; it never sends on its prefix.

- **Loot**: what the master looter handed out with `/gh loot`, and to whom. The website does not read this yet.

**Loot.** `/gh loot` is master loot run like Need and Greed (`addon/MankriksFluffers/Loot.lua`). When the master looter opens a corpse, their copy lists the items at or above the loot threshold and sends the list to the raid's other copies, which open the same window. Items are rolled for one at a time, because a roll in chat does not say what it is for:

- The looter picks an item and presses Roll. The raid is told and a countdown starts (30 seconds, changed in the window or with `/gh loot time`). Each raider presses Main spec, Off spec, Vendor or Pass; a press does a real `/roll` (100, 99 or 98) that everyone sees, and someone without the addon types the same.
- Main spec beats off spec beats vendor, then the higher roll; a first roll is the one that counts. Rolling ends when the time is up or everyone in the raid has answered. The rolls are listed in raid chat, a tie for first is rolled again by those tied, and the winner is named.
- The looter presses Give to hand the item to the winner, clicks another roller first to pick them, or presses Keep. `/gh loot give <player>` hands it to anyone at the kill.
- A hard reserve (`/gh loot reserve <item> = <player>`, or `= guild`) is not rolled for: one for a player goes to them, one for the guild is the looter's to keep or hand on. Reserves are in game only for now.
- A profession recipe is not rolled for either: the looter sees who in the raid has the profession, from what the addon has saved about the guild, and whether they know it, and picks. "Vendor" puts anything nobody needs to a vendor roll.
- Every copy shows a Winners panel, which folds away. `/gh loot report` shows the night's loot in a box to copy into Discord, and `/gh loot report raid` or `guild` says it in chat.
- `/gh loot demo` is for trying it alone: five made-up drops, one of each kind, and six made-up raiders who roll or pass when an item is put up. Nothing is said or sent to anyone and nothing handed out is kept. The same command ends it.

**Death rolling.** `/gh dr` is the Death roll tab (`addon/MankriksFluffers/DeathRoll.lua`). Two players roll in turn, each from 1 to the number the other just rolled, starting from the stake in gold; whoever rolls 1 owes the other the stake.

- A second number is where the rolls start, for a small stake on a long roll: `/gh dr 2 1000 Name` plays for 2g rolling from 1000. Without it the rolls start from the stake.
- Messages to a guildmate go over the guild's addon channel with their name on them, not by whisper, because whispering a surnamed character by first name finds nobody. `/gh dr debug` prints everything sent and heard.
- `/gh dr 500 Name` challenges a player; `/gh dr open 500` offers it to your group, and `/gh dr open 500 guild` to the guild. The first taker plays and rolls first. Either player can cancel, which owes nothing. There is no timer.
- In a party or raid the rolls are real `/roll`. A player without the addon accepts by typing the first `/roll`, and the challenger's addon tells them in chat what to roll next.
- Guildmates who are not grouped can play from anywhere when both have the addon: each addon makes its own player's roll and sends it to the other. Such a roll is only as honest as the copy that made it.
- Finished games are kept in the saved file (`guild.deathRolls.games`), and each player's addon tells the guild, so everyone online builds the same table of wins, losses and gold. The website does not read these yet. `/gh dr demo` plays a made-up player.

**The window.** The addon has one window with a tab for each part: Raid, Professions, Loot and Death roll (`addon/MankriksFluffers/Tabs.lua`). A part adds its tab with `shared.tabs.add` when its file loads, and its panel is built the first time the tab is opened, so a new part is a new file and one call. `addon/MankriksFluffers/Style.lua` holds the look they share: dark rounded panels with a thin gold edge, gold headings, dark buttons. It follows OneForAll's look. The rounded shapes are four small pictures drawn by `npm run addon:art`.

Only the master looter's messages are listened to, and only they can start rolls and hand out. Soft reserves, reserves set on the website and loot history on the website are not built yet.

**Giving it to members.** The site serves the addon as `/MankriksFluffers.zip`, packed from `addon/MankriksFluffers` on every build (`scripts/zip-addon.mjs`), and the Crafting page links to it with install steps. Members unzip it into `Interface/AddOns` and restart the game. A new version reaches them when they download it again, so tell them when one matters. The `/addon` page leads with the CurseForge link (`ADDON_CURSEFORGE_URL` in `src/lib/wow/addon.ts`; the project is unlisted there, so that link is how members find it), with the zip and by-hand steps for Windows and Mac as the second option; it is open to anyone with the link, so it can be posted in Discord, and `/addon` in Discord replies with that link. The addon writes its version into the saved file, and both upload pages say when a file came from an older version than the one the site serves. Bump `## Version` in the `.toc` whenever the addon changes, or nobody is told.

The guild's message of the day is saved with the roster and shown on the site's front page. Officer notes are never recorded. `/gh status` shows what is saved and `/gh scan` saves the roster immediately.

**Publishing to CurseForge.** The addon is also on CurseForge ([mankriks-fluffers-guildhall](https://www.curseforge.com/wow/addons/mankriks-fluffers-guildhall), project 1862518), so members can install and update it with the CurseForge app. Merging to `main` publishes nothing there. Every change to the addon is a version bump (`x.y.z`: the last number for a fix, the middle one for something new) with a section in `addon/CHANGELOG.md` saying what changed, in words for the players who install it; `npm run test:addon` fails without one. That file is the changelog on CurseForge and the "What's new" on the `/addon` page. To publish, bump `## Version` in the `.toc`, add the changelog section, merge, then tag that version and push the tag:

```bash
git tag addon-v0.7.0
git push origin addon-v0.7.0
```

`.github/workflows/addon-release.yml` then checks the tag against the `.toc`, runs the addon test, reads that version's notes (`scripts/addon-changelog.mjs`), and uploads the same zip the site serves. It needs the repository secret `CF_API_TOKEN` and the repository variable `CF_GAME_VERSION_IDS`; running the workflow by hand lists the game version ids CurseForge knows.

Install it with `npm run addon:install`, or copy the `addon/MankriksFluffers` folder into the game's `Interface/AddOns`. Set `WOW_FOREVER_DIR` in `.env.local` if the game is not in the default location.

The roster and bank capture, the guild profession list (362 entries for 196 members on 2026-12-08) and the OneForAll listener have been confirmed working in the Forever client. The game's list covers Alchemy, Blacksmithing, Enchanting, Engineering, Herbalism, Leatherworking, Mining, Skinning and Tailoring; Cooking, First Aid and Fishing only come from a member's own file or OneForAll. The capture of a character's own professions has only been run against the fake client in `tests/addon.test.lua`.

## Uploading

The game writes the addon's file on logout or `/reload`. Then either:

- **Sync script**, for whoever has this repository:
  - `npm run sync` uploads once.
  - `npm run sync:watch` stays running and uploads every time the game saves. With it running, `/gh sync` in game (which reloads the interface) is all it takes to update the site.
  - `npm run sync -- --dry` shows what would be sent.
  - It needs `SITE_URL` and `INGEST_TOKEN` in `.env.local`. The token must be one of the site's `INGEST_TOKENS`.
- **Upload page**, for any officer: sign in, open `/sync`, and choose `WTF/Account/<account>/SavedVariables/MankriksFluffers.lua`. It sends everything in the file, as the sync script does: the roster, the bank, who came to raids, and the professions of the characters on that account.
- **Crafting page**, for any member: the upload there takes the same file and sends only the professions in it.

Things to know:

- The first upload fixes which guild the site is for. An upload for any other guild (an alt's guild, say) is refused.
- An upload that is older than what the site already has is ignored, so two officers uploading in either order is safe.
- Members missing from a newer roster are removed from the site and reported as having left.

## Discord setup

`npm run discord:setup` walks through the steps below one at a time: it opens each page, says what to click, and puts the bot token on the live site without showing it.

1. Create an application at <https://discord.com/developers/applications>.
2. **OAuth2**: add the redirect `https://<your site>/auth/callback`. Copy the client ID and secret to `DISCORD_CLIENT_ID` and `DISCORD_CLIENT_SECRET`.
3. **General Information**: copy the public key to `DISCORD_PUBLIC_KEY`, and set the Interactions Endpoint URL to `https://<your site>/api/discord/interactions`. Discord checks the URL when you save, so the site must already be deployed with the public key set.
4. **Bot**: copy the token to `DISCORD_BOT_TOKEN`. It registers the commands, and the site posts raids with it, so set it on the site too (`fly secrets set DISCORD_BOT_TOKEN=...`).
5. Add the application to the server with the `applications.commands` and `bot` scopes, then run `npm run discord:register`. In the raids channel the bot needs View Channel, Send Messages and Embed Links. To notify officers when someone drops out it also needs "Mention @everyone, @here and All Roles", unless the officer roles can be mentioned by anyone.
6. Signup channels: on the site's Settings page, under "Events in Discord", add each text channel posts may go to by its ID, then choose where raids and where other events go. In each of them the bot needs View Channel, Send Messages, Embed Links and Read Message History.
7. Set `DISCORD_GUILD_ID` to the server's ID and `DISCORD_OFFICER_ROLE_IDS` to the officer role IDs. If the server has guests who should not see guild data, also set `DISCORD_MEMBER_ROLE_IDS`.
8. Optional: create a webhook on the updates channel and set `DISCORD_WEBHOOK_URL`.

Sign-in reads roles when a member signs in and keeps them for seven days. Someone who loses a role keeps access until then.

## Deploying to Fly.io

```bash
# Edit the app name in fly.toml first
fly launch --no-deploy --copy-config
fly volumes create guild_data --size 1 --region yyz
fly secrets set SESSION_SECRET=... PUBLIC_URL=https://<app>.fly.dev GUILD_NAME=... \
  DISCORD_CLIENT_ID=... DISCORD_CLIENT_SECRET=... DISCORD_PUBLIC_KEY=... \
  DISCORD_GUILD_ID=... DISCORD_OFFICER_ROLE_IDS=... INGEST_TOKENS=yourname:<long random token>
fly deploy
```

The container applies database migrations each time it starts. The machine is kept running so slash commands answer within Discord's three-second limit.

Fly takes daily snapshots of the volume. That is the only backup, so check the retention setting on the volume. Everything in the database can also be rebuilt by uploading again.

## Making changes

`main` is what is live. Nothing is committed to it directly:

1. Branch from `main` and commit there.
2. Open a pull request. GitHub Actions checks formatting, lint, types, the addon and site tests and the build.
3. Merge once the checks pass. The same workflow then deploys `main` to Fly.io and confirms the site answers.

Before pushing, the same checks run locally with `npm run check`, `npm run lint`, `npm run typecheck`, `npm run test:addon`, `npm run test:site` and `npm run build`.

The deploy needs one repository secret, `FLY_API_TOKEN`: a deploy token for the app, made with `flyctl tokens create deploy`.

`npm run test:addon` runs the addon in a Lua interpreter against a fake game client (`tests/addon.test.lua`). It covers the roster and bank logic, not whether the real client has the functions the addon calls. `npm run test:site` runs `tests/*.test.ts` against a scratch database: how professions from the guild list, OneForAll and a member's file are stored, and which wins.

## Where things are

- `src/lib/snapshot.ts`: the shape of an upload, and the reader that turns the addon's file into one. Shared by the sync script, the upload page and the server.
- `src/lib/wow/luaTable.ts`: SavedVariables parser.
- `src/server/ingest.server.ts`: stores an upload and works out who joined, left and levelled.
- `src/server/discord.server.ts`: sign-in, slash command signature check, channel posts.
- `src/server/commands.server.ts` and `src/lib/commands.ts`: slash command answers and definitions.
- `src/server/guild.functions.ts`: what the pages read and change, including character claims.
- `src/lib/crafting.ts` and `src/server/crafting.server.ts`: the shape of a professions upload, matching it to the recipe list, and storing it. `addon/MankriksFluffers/GuildProfessions.lua` reads the guild's profession list and listens to OneForAll; `src/server/ingest.server.ts` stores both.
- `src/server/requests.functions.ts`: crafting requests and their channel posts.
- `src/lib/events.ts`, `src/server/events.server.ts` and `src/server/events.functions.ts`: roles and replies, raid setups, the weekly repeat, and what the Events page reads and changes. `src/components/EventCard.tsx` is one event as the list and its own page (`src/routes/events_.$id.tsx`) show it, `src/components/RaidPlanner.tsx` is the planner board, and `src/components/RaidRoster.tsx` the published roster. `src/lib/rosterNotice.ts` words what picked players are told. `src/server/raids.server.ts` saves replies and keeps each raid's Discord post, announcements and reminder; `src/server/raidButtons.server.ts` answers the post's buttons. `addon/MankriksFluffers/Raid.lua` is the in-game side.
- `src/server/session.server.ts`: the signed sign-in cookie. There is no session table.
- `src/routes`: file-based routes. `src/routeTree.gen.ts` is generated: don't edit it.

## Licence

Guildhall is free software under the GNU General Public License, version 3 or later; see `LICENSE`. The recipe list in `src/data/recipes.json` is derived from the OneForAll addon by Smoergi, which is under the same licence.

The icons in `public/icons` and the item text in `src/data/icons.json` are taken from the World of Warcraft game client. They belong to Blizzard Entertainment and are not covered by the licence above.
