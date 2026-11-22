-- Dungeon runs (Core/DungeonRun.lua and the planner's focus): which dungeons are suggested before their quests turn
-- gray, which quests a run routes, and that a run routes them on any map. SYNTHETIC fixtures.
local BBQ = NS.BBQ
local DR = BBQ.DungeonRun

-- Fixture Deeps (dungeon, grouping level 13): D1 (level 15) needs P2, which needs P1 (level 10, on another map);
-- D2 (level 16) is available; D3 is for the other faction's races. A plain quest R1 stands next to you.
local DUNGEONS = { { "Fixture Deeps", false, 13, { 101, 102, 103 } }, { "Fixture Raid", true, 13, { 104 } } }
local function world()
  local d = H.Data()
  H.Npc(d, 10, "Vale Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Ridge Elder", { [2] = { { 70, 70 } } })
  H.Npc(d, 20, "Deep Thing", { [4] = { { 50, 50 } } })
  H.Npc(d, 21, "Boar", { [1] = { { 22, 22 } } })
  H.KillQuest(d, 1, 11, 21, { name = "First Lead", level = 10, reqLevel = 8 })
  H.KillQuest(d, 2, 11, 21, { name = "Second Lead", level = 12, reqLevel = 10, preAll = { 1 } })
  H.KillQuest(d, 101, 10, 20, { name = "Deep One", level = 15, reqLevel = 13, preAll = { 2 } })
  H.KillQuest(d, 102, 10, 20, { name = "Deep Two", level = 16, reqLevel = 13 })
  H.KillQuest(d, 103, 10, 20, { name = "Deep Alliance", level = 15, reqLevel = 13, races = 1 })
  H.KillQuest(d, 104, 10, 20, { name = "Raid Thing", level = 15, reqLevel = 13 })
  H.KillQuest(d, 5, 10, 21, { name = "Near Boars", level = 19, reqLevel = 17 })
  return d
end
local function setup(level, done)
  local dq = {}
  for _, e in ipairs(DUNGEONS) do for _, id in ipairs(e[4]) do dq[id] = { name = e[1], raid = e[2], min = e[3] } end end
  local m = H.Model(world(), nil, { dungeonQuests = dq })
  local p = H.Progress(done or {})
  local o = { level = level, include = { dungeon = true }, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } }
  local ctx = H.Ctx(m, p, o)
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  return m, p, eval, o
end

T("DR1 gray levels follow the classic rule", function()
  H.eq(DR.GrayLevel(5), 0, "nothing gray up to 5"); H.eq(DR.GrayLevel(20), 13, "20 - 2 - 5")
  H.eq(DR.GrayLevel(55), 43, "55 - 11 - 1")
  H.eq(DR.GrayAt(15), 22, "a level-15 quest is gray from 22")
end)

T("DR2 suggested within 3 levels of turning gray, never a raid, not when declined", function()
  local m, _, eval = setup(18)
  H.eq(#DR.Suggestions(m, eval, { level = 18, dungeons = DUNGEONS }), 0, "level 18: not yet (gray from 22)")
  m, _, eval = setup(19)
  local list = DR.Suggestions(m, eval, { level = 19, dungeons = DUNGEONS })
  H.eq(#list, 1, "level 19: one suggestion (the raid is never suggested)")
  local e = list[1]
  H.eq(e.name, "Fixture Deeps", "the dungeon"); H.eq(e.grayAt, 22, "turns gray at 22")
  H.deepEq(e.quests, { 101, 102 }, "its open quests: not the other faction's")
  H.eq(e.chain, 4, "with the two quests leading to Deep One")
  H.ok(e.why[2]:find("start turning gray at level 22"), "says when: " .. e.why[2])
  H.eq(#DR.Suggestions(m, eval, { level = 19, dungeons = DUNGEONS, declined = { ["Fixture Deeps"] = true } }), 0, "declined")
  m, _, eval = setup(30)
  H.ok(DR.Suggestions(m, eval, { level = 30, dungeons = DUNGEONS })[1].why[2]:find("gray for you now"), "outleveled: still offered")
end)

T("DR3 nothing left: no suggestion; a chain that cannot be done is not counted", function()
  local m, _, eval = setup(19, { [101] = true, [102] = true })
  H.eq(#DR.Suggestions(m, eval, { level = 19, dungeons = DUNGEONS }), 0, "all done")
  local d = world()
  d.quests[1] = nil -- the first lead is not in the data: Deep One cannot be reached
  local dq = { [101] = { name = "Fixture Deeps", min = 13 }, [102] = { name = "Fixture Deeps", min = 13 } }
  local m2 = H.Model(d, nil, { dungeonQuests = dq })
  local ctx = H.Ctx(m2, H.Progress({}), { level = 19, include = { dungeon = true } })
  local set, own = DR.Chain(m2, BBQ.Eligibility.New(ctx):Evaluate(), { 101, 102 })
  H.deepEq(own, { 102 }, "only Deep Two"); H.no(set[2], "no part of a broken chain")
end)

T("DR4 a run routes the chain on any map and nothing else", function()
  local m, p, eval, o = setup(19)
  local set = DR.Chain(m, eval, DUNGEONS[1][4])
  local ctx = H.Ctx(m, p, o)
  ctx.focus = set
  local route = BBQ.Planner.Plan(m, ctx)
  H.ok(H.StepIndex(route, "pickup", 1), "First Lead picked up on another map: " .. H.Describe(m, route))
  H.ok(H.StepIndex(route, "pickup", 102), "Deep Two picked up")
  H.no(H.StepIndex(route, "pickup", 5), "the plain quest next to you is not part of the run")
  for _, s in ipairs(route.steps) do
    for _, id in ipairs(s.quests) do H.ok(set[id], "step outside the run: " .. BBQ.Planner.StepText(m, s)) end
  end
  local plain = BBQ.Planner.Plan(m, H.Ctx(m, p, o))
  H.no(H.StepIndex(plain, "pickup", 1), "without a run the other map is out of scope")
end)
