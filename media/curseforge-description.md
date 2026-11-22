# BB Quest

A lightweight quest-completionist guide for **WoW Forever**. It lists every quest your character can still do, tells you why it can't do the others, and plans a route that does lower-level quests first while staying geographically sensible. Quests that share mobs, drops, objects or a nearby area are grouped together.

**Beta.** The main features have been checked in the live game on three characters (quest events, completion tracking, saved data, performance, item-started quests and the window). Not everything has been checked in game yet, and the routes are not perfect. Please report anything wrong in the comments.

**Requires QuestieDB.** BB Quest reads all its quest data from the QuestieDB addon, so its data updates whenever QuestieDB does. Questie and TomTom are optional.

## What it does

- **Every quest you can still do**, zone by zone, with the reason for each one you can't (level, race, class, a missing earlier quest, already done).
- **A route that follows your character.** It reads which quests the game says you've completed, your quest log, level, race, class and position, and re-plans when any of them changes.
- **Lower levels first, shared work together.** Quests that need the same mobs, drops or area are done in one trip.
- **The reason for each step**, so you know why the guide sends you there.
- **Quests that start from an item.** The route sends you where the item drops or lies, names what to kill or pick up, and tells you to right-click the item to start the quest.
- **Next zone.** When your zone has nothing left, it suggests where to go next.
- **Quests the game does not offer** are left out (Questie's list when Questie is installed, otherwise a built-in list).
- **Map markers** for the next steps, and the **TomTom arrow** on the next step when TomTom is installed.
- **Advisory only.** BB Quest never moves your character or fights for you.

## Use

- `/bbq` or the minimap button opens the window: Route, Zones, Missing here, Ignored and Settings.
- The next-step frame shows the first step, with Map, Ignore and Route buttons.
- `/bbq why <quest id>` explains why a quest is or isn't in the route.

## Credits and license

GPL-3.0. The completionist logic is adapted from Questwarden. Quest data comes from your installed QuestieDB (not bundled). Zone crossings come from Carbonite (GPL-3.0). Full notices are in THIRD_PARTY_NOTICES.md in the source.
