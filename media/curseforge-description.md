![BB's Tour Guide](https://media.forgecdn.net/attachments/description/1823317/description_49855ea3-c3b0-4b0c-90a9-ed45ab82ad87.png)

**The scenic route to every quest.**

[![Join our Discord](https://img.shields.io/badge/Discord-Join%20our%20Discord-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/2e2tkJx5k5)

**Join our Discord: [discord.gg/2e2tkJx5k5](https://discord.gg/2e2tkJx5k5)** for bug reports, ideas, help and release notes. In game: the blurple button on the Settings page, or `/bbq discord`.

**BB's Tour Guide is a quest guide for WoW Forever players who want to do every quest, not just level fast.** It finds every quest your character can still do, tells you why it can't do the rest, and plans a leveling route through them: lower levels first, nearby quests together, one short step at a time, with a TomTom arrow to each one.

**Requires QuestieDB and TomTom.** Quest data comes from QuestieDB, so it updates whenever QuestieDB does. TomTom draws the arrow. Questie is optional.

## Why I made it

I made BB's Tour Guide for my wife, first and foremost. She doesn't care about being efficient or leveling fast. She just wants to do all the things. So I made this to help her with exactly that: it tells her where all the things are.

If you like it too, please favorite it and leave a comment.

## Never miss a quest

- **See every quest you can still do**, zone by zone, and the reason for each one you can't (level, race, class, a missing earlier quest, already done).
- **Do quests in a sensible order:** lower levels first, and quests that share mobs, drops or an area in one trip.
- **Keep the route up to date without thinking about it.** It follows your completed quests, quest log, level, race, class and position, and re-plans when any of them changes.
- **Travel less.** It counts the flight paths you have found, suggests your hearthstone when your inn is closer, and suggests the next zone when yours is done.
- **Never lose a quest you took.** Quests in your log are always routed. Profession quests are offered only for the professions you have.
- **Keep room in your quest log.** From 35 of 40, turn-ins come first; once it is full, the route goes where the most turn-ins are. Easy work on the way comes first, for more to hand in.
- **Catch world events** while they run, first, so you finish before they end.
- **Pick up handy errands:** a flight point you walk past, or a new inn to call home when your hearthstone points far away.
- **Zone by level:** one zone at a time for your level, Durotar then the Barrens and on. When you reach the next zone's level, a pop-up asks to move on; the route then finishes your turn-ins and takes the quests that lead there.
- **Leveling (beta) route:** experience first, more like a leveling guide. It skips new quests far below you and prefers quests worth more experience for the walk; pairs well with Zone by level. Beta: tuned offline and still changing as we play it.
- **Clean out your log (Leveling beta):** a grey quest you haven't started gets a prompt to abandon it (the game asks first), or keep it. Never one that leads to a dungeon, a class quest, a new zone or a quest still worth doing.

## Know exactly what to do next

- **A few words on what to do**, with how to get there in yellow: fly, hearth or walk to the next zone.
- **Settings your way:** route preset and scope are dropdowns in the window, or `/bbq preset` and `/bbq scope`.
- **Track your progress on every target**, like "Kill Dark Neophyte 3/8", with the drop chance of items when Questie knows it.
- **Steps worded like the quest:** "talk to", "free", "heal" or "use on" instead of "kill" when the quest is no fight.
- **Follow the TomTom arrow and map markers**, zone by zone.
- **One-click Use item button** for items that start a quest, items you combine and items you use on a creature.
- **Warnings before trouble:** elite and group quests, timed quests (with a countdown), escorts and PvP flags.
- **Coming up:** quests that open in your next two levels or once you turn in a quest you carry, and the next dungeon.
- **Ask in chat:** the speech-bubble icon on the next-step frame puts the step's quest link in your chat box, ready for your question.

## Quest items, books and dungeons

- **Quests that start from an item:** it sends you where the item drops, lies or is sold.
- **Items to get first** are their own steps, with a count ("Samophlange Manual Page 1/5") and a combine step.
- **Bought items:** it takes you to the nearest vendor, and in the vendor window the items you need glow gold. Items that can be sold say they're on the auction house.
- **Your bank counts.** A banked item isn't collected again; the step says to take it out.
- **Rare drops that start a quest** wait until you loot one, or until nothing else is left.
- **Leftover quest items:** a quest item no quest of yours needs any more gets a step to throw it away and a red X in your bags (the game's bags, Baganator and Bagnon). Keep it if you like; `/bbq junk` lists them.
- **Library books** for Undercity (Horde) or Stormwind (Alliance) are picked up while you quest near them, never a trip just for a book. With 5 books, it takes you to the librarian.
- **Books only mode** (the Books page): nothing but books, the nearest one next on any map, and the librarian at 10 to 15 books (you choose). A book in a zone far above your level gets a warning.
- **Dungeons before you outlevel them:** with dungeon quests on, it suggests a dungeon at the right level. **Route it** gathers all of its quests and the quests that lead to them. Dungeon quests you already carry wait for that run, so you do them all in one trip.
- **The sleeping bag:** from level 16 a pop-up offers to route the Cozy Sleeping Bag chain, for its extra experience.
- **Class quests first:** class quests (often a new ability or a strong reward) get a small head start in the route. When one opens, or is already in your log, a pop-up offers a run that routes only that quest, wherever it is, until it is done.

## Play your way

- **Play together:** in a party or raid, it shares your quest log (quest ids only) with members who also use it, and puts the quests you share first. Nothing is sent outside a group, and you can switch it off.
- **Auto accept and turn in** (off by default), leaving reward choices, escorts and timed quests to you. Hold Shift to do it by hand.
- **Sounds and flashes** when an objective finishes, a quest is ready or the route moves on.
- **Zone progress** on the next-step frame, and a fanfare when you finish a zone.
- **A trainer reminder** every 4 levels, never in combat.
- **Bigger frames for a TV:** drag the corner grip, or `/bbq size 1.5`.
- **Gamepad mode:** the guide's windows never take over your controller.
- **Smooth play:** route updates are spread over frames, so the game doesn't stutter.

## Install and get started

1. Install **QuestieDB** and **TomTom** (both required), then **BB's Tour Guide**. The CurseForge app installs the required addons for you.
2. Log in. A short setup asks how you like to quest: which quests first, the area, the kinds of quests and travel.
3. Follow the **next-step frame**. Open the full window with `/bbq` or the minimap button: Route, Zones, Missing here, Ignored, Books and Settings.

**Slash commands**

- `/bbq` opens or closes the quest window; `/bbq next` prints the next steps.
- `/bbq setup` runs this character's setup again.
- `/bbq why <quest id>` explains why a quest is or isn't in the route.
- `/bbq abandon` (Leveling (beta) route): low quests in your log you haven't started, to abandon.
- `/bbq preset strict|balanced|travel|leveling` and `/bbq scope zone|level|continent|all` change how and where the route plans.
- `/bbq dungeon` lists dungeons you will soon outlevel; `/bbq suggest` lists zones worth going to next.
- `/bbq report` writes a problem report; `/bbq discord` shows the Discord link; `/bbq perf` shows update timings.
- `/bbq import questwarden` brings over your Questwarden settings.
- `/bbq help` lists the rest.

## Compatibility

- **Game:** WoW Forever, game version 1.60.1 (the Forever flavor on CurseForge). It is made for WoW Forever only.
- **Required:** QuestieDB (quest data) and TomTom (the arrow).
- **Optional:** Questie (BB's Tour Guide then uses Questie's current list of quests the game does not offer) and Questwarden (to import its settings).
- **Conflicts:** none known so far. If you find one, please report it (see below).
- **Advisory only.** BB's Tour Guide never moves your character or fights for you.
- Positions come from QuestieDB and may be off in places on WoW Forever.
- **Alliance:** testing has started, but it will go slowly, as my wife and I play Horde. Alliance problem reports are especially welcome.

## FAQ

**Do I need Questie?**
No. BB's Tour Guide needs QuestieDB (the quest data) and TomTom (the arrow). Questie is optional.

**Why isn't a quest in my route?**
Open the window's **Missing here** view, or type `/bbq why <quest id>`. Both give the reason, such as your level, an earlier quest you haven't done, or a quest kind you switched off in Settings.

**Does it play for me?**
No. It only tells you where to go and what to do. It never moves your character, targets or fights.

**Does it work in groups?**
Yes. Members who also run it share their quest logs (quest ids only), and the route puts the quests you share first.

**Will it slow my game down?**
Route updates are spread over several frames so the game doesn't stutter. If it ever does, `/bbq perf` shows the timings to include in a report.

## What's new in 0.9.8

**A big update, and a heads-up:** I'm away this weekend, so I won't be working on the addon for a few days. If something breaks or looks wrong, please report it through any of the ways under Links and support below: a problem report in #bug-reports on the Discord is best (`/bbq report` writes one for you). I'll go through every report as soon as I'm back. Thank you for playing and testing!

- **Zone by level** (new route scope): one zone at a time for your level. When you reach the next zone's level, a pop-up asks to move on; the route then finishes your turn-ins and takes the quests that lead there. Large zones can suggest a side trip halfway and send you back later.
- **Leveling (beta)** (new route preset): experience first, more like a leveling guide. It skips new quests far below you and prefers quests worth more experience for the walk, using the quest experience table for WoW Forever. Pairs well with Zone by level. It's beta: tuned offline and still changing as we play it, so tell us where it feels slow.
- **Clean out your log (Leveling beta):** a grey quest you haven't started gets a prompt to abandon it (the game asks first) or keep it. Never one that leads to a dungeon, a class quest, a new zone or a quest still worth doing. `/bbq abandon` lists them.
- **Dungeon quests wait for their run:** with dungeon quests on, the ones in your log (Smart Drinks, Deviate Hides and the like) are no longer sent to the cave in front of the entrance; they come up when you route that dungeon, so you do them all in one trip. Turn-ins are still routed.
- **The sleeping bag:** from level 16 a pop-up offers to route the Cozy Sleeping Bag chain.
- **Hall of Thanes:** the dungeon pop-up warns the Horde that it is inside Ironforge, so expect a corpse run.
- **Ignored page:** quest items you kept from throwing away, and quests you kept from abandoning, can each be suggested again with a click, or all at once.
- **Smoother:** the check of every quest after logging in, turning in, levelling up and the like is now spread over frames, like the route (the first one after a reload used to freeze the game for about half a second). `/bbq perf` shows it.

## Links and support

- **Discord:** [discord.gg/2e2tkJx5k5](https://discord.gg/2e2tkJx5k5) is the main place for bug reports, ideas, questions and release notes.
- **Report a problem:** one click gives a short text about the quest and step (never your character's name or realm). Paste it into a new post in #bug-reports on the [Discord](https://discord.gg/2e2tkJx5k5). A comment here or an issue on [GitHub](https://github.com/GREYsaurus/BBQuest/issues) works too.
- **Questions and ideas** are welcome in #help and #suggestions on the [Discord](https://discord.gg/2e2tkJx5k5), in the comments here or as a [GitHub issue](https://github.com/GREYsaurus/BBQuest/issues), whichever you prefer.
- **Source code:** [github.com/GREYsaurus/BBQuest](https://github.com/GREYsaurus/BBQuest)
- **Also on WoWInterface:** [wowinterface.com/downloads/info27336](https://www.wowinterface.com/downloads/info27336-BBsTourGuide.html)

## Credits and license

GPL-3.0. The completionist logic is adapted from Questwarden. Quest data comes from your installed QuestieDB (not bundled). Zone crossings come from Carbonite (GPL-3.0). Full notices are in THIRD_PARTY_NOTICES.md in the [source on GitHub](https://github.com/GREYsaurus/BBQuest).
