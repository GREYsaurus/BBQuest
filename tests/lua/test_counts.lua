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
  local p = H.Progress({})
  p:SetLog(log)
  local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
  for _, s in ipairs(r.steps) do
    if s.kind == "work" then return BBQ.Planner.StepText(m, s), s end
  end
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
  H.eq(h, 5)
  H.eq(n, 8)
  H.eq(p:ObjectiveCount(2, "Boar Tusk"), nil, "need 0 is no count")
  H.eq(p:ObjectiveCount(1, "Kobold"), nil, "no matching line")
  H.eq(p:ObjectiveCount(9, "Mottled Boar"), nil, "not in the log")
end)

T("C4b a name inside another's line: the line that is about it (Night Web's Hollow)", function()
  -- "Night Web Spider" is also in "Young Night Web Spider slain": the young spiders' 3/10 was shown for both
  local p = H.Progress({})
  p:SetLog({ H.Log(380, false, { { text = "Young Night Web Spider slain: 3/10", finished = false },
    { text = "Night Web Spider slain: 0/8", finished = false } }) })
  local h, n = p:ObjectiveCount(380, "Night Web Spider")
  H.eq(h, 0)
  H.eq(n, 8, "the grown spiders' own line")
  h, n = p:ObjectiveCount(380, "Young Night Web Spider")
  H.eq(h, 3)
  H.eq(n, 10, "the young ones'")
  -- the other order in the log too
  p:SetLog({ H.Log(380, false, { { text = "Night Web Spider slain: 1/8", finished = false },
    { text = "Young Night Web Spider slain: 10/10", finished = true } }) })
  H.eq(select(2, p:ObjectiveCount(380, "Night Web Spider")), 8)
  H.eq(p:ObjectiveFinished(380, "Night Web Spider"), false, "not finished: the young ones are")
end)

