-- The 17 acceptance scenarios (synthetic fixtures; see harness.lua). Scenario 12 (saved variables) is in test_store.lua.
local BBQ = NS.BBQ

-- 1. Shared mobs: two quests on the same mobs are one piece of work, not two trips.
T("01 shared mobs are grouped into one work step", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Mottled Boar", { [1] = { { 60, 60 }, { 62, 61 } } })
  H.Item(d, 500, "Boar Tusk", { 100 })
  H.KillQuest(d, 1, 10, 100, { name = "Boar Hunt" })
  H.KillQuest(d, 2, 10, nil, { name = "Tusks", objectives = { i = { 500 } } })
  H.KillQuest(d, 3, 10, 100, { name = "More Boars" })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Mottled Boar slain: 0/8" } }), H.Log(2, false, { { text = "Boar Tusk: 0/5" } }),
             H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 } })
  local work = r.steps[1]
  H.eq(work.kind, "work", "first step")
  H.ok(H.contains(work.quests, 1) and H.contains(work.quests, 2) and H.contains(work.quests, 3), "all three quests in one work step")
  local works = 0
  for _, s in ipairs(r.steps) do
    if s.kind == "work" then works = works + 1 end
  end
  H.eq(works, 1, "number of work steps")
  H.eq(work.cluster.strongest, "kill", "strongest relation (two kill objectives on the same NPC)")
end)

-- 2. Nearby objectives: different targets close together are scheduled together; a far one is not.
T("02 nearby objectives are scheduled together", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 60, 60 } } })
  H.Npc(d, 101, "Scorpid", { [1] = { { 62, 60 } } })
  H.Npc(d, 102, "Far Wolf", { [1] = { { 10, 95 } } })
  H.KillQuest(d, 1, 10, 100)
  H.KillQuest(d, 2, 10, 101)
  H.KillQuest(d, 3, 10, 102)
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Boar slain: 0/5" } }), H.Log(2, false, { { text = "Scorpid slain: 0/5" } }),
             H.Log(3, false, { { text = "Far Wolf slain: 0/5" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 50, y = 50 } })
  local i1, i2, i3 = H.StepIndex(r, "work", 1), H.StepIndex(r, "work", 2), H.StepIndex(r, "work", 3)
  H.ok(i1 and i1 == i2, "quests 1 and 2 share a work step")
  H.ok(i3 and i3 ~= i1, "the far quest is a separate step")
  H.eq(r.steps[i1].cluster.strongest, "nearby", "relation")
end)

-- 3. Level versus distance: balanced takes the nearby slightly higher quest, strict the far lower one.
T("03 level versus distance: balanced vs strict", function()
  local d = H.Data()
  H.Npc(d, 20, "Far Giver", { [1] = { { 90, 90 } } })
  H.Npc(d, 21, "Near Giver", { [1] = { { 12, 10 } } })
  H.Npc(d, 120, "Far Mob", { [1] = { { 90, 92 } } })
  H.Npc(d, 121, "Near Mob", { [1] = { { 14, 10 } } })
  H.KillQuest(d, 1, 20, 120, { name = "Low and far", level = 8 })
  H.KillQuest(d, 2, 21, 121, { name = "Higher and near", level = 10 })
  local m = H.Model(d)
  local o = { pos = { map = 1, x = 10, y = 10 }, level = 10 }
  o.preset = "balanced"
  local bal = H.Plan(m, H.Progress({}), o)
  H.eq(bal.steps[1].key, "pickup:2", "balanced first step")
  o.preset = "strict"
  local strict = H.Plan(m, H.Progress({}), o)
  H.eq(strict.steps[1].key, "pickup:1", "strict first step")
  H.note("03 balanced: " .. H.Describe(m, bal))
  H.note("03 strict:   " .. H.Describe(m, strict))
end)

-- 4. Prerequisite chain: a follow-up is never picked up before its prerequisite is turned in.
T("04 follow-up only after the prerequisite turn-in", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 30, 30 } } })
  H.Npc(d, 101, "Boss Boar", { [1] = { { 32, 30 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Part 1" })
  H.KillQuest(d, 2, 10, 101, { name = "Part 2", preAll = { 1 } })
  H.KillQuest(d, 3, 10, 101, { name = "Either", preAny = { 1, 77 } })
  local m = H.Model(d)
  local p = H.Progress({})
  local e = BBQ.Eligibility.New(H.Ctx(m, p)):Evaluate()
  H.eq(e.state[2], "blocked_prereq", "part 2 before part 1")
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 } })
  local t1, p2, p3 = H.StepIndex(r, "turnin", 1), H.StepIndex(r, "pickup", 2), H.StepIndex(r, "pickup", 3)
  H.ok(t1 and p2 and p2 > t1, "part 2 picked up after part 1 turn-in (" .. H.Describe(m, r) .. ")")
  H.ok(p3 and p3 > t1, "OR-prerequisite follow-up after the turn-in")
  H.no(r.steps[p2].now, "the follow-up pickup is not doable right now")
  H.ok(r.steps[1].now, "the first step is doable now")
end)

