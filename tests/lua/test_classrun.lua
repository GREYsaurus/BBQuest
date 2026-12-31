-- Class quest runs (Core/ClassRun.lua and the planner's focus): which class quests are offered, what a run routes, and
-- that the run follows the chain to its next class quest. SYNTHETIC fixtures.
local BBQ = NS.BBQ
local CR = BBQ.ClassRun

-- A warrior (class 1, mask bit 1). Trial One (warrior) -> Trial Two (warrior, needs One) -> Trial Three (warrior,
-- level 20). Hunter Thing is for hunters (mask bit 3). Sorted Trial has no mask but the warrior QuestSort (-81). Near
-- Boars is a plain quest next to you; the trainer stands far away on another map.
local function world()
  local d = H.Data()
  H.Npc(d, 10, "Village Elder", { [1] = { { 21, 21 } } })
  H.Npc(d, 11, "Warrior Trainer", { [2] = { { 70, 70 } } })
  H.Npc(d, 20, "Boar", { [1] = { { 22, 22 } } })
  H.Npc(d, 21, "Ogre", { [2] = { { 72, 72 } } })
  H.KillQuest(d, 1, 10, 20, { name = "Near Boars", level = 5 })
  H.KillQuest(d, 101, 11, 21, { name = "Trial One", level = 6, classes = 1 })
  H.KillQuest(d, 102, 11, 21, { name = "Trial Two", level = 7, classes = 1, preAll = { 101 } })
  H.KillQuest(d, 103, 11, 21, { name = "Trial Three", level = 20, reqLevel = 20, classes = 1, preAll = { 102 } })
  H.KillQuest(d, 104, 11, 21, { name = "Hunter Thing", level = 6, classes = 4 })
  H.KillQuest(d, 105, 11, 21, { name = "Sorted Trial", level = 8, sort = -81 })
  return d
end
local function setup(done, log)
  local m = H.Model(world())
  local p = H.Progress(done or {})
  if log then p:SetLog(log) end
  local o = { level = 8, classId = 1, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } }
  local eval = BBQ.Eligibility.New(H.Ctx(m, p, o)):Evaluate()
  return m, p, eval, o
end

T("CR1 a class quest: a class mask, or a class QuestSort without one", function()
  local m = H.Model(world())
  H.ok(CR.IsClass(m:Quest(101)), "mask")
  H.ok(CR.IsClass(m:Quest(105)), "class QuestSort")
  H.no(CR.IsClass(m:Quest(1)), "a plain quest")
  H.no(CR.IsClass({ classes = 1247 }), "every class but the warlock (Vile Familiars): no class quest")
  H.ok(CR.IsClass({ classes = 1 + 2 }), "two classes: a class quest")
  H.no(CR.IsClass(nil), "no quest")
end)

T("CR2 offered: your class quests open now, in your log first, then the lowest level; not declined ones", function()
  local m, p, eval = setup()
  local ids = {}
  for _, e in ipairs(CR.Offers(m, eval, {})) do ids[#ids + 1] = e.id end
  H.deepEq(ids, { 101, 105 }, "Trial One and Sorted Trial; not Two (needs One), Three (level 20), the hunter's quest")
  ids = {}
  for _, e in ipairs(CR.Offers(m, eval, { declined = { [101] = true } })) do ids[#ids + 1] = e.id end
  H.deepEq(ids, { 105 }, "declined: not offered")
  -- Sorted Trial already in the log comes before Trial One (lower level, not taken yet)
  m, p, eval = setup(nil, { H.Log(105, false) })
  local list = CR.Offers(m, eval, {})
  H.eq(list[1].id, 105, "in your log first")
  H.ok(list[1].inLog, "marked as in your log")
  m, p, eval = setup(nil, { H.Log(105, true) })
  H.ok(CR.Offers(m, eval, {})[1].ready, "ready to turn in")
end)

T("CR3 a run routes only the class quest, on any map, then the next one of its chain", function()
  local m, p, eval, o = setup()
  local set, own = CR.Focus(m, eval, 101)
  H.deepEq(own, { 101 }, "Trial One first")
  local ctx = H.Ctx(m, p, o)
  ctx.focus = set
  local route = BBQ.Planner.Plan(m, ctx)
  H.eq(route.steps[1].key, "pickup:101", "the far trainer on another map, before the boars next to you: " .. H.Describe(m, route))
  H.no(H.StepIndex(route, "pickup", 1), "the plain quest is not part of the run")
  -- Trial One turned in: the run carries on with Trial Two
  m, p, eval = setup({ [101] = true })
  set, own = CR.Focus(m, eval, 101)
  H.deepEq(own, { 102 }, "the chain's next class quest")
  -- Trial Two turned in too: Trial Three needs level 20, so the run is over (it is offered once it opens)
  m, p, eval = setup({ [101] = true, [102] = true })
  set, own = CR.Focus(m, eval, 101)
  H.eq(next(set), nil, "nothing open now: done")
  H.deepEq(own, {})
end)
