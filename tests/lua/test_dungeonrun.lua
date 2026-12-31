-- Dungeon runs (Core/DungeonRun.lua and the planner's focus): which dungeons are suggested near the top of their
-- level range, which quests a run routes, and that a run routes them on any map. SYNTHETIC fixtures.
local BBQ = NS.BBQ
local DR = BBQ.DungeonRun

-- Fixture Deeps (dungeon, grouping level 13): D1 (level 15) needs P2, which needs P1 (level 10, on another map);
-- D2 (level 16) is available; D3 is for the other faction's races. A plain quest R1 stands next to you.
local DUNGEONS = { { "Fixture Deeps", false, 13, { 101, 102, 103 } }, { "Fixture Raid", true, 13, { 104 } } }
local LEVELS = { ["Fixture Deeps"] = { 13, 20 }, ["Fixture Raid"] = { 13, 20 } }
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
  for _, e in ipairs(DUNGEONS) do
    for _, id in ipairs(e[4]) do dq[id] = { name = e[1], raid = e[2], min = e[3] } end
  end
  local m = H.Model(world(), nil, { dungeonQuests = dq })
  local p = H.Progress(done or {})
  local o = { level = level, include = { dungeon = true }, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } }
  local ctx = H.Ctx(m, p, o)
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  return m, p, eval, o
end

local function suggest(m, eval, level, extra)
  local o = { level = level, dungeons = DUNGEONS, levels = LEVELS }
  for k, v in pairs(extra or {}) do o[k] = v end
  return DR.Suggestions(m, eval, o)
end

