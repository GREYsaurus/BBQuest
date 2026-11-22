# BB's Tour Guide: quest data, sources and overrides

## Layers

The model (`BBQuest/Core/Model.lua`) reads three layers. Lowest comes first, and a later layer wins field by field.
No layer ever modifies another.

1. **upstream**: the installed QuestieDB addon, read live (required).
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
| QuestieDB (github.com/Questie/QuestieDB) | quests, NPCs, objects, items, spawns | whatever the player has installed (tested: 1.1.4) | GPL-3.0 (see THIRD_PARTY_NOTICES.md for the caveat on historic content) | Read live in game through `LibQuestieDB`; nothing is copied |
| Questwarden (github.com/GREYsaurus/Questwarden) | ZoneGeo, Travel, QuestTimers (its QuestieDB Forever import, v1.0.10) | commit `0fa8ef0` | GPL-3.0-only | Read from a local checkout by `tools/data/build_geometry.py` |
| WoW Forever client tables (wago.tools, product `wowf`) | UiMapAssignment (map rectangles), TaxiNodes/TaxiPath | build 1.60.1.70755 | Game data tables, used for geometry only | Through Questwarden's ZoneGeo / Travel |
| CMaNGOS classic-db | quest time limits | through Questwarden | GPL-2.0-or-later / GPL-3.0 | timers |
| Carbonite (through OneForAll's generated table) | zone crossing points | v12.1.0 | GPL-3.0-or-later | `BBQuest/Data/ZoneTransitions.lua`, a fixed copy |
| OneForAll_Forever 6.2.13 dungeon files | quest ids per dungeon / raid, grouping level | 6.2.13 (`7e1466f`) | GPL-3.0-or-later | `BBQuest/Data/Dungeons.lua`, a fixed copy; the ids themselves come from QuestieDB Forever |
| Questie (github.com/Questie/Questie) | quests not offered in this game (promotions, removed, duplicates) | 12.12.0 snapshot; live from the installed addon when present | GPLv3 reuse allowed by the Questie team, with an "all rights reserved" caveat for historic contributions (THIRD_PARTY_NOTICES.md) | `BBQuest/Data/Hidden.lua` (ids only, `tools/data/build_hidden.py`), or Questie's own list at runtime |
| QuestieDB (installed addon) | innkeeper NPC ids | the installed version when built | GPL | `BBQuest/Data/Inns.lua` (ids only, `tools/data/build_inns.py`); names and places read live |
| Wowhead (Classic / Forever) | **not imported** | n/a | Terms do not allow bulk reuse | Only to check one fact at a time; cite it in the override's `source`. Never scraped. |

All data is acquired **outside the game**. The addon reads only its own files, the installed QuestieDB addon's API
and the client's own APIs.

## What ships where

| Folder | Contents | Loaded |
|---|---|---|
| `BBQuest/Data` | `Maps.lua` (map rectangles, area to map), `Travel.lua` (boats, zeppelins, flight nodes), `Timers.lua` (quest time limits), `ZoneTransitions.lua`, `Dungeons.lua`, `Hidden.lua` (quests not offered), `ForeverOverrides.lua` | always, about 85 KB |
| QuestieDB addon (separate) | quests, NPCs, objects, items | its own; BB's Tour Guide reads it on first use |

## Regenerating the geometry

```
python tools/data/build_geometry.py --questwarden "C:\path\to\Questwarden"
```

The script loads Questwarden's Forever database with Lua 5.1 (lupa) and writes `BBQuest/Data/{Maps,Travel,Timers}.lua`
(`--core-out`) and `docs/generated/questdata-report.md` (provenance and a validation of the import). Quest records are
not written: BB's Tour Guide reads them from QuestieDB. Review the diff before committing new geometry.

## Keeping up with QuestieDB

WoW addons cannot reach the internet. Every update happens outside the game. Options, in order of value:

1. **Live adapter (built; the only quest source).** `BBQuest/Core/QuestieSource.lua` reads the installed QuestieDB
   addon through its public in-game API: `LibQuestieDB`, contract v4. QuestieDB's own correction layers, Forever fixes
   included, are already applied. Updating QuestieDB in the CurseForge or Wago app therefore updates the guide's quest
   data with no BB's Tour Guide release.
   * QuestieDB is a required dependency, so the game does not load BB's Tour Guide without it. A QuestieDB whose contract is
     not 4 is refused, and the quest window and next-step frame say why. There is no fallback.
   * QuestieDB records are converted lazily into the guide's positional layout (`Core/Schema.lua`). Kill-credit groups
     are flattened. Spawns are mapped area → uiMap through the guide's area table, then QuestieDB's ZoneDB tables,
     walking subzone parents.
   * Always from the guide's own `BBQuest/Data`: map rectangles, boats and zeppelins, flight nodes, quest time limits.
     QuestieDB has none of these.
   * QuestieDB 1.1.4: 6,079 quests, with Forever's race masks (bits 33 and 34 for the new races).
2. **Geometry:** rebuilt by hand with the command above, when the client's maps or transports change.

## Refreshing the list of quests not offered

```
python tools/data/build_hidden.py --questie "<WoW>\_forever_\Interface\AddOns\Questie"
```

It evaluates Questie's `QuestieQuestBlacklist.lua` the way Questie does on WoW Forever (Era content, `IsForever`) and
writes the quest ids to `BBQuest/Data/Hidden.lua`. Players with Questie installed always get Questie's current list in
game; the snapshot only matters for players with QuestieDB alone.
