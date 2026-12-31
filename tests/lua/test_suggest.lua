-- needs: QuestieDB (S5, S6; the synthetic tests do not)
-- Next-zone suggestions (Core/Suggest.lua) on SYNTHETIC fixtures, and on real data (installed QuestieDB, offline).
local BBQ = NS.BBQ
local Suggest = BBQ.Suggest

-- A level-20 character standing on map 1 (Fixture Vale), which has nothing left. Other maps:
--   2 Fixture Ridge (next door), 6 Distant Moor (same continent, far), 3 Far Isle (other continent, no boat),
--   4 Fixture Deeps (an instance).
local function world()
  local d = H.Data()
  d.maps[6] = { name = "Distant Moor", continent = 1, rect = { 0, 5000, 1000, 6000 } }
  H.Npc(d, 101, "Ridge Giver", { [2] = { { 30, 50 } } })
  H.Npc(d, 102, "Moor Giver", { [6] = { { 50, 50 } } })
  H.Npc(d, 103, "Isle Giver", { [3] = { { 50, 50 } } })
  H.Npc(d, 104, "Deeps Giver", { [4] = { { 50, 50 } } })
  H.Npc(d, 105, "Vale Giver", { [1] = { { 50, 50 } } })
  H.Npc(d, 900, "Mob", { [1] = { { 40, 40 } } })
  return d
end

local function eval(model, o)
  o = o or {}
  local p = H.Progress(o.done or {})
  p:SetLog(o.log or {})
  local ctx = H.Ctx(model, p, { level = o.level or 20, faction = "Horde", ahead = 3 })
  return BBQ.Eligibility.New(ctx):Evaluate(), ctx
end

local POS = { map = 1, x = 90, y = 50 }

local function zones(model, ev, ctx, o)
  o = o or {}
  return Suggest.Zones(model, ev, { pos = o.pos or POS, travel = ctx.travel, preset = o.preset or "balanced",
    exclude = o.exclude or { [1] = true }, max = o.max })
end