T("DR1 suggested from 2 levels below the top of the range, never a raid, not when declined", function()
  local m, _, eval = setup(17)
  H.eq(#suggest(m, eval, 17), 0, "level 17: not yet (range 13-20)")
  m, _, eval = setup(18)
  local list = suggest(m, eval, 18)
  H.eq(#list, 1, "level 18: one suggestion (the raid is never suggested)")
  local e = list[1]
  H.eq(e.name, "Fixture Deeps", "the dungeon")
  H.eq(e.max, 20, "top level 20")
  H.ok(e.offer, "offered")
  H.deepEq(e.quests, { 101, 102 }, "its open quests: not the other faction's")
  H.eq(e.chain, 4, "with the two quests leading to Deep One")
  H.ok(e.why[2]:find("2 levels until its top level"), "says when: " .. e.why[2])
  H.eq(#suggest(m, eval, 18, { declined = { ["Fixture Deeps"] = true } }), 0, "declined")
  m, _, eval = setup(20)
  H.ok(suggest(m, eval, 20)[1].offer, "level 20: still offered at the top level")
  m, _, eval = setup(21)
  e = suggest(m, eval, 21)[1]
  H.ok(e and not e.offer, "level 21: listed, but no popup")
  H.ok(e.why[2]:find("past its range"), e.why[2])
  H.eq(#DR.Suggestions(m, eval, { level = 21, dungeons = DUNGEONS }), 0, "no level range: never suggested")
end)

T("DR2 offered only with quests for this character, whatever its faction: the other faction's alone is not enough", function()
  -- Fixture Hall: one quest for the other faction's races (103) and, in the second case, one given inside it (106: its
  -- giver has no position in the data, like An Ancient Grudge in the Hall of Thanes)
  local dungeons = { { "Fixture Hall", false, 13, { 103 } } }
  local levels = { ["Fixture Hall"] = { 13, 20 } }
  local m, _, eval = setup(18)
  H.eq(#suggest(m, eval, 18, { dungeons = dungeons, levels = levels }), 0, "only the other faction's quest: not offered")
  local d = world()
  H.Npc(d, 30, "Ghostly Attendant", {})
  H.KillQuest(d, 106, 30, 20, { name = "Given Inside", level = 15, reqLevel = 13 })
  local dq = { [103] = { name = "Fixture Hall", min = 13 }, [106] = { name = "Fixture Hall", min = 13 } }
  m = H.Model(d, nil, { dungeonQuests = dq })
  eval = BBQ.Eligibility.New(H.Ctx(m, H.Progress({}), { level = 18, include = { dungeon = true },
    pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } })):Evaluate()
  H.eq(eval.state[106], "missing", "no giver position: " .. tostring(eval.state[106]))
  dungeons[1][4] = { 103, 106 }
  local list = suggest(m, eval, 18, { dungeons = dungeons, levels = levels })
  H.eq(#list, 1, "a quest given inside for you: offered")
  H.deepEq(list[1] and list[1].quests, { 106 }, "that quest, not the other faction's")
end)

T("DR3 nothing left: no suggestion; a chain that cannot be done is not counted", function()
  local m, _, eval = setup(19, { [101] = true, [102] = true })
  H.eq(#suggest(m, eval, 19), 0, "all done")
  local d = world()
  d.quests[1] = nil -- the first lead is not in the data: Deep One cannot be reached
  local dq = { [101] = { name = "Fixture Deeps", min = 13 }, [102] = { name = "Fixture Deeps", min = 13 } }
  local m2 = H.Model(d, nil, { dungeonQuests = dq })
  local ctx = H.Ctx(m2, H.Progress({}), { level = 19, include = { dungeon = true } })
  local set, own = DR.Chain(m2, BBQ.Eligibility.New(ctx):Evaluate(), { 101, 102 })
  H.deepEq(own, { 102 }, "only Deep Two")
  H.no(set[2], "no part of a broken chain")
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

T("DR5 inside the dungeon: the log's objectives, done ones with their turn-in, quests picked up in there", function()
  local d = world()
  H.Quest(d, 106, { name = "Lost Satchel", level = 15, reqLevel = 13, startNpcs = { 10 } })     -- turned in inside
  H.Quest(d, 107, { name = "Return Satchel", level = 15, reqLevel = 13, endNpcs = { 10 }, preAll = { 106 } }) -- picked up inside
  local dq = { [101] = { name = "Fixture Deeps", min = 13 }, [102] = { name = "Fixture Deeps", min = 13 },
               [106] = { name = "Fixture Deeps", min = 13 }, [107] = { name = "Fixture Deeps", min = 13 } }
  local m = H.Model(d, nil, { dungeonQuests = dq })
  local p = H.Progress({ [1] = true, [2] = true })
  p:SetLog({ H.Log(102, false, { { text = "Deep Thing slain: 3/8", finished = false }, { text = "Other: 1/1", finished = true } }),
             H.Log(101, true), H.Log(106, false) })
  local function eval() return BBQ.Eligibility.New(H.Ctx(m, p, { level = 19, include = { dungeon = true } })):Evaluate() end
  local ids = { 101, 102, 103, 106, 107 }
  local items = DR.Inside(m, eval(), p, ids)
  H.eq(#items, 3, "the three in the log; Deep Alliance and Return Satchel (not yet) left out")
  H.eq(items[1].id, 101)
  H.ok(items[1].done and items[1].who == "Vale Elder" and items[1].map == 1, "done: turned in outside")
  H.eq(items[2].id, 102)
  H.eq(#items[2].objectives, 2, "objectives from the log")
  H.eq(items[2].objectives[1].text, "Deep Thing slain: 3/8")
  H.ok(items[2].objectives[2].finished, "finished flag kept")
  H.eq(items[3].id, 106)
  H.ok(items[3].inside, "no turn-in outside: turned in in here")
  -- turned in inside: its follow-up is picked up in there
  p = H.Progress({ [1] = true, [2] = true, [106] = true })
  p:SetLog({ H.Log(102, false) })
  items = DR.Inside(m, eval(), p, ids)
  local last = items[#items]
  H.ok(last.id == 107 and last.pickup, "Return Satchel: pick it up in here")
end)

T("DR6 inside the dungeon: quests that start from an item found in there (a head, a crest), and with it in the bags", function()
  local d = world()
  H.Item(d, 50, "Deep Head", { 20 })
  H.Object(d, 60, "Old Banner", { [4] = { { 40, 40 } } })
  H.Item(d, 51, "Deep Crest", {}, { 60 })
  H.Quest(d, 108, { name = "Head Hunt", level = 15, reqLevel = 13, startItems = { 50 }, endNpcs = { 10 } })
  H.Quest(d, 109, { name = "Crest Quest", level = 15, reqLevel = 13, startItems = { 51 }, endNpcs = { 10 } })
  local dq = { [108] = { name = "Fixture Deeps", min = 13 }, [109] = { name = "Fixture Deeps", min = 13 } }
  local m = H.Model(d, nil, { dungeonQuests = dq })
  local p = H.Progress({})
  p:SetLog({})
  local eval = BBQ.Eligibility.New(H.Ctx(m, p, { level = 19, include = { dungeon = true } })):Evaluate()
  local items = DR.Inside(m, eval, p, { 108, 109 }, function() return false end)
  H.eq(#items, 2, "both listed")
  H.eq(items[1].starter.name, "Deep Head")
  H.deepEq(items[1].starter.from, { "Deep Thing" })
  H.eq(items[1].starter.kind, "npc")
  H.eq(items[2].starter.name, "Deep Crest")
  H.deepEq(items[2].starter.from, { "Old Banner" })
  H.eq(items[2].starter.kind, "object")
  H.no(items[1].starter.have, "not in the bags")
  items = DR.Inside(m, eval, p, { 108, 109 }, function(id) return id == 50 end)
  H.ok(items[1].starter.have and not items[2].starter.have, "the head in the bags")
  -- taken: the log entry instead
  p:SetLog({ H.Log(108, false, { { text = "Something: 0/1", finished = false } }) })
  items = DR.Inside(m, eval, p, { 108 }, function() return true end)
  H.ok(items[1].objectives and not items[1].starter, "in the log: its objectives")
end)

T("DR7 a dungeon quest done outside the dungeon is routed with dungeon quests off; the rest stay out", function()
  local d = world()
  -- the hide drops from an ordinary creature inside (no spawns in the data) and an elite in front of the entrance
  H.Npc(d, 30, "Deep Croc", nil)
  H.Npc(d, 31, "Deep Slayer", { [1] = { { 25, 25 }, { 26, 25 } } }, { rank = 1, min = 15, max = 16, friendly = "" })
  H.Item(d, 900, "Deep Hide", { 30, 31 })
  H.Quest(d, 201, { name = "Deep Hides", level = 15, reqLevel = 10, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { i = { 900 } } })
  H.Quest(d, 202, { name = "Deep Inside", level = 15, reqLevel = 10, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { c = { 20 } } })
  -- an area trigger placed in front of the entrance is not proof: it may stand for a room inside
  H.Quest(d, 203, { name = "Deep Name", level = 15, reqLevel = 10, startNpcs = { 10 }, endNpcs = { 10 },
                    objectives = { t = { "Deep Gate", { [1] = { { 30, 30 } } } } } })
  local dq = { [201] = { name = "Fixture Deeps", min = 13 }, [202] = { name = "Fixture Deeps", min = 13 },
               [203] = { name = "Fixture Deeps", min = 13 } }
  local m = H.Model(d, nil, { dungeonQuests = dq })
  local O = BBQ.Objectives
  H.ok(O.OutsideDungeon(m, m:Quest(201)), "Deep Hides: everything outside")
  H.ok(not O.OutsideDungeon(m, m:Quest(202)), "Deep Inside: its target is inside")
  H.ok(not O.OutsideDungeon(m, m:Quest(203)), "Deep Name: an explore objective never counts")
  H.ok(not O.OutsideDungeon(m, m:Quest(5)), "an ordinary quest is not a dungeon quest")
  H.ok(H.contains(O.Droppers(m, 900, 15), 31), "the placed elite counts as a dropper when the ordinary one has no place")
  H.ok(O.OutsideElite(m, m:Quest(201), "Horde"), "the creatures out there are elite")
  -- level 12: under the dungeon's level 13, dungeon quests switched off
  local p = H.Progress({})
  local o = { level = 12, include = {}, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } }
  local eval = BBQ.Eligibility.New(H.Ctx(m, p, o)):Evaluate()
  H.eq(eval.state[201], "available", "Deep Hides offered")
  H.ok(eval.info[201].flags.outside, "marked as done outside")
  H.eq(eval.state[202], "excluded", "Deep Inside stays out")
  H.eq(eval.state[203], "excluded", "Deep Name stays out")
  local route = H.Plan(m, p, o)
  H.ok(H.StepIndex(route, "pickup", 201), "Deep Hides picked up")
  H.ok(H.StepIndex(route, "work", 201), "and its hides collected")
  H.ok(not H.StepIndex(route, "pickup", 202), "Deep Inside not routed")
end)

T("DR8 held for the dungeon: a quest in the log you can also do outside gets no outside work until released", function()
  local d = world()
  H.Npc(d, 31, "Deep Slayer", { [1] = { { 25, 25 } } }, { rank = 1, min = 15, max = 16, friendly = "" })
  H.Item(d, 900, "Deep Hide", { 31 })
  H.Quest(d, 201, { name = "Deep Hides", level = 15, reqLevel = 10, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { i = { 900 } } })
  local m = H.Model(d, nil, { dungeonQuests = { [201] = { name = "Fixture Deeps", min = 13 } } })
  local p = H.Progress({})
  p:SetLog({ H.Log(201, false, { { "Deep Hide: 0/20", false } }) })
  local o = { level = 15, include = { dungeon = true }, pos = { map = 1, x = 21, y = 21 } }
  local ctx = H.Ctx(m, p, o)
  ctx.focus = { [201] = true }
  ctx.holdInside = { [201] = "Fixture Deeps" }
  local route = BBQ.Planner.Plan(m, ctx)
  H.no(H.StepIndex(route, "work", 201), "held: no outside work (" .. H.Describe(m, route) .. ")")
  H.eq(route.notes[201], "done inside Fixture Deeps first; what is left after it is routed outside")
  ctx = H.Ctx(m, p, o)
  ctx.focus = { [201] = true }
  route = BBQ.Planner.Plan(m, ctx)
  H.ok(H.StepIndex(route, "work", 201), "released after the dungeon: the hides outside (" .. H.Describe(m, route) .. ")")
end)

T("DR9 a run picks up all of the dungeon's quests before working any of them; chain quests are worked as needed", function()
  local d = world()
  H.Npc(d, 12, "Far Elder", { [2] = { { 90, 90 } } })
  H.Npc(d, 22, "Pond Crab", { [1] = { { 23, 23 } } })
  H.KillQuest(d, 301, 10, 22, { name = "Near Deep Job", level = 15, reqLevel = 10 })  -- giver and work next to you
  H.KillQuest(d, 302, 12, 21, { name = "Far Deep Job", level = 15, reqLevel = 10 })   -- giver far away
  local dq = { [301] = { name = "Fixture Deeps", min = 13 }, [302] = { name = "Fixture Deeps", min = 13 } }
  local m = H.Model(d, nil, { dungeonQuests = dq })
  local p = H.Progress({})
  local o = { level = 15, include = { dungeon = true }, pos = { map = 1, x = 21, y = 21 } }
  local function plan(runOwn)
    local ctx = H.Ctx(m, p, o)
    ctx.focus = { [301] = true, [302] = true }
    ctx.runOwn = runOwn
    return BBQ.Planner.Plan(m, ctx)
  end
  local route = plan(nil)
  H.ok(H.StepIndex(route, "work", 301) < H.StepIndex(route, "pickup", 302), "without the rule: the near job first (" .. H.Describe(m, route) .. ")")
  route = plan({ [301] = true, [302] = true })
  local far, work = H.StepIndex(route, "pickup", 302), H.StepIndex(route, "work", 301)
  H.ok(far and work and far < work, "both picked up before any work (" .. H.Describe(m, route) .. ")")
  H.ok(H.StepIndex(route, "work", 302), "then the work")
  -- a chain quest that leads to one of the dungeon's quests is worked as needed (DR4's chain: P1, P2, then D1)
  local m2, p2 = setup(16)
  local ctx = H.Ctx(m2, p2, { level = 16, include = { dungeon = true }, pos = { map = 1, x = 21, y = 21 } })
  local ev = BBQ.Eligibility.New(ctx):Evaluate()
  local set, own = DR.Chain(m2, ev, { 101, 102, 103 })
  ctx.focus = set
  ctx.runOwn = {}
  for _, id in ipairs(own) do ctx.runOwn[id] = true end
  route = BBQ.Planner.Plan(m2, ctx)
  local w1, pick = H.StepIndex(route, "work", 1), H.StepIndex(route, "pickup", 101)
  H.ok(w1 and pick and w1 < pick, "the chain's work comes before the dungeon quest it unlocks (" .. H.Describe(m2, route) .. ")")
end)
