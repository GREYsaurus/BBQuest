-- Objective progress in work steps ("kill Mottled Boar 3/8"), from the quest log. SYNTHETIC fixtures.
local BBQ = NS.BBQ

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Mottled Boar", { [1] = { { 60, 60 }, { 62, 61 } } })
  H.Npc(d, 101, "Bristleback", { [1] = { { 61, 60 } } })
  H.Item(d, 500, "Boar Tusk", { 100 })
  H.KillQuest(d, 1, 10, 100, { name = "Boar Hunt" })
  H.KillQuest(d, 2, 10, nil, { name = "Tusks", objectives = { i = { 500 } } })
  H.KillQuest(d, 3, 10, 100, { name = "More Boars" })
  H.KillQuest(d, 4, 10, 101, { name = "Bristles" })
  return d
end

local function workText(log)
  local m = H.Model(world())
  local p = H.Progress({}); p:SetLog(log)
  local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
  for _, s in ipairs(r.steps) do if s.kind == "work" then return BBQ.Planner.StepText(m, s), s end end
  return ""
end

T("C1 counts from the log text, one per quest when quests share a target", function()
  local t = workText({ H.Log(1, false, { { text = "Mottled Boar slain: 3/8" } }), H.Log(2, false, { { text = "Boar Tusk: 1/5" } }),
                       H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  H.ok(t:find("kill Mottled Boar 3/8 + 0/4", 1, true), t)
  H.ok(t:find("collect Boar Tusk 1/5", 1, true), t)
end)

T("C2 counts from the client's numbers (C_QuestLog) win over the text", function()
  local t = workText({ H.Log(4, false, { { text = "Bristleback slain", have = 2, need = 6 } }) })
  H.ok(t:find("kill Bristleback 2/6", 1, true), t)
end)

T("C3 no count in the log: the plain label", function()
  local t = workText({ H.Log(4, false, { { text = "Slay the bristlebacks" } }) })
  H.ok(t:find("kill Bristleback", 1, true) and not t:find("/", 1, true), t)
end)

T("C4 progress reading: have/need, text, nothing", function()
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Mottled Boar slain: 5/8" } }), H.Log(2, false, { { text = "Boar Tusk", have = 0, need = 0 } }) })
  local h, n = p:ObjectiveCount(1, "Mottled Boar")
  H.eq(h, 5); H.eq(n, 8)
  H.eq(p:ObjectiveCount(2, "Boar Tusk"), nil, "need 0 is no count")
  H.eq(p:ObjectiveCount(1, "Kobold"), nil, "no matching line")
  H.eq(p:ObjectiveCount(9, "Mottled Boar"), nil, "not in the log")
end)

T("C5 the targets one by one, for the next-step frame", function()
  local _, s = workText({ H.Log(1, false, { { text = "Mottled Boar slain: 3/8" } }), H.Log(2, false, { { text = "Boar Tusk: 1/5" } }),
                          H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  local m = H.Model(world())
  H.eq(BBQ.Planner.WorkHeading(m, s):find("^Work on ") ~= nil, true, "heading")
  local byLabel = {}
  for _, e in ipairs(BBQ.Planner.WorkTargets(s)) do byLabel[e.label] = BBQ.Planner.CountText(e.counts) end
  H.eq(byLabel["kill Mottled Boar"], "3/8 + 0/4")
  H.eq(byLabel["collect Boar Tusk"], "1/5")
end)

T("C6 the short label for waypoint arrows: kind and first quest, no targets or counts", function()
  local _, s = workText({ H.Log(1, false, { { text = "Mottled Boar slain: 3/8" } }), H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  local m = H.Model(world())
  local t = BBQ.Planner.ShortText(m, s)
  H.ok(t:find("^Work: ") and t:find("(+1)", 1, true) and not t:find("/", 1, true) and not t:find("kill", 1, true), t)
end)
