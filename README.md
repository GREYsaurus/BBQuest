# BB Quest

A lightweight quest-completionist guide for **WoW Forever**. It lists every quest your character can still do, gives
the reason for each quest it can't do, and plans a route that does lower-level quests first while staying
geographically sensible. Quests that share mobs, drops, objects or a nearby area are grouped together.

BB Quest does one thing. It has no gear planner, dungeon browser or quality-of-life extras. It reads quest data from the
**QuestieDB** addon you already have installed, so the data updates whenever QuestieDB does.

**Status: alpha (0.2.0-alpha.4).** Tested offline; in-game testing has only just started.

## Install

1. Install **QuestieDB** (CurseForge or Wago). This is recommended; it is where the quest data comes from.
2. Copy the `BBQuest` folder into `World of Warcraft\_forever_\Interface\AddOns`.
3. Optional: also copy `BBQuest_QuestData`. This is an older packaged copy of the quest data that is used only when
   QuestieDB is missing. It is not loaded otherwise.

## Use

* `/bbq`, or the minimap button, opens the quest window. It has five views:
  * Route: the next steps, and why each one was chosen.
  * Zones: totals for each zone.
  * Missing here: open quests in the current zone, with the reason each isn't done.
  * Ignored
  * Settings
* The next-step frame shows the first step. It has three buttons:
  * Map: open the map at the step.
  * Ignore: skip the quest.
  * Route: open the window.
* **The guide follows your character.** It reads which quests the game says you've completed, your quest log, level,
  race, class and position, and re-plans when any of them changes. A level-1 character in a starting zone and a
  level-22 character elsewhere each get their own route.
* **Next zone.** When your current zone has nothing left, the next-step frame suggests where to go next, for example
  "Next zone: Ashenvale". "Go there" adds that zone to the route until you arrive. The Route view always lists the
  top three other zones, and `/bbq suggest` prints them.
* **Quests that start from an item.** The route sends you where the item drops or lies, names the creatures to kill
  or the object to pick it from, and tells you to right-click the item in your bags to start the quest. The quest's
  details say where its item comes from.
* The world map shows numbered markers for the next steps. If TomTom is installed, its arrow points to the next step (on by default; switch it off in Settings).
* `/bbq help` lists the commands: `next`, `suggest`, `why <id>`, `preset`, `scope`, `include`, `ignore`, `done`,
  `source`, `frame`, `minimap` and the rest.

Navigation is advisory only. BB Quest never moves, targets or fights for you.

## More

* Docs:
  * [How it works and its limits](docs/BBQUEST.md)
  * [Data and overrides](docs/BBQUEST_DATA.md)
  * [Testing](docs/BBQUEST_TESTING.md)
  * [Upstream sources](docs/BBQUEST_UPSTREAM.md)
* Tests: run `pip install lupa`, then `python tests/run.py --compile`.
* License: GPL-3.0-only. Credits and data sources are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
