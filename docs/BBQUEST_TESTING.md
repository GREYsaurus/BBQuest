# BB's Tour Guide: testing

Four kinds of checks, kept apart. The first two have been run; in-game checks have just started.

## 1. Automated tests (offline, run)

```
pip install lupa
python tests/run.py --compile
```

They run in Lua 5.1, the game's Lua version, through lupa. **No game client is involved.** The fixtures in
`tests/lua/test_scenarios.lua` are synthetic: invented ids, names and positions. They test logic and are not quest
coverage.

| File | What |
|---|---|
| `test_scenarios.lua` | Acceptance scenarios 1-11 and 13-17: shared mobs, nearby objectives, level vs distance (balanced vs strict), prerequisite chains, pickup before travel, map correctness, character restrictions (including race bits above 32), completion uncertainty, shared-drop limits, dynamic updates, route stability, overrides, exclusive branches, many spawns, missing travel data, quest-log capacity |
| `test_store.lua` | Scenario 12: fresh install; migration from schema 1 keeps progress and is idempotent; data from a newer version is untouched; reset and undo; Questwarden import; route settings and quest kinds per character (schema 4), new characters start from the last choice, display settings shared |
| `test_realdata.lua` | Vertical slice on real data (the installed QuestieDB, loaded offline; skipped without it): a level-1 Orc Warrior in the Valley of Trials. Checks the route's properties, Durotar totals, and travel across zones and continents, a timed quest first from Orgrimmar, errands at the Crossroads (flight point, new home), and no quest picked up twice |
| `test_questiedb_live.lua` | The live QuestieDB adapter against the **real installed QuestieDB addon**, loaded offline by `tests/questiedb_env.py`, which emulates TOC metadata, base64, zlib and CBOR. Covers the contract check, record layout, time limits from the guide's own table, a Valley of Trials route on live data, and the promotion quests. Skipped when no QuestieDB folder is found; set `BBQ_QUESTIEDB` to point at one. The emulator is not the client. |
| `test_hidden.lua` | Quests not offered in this game: unavailable with the reason, never routed or counted, follow-ups close, world-event quests only while their event runs (Questie's live answer wins over the list, events off stay off, a quest in the log is always routed), completed / in-log beats the list, the shipped snapshot (60860, 60870 hidden; hide-on-map kept). Regression for "Your Reward has Arrived!" in Undercity, also on live QuestieDB data |
| `test_suggest.lua` | Next-zone suggestions on synthetic maps: ranking (near and busy first, unknown routes last, never an instance or the current zone), lower levels first per preset, only work this character can do, turn-ins counted, no position. On real data (installed QuestieDB): a level-1 orc in Durotar, and a level-22 orc in the Barrens who has done every quest up to level 14 |
| `test_flights.lua` | Flight paths: a long trip between discovered points is flown; undiscovered points, the other faction and routes through undiscovered points are not used; walking wins when it is shorter |
| `test_upcoming.lua` | "Coming up": the next two levels, sooner first then nearer; not listed when available now, too far ahead, on another continent or not for this character; the cap keeps the total; no distance without a position |
| `test_hearth.lua` | Hearthstone: far from home with the stone ready, the route hearths to the inn; only once per plan; near the step or without the stone, it walks |
| `test_dungeonrun.lua` | Dungeon runs: suggested from 2 levels below the top of the level range, never a raid, not when declined, listed but not popped up once outleveled, never without a level range; offered only with quests for this character, whatever its faction (one given inside counts); quests for another race or behind a chain that cannot be done are not counted; a run routes the chain on another map and nothing else |
| `test_books.lua` | Found quests (library books): the book is collected where it lies without a quest or log slot, the librarian gives the quest; with the book in your bags, bring it when you are at the librarian (accept, then turn in, no work step), else a note; an ordinary object-started quest keeps its NPC giver; any level; a book right where you stand comes first, otherwise nearer work first and a book never leads by level |
| `test_droprates.lua` | Drop chances from the installed QuestieDB's drop tables (needs it): Questie's order (cMaNGOS before Wowhead, corrections first), only the items asked for are read, the text (35%, 0.5%, 44-63%), and a collect target carries the chance of the creatures near the work area, none without the tables |
| `test_professions.lua` | A quest in your log is routed (objective and turn-in) with its kind switched off, while other quests of that kind stay off; profession quests only for professions the character has and at their rank (by required skill or by quest category), unfiltered when the professions are not known, none with the kind off |
| `test_lowest.lua` | The lowest open level counts only quests picked up in the route's area; regression for "lowest open: 1" from a quest in another zone, which hid the zone's level-12 pickup; with the scope everywhere it counts again |
| `test_counts.lua` | Objective progress in work steps: counts from the log text or the client's numbers, one per quest when quests share a target, the plain label without a count |
| `test_together.lua` | Play together: a 40-quest log round-trips through the messages in parts that fit, in any order; an empty log, a request, a newer log, other versions ignored; shared quests name who has them, members who left are forgotten; the route puts a quest a group member has first and says so. Cues: finished objectives and ready quests (not new ones, not talk-to quests), the route moved on only when its old first step is gone, a zone is done when nothing is open |
| `test_samequest.lua` | A quest's own objectives in one place are one work step (regression: Rear Guard Patrol's Bleeding Horror was split off); far apart, each still gets a step |
| `test_counts.lua` (C7, C8) | "Talk to" for creatures marked as talk; an objective the game's quest does not list is left out only when every log line is matched |
| `test_ui_smoke.lua` | Every file of `BBQuest.toc`, loaded in TOC order against a **mock** client. Covers: saved variables created, quest records read from the installed QuestieDB (needs it, like the real-data tests), login, quest events, the window and every view, every `/bbq` command (old `quests` prefix included), the minimap button, map-pin filtering, the "show on map" target, the quest log through the classic calls, through `C_QuestLog` only, by quest ID, and under a collapsed header (`/bbq log`), flight points read from a mock flight map (Crossroads to Orgrimmar is then flown), setting the home at an innkeeper (Crossroads), the report popup and `/bbq report`, dungeon runs (nothing offered with dungeon quests off; at level 18 the popup offers Ragefire Chasm and no Alliance dungeon is listed; Not now, Route it, the run's steps all belong to it, `/bbq dungeon stop`, No thanks, `/bbq dungeon <name>`), the setup wizard (opens once on a new character on its welcome page, writes this character's settings, Back / Next / Finish / Skip, `/bbq setup`), zone suggestions (`/bbq suggest`, heading for a zone, the frame's "Go there", arrival), the walking re-plan run in slices over several frames (same route as at once; a full update replaces it), and quest-log and bag events that change nothing skipped (a zone change still re-plans, an accepted quest evaluates again; `/bbq perf`), and professions read from the skill list (a weapon skill-up does not evaluate again, a profession rank does; a collapsed header means not known; the modern `GetProfessions` API used first; listed in the report), and the size grip (a drag scales the next-step frame from its top-left corner and saves the size and position, at most twice the size; right-click and `/bbq size reset` give normal size; `/bbq size 1.5` scales the main window too), and escort warnings (red on pick-up steps, none on the turn-in or on quests with only the party-accept flag), and cues (a ping and a flash for a finished objective, the quest-complete sound for a ready quest, the fanfare and message for a finished zone, flash only with sounds off, the zone's progress line), and play together (nothing sent outside a group; joining sends a request and the log; a member's log moves a shared quest up and the step says so; a request is answered; your own messages ignored; leaving forgets them; switched off sends nothing). Shows the code paths run without Lua errors; says nothing about layout or real API behaviour |

## 2. Static validation (run)

* `python tests/run.py --compile` compiles every `.lua` file of BBQuest and the tests with Lua 5.1.
* `tools/data/build_geometry.py` validates the Questwarden import (references, coordinates, prerequisite cycles)
  while it builds the geometry, and writes `docs/generated/questdata-report.md`.
* `/bbq validate` runs the same model validation in game, including problems in the override layers.

## 3. Manual checks without the game (not yet run)

* Read the generated report diff after each data rebuild.
* Review `ForeverOverrides.lua` entries: each one needs a source.

## 4. In-game checks (need a WoW Forever client)

Done so far (2026-11-22):

* 0.2.0-alpha.1 on a level-10 undead paladin in Undercity: loaded, and found the promotion-quest bug fixed in alpha.2.
* Up to 0.2.0-alpha.4 on a level-34 Skyborne druid, a level-1 human paladin and a level-8 Skyborne warrior, as
  reported by the tester: checks 4 (events), 5 (completion), 10 (quests not offered), 12 (item-started quest),
  13 (look), 14 (saved data) and 15 (performance: no stutters) work. Load (1) worked throughout.
* Check 2 was reworked for 0.3.0 (QuestieDB required) and is open again. Checks 3, 6, 7, 8, 9 and 11 are not
  reported.

* 0.3.0-beta.2 on a Forsaken character in Tirisfal Glades: BB's Tour Guide saw an empty quest log and asked to pick up
  quests already in it. WoW Forever has no `GetNumQuestLogEntries` / `GetQuestLogTitle`, only `C_QuestLog`
  (`GetNumQuestLogEntries`, `GetInfo`, `GetQuestObjectives`, `IsOnQuest`, `IsComplete`, `GetMaxNumQuestsCanAccept`).
  Fixed in beta.3: `/bbq log` then read all 11 quests with their objectives, log size 40, every quest ID in QuestieDB.
  Before beta.3 the quest log could not be read on Forever. On beta.3, check 4 (events) works again, as reported by
  the tester: accepting, finishing the objectives and turning in each move the step on.
* 0.3.0-beta.4: work steps show each target on its own line with its count from the quest log
  ("Kill Dark Neophyte 1/8"); the tester reports the counts are right and readable.
* 0.3.0-beta.5: TomTom's arrow is labelled briefly ("Work: At War With The Scarlet Crusade (+1)");
  checked in game.
* 0.3.0-beta.6: a quest's own objectives in one place share a step (Rear Guard Patrol: Bleeding
  Horror and Wandering Spirit); checked in game.
* 0.3.0-beta.7: an item in the bags is seen (the step changed to "use it from your bags"), and
  the "Use item" button shows and starts the quest (A Letter Undelivered); checked in game (check 20).
* 0.3.0-beta.8: the next-step frame grows to fit a long work step (three quests, three targets) without the buttons
  covering the notes. Creatures to talk to read "Talk to" (Touring the Grounds), and a resident the data lists but the
  game's quest log does not list yet (Danitha Morr, added after the others) is left out until it does. `/bbq log 91294` showed the game's three objective lines. Checked
  in game.
* 0.3.0-beta.9: TomTom's arrow moves when a step keeps its quest but its target moves (Touring
  the Grounds: Jorin, then Danitha Morr, whom the game adds to the log after the others); checked in game.
* 0.3.0-beta.9: kill-credit creatures are read once, so counts no longer repeat (The Tarnished:
  "Kill Tarnished Drudge 3/8", not "0/8 + 0/8"); checked in game.
* 0.3.0-beta.10: the setup wizard opens on a character and its pages work and look right; the tester
  reports it works (check 21). Not yet checked: a second character starting from the first one's choices and keeping
  its own.
* 0.3.0-beta.11: in Brill the route sent the tester to the Apothecary Society Primer. Looting it gave the book but no
  quest (the quest tracker stayed at 3/40), so the guide kept saying "pick up": the books are not started by the
  object on WoW Forever. Fixed in 0.4.0-beta.1: get the book, then bring it to the librarian.
* 0.4.0-beta.1: the library-book fix works in game (the tester reports it fixed; check 23). A turn-in step showed
  "level 12 (lowest open: 1)" on a level-13 character: a level-1 quest open in another zone set the lowest open
  level, which also hid the zone's pickups above level 6. Fixed after beta.1 (test_lowest.lua); not yet checked in game. Not yet checked in game:
  dungeon-run offers and runs. The bug icon looked worse in game and was changed back to the note icon.
* Before 0.4.0-beta.2 (2026-11-22): after "Go there" to Durotar from Tirisfal Glades the game stuttered while
  walking, then now and then on quest and bag events. Fixed (sliced re-plans, faster travel caches, skipped no-op
  updates); the tester reports the stutter gone (check 24). A mining quest in the log was not routed with profession
  quests off, and with them on "Camping 101: Tailoring" was offered to a miner: the classic skill list did not give
  the professions on WoW Forever. Fixed (log quests always routed; professions through `GetProfessions`); the tester
  reports tailoring gone (check 25). Not yet checked in game: the dungeon level ranges and faction filter (check 22),
  the Settings button on the next-step frame, the lowest-open fix.
* After 0.4.0-beta.2 (2026-11-22): the tester reports flight paths (check 16), the hearthstone (check 17), the
  "coming up" list (check 18), the problem report (check 19) and the library-book flow (check 23: get the book,
  bring it to the librarian) tested and working in game. Still not checked in game: vendor and container item
  sources, the dungeon level ranges and faction filter, the Settings button, the lowest-open fix.
* 0.4.0-beta.3 (2026-11-22): drop chances work in game (check 26): "Collect Scorpid Worker Tail (80%) 0/10" in gray
  on a Durotar work step; Cactus Apple, picked from an object, shows none, as intended. The new name shows in the
  next-step frame's header.
* After 0.4.0-beta.3 (2026-11-22): the size grip works in game (check 27), reported as working by the tester; the
  separate parts of check 27 (popups, after a reload, `/bbq size`) were not reported one by one.
* After 0.4.0-beta.4 (2026-11-22): the escort warning shows in red on the next-step frame for Lost in the Shadows
  (99123, a WoW Forever escort) (check 28). The Route view tag and the quest details line were not reported.
* After 0.4.0-beta.4 (2026-11-22): with Seasonal and Event/special on and no event running, the event quests are gone
  from the guide (check 29). An event starting up during play was not seen yet.
* After 0.4.0-beta.5 (2026-11-22): timed quests work in game (check 30) with Need for a Cure: the red warning on its
  pick-up, the countdown ("44:58 left", orange), Finding the Antidote on the same clock with the countdown, and the
  timed quest first after a reload in Orgrimmar (once nearby pick-ups no longer came first). The red last 5 minutes
  and the turn-in order were not reported. The "Work" step label now reads "Objectives" in game.
* 0.4.0 / 0.4.1 (2026-11-22): the tester reports in game: dungeon suggestions (Ragefire Chasm at level 16, "Route it"
  follows its quests); the flight point reminder (Orgrimmar, gone after talking to the flight master) and the home
  reminder (Innkeeper Grosk, the Sepulcher, gone after making it home) (check 31); the elite and group warnings
  (check 32); no more ADDON_ACTION_BLOCKED from a re-plan during combat; the red last 5 minutes of a timed quest
  (check 30); the setup's welcome page and all five steps, with the Travel page's reminder note (check 21).
* 0.4.5 (2026-11-22): the tester reports the TomTom arrow leads zone by zone in game (check 33).
* 0.4.6 (2026-11-22): the tester reports a full quest log sends the route to the area with the most turn-ins (check 34).
* 0.4.7 (2026-11-22): a Ragefire Chasm run in game (check 35): "In Ragefire Chasm" listed all five quests with their objective
  counts, the satchel turned in and Returning the Lost Satchel picked up inside, and every done quest with its turn-in NPC.
* 0.4.8 (2026-11-22): Investigate the Scourge of the Undercity (a Scourge Invasion quest, giver absent) was step 1 in the
  Undercity; after the fix the tester reports it is gone from the route.
* 0.4.9 (2026-11-22): the tester reports flight point and hearthstone errands stay the next step until done or skipped
  (check 36).
* 0.5.0 (2026-11-22): no in-game change for this client (it reports a 40-quest log); the fallback when a client reports
  no size is now 40 instead of 20, covered by test 17c.
* 0.5.1 (2026-11-22): the tester reports the speech-bubble icon puts the step's quest link in chat, and the link
  opens the quest when clicked (check 37).
* 0.5.2 (2026-11-23): play together, zone progress and sounds/flashes added (checks 38-40); covered offline by
  test_together and ui_smoke. Play together needs two players on 0.5.2 to confirm in game.
* 0.5.3 (2026-11-23): the tester asks for a shorter next-step frame (no distance, no reasons, for a player new to the
  game); covered offline by test_together and ui_smoke, check 41 not yet done in game.
* 0.5.4 (2026-11-23): the tester asks to keep the flight and hearthstone tips, in yellow, and reports the
  Serpentbloom turn-in (Apothecary Zamah) did not say to go to Thunder Bluff; now "Walk to <zone>." or the flight.
  Covered offline by test_hearth and ui_smoke, not yet seen in game.
* 0.5.5 (2026-11-23): zone totals counted quests this character can never do: quests only the other faction's
  NPCs give (no race mask in the data) and class quests marked only by their class QuestSort. Both are now "Not for
  this character" and left out of the totals. Covered offline by test_scenarios (07b), not yet seen in game.
* 0.5.6 (2026-11-24): the tester reports the next zone going back and forth between Undercity and Tirisfal Glades.
  Return to Podrig (10) and Sample for Helbrim (15), ready in the log with turn-ins in other zones, set the lowest
  level, so the zone route hid every quest above 10 + band while the next-zone suggestion (no band) still counted
  them. A quest in the log now sets the lowest level only when what is left of it is in the route's area (test 17d).
  The TomTom arrow now leads to the suggested next zone when the route is empty (ui_smoke). The tester reports both
  work in game.
* 0.6.1 (2026-11-24): the Wailing Caverns run skipped its chains. At level 23, on the run with Deviate Eradication
  in the log, the frame said "Run Wailing Caverns, Finish these inside first: Deviate Eradication", while the run's
  route still had Serpentbloom (Thunder Bluff), Trouble at the Docks (Ratchet) and Leaders of the Fang's chain from
  The Forgotten Pools. R.RunFirst waited only while the route's first step picked up one of the dungeon's own quests.
  Now it waits while the route still picks up any quest or works on a quest of a chain that leads to the dungeon's
  quests; "Finish these inside first" comes once only the dungeon's own quests are left outside (their work and
  turn-ins). The Unending Torment case of 0.5.8 is kept for that state (its test now builds a route of just the
  turn-in of A Frightened Request); with the Ruins of Lordaeron chain still to do, the route comes first. Tests:
  test_ui_smoke Wailing Caverns run (real data, failed without the fix) and the rewritten Unending Torment one.
  Seen working in game by the tester (2026-11-24).
  On a run, the dungeon's quests you can also do outside (Deviate Hides, Serpentbloom) are done inside first, as
  the tester asks: picked up as usual, but no outside work until you have been in the run's dungeon
  (Store.char.dungeonRunEntered, set when the game says you are in it, cleared when a run starts or stops). Until
  then they are listed with "Finish these inside first", and the Route view notes "done inside Wailing Caverns
  first; what is left after it is routed outside". Back outside with some still missing, their work is routed in
  the cave again. Without a run they are routed outside as in 0.6.0. Tests: test_dungeonrun DR8, test_ui_smoke
  Wailing Caverns run (failed without the hold). Seen working in game by the tester (2026-11-24).
  Dungeon runs gather first, as the tester asks: the dungeon's own quests get no work step while the route still
  picks up a quest or does a quest of a chain leading to one (ctx.runOwn, Planner Candidates); their turn-ins stay,
  and chain quests are worked as needed. Real data, level 23 in the Barrens: every pick-up (Deviate Hides, Leaders
  of the Fang's chain, Serpentbloom, Trouble at the Docks, Raptor Horns then Smart Drinks, Deviate Eradication) comes
  before the first work on Wailing Caverns' quests. With the log full the pick-ups wait for room and the work goes
  on. Test: test_dungeonrun DR9 (also checks the order without the rule). Seen working in game by the tester
  (2026-11-24).
  Dungeon quest lists checked against Wowhead's WoW Forever guide "Every Dungeon Quest" (2026-11-24, quest ids per
  dungeon, from Shadowfang Keep up). Most lists hold every quest it names, some a few more (chain starters and
  follow-ups). Missing and now added, as their work is inside (no place outside in the data): A Moon-Kissed Blade
  (Deadmines, the Horde paladin quest), Gnogaine (Gnomeregan; routed outside, its phials fill in Dun Morogh),
  Rituals of Power (SM Library), The Drowned City / Take Two With Water / Magics of the Drowned City, both Krol'dok
  Moulding quests and Eye of the Emberseer (UBRS). Not added: Chief Engineer Scooty and Somber News (chain steps the
  route already handles) and Key Ingredients (crafting materials, outside). Test: test_ui_smoke dungeon lists.
  Seen working in game by the tester (2026-11-24).
  Dungeon level ranges now follow Wowhead, as the tester chose: each dungeon's own WoW Forever guide, from its
  "Hard" level to its "Easy" level (the old table was close to Wowhead's dungeon level table, which runs higher).
  Level-60 dungeons have no "Easy" level and end at 60; Ragefire Chasm's Easy (19) is from "Every Dungeon Quest";
  Shaper's Terrace has no guide and keeps 58-60. A dungeon is offered from 2 levels below the top, so earlier than
  before: Razorfen Kraul at 32 (was 38), Razorfen Downs at 39 (was 48), Uldaman at 45 (was 50), Shadowfang Keep at
  26 (was 28). The lower `min` also lets dungeon quests show from the "Hard" level. Every dungeon in the quest lists
  has a range (checked). Seen working in game by the tester (2026-11-24).
* 0.6.2 (2026-11-24): before entering Wailing Caverns, "Run Wailing Caverns, Finish these inside first" listed only
  the dungeon's quests in the log, not Glowing Shard, which starts from an item dropped inside (the list shown inside
  the dungeon already had it). R.RunFirstItems now adds the dungeon's quests not in the log that you get in there: one
  that starts from an item found inside ("Starts from ...: dropped by ...", Use item once you have it) and one given
  inside (ui_smoke: the Wailing Caverns run; fails without the change). Seen working in game by the tester (2026-11-24).