-- 5. Pickup before travel: an available quest sharing the accepted quest's work is picked up before going there.
T("05 pick up a quest with shared objectives before travelling", function()
  for _, lvl in ipairs({ 5, 10 }) do
    local d = H.Data()
    H.Npc(d, 10, "Home", { [1] = { { 10, 10 } } })
    H.Npc(d, 11, "Wayside Scout", { [1] = { { 45, 45 } } })
    H.Npc(d, 100, "Raptor", { [1] = { { 80, 80 } } })
    H.KillQuest(d, 1, 10, 100, { name = "Raptors", level = 5 })
    H.KillQuest(d, 2, 11, 100, { name = "More Raptors", level = lvl })
    local m = H.Model(d)
    local p = H.Progress({})
    p:SetLog({ H.Log(1, false, { { text = "Raptor slain: 0/6" } }) })
    -- character level 7: a level-10 quest is within the default "3 levels above you"
    local r = H.Plan(m, p, { pos = { map = 1, x = 10, y = 10 }, level = 7 })
    local pick, work = H.StepIndex(r, "pickup", 2), H.StepIndex(r, "work", 1)
    H.ok(pick and work and pick < work, "pickup before the work trip (level " .. lvl .. ")")
    H.ok(H.contains(r.steps[work].quests, 2), "the work step then serves both quests")
    if r.steps[pick].forced then H.note("05 level " .. lvl .. ": pickup forced by the pickup-before-travel rule") end
  end
end)

-- 6. Map correctness: equal coordinates on different maps are not near; instances never mix with outdoors.
T("06 same coordinates on different maps are not nearby", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Vale Boar", { [1] = { { 50, 50 } } })
  H.Npc(d, 101, "Ridge Boar", { [2] = { { 50, 50 } } })
  H.Npc(d, 102, "Deep Crab", { [4] = { { 50, 50 } } })
  H.KillQuest(d, 1, 10, 100)
  H.KillQuest(d, 2, 10, 101)
  H.KillQuest(d, 3, 10, 102)
  local m = H.Model(d)
  local y = BBQ.Geo.Straight(m, { map = 1, x = 50, y = 50 }, { map = 2, x = 50, y = 50 })
  H.ok(y and math.abs(y - 1000) < 1, "maps 1 and 2 at 50,50 are 1000 world yards apart, got " .. tostring(y))
  H.eq(BBQ.Geo.Straight(m, { map = 1, x = 50, y = 50 }, { map = 4, x = 50, y = 50 }), nil, "outdoor vs instance")
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Vale Boar slain: 0/1" } }), H.Log(2, false, { { text = "Ridge Boar slain: 0/1" } }),
             H.Log(3, false, { { text = "Deep Crab slain: 0/1" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 50, y = 50 } })
  for _, s in ipairs(r.steps) do
    if s.kind == "work" then H.eq(#s.quests, 1, "work step quests (" .. H.Describe(m, r) .. ")") end
  end
end)

-- 7b. Restrictions the masks don't carry: the other faction's quest givers, a class QuestSort with no class mask.
-- These are not counted in zone totals.
T("07b other-faction givers and class-sort quests are ineligible and not counted", function()
  local d = H.Data()
  H.Npc(d, 10, "Grunt", { [1] = { { 20, 20 } } }, { friendly = "H" })
  H.Npc(d, 11, "Guard", { [1] = { { 21, 20 } } }, { friendly = "A" })
  H.Npc(d, 12, "Goblin", { [1] = { { 22, 20 } } }, { friendly = "AH" })
  H.Npc(d, 100, "Boar", { [1] = { { 22, 21 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Horde giver" })
  H.KillQuest(d, 2, 11, 100, { name = "Alliance giver" })
  H.KillQuest(d, 3, 12, 100, { name = "Neutral giver" })
  H.KillQuest(d, 4, 12, 100, { name = "Mage quest", sort = -161 })
  H.KillQuest(d, 5, 12, 100, { name = "Warrior quest", sort = -81 })
  local m = H.Model(d)
  local p = H.Progress({})
  local e = BBQ.Eligibility.New(H.Ctx(m, p, { raceId = 2, classId = 1, faction = "Horde" })):Evaluate()
  H.eq(e.state[1], "available", "own faction")
  H.eq(e.state[2], "ineligible", "other faction")
  H.eq(e.state[3], "available", "neutral")
  H.eq(e.state[4], "ineligible", "other class by sort")
  H.eq(e.state[5], "available", "own class by sort")
  H.eq(m:Special(m:Quest(5), "Horde"), nil, "a class quest is not a world event")
  local t = BBQ.Summary.Count(m, e, { 1, 2, 3, 4, 5 })
  H.eq(t.countable, 3)
  H.eq(t.notCounted, 2)
  local ea = BBQ.Eligibility.New(H.Ctx(m, p, { raceId = 1, classId = 8, faction = "Alliance" })):Evaluate()
  H.eq(ea.state[1], "ineligible", "Horde giver for Alliance")
  H.eq(ea.state[2], "available")
  H.eq(ea.state[4], "available", "mage")
  H.eq(ea.state[5], "ineligible", "warrior quest for a mage")
end)

-- 7. Character restrictions: other-race and other-class quests never become steps.
T("07 ineligible quests are never route steps", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 22, 20 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Humans only", races = 1 })
  H.KillQuest(d, 2, 10, 100, { name = "Hunters only", classes = 4 })
  H.KillQuest(d, 3, 10, 100, { name = "Orcs only", races = 2 })
  H.KillQuest(d, 4, 10, 100, { name = "Skyborne bit 33", races = 2 ^ 32 })
  local m = H.Model(d)
  local p = H.Progress({})
  local e = BBQ.Eligibility.New(H.Ctx(m, p, { raceId = 2, classId = 1 })):Evaluate()
  H.eq(e.state[1], "ineligible", "race")
  H.eq(e.state[2], "ineligible", "class")
  H.eq(e.state[3], "available", "own race")
  H.eq(e.state[4], "ineligible", "a race bit above 32")
  local e33 = BBQ.Eligibility.New(H.Ctx(m, p, { raceId = 33 })):Evaluate()
  H.eq(e33.state[4], "available", "race 33 (bit above 32) is read correctly")
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, raceId = 2, classId = 1 })
  for _, s in ipairs(r.steps) do
    H.no(H.contains(s.quests, 1) or H.contains(s.quests, 2) or H.contains(s.quests, 4), "ineligible quest in the route")
  end
  H.ok(H.StepIndex(r, "pickup", 3), "eligible quest routed")
end)

-- 8. Completion uncertainty: no evidence is "unknown", never "not completed".
T("08 missing completion evidence gives unknown", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 22, 20 } } })
  H.KillQuest(d, 1, 10, 100)
  H.KillQuest(d, 2, 10, 100)
  H.KillQuest(d, 3, 10, 100)
  local m = H.Model(d)
  local store = { manual = { [2] = "done" }, observed = { [3] = 1 } }
  local p = H.Progress(nil, store, false) -- no completion API
  local e = BBQ.Eligibility.New(H.Ctx(m, p)):Evaluate()
  H.eq(e.state[1], "unknown", "no evidence")
  H.eq(e.state[2], "completed", "manual mark")
  H.eq(e.state[3], "completed", "observed")
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 } })
  H.eq(#r.steps, 0, "unknown quests are not routed as missing work")
  local t = BBQ.Summary.Count(m, e, { 1, 2, 3 })
  H.eq(t.unknown, 1, "counted as unknown")
  H.eq(t.done, 2, "done")
  H.eq(t.open, 0, "open")
  local p2 = H.Progress({}) -- API says not completed
  H.eq(BBQ.Eligibility.New(H.Ctx(m, p2)):Evaluate().state[1], "available", "server says not done")
end)