T("C5 the targets one by one, for the next-step frame", function()
  local _, s = workText({ H.Log(1, false, { { text = "Mottled Boar slain: 3/8" } }), H.Log(2, false, { { text = "Boar Tusk: 1/5" } }),
                          H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  local m = H.Model(world())
  H.eq(BBQ.Planner.WorkHeading(m, s):find("^Objectives for ") ~= nil, true, "heading")
  local byLabel = {}
  for _, e in ipairs(BBQ.Planner.WorkTargets(s)) do byLabel[e.label] = BBQ.Planner.CountText(e.counts) end
  H.eq(byLabel["kill Mottled Boar"], "3/8 + 0/4")
  H.eq(byLabel["collect Boar Tusk"], "1/5")
end)

T("C6 the short label for waypoint arrows: kind and first quest, no targets or counts", function()
  local _, s = workText({ H.Log(1, false, { { text = "Mottled Boar slain: 3/8" } }), H.Log(3, false, { { text = "Mottled Boar slain: 0/4" } }) })
  local m = H.Model(world())
  local t = BBQ.Planner.ShortText(m, s)
  H.ok(t:find("^Objectives: ") and t:find("(+1)", 1, true) and not t:find("/", 1, true) and not t:find("kill", 1, true), t)
end)

T("C7 a creature to talk to reads 'talk to', with its count", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 110, "Jorin Croge", { [1] = { { 60, 60 } } })
  H.Quest(d, 1, { name = "Touring", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { c = { 110 }, cv = { [110] = "talk" } } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Jorin Croge: 0/1" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
  local t = BBQ.Planner.StepText(m, r.steps[1])
  H.ok(t:find("talk to Jorin Croge 0/1", 1, true), t)
end)

T("C8 an objective the game's quest does not list is left out, only when every log line is accounted for", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 110, "Hilda the Breaker", { [1] = { { 60, 60 } } })
  H.Npc(d, 111, "Jorin Croge", { [1] = { { 61, 60 } } })
  H.Npc(d, 112, "Danitha Morr", { [1] = { { 62, 60 } } })
  H.Quest(d, 1, { name = "Touring", level = 5, startNpcs = { 10 }, endNpcs = { 10 },
    objectives = { c = { 110, 111, 112 }, cv = { [110] = "talk", [111] = "talk", [112] = "talk" } } })
  local m = H.Model(d)
  local function text(lines)
    local p = H.Progress({})
    p:SetLog({ H.Log(1, false, lines) })
    local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
    return BBQ.Planner.StepText(m, r.steps[1])
  end
  local t = text({ { text = "1/1 Speak with Hilda the Breaker", finished = true }, { text = "0/1 Speak with Jorin Croge" } })
  H.ok(t:find("Jorin Croge", 1, true) and not t:find("Danitha", 1, true) and not t:find("Hilda", 1, true), t)
  -- one line the data cannot match: keep everything open
  t = text({ { text = "0/1 Speak with Jorin Croge" }, { text = "0/1 Find the hidden ledger" } })
  H.ok(t:find("Danitha", 1, true) and t:find("Hilda", 1, true), "unsure: nothing left out: " .. t)
end)

T("C9 one count per quest, even when two of its objectives match the same log line", function()
  local d = H.Data()
  H.Npc(d, 10, "Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 120, "Tarnished Drudge", { [1] = { { 60, 60 } } })
  -- the same NPC twice (kill credit: credited list and root)
  H.Quest(d, 1, { name = "The Tarnished", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { k = { 120, 120 } } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Tarnished Drudge slain: 0/8" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
  local t = BBQ.Planner.StepText(m, r.steps[1])
  H.ok(t:find("kill Tarnished Drudge 0/8", 1, true) and not t:find("+", 1, true), t)
end)

T("C10 one objective worded differently in the log: the count of its only line", function()
  -- "Use Enchanted Gaea Seeds at Gaea Dirt Mound" is "Gaea seed planted: 4/10" in the log
  local t = workText({ H.Log(4, false, { { text = "Bristles gathered: 2/6" } }) })
  H.ok(t:find("kill Bristleback 2/6", 1, true), t)
  -- two lines, neither naming it: no guess
  t = workText({ H.Log(4, false, { { text = "Bristles gathered: 2/6" }, { text = "Ears taken: 1/3" } }) })
  H.ok(t:find("kill Bristleback", 1, true) and not t:find("/", 1, true), t)
end)

T("C11 the quest's own giver as its objective is not killed: the log's own line (Gerenzo's Orders, 1090)", function()
  local d = H.Data()
  H.Npc(d, 10, "Piznik", { [1] = { { 60, 60 } } })
  H.Quest(d, 1, { name = "Orders", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { c = { 10 } } })
  local m = H.Model(d)
  local function text(log)
    local p = H.Progress({})
    p:SetLog(log)
    local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
    for _, s in ipairs(r.steps) do
      if s.kind == "work" then return BBQ.Planner.StepText(m, s) end
    end
    return ""
  end
  local t = text({ H.Log(1, false, { { text = "Keep Piznik safe while he mines the mysterious ore", have = 0, need = 1 } }) })
  H.ok(t:find("Keep Piznik safe while he mines the mysterious ore 0/1", 1, true) and not t:find("kill", 1, true), t)
  -- the log's count is not repeated in the words
  t = text({ H.Log(1, false, { { text = "Piznik protected: 0/1" } }) })
  H.ok(t:find("Piznik protected 0/1", 1, true) and not t:find("0/1 0/1", 1, true), t)
  -- not in the log: the name alone, still no "kill"
  t = text({})
  H.ok(not t:find("kill", 1, true), t)
end)

T("C12 the reward of an NPC's own quest is not bought: get it from them, for what it asks (The Warsong Reports, 6543)", function()
  local d = H.Data()
  H.Npc(d, 10, "Kadrak", { [1] = { { 20, 20 } } })
  H.Npc(d, 20, "Warsong Scout", { [1] = { { 60, 60 } } })
  H.Item(d, 600, "Warsong Scout Update", {})
  H.Item(d, 601, "Warsong Report", {})
  H.Item(d, 602, "Bundle of Reports", {})
  d.items[600][5] = { 20 }
  d.items[600][6] = { 2 } -- vendors, questRewards
  d.items[601][7] = { 602 } -- itemDrops: out of the bundle
  H.Quest(d, 1, { name = "The Warsong Reports", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, sourceItem = 602,
    objectives = { i = { 600 } } })
  -- not offered here (as in the game, where the guide showed the objective): the work step is what is tested
  H.Quest(d, 2, { name = "Warsong Scout Update", level = 60, reqLevel = 60, startNpcs = { 20 }, endNpcs = { 20 }, objectives = { i = { 601 } } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Warsong Scout Update: 0/1" } }) })
  local r = H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 } })
  local t
  for _, s in ipairs(r.steps) do
    if s.kind == "work" then t = BBQ.Planner.StepText(m, s) end
  end
  H.ok(t and t:find("get Warsong Scout Update from Warsong Scout (hand in Warsong Report, from your Bundle of Reports) 0/1", 1, true)
    and not t:find("buy", 1, true), tostring(t))
end)
