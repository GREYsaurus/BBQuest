# Third-party notices for BB Quest

BB Quest as a whole is licensed under the **GNU General Public License, version 3 only** (GPL-3.0-only). The full
text is in [LICENSE](LICENSE).

## Code

| Component | Copyright | License | Where |
|---|---|---|---|
| OneForAll_Forever 6.2.13 (the host addon this fork is based on) | (C) 2026 Smoergi | GPL-3.0-or-later, used here under GPL-3.0 | `BBQuest/` except `BBQuest/Completionist/` |
| Questwarden (completionist logic, adapted) | (C) 2026 GREYsaurus | GPL-3.0-only | `BBQuest/Completionist/Core/` (files say which parts) |
| Libraries and data bundled by OneForAll | see `BBQuest/THIRD_PARTY_LICENSES.txt` | various (MIT, GPL) | as listed there |

## Data

* **QuestieDB** (github.com/Questie/QuestieDB), packaged in `BBQuest_QuestData/` through Questwarden's import.
  QuestieDB's license file states that the project is GPL-3.0 and that forks may use it under GPL-3.0. It also notes
  that some historic content may be "all rights reserved" by its original contributors. Before any public release,
  confirm with the QuestieDB maintainers that redistributing the converted Forever data is fine. Until then, treat
  `BBQuest_QuestData` as **for personal use**. BB Quest can also read the user's own installed QuestieDB addon at
  runtime (`Completionist/Core/QuestieSource.lua`), which redistributes nothing. A public build could ship only the map
  and travel tables and require QuestieDB for quest records.
* **Map geometry and travel nodes** come from the WoW Forever client tables, through Questwarden. They are used only
  to compute positions.
* **Zone crossings** come from Carbonite (GPL-3.0-or-later), through OneForAll.

## Distribution blocker

OneForAll's dungeon map images and coordinates (`BBQuest/Data/DungeonMaps.lua` and related files) come from Forever
Simple World Map **with that author's agreement given to OneForAll** (see `BBQuest/THIRD_PARTY_LICENSES.txt`). That
agreement does not automatically cover a fork. **Do not publish BB Quest** until that author extends the agreement, or
those files are removed from the fork.

## Wowhead

No Wowhead data is imported. Wowhead's terms do not permit bulk reuse. Individual facts may be checked there by hand
and recorded as overrides, with the source named.
