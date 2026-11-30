# BB's Tour Guide

*Formerly BB Quest. The addon folder (`BBQuest`), the `/bbq` command and your saved settings keep their old names.*

A lightweight quest-completionist guide for **WoW Forever**. It lists every quest your character can still do, gives
the reason for each quest it can't do, and plans a route that does lower-level quests first while staying
geographically sensible. Quests that share mobs, drops, objects or a nearby area are grouped together.

BB's Tour Guide does one thing: quests. It has no gear planner or dungeon browser, and its few extras (auto accept and
turn in, the vendor glow) only serve the route. It reads quest data from the **QuestieDB** addon, which it requires,
so the data updates whenever QuestieDB does.

**Status: 0.8.7, out of beta.** Tested offline, and the main in-game checks pass (see
[docs/BBQUEST_TESTING.md](docs/BBQUEST_TESTING.md)), including flight paths, the hearthstone, timed quests, dungeon
suggestions and the flight point and home reminders. Not every check has been run in game, and the routes are not
perfect.

## Why I made it

I made BB's Tour Guide for my wife, first and foremost. She doesn't care about being efficient or leveling fast. She just
wants to do all the things. So I made this to help her with exactly that: it tells her where all the things are.

If you like the addon too, please favorite it on CurseForge and leave a comment.

## Install

1. Install **QuestieDB** (CurseForge or Wago). It is required: it is where the quest data comes from, and the game does
   not load BB's Tour Guide without it.
2. Install **TomTom**. It is required too: it draws the arrow that points you to the next step.
3. Copy the `BBQuest` folder into `World of Warcraft\_forever_\Interface\AddOns`.
4. Optional: **Questie** (BB's Tour Guide then uses Questie's current list of quests the game does not offer).

## The look

A travel journal: ink-green pages, cream writing, terracotta stamps and dashed rules, titles in the game's carved
Friz Quadrata and notes in a narrow hand. Everything is drawn from the game's own fonts and a few pictures of
BB's Tour Guide's own (the stamp is drawn by `tools/make_journal_media.py`).

## Use