* 0.6.3 (2026-11-24): dungeons offered by the quests your character has there, not by faction. The tester asks for
  the Hall of Thanes back for the Horde. Wowhead's quest pages: An Ancient Grudge is "Side: None", picked up inside
  from a Ghostly Attendant; Important Heirlooms is "Side: Alliance" (the guide's text says both; the data and the
  quest page say Alliance, kept). DUNGEON_LEVELS lost its faction tags; DungeonRun counts a quest with no giver in the
  data but open in every other way (given inside) as the dungeon's. Same top level: more of your quests first, so a
  level-18 orc gets Ragefire Chasm (6) before the Hall of Thanes (1). A run with nothing in the log and nothing left
  outside lists what you get inside ("An Ancient Grudge - pick it up in here"). Tests: dungeonrun DR2, ui_smoke (the
  dungeon run offer; each fails without its change). Seen working in game by the tester (2026-11-24).
* 0.6.4 (2026-11-24): A Moon-Kissed Blade on the Deadmines run. The tester, an Undead paladin with the lumber
  already looted, saw "Run The Deadmines, Finish these inside first: A Moon-Kissed Blade" with all four objectives,
  while only the Whitestone Oak Lumber comes from the Deadmines. From the comments on Wowhead's quest page: the
  Enchanted Silver Ingot lies on the table next to Arugal in Shadowfang Keep; the Purified Kor Gem is the reward of
  Seeking the Kor Gem (Zoram Strand, Ashenvale). New DUNGEON_PARTS (Data/Dungeons.lua) says which item comes from
  where; the quest is now also listed in Shadowfang Keep (its home stays the Deadmines: the first listing wins). A run
  lists only its dungeon's objectives, plus "Elsewhere: Enchanted Silver Ingot in Shadowfang Keep, Purified Kor Gem
  from Seeking the Kor Gem"; once its part in there is done the quest is no longer the run's (not "finish these
  inside first", not counted for the offer, and a run with nothing else left ends). Test: ui_smoke "A Moon-Kissed
  Blade..." (an Undead paladin; fails without each change). Then the run said "1 quests to do inside" with nothing to
  do: Old Fire-Eye (95140), the end of the blade's chain, was in the Deadmines list (from OneForAll), but it is an
  elite worgen near the gates of Gilneas in Silverpine Forest (Wowhead's quest page; the guide lists it in no
  dungeon). Taken out; with the lumber done the Deadmines run now ends by itself (same test). The other quests in
  the lists that Wowhead's guide does not name were probed for objectives placed outdoors in the data: none other is
  outdoors only (WoW Forever's own Razorfen Downs and Blackmaw Hold quests put their interiors on outdoor maps; the
  classic ones are drops from many zones or items found outside). Seen working in game by the tester (2026-11-24): the run ended and the route moved on.
* 0.6.5 (2026-11-24): items a quest needs you to get first. The tester, on Traditions of the Bluff (97485, Thunder
  Bluff), saw only "Use Incense Burner": nothing said to buy the Bundle of Herbs (Nida Winterhoof), Bundle of Dried
  Cedar Twigs (Nata Dawnstrider), Sinew Thread (Mahu) and Ceremonial Flint and Tinder (Naal Mistrunner), and combine
  them into Prepared Incense. QuestieDB lists the four as the quest's required source items, each with its vendor; the
  guide read that field but never used it. Now each such item with a place in the data is an objective of its own
  ("buy Bundle of Herbs from Nida Winterhoof"), done once it is in your bags, once what it is made into is (Prepared
  Incense), or once the quest's other objectives are done. The rest of the quest waits until they are all got. An item
  objective nothing gives (Prepared Incense) is made from them: the burner step says "use Prepared Incense at
  Incense Burner", the next-step frame adds "Combine the items you bought into Prepared Incense first (in your
  bags)." until it is in your bags, and the Use item button then gets it. The same applies to 132 such items in
  other quests (Pamela's Doll's parts, cage keys such as The Rescue's, the Samophlange Manual's pages); not checked
  in game one by one. Tests: itemstart I9 (the buy before a nearer burner; fails without the wait or the bag check),
  realdata "Traditions of the Bluff..." and ui_smoke "Traditions of the Bluff (97485)..." (real data). Seen working in game by the tester (2026-11-24).
* 0.6.6 (2026-11-24): the vendor window glows the items to get first too. The tester, at Nata Dawnstrider with
  Traditions of the Bluff, saw the Bundle of Dried Cedar Twigs without a glow: the glow only knew a quest's item
  objectives. Now an item a quest in the log needs first (0.6.5) glows and is in the "Buy here:" chat line while it is
  not in your bags, nor what it is made into (Prepared Incense). Bought with the window open, its glow goes off at
  once (a bag update re-checks; before, only reopening the window did). Test: ui_smoke "Traditions of the Bluff
  (97485)..." (the twigs glow at a mock Nata, the herbs in the bags are not wanted, the glow goes off after buying;
  fails without each change). Seen working in game by the tester (2026-11-24).
