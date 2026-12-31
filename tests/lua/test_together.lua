-- Play together (Core/Together.lua) and cues (Core/Cues.lua). SYNTHETIC fixtures.
local BBQ = NS.BBQ
local TG = BBQ.Together
local Cues = BBQ.Cues

T("P1 a quest log round-trips through the messages, split into parts that fit an addon message", function()
  local log = {}
  for i = 1, 40 do log[#log + 1] = { id = 10000 + i, complete = i % 3 == 0 } end
  local msgs = TG.Encode(log, 7)
  H.ok(#msgs >= 2, "40 quests need more than one message: " .. #msgs)
  for _, m in ipairs(msgs) do H.ok(#m <= 255, "message fits: " .. #m) end
  local inbox = TG.NewInbox()
  -- parts arrive in any order; the log counts once all are in
  for i = #msgs, 2, -1 do H.eq(inbox:Add("Nivia", msgs[i]), nil, "part " .. i .. " alone is not a log") end
  H.eq(inbox:Add("Nivia", msgs[1]), "log", "the last part completes it")
  local got = inbox.logs.Nivia
  H.eq(got[10003], true, "ready to turn in")
  H.eq(got[10001], false, "in progress")
  local n = 0
  for _ in pairs(got) do n = n + 1 end
  H.eq(n, 40, "every quest")
end)

T("P2 an empty log, a request, a newer log replacing the old one, unknown messages ignored", function()
  local inbox = TG.NewInbox()
  H.eq(inbox:Add("Nivia", TG.Encode({ { id = 5 } }, 1)[1]), "log")
  H.eq(inbox:Add("Nivia", TG.Encode({}, 2)[1]), "log", "an empty log is one message")
  H.eq(next(inbox.logs.Nivia), nil, "the empty log replaced the old one")
  H.eq(inbox:Add("Nivia", TG.REQUEST), "request")
  H.eq(inbox:Add("Nivia", "L9:1:1/1:5"), nil, "another version")
  H.eq(inbox:Add("Nivia", "hello"), nil, "not ours")
end)

T("P3 shared quests name who has them; members who left are forgotten", function()
  local inbox = TG.NewInbox()
  inbox:Add("Sabrine", TG.Encode({ { id = 1 }, { id = 2 } }, 1)[1])
  inbox:Add("Nivia", TG.Encode({ { id = 2 } }, 1)[1])
  local sh = TG.Shared(inbox.logs)
  H.deepEq(sh[2], { "Nivia", "Sabrine" })
  H.deepEq(sh[1], { "Sabrine" })
  H.eq(TG.Names({ "Nivia", "Sabrine" }), "Nivia and Sabrine")
  H.eq(TG.Names({ "A", "B", "C" }), "A, B and C")
  H.eq(inbox:Keep({ Nivia = true }), true, "Sabrine left")
  H.eq(inbox.logs.Sabrine, nil)
  H.eq(inbox:Keep(nil), true, "out of the group: nobody")
  H.eq(TG.Shared(inbox.logs), nil)
end)

T("P4 the route puts a quest a group member has first, and says so", function()
  local d = H.Data()
  H.Npc(d, 10, "Near Giver", { [1] = { { 55, 50 } } })
  H.Npc(d, 11, "Far Giver", { [1] = { { 80, 50 } } })
  H.Npc(d, 100, "Boar", { [1] = { { 56, 52 } } })
  H.Npc(d, 101, "Wolf", { [1] = { { 81, 52 } } })
  H.KillQuest(d, 1, 10, 100, { name = "Near Boars", level = 5 })
  H.KillQuest(d, 2, 11, 101, { name = "Far Wolves", level = 5 })
  local m = H.Model(d)
  local alone = H.Plan(m, H.Progress({}), { pos = { map = 1, x = 50, y = 50 } })
  H.eq(alone.steps[1].key, "pickup:1", "alone: the nearer quest")
  local ctx = H.Ctx(m, H.Progress({}), { pos = { map = 1, x = 50, y = 50 } })
  ctx.together = { [2] = { "Nivia" } }
  local r = BBQ.Planner.Plan(m, ctx)
  H.eq(r.steps[1].key, "pickup:2", "together: the quest Nivia has")
  H.ok(table.concat(r.steps[1].why, "|"):find("Nivia has Far Wolves too: do it together", 1, true), table.concat(r.steps[1].why, "|"))
  H.deepEq(r.steps[1].together.names, { "Nivia" })
  H.deepEq(r.steps[1].tips, { "Nivia has this quest too." }, "the step box gets one short line")
  H.deepEq(alone.steps[1].tips, {}, "a plain pickup needs no tip (the why lines keep the distance and level)")
end)

T("C1 cues: finished objectives and quests ready to turn in, not new quests", function()
  local prev = { { id = 1, complete = false, objectives = { { finished = false }, { finished = false } } },
                 { id = 2, complete = false, objectives = { { finished = false } } } }
  local now = { { id = 1, complete = false, objectives = { { finished = true }, { finished = false } } },
                { id = 2, complete = true, objectives = { { finished = true } } },
                { id = 3, complete = true, objectives = { { finished = true } } } }
  local d = Cues.Diff(prev, now)
  H.eq(d.objectives, 1, "one objective on quest 1")
  H.deepEq(d.ready, { 2 })
  H.eq(Cues.Diff(nil, now).objectives, 0, "the first read is no progress")
  local talk = { { id = 4, complete = true, noObjectives = true, objectives = {} } }
  H.eq(#Cues.Diff({ { id = 4, complete = true, objectives = {} } }, talk).ready, 0, "a talk-to quest was always ready")
end)

T("C2 cues: the route moved on only when its old first step is gone; a zone is done when nothing is open", function()
  local route = { steps = { { key = "b" } }, keys = { "b", "c" } }
  H.eq(Cues.StepDone({ "a", "b" }, route), true, "a is done")
  H.eq(Cues.StepDone({ "c", "b" }, route), false, "c was only put later")
  H.eq(Cues.StepDone({ "b" }, route), false, "same step")
  H.eq(Cues.StepDone(nil, route), false, "no previous route")
  H.eq(Cues.ZoneComplete({ done = 5, open = 0, unknown = 0, excluded = 2 }), true)
  H.eq(Cues.ZoneComplete({ done = 5, open = 1, unknown = 0, excluded = 0 }), false)
  H.eq(Cues.ZoneComplete({ done = 0, open = 0, unknown = 0, excluded = 3 }), false, "nothing done there")
end)