-- 9. Shared-objective limits: shared droppers are "same mobs", not shared progress.
T("09 shared drop sources do not promise shared progress", function()
  local a = { obj = { kind = "kill", targets = { ["npc:100"] = true } } }
  local b = { obj = { kind = "item", targets = { ["npc:100"] = true } } }
  local c = { obj = { kind = "item", targets = { ["npc:100"] = true } } }
  local k = { obj = { kind = "kill", targets = { ["npc:100"] = true } } }
  H.eq(BBQ.Cluster.Relation(a, b), "mobs", "kill + item from the same mob")
  H.eq(BBQ.Cluster.Relation(b, c), "mobs", "two items from the same mob")
  H.eq(BBQ.Cluster.Relation(a, k), "kill", "two kills of the same mob")
  H.ok(BBQ.Cluster.RELATION_TEXT.mobs:find("may not come together", 1, true), "the explanation says so")
  -- and progress is read per objective from the quest log, not assumed
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 60, 60 } } })
  H.Item(d, 500, "Tusk", { 100 })
  H.Item(d, 501, "Hide", { 100 })
  H.KillQuest(d, 1, 10, nil, { objectives = { i = { 500 } } })
  H.KillQuest(d, 2, 10, nil, { objectives = { i = { 501 } } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Tusk: 5/5", finished = true } }), H.Log(2, false, { { text = "Hide: 1/5", finished = false } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 } })
  local w = H.StepIndex(r, "work", 2)
  H.ok(w and not H.contains(r.steps[w].quests, 1), "the finished item objective is not worked again")
end)

-- 10. Dynamic updates: accept, progress, abandon, turn-in and zone change change the route.
T("10 route follows accept / progress / abandon / turn-in / zone change", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Ridge Elder", { [2] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 40, 40 } } })
  H.Npc(d, 101, "Ridge Goat", { [2] = { { 30, 30 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Boars" })
  H.KillQuest(d, 2, 10, 100, { name = "Boars II", preAll = { 1 } })
  H.KillQuest(d, 3, 11, 101, { name = "Goats" })
  local m = H.Model(d)
  local done, store = {}, {}
  local p = H.Progress(done, store)
  local o = { pos = { map = 1, x = 20, y = 20 }, scope = { [1] = true } }
  local r = H.Plan(m, p, o)
  H.eq(r.steps[1].key, "pickup:1", "start")
  p:SetLog({ H.Log(1, false, { { text = "Boar slain: 0/5" } }) }) -- accepted
  r = H.Plan(m, p, o)
  H.eq(r.steps[1].kind, "work", "after accepting")
  H.ok(H.contains(r.steps[1].quests, 1), "works on quest 1")
  p:SetLog({ H.Log(1, true, { { text = "Boar slain: 5/5", finished = true } }) }) -- objectives done
  r = H.Plan(m, p, o)
  H.eq(r.steps[1].key, "turnin:1", "after progress")
  p:SetLog({})
  p:ObserveAbandon(1) -- abandoned
  r = H.Plan(m, p, o)
  H.eq(r.steps[1].key, "pickup:1", "after abandoning")
  p:ObserveTurnIn(1)
  done[1] = true -- turned in
  r = H.Plan(m, p, o)
  H.eq(r.steps[1].key, "pickup:2", "follow-up after the turn-in")
  o.pos, o.scope = { map = 2, x = 20, y = 20 }, { [2] = true } -- zone change (scope: current zone)
  r = H.Plan(m, p, o)
  H.eq(r.steps[1].key, "pickup:3", "after changing zone")
  for _, s in ipairs(r.steps) do H.eq(s.loc.map, 2, "steps stay in the selected zone") end
end)

-- 11. Route stability: a small move or a negligible score change keeps the first step.
T("11 small changes do not reshuffle the route", function()
  local d = H.Data()
  H.Npc(d, 20, "West Giver", { [1] = { { 40, 50 } } })
  H.Npc(d, 21, "East Giver", { [1] = { { 60, 50 } } })
  H.Npc(d, 120, "West Mob", { [1] = { { 30, 50 } } })
  H.Npc(d, 121, "East Mob", { [1] = { { 70, 50 } } })
  H.KillQuest(d, 1, 20, 120)
  H.KillQuest(d, 2, 21, 121)
  local m = H.Model(d)
  local r1 = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 50.5, y = 50 } })
  H.eq(r1.steps[1].key, "pickup:2", "east is a little closer")
  local fresh = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 49.5, y = 50 } })
  H.eq(fresh.steps[1].key, "pickup:1", "without history, west is now a little closer")
  local kept = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 49.5, y = 50 }, prev = { keys = r1.keys } })
  H.eq(kept.steps[1].key, "pickup:2", "with the previous route the first step stays")
  local far = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 42, y = 50 }, prev = { keys = r1.keys } })
  H.eq(far.steps[1].key, "pickup:1", "a clearly better step still wins")
  local again = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 50.5, y = 50 } })
  H.deepEq(again.keys, r1.keys, "same input, same route (deterministic)")
