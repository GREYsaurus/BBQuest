-- Found quests (the Undercity library books): the book in the world starts the quest and is its objective, and the
-- librarian both offers and takes it. Picked up only where the book lies; turned in when you are at the librarian.
-- SYNTHETIC fixtures.
local BBQ = NS.BBQ

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Librarian", { [1] = { { 50, 50 } } })
  H.Object(d, 30, "Scrolls", { [2] = { { 40, 40 } } })
  H.Item(d, 40, "Old Almanac", {}, { 30 })
  H.Quest(d, 1, { name = "Old Almanac", level = 5, reqLevel = 1, startNpcs = { 10 }, startObjects = { 30 }, endNpcs = { 10 },
                  objectives = { i = { 40 } } })
  -- an ordinary object-started quest whose item comes from somewhere else keeps its NPC giver
  H.Object(d, 31, "Notice", { [2] = { { 60, 60 } } })
  H.Item(d, 41, "Pelt", {}, { 32 })
  H.Object(d, 32, "Crate", { [2] = { { 70, 70 } } })
  H.Quest(d, 2, { name = "Pelts", level = 5, reqLevel = 1, startNpcs = { 10 }, startObjects = { 31 }, endNpcs = { 10 },
                  objectives = { i = { 41 } } })
  return d
end

T("B1 a book is picked up where it lies, not from the librarian", function()
  local m = H.Model(world())
  H.ok(m:FoundAt(m:Quest(1)), "the almanac is a found quest"); H.no(m:FoundAt(m:Quest(2)), "Pelts is not")
  local pts = m:StartPoints(m:Quest(1))
  H.eq(#pts, 1, "one start point"); H.eq(pts[1].who, "Scrolls", "the book itself")
  H.eq(#m:StartPoints(m:Quest(2)), 2, "Pelts: the NPC and the notice")
  local route = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 50, y = 51 }, scope = { [1] = true } })
  H.no(H.StepIndex(route, "pickup", 1), "at the librarian: no book pickup (" .. H.Describe(m, route) .. ")")
  route = H.Plan(m, H.Progress({}), { pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true } })
  local i = H.StepIndex(route, "pickup", 1)
  H.ok(i and route.steps[i].who == "Scrolls", "next to the book: pick it up there (" .. H.Describe(m, route) .. ")")
end)

T("B2 the book goes back to the librarian when you are there", function()
  local m = H.Model(world())
  local p = H.Progress({}); p:SetLog({ H.Log(1, true) })
  local route = H.Plan(m, p, { pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true } })
  H.no(H.StepIndex(route, "turnin", 1), "far from the librarian: not routed")
  H.eq(route.notes[1], "turn in to Librarian in Fixture Vale; routed when you are there", "the note says where")
  p = H.Progress({}); p:SetLog({ H.Log(1, true) })
  route = H.Plan(m, p, { pos = { map = 1, x = 49, y = 49 }, scope = { [1] = true } })
  H.eq(H.StepIndex(route, "turnin", 1), 1, "at the librarian: turn it in")
end)

T("B3 a book above your level is still picked up: it is no fight", function()
  local d = world()
  d.quests[1][BBQ.Schema.QUEST.level] = 20 -- the library books are level 20, 35 or 45 quests that anyone can do
  local m = H.Model(d)
  local route = H.Plan(m, H.Progress({}), { level = 8, pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true } })
  H.ok(H.StepIndex(route, "pickup", 1), "a level-8 character picks up a level-20 book (" .. H.Describe(m, route) .. ")")
end)

T("B4 a book never leads the route by level: nearer work comes first, the book when it is on the way", function()
  local d = world()
  H.KillQuest(d, 3, 10, 20, { name = "Boars", level = 9, reqLevel = 5 })
  H.Npc(d, 20, "Boar", { [2] = { { 85, 85 } } })
  d.npcs[10][6] = { [1] = { { 50, 50 } }, [2] = { { 82, 82 } } } -- the librarian also stands next to the boars
  local m = H.Model(d)
  local route = H.Plan(m, H.Progress({}), { level = 9, pos = { map = 2, x = 80, y = 80 }, scope = { [2] = true } })
  H.ok(route.steps[1].quests[1] ~= 1 and H.StepIndex(route, "pickup", 3) < H.StepIndex(route, "pickup", 1),
    "nearer work before the far book (" .. H.Describe(m, route) .. ")")
  H.ok(H.StepIndex(route, "pickup", 1), "the book later in the same route")
  for _, s in ipairs(route.steps) do for _, w in ipairs(s.why) do H.no(w:find("lowest open level %(1%)"), "no level 1: " .. w) end end
  route = H.Plan(m, H.Progress({}), { level = 9, pos = { map = 2, x = 42, y = 42 }, scope = { [2] = true } })
  local i = H.StepIndex(route, "pickup", 1)
  H.eq(i, 1, "next to it: picked up first (" .. H.Describe(m, route) .. ")")
  H.ok(route.steps[i].why[1]:find("on your way"), "why: " .. route.steps[i].why[1])
end)
