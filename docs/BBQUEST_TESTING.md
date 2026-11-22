# BB Quest: testing

Four kinds of checks, kept apart. Only the first two have been run.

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
| `test_store.lua` | Scenario 12: fresh install; migration from schema 1 keeps progress and is idempotent; data from a newer version is untouched; reset and undo; Questwarden import |
| `test_realdata.lua` | Vertical slice on the real packaged data: a level-1 Orc Warrior in the Valley of Trials. Checks the route's properties, Durotar totals, and travel across zones and continents |
| `test_questiedb_live.lua` | The live QuestieDB adapter against the **real installed QuestieDB addon**, loaded offline by `tests/questiedb_env.py`, which emulates TOC metadata, base64, zlib and CBOR. Covers the contract check, record layout, live vs packaged comparison, a Valley of Trials route on live data, and the default setup: QuestieDB plus BB Quest's own geometry, with no packaged quest records. Skipped when no QuestieDB folder is found; set `BBQ_QUESTIEDB` to point at one. The emulator is not the client. |
| `test_suggest.lua` | Next-zone suggestions on synthetic maps: ranking (near and busy first, unknown routes last, never an instance or the current zone), lower levels first per preset, only work this character can do, turn-ins counted, no position. On real data: a level-1 orc in Durotar, and a level-22 orc in the Barrens who has done every quest up to level 14 |
| `test_ui_smoke.lua` | Every file of `BBQuest.toc`, loaded in TOC order against a **mock** client. Covers: saved variables created, the fallback data addon loaded on demand when QuestieDB is missing, login, quest events, the window and every view, every `/bbq` command (old `quests` prefix included), the minimap button, map-pin filtering, the "show on map" target, and zone suggestions (`/bbq suggest`, heading for a zone, the frame's "Go there", arrival). Shows the code paths run without Lua errors; says nothing about layout or real API behaviour |

## 2. Static validation (run)

* `python tests/run.py --compile` compiles every `.lua` file of BBQuest, BBQuest_QuestData and the tests with Lua 5.1.
* `tools/data/build_questdata.py` validates references, coordinates and prerequisite cycles while it builds, and
  writes `docs/generated/questdata-report.md`.
* `/bbq validate` runs the same model validation in game, including problems in the override layers.

## 3. Manual checks without the game (not yet run)

* Read the generated report diff after each data rebuild.
* Review `ForeverOverrides.lua` entries: each one needs a source.

## 4. In-game checks (need a WoW Forever client; none done yet)

Install QuestieDB, then copy `BBQuest` into `World of Warcraft\_forever_\Interface\AddOns`. For the fallback checks,
also copy `BBQuest_QuestData`. A fresh character is best.

1. **Load.** No Lua errors at login (`/bbq errors` says "no errors captured"). The minimap button shows. `/bbq` opens
   the window; Escape and the close button close it; a dragged window keeps its place after `/reload`.
2. **Data.** Settings → "In use" says "installed QuestieDB". Check that `BBQuest_QuestData` was **not** loaded: it should
   not appear as loaded in the addon list, and memory should not rise by megabytes. Then try three things:
   * `/bbq source packaged`: the fallback loads, and "In use" says "packaged copy".
   * `/bbq source auto`: switches back.
   * Disable QuestieDB and reload: "auto" falls back, and Settings says why.

   Watch for a stutter on the first open (the live records are converted then).
3. **Valley of Trials (orc or troll).** The first step is "Pick up Your Place In The World from Kaltunk", and the route
   matches the offline slice (`python tests/run.py realdata`).
4. **Events.** Accept a quest: the route moves to its work. Finish the objectives: the turn-in comes next. Abandon:
   the pickup comes back. Turn in: the follow-ups appear. Change zone with scope "zone": the route switches maps.
5. **Completion.** Check that `C_QuestLog.IsQuestFlaggedCompleted` works on Forever: `/bbq why <id of a quest you
   did>` should say "server completion flag".
6. **Log size.** Check `C_QuestLog.GetMaxNumQuestsCanAccept` or `MAX_QUESTLOG_QUESTS`. If neither exists, Settings
   says 20 was assumed.
7. **Map.** Open the world map. Numbered markers show on the current zone only, never on other zones, and hovering
   one shows the reason for the step. In the window, "Show giver on map" or right-click on a route step does three
   things:
   * opens the map on that zone;
   * places a star marker there (a click removes it);
   * prints the coordinates.

   TomTom (optional) gets one waypoint.
8. **Next-step frame.** Drag it, reload: the position is kept. "Ignore" hides the quest, and Ignored → click restores
   it. Right-clicking the minimap button switches the frame off and on.
9. **Minimap button.** Drag it around the minimap, reload: the position is kept. `/bbq minimap off` hides it, and
   `/bbq minimap on` brings it back.
10. **Next zone.** Use a character that has finished its zone, or ignore the zone's last quests. The next-step frame
    says "Next zone: …". "Map" shows the giver, "Go there" routes into the zone, and arriving clears it (the Route view
    stops showing "Heading for"). With an existing character: does the suggestion make sense for its level?
11. **Migration.** `/reload` twice: marks and the ignore list are unchanged. A character that used 0.1.0 keeps its
    marks.
12. **Performance.** Watch for stutter on QUEST_LOG_UPDATE bursts (for example looting several quest items).
    Settings → "Last route" gives the time.

Record findings with the client build, and any data errors as overrides with their source.
