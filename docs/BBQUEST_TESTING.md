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
| `test_store.lua` | Scenario 12: fresh install; migration from schema 1 keeps progress and is idempotent; data from a newer version is untouched; reset and undo; OneForAll import (copy once, source untouched); Questwarden import |
| `test_realdata.lua` | Vertical slice on the real packaged data: a level-1 Orc Warrior in the Valley of Trials. Checks the route's properties, Durotar totals, and travel across zones and continents |
| `test_questiedb_live.lua` | The live QuestieDB adapter against the **real installed QuestieDB addon**, loaded offline by `tests/questiedb_env.py`, which emulates TOC metadata, base64, zlib and CBOR. Covers the contract check, record layout, live vs packaged comparison, and a Valley of Trials route on live data. Skipped when no QuestieDB folder is found; set `BBQ_QUESTIEDB` to point at one. The emulator is not the client. |
| `test_ui_smoke.lua` | Runtime, MapPins, NextAction and QuestPanel loaded against a **mock** client: login, data loading, quest events, every command, map-pin filtering. Shows the code paths run without Lua errors; says nothing about layout or real API behaviour |

## 2. Static validation (run)

* `python tests/run.py --compile` compiles every `.lua` file of BBQuest, BBQuest_QuestData and the tests with Lua 5.1.
* `tools/data/build_questdata.py` validates references, coordinates and prerequisite cycles while it builds, and
  writes `docs/generated/questdata-report.md`.
* `/bbq quests validate` runs the same model validation in game, including problems in the override layers.

## 3. Manual checks without the game (not yet run)

* Read the generated report diff after each data rebuild.
* Review `ForeverOverrides.lua` entries: each one needs a source.

## 4. In-game checks (need a WoW Forever client; none done yet)

Install by copying `BBQuest` and `BBQuest_QuestData` into `World of Warcraft\_forever_\Interface\AddOns`. A fresh
character is best.

1. **Load.** No Lua errors at login (`/bbq errors`). The "Quests" tab appears. If OneForAll is also installed, BB
   Quest's settings start as a copy of it and OneForAll still works unchanged.
2. **Data.** `/bbq quests` loads `BBQuest_QuestData` (on demand). Settings shows the data line and the route time.
   With QuestieDB installed, "In use" should say "installed QuestieDB". Switch with `/bbq quests source packaged` and
   back with `/bbq quests source auto`, and watch for a stutter on the first open (the live records are converted
   then).
3. **Valley of Trials (orc or troll).** The first step is "Pick up Your Place In The World from Kaltunk", and the route
   matches the offline slice (`python tests/run.py realdata`).
4. **Events.** Accept a quest: the route moves to its work. Finish the objectives: the turn-in comes next. Abandon:
   the pickup comes back. Turn in: the follow-ups appear. Change zone with scope "zone": the route switches maps.
5. **Completion.** Check that `C_QuestLog.IsQuestFlaggedCompleted` works on Forever: `/bbq quests why <id of a quest
   you did>` should say "server completion flag".
6. **Log size.** Check `C_QuestLog.GetMaxNumQuestsCanAccept` or `MAX_QUESTLOG_QUESTS`. If neither exists, Settings
   says 20 was assumed.
7. **Map.** Open the world map: numbered markers show on the current zone only, never on other zones. Hovering shows
   the reason for the step. TomTom (optional) gets one waypoint.
8. **Next-step frame.** Drag it, reload: the position is kept. "Ignore" hides the quest, and Ignored → click restores
   it.
9. **Migration.** `/reload` twice: marks and the ignore list are unchanged.
10. **Performance.** Watch for stutter on QUEST_LOG_UPDATE bursts (for example looting several quest items).
    Settings → "Last route" gives the time.

Record findings with the client build, and any data errors as overrides with their source.
