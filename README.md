![BB's Tour Guide](media/banner_1280x400.png)

**The scenic route to every quest.**

[![Join our Discord](https://img.shields.io/badge/Discord-Join%20our%20Discord-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/2e2tkJx5k5)

**Join our Discord: [discord.gg/2e2tkJx5k5](https://discord.gg/2e2tkJx5k5)** for bug reports, ideas, help and release notes. In game: the blurple button on the Settings page, or `/bbq discord`.

*Formerly BB Quest. The addon folder (`BBQuest`), the `/bbq` command and your saved settings keep their old names.*

BB's Tour Guide is a quest-completionist guide for **WoW Forever**. It lists every quest your character can still do, tells you why it can't do the rest, and plans a route through them: lower levels first, nearby work together, one short step at a time.

**Requires QuestieDB.** Quest data comes from QuestieDB, so it updates whenever QuestieDB does. TomTom (recommended) draws the arrow; an addon with a TomTom-compatible API works too. Questie is optional.

**Status: 0.9.22, out of beta.** Tested offline, and the main in-game checks pass (see
[docs/BBQUEST_TESTING.md](docs/BBQUEST_TESTING.md)), including flight paths, the hearthstone, timed quests, dungeon
suggestions and the flight point and home reminders. Not every check has been run in game, and the routes are not
perfect.

**Alliance:** testing has started, but it will go slowly, as my wife and I play Horde. Alliance problem reports are especially welcome.

## Why I made it

I made BB's Tour Guide for my wife, first and foremost. She doesn't care about being efficient or leveling fast. She just wants to do all the things. So I made this to help her with exactly that: it tells her where all the things are.

If you like it too, please favorite it on CurseForge and leave a comment.

## What's new in 0.9.22

Lower memory use on long sessions, and fixes for the next-step frame and repeatable quests.

- **Memory:** the route planner leaves far less behind, so memory no longer keeps climbing while you travel, and planning a route causes fewer slow frames.
- **Repeatable quests:** one you've done before and picked up again is on the route, instead of counting as done.
- **Next-step frame:** logging in or reloading during a fight no longer leaves you with a broken frame. It appears right after the fight.
- **Use item button:** no longer shows the wrong item after a fight when the step changed and changed back.
- **Dungeons:** turning dungeon quests off in the middle of a run ends that run, so class and zone suggestions come back.
- **Settings:** a change made while a route is being planned isn't skipped any more. Resetting your character, or undoing that, also refreshes the flight points the route uses.
- **Errors:** changing the frame's size in a fight now tells you it has to wait. Group quests missing from the quest data no longer cause an error in the quest panel.

Every release: [GitHub releases](https://github.com/GREYsaurus/BBQuest/releases).

## Install

1. Install **QuestieDB** (CurseForge or Wago). It is required: it is where the quest data comes from, and the game does
   not load BB's Tour Guide without it.
2. Install **TomTom** (recommended): it draws the arrow that points you to the next step. An addon with a TomTom-compatible API works too. Without one there is no arrow; the next-step frame and the map markers still guide you.
3. Copy the `BBQuest` folder into `World of Warcraft\_forever_\Interface\AddOns`, or install it from
   [CurseForge](https://www.curseforge.com/wow/addons/bb-quest) or
   [WoWInterface](https://www.wowinterface.com/downloads/info27336-BBsTourGuide.html).
4. Optional: **Questie** (BB's Tour Guide then uses Questie's current list of quests the game does not offer).
5. Log in. A short setup asks how you like to quest: which quests first, the area, the kinds of quests and travel.
   Then follow the **next-step frame**, and open the full window with `/bbq` or the minimap button.

## The route

- **Every quest you can still do**, zone by zone, with the reason for each one you can't (level, race, class, a missing earlier quest, already done).
- **Lower levels first, shared work together.** Quests that need the same mobs, drops or area are done in one trip.
- **Follows your character.** It reads your completed quests, quest log, level, race, class and position, and re-plans when any of them changes.
- **Travel that makes sense.** It counts the flight paths you have found (or walks everywhere, if you switch them off) and suggests your hearthstone when your inn is closer. When your zone is done, it suggests where to go next.
- **Quests you took are always routed.** Profession quests are offered only for the professions you have.
- **Full quest log?** From 35 of 40, turn-ins come first. Once it is full, the route goes where the most turn-ins are. Easy work on the way comes first, for more to hand in.
- **World events** are routed only while they run, and first, so you finish before they end.
- **Errands:** a flight point you walk past, or a new inn to call home when your hearthstone points far away.
- **Class quests first:** class quests (often a new ability or a strong reward) get a small head start in the route. When one opens, or is already in your log, a pop-up offers a run that routes only that quest, wherever it is, until it is done.
- **Settings your way:** route preset and scope are dropdowns in the window, or `/bbq preset` and `/bbq scope`.

## The next step

- **A few words on what to do**, with how to get there in yellow: fly, hearth or walk to the next zone.
- **Your progress on every target**, like "Kill Dark Neophyte 3/8", and the drop chance of items when Questie knows it.
- **Worded like the quest:** "talk to", "free", "heal" or "use on" instead of "kill" when the quest is no fight.
- **TomTom arrow and map markers** lead you there, zone by zone.
- **A Use item button** for items that start a quest, items you combine and items you use on a creature.
- **Warnings where they matter:** elite and group quests, timed quests (with a countdown), escorts and PvP flags.
- **Coming up:** quests that open in your next two levels or once you turn in a quest you carry, and the next dungeon.
- **Ask in chat:** the speech-bubble icon on the next-step frame puts the step's quest link in your chat box, ready for your question.

## Leveling your way

- **Zone by level:** one zone at a time for your level, Durotar then the Barrens and on. When you reach the next zone's level, a pop-up asks to move on; the route then finishes your turn-ins and takes the quests that lead there.
- **Leveling (beta) route:** experience first, more like a leveling guide. It skips new quests far below you and prefers quests worth more experience for the walk; pairs well with Zone by level. Beta: tuned offline and still changing as we play it.
- **Clean out your log (Leveling beta):** a grey quest you haven't started gets a prompt to abandon it (the game asks first), or keep it. Never one that leads to a dungeon, a class quest, a new zone or a quest still worth doing. `/bbq abandon` lists them.
- **The sleeping bag:** from level 16 a pop-up offers to route the Cozy Sleeping Bag chain, for its extra experience.

## Items

- **Quests that start from an item:** it sends you where the item drops, lies or is sold.
- **Items to get first** are their own steps, with a count ("Samophlange Manual Page 1/5") and a combine step.
- **Bought items:** it takes you to the nearest vendor, and in the vendor window the items you need glow gold. Items that can be sold say they're on the auction house.
- **Your bank counts.** A banked item isn't collected again; the step says to take it out.
- **Rare drops that start a quest** wait until you loot one, or until nothing else is left.
- **Leftover quest items:** a quest item no quest of yours needs any more gets a step to throw it away and a red X in your bags (the game's bags, Baganator and Bagnon). Keep it if you like; `/bbq junk` lists them.
- **Zones you don't want to quest in** (the starting zones on your fifth alt): right-click one on the Zones page, or `/bbq zone ignore` where you stand. Its quests aren't picked up on that character; quests you already took there are still routed, and Zone by level passes it over.
- **Changed your mind?** The Ignored page lists the items you kept, the quests you kept from abandoning, and the class quests and dungeon runs you said No thanks to, and the zones you ignore; each can be suggested again with a click, or all at once.

## Library books

- Picks up the books for the library (Undercity for the Horde, Stormwind for the Alliance) while you quest near them. Never a trip just for a book.
- Once you carry 5 books, it takes you to the librarian. Friend of the Library comes up before you hand them in.
- **Books only mode** (the Books page): nothing but books, the nearest one next on any map, and the librarian at 10 to
  15 books (you choose). A book in a zone far above your level gets a warning. The page lists the books you carry and
  the ones left to find.

## Dungeons

- With dungeon quests on, it suggests a dungeon before you outlevel it.
- **Route it** gathers all of that dungeon's quests and the quests that lead to them, then lists them inside.
- Dungeon quests you already carry wait for that run, so you do them all in one trip.
- **Hall of Thanes:** the pop-up warns the Horde that it is inside Ironforge, so expect a corpse run.

## Playing together

- In a party or raid, it shares your quest log (quest ids only) with members who also use it, and puts the quests you share first. Nothing is sent outside a group, and you can switch it off.

## Comfort

- **Auto accept and turn in** (off by default), leaving reward choices, escorts and timed quests to you. Hold Shift to do it by hand.
- **Sounds and flashes** when an objective finishes, a quest is ready or the route moves on.
- **Zone progress** on the next-step frame, and a fanfare when you finish a zone.
- **A trainer reminder** every 4 levels, never in combat.
- **Your colors:** four themes (Journal, Dark, Parchment, High contrast) and a background opacity slider on the Looks page.
- **Bigger frames for a TV:** drag the corner grip, or `/bbq size 1.5`.
- **Gamepad mode:** the guide's windows never take over your controller.
- **Smooth play:** route updates are spread over frames, so the game doesn't stutter.

## Help and feedback

- **Discord:** [discord.gg/2e2tkJx5k5](https://discord.gg/2e2tkJx5k5) is the main place for bug reports, ideas, questions and release notes.
- **Report a problem:** one click gives a short text about the quest and step, with your quest progress as numbers so we can plan your route again ourselves (never your character's name or realm). Paste it into a new post in #bug-reports on the [Discord](https://discord.gg/2e2tkJx5k5). A comment on CurseForge or WoWInterface, or an issue on [GitHub](https://github.com/GREYsaurus/BBQuest/issues), works too.
- **Questions and ideas** are welcome in #help and #suggestions on the [Discord](https://discord.gg/2e2tkJx5k5), in the CurseForge comments or as a [GitHub issue](https://github.com/GREYsaurus/BBQuest/issues), whichever you prefer.
- `/bbq why <quest id>` explains why a quest is or isn't in the route.

## Commands

- `/bbq` opens the window: Route, Zones, Missing here, Ignored, Books, Settings and Looks. `/bbq next` prints the next steps.
- `/bbq setup` runs this character's setup again.
- `/bbq why <quest id>` explains why a quest is or isn't in the route.
- `/bbq abandon` (Leveling (beta) route): low quests in your log you haven't started, to abandon.
- `/bbq preset strict|balanced|travel|leveling` and `/bbq scope zone|level|continent|all` change how and where the route plans.
- `/bbq zone ignore|restore [zone]` adds the zone you are in (or one by name) to the zone ignore list, or takes it off; `/bbq zone list` shows it.
- `/bbq theme journal|dark|parchment|contrast` and `/bbq opacity <0-100>` change the guide's colors and how solid its backgrounds are.
- `/bbq dungeon` lists dungeons you will soon outlevel; `/bbq suggest` lists zones worth going to next.
- `/bbq report` writes a problem report; `/bbq discord` shows the Discord link; `/bbq perf` shows update timings.
- `/bbq import questwarden` brings over your Questwarden settings.
- `/bbq help` lists the rest.

## Compatibility

- **Game:** WoW Forever, game version 1.60.1 (the Forever flavor on CurseForge). It is made for WoW Forever only.
- **Required:** QuestieDB (quest data). TomTom is recommended for the arrow (or an addon with a TomTom-compatible API).
- **Optional:** Questie (its current list of quests the game does not offer) and Questwarden (to import its settings).
- **Conflicts:** none known so far. If you find one, please report it.
- **Advisory only.** BB's Tour Guide never moves your character or fights for you.
- Quests the game doesn't offer are left out (Questie's list when it is installed, otherwise a built-in one).
- Positions come from QuestieDB and may be off in places on WoW Forever.

## FAQ

**Do I need Questie?**
No. BB's Tour Guide needs only QuestieDB (the quest data). TomTom is recommended for the arrow, and Questie is optional.

**Why isn't a quest in my route?**
Open the window's **Missing here** view, or type `/bbq why <quest id>`. Both give the reason, such as your level, an earlier quest you haven't done, or a quest kind you switched off in Settings.

**Does it play for me?**
No. It only tells you where to go and what to do. It never moves your character, targets or fights.

**Does it work in groups?**
Yes. Members who also run it share their quest logs (quest ids only), and the route puts the quests you share first.

**Will it slow my game down?**
Route updates and the quest checks are spread over several frames so the game doesn't stutter. If it ever does, `/bbq perf` shows the timings to include in a report.

## More

* Docs:
  * [How it works and its limits](docs/BBQUEST.md): every feature in detail
  * [Data and overrides](docs/BBQUEST_DATA.md)
  * [Testing](docs/BBQUEST_TESTING.md)
  * [Upstream sources](docs/BBQUEST_UPSTREAM.md)
* Banner: `python tools/make_banner.py`. Journal textures: `python tools/make_journal_media.py`.
* Tests: run `pip install lupa`, then `python tests/run.py --compile`.
* Developer tools for our own testing, never part of a release: [tools/dev](tools/dev/README.md).

## Credits and license

GPL-3.0-only. The completionist logic is adapted from Questwarden. Quest data comes from your installed QuestieDB (not bundled). Zone crossings come from Carbonite (GPL-3.0). Full notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
