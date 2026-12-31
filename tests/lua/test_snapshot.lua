-- The quest state in a problem report (Core/Snapshot.lua): one line with the character, settings, completed quests and
-- quest log, so a route another player sees can be planned again offline (tools/dev/replay.py).
local BBQ = NS.BBQ
local S = BBQ.Snapshot

T("snapshot: quest ids, in runs, round trip and stay short", function()
  local ids = {}
  for i = 1, 300 do ids[#ids + 1] = i end           -- one run
  for i = 1000, 5000, 7 do ids[#ids + 1] = i end    -- gaps
  ids[#ids + 1] = 92479
  ids[#ids + 1] = 99127
  local s = S.Ids(ids)
  local back = S.ParseIds(s)
  H.eq(#back, #ids, "as many")
  for i, id in ipairs(ids) do H.eq(back[i], id, "id " .. i) end
  H.ok(#s < #ids * 3, "short: " .. #s .. " characters for " .. #ids .. " quests")
  H.eq(#S.ParseIds(S.Ids({})), 0, "none")
  local u = S.ParseIds(S.Ids({ 30, 10, 20, 10 }))
  H.eq(table.concat(u, ","), "10,20,30", "sorted, once each")
end)

T("snapshot: the whole state round trips, and names no one", function()
  local o = {
    level = 34, race = 5, class = 1, faction = "Horde", pos = { map = 1434, x = 32.04, y = 29.4 },
    preset = "leveling", scope = "level", ahead = 3, flights = false, flightPoints = true, hearth = true,
    include = { dungeon = true, group = false, raid = false }, done = { 7, 18, 33, 783 },
    log = { { id = 6, complete = true, objectives = { { have = 1, need = 1, finished = true } } },
            { id = 15, complete = false, objectives = { { have = 0, need = 10, finished = false } } },
            { id = 1712, complete = false, objectives = {} } },
    ignored = { [95534] = true }, ignoredZones = { [1429] = true, [1411] = true },
  }
  local line = S.Encode(o)
  H.ok(line:find("^BBQ1|"), "starts with its version: " .. line)
  H.no(line:find("\n", 1, true), "one line")
  local b = S.Decode(line)
  H.ok(b, "decodes")
  H.eq(b.level, 34)
  H.eq(b.race, 5)
  H.eq(b.class, 1)
  H.eq(b.faction, "Horde")
  H.eq(b.pos.map, 1434)
  H.eq(b.pos.x, 32.0)
  H.eq(b.pos.y, 29.4)
  H.eq(b.preset, "leveling")
  H.eq(b.scope, "level")
  H.eq(b.ahead, 3)
  H.eq(b.flights, false)
  H.eq(b.flightPoints, true)
  H.eq(b.hearth, true)
  H.ok(b.include.dungeon and not b.include.group and not b.include.raid, "quest kinds")
  H.eq(table.concat(b.done, ","), "7,18,33,783")
  H.eq(#b.log, 3, "the log")
  local byId = {}
  for _, e in ipairs(b.log) do byId[e.id] = e end
  H.ok(byId[6].complete and byId[6].objectives[1].finished and byId[6].objectives[1].have == 1, "a finished one")
  H.ok(not byId[15].complete and byId[15].objectives[1].need == 10 and byId[15].objectives[1].have == 0, "counts")
  H.eq(#byId[1712].objectives, 0, "no objective lines")
  H.ok(b.ignored[95534], "ignored quests")
  H.ok(b.ignoredZones[1429] and b.ignoredZones[1411], "ignored zones")
  H.eq(S.Decode("hello"), nil, "not a snapshot")
  local inText = S.Decode("Quest state: " .. line .. "\nWhat looks wrong: x")
  H.ok(inText and inText.level == 34, "found inside a pasted report")
end)