* 0.6.7 (2026-11-25): items used on a creature. The tester, on Kyle's Gone Missing! (99411, Mulgore), saw "Kill
  Kyle the Frenzied" while the quest log says "Kyle Fed": the quest is to feed him Tender Strider Meat (dropped by
  plainstriders; the data's item to get first, 0.6.5). A creature objective of a quest with an item to use (the one
  the giver hands you, else the one item to get first) whose creature the data marks not hostile to either faction
  is now "use <item> on <creature>" ("Use Tender Strider Meat on Kyle the Frenzied"), and the Use item button gets
  the item while it is in your bags. Elites and summoned creatures stay kills (Dawn's Gambit: Vectus; The Binding:
  the Voidwalker you summon and fight). This changes 18 quests in the data, listed and read through: Lazy Peons
  (Foreman's Blackjack on Lazy Peon), Taming the Beast, Curing the Sick, Deeprun Rat Roundup, Empty Stables, All
  Along the Watchtowers and others. At the tester's request, the Use item button also comes up on a work step for
  the item the quest giver hands you, while it is in your bags and the game says it has a use (GetItemSpell; a
  letter gets none). Tests: ui_smoke "Kyle's Gone Missing! (99411)..." (meat first, then use it on Kyle, the button)
  and "Lazy Peons (5441) and Hidden Enemies (5727)..." (fail without each change). Released before an in-game check, at the tester's request (they update through CurseForge on another computer). Seen working in game by the tester after the release (2026-11-25).
* 0.6.8 (2026-11-25): the route's quests in the quest giver window. At the tester's request, when you talk to a
  quest giver, the quests the route picks up or turns in get a gold highlight on their line, in the gossip window
  (matched by quest id) and in the older quest greeting window (matched by name). Quests the route leaves out and
  dialogue options stay plain; it never picks an option. Test: ui_smoke "quest giver window...". Released before an
  in-game check, at the tester's request (they update through CurseForge on another computer). Seen working in game
  by the tester after the release (2026-11-25), who asked that only the current step's quest be highlighted (0.6.9).
* 0.6.9 (2026-11-25): the quest giver window highlights only the current step's quest (a pick-up or turn-in), not
  every quest the route has at that giver, as the tester asked. The highlight follows the route when it moves on
  with the window still open. Test: ui_smoke "quest giver window..." (a later step's quest stays plain). Released
  before an in-game check, at the tester's request. Seen working in game by the tester after the release (2026-11-25).
* 0.7.0 (2026-11-26): auto accept and turn in, a setting (Settings view, off by default), at the tester's request.
  At a quest giver it turns in the quests in your log that are ready there, then picks up the quests a pick-up step
  of the route has there (other quests the giver offers are left alone), accepts a quest whose details window opens
  (not one ignored in the guide), completes the turn-in and takes the reward when there is none or one. With a choice
  of rewards it stops and says to choose. Shift held while talking to the giver: all by hand. Works in the gossip
  window (by quest id) and the older greeting window (by line). Test: ui_smoke "auto accept and turn in...". Seen
  working in game by the tester (2026-11-25).
* 0.7.0 (2026-11-26): items that run out. The tester, on The Demon Seed (924), has the Flawed Power Stone
  ("Duration: 30 min" in its tooltip) and asks that such quests go first like timed ones. A quest in the log (not
  complete) whose item to get first, item handed over or item to collect is in your bags with a duration in its
  tooltip now counts as timed: its work and turn-in come first, wherever they are, the next-step frame shows
  "Flawed Power Stone runs out: 29:12 left", and the reason says so. The duration is read from the bag item's tooltip
  (C_TooltipInfo, else a hidden tooltip) after the bags or the log change. Also: a timed quest's work now goes before a
  pinned errand (a flight point not discovered yet), which used to come first even with a clock running. Test:
  ui_smoke "The Demon Seed (924)..." (fails without either change). Seen working in game by the tester
  (2026-11-25).
* 0.7.1 (2026-11-26): auto accept leaves escort and timed quests to you, at the tester's request. Their details
  window stays open and a chat line says to accept it yourself when ready (a timed quest's clock starts then). Escort
  and timed per the data (the party-accept flag; the guide's quest timers). Test: ui_smoke "auto accept and turn
  in..." (The Defias Brotherhood, 155; A Meal Served Cold, 212). Seen working in game by the tester
  (2026-11-26).
* 0.7.2 (2026-11-27): the Route view has a "Dungeon coming up next" section, after "Dungeons you will soon outlevel": the
  dungeon (or dungeons opening at the same level) with the lowest level range that is not offered yet, has quests
  for this character (now or at a later level) and was not declined. The row gives the range and how many levels
  away it is; clicking routes it when some of its quests are open now. Only with dungeon quests on and no run going.
  Test: ui_smoke "route view: the dungeon coming up next..." (level 18 orc: Ruins of Lordaeron and Wailing Caverns,
  not The Deadmines; fails without the section). Seen working in game by the tester (2026-11-27).
* 0.7.3 (2026-11-27): In Search of Thaelrid (1198) is no longer routed for the Horde. The tester, a level 29 Undead
  Paladin, was sent to Darnassus for it. QuestieDB's Forever record has no race mask and its giver is marked friendly
  to both factions; the rest of the chain (1199, 1200) is Alliance only. A Forever correction
  (Data/ForeverOverrides.lua) gives it the chain's mask. A scan of the data found no other quest given only in a
  capital city with no race mask and a giver friendly to both factions. Test: ui_smoke "In Search of Thaelrid
  (1198)..." (fails without the correction). Seen working in game by the tester (2026-11-27).
* 0.7.4 (2026-11-27): Skyborne characters get their own race's quests. The game reports the Skyborne as race ids 95 (High
  Order) and 96 (Windshaper), but the race masks use bits 33 and 34 for them (QuestieDB's raceMaskById); the guide
  read id 95 as bit 95, so every Skyborne-only quest counted as "not for this character". The tester's level 2 High
  Order Skyborne hunter was offered Reading the Leylines (92597) by Falorne Fallwind, and the guide did not have it.
  Eligibility.RaceBit maps the ids. Test: ui_smoke "Skyborne: race ids 95/96..." (fails without the mapping). Seen
  working in game by the tester (2026-11-27).
* 0.7.5 (2026-11-27): The Ancient Hilt (93161, Zephras Isle) waits for the Night Watchman's Torch. It is the first step
  of a secret chain: the hilt at the Ruins of Ban'aethal only shows with the torch from Duskwood out (Icy Veins,
  2026-11-11). The data has no field for that, so the quest looked like a level 1 quest and the tester's level 2
  High Order Skyborne hunter was sent to it first, next to a far stronger guard. New: NEEDS_CARRIED in
  Data/ForeverOverrides.lua (quest -> item that must be in your bags); until the item is there the quest is "Needs:
  carry Night Watchman's Torch" and stays out of the route, and a bag update that brings the item evaluates again.
  Eluvi'ana (97029) follows it as before. Test: ui_smoke "The Ancient Hilt (93161)..." (fails without the entry).
  Seen working in game by the tester (2026-11-27).
* 0.7.5 (2026-11-27): an escort you have taken comes first. The tester's level 18 paladin took Protect Kaya (6523,
  Stonetalon) and the next-step frame moved on to "Pick up Blood Feeders from Xen'Zilla" while Kaya walked: the
  escort's work step was scored like any other, so a nearer pick-up won. An escort in the log (Model:IsEscort), not
  complete and not failed, now gets the timed quests' bonus and is not put behind a pinned errand or a pick-up on
  the way; the step says "escort under way: stay with them until the end, or the quest fails", and the target line
  is the log's own text ("Kaya Escorted to Camp Aparaje", not "Explore ..."). A failed escort no longer leads. Test:
  ui_smoke "an escort you have taken (Protect Kaya, 6523)..." (fails without the bonus, and without the failed
  check). Seen working in game by the tester (2026-11-27).
* 0.8.0 (2026-11-27): the field journal look, at the tester's request ("modern but very unique", direction C of three
  mock-ups). Widgets.THEME is now ink green pages, cream text, sage notes and terracotta accents (buttons' text, the
  margin rule, switches); titles and the step in Friz Quadrata, notes in Arial Narrow (W.FONT_HEAD / W.FONT_NOTE, both
  stock client fonts); dashed rules (W.Dashes) instead of solid lines. The next-step frame has a terracotta margin
  rule, the step in the heading font, a dashed rule, the notes, and the zone's progress as a tilted passport stamp in
  its top-right corner ("12/31 / STONETALON", green "DONE" once the zone is done; the tooltip has "Stonetalon
  Mountains: 12/31 quests done"), which replaces the progress line in the notes. The frame is 360 to 560 wide (was 320
  to 520) to leave room for the stamp. Finishing a zone presses a big "COMPLETE" stamp with the zone's name in the
  middle of the screen (pressed in, held 3 s, faded), instead of the raid-warning text. The main window's header,
  section headings and quest details, the setup pages, the dungeon offer and the trainer reminder use the journal
  fonts. New texture: Media/stamp.tga, drawn by tools/make_journal_media.py. Tests: ui_smoke "cues..." (the stamp in
  the corner and the zone stamp) and "next-step frame: wide enough..." (360 to 560). The tester's first look
  (2026-11-27) found: list rows reused after a section heading kept the heading font (rows now set their own font
  back), the stamp cut "STONETALON" short (stamp 64 px, smaller name, names up to 10 letters), objectives rows in
  the old sky blue (now cream), and a dashed rule under an empty note. Fixed. The big zone stamp's text ran past
  the ring and the zone name was cut ("STONETAL..."): each line now shrinks to fit inside the ring (W.FitText), a
  long name wraps onto two lines, the quests done and the day sit inside the ring, and a dark disc
  (Media/stamp_disc.tga) lies under the stamp so it reads over any ground. The trainer reminder was seen working in
  the new fonts (2026-11-27). Seen working in game by the tester (2026-11-27): the next-step frame, the main
  window, the trainer reminder and the zone stamp. The corner stamp still cut "STONETALON" short: its zone line may
  now run to the inner ring and down to 7 px (not seen in game). The gallery shots were taken with a temporary
  /bbqshots helper (samples of a timed quest, an escort, a dungeon run and the dungeon offer), removed before release.
* 0.8.1 (2026-11-28): a count on objectives the log words differently. The tester's New Life (Stonetalon) showed "Use
  Enchanted Gaea Seeds at Gaea Dirt Mound" with no count while the log said "4/10 Gaea seed planted": the count
  is matched by name, and neither the mound nor the seeds appear in the log's line. When neither name matches, a
  quest with one objective in the data and one line in the log now takes that line's count
  (Progress:OnlyCount). With more lines nothing is guessed. Test: counts "C10 one objective worded differently..."
  (fails without it). Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): the quest's own giver as its objective is not killed. Gerenzo's Orders (1090, Stonetalon) said
  "Kill Piznik 0/1": QuestieDB lists the giver, Piznik, as its creature objective with no verb, so it read as a
  kill, while the log says "Keep Piznik safe while he mines the mysterious ore". 37 quests have their own giver as
  the creature objective; nearly none are kills (waits, duels, emotes, "listen to", defending). Such an objective now
  has the verb "giver" (Objectives.lua) and reads as the log's own line without its count (Progress:LineText), else
  the giver's name alone, never "kill". Gerenzo's Orders and What Is Going On? (3982, defend Gor'shak) are added to
  Model.ESCORT_IDS, so they come first while under way, like an escort. Test: counts "C11 the quest's own giver...".
  Seen working in game by the tester (2026-11-28).
  Also: Questie and QuestieDB were updated in the game folder (2026-11-28) and QuestieDB now files Your Reward has
  Arrived! (60860) under a world event, so ui_smoke "report a problem" accepts "Its world event is not running now"
  as well as "Not offered in this game" (it failed on the last commit too).
* 0.8.1 (2026-11-28): a quest's reward from an NPC is not bought. The Warsong Reports (6543, Ashenvale) said "buy Warsong
  Scout Update from Warsong Scout": QuestieDB lists the scout as its vendor, but the update is the reward of the
  scout's own quest (Warsong Scout Update, 6547), for a Warsong Report, which comes out of the Bundle of Reports
  that Kadrak gives with 6543 (it must be opened first; the scout's Continue stays grey without a report). An item
  objective that is the reward of a quest ending at its "vendor" now has rewardQuest (Objectives.ItemSource) and
  reads "get Warsong Scout Update from Warsong Scout (hand in Warsong Report, from your Bundle of Reports)".
  Test: counts "C12 the reward of an NPC's own quest...". Seen working in game by the tester (2026-11-28).
  Then the tester asked for a Use item button for the bundle: the item a quest gives you now gets the button also
  when the step's items come out of it (Objectives.ComesOutOf; a bundle you open has no "Use:" spell, which the
  button needed until now), while it is in your bags, so it goes once opened. Test: ui_smoke "The Warsong Reports
  (6543): the Bundle of Reports gets the Use item button...". Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): a trade for an item you do not have is not a trip. Warsong Supplies (6571, Ashenvale) said "collect
  Warsong Saw Blades" at Pixel, with no Deadly Blunderbuss in the tester's bags: QuestieDB lists Pixel as dropping
  the blades, but they are the reward of her repeatable quest Warsong Saw Blades (6581), for a Deadly Blunderbuss (an
  Engineering item; the data has no place for it). The reward-of-an-NPC's-quest check (rewardQuest) now also takes a
  "dropper" that ends that quest, so it reads "get Warsong Saw Blades from Pixel (hand in Deadly Blunderbuss)". While
  you do not carry an item it asks for that the data cannot place (Objectives.Placeable), it gets no trip
  (Sim:MissingHandIn), the route note says what is missing, and the quest's work steps add "Pixel trades Warsong Saw
  Blades for a Deadly Blunderbuss, which you do not have."; with one in your bags it is routed again. The trade is
  an objective of the quest you have, so the repeatable-quests setting does not hide it (the tester says a
  repeatable quest needed for a non-repeatable one is fine to route). Tests: realdata "Warsong Supplies (6571)...",
  ui_smoke "Warsong Supplies (6571)...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): a note on quests that flag you for PvP. The tester asks for one on quests like The Final Message to
  the Wildhammer (7843: the well in the middle of Aerie Peak, an Alliance town) and Digging for Answers (94727,
  Riverglades: a Twilight's Hammer miner in Sunnyglade). The data cannot tell: its objective is Clubtoe, a
  Horde NPC, and a kill target friendly to the other faction may or may not be PvP-flagged (254 kill objectives on
  one-faction NPCs, many not flagged, like the Kul Tiras marines in Durotar), so it is a list, Model.PVP_FLAG_IDS.
  At the tester's pointer to Wowhead's database filters it was filled from Wowhead's WoW Forever quests of type PvP
  (171, 2026-11-28; the "Keeps you PvP flagged" filter matches none there): the 124 that are battleground quests
  here (Model:Special "pvp") are left as they are, 2 are not in QuestieDB, and the other 45 are on the list (the
  Wildhammer messages, The Last Barov, Arena Master, Brawl at the Maul, Silithus and Eastern Plaguelands world PvP,
  Darkspear Islands, For Great Honor, Concerted Efforts, Midsummer and Hallow's End raids), with Digging for
  Answers, which Wowhead does not mark. They keep their own kind: the PvP setting is for battleground quests only
  (the tester). Such a quest's pickup and work steps get a red "PvP: this
  quest flags you for PvP." in the next-step frame and the route tooltip, "(PvP)" in the route list, the line in its
  quest details, and auto accept leaves it to you like an escort. Test: ui_smoke "Digging for Answers (94727)...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): a note on Dwarven Digging (746, Mulgore), at the tester's request: "Use the Prospector's Picks at
  the forge to smash them into Broken Tools." on its work steps. The data has the picks and the Broken Tools but not
  that the tools are made at the forge. Hand-written quest tips are a new table, Model.QUEST_TIPS (quest id -> text),
  added to a work step's tips by Sim:Tips. Test: realdata "Dwarven Digging (746)...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): library books for the Alliance. Only the Horde side was set up: QuestieDB lists Owen Thadd
  (Undercity) as the giver and taker of every library book quest and of Friend of the Library / Greater Friend of
  the Library, though the quests are open to both factions. The tester: Alliance players bring the books to Garion
  Wendell in the Mage Tower of Stormwind (about 49.0, 86.4), who offers a turn-in quest for each book carried, with
  the same milestone rewards (10, 20, 25 books). Model.TWIN_NPCS pairs Owen Thadd with Garion Wendell (211033, in
  the data at Stormwind 48.9, 86.5); Model:StartPoints / EndPoints add the twin and keep only your faction's
  librarian (Model.faction, set by the runtime and the planner), and Eligibility's "givers only the other faction
  can talk to" check counts the twin (it had ruled Friend of the Library out for the Alliance). Tests: realdata
  "library books: the Alliance brings them to Garion Wendell...", "library books, Alliance route...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): a Use item button for The Sacred Flame (1195). Its work step ("collect Filled Etched Phial" at
  the flame) had none: the Etched Phial is an item the quest has you get first (an objective with source), not an
  item the quest gives you, which is all the button looked at. Now such an item gets the button too, while it is in
  your bags and the game says it has a "Use:" effect. Test: ui_smoke "The Sacred Flame (1195)...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): A Ludite's Guide to Caring for Your Demonic Pet (79953) sent a level 33 Undead to Owen Thadd, who
  did not offer it (problem report, 2026-11-28). It is a library book like the others, but QuestieDB lists no drop
  for its item (215824), so the guide did not see it as one and routed a plain pickup. Now an objective item with no
  source at all lies at the quest's start object: get the Book in the Swamp of Sorrows (61.5, 22.5) first, then bring
  it to the librarian. Only this quest changes. Test: realdata "library book with no listed drop...".
  Seen working in game by the tester (2026-11-28).
* 0.8.1 (2026-11-28): Valuable Vantages (98095, Hillsbrad) read "Kill Credit" (problem report, 2026-11-28): you place
  Apothecary Vials on three peaks. Its objectives in the data are hidden kill-credit markers named "Credit". Such a
  marker ("Credit", or "... Kill Credit ...") of a quest that gives you an item now reads "use <item> at the marked
  spot". Same for Eyes of the Sentinels (98067) and Destruction in Deadmines (92753). Test: realdata "Valuable
  Vantages (98095)...".
  Then: the step did not move on after the southern vial (tester, 2026-11-28). The log names the peaks ("Western
  vial placed", "Northern ...", "Southern ..."), not "Credit", so no line matched. A marker now goes by its line's
  position (the log lists them in the data's order: seen in game, west, north, south), with its count, and the step
  shows the log's words: "use Apothecary Vials (Northern vial placed)".
  Seen working in game by the tester (2026-11-28).
* 0.8.2 (2026-11-29): the bank counts. A library book left in the bank sent the tester to collect it again (2026-11-28).
  The route now counts an item in your bank as one you have (the game's item count with the bank), so it is not
  collected again. When a step needs an item that is in your bank and not your bags (a book to bring, a
  quest-starting item, an item to hand in, use or collect), the next-step frame says in orange "In your bank:
  <item>. Take it out first." The line goes once the item is in your bags. Assumes the client counts the bank away
  from the bank (not yet seen in game). Items that make a quest show at all (NEEDS_CARRIED) still count your bags
  only. Test: ui_smoke "a library book in the bank...".
  Seen working in game by the tester (2026-11-28).
* 0.8.2 (2026-11-29): the Pendant of Myzrael (4614), which starts Crystal in the Mountains (635, Arathi Highlands), is
  too rare a drop for a step of its own (the tester, 2026-11-29). A quest-starting item listed as rare
  (Model.RARE_STARTERS) gets a "get it" step only when the route has nothing else to do, and not even then while
  another zone has quests (the next-step frame suggests that zone instead). With the pendant in your bags, the quest
  is started as usual. Tests: itemstart I12, realdata "Crystal in the Mountains (635)...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): Strahnbrad Mystery (95534) sent a level 35 Undead to 58.1, 67.3 in Alterac Mountains for the Singed
  Note (problem report, 2026-11-29): QuestieDB lists one Syndicate Wizard there, and the tester saw none. Strahnbrad
  (about 60-63, 40-46) has some twenty Syndicate Wizards and Argus Shadow Mages. A quest-starting drop is now farmed
  only where at least 3 of its creatures stand within 120 yards of each other, when there is such a camp; lone
  spawns are left out. Test: realdata "Strahnbrad Mystery (95534)...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): a tip on Strahnbrad Mystery's work step (kill Ancient Fire Elemental), at the tester's request: "Use
  dynamite or an AoE fire spell for the Ancient Fire Elemental." Test: realdata "Strahnbrad Mystery (95534): its
  work step says...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): the Ignore button did nothing on a quest already in your log (tester, 2026-11-29: Strahnbrad
  Mystery's work step stayed). Ignoring only took quests off the route before you accepted them. Now an ignored
  quest in your log is neither worked nor turned in; it still counts toward a full log, and Restore in the quest
  window's Ignored view brings it back. Test: realdata "Ignore on a quest in your log...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): world events first (the tester, 2026-11-29: do them before the event is over, like the Darkmoon
  Faire). With Seasonal / Events on, a running event's quests you can do come before everything except timed
  quests and escorts (why: "a world event's quest: done first while the event is up"), and the maps where they are
  picked up and turned in join the route from anywhere (their objectives stay in your usual area: the Faire's
  turn-in items drop in many zones). "Able to do" is the usual check: the Faire's quests are level 55-60 in the
  data, so a level 35 is not sent to them. Tests: hidden H5, ui_smoke "a running world event's quests...".
* 0.8.3 (2026-11-29): Among the Faithful (92528, Shen'dar Highlands) read "Kill Wardrobe" (tester, 2026-11-29: you hide
  behind it). Its objective in the data is a level-1 creature friendly to both factions, with no item to use, so
  nothing in the data says what to do. A hand-kept list of such creatures (Model.CREATURE_VERBS) now gives the
  words: "hide behind Wardrobe". Test: realdata "Among the Faithful (92528)...".
  Seen working in game by the tester (2026-11-29).
  Then The Western Watch (93926): "Kill Peacekeeper Vaaniel" now reads "talk to or inspect Peacekeeper Vaaniel".
  Then Blood Tithe (92679): "talk to Aamelia Windfield" and "listen to Alvarion Windfield" (the quest text: "Listen
  to what Alvarion Windfield has to say and find Aamelia Windfield").
  Blood Tithe seen working in game by the tester (2026-11-29).
  Then The Wounds of Betrayal (94489): its seven Injured Druids (Naaleos and Telenos Leafwhisper, Nayeela Snarlfang,
  Neyasteel Mossmender, Bryaes Galechaser, Mithraless Sterngale, Baeo Sharpstrike) read "heal <name>", not "kill".
  The log counts them together ("Injured Druids healed: 0/7"), so each stays listed until the quest is done.
* 0.8.3 (2026-11-29): a check of every quest's wording (tester, 2026-11-29: "the guide says kill on this quest"). A
  creature objective now takes its verb from the quest text when the text says what to do with that creature by
  name: "Speak with" / "Talk to" / "Report to" read "talk to"; also listen to, inspect, heal, free, rescue,
  resurrect, find, capture, subdue, comfort, feed, question, and "apply ... to" reads "use it on". The verb must sit
  within four words of the creature's name, and "find", "help", "meet", "visit", "protect" and "question" only count
  for friendly creatures. Text that also says kill, slay, destroy (and the like) keeps "kill" unless the creature is
  friendly to both factions, so "Find Thule and destroy him" still reads kill. About 170 objectives change: the
  Camping 101 trainers, the mount quests ("inspect Gray Ram", "inspect Stormy Galestrider"), Gol'dir (free), The
  Binding (subdue), Bark Bite (use it on Fraxinus). A few older quests whose text does not name the creature got
  hand-kept words: Tooga's Quest "bring Tooga to Torta", Kodo Roundup "use the Kombobulator on", Gyromast's
  Revenge "lead back", A Taste of Flame "show the Molt to", Writ of Safe Passage "give the Writ to", Get the Scoop
  "talk to". Test: realdata "quest text wording...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): Desperate Times (92640, Zephras): talked to Elaadrin Evengale, the step stayed (problem report
  2026-11-29). "Recruit the Windshapers" is one log line for two NPCs, Ayessa Dawnsinger and Elaadrin Evengale (both,
  whatever your faction, as the tester has it), and it names neither, so the guide could not tell either was done.
  Now an NPC to talk to whose name is on no log line goes with the one line no objective names (finished: all of
  them done), and opening an NPC's dialogue while such an objective is open notes that NPC as done for the quest
  (kept per character until the quest is turned in or abandoned), so the step moves on to the other one. Test:
  ui_smoke "Desperate Times (92640)...". Not seen in game.
  Then (tester, 2026-11-29): Elaadrin's dialogue ("Zephras Isle is in need of the High Order!") was not picked and
  the step stayed. The guide knew the NPC only by the data's creature id; the likely cause (a guess, not seen) is a
  copy of Elaadrin in the sanctum under another id. A talk objective's NPC is now also known by the name the game
  shows, for picking the dialogue option and for noting the talk.
  Seen working in game by the tester (2026-11-29).
  Then (tester, 2026-11-29): Ayessa Dawnsinger's option was not picked. Her talk was noted as the window opened,
  before the option was looked for, so she already counted as done. The option is picked first now, then the talk
  noted. Test: ui_smoke "Desperate Times (92640)..." (Ayessa's window).
  Then (tester, 2026-11-29): her option was picked, "Recruit the Windshapers" went 1/1, and the log showed a third
  line, "Recruit the High Order: 0/1": each Windshaper has a line of its own, and Elaadrin's had never counted (his
  window was opened, nothing picked, yet the guide had noted him). Now: a hand-kept list (Model.OBJECTIVE_LINES)
  gives the words of an NPC's log line when the line does not name it (Ayessa "Windshapers", Elaadrin "High
  Order"), and a talk is noted only when a dialogue option is picked (by you or by auto quest), not when the window
  opens. The step should go back to Elaadrin, and his option be picked. Test: ui_smoke "Desperate Times (92640)...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): Confront Lorthuna (92646, Zephras) was not auto accepted from the wounded Valennia Stormfist, and the
  guide said nothing was left on the isle (tester, 2026-11-29). QuestieDB's Forever data gives it the Tauren-only
  race mask (32), so an Undead was "not for this character". The Grand Skyseer (92700, the one the tester had to
  take by hand earlier) has the same mask. Both now take the mask of the isle's other Horde quests
  (ForeverOverrides; the Alliance twin of Confront Lorthuna, 93835, keeps its own). Test: realdata "Confront
  Lorthuna (92646)...".
  Seen working in game by the tester (2026-11-29): the guide took the tester to Valennia and the quest was taken.
  Then its step read "Explore Confront Lorthuna 0/1" (tester, 2026-11-29): the data names its place to reach after
  the quest. Then "Confront Lorthuna 0/1": the game's log line is named after the quest as well. A place to reach
  now reads as the log's own line when it says more than the quest's name, else the start of the quest's objective
  text ("Take the portal to the Rohashi Spires overhead"), else "go to the marked spot". Test: realdata "Confront
  Lorthuna (92646): its place to reach...".
  Seen working in game by the tester (2026-11-29).
  Then (tester, 2026-11-29): after the portal the step stayed at 0/1, and so did the game's log: the credit comes at
  the top, joining Elaadrin and Ayessa, who were there. Confront Lorthuna (92646 and its Alliance twin 93835) now
  reads "take the portal up to the Rohashi Spires, then join Elaadrin and Ayessa" (Model.EXPLORE_WORDS).
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): A Last Request (Zephras, level 8): the Bloody Note and Raani's Lucky Feather stayed on the step once
  done (tester, 2026-11-29). The log words them "Collect and read the note" and "Raani's Favorite Feather", so no
  line held the name. When no line does, the objective now goes with the one line sharing the most of its words
  (4 letters or more; a tie matches nothing). Test: realdata "A Last Request: log lines worded differently...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): auto accept missed Unnerving Silence and The Grand Skyseer (tester, 2026-11-29). Both are follow-ups
  the giver offers the moment you turn in the quest before (The Fate of the Den, To Valanaar), and the accept
  pressed right then did not take. Now it is pressed again 0.3 and 1 second later, while that quest's window is
  still open and the quest is not in your log. The cause is a guess from the pattern, not seen: check that such a
  follow-up is taken now. Test: ui_smoke "auto accept: a follow-up offered at a turn-in...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): auto accept left Aid For The Refugees and The Fate of a Loved One at Ealaane Nimbuswalker (tester,
  2026-11-29). It picked only quests in the route's pick-up steps, and the route stops at about 30 steps. It now
  picks any quest the guide would do (available: your settings, level and prerequisites allow it), and a quest that
  closes another branch (Unnerving Silence / A Sacrifice in Vain) only when the route has it. Settings text and
  README say so. Test: ui_smoke "auto accept: picks any quest the guide would do...".
  Seen working in game by the tester (2026-11-29).
* 0.8.3 (2026-11-29): the Strange Hermit (Shadowgale Forest): The Forest's Bounty and Free the Hollows were not picked up,
  and The Strange Hermit's dialogue was left to the tester (2026-11-29).
  1. The two need The Strange Hermit, and he offers them as you turn it in, before the guide has looked again: they
     still waited on it. A quest the giver offers that the guide holds back only for a prerequisite is now picked
     (the giver offering it says it is met), if it is not above the levels you take quests at.
  2. Auto accept picks a dialogue option when a quest in your log has an open "talk to" objective for that NPC: the
     option the game marks as the quest's, else the only one. Several options and none marked: left to you.
     README says so.
  Tests: ui_smoke "auto accept: picks any quest..." (follow-up part), "auto accept: the dialogue option...".
  Seen working in game by the tester (2026-11-29).
  Then The Fate of a Loved One (94897): Resaan's Heirloom comes from Resaan Nimbuswalker's dialogue ("Retrieve the
  heirloom."), which was left to the tester. The data lists him, a friendly NPC, as dropping it. An open item
  objective a friendly NPC "drops" now counts like a talk objective for him: his option is picked.
  Seen working in game by the tester (2026-11-29).
* 0.8.4 (2026-11-29): an auction house note (tester, 2026-11-29: Nogg's Ring Redo, 2950, "the objectives for this quest can
  be bought on the auction house", then for every quest). An objectives step names each item its quests ask for that
  can be sold: "Can be bought on the auction house: <item>." Whether it can be sold comes from the client's item info
  (GetItemInfo: bind type none, on equip or on use, and not item class 12, Quest); an item the client has not loaded
  yet is asked for and the step is redrawn on GET_ITEM_INFO_RECEIVED. Not checked against the real auction house:
  an item that can be sold may have no listings. README and CurseForge description say so.
  Test: ui_smoke "Nogg's Ring Redo (2950): a work step names its items...".
  Seen working in game by the tester (2026-11-29).
* 0.8.7 (2026-11-30): the problem report says why the step was picked and what the route thinks is lowest (tester,
  2026-11-29: Strict lower level first sent a level 36 to Tiger Mastery, level 31, with Shredding Machines, level 23,
  in the log; not reproduced offline from the saved route and log, and gone after a game restart). New lines: "Why:"
  (the step's reasons) and "Route: preset, scope, lowest open level (the quest that sets it, its state); step 1".
  Each step keeps the lowest open level when it was picked and its quest (step.lowest, step.lowestId).
* 0.8.7 (2026-11-30): on a flight path the step stays until you land (tester, 2026-11-29). While UnitOnTaxi("player"), the
  position watcher does not re-plan, and neither do updates the game asked for (R.HELD_IN_FLIGHT: zone, quest log,
  bags, events); R.afterFlight remembers them, and on landing (PLAYER_CONTROL_GAINED, or the position watcher once
  you are off the taxi) one re-plan runs. What you do in flight (Skip, Ignore, a setting, the target zone) re-plans at
  once. Not checked: whether PLAYER_CONTROL_GAINED fires on landing in WoW Forever (the position watcher, every 2 s,
  covers it if not).
  Test: ui_smoke "on a flight path the step stays until you land...".
  Seen working in game by the tester (2026-11-29).
* 0.9.8 (2026-12-04): the Ignored page lists the quest items you kept instead of throwing away (the user, 2026-12-04: "add
  a reset button for ignored item throwaways to the ignored panel"): under "Quest items you kept", each by name (or
  "item N" while the client does not know it), a click suggests it again; "Suggest every kept item again" resets them
  all, like /bbq junk reset. Below it, "Quests you kept from abandoning" does the same for the low quests you kept
  when the Leveling (beta) route asked to abandon them ("Ask about every kept quest again", like /bbq abandon reset).
  Tests: ui_smoke "ignored page: quest items you kept...", "ignored page: low quests you kept from abandoning...".
  Seen working in game by the tester (2026-12-04).
* 0.9.8 (2026-12-04): evaluations after events are spread over frames (tester, 2026-12-04, /bbq perf: "bags: read log 0,
  evaluate 556, route 409 over 72 frames"). The 556 ms was the first evaluation after logging in: a bag update at
  login names it "bags", and the first one builds the quest records (offline: 653 ms cold, about 40 ms after; 74 ms
  in game). An update from an event that must evaluate (the first one, a quest accepted or turned in, a level, a bag
  item that makes a quest show, ...) now runs in the re-plan's background job: the evaluation pauses every 4 ms, the
  old one stays in use until the new one is done, then the route follows in the same job. A newer update replaces
  the job and evaluates again. Slash commands and settings still evaluate at once. /bbq perf shows "evaluate N over M
  frames".
  Test: ui_smoke "an event's evaluation runs in slices over several frames too...". Seen working in game by the
  tester (2026-12-04): "bags: read log 1, evaluate 544 over 29 frames, route 355 over 61 frames", longest single-frame
  part 7 ms (was 557). 544 ms over 29 frames is about 19 ms a frame, more than the 4 ms aimed at: the clock was read
  every 50 quests, and on the first evaluation some take long to build. Every 5 changed little (tester: "evaluate 544
  over 32 frames"): the time was in two one-off builds before the first pause, the quest list (Model:QuestIds,
  converting every record: 427 ms offline) and its indexes (Model:BuildIndexes, 187 ms). Both now pause every 20
  quests when called from the background job, and publish their result only once whole (a build that pauses never
  leaves half an index to another caller). Offline, a cold evaluation now has 1,827 pauses, the longest stretch
  between two 1 ms. Test: realdata "the first evaluation of a new model pauses through its one-off work too...".
  Seen working in game by the tester (2026-12-04): "update: read log 0, evaluate 334 over 79 frames, route 463 over 80
  frames", longest single-frame part 7 ms. The same readout had "bags: read log 0, evaluate -, route - over - frames":
  an update replaced by a newer one before it finished; /bbq perf now says "replaced by a newer update before it
  finished" for those (not checked in game).
* 0.9.8 (2026-12-04): dungeon quests in the log wait for their dungeon's run (tester, 2026-12-04, level 19 Orc Hunter,
  leveling preset: the route sent them to collect Wailing Essence for Smart Drinks in the Barrens; "This quest should
  come up when on the dungeon run for wailing caverns"; the user chose: every dungeon quest, every preset). With
  dungeon quests switched on, a dungeon quest in the log that can be done in front of the entrance (Smart Drinks,
  Deviate Hides, Serpentbloom: Objectives.OutsideDungeon) gets no work step unless a run of its dungeon is going; its
  note says "done on a Wailing Caverns run (/bbq dungeon)". Ready to turn in, it is routed as before. With dungeon
  quests off nothing changes (no run to wait for). This replaces 0.6.0's "routed outside without a run" for quests
  already in the log; picking them up is routed as before.
  Test: ui_smoke "dungeon quests in the log wait for their dungeon's run...". Not checked in game.
* 0.9.8 (2026-12-04): a little stutter running around with Leveling (beta) (tester, 2026-12-04, "unsure if it's from our
  addon"). Offline, a 30-step plan around the Crossroads at 19 took 259 ms balanced and 389 ms leveling. Each quest's
  experience value and pickup skip are now kept per level on the model instead of worked out again at every step:
  317 ms (balanced 219 ms on that run). What is left is mostly the wider level band (8): more pickups looked at per
  step. Planning is spread over frames. The tester: "The stutter seems to be gone". Their /bbq perf afterwards: routes
  354-409 ms over 62-72 frames (4 ms each), evaluations 74 ms, and one of 556 ms in one frame on a bag update (an item
  that makes a quest show came or went; probably the first evaluation after logging in, not confirmed). Seen working
  in game by the tester (2026-12-04).
* 0.9.8 (2026-12-04): Leveling (beta) suggests abandoning low quests nobody has worked on (user, 2026-12-04: "the leveling
  mode should suggest abandoning low level quests if they aren't worked at all"). The tester's log at 19 had no such
  quest (every low one finished or started; The Forgotten Pools only 6 below), so the user widened it: "include grey
  quests 6 levels below but if the quest is part of a chain for a dungeon or class quest, then it doesn't get touched",
  "also breadcrumb quests for moving to a new zone", "also quest chains that lead to higher level quests for when/if
  you come back to a zone". A grey log quest (6 or more levels below you), with every objective at 0 and none
  finished, not ready to turn in, not part of a run, with no quest anywhere down its chain (up to 12 steps) within 5
  levels of you or above you (at 25, The Forgotten Pools is kept for Leaders of the Fang, 5 steps down),
  not in a chain to a dungeon or class quest (The Forgotten Pools leads to Leaders of the Fang, Wailing Caverns: kept)
  and no lead into a new zone (a breadcrumb, or turned in only in another zone, cities aside: Conscript of the Horde
  kept), gets a next-step prompt: Abandon (the game's own question first, then the quest is
  abandoned by its log line) or Keep (not asked again on this character). `/bbq abandon` lists them, `/bbq abandon
  reset|on|off`. Only with the Leveling (beta) preset.
  Tests: leveling "low quests in the log with nothing done are suggested for abandoning...", "a low quest that leads
  to a dungeon or class quest, or into a new zone..."; ui_smoke "leveling: a low
  quest in the log with nothing done...".
  Not checked in game: whether abandoning through the classic log API works in WoW Forever.
* 0.9.8 (2026-12-04): a new route preset, Leveling (beta) (user, 2026-12-04: "an optimized route. One that is more akin to a
  leveling guide. For the people that want to use our addon but still efficiently level from 1-60"; listed as beta,
  tested on a new character with Zone by level). Experience from QuestieDB's Forever QuestXP table with the classic
  reduction below your level; pickups 7+ levels below you skipped unless a follow-up is worth it; a bonus for each
  step's experience against a typical quest of your level; travel weighs most. In Settings (Route preset), the setup
  and /bbq preset leveling. Offline: a level 12 Orc in Durotar skips its low quests (balanced takes them); 60-step
  routes of an Orc at 6, 12, 14 and 18 bring more turn-in experience than balanced, and more per yard walked. Not
  modelled: how long a quest takes (kill counts, drop chances), mob experience, Alliance routes.
  Tests: leveling "...", ui_smoke "leveling preset...".
  The setup's welcome page points to it ("Want to level faster? Try the Leveling (beta) route on the next page"),
  and the setup window is 20 pixels taller for the line. The welcome page, the dropdown and the setup choice seen in game by
  the tester (2026-12-04). The route itself is not played yet:
  routes not checked in game.
* 0.9.8 (2026-12-04): the Hall of Thanes dungeon popup warns the Horde that it is inside Ironforge, so they will die to the
  city guards and corpse run in to reach it (user, 2026-12-04). The Alliance and other dungeons get no warning.
  Seen working in game by the tester (2026-12-04).
* 0.9.8 (2026-12-04): a new route scope, Zone by level (user, 2026-12-04: "a mode that routes to zones by level. Like after
  durotar it routes to barrens ... when you reach the lowest end of the next zone's bracket, a pop up would come up
  asking if you would like to move on to the next zone. then if players accept it, the guide would route remaining turn
  ins for their current zone, no pick ups unless needed breadcrumb quests for the next zone"; then "when zones have
  large brackets, feel free to pop up suggest zones halfway through, then pop up suggest going back to the zone later",
  "north barrens is lower level than southern barrens so a zone in-between them is usually what people do" and "it's
  okay to route players into places close by to cleanup/finish quest chains. like durotar has quests that go into
  orgrimmar"). One zone at a time, with its quest chains into cities on the same continent; a "Next zone" popup at
  the next zone's level, halfway through a large zone, or when the zone is nearly done; Move on finishes this zone's
  quests in your log and picks up breadcrumbs only, then goes there. Level ranges: the classic ones and Wowhead's for
  Forever's new zones. Not checked: Alliance zones, the higher levels, and whether Forever changed
  any classic zone's range.
  Tests: realdata "zone by level: ...", ui_smoke "zone by level: stays in Durotar...".
  Seen working in game by the tester (2026-12-04).
* After 0.9.12 (2026-12-07): An Apple Treat (91738) is routed only while you carry a Thunder Applejack. A level 8
  Human Paladin was sent to Sergeant De Vries at Westbrook (step 1, 18 yards away) and the quest was not available.
  It asks for a Thunder Applejack, which only the Applejack Still gives (91736, a repeatable at the still at Elwynn
  Forest 24.5, 58.0, for a Shiny Red Apple from a general goods vendor); the data names no prerequisite. Now on a
  hand-kept list of quests offered only while you carry an item (Data/ForeverOverrides.lua, FOREVER_NEEDS_ITEM, the
  same handling as the librarians' book quests), with a note on what to bring and where. Not known: whether De Vries
  waits for the item or for the still being used once; carrying the item covers both. The route does not yet send
  you to the still by itself. Test: realdata "An Apple Treat (91738)..." (fails without the fix). Checked in game 2026-12-07: works (no errors).
* After 0.9.12 (2026-12-07): A Taste of Darkness (95771) is no longer routed or offered as a class quest run. A level 7
  Human Paladin was offered a run for it, walked from Elwynn to Ada Gelhardt at the Darkened Bank in Duskwood, and she
  offered nothing; the run then said "done". The quest has no objectives and starts and ends at Ada, who on Forever (as
  in Season of Discovery) is a rune encounter: she fights Paladins who have found the Charred Note, and defeating her
  gives the Rune of Divine Light (warcraft.wiki.gg). Questie's list does not hide it, so it is now on a hand-kept list
  of quests Forever never offers (Data/ForeverOverrides.lua, FOREVER_NOT_OFFERED; /bbq why gives the reason). Also, a
  class run that empties because its giver did not offer the quest now says so, with the giver and /bbq why, instead of
  "done". Tests: realdata "A Taste of Darkness (95771)..." and ui_smoke "class quest run: when its giver did not offer
  the quest..." (both fail without the fix). Checked in game 2026-12-07: works (no errors).
* Development only, never released (2026-12-07, removed 2026-12-31 with its reader, sync script and test): a play recorder for the developer's own copy (the user: "I don't
  want any kind of tracking or recording on for anyone else that uses the addon"; "only for us to use to improve the
  addon"). tools/dev/PlayLog.lua is outside the BBQuest folder that releases zip up; tools/dev/sync_dev.py mirrors
  BBQuest to the game folder and adds the file to that copy's TOC only. On at every login there (the user,
  2026-12-07: "make it so the recorder is always on for me"; /bbq record off pauses it until the next); saved in that
  character's BBQuestCharDB.playLog on this PC; nothing is sent. tools/dev/playlog.py summarizes it offline (play
  time, quest against other experience, walking, accepts and turn-ins on or off the route, abandons, deaths, the
  longest steps, slow updates, errors). Also kept (the user: "feel free to make the recorder gather more info, like
  actual map sizes"): each map's real corners in world yards (C_Map.GetWorldPosFromMapPos, compared with
  Data/Maps.lua; which corner is which is still to be confirmed from a real recording), where quests were taken and
  handed in and from which NPC, quests offered and left, where objective counts went up, kills by creature, time in
  combat, mount and speed, hearthstone uses, rested experience. Test: ui_smoke "play recorder..." (not in the add-on's TOC; on at login in the development copy).
  Checked in game 2026-12-07: works (no errors).
* Development only, never released (2026-12-07): the play recorder keeps the NPC of the last quest window (gossip,
  greeting, details, progress, reward) for 30 seconds, so accepts and turn-ins name their NPC (the window is closed by
  the time the game reports them). A quest accepted within a minute of a turn-in that it follows, or within 10 seconds
  from the same NPC, is marked a follow-up offered at the turn-in (3) instead of off the route; playlog.py counts
  those apart and treats older recordings the same way (an accept within 15 seconds of a turn-in). In the first
  recording to level 9, all 6 "off-route" accepts were such follow-ups. Test: ui_smoke "play recorder..." (fails
  without the change). Checked in game 2026-12-07: works (no errors).
* Development only, never released (2026-12-07): the play recorder saves every setting the character runs with (G:
  the account's settings with the character's own on top, and the quest kinds turned on) at each session start and
  whenever one changes. playlog.py shows them per character, the first in full and then only what changed; for
  recordings made before this, the settings as saved now (account and character files). Test: ui_smoke "play
  recorder..." (fails without the change). Checked in game 2026-12-07: works (no errors).
* After 0.9.14 (2026-12-08): Zone by level no longer gets stuck moving on. A level 31 Orc Hunter (Leveling (beta),
  Zone by level) turned in 1362 in Desolace and the next-step frame showed "nothing left here" with "Next zone:
  Desolace" while standing in Desolace. The saved state: level zone The Barrens, moving on to Thousand Needles. Moving
  on routes only the level zone's quests in the log (and those leading to the next zone) until none are left, but the
  route had no step for the ones left, so it never ended. Which quest it was is not known for certain (the log is not
  saved; the recording shows Blueleaf Tubers (1221), a Razorfen Kraul quest, still in the log). Now dungeon quests
  that wait for their dungeon's run are not part of it, and when the route for the rest comes out empty (not for a
  full log), the next zone becomes the level zone at the next update. Test: ui_smoke "zone by level: ..." (fails
  without the fix). Checked in game 2026-12-08: works.
* After 0.9.21 (2026-12-31): less memory. Shared tables in the model, answers kept per quest, and travel costs cleared
  between plans (Travel:Trim). In game an 88-minute session ended at 59 MB, where earlier ones reached over 230 MB.
  Also fixes for repeatable quests, settings changed during planning, stopping a dungeon run, resets, and making or
  resizing the next-step frame in combat. Tests: flights F5 and F6, ui_smoke (each fails without its fix). Checked in
  game 2027-01-01: works.
* After 0.9.20 (2026-12-31): code style cleanup over the whole addon, nothing should look or work differently. Compared
  with the build before it: 1075 of 1087 functions compile to the same bytecode, the other 12 were read side by side
  (and/or chains written as if blocks). Test: play as usual and watch for Lua errors. Not checked in game.
* After 0.9.20 (2026-12-30): a quest item that hardly ever drops no longer leads the route. Chapter I (339), one page
  short, was step 1 in Stranglethorn Vale for 19 minutes: about 1% of kills, from 72 creatures all over the zone. Work
  with nothing left but items at 3% or less (Objectives.RareDrop, QuestieDB's drop tables) now waits until the other
  quests of the route are done, and its note says it may drop meanwhile. Test: with one of the Green Hills chapters in
  the log, the other quests of the zone come first. Test: droprates DR-4 (fails without the change). Checked in
  game 2026-12-31: works.
* After 0.9.20 (2026-12-30): a holiday's errands are routed at their required level (Model:IsHolidayErrand). The data
  rates them all level 60, so Treats for Great-father Winter (6962, required level 10) was hidden below level 57. Not
  those with a fight (You're a Mean One), a giver inside a dungeon or in a zone more than 5 levels above you, nor the
  Darkmoon Faire's. Needs Questie, which knows the events running. Test: below level 57 in Orgrimmar or Ironforge before
  2 January, with Seasonal on: Winter's quests come first. Test: hidden H6 (fails without the change). Checked in
  game 2026-12-31: works.
* After 0.9.20 (2026-12-30): code cleanup, nothing should look or work differently. The class quest, dungeon and next
  zone popups share one frame (UI/Offer.lua); the Discord, report and setup windows share one drag helper
  (W.Draggable). Test: each popup shows under the next-step frame, moves with it, and its buttons and X work; drag the
  report and Discord windows. Checked in game 2026-12-30: works.
* After 0.9.19 (2026-12-29): a full quest log showed "No route step in the selected zones and level band. 10 quests wait
  for room in your quest log." when the route's zones had nothing left to do: ready turn-ins in other zones were never
  steps. Now the route goes to them (with none ready, to the work of the quests in the log), hands in what is close by
  before going back, and does so on a dungeon or class quest run whose pick-ups wait for room. Quests of other zones no
  longer count as waiting for room. When nothing in the log can be routed, the frame says the log is full and why.
  Test: fill the log, finish quests of one zone, set the route to another zone that has only pick-ups left. Tests:
  scenarios 17g to 17k. Checked in game 2026-12-30: works.
* After 0.9.18 (2026-12-28): color themes and background opacity on a new Looks page (UI/Themes.lua; all characters;
  /bbq theme, /bbq opacity). To check in game: each theme repaints the open window, the next-step frame, a dungeon or
  zone popup and the setup at once; the opacity slider drags smoothly and fades only the backgrounds; on Parchment the
  text has no black shadow and every page reads well; tooltips keep their own colors; the choice is there after
  /reload and on another character. Tests: ui_smoke "color themes: ..." (every color's contrast on its background) and
  "background opacity: ..." (both fail without the change). Checked in game 2026-12-30: works.
* After 0.9.17 (2026-12-19): with PvP quests off, Conflict at Darkspear Islands (98887) was routed (a level 36 Undead
  Warrior in the Undercity). Darkspear Islands, WoW Forever's own battleground (area 16606), was missing from the
  battleground areas; all its quests count as PvP now, and so do For Great Honor and Concerted Efforts (marks of
  honor, filed under Orgrimmar and Ironforge). World PvP quests (The Last Barov, the Eastern Plaguelands towers, ...)
  stay ordinary quests with a PvP warning, as before. Test: realdata "PvP quests off..." (fails without the fix).
  Checked in game 2026-12-19: works.
* After 0.9.17 (2026-12-16): a problem report (/bbq report) ends with the quest state as one line (Core/Snapshot.lua,
  "BBQ1|..."): level, race and class ids, faction, where you stand, the route settings and quest kinds, the completed
  quests (in runs, base 36), the quest log's counts, and the quests and zones you ignore. Numbers only, no name or
  realm. tools/dev/replay.py (development only) plans the route again offline from it: the Northshire state of a new
  Human Hunter gives the same first steps as in game. Reports from other players could not be reproduced before
  (Cyclonian's empty class quest run). Tests: snapshot (round trip, short), ui_smoke "report a problem..." (the line
  holds every completed quest and the log; fails without the change), replay. Checked in game 2026-12-16:
  works (a high-level character too).
* After 0.9.16 (2026-12-16): flying and the flight point reminders are separate switches (per character): Flight
  paths off makes the route walk everywhere, and Flight point reminders (new setting flightPoints, on by default,
  also for saved settings from before it) still adds the steps to pick up flight points you pass. Before, the one
  Flight paths switch turned both off. On the Settings page and the setup's Travel page. Test: ui_smoke "a flight
  master's map..." (fails without the change). Checked in game 2026-12-16: works.
* After 0.9.15 (2026-12-12): Cyclonian (warrior class quest): the Burning, Thundering and Cresting Charms are asked
  for 8 of each (Model.SOURCE_COUNTS), not one: 8 of each go into the cauldron in Alterac Mountains for the Essence
  of the Exile (quest 1714, as Wowhead's Forever pages list it). The step to make the Essence is now at that
  cauldron ("bring ... to the ..."), not where you stand. Reported by another player: the class quest run said
  nothing was placed on the map. Not reproduced offline: from a clean start (Undead and Orc warriors, level 34) the
  run routes The Islander first, and with Cyclonian in the log it routes the charms, Liferoot and Bloodscalp Tusks.
  Needs that player's /bbq why 1712 or /bbq report. Test: leveling "Cyclonian (warrior)..." (fails without the
  fix). Checked in game 2026-12-12: works.
* After 0.9.15 (2026-12-11): a zone ignore list, kept per character, asked for to skip the starting zones on
  alts. Right-click a zone on the Zones page (it then shows "ignored"), or /bbq zone ignore (the
  zone you are in) or /bbq zone ignore <name>; /bbq zone restore and /bbq zone list; the Ignored page lists them with
  a click to restore. A quest given only in ignored zones is excluded ("Given in a zone you ignore"); one also given
  somewhere else, and one already in your log, are still routed. Zone by level and the zone suggestions pass an
  ignored zone over (its quests no longer count as work there). Tests: scenarios "19 ignored zones..." (fails
  without the change) and ui_smoke "zone ignore list..." (Durotar ignored and restored on the test character).
  Checked in game 2026-12-12: works.
* After 0.9.15 (2026-12-09): Leveling (beta) finishes the quests in your log nearby before walking off for new
  ones. A new level 4 Human Hunter in the Northshire vineyard (Milly's Harvest 0/8 there, Garrick Padfoot's head
  taken, Investigate Echo Ridge not started) was sent first to A Net Disaster (level 7) by Goldshire, over the ridge,
  with the Goldshire quests next and the three in the log after them. The experience bonus counted a new level 7
  quest in full (the most a step can get) and Milly's Harvest at its smaller reward, so the pick-up won although the
  log's quests had to be done anyway, back in Northshire. Now the work and turn-in of quests in your log get the full
  bonus (LV.COMMITTED). The offline Durotar and Barrens figures (60-step routes, no quests in the log) are unchanged.
  The walk is still a straight line on the map (no ridges or walls). Test: leveling "a level 4 Human in the Northshire
  vineyard..." (fails without the fix). Checked in game 2026-12-09: works.
* After 0.9.15 (2026-12-09), development copy only: the play recorder saves the quest state once a session (J: the
  completed quests and the quest log, at the first route), so a route can be planned offline exactly as in game.
  After a release, the CurseForge app replaces the development copy with the release (no recorder): run
  tools/dev/sync_dev.py again. Test: ui_smoke "play recorder..." (fails without the change).
* After 0.9.14 (2026-12-09): QuestieDB is asked for by name: GetLibQuestieDB(6, "BBQuest") once, at the top of
  Runtime.lua (QuestieDB 1.1.12 added it; its LibQuestieDB global is going away, and a later QuestieDB will name each
  addon that still reads it in chat; GitHub issue 1 from the QuestieDB maintainer). Contracts 5 and 6 only added
  things, so nothing read changes. A QuestieDB from before 1.1.12 is still read through the global, checked against
  contract 4; a refused contract does not fall back to the global (QuestieDB tells the player what to update). Tests:
  questiedb_live "QuestieDB by name..." and ui_smoke "login creates saved variables..." (the global hidden during
  login; both fail without the change). Checked in game 2026-12-09: works.
* After 0.9.14 (2026-12-09): Auto Quest no longer errors when talking to quest givers inside a dungeon. On a City
  of Dalaran run (level 32 Horde Hunter) every quest giver inside gave "AutoQuest.lua:135: attempt to index local
  'guid' (a secret string value, while execution tainted by 'BBQuest')" (bbq-autoquest and bbq-questgiver-offers):
  the game returns UnitGUID("npc") as a secret string in there. Now a secret GUID gives no NPC id, and talk
  objectives still match the NPC by name. Test: ui_smoke "auto accept: the dialogue option for a talk objective..."
  (fails without the fix). Checked in game 2026-12-09: works.
* After 0.9.14 (2026-12-08): Throw Away no longer deletes the item from addon code. Answering Yes in the addon's
  throw-away window gave "[ADDON_ACTION_BLOCKED] AddOn 'BBQuest' tried to call the protected function 'UNKNOWN()'"
  from DeleteCursorItem (Leftovers.lua, through SafeCall and the window's Yes button), with the controller check
  already in place, so the game blocks DeleteCursorItem from an addon here (whether a controller was in use is not
  known). Now Throw Away asks nothing of its own: it puts the stack on the cursor and says in the chat to click outside
  the bags, where the game asks its own destroy question; clicking the bag slot puts it back. Holding something else:
  nothing is picked up. With a controller: unchanged (the chat says to throw it away from the bags). Test: ui_smoke
  "leftover quest items..." (fails without the fix). Not checked in game.
* After 0.9.13 (2026-12-08): the zone by level popup and the "Moving on" message read "the quests in your log from
  The Barrens" instead of "the The Barrens quests" (seen in game on the Thousand Needles offer). Test: ui_smoke "zone
  by level popup: a zone name that begins with The..." (fails without the fix). Not checked in game.
* After 0.9.13 (2026-12-08): Zone by level offers the next zone as soon as the route has nothing left in the level
  zone. With the fix below, the same level 31 Hunter still saw "Next zone: Thunder Bluff, 1 quest to pick up, level
  34" while standing in Thunder Bluff. Saved data: the level zone was the Barrens (since level 31), the route there
  had no step. The Barrens still counted 5 or more quests of its work (above you, or waiting on a prerequisite), and
  just arrived it waits two levels, so no zone was offered and the frame fell back to the general suggestion.
  LevelZones.Offer now takes o.empty (R.ZoneOffer: the route has no step and the log is not full) as done. Also, an
  offer now prefers a zone whose range reaches your level, as the first pick does: at 31 it offered Mulgore (1-10),
  the nearest zone open to you; now Thousand Needles (a fresh level 31 Orc in the test; real progress may differ).
  Test: realdata "zone by level: when the route has nothing left in the level zone..." (fails without the fix).
  Checked in game 2026-12-08: after a /reload in Thunder Bluff the popup offered "Head back to Thousand Needles
  (levels 25-35)", 16 quests there for your level.
* After 0.9.13 (2026-12-08): on Leveling (beta), the next-zone suggestion no longer counts quests the route skips. A
  level 31 Orc Hunter (Leveling, Zone by level) stood in Thunder Bluff with "nothing left here" and "Next zone:
  Thunder Bluff, 7 quests to pick up, level 8-34": the suggestion counted every available quest, the route skips
  those far below you that lead to nothing (Leveling.Skip), so it took none of them, and the zone you were in stayed
  the suggestion. Suggest.Zones now leaves those pickups out on Leveling (o.level, passed from R.Suggestions).
  Not confirmed: that all 7 were skipped quests (their ids are not in the report). Test: suggest "S1b Leveling
  (beta)..." (fails without the fix). Not checked in game.
* After 0.9.13 (2026-12-08): TomTom is optional. A player using another navigation addon with a TomTom-compatible
  API asked for it (they tested the change: that addon picks up BB's Tour Guide's waypoints with no other change).
  The TOC requires only QuestieDB; TomTom is in OptionalDeps, so it still loads first when installed. The code
  already checked for TomTom before every waypoint call (MapPins.TomTom), and the Settings line says "(TomTom not
  loaded)" without it. The README and both page descriptions now call TomTom recommended, for the arrow. At release,
  check that CurseForge's project relations (Default Relations page) list TomTom as optional. Test: ui_smoke "TomTom is
  optional..." (fails without the change). Not checked in game.
* After 0.9.12 (2026-12-08): auto accept on Leveling (beta) no longer takes a quest the route would then ask you to
  abandon. A level 31 Orc Hunter (Leveling, Zone by level, auto accept on) kept getting extra quests when picking up
  or turning in, then the abandon question at once. The recording shows two: 868, taken at a giver off the route
  and abandoned 8 seconds later, and 6543, offered at a turn-in and abandoned 3 seconds later. The route already
  skipped such quests (Leveling.Skip uses LV.Drop), but auto accept took any quest the guide would do at the giver
  and every quest whose window opened. Both now ask R.WouldAbandon, the abandon rule for a quest not taken yet
  (Leveling only, not a quest you chose to keep or one a run or the next zone keeps to); at a details window it says
  to accept it yourself if you want it. The route's own pick-ups are still taken. Tests: ui_smoke "auto accept,
  Leveling (beta)..." (fails without the fix) and leveling "the quests auto accept took ... at 31 (868, 6543)".
  Not checked in game.
* After 0.9.12 (2026-12-07): Throw Away with a controller no longer tries to delete the item. A player on a
  controller (level 31, client build 71309) answered Yes in the addon's own throw-away window and got
  "[ADDON_ACTION_BLOCKED] AddOn 'BBQuest' tried to call the protected function 'UNKNOWN()'" from LU.Delete
  (Leftovers.lua, through SafeCall and the window's Yes button). Inferred, not confirmed: a controller press on an
  add-on button is not a hardware click, and picking up or deleting the item needs one (which of the two calls was
  blocked is not known; the item may have been left on the cursor). With a controller in use (W.GamePad), Throw Away
  now asks nothing, picks up and deletes nothing, and says in the chat to throw it away from the bags (the red X marks
  it); the step stays until the item is gone. With mouse and keyboard nothing changes. Test: ui_smoke "leftover quest
  items..." (fails without the fix). Not checked in game.
* After 0.9.12 (2026-12-07): the Ignored page lists the class quests and dungeon runs this character said No thanks
  to, each with "click: offer again", and a reset row for all of them ("Offer every declined class quest again",
  "Offer every declined dungeon run again"). New commands: `/bbq class reset` and `/bbq dungeon reset`. Before, a
  No thanks could not be taken back. Test: ui_smoke "ignored page: class quests and dungeon runs you said No thanks
  to..." (fails without the change). Checked in game 2026-12-07: works (no errors).
* After 0.9.12 (2026-12-07): Leveling (beta) pathing tuned for the walk (the user, 2026-12-07: "an optimization pass
  on the leveling beta pathing"). Measured offline over 28 zones, levels 6 to 59, both factions, single-zone routes
  of 60 steps, at those levels and 3 levels higher: the yards and steps the route takes to earn the same quest
  experience. Two changes: the travel cost keeps growing with distance (half 1000 yards instead of 500, weight 5
  instead of 3.5; before, a 5,000-yard trip to Thunder Bluff for one 800-experience delivery cost hardly more than a
  2,000-yard one), and a pickup's experience counts the walk its quest takes, giver to objectives to turn-in in a
  straight line (Leveling.Footprint, Efficiency). Result: 7 to 10% fewer yards and 0 to 3% fewer steps for the same
  experience; most zones gain, a few lose (level 6 in Durotar walks more). Tried and dropped: other weights alone
  (no gain), skipping long-walk quests outright (less experience, no better per yard). Not modelled: kill time, drop
  chances, mob experience, rested experience; a better route by this measure is not shown to level faster in game.
  Tests: leveling "a pickup counts the walk its quest takes..." and "the same quest experience for fewer yards than
  the 0.9.12 weights..." (both fail without the change). Checked in game 2026-12-07: works (no errors).
* 0.9.12 (2026-12-06): the throw-away and abandon questions use BB's Tour Guide's own window (tester,
  2026-12-06, a player on a controller: after answering a throw-away pop-up, another addon reported "taint
  (activeBar): the game's gamepad interface was changed from BBQuest's code", and the game could refuse its own
  controller actions until /reload, which fixed it). Both questions were the game's StaticPopup, whose shared frames
  the gamepad interface also drives; shown from addon code, they taint it. Now a small window of the addon's own asks
  (Yes / No), and nothing of the game's pop-ups is used. Not confirmed from the other addon's saved details (not on
  this PC): the cause is inferred from the pop-up the tester answered. Tests: ui_smoke "leftover quest items..." and
  "leveling: a low quest in the log..." (no game pop-up; Yes and No; fail without the fix). Seen working in
  game by the tester (2026-12-06).
* 0.9.12 (2026-12-06): Leveling (beta) never picks up a quest it then asks you to abandon (tester, 2026-12-06,
  level 26 Orc Hunter in Stonetalon, Zone by level: "stuck in a loop accepting and abandoning" Boulderslide Ravine,
  6421, level 18). The pickup skip took quests 7 or more levels below you leading to nothing within 7 levels; the
  abandon suggestion asks about quests 6 or more below (grey) leading to nothing within 6. Earthen Arise (6481, level
  20), its follow-up, is 6 below at 26: picked up, then asked to abandon. Both now share one rule (Leveling.Drop): a
  pickup the abandon suggestion would ask about is skipped. Also, a quest the route keeps to (on the way to the next
  zone, besides dungeon and class quest runs) is not asked about. Tests: leveling "the route never picks up a quest it
  would then ask you to abandon..." (every quest of levels 8 to 22 at 26, 3 to 14 at 18; fails without the fix);
  ui_smoke "leveling: a low quest in the log..." (the focus). Also: the realdata test for As Above, So Below no longer
  expects the old race mask (QuestieDB as installed on 2026-12-06 has Orcs in it and a prerequisite). Seen working
  in game by the tester (2026-12-06): the loop is gone.
* 0.9.11 (2026-12-05): auto accept keeps to the focus also for a quest offered at a turn-in (tester,
  2026-12-05: turning in quests for a Wailing Caverns run, auto accept took another quest offered at the turn-in).
  0.9.9 kept the gossip and greeting picks to the route while it keeps to a set of quests (a dungeon or class quest
  run, on the way to the next zone), but the quest details window (a follow-up offered the moment you turn in, or a
  quest you click) still accepted any quest. Now it accepts only the focus's quests and the route's pick-ups, and
  says why it left one. A quest the game itself takes on opening the window is still taken. Tests: ui_smoke "auto
  accept: a quest offered at a turn-in during a run..." (fails without the fix). Seen working in game by the tester (2026-12-05).
* 0.9.10 (2026-12-05): a giver not offering a quest the route takes only later is no longer noted as closed
  (tester, 2026-12-05, Leveling (beta), Zone by level, a Ruins of Lordaeron run: The New Plague, 95216, was missing;
  "/bbq why 451": "Apothecary Renferrel did not offer it when you talked to them"). Talking to a giver checked every
  pick-up of the route from that giver, also one planned after its prerequisites (A Recipe For Death 451 comes after
  450), and noted it as closed; the chain and The New Plague were then left out. Now only a quest open now is noted,
  and a note made before a quest's prerequisites were done is dropped (so the tester's 451 comes back). Tests:
  ui_smoke "a giver not offering a quest the route takes later..." (fails without the fix); the Camping 101 tests
  updated to match. Seen working in game by the tester (2026-12-05): the run now routes A Recipe For Death
  ("Objectives for A Recipe For Death: Collect Skittering Blood 0/6", 12/40 in Silverpine).
* 0.9.9 (2026-12-05): a focused route weighs only its own quests (tester, 2026-12-05, /bbq perf after saying
  yes to Stonetalon: "route 324 over 80 frames", "8542 pauses", up from about 75 ms; the Faire was not it, no world
  event maps were in scope). With a focus (the next zone, a dungeon run, a class quest run) the level band is off, and
  every available quest (154) was still placed on the map at each step, then left out as not in the focus. Now they
  are left out first. Offline, a three-quest focus: 2083 pauses, was 8027; routes unchanged. Seen working in game by
  the tester (2026-12-05): walking re-plans 41 to 51 ms ("4231 pauses"), the first after logging in 102 ms (was 587).
* 0.9.9 (2026-12-05): auto accept keeps to the route while it is focused (tester, 2026-12-05, zone by level,
  Leveling (beta): said yes to Stonetalon; the route finished the Barrens quests in the log first, auto accept took
  the follow-ups offered at the turn-ins, and each joined what was left in the Barrens, so the route never left).
  While the route keeps to a set of quests (on the way to the next zone, a dungeon run, a class quest run), auto
  accept takes only the route's own pick-ups; otherwise any quest the guide would do, as before. Quests already
  taken still count until done, ignored or abandoned. Seen working in game by the tester (2026-12-05).
* 0.9.9 (2026-12-05): a running world event brings in only its own quests (tester, 2026-12-05, laptop: walking
  re-plans went from about 75 to 270 ms in the same place when the Darkmoon Faire started). The event's maps (Mulgore
  for the Faire) joined the route's area whole, so every quest on them was weighed at each re-plan, and a low quest
  there could set the lowest open level. Now those maps count only for the event's quests. /bbq perf also gives the
  last route's size: steps, maps in scope (and how many for world events), quests available, quests in your log,
  pauses. Seen in game by the tester (2026-12-05): with the Faire on, walking re-plans are 41 to 51 ms. Not checked
  in game: that the Faire quests are still routed.
* 0.9.9 (2026-12-05): getting the first route ready after logging in pauses too (tester, 2026-12-05, laptop,
  /bbq perf: "Getting the route ready (before its first pause): up to 133 ms"). The list of world-event quests, which
  goes through every quest in the data once a session (47 ms offline), was built in one frame; it is now built over
  frames like the route. /bbq perf now says "Getting the route ready: up to N ms in one frame". Left as it is: the
  first distance after logging in can take one stretch of about 15 ms in game ("at Objectives.lua:680 <
  Planner.lua:549"), when the walking paths between zone borders are first worked out; they are kept for the session.
  Seen in game by the tester (2026-12-05): up to 16 ms in one frame after logging in (was 133).
* 0.9.9 (2026-12-05): the first route after logging in pauses while it works out distances (tester, 2026-12-05,
  on a laptop, /bbq perf: walking now about 4 to 5 ms a frame, "route 63 over 14 frames", but "Longest route stretch
  without a pause: 26 ms (Questie's quest list) at Planner.lua:634"). With nothing cached yet, the nearest start point,
  turn-in or drop spawn of one quest (hundreds of spawns for some) was worked out in one stretch; it can now pause at
  each point, and between the quests in your log. Offline the longest stretch stays at 1 to 3 ms. Seen in game by the
  tester (2026-12-05): the longest stretch after logging in is 16 ms (was 26), the zone border paths left as they are.
* 0.9.9 (2026-12-05): /bbq perf shows the longest stretch of the route without a pause and where in the code it
  ended ("Longest route stretch without a pause: 14 ms (walking) at Planner.lua:812 < ..."), and how long getting the
  route ready takes before its first pause (tester, 2026-12-05, after the fix below: "route 194 over 11 frames", still
  about 17 ms a frame, while offline no stretch is over 4 ms). Seen working in game by the tester (2026-12-05): the
  places it named led to the fixes above.
* 0.9.9 (2026-12-05): walking re-plans keep to their slice (tester, 2026-12-05, /bbq perf while walking: "route
  157 over 11 frames", about 14 ms a frame against the 4 ms slice). The planner could only pause every 100 quests in
  its pick-up search and every 10 in their placing (offline: 20 to 30 ms between two pauses), and the drop camps of
  quest-starting items (up to 400 x 400 distances, 20 ms for one item) were worked out again at every re-plan. Now it
  can pause at every quest, the drop camps are kept for the session and pause while first worked out, and so does the
  zone level table. Offline, level 21 Orc Hunter in Stonetalon, Balanced and Leveling, one zone and everywhere: the
  longest stretch between two pauses is 1 to 4 ms (was 20 to 30). Seen working in game by the tester (2026-12-05):
  about 4 ms a frame while walking ("route 45 over 12 frames").
  Tests: realdata "a walking re-plan pauses often enough...".
* 0.9.9 (2026-12-05): a quest accepted while the check of every quest runs is no longer lost (tester, 2026-12-05,
  Wet Job, 79974: "I have accepted Wet Job already and the step isn't progressing"; the route still said to pick it
  up, the guide had it as Available). Since 0.9.8 that check is spread over frames, and two things could throw the
  accept away: walking on while it ran (the walking re-plan replaced it, and nothing asked for another), or the accept
  landing while another check ran (that check cleared the "log changed" flag the accept had just set). Now a walking
  re-plan waits for a running check, a full re-plan that ends one asks for a new update, the flags are cleared only when
  nothing new came in meanwhile, and the log is marked as seen only once its check is done. Seen working in game by
  the tester (2026-12-05).
  Tests: ui_smoke "a quest accepted while an evaluation runs is not lost...".
  Workaround on 0.9.8: `/reload`, or any quest event (an objective, another accept), reads the log again.
* 0.9.8 (2026-12-04): a popup offers the Cozy Sleeping Bag chain from level 16 (user, 2026-12-04: "a pop up that will route
  the sleeping bag quest around level 16 for any players that want to rush to get the sleeping bag item for extra
  xp"). Same popup and buttons as a class quest run, titled "Sleeping bag": Route it follows the chain from the Barrens
  remains (Horde) or Westfall (Alliance) to the satchel at Thoradin's Wall. Its quests (rated level 22 to 32, need 14)
  no longer wait for the difficulty setting, as they are objects to click; offline, a level 16 Orc's normal route still
  does not reach them in its first 60 steps. Not checked in game: the Alliance start, and whether Stepping Stones'
  board (the data lists one) is where each faction finds it.
  Tests: realdata "Cozy Sleeping Bag: offered from level 16...", ui_smoke "sleeping bag popup...".
  Seen working in game by the tester (2026-12-04).
* 0.9.7 (2026-12-03): Marla's Last Wish (6395) leads to Marla's Grave once you hold Samuel's Remains (tester, 2026-12-03:
  "this quest never led me back to the grave after i got the remains"). The log's one line, "Samuel's Remains Buried",
  names the item you get first, so the grave looked like an objective the game's quest does not have and was left
  out. An item to get first no longer claims a log line, and the one such item is used at the quest's object: "use
  Samuel's Remains at Marla's Grave" (likewise Trial of the Lake, The Angry Scytheclaws, The Demon Seed, Saving
  Sharpbeak). Seen working in game by the tester (2026-12-03).
* 0.9.7 (2026-12-03): As Above, So Below (99152, Hilda the Breaker) and The One That Got Away (99153, Ephram Barbaro) are
  accepted when offered (tester, 2026-12-03: a level 15 Orc Hunter in Tirisfal, "these quests did not auto accept").
  The data's race mask leaves Orcs out, so the guide took them as not for this character, before it looked at the
  offer. A quest a giver offered you now counts as open whatever its race mask, unless another quest of that name is
  for your race (an offer seen by title only is that one: Camping 101: Cooking has a version for each race). Talking
  to the giver re-plans and auto accept looks again, as for a quest held back by a prerequisite. Seen working in game
  by the tester (2026-12-03).
* 0.9.7 (2026-12-03): Night Web's Hollow (380) counts each spider on its own line (tester, 2026-12-03: "kill Night Web
  Spider 3/10" showed the young spiders' count, "these are two separate things"). An objective's log line was the
  first line containing its name, and "Night Web Spider" is also in "Young Night Web Spider slain". Now the line with
  the least else in it (counts left out) is taken. Seen working in game by the tester (2026-12-03).
* 0.9.7 (2026-12-03): Discipline (99134) reads "use Executor's Motivator (Deathguards motivated) 0/5", not a "Kill" line
  for each of 23 Deathguards (tester, 2026-12-03: "It says Kill on all the deathguards, we just have to use this item
  on five of them"). Kill credit from friendly creatures, for a quest whose giver hands you an item, is now one
  objective: the item used on any of them, counted by the log's own line, at all their places. Only one other quest
  changes: Kodo Roundup (5561), the Kombobulator on any of three kodos. Seen working in game by the tester
  (2026-12-03).
* 0.9.7 (2026-12-03): no stutter after picking up a quest item (tester, 2026-12-03: "a little bit of stutter every time i
  pick up a quest objective item"). Every objective count that went up (2/10 to 3/10) evaluated every quest again in
  one frame: about 40 ms on the real data offline (Lua 5.1, a level 13 Orc Hunter in Orgrimmar). The evaluation reads
  only which quests are in the log and whether each is complete or failed, so a count alone now gives the planner the
  new log and re-plans spread over frames, as moving does. A quest becoming complete still evaluates again. Seen working
  in game by the tester (2026-12-03).
* 0.9.7 (2026-12-03): Hidden Enemies (5727, from Thrall) is accepted on its own again (tester, 2026-12-03: "not auto picking
  up this quest"). Auto accept left it to you as an escort because the quest carries the game's "party accept" flag,
  which also marks scripted events. An escort is now told by its objective's words (Model:IsEscort), as elsewhere in the
  guide; The Defias Brotherhood (155) is still left to you. Seen working in game by the tester (2026-12-03).
* 0.9.7 (2026-12-03): the bug report and Discord windows select their text again when gamepad mode is on but the mouse and
  keyboard are in use (tester, 2026-12-03: "the bug report button isn't selecting the text to copy"). The windows now
  skip the selection only while a controller is the active input (GAME_PAD_ACTIVE_CHANGED, else a connected
  controller). Not fixed in game yet: the tester (2026-12-03, Gamepad UI setting off) still saw the text unselected
  after a reload. The problem report now has a Gamepad line with what the game says (gamepad mode, the GamePadEnable
  setting, the active device, the last GAME_PAD_ACTIVE_CHANGED). The tester's report showed gamepad mode on, device 5
  and no controller input since the reload: the connected device was taken for a controller in use. Now only the game's
  GAME_PAD_ACTIVE_CHANGED or the controller's virtual cursor (IsGamePadCursorControlEnabled) count. Seen working in
  game by the tester (2026-12-03).
* 0.9.6 (2026-12-02): drop camps no longer cost a slow frame on every route update (stutters reported on a player's PC,
  2026-12-02, Ryzen 7 5800X / GTX 1660 Super / 16 GB). Objectives.CampPoints (0.9.5) compared every spawn of a drop
  with every other one, and each route update builds its objectives anew, so it ran again for every drop objective
  in reach: up to 76 ms in one frame offline (Identifying the Brood, 1169: 384 spawns), which the sliced re-plan
  cannot split. Now spawns go into a grid of SPOT_RADIUS cells (only neighbouring cells are compared), and the result
  is kept on the model for the session (per quest, objective and spawn count).
  Test: realdata "drop camps are worked out once per objective and fast ..." (fails on 0.9.5: 77 ms). Not checked
  in game; that this was the cause of the reported stutters is likely, not proven (`/bbq perf` from that player
  would show it).
* 0.9.6 (2026-12-02): Play together no longer lists you as a partner (tester, 2026-12-02: "<their own character> has this
  quest too" with Play together on). Your own addon messages come back to you; the check compared the sender with
  UnitName("player") only, and WoW Forever seems to give the sender in a longer form (the line showed two words).
  Group.IsMe: your name, or your name followed by a space or a hyphen, or GetUnitName("player", true); a member whose
  name only starts like yours still counts.
  Test: ui_smoke "play together: ..." (fails without the fix). Not checked in game.
* 0.9.6 (2026-12-02): the auction house line names only the step's own items (tester, 2026-12-02: "Collect Smoky Iron Ingot
  0/15" for Brutal Armor, 1838, with "Can be bought on the auction house: Iron Bar."; the quest asks for four items,
  and the Iron Bar is another step's). NA.AuctionItems takes the item objectives of the step's tasks; a step without
  them falls back to its quests' items, as before.
  Test: ui_smoke "Brutal Armor: a step for the Smoky Iron Ingot does not name the Iron Bar ..." (fails without the
  fix). Not checked in game.
* 0.9.5 (2026-12-02): gamepad mode: the guide's windows no longer lock the controller (tester, 2026-12-02: players on WoW
  Forever's gamepad mode had to reload after a window popped up). The one-time Discord announcement and the problem
  report focused their text box for Ctrl+C; a focused text box takes every key and controller button, and a
  controller has no Escape to let go of it. Widgets.CopyFocus: in gamepad mode (C_GamePad.IsEnabled, else the
  GamePadEnable setting) the box takes no focus and no clicks (the virtual cursor would focus it); with keyboard and
  mouse it is selected for Ctrl+C as before. The other pop-ups (class quest, dungeon run, setup) take no focus; their
  buttons are clicked with the virtual cursor.
  Test: ui_smoke "gamepad mode: the Discord and report windows do not take the keyboard focus ..." (fails without the
  fix). Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): a giver's title shared by a chain opens only its first quest (problem report 2026-12-02: Threat from
  Below 99051 in the log, Naga Spinefin 0/9; the route said to pick up 99052 from Orgnil Soulscar, "Orgnil Soulscar
  offered it, so what it needs counts as done"). Orgnil gives 99051 and then 99052 under the same title; his window
  listed the title for 99051, and the title match (Model:OfferedNamed, unreleased) noted both as offered. Now a quest
  that needs another of the same title from the same giver is left out, and an offered note does not count while a
  quest it needs is in your log (which also clears the note already saved).
  Test: realdata "Threat from Below: Orgnil offering the first one by title ..." (fails without the fix).
  Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): a drop is farmed at a real camp of its creatures (problem report 2026-12-02: a level 11 Orc Hunter at
  Durotar 41.4, 24.9 was sent to 42.3, 26.7, six Burning Blade spawns, for Hidden Enemies' Lieutenant's Insignia, a
  20% drop; Skull Rock, about 53, 9, has some thirty). Objectives.CampPoints: for an item only creatures drop, the
  spot is chosen among the points with at least a third (O.CAMP_SHARE) of the spawns around the busiest point of
  their map; any point when the drop chance is known to be 50% or more (O.SURE_DROP).
  Test: realdata "Hidden Enemies: the Lieutenant's Insignia is farmed at Skull Rock ..." (fails without the fix).
  Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): the auction house line names only items the quest log still asks for (tester, 2026-12-02: "Can be
  bought on the auction house: Cured Light Hide." under "Collect Rough Lizard Hide 2/5"; WoW Forever's Beasts of
  Thunder Ridge, 96875, lists Cured Light Hide in the data too, the log asks only for the Rough Lizard Hide, which
  cannot be bought). NA.AuctionItems keeps an item only when an open line of the quest's log entry names it (as
  before when the log gives no lines).
  Test: ui_smoke "Beasts of Thunder Ridge: the auction house line names only items the quest log still asks for"
  (fails without the fix). Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): auto accept takes a quest at the first talk once the guide sees the giver offers it (tester,
  2026-12-02: Brakk's Camping 101 quests were taken only at the second talk). In the greeting window, which gives
  titles only, auto accept now matches a title to the quests of that name this giver starts (AutoQuest.TitleWanted;
  before, any routed quest of that name from any giver). When noting the offer frees a quest the guide held back, the
  guide looks at the open window again once the new route is in (QuestGiver: autoAgain). And other versions of the
  same quest (the same name, one per race: Camping 101: Cooking) no longer count as a branch to choose, so auto
  accept takes one the route doesn't have yet, like any quest the guide would do.
  Test: ui_smoke "auto accept: Brakk's Camping 101 quests are taken at the first talk ..." (fails without the fix).
  Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): Camping 101 quests a giver offers are routed (problem report 2026-12-02: a level 11 Orc Hunter with
  Skinning 59 in Durotar; Brakk offered Camping 101: Cooking, 96655, and Camping 101: Skinning, 97908, and the route
  never did). Two causes. Camping 101 for a profession is a profession quest, and profession quests are off by
  default: Camping 101 for a profession the character has is now routed with them off too (for one it lacks it stays
  out). And both need The Great Outdoors, which the game does not report as done; Brakk no longer offering it noted it
  as not offered (0.9.1), so the guide took both for closed. Now every quest a giver offers when you talk to it is
  noted (Progress:ObserveAvailable, forgotten once turned in), and a quest a giver offered counts its prerequisites as
  done, whatever the flags say.
  Tests: realdata "Brakk's Camping 101: Cooking and Skinning are routed ..." (fails without the fix); ui_smoke "a
  giver's offered quests are noted as open ...".
  Check: talk to Brakk once more; the route should pick up both. First try (tester, 2026-12-02): not picked up after
  talking to Brakk twice. Brakk shows the greeting window, which may give quest titles without ids, and only ids were
  noted. Now titles are matched to the quests of that name the giver starts (Model:OfferedNamed; by its creature id,
  or by its name for a copy under another id), a quest a giver offers clears an old "not offered" note on it, and
  `/bbq why` says "<giver> offered it, so what it needs counts as done". Seen working in game by the tester
  (2026-12-02): after talking to Brakk once, the second talk auto-accepted both.
* 0.9.5 (2026-12-02): class quest runs, like dungeon runs (user, 2026-12-02: "when a class quest becomes available you get a
  pop up that routes only the class quest until it's done. and if you've already picked up a class quest the pop up
  comes up too"). A popup for each class quest open now (to pick up, in the log, or ready to turn in): Route it /
  Not now / No thanks. A run routes only that quest and what it needs first, on any map, then the next class quest
  of its chain; it ends when nothing of the chain is open now. /bbq class lists them, /bbq class <n> starts one,
  /bbq class stop, /bbq class off|on for the popup. One run at a time with dungeon runs. A class quest is one filed
  under a class, or limited to at most 3 classes (Vile Familiars, every class but the warlock, is not one).
  Expected for a level 10 orc hunter with Taming the Beast in the log: the popup says it is in your quest log;
  Route it routes only it, then parts 2 and 3 and Training the Beast in Orgrimmar as each opens.
  Tests: classrun CR1-CR3; ui_smoke "class quest run: offered for a class quest...".
  Seen working in game by the tester (2026-12-02).
* 0.9.5 (2026-12-02): class quests (only some classes may take them; Questie's requiredClasses) get a small priority boost
  (user, 2026-12-02: "Class quests should have slightly higher priority as they provide power spikes usually or new
  abilities"). P.CLASS_FIRST = 0.3 off the step's cost: about two levels lower on the balanced preset, or a step
  roughly 150 yards nearer, so a class quest wins a close call but never pulls you across the map. Its step explains
  "a class quest: a little ahead of the rest".
  Test: scenarios "18 a class quest wins a close call, but not a far trip".
  Seen working in game by the tester (2026-12-02).
* 0.9.4 (2026-12-02): with Questie installed, "Quests not offered in this game" now switches from the Questie 12.12.0
  snapshot to Questie's own list (tester on Discord, 2026-12-02: "I have installed Questie and QuestieDB, but Tour
  Guide still uses the embedded hidden quests snapshot"). Cause: Questie fills QuestieCorrections.hiddenQuests in a
  startup stage a few seconds after login, after the guide built its model, and the guide never looked again. Now,
  while Questie is loaded, the guide checks every 2 seconds for up to a minute and swaps Questie's list in when it is
  there, then evaluates again. Expected: a few seconds after login the Settings page says "Quests not offered in this
  game: Questie's list".
  Test: ui_smoke "hidden quests: Questie's list replaces the snapshot once Questie finishes starting up".
  Seen working in game by the tester (2026-12-02).
* 0.9.3 (2026-12-02): a one-time "Join our Discord" popup at login for people already using the addon (user, 2026-12-02):
  the same link window with its own text and a "Got it" button; closing it in any way remembers it for the account
  (discordSeen), so it never comes back. Not while the setup wizard is due (a later login), not in combat (after it).
  Seen working in game by the tester (2026-12-02).
* 0.9.3 (2026-12-02): a blurple "Join our Discord" button at the top right of the Settings page (only there), opening a
  small window with the invite link selected for Ctrl+C; `/bbq discord` opens it too and prints the link (user,
  2026-12-02: in the settings window, not the guide window). The README and both description pages show a Discord
  badge and line under the tagline. Not checked in game.
* 0.9.3 (2026-12-02): the report window, README and description pages point to the new Discord server
  (discord.gg/2e2tkJx5k5, #bug-reports) as the main place for problem reports; CurseForge, WoWInterface and GitHub
  still work. Not checked in game.
* 0.9.2 (2026-12-02): a Throw Away button on the leftover step (the step's first button, Map elsewhere): it asks first
  (the game's question, "Throw away <item>? You can't undo this."), and only Yes deletes the stack in the first bag
  slot holding it (picked up, checked on the cursor, deleted). Not in combat; nothing happens while you hold another
  item. A stack in several slots takes one click per slot.
  Test: ui_smoke "leftover quest items ..." (the question first, nothing deleted before Yes or while holding
  something else, the bags and step after).
  Check: Throw Away on the sapphires, Yes; the step moves on.
  Not checked in game.
* 0.9.2 (2026-12-02): leftover quest items (tester, 2026-12-01: three Sapphires of Aku'Mai left after The Essence of
  Aku'Mai). A quest item no quest of yours needs any more gets a "Throw away <item> (<count>)" step on the next-step
  frame (Keep: not asked again; `/bbq junk reset`), a red tint and X on its bag slot (the game's bags, Baganator's icon
  corner widget, Bagnon's item buttons) and a red tooltip line. `/bbq junk` lists them; `/bbq junk off|on`. Never
  deletes anything.
  Tests: realdata "leftover quest items: kept while a quest that uses them can still need them"; ui_smoke "leftover
  quest items: Sapphire of Aku'Mai ..." (the step, Keep, `/bbq junk`, the stock bag mark, Baganator and Bagnon with
  mocks of their APIs).
  Check: the paladin with the sapphires: the step, the red X in the bags (Baganator: top right corner), the tooltip
  line; Keep moves on. Bagnon not installed here: unchecked.
  Seen working in game by the tester (2026-12-01).
* 0.9.2 (2026-12-02): a quest whose givers all stand in a town of the other faction is not offered (tester, 2026-12-01:
  a level 36 undead paladin was sent to Thom Filch in Ironforge for Important Heirlooms, 96403; QuestieDB 1.1.8 gives
  it to both factions, and he is friendly to both). `/bbq why` says where the giver is. Also leaves out the Lunar
  Festival elders in the other faction's capitals.
  Test: realdata "Important Heirlooms (96403) is not for the Horde ..." (fails without the fix).
  Check: on the paladin, the route no longer sends you to Thom Filch; `/bbq why 96403` names Ironforge.
  Seen working in game by the tester (2026-12-01).
* 0.9.2 (2026-12-02): a quest in the log the route can do nothing for no longer sets the lowest open level (tester,
  2026-12-01: level 36 undead paladin in Desolace, strict, scope everywhere. This Is Spinal Axe, 96874, level 10,
  had only Rough Grinding Stone left, which is crafted and has no place in the data. It held the lowest open level at
  10, so every other quest, all 20 or more levels above, scored as equally high, and the level-30 turn-in of
  Alliance Relations nearby came first instead of the level-23 quests). Only a log quest with a known turn-in (when
  complete) or an open objective with a known place counts now.
  Test: realdata "strict, everywhere: This Is Spinal Axe with only a crafted item left ..." (fails without the fix).
  Check: on the paladin, the route starts with the lowest quests it can route (Shredding Machines or Blood of
  Innocents, level 23), and the report's "lowest open level" is no longer 10.
  Seen working in game by the tester (2026-12-01).
* 0.9.2 (2026-12-02): a class quest whose class mask lists other classes too goes to its own class only (tester,
  2026-12-01: a level 36 undead paladin was sent to Zephras Isle for The Way of the Hunter, 92482; QuestieDB's mask
  278 has Paladin, Hunter, Priest and Warlock, its quest category says Hunter). The category's class now decides
  when the mask includes it; a mask without that class still stands (A Scribbled Letter, 92479). About 140 class
  quests have such masks, mostly the Forever paladin, shaman, priest and druid chains.
  Test: realdata "The Way of the Hunter (92482) is for hunters ..." (fails without the fix). The dungeon-run test
  now allows Important Heirlooms (96403), which QuestieDB 1.1.8 lists for both factions.
  Check: on the paladin, `/bbq why 92482` says not for this character (class), and the route no longer starts with it.
  Seen working in game by the tester (2026-12-01).
* 0.9.1 (2026-11-30): a quest giver that doesn't offer the quest you were sent for: the guide drops that quest and its
  other versions (tester, 2026-11-30: Camping 101: Blacksmithing done in Tirisfal by an undead warrior; the server
  flags neither 97952 nor 97900, so the guide sent them to Brakk in Durotar, who didn't have it). When you open a
  giver the route sends you to for a pick-up and the quest isn't in its list, the guide notes it for this character
  and marks it and every version you can do only one of as unavailable ("Brakk did not offer it when you talked to
  them"). A giver that offers it again clears the note.
  Test: ui_smoke "Camping 101: Blacksmithing done in Tirisfal: Brakk in Durotar doesn't offer 97900 ..." (fails
  without the fix).
  Check: talk to Brakk; the route should move on, and `/bbq why 97900` / `/bbq why 97952` say not offered.
  Seen working in game by the tester (2026-11-30).
* 0.9.0 (2026-11-30): an item an NPC sells says where to buy it, though the data also has him dropping it (tester,
  2026-11-30: Beer Basted Boar Ribs said "Collect Rhapsody Malt 0/1"; QuestieDB lists Innkeeper Belm, Yanni Stoutheart
  and Innkeeper Thulfram as both selling and dropping it, and a dropped item is "collect"). Objectives.ItemSource
  drops an item's vendors from its droppers; with no dropper left it is bought: "Buy Rhapsody Malt from Innkeeper Belm
  0/1", the nearest seller, gold in his vendor window.
  Test: ui_smoke "Beer Basted Boar Ribs (384): buy the Rhapsody Malt ..." (fails without the fix).
  Seen working in game by the tester (2026-11-30).
* 0.9.0 (2026-11-30): with the quest log nearly full (35 of 40) or full, easy work on the way to the turn-in comes first
  (tester, 2026-11-30: "if a player is on the way to turn in a quest and there is a kill quest on the way or closer,
  they should go do that so they have more quests that can be turned in"). Planner Sim:OnTheWay: the favoured turn-in
  (the nearly-full or full-log bonus) is the target; work of a quest in your log that is easy (not above your level,
  no elite) and no farther than the turn-in, or a detour within P.DETOUR_ABS / P.DETOUR_FRAC of the trip, goes just
  before it ("on the way to turning in ...: one more quest to hand in"). Scenario 17b changes: the boars next to you
  come before the far turn-ins.
  Tests: scenarios 17f (new), 17b (both fail without it). Seen working in game by the tester (2026-11-30).
* 0.8.9 (2026-11-30): a village's turn-ins are not passed over for one far away (problem report 2026-11-30: a level 7
  Dwarf Hunter south of Kharanos with The Grizzled Den, Flintfire's Shipment and Secure the Mountain ready in Kharanos,
  350-550 yards off, was sent 950 yards to turn in Evershine first). Evershine's turn-in got the batch bonus for two
  other quest givers right beside Rejold Barleybrew and the chain bonus for its follow-up, while the Kharanos givers
  stand 50-150 yards apart and only counted within P.HUB (60 yards). For a turn-in, the batch bonus now counts the
  pick-ups and turn-ins within P.BATCH_NEAR (150 yards); pick-ups keep P.HUB. Kharanos's turn-ins now come first,
  Evershine after them. The "N more pick-up/turn-in here" line of a turn-in counts the same 150 yards.
  After a /reload the game still showed Evershine (tester, 2026-11-30): the route keeps its previous first step while
  it costs at most Score.STABILITY_MARGIN more than the best (so the step does not flicker as you move), and the saved
  route started with Evershine. It is no longer kept when it is more than P.KEEP_FARTHER (200 yards) farther than the
  better step. Still Evershine in game: the previous route's step also gets a small bonus in its cost (St), and with
  the Crag Boar Ribs done nothing near was cheap enough to beat it. That bonus no longer keeps a step more than 200
  yards farther than the step that wins without it.
  Test: realdata "Kharanos turn-ins come before the 950-yard trip ..." (the tester's log; each part fails without its
  change). Seen working in game by the tester (2026-11-30): Flintfire's Shipment first, 385 yards.
* 0.8.9 (2026-11-30): dead or a ghost, the step stays as it is until you are alive again (tester, 2026-11-30: the guide
  changing while you run back to your corpse may confuse players). Same hold as on a flight path: R.InFlight is also
  true while UnitIsDeadOrGhost("player"), so the zone, quest log, bags and position re-plans wait (R.afterFlight); one
  re-plan follows on PLAYER_UNGHOST or PLAYER_ALIVE once you are alive (releasing your spirit fires PLAYER_ALIVE while
  still a ghost, so that one waits), or from the position watcher. Your own clicks (Skip, Ignore, settings) still
  re-plan at once. The TomTom corpse arrow was already left alone.
  Test: ui_smoke "dead or a ghost: the step stays ..." (fails without the hold).
  Seen working in game by the tester (2026-11-30).
* 0.8.9 (2026-11-30): Camping 101 steps say to learn the profession (problem report 2026-11-30: Camping 101: Cooking,
  96629, showed only "talk to Gremlock Pilsnor 1/1"; the quest needs Cooking learned, and every race's Camping 101
  quest works the same way). Model:CampingSkill reads the profession from the quest name (QuestSort -666, "Camping
  101: <profession>"); when your professions do not include it, the step's tip says "Learn Cooking from Gremlock
  Pilsnor to finish this quest." (the NPC of its talk-to objective, else "its trainer"). No tip once you know it.
  Test: realdata "Camping 101: Cooking says to learn Cooking ...".
  Seen working in game by the tester (2026-11-30).
* 0.8.9 (2026-11-30): a ready turn-in at the same stop goes before a pick-up there (problem report 2026-11-30: a level 5
  Dwarf Hunter with The Adventurer, 96628, ready was sent to pick up The Great Outdoors, 96608, from the same NPC, Eric
  Brighthammer, and turned The Adventurer in only after finishing it). QuestieDB has no prerequisite between them.
  Planner Sim:TurnInHere: when the chosen step is a pick-up and a ready turn-in is within P.HUB (60 yards) of it, the
  nearest such turn-in comes first ("turn in first: same stop as the pick-up of ..."). Not checked: whether Eric offers
  The Great Outdoors before The Adventurer is turned in.
  Test: realdata "The Adventurer is turned in to Eric Brighthammer before ..." (fails without the rule).
  Seen working in game by the tester (2026-11-30).
* 0.8.9 (2026-11-30): a dungeon run lists a quest you are on that is turned in inside the dungeon (tester, 2026-11-30: a
  level 26 Undead Warrior on a Shadowfang Keep run had Deathstalkers in Shadowfang, 1098, in the log, but "Finish these
  inside first" listed only The Book of Ur and Arugal Must Die). 1098 has no objectives, so the log reads it as ready
  at once, and R.RunFirst skipped every ready quest. Its ender, Deathstalker Vincent, is inside and has no position in
  the data, so no turn-in step stood for it either. R.RunFirst now keeps a ready quest whose ender the data places
  nowhere (DungeonRun.TurnedInInside), and the list says "Deathstalkers in Shadowfang - find Deathstalker Vincent in
  here and turn it in".
  Test: ui_smoke "Shadowfang Keep run: Deathstalkers in Shadowfang ..." (fails without the fix).
  Seen working in game by the tester (2026-11-30).
* 0.8.9 (2026-11-30): Camping quests are ordinary quests, not a world event (problem report 2026-11-30: a level 4 Dwarf
  Hunter in Coldridge Valley was sent 1,500 yards to The Great Outdoors, 96608, "a world event's quest: done first",
  away from the quests in their log). WoW Forever files The Great Outdoors, The Adventurer and Camping 101 under a new
  QuestSort, -666 "Camping" (and the Night Elf quest 97979 under -676); Model:Special called every unknown negative
  sort without a class an event, and Questie's event list does not have them, so they were routed all year and put
  first from level 4. Schema.SORT_ORDINARY now lists both sorts: they are routed like any quest by level and distance
  (Camping 101 for a profession stays a profession quest).
  Test: realdata "Camping quests (WoW Forever's sort -666) ..." (fails without the fix).
  Seen working in game by the tester (2026-11-30).
* 0.8.8 (2026-11-30): problem reports can go to GitHub too (tester, 2026-11-30: the repository is public now, so issues
  can be filed there as well as CurseForge comments). The Report a problem window's hint names both places, and so
  does the `/bbq report` line in `/bbq help`. Seen working in game by the tester (2026-11-30).
* 0.8.8 (2026-11-30): Books only mode and a Books page (tester, 2026-11-30: "can we add a books only mode, as well as a
  books tab ... routes turn ins at 10-15 books ... goes to the next closest eligible book"; and "add a warning on book
  pick ups if the book is in a zone who's level is far above the player's"). A new Books entry in the window's sidebar:
  a Books only mode switch, a "Hand them in at" dropdown (10 to 15 books, default 10; per character), the books you
  carry and the books left to find, with the zones they lie in. In books only mode the route has nothing but the
  library books, Friend of the Library and errands: any map (the scope setting and a dungeon run are set aside, no
  next-zone suggestions), the nearest book by travel next whatever the preset, to the librarian once you carry the
  chosen count (bags and bank, books the plan picks up included), when you are in his city, or when no book is left to
  get. Faction rules stay: your own librarian, books in the other faction's towns only once nothing else is left. A
  book in a zone more than 5 levels above you is routed in this mode (the normal route still waits), with an orange
  warning on the next-step frame and in the Route view tooltip ("Western Plaguelands is a zone for about level 55: the
  creatures there are far above you."). The Route view says when the mode is on. Without the mode, nothing changes
  (still to the librarian at 5).
  Tests: realdata "books only mode: ..." (3), ui_smoke "books page: ...".
  Seen working in game by the tester (2026-11-30).
* 0.8.8 (2026-11-30): Settings: route preset and route scope are dropdowns (tester, 2026-11-30: "can we make them drop down
  selectors instead of just click to change"). Each row shows its value in a box with a down arrow; a click opens a
  list under it (Widgets W.Choice, W.Menu: one shared list in the window's colours, the chosen entry marked in
  terracotta, a tooltip per entry). Picking an entry sets it and closes the list; so do Escape, clicking the row
  again, or clicking anywhere else (GLOBAL_MOUSE_DOWN, registered in a pcall in case the client lacks it). Scope
  entries read "Your zone", "This continent", "Everywhere". The old click-to-cycle is gone; `/bbq preset` and
  `/bbq scope` are unchanged.
  Test: ui_smoke "settings: route preset and scope are dropdowns...".
  Seen working in game by the tester (2026-11-30).
* 0.8.8 (2026-11-30): Coming up lists quests that open once you turn in a quest in your log (tester, 2026-11-30: "let's do
  this now"). Upcoming.List adds quests in blocked_prereq whose every missing prerequisite is taken or ready to turn in
  (for "one of", one is enough) and whose own level (required level, or the quest level less the difficulty setting)
  is at most 2 above yours. They come first, as "After Now: Follow Up - Far Elder, ..." ("After X, level 6: ..." when
  their level is above yours too); the tooltip says which turn-in opens them. Not listed: one that also waits on a
  quest you are not on, on an item you carry, or two turn-ins away. The section is now called "Coming up".
  Tests: upcoming U5, U6 (synthetic). Seen working in game by the tester (2026-11-30).
* 0.8.8 (2026-11-30): counts for more items to get first, from an offline scan of every quest with QuestieDB
  requiredSourceItems (121 quests; amounts from the quest text or Wowhead Classic's quest page). Model.SOURCE_COUNTS now
  also has Prospector's Pick 5 (Dwarven Digging), Sunscale Feather 3 (The Angry Scytheclaws), Intact Elemental Bracer 5
  (Elemental Bracers), Living Rot 7 (To Kill With Purpose), Windfury Cone 8 (Stalk With The Earthmother), Witherbark
  Skull 20 (Grim Message) and Un'Goro Soil 2 (Morrowgrain Research). Before, the combine step of Elemental Bracers, To
  Kill With Purpose and Stalk With The Earthmother came after one item. Items used one at a time (Model.SOURCE_EACH:
  the picks, the feathers) count only what the quest's other objectives still lack once it is in your log
  (Sim:SourceNeed: Broken Tools 2/5 means 3 picks). Left at one, because no source states the amount: Dragonmaw
  Shinbones, Kitchen Assistance, Fetch 'n' Fletch.
  A made item the log wants several of (Morrowgrain 10, Makeshift Stickin' Spear 20) is made only once the log has them
  all (Sim:MadeHeld), not once one is in your bags: until then its items to get first come back and the combine step
  follows them ("collect Un'Goro Soil 0/2", then "... into Morrowgrain 3/10"). Not checked: Morrowgrain grows from the
  planted seeds over time in the game, which the route does not model.
  Tests: realdata "To Kill With Purpose (6022)...", "Dwarven Digging (746)..." (both fail without the counts),
  "Morrowgrain Research (3786)..." (fails without Sim:MadeHeld).
* 0.8.7 (2026-11-30): library books only while you quest near one (tester, 2026-11-29: "make it 150 yards or nothing else
  left in the zone. just make sure the book is picked up before moving to the next zone"). A book in the zone you are
  in is a normal candidate only within P.BOOK_NEAR = 150 yards of where the route is at that point. Farther away it is
  zoneLast: left out while the zone has any other candidate, then the only candidate (with rare ones) until it is
  picked up, so it comes before any other zone. Its note: "picked up when the route passes it, or before you leave the
  zone". Books in the other faction's towns stay rare (only when nothing else is left).
  Test: realdata "library books by zone..." (from Brill and from Deathknell: each book step is within 150 yards of the
  step before, or the next step that is no book is in another zone). Fails with the limit removed.
  Seen working in game by the tester (2026-11-29).
* 0.8.7 (2026-11-30): Samophlange Manual (3924) needs the cover and five pages (problem report 2026-11-29: one page took the
  pages off the step). QuestieDB's requiredSourceItems has no amounts, so Model.SOURCE_COUNTS gives them by hand
  (Samophlange Manual Page: 5); such an item to get first stays open until you hold that many (bags and bank,
  ctx.itemCount). The step shows what you hold of each item to get first ("Samophlange Manual Page 1/5", "Cover 0/1"),
  not the made item's log line. A change in the count of an item the route counted re-plans (R.countsAsked).
  Other quests with items to get first that take more than one are not known: only this one is listed.
  Test: realdata "Samophlange Manual (3924): one page of five...".
  Seen working in game by the tester (2026-11-29).
  Then (tester, 2026-11-29: "there should've been a use item button before moving on to the next step"): a made item
  that is the objective itself, with no object of the quest to use it at (Objectives.For: combine), is a step of its
  own once you hold the items to make it from: "combine Samophlange Manual Page and Samophlange Manual Cover into
  Samophlange Manual", where you stand, with the page under Use item (NextAction.UsableItem: an item to get first that
  has a "Use:" effect). Held already, or done in the log: no step. Same test (all held, four pages, combined).
  Seen working in game by the tester (2026-11-29).
* 0.8.6 (2026-11-29): library books by zone (tester, 2026-11-29: "only send you to pick up books while you are doing
  quests in that zone. Then every 5 books in inventory/bank route to the turn in no matter what").
  1. A book is a candidate only when it lies in the zone the route is in at that point of the plan (Sim pos), whatever
     the route's area setting; never during a dungeon run. Elsewhere, its note says "picked up while you do quests
     there". The level gap and the other faction's towns still apply.
  2. Books carried at the start of the plan (bags or bank, ctx.hasItem) are counted; from 5 (P.BOOK_RUN), handing each
     to the librarian is a candidate wherever he is, with a bonus (P.BOOK_RUN_FIRST = 8) that puts it before
     everything but timed quests and escorts. With fewer, as before: when you are in Undercity.
  Tests: realdata "library books by zone...", "five library books carried...", "Undead Potatoes (84395)..." (note).
  Seen working in game by the tester (2026-11-29).
* 0.8.5 (2026-11-29): library books in the wrong places (tester, 2026-11-29).
  1. Undead Potatoes (84395) sent a level 36 Undead from Tirisfal to Western Plaguelands for the book (problem report,
     0.8.3). A book now waits while its zone is more than 5 levels above you (P.BOOK_LEVEL_GAP). A zone's level
     (Model:ZoneLevel) is the lower quartile of the levels of the quests given there (Western Plaguelands 55, Swamp of
     Sorrows 38); capitals have none. The quest's note says from which level it is routed.
  2. "Books in alliance cities should not be routed for horde and vice versa unless there is absolutely nothing else
     left", and "lower level cities too" (the inn in Westfall). A book in the other faction's town (Model:EnemyTown: its
     capital, or within 250 yards of a flight point only the other faction uses, with none of yours that close) is
     held back like the Pendant of Myzrael: only when nothing else is left here, and not while another zone has
     quests. Found: Ironforge, Sentinel Hill and Thelsamar (Rumi of Gnomeregan) for the Horde; Orgrimmar and the
     Sepulcher (Ataeric) for the Alliance; Light's Hope Chapel and Everlook are shared, so neither.
  Tests: realdata "Undead Potatoes (84395)...", "books in the other faction's towns...", "a library book in the other
  faction's capital...".
  Seen working in game by the tester (2026-11-29).
* 0.6.0 (2026-11-24): dungeon quests you can do outside the dungeon. The tester asks for Deviate Hides and
  Serpentbloom (Wailing Caverns), done in the cave in front of the entrance, which is still called Wailing Caverns.
  A dungeon quest (not a raid's) of the original game counts when its giver, its turn-in and every objective have a
  place in the data, which has no instance interiors; such a quest is routed like any other, with dungeon quests
  switched off and whatever the dungeon's level. Left out: "explore" objectives (an area trigger is placed at the
  entrance: The Spider God) and WoW Forever's own quests (ids from 90000; their data puts interiors on the outdoor
  maps: Othmar's Head shows on Undercity's map). The next-step frame and the quest details say "A Wailing Caverns
  quest you can do outside the dungeon.", plus an orange line when the creatures out there are all elites. Deviate
  Hides needed a second fix: its ordinary droppers are inside (no spawns in the data), so only those were kept and
  the objective had no place; the elite Deviates of the outer cave now count when no ordinary dropper has a place.
  With real data 36 quests qualify (Uldaman, Gnomeregan, Razorfen Downs, The Deadmines and others), taken from the
  data and not checked one by one in game. Tests: test_dungeonrun DR7, test_ui_smoke (each failed without the
  dropper fix). Seen working in game by the tester (2026-11-24): "Pick up Deviate Hides from Nalpak" with both
  notes (outside the dungeon; elite creatures).
  Also: Assault on Fenris Isle (level 24, "[24+]" in the log) had no group warning. Its only objective is Thule's
  Head, which only Thule Ravenclaw drops, an elite; the elite check looked at kill targets only. A quest item that
  drops only from elites hostile to you (no object or vendor has it) now gives the orange "Elite enemies: you may
  need a group." on its steps and in the quest details. It is a warning only: the quest does not become a group
  quest, which would take it and 35 other quests up to level 30 (Hogger, Arachnophobia ...) out of the default
  route. Test: test_ui_smoke elite and group quests (failed without the fix). Seen working in game by the tester
  (2026-11-24): Fenris Isle shows the warning.
  Also: a next-zone loop at level 22. In Tirisfal Glades with nothing left, the frame said "Next zone: Undercity,
  1 quest to pick up, level 20"; in Undercity, "nothing left here", next zone Mulgore. The quest was Friend of the
  Library (level 20, Owen Thadd): the route offers it only while you carry a library book, but the next-zone search
  counted it anyway. The search now skips it too, until a book is in your bags (the bag check counts as an asked
  item, so picking one up refreshes the frame). Test: test_suggest S7 (failed without the fix). Seen working in game
  by the tester (2026-11-24): no more loop.
* 0.5.9 (2026-11-24): code cleanup (unused fields and returns removed, duplicated helpers merged, stale comments
  fixed; no behaviour change, all tests pass). Found in that review: the planner's eligibility for quests a plan
  opens (follow-ups after a turn-in) left out your professions and the running world events, so a profession quest
  above your rank or an event quest whose event is not running could appear later in a route. It now gets the same
  skills and eventState as the route's own evaluation (test_professions PR-follow, which failed before the fix).
  Also from that review: a spot measured with the hearthstone could be reused by a plan without it (and the other
  way round); each inn now keeps its own spot cache (test_hearth H4). The dungeon offer's buttons set their tooltips
  over the hover-border script, so they lost the hover highlight; the tooltips are hooked now, and "Route it" keeps
  its accent border after the mouse leaves (test_ui_smoke dungeon run). A quest turn-in event without a quest id no
  longer errors (test_ui_smoke). Each of these tests failed with the old code. Seen working in game by the tester (2026-11-24).
* 0.5.8 (2026-11-24): inside Ruins of Lordaeron the frame listed only the quests in the log; the tester asks for the
  quests that start from an item found inside. DungeonRun.Inside now also lists the dungeon's open quests that start
  from an item, with what drops it or the object it lies on; with the item in the bags, "Use <item> to start it." and
  the Use item button (the items count as asked, so looting one refreshes the frame). Real data (Horde): Unending
  Torment from the Abominable Head (dropped by The Baron), Crest of Lordaeron from the Crest of Lordaeron object.
  test_dungeonrun DR6, ui_smoke. Seen working in game by the tester (2026-11-24).
  Finish inside first: during the Ruins of Lordaeron run, with Unending Torment unfinished (Toxic Skullcap 0/1,
  Essence of Agony 0/1; the data has no objectives for it) the frame said "Turn in A Frightened Request" and "Fly
  from Undercity to The Sepulcher". R.RunFirst: the dungeon's own quests in the log, not done, with no work step in
  the route; while there are any (and the next step is not a pick-up of another of its quests) the frame shows "Run
  <dungeon>" with "Finish these inside first:" and their objectives, and the arrow leaves the outside step (ui_smoke,
  real data). Seen working in game by the tester (2026-11-24).
  Bought quest items: the tester asks for the vendors of Unending Torment's last two items. The quest in the log is
  97291, whose data does list them (Toxic Skullcap 281246, Blisterweed 281300, Essence of Agony 8923); the Skullcap
  and the Essence are only sold, and objectives counted drops and objects, not vendors. Objectives.ItemSource now
  uses the vendors of an item that nothing drops and no object gives (bought = true); the step says "Buy <item> from
  <vendor near the spot>". Real data, in Undercity: "Buy Toxic Skullcap from Tawny Grisette", "Buy Essence of Agony
  from Ezekiel Graves" (test_itemstart I-buy, ui_smoke). So "Finish these inside first" was wrong for this quest: its
  items are in Undercity; with them placed, R.RunFirst no longer lists it. Seen working in game by the tester.
  Frame width: "Buy Essence of Agony from Ezekiel Graves 0/1" wrapped its count onto a second line, at any size (the
  size grip scales the frame, so the text wraps at the same place). NA.Fit now measures each line unwrapped and sets
  the width from 320 up to 520 (NA.MIN_W, NA.MAX_W); longer lines still wrap (ui_smoke). Seen working in game by the tester.
  Vendor window: the tester asks to highlight the item to buy. UI/Merchant.lua: on MERCHANT_SHOW, the item
  objectives of log quests not finished (by the log line) that this vendor sells get a gold glow on their button
  (MerchantItemNItemButton, every page through the MerchantFrame_Update hooks; none on the buyback tab), and one chat
  line "Buy here: <item> (<quest>), ..." (ui_smoke, real data for Unending Torment). Seen working in game by the tester.
  Item used at an object: Unending Torment (97292) said "Use Othmar's Head"; the log says "Hissing Serum
  administered". The data's objective is the object Othmar's Head and the quest's source item is the Hissing Serum.
  An object objective of a quest with a source item now reads "Use <item> at <object>", its log line is matched by
  the item's name too (done, count, left-out check), and the Use item button offers the item on the work step
  (ui_smoke, real data). 20 quests in the data have this shape; all read sensibly ("Use Rod of Helcular at Flame
  of Azel", "Use Purified Moonwell Water at Brazier of Pain"). Seen working in game by the tester.
* 0.5.7 (2026-11-24): Friend of the Library (78150) was step 1 at level 19, but Owen Thadd did not offer it; a
  required level of 20 (tried first) did not help: not offered at level 20 either. OneForAll's map pins had learned
  from an earlier report that the librarians offer book quests only while you carry a book. Friend of the Library and
  Greater Friend of the Library (78150, 79536, 82208: Model.NEEDS_A_BOOK) are now routed only while a library book
  he takes is in your bags (or picked up earlier in the plan), and taken before the book is handed in; without one,
  the note says "offered only while you carry a library book" (test_books B-friend). Real data: Owen Thadd takes 31
  books. The level-20 override is removed. Seen in game: offered with a book in the bags.
  Dungeon-run arrow: in Undercity during a Ruins of Lordaeron run with nothing left outside, the frame said "Run Ruins
  of Lordaeron" but the TomTom arrow said "Fly from Undercity to The Sepulcher, then: Next zone: Silverpine Forest".
  Pins.NextZone now returns nothing during a run or inside a dungeon, so the arrow is cleared (no entrance data to
  point at); ui_smoke. Seen in game.
  Next zone: the tester asks for the hearthstone on "Next zone: Mulgore" from Tirisfal Glades. The suggestion now
  measures the trip from your inn too when the stone is ready (Planner.HearthTravel), and the frame shows the travel
  in yellow ("Use your hearthstone (Undercity).", "Take the zeppelin to Orgrimmar."); test_hearth H1b/H1c, ui_smoke.
  Real data: from western or eastern Tirisfal it hearths, from Brill it walks to the zeppelin. Seen in game.
  Nearly full log: the tester asks for turn-ins to be favoured from 35 of 40. With P.NEARLY_FULL_FREE (5) or fewer
  free slots every ready turn-in gets a P.NEARLY_FULL bonus, with a short note on the step (test 17e). Not yet seen
  in game.
  Corpse arrow: the tester asks the guide not to take over TomTom's corpse arrow after dying. While
  UnitIsDeadOrGhost("player"), no waypoint is set; PLAYER_ALIVE / PLAYER_UNGHOST point the arrow at the step again
  (ui_smoke). Seen in game.
  Trainer reminder: the tester asks for a reminder to visit the class trainer every 4 levels from level 4. UI/Trainer.lua
  shows a click-through message in the middle of the screen on PLAYER_LEVEL_UP at levels 4, 8, 12, ..., fading out
  after about 8 seconds; in combat it waits for PLAYER_REGEN_ENABLED; setting "trainer" (ui_smoke). Seen in game.
  All changes of 0.5.7 seen working in game by the tester (2026-11-24).

Install QuestieDB, then copy `BBQuest` into `World of Warcraft\_forever_\Interface\AddOns`. A fresh character is best.

1. **Load.** No Lua errors at login (`/bbq errors` says "no errors captured"). The minimap button shows. `/bbq` opens
   the window; Escape and the close button close it; a dragged window keeps its place after `/reload`.
2. **Data.** Settings → "Quest data" says "installed QuestieDB" with its version, and `/bbq source` prints the
   quest count. Disable QuestieDB in the addon list: the game then lists BB's Tour Guide as missing a dependency and does
   not load it. If an old `BBQuest_QuestData` folder is still in AddOns, delete it; nothing loads it any more.
3. **Valley of Trials (orc or troll).** The first step is "Pick up Your Place In The World from Kaltunk", and the route
   matches the offline slice (`python tests/run.py realdata`).
4. **Events.** Accept a quest: the route moves to its work. Finish the objectives: the turn-in comes next. Abandon:
   the pickup comes back. Turn in: the follow-ups appear. Change zone with scope "zone": the route switches maps.
5. **Completion.** Check that `C_QuestLog.IsQuestFlaggedCompleted` works on Forever: `/bbq why <id of a quest you
   did>` should say "server completion flag".
6. **Log size.** Check `C_QuestLog.GetMaxNumQuestsCanAccept` or `MAX_QUESTLOG_QUESTS`. If neither exists, Settings
   says 40 was assumed. `/bbq log` prints the functions found, the quests read and the log size (40 on Forever).
7. **Map.** Open the world map. Numbered markers show on the current zone only, never on other zones, and hovering
   one shows the reason for the step. In the window, "Show giver on map" or right-click on a route step does three
   things:
   * opens the map on that zone;
   * places a star marker there (a click removes it);
   * prints the coordinates.

   TomTom (required since 0.4.4) gets one waypoint, and its arrow points there without changing any setting.
8. **Next-step frame.** Drag it, reload: the position is kept. "Ignore" hides the quest, and Ignored → click restores
   it. Right-clicking the minimap button switches the frame off and on.
9. **Minimap button.** Drag it around the minimap, reload: the position is kept. `/bbq minimap off` hides it, and
   `/bbq minimap on` brings it back.
10. **Quests not offered.** In Undercity at level 10+, no step says "Your Reward has Arrived!". Settings shows "Quests
    not offered in this game: Questie's list" with Questie installed, or "Questie 12.12.0 snapshot" without it.
    `/bbq why 60860` says "Not offered in this game".
11. **Next zone.** Use a character that has finished its zone, or ignore the zone's last quests. The next-step frame
    says "Next zone: …". "Map" shows the giver, "Go there" routes into the zone, and arriving clears it (the Route view
    stops showing "Heading for"). With an existing character: does the suggestion make sense for its level?
12. **Item-started quest.** A level-12 tauren in Mulgore, with the nearby quests done: the step reads "Get Demon
    Scarred Cloak to start The Demon Scarred Cloak: kill Ghost Howl". "Map" points near Ghost Howl's spawn. After
    the cloak drops, the step changes to "use Demon Scarred Cloak from your bags", and accepting it moves on.
13. **Look.** The window, the next-step frame and the minimap button match Questwarden: dark flat panels with a 1 px
    border, a title bar with a blue line under it, a sidebar whose selected entry has a blue bar, blue section headers
    with a line, on/off switches in Settings, and an icon on each route step. Check text fits: long step texts in the
    list end in "...", the detail pane's text does not run into its buttons, and the next-step frame grows with its notes.
14. **Migration.** `/reload` twice: marks and the ignore list are unchanged. A character that used 0.1.0 keeps its
    marks.
15. **Performance.** Watch for stutter on QUEST_LOG_UPDATE bursts (for example looting several quest items).
    Settings → "Last route" gives the time.

16. **Flight paths.** Settings says "Flight paths (0 known)" on a character that has not opened a flight map since
    installing. Talk to a flight master and open the map: the count becomes the number of points you know. A far step
    in another zone now reads "fly A to B ...". Undiscovered points are not used.
17. **Hearthstone.** Set your home at an innkeeper (accept the dialog). Settings shows that inn. Travel far away with
    the stone ready: a step back near home reads "hearth to <inn>, then ...". Use the stone: the next re-plan walks.
18. **Coming up.** Near a level-up, the Route view lists "Coming up in the next 2 levels" with quests near you.
    Right-click one: the map shows its giver. After the level-up, they join the route.
19. **Report a problem.** The note icon on the next-step frame, "Report a problem" in the quest details and
    `/bbq report` open the popup with the text selected; Ctrl+C copies it; typing does not change it; Escape closes
    it. The text has no character name or realm.

20. **Use item.** With a quest-starting item in your bags, the next-step frame shows "Use item" with the item's icon;
    clicking it starts the quest. In combat the button does not change until combat ends. `/bbq log` lists the bag
    functions found (`GetItemCount`, `C_Item.GetItemCount`, `C_Container.GetContainerItemID`).

21. **Setup wizard.** On a character BB's Tour Guide has not met, the setup opens a few seconds after login, on a
    welcome page (why BB's Tour Guide was made, not for leveling speed, and thanks; "Step 1 of 5"). Choices change
    the route at once. Finish or Skip: it does not open again after `/reload`; the X: it opens again after `/reload`.
    On a second character, the setup opens again and starts from the first character's choices; changing them there
    does not change the first character's Settings. Display settings are the same on both. `/bbq setup` reopens it.

22. **Dungeon runs.** With dungeon quests on in Settings and a character within 2 levels of a dungeon's top level
    (for example a level-16 to 18 Horde character and Ragefire Chasm, 13-18), a popup under the next-step frame
    offers it. Not now: gone until the next level-up. Route it: the next-step frame's header names the dungeon and the
    steps lead to its quests and the ones leading to them, also in other zones. `/bbq dungeon stop` ends it. With
    dungeon quests off, nothing is offered. A Horde character is never offered Hall of Thanes or The Stockade.

23. **Library books.** At the Apothecary Society Primer in Brill (59.4, 52.3) the first step is "Get The
    Apothecary's Metaphysical Primer", also below level 17. After looting it, the step is gone and the Route view notes
    "bring The Apothecary's Metaphysical Primer to Owen Thadd in Undercity". In Undercity: "Bring ... to Owen Thadd
    and accept ...", then "Turn in". No step tells you to pick up books from Owen without the book.

24. **Smooth walking.** Pick a far zone with "Go there" (for example Durotar from Tirisfal Glades) and walk around:
    the game should not stutter every few seconds. Settings shows "Last route: N ms (spread over M frames)"; the
    route changes a moment after you stop, not in the middle of a frame. Loot a few mobs: `/bbq perf` shows "bags:
    nothing changed" for loot that is not a quest item. Any part over about 16 ms is one slow frame; note which.

25. **Professions.** With profession quests off, accept a profession quest: its objectives and turn-in are routed.
    With them on, a character with Mining only is offered mining quests, not fishing or tailoring ones; `/bbq report`
    lists "Professions: Mining <rank> [GetProfessions]" (or "[skill list]"). Learn a profession or skill up: its quests show up without a reload.

26. **Drop chances.** On a collect step (for example Practical Prey in Durotar) each item shows its chance in gray after
    its name: "Collect Durotar Tiger Fur (35%) 3/4". Compare with Questie's tooltip on the creature, if installed.

27. **Frame size (for a TV).** Drag the grip in the next-step frame's bottom-right corner: the frame, its text and
    buttons grow or shrink from the top-left corner, and the grip does not cover the Use item button. Right-click the
    grip: normal size. Do the same on the main window; then open Settings (the setup) and a problem report: they use the
    main window's size. Reload: both sizes and positions are kept. `/bbq size 1.5` sets both frames, `/bbq size reset`
    puts them back. A dungeon popup has the next-step frame's size.

28. **Escort warnings.** The pick-up step of an escort (for example Lost in the Shadows, or Free From the Hold in the
    Barrens) starts with a red "Escort quest: ..." line; the Route view shows "(escort)" in red; the turn-in has no
    warning.

29. **World events.** With Seasonal and Event/special on and no world event running, no holiday quest is in the route;
    `/bbq why <id>` on one says "Its world event is not running now". During an event (Darkmoon Faire, a holiday), its
    quests show up within about 30 seconds of login.

30. **Timed quests.** The pick-up step of a timed quest (Need for a Cure, 45 minutes) shows the red warning. Take it:
    the next step is its objectives, even outside the selected zones, with "Timed quest: 44:5x left" counting down;
    it turns red under 5 minutes. Complete it: the turn-in comes next.

31. **Errands.** Open a flight master's map once on this character. Walk into a town whose flight point you have not
    discovered (for example the Crossroads, coming from Durotar): an early step reads "Grab the flight point at
    <place>". Talk to the flight master: the step goes away. With your home in another zone and quests around a new
    inn, a step reads "Set your hearthstone at <innkeeper>"; make the inn your home: it goes away. Skip on either:
    not suggested again on this character. The route never picks up the same quest twice.

32. **Elite and group quests.** The pick-up or objectives step of a quest with elite targets
    shows an orange "Elite quest: ... find a group." line; one the quest log tags "Group" says
    "suggested group: N". The Route view marks them "(group)"; turn-ins and escorts get no such line. A quest-starting
    item that only elites drop: its "get the item" step reads "Elite drop: <item> comes from <elite> ...".
33. **Arrow zone by zone.** With the next step in another zone (in Durotar, Searching for the Lost Satchel to Thunder
    Bluff), TomTom's arrow points at the border out of the zone you are in, labelled "To The Barrens, then: ...". It
    stays when you get close and moves on once you cross: to Mulgore, then up to Thunder Bluff. With known flight
    points and a long way to go, it points at the flight master ("Fly from ... to ..., then: ...").
34. **Full quest log.** Fill the log (one slot is kept free, so the log max minus one counts as full) with some
    quests done in two places. The next step is a turn-in in the place with more of them, reading "your quest log is
    full: the most quests to turn in are around here (N)", even when a single turn-in is closer; the next ones there
    read "making room in your quest log". With room again, the route goes back to normal.
35. **Inside a dungeon.** With some of its quests in your log (Ragefire Chasm: Testing an Enemy's Strength, Hidden
    Enemies, Searching for the Lost Satchel), go in. The next-step frame reads "In Ragefire Chasm" and lists each quest
    with its objective counts, updating as you kill; done ones in green with where to turn them in. After the satchel,
    Returning the Lost Satchel shows "pick it up in here". Leave: the route is back.
36. **Errands stay first.** When "Grab the flight point at <place>" or "Set your hearthstone at <innkeeper>" is the next
    step, walk away from it (or into another zone) and do other quests: it stays the next step, with "stays first
    until ..." in its notes. Talking to the flight master (or making the inn your home) or Skip removes it, and it
    stays gone after `/reload`.
37. **Link in chat.** On a quest step, click the speech bubble in the next-step frame's header: the chat box opens with
    the quest's link (with the chat box already open, it is added there). Send it in a channel or a whisper: the link
    shows and opens the quest when clicked. Also try a quest you have not picked up yet, and inside a dungeon.

38. **Sounds and flashes.** Kill the last mob of an objective: a ping and one green flash of the next-step frame.
    Finish a quest's last objective: the quest-complete sound and two flashes. Pick up the step's quest or turn it in:
    a click and an accent-coloured flash as the next step shows. Switch Sounds off in Settings: flashes only; Flash
    off: sounds only.
39. **Zone progress.** The next-step frame's last line reads "<zone>: N of M quests done (P%)", matching the window's
    header for the zone. Turn in the last quest of a zone (a small one, or `/bbq done` the rest on a test character):
    a fanfare, "<zone> complete!" in the middle of the screen and in chat.
40. **Play together.** Two characters in a party, both with the guide: each one's Settings shows "Play together: <the
    other>". A quest one of you has that the other can pick up nearby moves up in the other's route with "<name> has
    this quest too." in the next-step frame and "(together)" in the Route view. Leave the party: the line goes away. Switch Play
    together off on one: it neither sends nor uses the other's log.
41. **A short next-step frame.** Under the step: no "about N yards" and no level or other reasons, only warnings (one
    short line each), a short tip where one helps and the zone's "38/52 quests done". A step reached by flying or by
    hearthstone says so in yellow ("Fly from Crossroads to Orgrimmar.", "Use your hearthstone (Razor Hill)."), and so
    do the flight point and inn errands. A step in another zone without a flight says "Walk to <zone>." (the
    Serpentbloom turn-in from the Barrens: Thunder Bluff).
    The Route view and the map pin tooltips still give the reasons.
42. **Trainer reminder.** Reach level 4 (or 8, 12, ...) out of combat: "Level N!" and "Visit your <class> trainer to
    learn new spells." in the middle of the screen, fading away after a few seconds; clicks go through it. Level up in
    combat: it shows once combat ends. Level 5: nothing. Switch Trainer reminder off in Settings: nothing.

Record findings with the client build, and any data errors as overrides with their source.