* **Setup, once per character.** The first time you log in on a character, a short setup opens with a welcome page
  (why I made BB's Tour Guide, and thanks), then asks four things: how the
  route picks quests (strict, balanced or travel-efficient, and how many levels above you), which area it covers
  (zone, continent or everywhere), which kinds of quests to route (dungeon, raid, PvP, ...), and whether to count
  flight paths and suggest the hearthstone. Each character keeps its own answers; a new character starts from the last
  ones you chose. "Skip" keeps the current values. Run it again from Settings or with `/bbq setup`. The display options
  (next-step frame, map markers, minimap button, TomTom) are shared by all characters.
* **Quests you took are always routed.** The kinds in Settings decide which new quests the route picks up. A quest
  already in your log (a profession quest with profession quests off, say) still gets its objectives and turn-in.
* **Profession quests for your professions.** With profession quests on, only those for professions this character
  has are offered, at the skill rank they ask for (a Mining 200 quest waits until your Mining is 200). If the game
  doesn't report your professions, profession quests are not filtered; `/bbq report` shows what was read.
* `/bbq`, or the minimap button, opens the quest window. It has five views:
  * Route: the next steps, and why each one was chosen. Objectives steps show your progress, for example "kill Dark Neophyte 3/8",
    and for items the drop chance in gray when QuestieDB's drop tables know it ("Collect Durotar Tiger Fur (35%) 3/4").
  * Zones: totals for each zone.
  * Missing here: open quests in the current zone, with the reason each isn't done.
  * Ignored
  * Settings
* The next-step frame shows the first step, kept short: what to do, warnings (timed, escort, elite or group quests)
  and a tip or two. Flights and the hearthstone come first, in yellow ("Fly from Crossroads to Orgrimmar.",
  "Use your hearthstone (Razor Hill).", "Talk to the flight master to learn this flight point."), and a step in
  another zone without a flight says "Walk to Thunder Bluff.". No distances (TomTom shows them) and no reasons (the Route view and map pins have those).
  The note icon in its header opens a problem report. The speech-bubble
  icon next to it puts a link to the step's quest in the chat box (up to 3 for a step with several quests, or the
  dungeon's quests when you are inside one), for you to add a question and send. It has three buttons:
  * Map: open the map at the step.
  * Ignore: skip the quest, also one already in your log (it is no longer worked or turned in).
  * Settings: open the window on its Settings view.
* **The guide follows your character.** It reads which quests the game says you've completed, your quest log, level,
  race, class and position, and re-plans when any of them changes. A level-1 character in a starting zone and a
  level-22 character elsewhere each get their own route. WoW Forever's Skyborne (High Order and Windshaper) get their
  own race's quests. Zephras Isle, the Skyborne Elf starting zone, has had a first pass in game; its secret chain is
  not covered yet.
* **Steps worded like the quest.** An objective reads as the quest text has it: "talk to", "inspect", "free", "heal",
  "use on" or "hide behind" instead of "kill" when the quest is no fight. A few quests also get a tip of what the
  data does not say ("Use the Prospector's Picks at the forge to smash them into Broken Tools.").
* **Items in your bank count.** An item you have in the bank is not collected again, and the step says "In your bank:
  <item>. Take it out first."
* **The auction house.** When an item a quest asks for can be sold (not soulbound and not a quest item, as the game
  says), its objectives step adds "Can be bought on the auction house: <item>." The game is asked about each item, so
  the line can show a moment after the step.
* **PvP quests.** Quests outside the battlegrounds that flag you for PvP say so on their steps: "PvP: this quest flags
  you for PvP." The list comes from Wowhead's WoW Forever PvP quests and play, so it is not complete.
* **Next zone.** When your current zone has nothing left, the next-step frame suggests where to go next, for example
  "Next zone: Ashenvale". "Go there" adds that zone to the route until you arrive. The Route view always lists the
  top three other zones, and `/bbq suggest` prints them.
* **Quests that start from an item.** The route sends you where the item drops or lies, names the creatures to kill
  or the object to pick it from, or the vendor that sells it, and tells you to right-click the item in your bags to
  start the quest. Once the item is in your bags, the next-step frame shows a **Use item** button that starts the
  quest with one click. When the item comes out of another item (a box, a bag), the step says so; when it is an earlier
  quest's reward, the route notes say which quest. The quest's details say where its item comes from.
* **Quests that only show while you carry something.** A few WoW Forever quests only appear with a certain item in
  your bags (The Ancient Hilt on Zephras Isle needs the Night Watchman's Torch). Until you carry it, the quest is
  listed as "Needs: carry <item>" and stays out of the route. These come from a hand-kept list, so it is not complete.
* **Flight paths.** Travel estimates count flights between the flight points this character has discovered. BB's Tour Guide
  learns them when you open a flight master's map, so talk to one once per character. Settings shows how many it knows.
  While you're on a flight path the step stays as it is until you land, then the route is planned once; your own
  clicks (Skip, Ignore, a setting) still change it at once.
* **Hearthstone.** When the stone is in your bags and ready, and your inn is nearer the next step than walking, the
  step says "hearth to <inn>, then ...". The inn's place is recorded when you set your home; until then the flight
  point of the same name stands in. Both can be switched off in Settings.
* **Elite and group quests.** The pick-up and objectives steps of a quest with elite enemies, or one the game tags
  "Group", carry an orange line: if it is too hard alone, find a group. Elite comes from the quest's targets in the data;
  the game's suggested group size is known once the quest has been in your log. A quest-starting item that only
  elites drop gets the same line on its "get the item" step.
* **Errands: flight points and your home.** Near a flight point of your faction this character has not discovered
  (within about 250 yards), the route adds "Grab the flight point at <place>". Near an inn far from your current home
  (another zone, or over 1,000 yards away) with at least 3 pick-ups, objectives or turn-ins around it, it adds "Set your
  hearthstone at <innkeeper>". Skip on either step means it is not suggested again on this character. The flight
  reminder needs the flight master's map opened once (so the guide knows which points you have); the home reminder
  needs your home known. Once an errand is the next step, it stays the next step, wherever you go, until you have the
  flight point, the inn is your home, or you skip it.
* **Play together.** In a party or raid, the guide shares your quest log (quest ids only, nothing else) with group
  members who also run BB's Tour Guide, and puts the quests you both have first, so you do them at the same time. The
  step says so ("Nivia has this quest too." in the next-step frame), and the Route view marks it "(together)". Settings shows
  who shares with you and can switch it off. Nothing is sent outside a group.
* **Your progress, as passport stamps.** A stamp in the corner of the next-step frame shows how far along your zone
  is ("38/52 DUROTAR", green "DONE" when it is finished; its tooltip says "Durotar: 38/52 quests done"); the Zones view
  has every zone. When a turn-in finishes a zone (nothing left there that you can do), a fanfare plays and a big
  "COMPLETE" stamp with the zone's name and the day is pressed in the middle of the screen.
* **Sounds and flashes.** A ping and a green flash of the next-step frame when an objective is finished, the
  quest-complete sound and two flashes when a quest is ready to turn in, and a click and a flash when the route moves
  on because its first step is done. Both can be switched off in Settings; the sounds follow the game's sound effects
  volume.
* **Trainer reminder.** At level 4, 8, 12 and so on, a message in the middle of the screen says to visit your
  class trainer, then fades away on its own. It never shows in combat (a level-up in combat shows it once combat
  ends). It can be switched off in Settings.
* **Dungeons before you outlevel them.** With dungeon quests switched on in Settings, BB's Tour Guide suggests a dungeon from
  2 levels below the top of its level range, only while your character has quests left there, whatever the faction
  (the Horde gets the Hall of Thanes for An Ancient Grudge, picked up inside; never the Stockade, with no Horde quests). "Route it" makes the route follow that dungeon's
  quests and every quest that leads to them, wherever they are, until they're done. "Not now" asks again after your
  next level; "No thanks" stops asking on this character. `/bbq dungeon` lists them; `/bbq dungeon stop` ends a run.
  Objectives inside the dungeon aren't on the map: the route gets the quests into your log and back to turn in.
  While one of the dungeon's quests in your log is not done and no step outside works on it, the next-step frame says
  "Run <dungeon>" and lists what is left of it ("Finish these inside first:") before turn-ins and travel elsewhere;
  picking up another of the dungeon's quests still comes first.
  Once you're inside, the next-step frame lists the dungeon's quests from your quest log: each objective with its
  count, the ones that are done and where to turn them in, and quests you pick up or turn in in there. Quests that
  start from an item found in there are listed too, with what drops it ("Starts from Abominable Head: dropped by The
  Baron."); once it is in your bags, "Use <item> to start it." and the Use item button starts it.
* **Quest items you buy.** A quest item that nothing drops and no object gives, but a vendor sells, is routed to
  the nearest vendor: "Buy Toxic Skullcap from Tawny Grisette 0/1". In the vendor window, the items a quest in your
  log still needs glow gold (on every page), and a chat line says what to buy here and for which quest.
* **Items to get first.** When a quest needs items before you can do it (Traditions of the Bluff: four bought in
  Thunder Bluff and combined into Prepared Incense), each one is a step of its own ("buy Bundle of Herbs from Nida
  Winterhoof"), and the rest of the quest waits until you have them. These glow in the vendor window too. The step
  shows how many you hold of each ("Samophlange Manual Page 1/5", bank included). When the quest's item is made from
  them and used nowhere else (the Samophlange Manual: a cover and five pages), the next step is to combine them where
  you stand, with the piece to use under Use item. The data gives no amounts, so the counts that aren't one are
  listed by hand: only the Samophlange Manual Page so far.
* **Items used on a creature.** "Use Tender Strider Meat on Kyle the Frenzied" instead of "kill", with the Use item
  button while the item is in your bags.
* **Quest giver window.** When you talk to a quest giver, the quest of the current step (a pick-up or a turn-in) gets
  a gold highlight. The guide never picks an option for you, unless auto accept is on.
* **Auto accept and turn in** (Settings, off by default). At a quest giver it turns in what is ready there, picks up
  the quests the guide would do from that giver (and leaves the others alone), and takes the reward when there is none
  or only one. When a quest in your log has you talk to that NPC, or get an item from it, it picks the dialogue option the game marks as the
  quest's, or the only one there is (several and none marked: left to you). With a choice of rewards it stops and
  lets you pick. Escort and timed quests, and quests you ignored,
  you accept yourself. Hold Shift while talking to the giver to do it all by hand.
* **Library books.** The books you find in the world for the library: Owen Thadd and Oran Snakewrithe in Undercity
  for the Horde, Garion Wendell in Stormwind's Mage Tower for the Alliance. The route says "Get <book>" while you're
  doing quests within 150 yards of it, at any level and whatever area the route covers. A book farther away waits
  until nothing else is left in its zone, and is picked up before the route leaves the zone; it never sends you to
  another zone just for a book. Picking up a book gives you the book, not a quest: when you're in the librarian's
  city the route says to bring it to him, and he gives the quest and takes it in one visit. Once you carry 5 books or
  more (bags and bank count), the route takes you to the librarian first, wherever you are, and hands them all in.
  A book in a zone more than 5 levels above you waits (Undead Potatoes in Western Plaguelands is routed from level
  50; a zone's level is read from the quests given there). A book in the other faction's town (its capitals, or near
  a flight point only they use, like Sentinel Hill for the Horde) comes only once nothing else is left. Friend of the
  Library comes up once you carry a book, before you hand it in.
* **Rare drops that start a quest** (the Pendant of Myzrael for Crystal in the Mountains) get no step of their own:
  once you loot one, its quest is routed as usual; otherwise it comes up only when nothing else is left, and not
  while another zone has quests for you.
* **Coming up.** The Route view lists quests that open in the next two levels near you, with their level and how far
  away the giver is. With dungeon quests on, it also names the dungeon coming up next: the one with the lowest level
  range that has quests for this character and is not offered yet, with how many levels away it is ("Wailing Caverns,
  level 15-24, in 2 levels"). Click it to route it once some of its quests are open.
* **Report a problem.** The quest details' "Report a problem" button, the note icon on the next-step frame, or
  `/bbq report [id]` show a short text about the quest, the step and why it was picked, the route's preset, scope and
  lowest open level, your position, level, race and class (never your name or realm). Press Ctrl+C and paste it into a comment on the guide's CurseForge page.
* The world map shows numbered markers for the next steps. The TomTom arrow points to the next step, labelled briefly ("Objectives: Proof of Demise"). When the step is in another zone, it leads the way: to the border of the zone you are in first ("To The Barrens, then: ..."), then the next zone, and so on (or to the flight master or dock when that is the shorter way). When nothing is left in your zone, it leads to the suggested next zone (not during a dungeon run or inside a dungeon: the data has no dungeon entrances, so the arrow is cleared then), and the next-step frame says in yellow how to get there (hearthstone, flight, zeppelin or boat). While you are dead or a ghost, it leaves TomTom's corpse arrow alone and points to the next step again once you are alive. Border points come from the zone-transition data and are approximate; on by default, switch it off in Settings.
* `/bbq help` lists the commands: `next`, `suggest`, `why <id>`, `report`, `setup`, `dungeon`, `preset`, `scope`, `include`, `ignore`, `done`,
  `source`, `frame`, `minimap` and the rest.
* **World-event quests** are routed only while their event runs (Questie's event dates when Questie is installed),
  even with the seasonal and event settings on, and they come first then, so they are done before the event ends.
* **Nearly full quest log.** With 5 or fewer free slots (35 of 40), ready turn-ins come before new pick-ups unless a
  pick-up is much nearer, and the next-step frame says "Your quest log is nearly full: turn-ins first."
* **Full quest log.** When your quest log is full, the route goes to the area where the most of your quests are ready
  to turn in and turns them all in there first, to make room.
* **Timed quests.** Before you take one, a red warning says how long you will have. Once it is in your log, its
  objectives and turn-in come before anything else, wherever they lead, and the next-step frame counts down the time
  left (red in the last 5 minutes). A quest whose item runs out (The Demon Seed's Flawed Power Stone: 30 minutes)
  counts as timed too: "Flawed Power Stone runs out: 29:12 left".
* **Escort quests** are marked in red: a warning on their pick-up and objectives steps ("stay close and keep them alive, or
  the quest fails"), "(escort)" in the Route view and a line in the quest details. Once you have taken one, its
  objective is the next step until the escort is over ("Kaya Escorted to Camp Aparaje"), so the guide does not send
  you elsewhere while the NPC walks. A failed escort stops leading.
* **Bigger frames for a TV.** Drag the grip in the bottom-right corner of the next-step frame or the main window to
  make it (text and buttons included) bigger or smaller; right-click the grip for normal size. `/bbq size 1.5` sets
  both at once, `/bbq size reset` puts them back. The sizes are remembered.
  The next-step frame also gets wider on its own (up to about half again) when a line would not fit, so a target
  and its count stay on one line.
* **Smooth play.** Route updates are spread over several frames, and quest-log or bag events that change nothing are
  skipped. If the game still stutters, `/bbq perf` lists how long recent updates took; paste it in a report.

Navigation is advisory only. BB's Tour Guide never moves, targets or fights for you.

## More

* Docs:
  * [How it works and its limits](docs/BBQUEST.md)
  * [Data and overrides](docs/BBQUEST_DATA.md)
  * [Testing](docs/BBQUEST_TESTING.md)
  * [Upstream sources](docs/BBQUEST_UPSTREAM.md)
* Tests: run `pip install lupa`, then `python tests/run.py --compile`.
* License: GPL-3.0-only. Credits and data sources are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
