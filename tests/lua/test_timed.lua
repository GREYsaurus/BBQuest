-- Timed quests: once taken, their objectives and turn-in come before anything else, wherever they lead (outside the
-- route's zones too). SYNTHETIC fixtures.
local BBQ = NS.BBQ

-- Giver on map 1 next to you; boars next to you (Near Boars, level 5); scorpids far away on map 2 (Timed Cure, level 9,
-- 45 minutes). The route's area is map 1 only.
local function world(limit)
  local d = H.Data()
  H.Npc(d, 10, "Giver", { [1] = { { 20, 20 } } })
  H.Npc(d, 21, "Boar", { [1] = { { 22, 22 } } })
  H.Npc(d, 30, "Scorpid", { [2] = { { 50, 50 } } })
  H.KillQuest(d, 1, 10, 21, { name = "Near Boars", level = 5 })
  H.KillQuest(d, 2, 10, 30, { name = "Timed Cure", level = 9, timeLimit = limit })
  H.KillQuest(d, 3, 10, 21, { name = "More Boars", level = 5 })
  return d
end
local function plan(d, log, timers)
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog(log)
  local o = { level = 9, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } }
  local ctx = H.Ctx(m, p, o)
  ctx.timers = timers
  return BBQ.Planner.Plan(m, ctx)
end

T("TQ1 a timed quest in the log comes first, even outside the route's zones", function()
  local route = plan(world(2700), { H.Log(2, false), H.Log(1, false) })
  local s = route.steps[1]
  H.ok(s and s.kind == "work" and s.quests[1] == 2, "first: the timed quest's objectives, got " .. tostring(s and s.key))
  H.ok(table.concat(s.why, "|"):find("timed quest", 1, true), table.concat(s.why, "|"))
end)

T("TQ2 without the time limit it would wait: outside the zones and higher level", function()
  local route = plan(world(nil), { H.Log(2, false), H.Log(1, false) })
  for _, s in ipairs(route.steps) do H.ok(s.quests[1] ~= 2, "not routed: " .. s.key) end
end)

T("TQ3 the game's quest timer counts too (no time limit in the data), and its turn-in comes first", function()
  local route = plan(world(nil), { H.Log(2, false), H.Log(1, false) }, { [2] = 1234 })
  H.eq(route.steps[1] and route.steps[1].quests[1], 2, "timer from the game")
  local done = plan(world(2700), { H.Log(2, true), H.Log(1, false) })
  H.eq(done.steps[1] and done.steps[1].key, "turnin:2", "complete: turn it in first")
end)

T("TQ4 not taken yet: no priority for picking it up", function()
  local route = plan(world(2700), { H.Log(1, false) })
  H.ok(route.steps[1] and route.steps[1].quests[1] ~= 2, "first step is not about the timed quest: " .. tostring(route.steps[1] and route.steps[1].key))
end)

T("TQ5 a quest that gives the item a timed quest needs runs on the same clock; no trip for that item itself", function()
  local d = world(nil)
  -- Need for a Cure (4, timed) asks for an antidote (item 500) that Finding the Antidote (5) rewards; the sacs for 5
  -- drop from the far scorpids. A third quest (1) is right here.
  H.Npc(d, 11, "Healer", { [1] = { { 80, 80 } } })
  H.Item(d, 500, "Antidote", { 11 })
  d.items[500][NS.BBQ.Schema.ITEM.questRewards] = { 5 }
  H.Quest(d, 4, { name = "Need for a Cure", level = 9, timeLimit = 2700, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { i = { 500 } } })
  H.KillQuest(d, 5, 11, 30, { name = "Finding the Antidote", level = 9 })
  local route = plan(d, { H.Log(4, false), H.Log(5, false), H.Log(1, false) })
  -- no pick-up first, even one whose objectives share the area (Sim:PickupFirst): the clock runs
  local w = H.StepIndex(route, "work", 5)
  local s = w and route.steps[w]
  H.ok(s and w == 1 and s.timed == 4, "Finding the Antidote first, for the timed quest: " .. tostring(w))
  H.ok(table.concat(s.why, "|"):find("needed for the timed quest Need for a Cure", 1, true), table.concat(s.why, "|"))
  H.eq(H.StepIndex(route, "turnin", 5), w + 1, "then its turn-in (the antidote)")
  H.ok(route.notes[4] and route.notes[4]:find("comes from turning in Finding the Antidote", 1, true), tostring(route.notes[4]))
end)
