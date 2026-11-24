-- Found quests (the Undercity library books): the data lists the book in the world as a start and as the source of
-- the only objective item. On WoW Forever the book gives the item only (seen in game: no quest in the log); the
-- librarian offers the quest and takes it at once. So: get the book where it lies, bring it to the librarian.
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

T("B1 the book is collected where it lies, without a quest; the librarian gives the quest", function()
  local m = H.Model(world())
  local found, item = m:FoundAt(m:Quest(1))
  H.ok(found and found[30], "the almanac is a found quest"); H.eq(item, 40, "its item")
  H.no(m:FoundAt(m:Quest(2)), "Pelts is not (its item comes from a crate)")
  H.eq(m:StartPoints(m:Quest(1))[1].who, "Librarian", "the quest itself is picked up from the librarian")
  H.eq(#m:StartPoints(m:Quest(1)), 1, "not from the scrolls")
  H.eq(m:FoundPoints(m:Quest(1))[1].who, "Scrolls", "the book lies at the scrolls")
  local route = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 50, y = 51 }, scope = { [1] = true } })
  H.no(H.StepIndex(route, "pickup", 1), "at the librarian without the book: nothing (" .. H.Describe(m, route) .. ")")
  route = H.Plan(m, H.Progress({}), { pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true } })
  H.eq(route.steps[1].kind, "getitem", "next to the book: get it (" .. H.Describe(m, route) .. ")")
  H.eq(BBQ.Planner.StepText(m, route.steps[1]), "Get Old Almanac from Scrolls", "step text")
  H.ok(route.steps[1].why[#route.steps[1].why]:find("then bring it to Librarian in Fixture Vale"), "says where it goes")
  H.no(H.StepIndex(route, "pickup", 1), "no quest pickup at the book")
end)

T("B2 with the book in your bags: bring it to the librarian when you are there", function()
  local m = H.Model(world())
  local bags = function(id) return id == 40 end
  local route = H.Plan(m, H.Progress({}), { pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true }, hasItem = bags })
  H.no(H.StepIndex(route, "getitem", 1), "not collected again")
  H.eq(route.notes[1], "bring Old Almanac to Librarian in Fixture Vale; routed when you are there", "note")
  route = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 49, y = 49 }, scope = { [1] = true }, hasItem = bags })
  H.eq(H.StepIndex(route, "pickup", 1), 1, "at the librarian: accept it")
  H.eq(BBQ.Planner.StepText(m, route.steps[1]), "Bring Old Almanac to Librarian and accept Old Almanac", "step text")
  H.eq(H.StepIndex(route, "turnin", 1), 2, "then hand it in, no trip back to the book")
  H.no(H.StepIndex(route, "work", 1), "no work step: the book is in your bags")
  local p = H.Progress({}); p:SetLog({ H.Log(1, true) })
  route = H.Plan(m, p, { pos = { map = 2, x = 41, y = 41 }, scope = { [2] = true }, hasItem = bags })
  H.eq(route.notes[1], "turn in to Librarian in Fixture Vale; routed when you are there", "accepted but away: the turn-in note")
end)

T("B3 the whole way in one route when both places are in it, at any level", function()
  local d = world()
  d.quests[1][BBQ.Schema.QUEST.level] = 20 -- the library books are level 20, 35, 45 or 60 quests that anyone can do
  local m = H.Model(d)
  local route = H.Plan(m, H.Progress({}), { level = 8, pos = { map = 2, x = 41, y = 41 } })
  local g, b, t = H.StepIndex(route, "getitem", 1), H.StepIndex(route, "pickup", 1), H.StepIndex(route, "turnin", 1)
  H.ok(g and b and t and g < b and b < t, "get, bring, turn in (" .. H.Describe(m, route) .. ")")
end)

T("B4 a book never leads the route by level: nearer work comes first, the book when it is on the way", function()
  local d = world()
  H.KillQuest(d, 3, 10, 20, { name = "Boars", level = 9, reqLevel = 5 })
  H.Npc(d, 20, "Boar", { [2] = { { 85, 85 } } })
  d.npcs[10][6] = { [1] = { { 50, 50 } }, [2] = { { 82, 82 } } } -- the librarian also stands next to the boars
  local m = H.Model(d)
  local route = H.Plan(m, H.Progress({}), { level = 9, pos = { map = 2, x = 80, y = 80 }, scope = { [2] = true } })
  H.ok(route.steps[1].quests[1] ~= 1 and H.StepIndex(route, "pickup", 3) < H.StepIndex(route, "getitem", 1),
    "nearer work before the far book (" .. H.Describe(m, route) .. ")")
  for _, s in ipairs(route.steps) do for _, w in ipairs(s.why) do H.no(w:find("lowest open level %(1%)"), "no level 1: " .. w) end end
  route = H.Plan(m, H.Progress({}), { level = 9, pos = { map = 2, x = 42, y = 42 }, scope = { [2] = true } })
  H.eq(H.StepIndex(route, "getitem", 1), 1, "next to it: collected first (" .. H.Describe(m, route) .. ")")
  H.ok(route.steps[1].why[1]:find("right here"), "why: " .. route.steps[1].why[1])
end)

T("B5 standing at the book, it comes before nearby quests with bigger bonuses", function()
  local d = world()
  H.Npc(d, 12, "Chain Giver", { [2] = { { 45, 45 } } })
  H.KillQuest(d, 6, 12, 20, { name = "Chain Start", level = 5, reqLevel = 1 })
  H.KillQuest(d, 7, 12, 20, { name = "Chain Next", level = 5, reqLevel = 1, preAll = { 6 } })
  H.Npc(d, 20, "Boar", { [2] = { { 46, 46 } } })
  local m = H.Model(d)
  local route = H.Plan(m, H.Progress({}), { pos = { map = 2, x = 40.5, y = 40.5 }, scope = { [2] = true } })
  H.eq(route.steps[1].kind, "getitem", "the book first (" .. H.Describe(m, route) .. ")")
end)

T("B-friend Friend of the Library: offered only while you carry a library book, taken before the book is handed in", function()
  local d = world()
  H.Quest(d, 78150, { name = "Friend of the Library", level = 5, reqLevel = 1, startNpcs = { 10 }, endNpcs = { 10 } })
  local m = H.Model(d)
  H.deepEq(m:BooksFor(m:Quest(78150)), { [40] = true }, "the books the librarian takes")
  H.eq(m:BooksFor(m:Quest(1)), nil, "other quests: no book needed")
  local at = { level = 20, pos = { map = 1, x = 50, y = 51 }, scope = { [1] = true } }
  local route = H.Plan(m, H.Progress({}), at)
  H.no(H.StepIndex(route, "pickup", 78150), "no book: not offered (" .. H.Describe(m, route) .. ")")
  H.eq(route.notes[78150], "offered only while you carry a library book; bring one first", "note")
  at.hasItem = function(id) return id == 40 end
  route = H.Plan(m, H.Progress({}), at)
  local f, b = H.StepIndex(route, "pickup", 78150), H.StepIndex(route, "pickup", 1)
  H.ok(f and b and f < b, "with a book: Friend first, then the book (" .. H.Describe(m, route) .. ")")
  -- the whole way: get the book, then Friend, then hand the book in
  route = H.Plan(m, H.Progress({}), { level = 20, pos = { map = 2, x = 41, y = 41 } })
  local g = H.StepIndex(route, "getitem", 1)
  f, b = H.StepIndex(route, "pickup", 78150), H.StepIndex(route, "pickup", 1)
  H.ok(g and f and b and g < f and f < b, "get, Friend, bring (" .. H.Describe(m, route) .. ")")
end)
