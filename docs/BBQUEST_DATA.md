# BB Quest: quest data, sources and overrides

## Layers

The model (`Completionist/Core/Model.lua`) reads three layers. Lowest comes first, and a later layer wins field by
field. No layer ever modifies another.

1. **upstream**: `BBQuest_QuestData/*.lua`, generated, never edited by hand.
2. **forever**: `BBQuest/Completionist/Data/ForeverOverrides.lua`, hand-verified WoW Forever corrections.
3. **user**: overrides in your saved variables (`BBQuestDB.completionist.overrides`).

Every value knows where it came from: `Model:Quest(id).src[field]` is `"upstream"`, `"forever: <source>"` or
`"user: <source>"`. `/bbq quests why <id>` and the quest details show the overridden fields. An override without a
`source` is ignored and reported by `/bbq quests validate`. Unknown values stay `nil`: no level, position or
restriction is ever invented.

### Override entry

```lua
{ kind = "quest" | "npc" | "object" | "item", id = 1234,
  field = "reqLevel", value = 3,                 -- one field (names: Completionist/Core/Schema.lua), or
  record = { ... },                              -- a whole record (a Forever-only quest), positional layout
  source = "where it was verified (required)",
  reason = "what was wrong",
  verified = "2026-11-21, in game, level 12 orc" }
```

`value = BBQ.Schema.NONE` clears a field, for example a prerequisite that Forever removed.

## Sources

| Source | What | Version | License / terms | How it is used |
|---|---|---|---|---|
| QuestieDB (github.com/Questie/QuestieDB) | quests, NPCs, objects, items, spawns | v1.0.10, commit `a37877c1490027ee48e5722bf602adf34f95a6dc` | GPL-3.0 (see THIRD_PARTY_NOTICES.md for the caveat on historic content) | Via Questwarden's import, with quest correction layers applied |
| Questwarden (github.com/GREYsaurus/Questwarden) | the import above; ZoneGeo, Travel, QuestTimers, RaceClass | commit `0fa8ef0` | GPL-3.0-only | Read from a local checkout by `tools/data/build_questdata.py` |
| WoW Forever client tables (wago.tools, product `wowf`) | UiMapAssignment (map rectangles), TaxiNodes/TaxiPath | build 1.60.1.70755 | Game data tables, used for geometry only | Through Questwarden's ZoneGeo / Travel |
| CMaNGOS classic-db | quest time limits | through Questwarden | GPL-2.0-or-later / GPL-3.0 | timers |
| Carbonite (through OneForAll) | zone crossing points | v12.1.0 | GPL-3.0-or-later | `FLT.ZONE_TRANSITIONS`, host data |
| Wowhead (Classic / Forever) | **not imported** | n/a | Terms do not allow bulk reuse | Only to check one fact at a time; cite it in the override's `source`. Never scraped. |

All data is acquired **outside the game**. The addon reads only its packaged files and the client's own APIs.

## Regenerating the data

```
python tools/data/build_questdata.py --questwarden "C:\path\to\Questwarden"
```

The script loads Questwarden's Forever database with Lua 5.1 (lupa), converts it to BB Quest's positional layout, and
validates references. It writes `BBQuest_QuestData/*.lua` with input hashes in `Meta.lua`, and
`docs/generated/questdata-report.md`. Review the report diff before committing new data.

## Keeping up with QuestieDB

WoW addons cannot reach the internet. Every update happens outside the game. Options, in order of value:

1. **Live adapter (recommended next step).** QuestieDB 1.1.4 is itself an addon with a public, versioned in-game
   API: `LibQuestieDB` contract v4, with `RequireContract`, `QuestDB.Get(id, key)`, `GetAllIds`, `GetProvenance` and
   `RegisterCorrection`. Its own Forever corrections are already applied. When the QuestieDB addon is installed, an
   adapter could read it at runtime and use the packaged `BBQuest_QuestData` only as a fallback. Updating QuestieDB in
   the CurseForge or Wago app would then update BB Quest's data with no BB Quest release. This is not built yet.
2. **Automated rebuild.** A scheduled job (for example GitHub Actions) watches QuestieDB releases, runs the import and
   `build_questdata.py`, and opens a pull request with the report diff for review.
3. **Manual rebuild** with the command above.
