# Developer tools (never released)

Everything in this folder is for the developers' own testing. None of it is part of BB's Tour Guide as you install it:
releases zip up the `BBQuest` folder only, so nothing here reaches CurseForge, WoWInterface or the GitHub release
downloads, and nothing here runs for anyone who installs the add-on.

## Play recorder

`PlayLog.lua` records how a test character actually plays, so the route can be checked and tuned against real play
rather than only offline estimates. It keeps:

* the route's next step each time it changes
* quests taken, offered, handed in and abandoned, and whether each was on the route
* where objective counts went up, kills, and time in combat
* experience from quests and from everything else
* level-ups, deaths, and hearthstone use
* your position while you move, and whether you are mounted or flying
* each map's real size
* slow updates and errors

It writes only to that character's own saved variables on the developer's PC (`BBQuestCharDB.playLog`). Nothing is
sent anywhere.

* `python tools/dev/sync_dev.py` copies `BBQuest` to the game's AddOns folder and adds the recorder to that copy only.
  It is on at every login there; `/bbq record off` pauses it until the next login, `/bbq record clear` empties it and
  `/bbq record` shows its state. A plain copy of `BBQuest` removes it again.
* `python tools/dev/playlog.py [character]` summarizes a recording offline (needs `pip install lupa`).
* `tests/lua/test_ui_smoke.lua` checks that the recorder is not in the add-on's TOC.