end)

-- 13. Overrides: Forever and user layers win field by field without touching the upstream record.
T("13 overrides take precedence without modifying upstream data", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.KillQuest(d, 1, 10, nil, { name = "Upstream name", reqLevel = 5, preAll = { 9 } })
  local forever = {
    { kind = "quest", id = 1, field = "reqLevel", value = 1, source = "test: in game" },
    { kind = "quest", id = 1, field = "preAll", value = BBQ.Schema.NONE, source = "test: removed on Forever" },
    { kind = "quest", id = 2, record = { "Forever only", 1, 3, 0, 0, { 10 }, nil, nil, { 10 } }, source = "test: new quest" },
    { kind = "quest", id = 1, field = "level", value = 99 }, -- no source: ignored
    { kind = "quest", id = 1, field = "bogus", value = 1, source = "x" },
  }
  local user = { { kind = "quest", id = 1, field = "reqLevel", value = 2, source = "me" } }
  local m = H.Model(d, { { "forever", forever }, { "user", user } })
  local q = m:Quest(1)
  H.eq(q.reqLevel, 2, "user layer wins over forever")
  H.ok(q.src.reqLevel:find("^user:"), "provenance of reqLevel")
  H.eq(q.preAll, nil, "NONE clears a field")
  H.ok(q.src.preAll:find("^forever:"), "provenance of preAll")
  H.eq(q.level, 5, "an entry without a source is ignored")
  H.eq(q.src.level, "upstream", "untouched field")
  H.eq(d.quests[1][BBQ.Schema.QUEST.reqLevel], 5, "upstream record unchanged")
  H.ok(d.quests[1][BBQ.Schema.QUEST.preAll], "upstream prerequisite unchanged")
  H.eq(m:Quest(2).name, "Forever only", "record added by a layer")
  H.ok(H.contains(m:QuestIds(), 2), "added record is listed")
  H.eq(#m.problems, 2, "problems reported (no source, unknown field)")
end)

-- 14. Exclusive branches: only one side is routed; a closed side is unavailable, not missing.
T("14 exclusive branches", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Rival", { [1] = { { 22, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 30, 30 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Side A", exclusive = { 2 } })
  H.KillQuest(d, 2, 11, 100, { name = "Side B" }) -- exclusivity listed on one side only
  H.KillQuest(d, 3, 11, 100, { name = "After B", preAll = { 2 } })
  local m = H.Model(d)
  local r = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 20, y = 20 } })
  local a, b = H.StepIndex(r, "pickup", 1), H.StepIndex(r, "pickup", 2)
  H.ok((a ~= nil) ~= (b ~= nil), "exactly one branch picked up (" .. H.Describe(m, r) .. ")")
  local e = BBQ.Eligibility.New(H.Ctx(m, H.Progress({ [1] = true }))):Evaluate()
  H.eq(e.state[2], "unavailable", "other branch closed")
  H.eq(e.state[3], "unavailable", "its follow-up is unavailable, not blocked")
  local e0 = BBQ.Eligibility.New(H.Ctx(m, H.Progress({}))):Evaluate()
  H.eq(BBQ.Summary.Count(m, e0, { 1, 2 }).countable, 1, "a choice counts once")
