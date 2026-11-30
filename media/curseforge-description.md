# BB's Tour Guide

A lightweight quest-completionist guide for **WoW Forever**. It lists every quest your character can still do, tells you why it can't do the others, and plans a route that does lower-level quests first while staying geographically sensible. Quests that share mobs, drops, objects or a nearby area are grouped together.

**Requires QuestieDB and TomTom.** BB's Tour Guide reads all its quest data from the QuestieDB addon, so its data updates whenever QuestieDB does, and TomTom draws the arrow to your next step. Questie is optional.

## Why I made it

I made BB's Tour Guide for my wife, first and foremost. She doesn't care about being efficient or leveling fast. She just wants to do all the things. So I made this to help her with exactly that: it tells her where all the things are.

If you like the addon too, please favorite it and leave a comment.

**A travel journal look.** Ink-green pages, cream writing, terracotta stamps and dashed rules, made to stand apart from every other guide.

## What it does

- **Every quest you can still do**, zone by zone, with the reason for each one you can't (level, race, class, a missing earlier quest, already done).
- **A short setup on each new character**: a welcome page, then how the route picks quests, the area it covers, the kinds of quests and travel.
- **Quests you took are always routed**, whatever kinds are switched off; **profession quests** are offered only for professions you have, at the skill rank they ask for.
- **A route that follows your character.** It reads which quests the game says you've completed, your quest log, level, race, class and position, and re-plans when any of them changes. WoW Forever's Skyborne get their own race's quests, and Zephras Isle, the Skyborne Elf starting zone, has had a first pass in game.
- **Steps worded like the quest.** "Talk to", "inspect", "free", "heal" or "use on" instead of "kill" when the quest is no fight, and a tip on a few quests for what the data does not say.
- **Items in your bank count.** A banked item is not collected again; the step says to take it out first.
- **The auction house.** When an item a quest asks for can be sold (not soulbound, not a quest item), its step says it can be bought on the auction house.
- **PvP quests** that flag you outside the battlegrounds say so on their steps (a list kept from Wowhead and play, so not complete).
- **Lower levels first, shared work together.** Quests that need the same mobs, drops or area are done in one trip.
- **Your progress on each step.** Objectives steps list every target on its own line with your count from the quest log, for example "Kill Dark Neophyte 3/8", and the drop chance of items when Questie's drop data knows it, for example "Collect Durotar Tiger Fur (35%) 3/4".
- **A short next step.** The next-step frame says what to do in a few words, with how to get there in yellow: fly, use your hearthstone or walk to the next zone. The Route view has the reason for each step.
- **Quests that start from an item.** The route sends you where the item drops, lies or is sold, and names what to kill, pick up or buy. Once the item is in your bags, a **Use item** button starts the quest with one click.
- **Quests that only show while you carry something**, like The Ancient Hilt on Zephras Isle (it needs the Night Watchman's Torch), stay out of the route until you carry it. The list is kept by hand, so it is not complete.
- **Flight paths and your hearthstone.** Travel estimates count flights between the flight points you have discovered (open a flight master's map once so BB's Tour Guide learns them), and suggest your hearthstone when it is ready and your inn is closer. While you're on a flight path the step stays put until you land.
- **Elite and group warnings.** Quests with elite enemies, or tagged "Group", say to find a group if it is too hard alone, and so do a quest item or quest-starting item that only elites drop.
- **Errands.** A reminder to grab a flight point you walk past, and to make a new inn your home when your hearthstone points far away and there are quests around it. Once a reminder is your next step, it stays first until you do it or skip it.
- **Coming up.** The Route view lists quests that open in your next two levels nearby, and with dungeon quests on, the dungeon coming up next and how many levels away it is.
- **Play together.** In a party or raid, BB's Tour Guide shares your quest log (quest ids only) with group members who use it, and puts the quests you share first, saying who has them. Nothing is sent outside a group; switch it off in Settings.
- **Your progress, as passport stamps.** A stamp in the corner of the next-step frame shows how many quests in your zone are done, and finishing a zone plays a fanfare and presses a big "COMPLETE" stamp with the zone's name in the middle of the screen.
- **Sounds and flashes.** A soft ping when an objective finishes, the quest-complete sound when a quest is ready to turn in, and a click when the route moves on, with a flash of the next-step frame. Each can be switched off in Settings.
- **Trainer reminder.** At level 4, 8, 12 and so on, a message in the middle of the screen reminds you to visit your class trainer, then fades away on its own. Never in combat.
- **Dungeons before you outlevel them.** With dungeon quests switched on, BB's Tour Guide suggests a dungeon from 2 levels below the top of its level range (ranges and quest lists checked against Wowhead's WoW Forever guides), while your character still has quests there, whatever the faction (the Horde gets the Hall of Thanes for An Ancient Grudge). "Route it" first picks up all of that dungeon's quests and every quest that leads to them, wherever they are, before working any of them. Inside, the next-step frame lists the dungeon's quests and objectives from your quest log, and the quests that start from an item you find in there (a head, a crest), with a Use item button once you have it. Dungeon quests you can also do outside, like Serpentbloom and Deviate Hides in the cave in front of Wailing Caverns, are done inside on a dungeon run, and what is left afterwards is routed outside. Without a run they are routed like any other quest, even with dungeon quests switched off.
- **Quest items you buy.** When a quest item is only sold, the route takes you to the nearest vendor and says what to buy from whom. In the vendor window, the items your quests still need glow gold.
- **Items to get first.** When a quest needs items before you can do it (Traditions of the Bluff's four, combined into Prepared Incense), each one is its own step and the rest of the quest waits for them. The step counts what you hold ("Samophlange Manual Page 1/5"), and when the pieces make the quest's item (the Samophlange Manual), the next step is to combine them, with a Use item button.
- **Items used on a creature** read "Use Tender Strider Meat on Kyle the Frenzied", with a Use item button.
- **Quest giver window.** The quest of your current step gets a gold highlight when you talk to its giver.
- **Auto accept and turn in** (off by default). At a quest giver it turns in what is ready and picks up the quests the route wants there, and leaves the rest alone. With a choice of rewards it lets you pick; escort and timed quests you accept yourself. Hold Shift to do it all by hand.
- **Library books.** The route has you pick up the books for the library (Undercity for the Horde, Stormwind for the Alliance) while you're questing within 150 yards of one, or before you leave its zone (never a trip just for a book), not in a zone far above you, and in the other faction's towns only once nothing else is left. It brings them to the librarian when you're in his city, and once you carry 5 books, it takes you there first. Friend of the Library comes up once you carry a book, before you hand it in.
- **Rare drops that start a quest** (the Pendant of Myzrael) wait until you loot one, or until nothing else is left.
- **Next zone.** When your zone has nothing left, it suggests where to go next.
- **Quests the game does not offer** are left out (Questie's list when Questie is installed, otherwise a built-in list).
- **Map markers** for the next steps, and the **TomTom arrow** pointing to the next step, leading you zone by zone when it is in another zone, and to the next zone when yours has nothing left.
- **Report a problem.** One click gives you a short text about the quest and step (never your character's name or realm) to paste into a comment here.
- **Ask for help.** The speech-bubble icon on the next-step frame puts the step's quest link in your chat box, ready for your question.
- **World-event quests** only while their event runs, even with the seasonal and event settings on, and first then, so they are done before the event ends.
- **Full quest log?** From 35 of 40, turn-ins come before new pick-ups; once it is full, the route goes to the area with the most quests ready to turn in, and turns them all in to make room.
- **Timed quests** get a warning before you take them, then go first in the route with a countdown on the next step. Quests whose item runs out (The Demon Seed's Flawed Power Stone) count as timed too.
- **Escort quests** get a red warning on their steps: stay close and keep the NPC alive, or the quest fails. Once you take one, it stays your next step until the escort is over.
- **Bigger frames for a TV.** Drag the grip in the bottom-right corner of the next-step frame or the window to make it, text and buttons included, bigger or smaller; right-click the grip for normal size. `/bbq size 1.5` sets both at once.
- **Smooth play.** Route updates are spread over several frames, so the game doesn't stutter while you walk or loot.
- **Advisory only.** BB's Tour Guide never moves your character or fights for you.

## Use

- `/bbq` or the minimap button opens the window: Route, Zones, Missing here, Ignored and Settings.
- The next-step frame shows the first step, with Map, Ignore (also for a quest in your log) and Settings buttons, Use item when there is an item to use, and a note icon to report a problem.
- `/bbq setup` runs this character's setup again; `/bbq dungeon` lists dungeons you will soon outlevel.
- `/bbq why <quest id>` explains why a quest is or isn't in the route; `/bbq report` writes a problem report; `/bbq perf` shows update timings if the game ever stutters; `/bbq help` lists the rest.

## Credits and license

GPL-3.0. The completionist logic is adapted from Questwarden. Quest data comes from your installed QuestieDB (not bundled). Zone crossings come from Carbonite (GPL-3.0). Full notices are in THIRD_PARTY_NOTICES.md in the source.
