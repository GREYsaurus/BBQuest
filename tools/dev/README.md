# Developer tools (never released)

Everything in this folder is for the developers' own testing. None of it is part of BB's Tour Guide as you install it:
releases zip up the `BBQuest` folder only, so nothing here reaches CurseForge, WoWInterface or the GitHub release
downloads, and nothing here runs for anyone who installs the add-on.

## Replaying a problem report

A problem report (`/bbq report`) ends with a quest state line (`BBQ1|...`, Core/Snapshot.lua): level, race and class
ids, faction, where the player stood, the route settings, the completed quests, the quest log's counts, and the quests
and zones they ignore. Numbers only, never a name or realm.

* `python tools/dev/replay.py report.txt [--steps 40] [--why <quest id>]` plans the route again offline from it, with
  the installed QuestieDB, and prints the steps (paste the whole report into the file, or pass the line itself, or
  `-` for stdin). The log's objective lines carry counts only and are matched to the data's objectives in order.
  Zone by level begins with the zone LevelZones would pick; the game keeps its earlier choice, so a report taken
  mid-zone may differ.
* `tests/lua/test_replay.lua` keeps the tool working.