end)

-- 15. Multiple spawn areas: one sensible place, not a tour of every spawn.
T("15 one location chosen among many spawns", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 15, 15 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 10, 10 }, { 11, 10 }, { 12, 11 }, { 90, 90 }, { 91, 90 } } })
  H.KillQuest(d, 1, 10, 100)
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Boar slain: 0/5" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 15, y = 15 } })
  local works = {}
  for _, s in ipairs(r.steps) do
    if s.kind == "work" then works[#works + 1] = s end
  end
  H.eq(#works, 1, "one work step")
  H.ok(works[1].loc.x < 20 and works[1].loc.y < 20, "the near spawn group, got " .. works[1].loc.x .. "," .. works[1].loc.y)
  H.eq(works[1].cluster.tasks[1].spot.n, 3, "centre of the 3 nearby spawns")
end)

-- 16. Missing travel data: unknown stays unknown.
T("16 unknown connections are not given a distance", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Islander", { [3] = { { 50, 50 } } })
  H.Npc(d, 100, "Island Crab", { [3] = { { 55, 50 } } })
  H.Npc(d, 101, "Glen Toad", { [5] = { { 50, 50 } } })
  H.KillQuest(d, 1, 11, 100)
  H.KillQuest(d, 2, 10, 101)
  local m = H.Model(d)
  local tr = BBQ.Geo.Travel.New(m, {}, {}, "Horde")
  local y, label = tr:Cost({ map = 1, x = 20, y = 20 }, { map = 3, x = 50, y = 50 })
  H.eq(y, nil, "other continent without transport")
  H.ok(label:find("no known connection"), label)
  H.eq((tr:Cost({ map = 1, x = 20, y = 20 }, { map = 5, x = 50, y = 50 })), nil, "map without geometry")
  H.eq((tr:Cost({ map = 1, x = 20, y = 20 }, { map = 4, x = 50, y = 50 })), nil, "instance interior")
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Island Crab slain: 0/5" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 } })
  local w = H.StepIndex(r, "work", 1)
  H.ok(w, "the work is still listed")
  H.eq(r.steps[w].yards, nil, "no distance invented")
  local found = false
  for _, line in ipairs(r.steps[w].why) do
    if line:find("route unknown", 1, true) then found = true end
  end
  H.ok(found, "explained as unknown")
  -- with a boat the same trip has a labelled estimate
  local tr2 = BBQ.Geo.Travel.New(m, {}, { { "boat", "AH", { 1, 10, 10, "Dock" }, { 3, 40, 40, "Pier" } } }, "Horde")
  local y2, l2 = tr2:Cost({ map = 1, x = 20, y = 20 }, { map = 3, x = 50, y = 50 })
  H.ok(y2 and y2 > BBQ.Geo.TRANSFER_PENALTY and l2:find("boat"), "boat route: " .. tostring(l2))
end)

-- 17b. Quest log full: the area with the most turn-ins first, all of them, even though one is closer.
T("17b a full quest log routes to the area with the most turn-ins", function()
  local d = H.Data()
  H.Npc(d, 10, "Near Elder", { [1] = { { 22, 20 } } })                          -- 1 turn-in, 20 yards away
  H.Npc(d, 11, "Far Elder", { [1] = { { 80, 80 } } })                           -- 3 turn-ins, ~850 yards away
  H.Npc(d, 12, "Far Scout", { [1] = { { 82, 80 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 25, 20 } } })
  H.KillQuest(d, 1, 10, 100)
  H.KillQuest(d, 2, 11, 100)
  H.KillQuest(d, 3, 11, 100)
  H.KillQuest(d, 4, 12, 100)
  H.KillQuest(d, 5, 10, 100) -- still open: work right next to you
  for id = 6, 8 do H.KillQuest(d, id, 10, 100) end -- available, waiting for room
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, true), H.Log(2, true), H.Log(3, true), H.Log(4, true), H.Log(5, false, { { text = "Boar slain: 0/5" } }) })
  local pos = { map = 1, x = 20, y = 20 }
  local r = H.Plan(m, p, { pos = pos, logMax = 6, logReserve = 1 })
  -- Quest 5's boars are right next to you, on the way: done first, so it is one more to hand in
  H.ok(r.steps[1].kind == "work" and r.steps[1].quests[1] == 5, "step 1: the boars on the way (" .. H.Describe(m, r) .. ")")
  H.ok(table.concat(r.steps[1].why, "|"):find("on the way to turning in", 1, true), table.concat(r.steps[1].why, "|"))
  for i = 2, 4 do
    local s = r.steps[i]
    H.ok(s.kind == "turnin" and (s.quests[1] == 2 or s.quests[1] == 3 or s.quests[1] == 4), "step " .. i .. " is a far turn-in (" .. H.Describe(m, r) .. ")")
  end
  H.ok(table.concat(r.steps[2].why, "|"):find("quest log is full", 1, true), table.concat(r.steps[2].why, "|"))
  H.ok(table.concat(r.steps[3].why, "|"):find("making room", 1, true), "kept for the area: " .. table.concat(r.steps[3].why, "|"))
  -- with room in the log: the near turn-in first, as before
  local r2 = H.Plan(m, p, { pos = pos, logMax = 20, logReserve = 1 })
  H.ok(r2.steps[1].kind ~= "turnin" or r2.steps[1].quests[1] == 1, "room: nearest first (" .. H.Describe(m, r2) .. ")")
  H.ok(not table.concat(r2.steps[1].why, "|"):find("log is full", 1, true), "no full-log note with room")
