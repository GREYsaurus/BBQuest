# BB Quest: quest data, sources and overrides

## Layers

The model (`BBQuest/Core/Model.lua`) reads three layers. Lowest comes first, and a later layer wins field by field.
No layer ever modifies another.

1. **upstream**: the installed QuestieDB addon, read live (default), or the packaged copy `BBQuest_QuestData/*.lua`,
   which is generated and never edited by hand.
2. **forever**: `BBQuest/Data/ForeverOverrides.lua`, hand-verified WoW Forever corrections.
3. **user**: overrides in your saved variables (`BBQuestDB.completionist.overrides`).

Every value knows where it came from: `Model:Quest(id).src[field]` is `"upstream"`, `"forever: <source>"` or
`"user: <source>"`. `/bbq why <id>` and the quest details show the overridden fields. An override without a `source`
is ignored and reported by `/bbq validate`. Unknown values stay `nil`: no level, position or
restriction is ever invented.

### Override entry

```lua
{ kind = "quest" | "npc" | "object" | "item", id = 1234,
  field = "reqLevel", value = 3,                 -- one field (names: BBQuest/Core/Schema.lua), or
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
| Carbonite (through OneForAll's generated table) | zone crossing points | v12.1.0 | GPL-3.0-or-later | `BBQuest/Data/ZoneTransitions.lua`, a fixed copy |
| OneForAll_Forever 6.2.13 dungeon files | quest ids per dungeon / raid, grouping level | 6.2.13 (`7e1466f`) | GPL-3.0-or-later | `BBQuest/Data/Dungeons.lua`, a fixed copy; the ids themselves come from QuestieDB Forever |
| Questie (github.com/Questie/Questie) | quests not offered in this game (promotions, removed, duplicates) | 12.12.0 snapshot; live from the installed addon when present | GPLv3 reuse allowed by the Questie team, with an "all rights reserved" caveat for historic contributions (THIRD_PARTY_NOTICES.md) | `BBQuest/Data/Hidden.lua` (ids only, `tools/data/build_hidden.py`), or Questie's own list at runtime |
| Wowhead (Classic / Forever) | **not imported** | n/a | Terms do not allow bulk reuse | Only to check one fact at a time; cite it in the override's `source`. Never scraped. |

All data is acquired **outside the game**. The addon reads only its own files, the installed QuestieDB addon's API
and the client's own APIs.

## What ships where

| Folder | Contents | Loaded |
|---|---|---|
| `BBQuest/Data` | `Maps.lua` (map rectangles, area to map), `Travel.lua` (boats, zeppelins, flight nodes), `Timers.lua` (quest time limits), `ZoneTransitions.lua`, `Dungeons.lua`, `Hidden.lua` (quests not offered), `ForeverOverrides.lua` | always, about 85 KB |
| QuestieDB addon (separate) | quests, NPCs, objects, items | its own; BB Quest reads it on first use |
| `BBQuest_QuestData` (optional) | `Quests`, `Npcs`, `Objects`, `Items`, `Meta` | on demand, only without a usable QuestieDB or with `/bbq source packaged` |

## Regenerating the data

```
python tools/data/build_questdata.py --questwarden "C:\path\to\Questwarden"
```

The script loads Questwarden's Forever database with Lua 5.1 (lupa), converts it to BB Quest's positional layout, and
validates references. It writes:

* `BBQuest/Data/{Maps,Travel,Timers}.lua` (`--core-out`);
* `BBQuest_QuestData/*.lua`, with input hashes in `Meta.lua` (`--out`);
* `docs/generated/questdata-report.md`.

Review the report diff before committing new data. The 0.2.0 split was checked by rebuilding from the same input. All
seven data files came out byte-identical; only the date in `Meta.lua` changed.

## Keeping up with QuestieDB

WoW addons cannot reach the internet. Every update happens outside the game. Options, in order of value:

1. **Live adapter (built, the default).** `BBQuest/Core/QuestieSource.lua` reads the installed QuestieDB addon
   through its public in-game API: `LibQuestieDB`, contract v4. QuestieDB's own correction layers, Forever fixes
   included, are already applied. Updating QuestieDB in the CurseForge or Wago app therefore updates BB Quest's quest
   data with no BB Quest release.
   * Setting: quest window → Settings → "Quest data", or `/bbq source auto|questiedb|packaged`.
     * `auto` (default): the installed QuestieDB when it is present and its contract is compatible, else the
       packaged copy (the optional `BBQuest_QuestData`, loaded only then).
     * `questiedb`: QuestieDB only; the reason is shown when it can't be used.
     * `packaged`: always the packaged copy.
   * Settings shows which source is in use, and why when it fell back.
   * QuestieDB records are converted lazily into the same layout the packaged converter writes. Kill-credit groups
     are flattened the same way as Questwarden's import. Spawns are mapped area → uiMap through the packaged area
     table, then QuestieDB's ZoneDB tables, walking subzone parents.
   * Always from BB Quest's own `BBQuest/Data`: map rectangles, boats and zeppelins, flight nodes, quest time
     limits. QuestieDB has none of these. With QuestieDB installed, `BBQuest_QuestData` is never loaded.
   * A newer QuestieDB that drops contract 4 is refused, and the packaged copy is used instead.
   * Measured offline against QuestieDB 1.1.4 (`tests/lua/test_questiedb_live.lua`):
     * 6,079 quests, 847 more than the packaged copy and none fewer.
     * Of 5,232 shared quests, 4,354 match on name, level, restrictions, givers and prerequisites.
     * Most differences are race masks (714). QuestieDB 1.1.4 uses Forever's masks (bits 33 and 34 for the new
       races), where the packaged copy has older masks that leave those races out. Other differences: prerequisites
       174, start NPCs 136, required level 62, level 54.
     * The live data also locates objectives the packaged copy can't, such as "Wayward Weapons".
2. **Automated rebuild of the packaged fallback.** A scheduled job (for example GitHub Actions) watches QuestieDB releases, runs the import and
   `build_questdata.py`, and opens a pull request with the report diff for review.
3. **Manual rebuild** with the command above.

## Refreshing the list of quests not offered

```
python tools/data/build_hidden.py --questie "<WoW>\_forever_\Interface\AddOns\Questie"
```

It evaluates Questie's `QuestieQuestBlacklist.lua` the way Questie does on WoW Forever (Era content, `IsForever`) and
writes the quest ids to `BBQuest/Data/Hidden.lua`. Players with Questie installed always get Questie's current list in
game; the snapshot only matters for players with QuestieDB alone.