T("S1b Leveling (beta): a zone whose pick-ups the route skips (far below you, leading to nothing) is not suggested", function()
  -- a level 31 Hunter on Leveling (beta) was sent to Thunder Bluff for "7 quests to pick up, level 8-34"; there the
  -- route skipped them all (Leveling.Skip) and the frame went on suggesting Thunder Bluff
  local d = world()
  H.KillQuest(d, 1, 101, 900, { level = 10 })
  H.KillQuest(d, 2, 101, 900, { level = 12 })
  H.KillQuest(d, 3, 102, 900, { level = 29 })
  local m = H.Model(d)
  local ev, ctx = eval(m, { level = 30 })
  H.eq(ev.state[1], "available", "the low quest is available")
  local function names(list)
    local out = {}
    for _, z in ipairs(list) do out[#out + 1] = z.name end
    return table.concat(out, ",")
  end
  local balanced = Suggest.Zones(m, ev, { pos = POS, travel = ctx.travel, preset = "balanced", exclude = { [1] = true }, level = 30 })
  H.ok(names(balanced):find("Fixture Ridge", 1, true), "balanced: the low quests count as before: " .. names(balanced))
  local lv = Suggest.Zones(m, ev, { pos = POS, travel = ctx.travel, preset = "leveling", exclude = { [1] = true }, level = 30 })
  H.no(names(lv):find("Fixture Ridge", 1, true), "leveling: not the zone of skipped quests: " .. names(lv))
  H.ok(names(lv):find("Distant Moor", 1, true), "leveling: the zone with quests worth taking: " .. names(lv))
end)

T("S1 zones with work are ranked: near and busy first, unknown routes last, instances and here never", function()
  local d = world()
  H.KillQuest(d, 1, 101, 900, { level = 20 })
  H.KillQuest(d, 2, 101, 900, { level = 21 })
  H.KillQuest(d, 3, 102, 900, { level = 20 })
  H.KillQuest(d, 4, 103, 900, { level = 20 })
  H.KillQuest(d, 5, 103, 900, { level = 20 })
  H.KillQuest(d, 6, 103, 900, { level = 20 })
  H.KillQuest(d, 7, 104, 900, { level = 20 })
  H.KillQuest(d, 8, 105, 900, { level = 20 })
  local m = H.Model(d)
  local ev, ctx = eval(m)
  local list, total = zones(m, ev, ctx, { max = 10 })
  H.eq(total, 3, "three candidate zones (not here, not the instance)")
  H.eq(list[1].map, 2, "next door with two quests first")
  H.eq(list[2].map, 6, "far but reachable second")
  H.eq(list[3].map, 3, "other continent without a boat last")
  H.eq(list[3].yards, nil, "its distance stays unknown")
  H.eq(#list[1].pickups, 2, "pickups counted")
  H.eq(list[1].minLevel, 20)
  H.eq(list[1].maxLevel, 21)
  H.ok(list[1].yards and list[1].yards > 0, "distance estimated")
  H.ok(list[1].point and list[1].point.who == "Ridge Giver", "nearest giver kept for the map button")
  H.ok(Suggest.Text(list[1]):find("Fixture Ridge %(2 quests, level 20%-21"), Suggest.Text(list[1]))
  H.eq(#zones(m, ev, ctx), 3, "default cut: 3")
  H.eq(#zones(m, ev, ctx, { max = 1 }), 1, "cut to max")
end)

T("S2 lower levels first follows the preset", function()
  local d = world()
  H.KillQuest(d, 1, 101, 900, { level = 20 })
  H.KillQuest(d, 2, 101, 900, { level = 20 })
  H.KillQuest(d, 3, 102, 900, { level = 12, reqLevel = 10 })
  local m = H.Model(d)
  local ev, ctx = eval(m)
  H.eq(zones(m, ev, ctx, { preset = "strict" })[1].map, 6, "strict: the level-12 quest's zone, though far")
  H.eq(zones(m, ev, ctx, { preset = "travel" })[1].map, 2, "travel-efficient: the near zone")
end)

T("S3 only work this character can do counts; turn-ins count", function()
  local d = world()
  H.KillQuest(d, 1, 101, 900, { level = 30, reqLevel = 28 })       -- too high: blocked by level
  H.KillQuest(d, 2, 101, 900, { level = 20, races = 1 })           -- human only: ineligible for the orc
  H.KillQuest(d, 3, 101, 900, { level = 20, preAll = { 99 } })     -- prerequisite not done
  H.KillQuest(d, 99, 105, 900, { level = 20 })                     -- here (excluded map)
  H.Quest(d, 4, { level = 20, startNpcs = { 105 }, endNpcs = { 102 } }) -- in the log, ready, turned in on map 6
  local m = H.Model(d)
  local ev, ctx = eval(m, { log = { H.Log(4, true) } })
  H.eq(ev.state[4], "ready", "fixture: quest 4 ready")
  local list = zones(m, ev, ctx, { max = 10 })
  H.eq(#list, 1, "only the turn-in zone")
  H.eq(list[1].map, 6)
  H.eq(#list[1].turnins, 1)
  H.eq(#list[1].pickups, 0)
  H.ok(table.concat(list[1].why, " "):find("1 to turn in"), "reason says so")
end)

T("S4 no position: still ranked, distances unknown, nothing invented", function()
  local d = world()
  H.KillQuest(d, 1, 101, 900, { level = 20 })
  H.KillQuest(d, 3, 102, 900, { level = 18 })
  local m = H.Model(d)
  local ev, ctx = eval(m)
  local list = Suggest.Zones(m, ev, { travel = ctx.travel, preset = "balanced", exclude = {} })
  H.eq(#list, 2)
  for _, z in ipairs(list) do H.eq(z.yards, nil, z.name .. " distance unknown") end
  H.eq(list[1].map, 6, "lower level first when distance is unknown everywhere")
end)

T("S5 real data: a level-1 orc in Durotar gets Horde zones with level-appropriate quests", function()
  local data = LiveData()
  local m = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, {})
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(m, p, { level = 1, raceId = 2, classId = 1, faction = "Horde", transitions = NS.ZONE_TRANSITIONS,
    transports = data.travel.transports })
  local ev = BBQ.Eligibility.New(ctx):Evaluate()
  local t0 = os.clock()
  local list, total = Suggest.Zones(m, ev, { pos = { map = 1411, x = 43.3, y = 68.5 }, travel = ctx.travel,
    preset = "balanced", exclude = { [1411] = true } })
  local ms = (os.clock() - t0) * 1000
  H.ok(#list > 0, "some zone suggested")
  for _, z in ipairs(list) do
    H.ok(z.map ~= 1411, "never Durotar itself")
    H.ok(z.minLevel == nil or z.minLevel <= 4, z.name .. ": nothing above level 1 + 3")
    for _, id in ipairs(z.pickups) do H.eq(ev.state[id], "available", "only available quests") end
  end
  local lines = {}
  for i, z in ipairs(list) do lines[#lines + 1] = i .. ". " .. Suggest.Text(z) .. " - " .. z.why[#z.why] end
  H.note(string.format("level-1 orc in Durotar, %d candidate zones (%.0f ms):\n         %s", total, ms, table.concat(lines, "\n         ")))
end)

T("S6 real data: a level-22 orc who has been playing gets zones near level 22", function()
  local data = LiveData()
  local m = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, {})
  -- has done every quest up to level 14 (a character that played before installing BB Quest)
  local done = {}
  for _, id in ipairs(m:QuestIds()) do
    local q = m:Quest(id)
    local lv = q.level and q.level > 0 and q.level or q.reqLevel
    if lv and lv <= 14 then done[id] = true end
  end
  local p = H.Progress(done)
  p:SetLog({})
  local ctx = H.Ctx(m, p, { level = 22, raceId = 2, classId = 1, faction = "Horde", transitions = NS.ZONE_TRANSITIONS,
    transports = data.travel.transports })
  local ev = BBQ.Eligibility.New(ctx):Evaluate()
  local list, total = Suggest.Zones(m, ev, { pos = { map = 1413, x = 51.5, y = 30.3 }, travel = ctx.travel,
    preset = "balanced", exclude = { [1413] = true } }) -- standing in the Crossroads, the Barrens left out
  H.ok(#list > 0, "some zone suggested")
  for _, z in ipairs(list) do
    H.ok(z.minLevel and z.minLevel >= 15 and z.minLevel <= 25, z.name .. ": level " .. tostring(z.minLevel))
  end
  local lines = {}
  for i, z in ipairs(list) do lines[#lines + 1] = i .. ". " .. Suggest.Text(z) end
  H.note(string.format("level-22 orc in the Barrens (quests up to 14 done), %d candidate zones:\n         %s", total, table.concat(lines, "\n         ")))
end)

T("S7 Friend of the Library does not draw you to the librarian's zone without a library book", function()
  local d = world()
  -- the librarian on map 2 takes the Old Almanac (a book lying on map 6); Friend of the Library needs one in the bags
  H.Object(d, 30, "Scrolls", { [6] = { { 40, 40 } } })
  H.Item(d, 40, "Old Almanac", {}, { 30 })
  H.Quest(d, 1, { name = "Old Almanac", level = 20, reqLevel = 1, startNpcs = { 101 }, startObjects = { 30 }, endNpcs = { 101 },
                  objectives = { i = { 40 } } })
  H.Quest(d, 78150, { name = "Friend of the Library", level = 20, reqLevel = 1, startNpcs = { 101 }, endNpcs = { 101 } })
  local m = H.Model(d)
  local ev, ctx = eval(m)
  H.eq(ev.state[78150], "available")
  local list = zones(m, ev, ctx)
  for _, z in ipairs(list) do H.ok(z.map ~= 2, "no book: not a reason to go to " .. z.name) end
  list = Suggest.Zones(m, ev, { pos = POS, travel = ctx.travel, preset = "balanced", exclude = { [1] = true },
    hasItem = function(id) return id == 40 end })
  H.ok(list[1] and list[1].map == 2 and H.contains(list[1].pickups, 78150), "with a book in the bags: go and get it")
end)