end)

T("17f a nearly full log: easy work on the way to the turn-in comes first, work off the way does not", function()
  -- on the way to a turn-in, a kill quest on the way (or closer) is done first, so there are more quests to turn in
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 60, 20 } } })        -- the turn-in, east
  H.Npc(d, 100, "Boar", { [1] = { { 40, 20 } } })        -- on the way east
  H.Npc(d, 101, "Wolf", { [1] = { { 20, 75 } } })        -- far south, off the way
  H.KillQuest(d, 1, 10, 100)
  H.KillQuest(d, 2, 10, 100)
  H.KillQuest(d, 3, 10, 101)
  for id = 4, 6 do H.KillQuest(d, id, 10, 100) end       -- available: the log has no room to spare for them
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, true), H.Log(2, false, { { text = "Boar slain: 0/5" } }), H.Log(3, false, { { text = "Wolf slain: 0/5" } }) })
  local pos = { map = 1, x = 20, y = 20 }
  local r = H.Plan(m, p, { pos = pos, logMax = 7, logReserve = 1 })
  H.ok(r.steps[1].kind == "work" and r.steps[1].quests[1] == 2, "the boars on the way first (" .. H.Describe(m, r) .. ")")
  H.ok(table.concat(r.steps[1].why, "|"):find("on the way to turning in Quest 1", 1, true), table.concat(r.steps[1].why, "|"))
  local wolves, turnin = H.StepIndex(r, "work", 3), H.StepIndex(r, "turnin", 1)
  H.ok(turnin and (not wolves or turnin < wolves), "the wolves, off the way, after the turn-in (" .. H.Describe(m, r) .. ")")
end)

-- A full log with nothing to do in the route's zone (map 1): two ready turn-ins lie in another zone (map 2).
local function fullElsewhere(ready)
  local d = H.Data()
  H.Npc(d, 10, "Local Elder", { [1] = { { 22, 20 } } })
  H.Npc(d, 20, "Other Elder", { [2] = { { 30, 30 } } })
  H.Npc(d, 21, "Other Scout", { [2] = { { 32, 30 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 25, 20 } } })
  H.Npc(d, 200, "Raptor", { [2] = { { 40, 40 } } })
  H.KillQuest(d, 1, 20, 200)
  H.KillQuest(d, 2, 21, 200)
  H.KillQuest(d, 3, 10, 100)
  H.KillQuest(d, 4, 10, 100) -- offered in the route's zone
  H.KillQuest(d, 5, 20, 200)                             -- offered in the other zone
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, ready, { { text = "Raptor slain: 0/5" } }), H.Log(2, ready, { { text = "Raptor slain: 0/5" } }) })
  return m, p
end
local HERE = { map = 1, x = 20, y = 20 }

T("17g a full quest log with nothing to do in the route's zone goes to the turn-ins of another zone", function()
  local m, p = fullElsewhere(true)
  local r = H.Plan(m, p, { pos = HERE, scope = { [1] = true }, logMax = 3, logReserve = 1 })
  H.ok(r.steps[1] and r.steps[1].kind == "turnin", "step 1 is a turn-in (" .. H.Describe(m, r) .. ")")
  H.ok(r.steps[2] and r.steps[2].kind == "turnin", "the other one there before going back (" .. H.Describe(m, r) .. ")")
  H.ok(table.concat(r.steps[1].why, "|"):find("quest log is full", 1, true), table.concat(r.steps[1].why, "|"))
  H.ok(r.steps[3] and r.steps[3].kind == "pickup" and r.steps[3].loc.map == 1, "then back to the zone (" .. H.Describe(m, r) .. ")")
  H.eq(r.notes[1], nil, "no note that it waits until you are there")
  -- with room in the log the route keeps to its zone
  local r2 = H.Plan(m, p, { pos = HERE, scope = { [1] = true }, logMax = 20, logReserve = 1 })
  for _, s in ipairs(r2.steps) do H.ok(s.loc.map == 1, "room: only the route's zone (" .. H.Describe(m, r2) .. ")") end
end)

T("17h after the first of those turn-ins, a new plan stays for the others close by", function()
  local m, p = fullElsewhere(true)
  p:SetLog({ H.Log(2, true) }) -- quest 1 handed in: one slot free
  local r = H.Plan(m, p, { pos = { map = 2, x = 30, y = 30 }, scope = { [1] = true }, logMax = 3, logReserve = 1 })
  H.ok(r.steps[1] and r.steps[1].kind == "turnin" and r.steps[1].quests[1] == 2, H.Describe(m, r))
end)

