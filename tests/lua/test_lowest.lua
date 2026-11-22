-- The "lowest open level" (the level band's floor and the level term) counts only quests picked up in the route's
-- area. Regression: a level-13 character was shown "level 12 (lowest open: 1)" because a level-1 quest was open in
-- some other zone, and with Balanced's band of 5 the zone's own pickups above level 6 were left out. SYNTHETIC fixtures.
local BBQ = NS.BBQ

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Home Giver", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Far Giver", { [3] = { { 50, 50 } } })
  H.Npc(d, 20, "Wolf", { [1] = { { 25, 25 } } })
  H.Npc(d, 21, "Crab", { [3] = { { 55, 55 } } })
  H.KillQuest(d, 1, 11, 21, { name = "Far Beginner", level = 1, reqLevel = 1 })
  H.KillQuest(d, 2, 10, 20, { name = "Home Wolves", level = 12, reqLevel = 10 })
  return d
end

T("L1 a low quest in another zone does not lower the band for this zone", function()
  local m = H.Model(world())
  local route = H.Plan(m, H.Progress({}), { level = 13, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } })
  H.ok(H.StepIndex(route, "pickup", 2), "the zone's level-12 quest is routed (" .. H.Describe(m, route) .. ")")
  local why = route.steps[1].why[1]
  H.eq(why, "lowest open level (12)", "the band starts at this zone's lowest")
end)

T("L2 with the whole world in the route, the low quest counts again", function()
  local m = H.Model(world())
  local route = H.Plan(m, H.Progress({}), { level = 13, pos = { map = 1, x = 21, y = 21 } })
  local i = H.StepIndex(route, "pickup", 1)
  H.ok(i and route.steps[i].why[1] == "lowest open level (1)", "everywhere: the far level-1 quest is the lowest (" .. H.Describe(m, route) .. ")")
end)
