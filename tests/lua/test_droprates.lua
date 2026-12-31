-- needs: QuestieDB
-- Drop chances (Core/DropRates.lua): read per item from the installed QuestieDB's drop tables in Questie's order
-- (correction, cMaNGOS, Wowhead), and shown on collect targets and item notes. Real QuestieDB tables, plus a
-- SYNTHETIC table for the step text.
local BBQ = NS.BBQ
local DR = BBQ.DropRates

T("DR-1 real tables: Questie's order, without loading them whole", function()
  local d = DR.FromSupport(LibQuestieDB.Support)
  H.ok(d, "QuestieDB has drop tables")
  local r, src = d:Rate(4892, 3121) -- Durotar Tiger Fur from Durotar Tiger
  H.eq(r, 35, "cMaNGOS first (Wowhead says 42)"); H.eq(src, "cmangos", "source")
  r, src = d:Rate(4887, 3103) -- Intact Makrura Eye
  H.eq(r, 65, "cMaNGOS 65 (Wowhead says 62)"); H.eq(src, "cmangos", "source")
  H.no(d.pserver:find("[159] = {", 1, true), "Refreshing Spring Water is not a quest-only drop")
  r, src = d:Rate(159, 6) -- Refreshing Spring Water from Kobold Vermin: Wowhead only
  H.ok(r and r > 10 and r < 12, "Wowhead value: " .. tostring(r)); H.eq(src, "wowhead", "source")
  H.eq(d:Rate(4892, 1), nil, "not dropped by that creature")
  H.eq(d:Rate(999999, 1), nil, "unknown item")
  local n = 0
  for _ in pairs(d.cache) do n = n + 1 end
  H.eq(n, 4, "only the items asked for were read")
  -- a correction that points to Wowhead (Questie's itemDropCorrections)
  local corr = LibQuestieDB.Support.Get("QuestieItemDropCorrections").Era
  local item, npc
  for i, t in pairs(corr) do for k, v in pairs(t) do if v == DR.WOWHEAD and d:Rate(i, k) then item, npc = i, k end end end
  if item then H.eq(select(2, d:Rate(item, npc)), "wowhead", "a correction to Wowhead wins over cMaNGOS") end
end)

T("DR-2 text: whole percents from 10, one decimal below, ranges", function()
  H.eq(DR.Text(35), "35%"); H.eq(DR.Text(42.0089), "42%"); H.eq(DR.Text(0.5), "0.5%"); H.eq(DR.Text(3), "3%")
  H.eq(DR.Text(44.2, 62.6), "44-63%"); H.eq(DR.Text(nil), nil)
end)

T("DR-3 collect targets carry the chance of the creatures near the work area", function()
  local d = H.Data()
  H.Npc(d, 20, "Near Crawler", { [1] = { { 30, 30 } } })
  H.Npc(d, 21, "Far Crawler", { [1] = { { 90, 90 } } })
  H.Npc(d, 10, "Giver", { [1] = { { 20, 20 } } })
  H.Item(d, 500, "Crawler Mucus", { 20, 21 })
  H.Quest(d, 1, { name = "Mucus", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { i = { 500 } } })
  local m = H.Model(d)
  m.dropRates = DR.New("return {\n    [500] = { -- Crawler Mucus\n        [20] = 52.5,\n        [21] = 20.0,\n    },\n}", nil, nil)
  local p = H.Progress({}); p:SetLog({ H.Log(1, false) })
  local route = H.Plan(m, p, { level = 5, pos = { map = 1, x = 29, y = 29 }, scope = { [1] = true } })
  local i = H.StepIndex(route, "work", 1)
  H.ok(i, "work step (" .. H.Describe(m, route) .. ")")
  local e = BBQ.Planner.WorkTargets(route.steps[i], m)[1]
  H.eq(e.drop, "53%", "the near crawler's chance, not the far one's")
  H.ok(BBQ.Planner.StepText(m, route.steps[i]):find("collect Crawler Mucus (53%)", 1, true), BBQ.Planner.StepText(m, route.steps[i]))
  m.dropRates = nil
  H.eq(BBQ.Planner.WorkTargets(route.steps[i], m)[1].drop, nil, "no drop tables: no percentage")
end)

-- A giver at 20,20 with two quests in the log: Pages (from Trolls next to you) and Boars (across the map).
local function rareWorld(rate, boars)
  local d = H.Data()
  H.Npc(d, 10, "Giver", { [1] = { { 20, 20 } } })
  H.Npc(d, 20, "Troll", { [1] = { { 30, 30 } } })
  H.Npc(d, 21, "Boar", { [1] = { { 80, 80 } } })
  H.Item(d, 500, "Torn Page", { 20 })
  H.Quest(d, 1, { name = "Pages", level = 5, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { i = { 500 } } })
  H.KillQuest(d, 2, 10, 21, { name = "Boars", level = 5 })
  local m = H.Model(d)
  m.dropRates = rate and DR.New("return {\n    [500] = {\n        [20] = " .. rate .. ",\n    },\n}", nil, nil) or nil
  local p = H.Progress(boars and {} or { [2] = true })
  p:SetLog(boars and { H.Log(1, false), H.Log(2, false) } or { H.Log(1, false) })
  return H.Plan(m, p, { level = 5, pos = { map = 1, x = 29, y = 29 }, scope = { [1] = true } }), m
end

T("DR-4 a quest item that hardly ever drops (Chapter I's pages, 1%) waits for the other quests", function()
  local route, m = rareWorld(0.9, true)
  local w, b = H.StepIndex(route, "work", 1), H.StepIndex(route, "turnin", 2)
  H.ok(b and w and w > b, "the boars first, though the trolls are next to you: " .. H.Describe(m, route))
  H.ok(route.notes[1] and route.notes[1]:find("rare drop", 1, true), "says why it waits: " .. tostring(route.notes[1]))
  H.ok(table.concat(route.steps[w].why, " | "):find("rare drop", 1, true), "and on its step")
  route, m = rareWorld(0.9, false)
  H.eq(H.StepIndex(route, "work", 1), 1, "nothing else left: routed (" .. H.Describe(m, route) .. ")")
  route, m = rareWorld(20, true)
  H.eq(H.StepIndex(route, "work", 1), 1, "an ordinary drop: the nearest first (" .. H.Describe(m, route) .. ")")
  route, m = rareWorld(nil, true)
  H.eq(H.StepIndex(route, "work", 1), 1, "chance not known: as before (" .. H.Describe(m, route) .. ")")
end)