T("17i a full quest log with nothing ready works on its quests in another zone", function()
  local m, p = fullElsewhere(false)
  local r = H.Plan(m, p, { pos = HERE, scope = { [1] = true }, logMax = 3, logReserve = 1 })
  H.ok(r.steps[1] and r.steps[1].kind == "work" and r.steps[1].loc.map == 2, H.Describe(m, r))
  H.ok(r.steps[2] and r.steps[2].kind == "turnin", H.Describe(m, r))
end)

T("17j a run whose pick-ups wait for room makes room first", function()
  local m, p = fullElsewhere(true)
  local ctx = H.Ctx(m, p, { pos = HERE, logMax = 3, logReserve = 1 })
  ctx.focus = { [3] = true }
  local r = BBQ.Planner.Plan(m, ctx)
  H.ok(r.steps[1] and r.steps[1].kind == "turnin", H.Describe(m, r))
  H.ok(H.StepIndex(r, "pickup", 3), "then the run's quest: " .. H.Describe(m, r))
end)

T("17k quests of other zones are not counted as waiting for room; a full log with no way out is reported", function()
  local m, p = fullElsewhere(true)
  local ctx = H.Ctx(m, p, { pos = HERE, scope = { [1] = true }, logMax = 3, logReserve = 1 })
  ctx.ignored = { [1] = true, [2] = true } -- nothing in the log can be routed
  local r = BBQ.Planner.Plan(m, ctx)
  H.eq(#r.steps, 0, H.Describe(m, r))
  H.eq(r.waitingForRoom, 2, "quests 3 and 4, not 5")
  H.ok(r.logFull, "the full log is reported")
end)

-- 17. Quest-log capacity: no pickups while the log is full.
T("17 pickups respect the quest log size", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 25, 20 } } })
  for id = 1, 5 do H.KillQuest(d, id, 10, 100) end
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Boar slain: 0/5" } }), H.Log(2, false, { { text = "Boar slain: 0/5" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, logMax = 3, logReserve = 1 })
  local firstTurnin = H.StepIndex(r, "turnin", 1) or H.StepIndex(r, "turnin", 2)
  H.ok(firstTurnin, "a turn-in is planned")
  for i = 1, firstTurnin - 1 do H.ok(r.steps[i].kind ~= "pickup", "no pickup with a full log (" .. H.Describe(m, r) .. ")") end
  H.ok(r.waitingForRoom >= 0, "waiting count reported")
  local r2 = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, logMax = 3, logReserve = 1, maxSteps = 1 })
  H.ok(r2.waitingForRoom > 0, "quests waiting for room are counted")
end)

T("17c without a reported log size, 40 is assumed (WoW Forever's quest log)", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 25, 20 } } })
  for id = 1, 30 do H.KillQuest(d, id, 10, 100) end
  local m = H.Model(d)
  local p = H.Progress({})
  local log = {}
  for id = 1, 25 do log[#log + 1] = H.Log(id, false, { { text = "Boar slain: 0/5" } }) end
  p:SetLog(log)
  local ctx = H.Ctx(m, p, { pos = { map = 1, x = 20, y = 20 }, logReserve = 1 })
  ctx.logMax, ctx.maxSteps = nil, 1 -- the client reported no size
  local r = BBQ.Planner.Plan(m, ctx)
  H.ok(r.logAssumed, "the size is marked as assumed")
  H.eq(r.waitingForRoom, 0, "25 quests in the log still leave room")
end)

T("17d a low quest in the log with its turn-in in another zone does not hide this zone's quests", function()
  -- level 20 in Undercity with Return to Podrig (10) ready in the log, its turn-in in Silverpine. The route found
  -- nothing (20-22 is above 10 + band) and the next zone went back and forth between Undercity and Tirisfal.
  local d = H.Data()
  H.Npc(d, 10, "Here Giver", { [1] = { { 50, 50 } } })
  H.Npc(d, 11, "Far Taker", { [2] = { { 50, 50 } } })
  H.Npc(d, 100, "Here Mob", { [1] = { { 52, 52 } } })
  H.KillQuest(d, 1, 11, 100, { name = "Old Errand", level = 10 })
  H.KillQuest(d, 2, 10, 100, { name = "Here Work", level = 20 })
  local m = H.Model(d)
  local function plan(log)
    local p = H.Progress({})
    p:SetLog(log)
    return H.Plan(m, p, { level = 20, preset = "travel", pos = { map = 1, x = 50, y = 50 }, scope = { [1] = true } })
  end
  local r = plan({ H.Log(1, true) })
  H.ok(H.StepIndex(r, "pickup", 2), "ready elsewhere: this zone's level-20 quest is routed: " .. H.Describe(m, r))
  r = plan({ H.Log(1, false, { { text = "Here Mob slain: 0/8" } }) })
  H.eq(r.steps[1].quests[1], 1, "its objectives are here: the low quest still comes first: " .. H.Describe(m, r))
end)

