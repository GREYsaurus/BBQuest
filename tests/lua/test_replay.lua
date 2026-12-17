-- needs: QuestieDB
-- tools/dev/replay.py's planning side (tools/dev/Replay.lua) on a report's quest state line: the Northshire state of
-- a new Human Hunter, as a report would carry it.
py_load(ROOT .. "/tools/dev/Replay.lua")
local BBQ = NS.BBQ

T("replay: a report's quest state line plans the route again (Northshire, Leveling, Zone by level)", function()
  local line = BBQ.Snapshot.Encode({ level = 4, race = 1, class = 3, faction = "Alliance",
    pos = { map = 1429, x = 56.6, y = 51.0 }, preset = "leveling", scope = "level", ahead = 3,
    done = { 7, 18, 33, 783, 3903, 92479 },
    log = { { id = 6, complete = true, objectives = { { have = 1, need = 1, finished = true } } },
            { id = 15, objectives = { { have = 0, need = 10 } } }, { id = 3904, objectives = { { have = 0, need = 8 } } } } })
  H.ok(line:find("|d7.b.f.ku.2eo.1wcg|", 1, true), "the completed quests, short: " .. line)
  local out = Replay("Quest state (to plan this route again; quest numbers only): " .. line .. "\nWhat looks wrong: ", 6, 99127)
  H.ok(out:find("Zone by level: Elwynn Forest", 1, true), "the zone Zone by level picks:\n" .. out)
  H.ok(out:find(" 1. Objectives for Milly's Harvest", 1, true), "step 1 as in game:\n" .. out)
  H.ok(out:find("why 99127 (A Net Disaster): available", 1, true), "a quest's state on request")
  H.ok(Replay("nothing here", 5):find("no quest state line", 1, true), "says so without a line")
end)
