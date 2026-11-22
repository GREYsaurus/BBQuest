# Third-party notices for BB Quest

BB Quest is licensed under the **GNU General Public License, version 3 only** (GPL-3.0-only). The full text is in
[LICENSE](LICENSE).

## Code

| Component | Copyright | License | Where |
|---|---|---|---|
| Questwarden (completionist logic, adapted) | (C) 2026 GREYsaurus | GPL-3.0-only | `BBQuest/Core/` (each file says which parts) |
| Questwarden (UI theme and widgets, adapted) | (C) 2026 GREYsaurus | GPL-3.0-only | `BBQuest/UI/Widgets.lua`, the minimap button's placement |

The repository history begins as a fork of OneForAll_Forever 6.2.13 ((C) 2026 Smoergi, GPL-3.0-or-later). Since
0.2.0, none of OneForAll's code, art, locales or dungeon map data ships in BB Quest. Two small data tables were taken
from it; they are listed below.

## Data

* **QuestieDB** (github.com/Questie/QuestieDB). The license file says the project is GPL-3.0 and that forks may use it
  under GPL-3.0. It also notes that some historic content may be "all rights reserved" by its original contributors.
  * **Default use:** BB Quest reads the user's own installed QuestieDB addon at runtime
    (`BBQuest/Core/QuestieSource.lua`). Nothing is redistributed.
  * **`BBQuest_QuestData`** is an optional packaged copy of QuestieDB's Forever data, converted through Questwarden's
    import. Before you publish this folder, ask the QuestieDB maintainers to confirm that redistributing the converted
    data is fine. Until then, treat it as **for personal use**. A public release can ship `BBQuest` alone, since it
    works with QuestieDB alone.
* **Map geometry and travel nodes** (`BBQuest/Data/Maps.lua`, `Travel.lua`) come from the WoW Forever client tables,
  through Questwarden. They are used only to compute positions.
* **Quest time limits** (`BBQuest/Data/Timers.lua`) come from CMaNGOS classic-db through Questwarden (GPL).
* **Zone crossings** (`BBQuest/Data/ZoneTransitions.lua`) come from Carbonite v12.1.0
  (github.com/IrcDirk/Carbonite-Classic, GPL-3.0-or-later; (C) 2007-2012 Carbon Based Creations, LLC, and the
  Carbonite community maintainers). They reached BB Quest through OneForAll's generated table. Only the coordinates
  are used.
* **Dungeon and raid quest lists** (`BBQuest/Data/Dungeons.lua`): the quest ids per dungeon and a grouping level,
  taken once from OneForAll_Forever 6.2.13's dungeon files (GPL-3.0-or-later, used here under GPL-3.0). Those files
  take their quest ids from QuestieDB Forever.
* **Quests not offered in this game** (`BBQuest/Data/Hidden.lua`): the quest ids of Questie's
  `QuestieQuestBlacklist.lua` (Questie 12.12.0, github.com/Questie/Questie), evaluated for WoW Forever. Only ids are
  kept, not Questie's comments or code. The Questie team allows forks and copies under GPLv3. It notes that some
  historic contributions may be "all rights reserved", since not every former contributor has agreed. The Questie name
  and logo are not used. With Questie installed, BB Quest reads Questie's own list at runtime instead.

## Wowhead

No Wowhead data is imported. Wowhead's terms do not permit bulk reuse. Individual facts may be checked there by hand
and recorded as overrides, with the source named.