T("17e a nearly full quest log (35 of 40) favours turn-ins over new pick-ups", function()
  local d = H.Data()
  H.Npc(d, 10, "Near Giver", { [1] = { { 22, 20 } } })   -- a new quest, 20 yards away
  H.Npc(d, 11, "Turn-in Elder", { [1] = { { 40, 20 } } }) -- a ready turn-in, ~200 yards away
  H.Npc(d, 100, "Boar", { [1] = { { 90, 90 } } })
  H.KillQuest(d, 1, 11, 100)
  H.KillQuest(d, 2, 10, 100)
  local m = H.Model(d)
  local function plan(inLog)
    local p = H.Progress({})
    local log = { H.Log(1, true) }
    p:SetLog(log)
    p.logCount = inLog
    return H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, logMax = 40, logReserve = 1 })
  end
  local r = plan(30)
  H.eq(r.steps[1].key, "pickup:2", "room left: the nearer pick-up first (" .. H.Describe(m, r) .. ")")
  r = plan(35)
  H.eq(r.steps[1].key, "turnin:1", "35 of 40: the turn-in first (" .. H.Describe(m, r) .. ")")
  H.ok(table.concat(r.steps[1].why, "|"):find("nearly full (35 of 40)", 1, true), table.concat(r.steps[1].why, "|"))
  H.deepEq(r.steps[1].tips, { "Your quest log is nearly full: turn-ins first." })
end)

T("18 a class quest wins a close call, but not a far trip", function()
  -- two quests at the same level; the warrior-only one a little farther than the ordinary one
  local function world(classX)
    local d = H.Data()
    H.Npc(d, 10, "Near Giver", { [1] = { { 55, 50 } } })
    H.Npc(d, 11, "Class Trainer", { [1] = { { classX, 50 } } })
    H.Npc(d, 100, "Boar", { [1] = { { 55, 53 } } })
    H.Npc(d, 101, "Wolf", { [1] = { { classX, 53 } } })
    H.KillQuest(d, 1, 10, 100, { name = "Plain Boars", level = 5 })
    H.KillQuest(d, 2, 11, 101, { name = "Warrior Trial", level = 5, classes = 1 })
    return H.Model(d)
  end
  local pos = { pos = { map = 1, x = 50, y = 50 }, classId = 1 }
  local m = world(56)
  local r = H.Plan(m, H.Progress({}), pos)
  H.eq(r.steps[1].key, "pickup:2", "a little farther: the class quest first (" .. H.Describe(m, r) .. ")")
  H.ok(table.concat(r.steps[1].why, "|"):find("a class quest", 1, true), table.concat(r.steps[1].why, "|"))
  -- without the bonus the nearer quest would lead
  local saved = BBQ.Planner.CLASS_FIRST
  BBQ.Planner.CLASS_FIRST = 0
  H.eq(H.Plan(m, H.Progress({}), pos).steps[1].key, "pickup:1", "no bonus: the nearer quest")
  BBQ.Planner.CLASS_FIRST = saved
  -- far across the map: the nearby quest still comes first
  m = world(90)
  r = H.Plan(m, H.Progress({}), pos)
  H.eq(r.steps[1].key, "pickup:1", "far away: the nearby quest first (" .. H.Describe(m, r) .. ")")
end)

-- 19. Zones you ignore (every character of the account): their quests are not picked up; one also given elsewhere is,
-- and one you have already taken is still routed.
T("19 ignored zones: no quest given only there is routed; taken ones and ones given elsewhere too still are", function()
  local d = H.Data()
  H.Npc(d, 10, "Vale Giver", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Ridge Giver", { [2] = { { 20, 20 } } })
  H.Npc(d, 12, "Ridge Twin", { [2] = { { 30, 30 } }, [1] = { { 30, 30 } } })
  H.Npc(d, 100, "Vale Boar", { [1] = { { 25, 25 } } })
  H.Npc(d, 101, "Ridge Wolf", { [2] = { { 25, 25 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Vale quest" })
  H.KillQuest(d, 2, 11, 101, { name = "Ridge quest" })
  H.KillQuest(d, 3, 12, 101, { name = "Given in both" })
  H.KillQuest(d, 4, 11, 101, { name = "Ridge quest taken" })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(4, false, { { text = "Ridge Wolf slain: 0/5" } }) })
  local all = { [1] = true, [2] = true }
  local r = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, scope = all, ignoredZones = { [2] = true } })
  local ev = r.actual
  H.eq(ev.state[2], "excluded", "a quest given only in an ignored zone")
  H.eq(ev.info[2].reason, "zone ignored by you")
  H.eq(BBQ.Eligibility.Explain(m, ev.state[2], ev.info[2]), "Given in a zone you ignore", "its reason, as the guide shows it")
  H.no(H.StepIndex(r, "pickup", 2), "not picked up")
  H.eq(ev.state[3], "available", "given in an ignored zone and one you do not ignore")
  H.ok(H.StepIndex(r, "work", 4), "a quest you already took there is still worked")
  H.ok(H.StepIndex(r, "pickup", 1), "the other zone's quests as before")
  local r2 = H.Plan(m, p, { pos = { map = 1, x = 20, y = 20 }, scope = all })
  H.ok(H.StepIndex(r2, "pickup", 2), "without the list, routed")
end)
