-- The live QuestieDB adapter against the REAL installed QuestieDB addon, loaded offline (tests/questiedb_env.py).
-- Compares it with the packaged data (QuestieDB 1.0.10 via Questwarden). Differences are expected (newer QuestieDB,
-- its NPC/object/item corrections); the test checks the adapter reads correctly and reports the differences.
local BBQ = NS.BBQ
local QS = BBQ.QuestieSource
LoadAllData()
local packaged = BBQuestQuestData
local lib = LibQuestieDB

T("contract check", function()
  H.ok(QS.Check(lib), "QuestieDB " .. tostring(QDB_INFO.version) .. " accepted")
  H.no(QS.Check(nil), "nothing installed")
  H.no((QS.Check({ RequireContract = function() return false, "too new" end })), "contract mismatch refused")
end)

local live = QS.Build(lib, packaged, { version = QDB_INFO.version, commit = QDB_INFO.commit })
local LM = BBQ.Model.New(live, {}, {})

T("live records have the packaged layout", function()
  local ids = LM:QuestIds()
  H.ok(#ids > 1000, "quest ids listed: " .. #ids)
  local q = LM:Quest(788)
  H.eq(q.name, "Cutting Teeth", "quest 788 name")
  H.eq(q.level, 2, "level"); H.eq(q.reqLevel, 1, "required level")
  H.ok(q.startNpcs[1] and q.endNpcs[1], "giver and turn-in")
  H.ok(q.objectives.c and #q.objectives.c > 0, "kill objective")
  local n = LM:Npc(q.objectives.c[1])
  H.ok(n and n.spawns and n.spawns[1411] and #n.spawns[1411] > 0, "objective NPC has Durotar spawns (area -> uiMap worked)")
  H.ok(H.contains(LM:QuestIds(), 4641), "4641 listed")
  H.eq(live.stats.errors, nil, "no conversion errors: " .. tostring(live.stats.lastError))
end)

T("live vs packaged: same quests agree on the essentials", function()
  local PM = BBQ.Model.New(packaged, {}, {})
  local liveSet, onlyLive, onlyPack, diffs, same = {}, 0, 0, {}, 0
  for _, id in ipairs(LM:QuestIds()) do liveSet[id] = true end
  for _, id in ipairs(PM:QuestIds()) do if not liveSet[id] then onlyPack = onlyPack + 1 end end
  local packSet = {}
  for _, id in ipairs(PM:QuestIds()) do packSet[id] = true end
  local checked = 0
  for _, id in ipairs(LM:QuestIds()) do
    if not packSet[id] then onlyLive = onlyLive + 1
    else
      local a, b = LM:Quest(id), PM:Quest(id)
      checked = checked + 1
      local fields = {}
      for _, f in ipairs({ "name", "level", "reqLevel", "races", "classes" }) do
        if a[f] ~= b[f] then fields[#fields + 1] = f end
      end
      if #(a.startNpcs or {}) ~= #(b.startNpcs or {}) then fields[#fields + 1] = "startNpcs" end
      if #(a.preAll or {}) ~= #(b.preAll or {}) or #(a.preAny or {}) ~= #(b.preAny or {}) then fields[#fields + 1] = "prerequisites" end
      if #fields > 0 then for _, f in ipairs(fields) do diffs[f] = (diffs[f] or 0) + 1 end else same = same + 1 end
    end
  end
  local parts = {}
  for f, n in pairs(diffs) do parts[#parts + 1] = f .. " " .. n end
  table.sort(parts)
  H.note(string.format("QuestieDB %s live: %d quests (%d only live, %d only in the packaged copy); of %d shared, %d identical on name/level/restrictions/givers/prerequisites; differing: %s",
    tostring(QDB_INFO.version), #LM:QuestIds(), onlyLive, onlyPack, checked, same, #parts > 0 and table.concat(parts, ", ") or "none"))
  H.ok(checked > 1000 and same / checked > 0.8, "most shared quests agree (" .. same .. "/" .. checked .. ")")
end)

T("Valley of Trials route on live data", function()
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(LM, p, { level = 1, raceId = 2, classId = 1, faction = "Horde", pos = { map = 1411, x = 43.3, y = 68.5 },
    transitions = NS.ZONE_TRANSITIONS, transports = packaged.travel.transports, scope = { [1411] = true } })
  local t0 = os.clock()
  local route = BBQ.Planner.Plan(LM, ctx)
  local secs = os.clock() - t0
  H.ok(#route.steps > 0, "a route exists")
  H.eq(route.steps[1].loc.map, 1411, "starts in Durotar")
  local lines = {}
  for i = 1, math.min(8, #route.steps) do lines[#lines + 1] = i .. ". " .. BBQ.Planner.StepText(LM, route.steps[i]) end
  H.note("live route:\n         " .. table.concat(lines, "\n         "))
  H.note(string.format("live first plan incl. lazy conversion of %d quests: %.0f ms offline (CBOR decoding runs in Python here; in-game cost unmeasured)", live.stats.converted, secs * 1000))
end)

T("QuestieDB alone: no packaged quest records needed", function()
  -- the default setup: BB Quest's own geometry (Data/) and QuestieDB, without the BBQuest_QuestData addon
  local geo = { maps = packaged.maps, areas = packaged.areas, travel = packaged.travel, timers = packaged.timers }
  local d = QS.Build(lib, geo, { version = QDB_INFO.version })
  local M = BBQ.Model.New(d, {}, {})
  H.eq(#M:QuestIds(), #LM:QuestIds(), "same quest list as with the packaged copy loaded")
  local timed
  for id, secs in pairs(packaged.timers) do
    local q = M:Quest(id)
    if q then H.eq(q.timeLimit, secs, "time limit of quest " .. id .. " from Data/Timers.lua"); timed = true; break end
  end
  H.ok(timed, "a timed quest checked")
  local p = H.Progress({})
  p:SetLog({})
  local route = BBQ.Planner.Plan(M, H.Ctx(M, p, { level = 1, raceId = 2, classId = 1, faction = "Horde",
    pos = { map = 1411, x = 43.3, y = 68.5 }, transitions = NS.ZONE_TRANSITIONS, transports = geo.travel.transports,
    scope = { [1411] = true } }))
  H.eq(route.steps[1] and route.steps[1].loc.map, 1411, "route starts in Durotar")
end)

T("live: the promotion quest 60860 is not offered to a level-10 undead in Undercity", function()
  LoadAddonFile("Data/Hidden.lua")
  local set = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do set[id] = true end
  local M = BBQ.Model.New(live, {}, { hidden = set, hiddenSource = NS.HIDDEN_QUESTS.source })
  H.ok(M:Quest(60860), "QuestieDB has the record")
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(M, p, { level = 10, raceId = 5, classId = 2, faction = "Horde", pos = { map = 1458, x = 67.9, y = 38.3 },
    transitions = NS.ZONE_TRANSITIONS, transports = packaged.travel.transports, scope = { [1458] = true } })
  local route = BBQ.Planner.Plan(M, ctx)
  for _, s in ipairs(route.steps) do H.ok(not H.contains(s.quests, 60860), "never a step: " .. BBQ.Planner.StepText(M, s)) end
  local hiddenLive = 0
  for _, id in ipairs(M:QuestIds()) do if set[id] then hiddenLive = hiddenLive + 1 end end
  H.note(string.format("Questie's list hides %d of %d live QuestieDB quests", hiddenLive, #M:QuestIds()))
end)

T("live: a level-12 tauren in Mulgore is sent to Ghost Howl for the Demon Scarred Cloak (770)", function()
  LoadAddonFile("Data/Hidden.lua")
  local set = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do set[id] = true end
  local M = BBQ.Model.New(live, {}, { hidden = set })
  local ctx = H.Ctx(M, H.Progress({}), { level = 12, raceId = 6, classId = 1, faction = "Horde", pos = { map = 1412, x = 47, y = 58 },
    transitions = NS.ZONE_TRANSITIONS, transports = packaged.travel.transports, scope = { [1412] = true } })
  ctx.progress:SetLog({})
  local ev = BBQ.Eligibility.New(ctx):Evaluate()
  H.eq(ev.state[770], "available", "770")
  H.ok(ev.info[770].starter, "starts from an item")
  -- everything else in reach done, so the item quest is the work left
  local done = {}
  for _, id in ipairs(ev.byState.available) do if id ~= 770 then done[id] = true end end
  for _, id in ipairs(ev.byState.blocked_prereq or {}) do done[id] = true end
  ctx.progress = H.Progress(done); ctx.progress:SetLog({})
  local route = BBQ.Planner.Plan(M, ctx)
  local i = H.StepIndex(route, "getitem", 770)
  H.eq(i, 1, H.Describe(M, route))
  local s = route.steps[i]
  H.eq(s.loc.map, 1412, "in Mulgore")
  local text = BBQ.Planner.StepText(M, s)
  H.ok(text:find("kill Ghost Howl", 1, true), text)
  H.ok(table.concat(s.why, " | "):find("Ghost Howl (rare)", 1, true), "marked rare")
  H.ok(H.StepIndex(route, "turnin", 770), "then the turn-in")
end)

T("live: how many item-started quests can be routed", function()
  LoadAddonFile("Data/Hidden.lua")
  local set = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do set[id] = true end
  local M = BBQ.Model.New(live, {}, { hidden = set })
  local n, placed = 0, 0
  for _, id in ipairs(M:QuestIds()) do
    local q = M:Quest(id)
    local item = not M:IsHidden(id) and M:StarterItem(q)
    if item then
      n = n + 1
      local src = BBQ.Objectives.ItemSource(M, item, q.level)
      if src.allDroppers <= BBQ.Objectives.WORLD_DROP and #src.points > 0 then placed = placed + 1 end
    end
  end
  H.ok(placed > 0, "some are placeable")
  H.note(string.format("%d quests start from an item; the place to get the item is known for %d", n, placed))
end)
