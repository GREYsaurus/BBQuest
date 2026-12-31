-- Flight paths in travel estimates (Core/Geo.lua): only between flight points the character has discovered, only of
-- its faction, only through discovered points, and only when flying beats walking. SYNTHETIC fixtures.
local BBQ = NS.BBQ
local Geo = BBQ.Geo

-- Maps 1 and 2 (continent 1) are 1000 x 1000 yards each. Nodes: 1 on map 1, 2 on map 2 (far corner), 3 between them
-- on map 1, 4 an Alliance node next to node 1. Links: 1-2 direct, 1-3, 3-2.
local FLIGHTS = {
  { 1, "West Roost", 1, 6, 6, "H", { 2, 3 } },
  { 2, "East Roost", 2, 94, 94, "H", { 1, 3 } },
  { 3, "Mid Roost", 1, 90, 90, "H", { 1, 2 } },
  { 4, "Alliance Roost", 1, 7, 7, "A", { 2 } },
}
local FAR_A, FAR_B = { map = 1, x = 5, y = 5 }, { map = 2, x = 95, y = 95 }

local function travel(known, faction, flights)
  local m = H.Model(H.Data())
  return BBQ.Geo.Travel.New(m, {}, {}, faction or "Horde", flights or FLIGHTS, known)
end

T("F1 a long trip between two discovered flight points is flown", function()
  local walk = travel(nil):Cost(FAR_A, FAR_B)
  local y, label = travel({ [1] = true, [2] = true }):Cost(FAR_A, FAR_B)
  H.ok(walk and y and y < walk, "flying is cheaper: " .. tostring(y) .. " < " .. tostring(walk))
  H.ok(label:find("fly West Roost to East Roost", 1, true), label)
  H.ok(y >= Geo.FLIGHT_OVERHEAD, "a flight always costs its overhead")
end)

T("F2 undiscovered or other-faction flight points are not used", function()
  local walk = travel(nil):Cost(FAR_A, FAR_B)
  H.eq((travel({ [1] = true }):Cost(FAR_A, FAR_B)), walk, "only one end discovered: walk")
  H.eq((travel({}):Cost(FAR_A, FAR_B)), walk, "nothing discovered: walk")
  local y, label = travel({ [4] = true, [2] = true }, "Horde"):Cost(FAR_A, FAR_B)
  H.eq(y, walk, "a Horde character cannot use the Alliance node: " .. tostring(label))
end)

T("F3 a short trip is walked even with flight points nearby", function()
  local a, b = { map = 1, x = 10, y = 10 }, { map = 1, x = 20, y = 20 }
  local walk = travel(nil):Cost(a, b)
  local y, label = travel({ [1] = true, [2] = true, [3] = true }):Cost(a, b)
  H.eq(y, walk, "walking wins")
  H.ok(not label:find("fly"), label)
end)

T("F4 flights only pass discovered points", function()
  -- without the direct link, 1 -> 2 must go through 3
  local chain = {
    { 1, "West Roost", 1, 6, 6, "H", { 3 } },
    { 2, "East Roost", 2, 94, 94, "H", { 3 } },
    { 3, "Mid Roost", 1, 90, 90, "H", { 1, 2 } },
  }
  local walk = travel(nil, nil, chain):Cost(FAR_A, FAR_B)
  local blocked = travel({ [1] = true, [2] = true }, nil, chain):Cost(FAR_A, FAR_B)
  H.eq(blocked, walk, "the middle point is not discovered: no flight")
  local y, label = travel({ [1] = true, [2] = true, [3] = true }, nil, chain):Cost(FAR_A, FAR_B)
  H.ok(y < walk and label:find("West Roost to East Roost", 1, true), "through the middle point: " .. label)
end)

T("F5 the planner's route reports the flight", function()
  local d = H.Data()
  H.Npc(d, 10, "Far Elder", { [2] = { { 95, 95 } } })
  H.Quest(d, 1, { name = "Far Errand", level = 5, startNpcs = { 10 }, endNpcs = { 10 } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({})
  local r = H.Plan(m, p, { pos = FAR_A, flights = FLIGHTS, known = { [1] = true, [2] = true } })
  local i = H.StepIndex(r, "pickup", 1)
  H.ok(i, "pickup planned")
  local found
  for _, line in ipairs(r.steps[i].why) do
    if line:find("fly West Roost to East Roost", 1, true) then found = true end
  end
  H.ok(found, "the step's reasons name the flight")
end)
