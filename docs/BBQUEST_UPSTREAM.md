# BB's Tour Guide: upstream sources

BB's Tour Guide is now a standalone addon. It has no host addon to merge from. These are the sources it still follows.

## QuestieDB (quest data)

* **At runtime:** the installed QuestieDB addon is read live, so no update is needed in BB's Tour Guide.
* **If QuestieDB's public API changes:** check `BBQuest/Core/QuestieSource.lua` (`QS.CONTRACT`). A newer contract is
  refused until the adapter is updated and `tests/lua/test_questiedb_live.lua` passes against it.
* **Updating the guide's geometry (maps, travel, timers):** see BBQUEST_DATA.md, "Regenerating the geometry".

## Questwarden (completionist logic)

The ported files name the Questwarden functions they adapt. When Questwarden changes those rules (for example
`Classify`, `Special`, or the dropper filter), port the change by hand and add a test.

## OneForAll (history only)

The repository started as a fork of OneForAll_Forever 6.2.13, and the history still shows it. Since 0.2.0 no
OneForAll file ships. Two data tables were taken from it once and are maintained here now:

* `Data/ZoneTransitions.lua`: Carbonite coordinates.
* `Data/Dungeons.lua`: dungeon quest lists.

The git remotes `upstream` (github.com/smoergi/OneForAll_Forever) and `local-oneforall` are no longer needed. They were
left in place; remove them yourself if you want.
