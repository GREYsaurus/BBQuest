-- The live QuestieDB adapter against the REAL installed QuestieDB addon, loaded offline (tests/questiedb_env.py).
-- QuestieDB is BB Quest's only quest source; BB Quest adds its own maps, travel and timers (BBQuest/Data).
local BBQ = NS.BBQ
local QS = BBQ.QuestieSource
LoadAllData()
local geo = BBQuestQuestData -- BB Quest's own maps, areas, travel and timers
local lib = LibQuestieDB

T("contract check", function()
  H.ok(QS.Check(lib), "QuestieDB " .. tostring(QDB_INFO.version) .. " accepted")
  H.no(QS.Check(nil), "nothing installed")
  H.no((QS.Check({ RequireContract = function() return false, "too new" end })), "contract mismatch refused")
end)

T("QuestieDB by name (GetLibQuestieDB, contract 6); the LibQuestieDB global only for a QuestieDB from before it", function()
  local asked, globalRead = {}, false
  local function global()
    globalRead = true
    return lib
  end
  local function getLib(c, name)
    asked[#asked + 1] = { c, name }
    return lib
  end
  local got, why, checked = QS.Lib(getLib, global, "BBQuest")
  H.ok(got == lib and why == nil and checked, "the library, checked by QuestieDB")
  H.eq(asked[1][1], 6)
  H.eq(asked[1][2], "BBQuest")
  H.no(globalRead, "the global is not read")
  H.ok(QS.Check(got, checked), "accepted without a second contract check")
  local refused = function() return nil, "QuestieDB contract mismatch: ..." end
  got, why = QS.Lib(refused, global, "BBQuest")
  H.eq(got, nil, "refused: no library")
  H.ok(why and why:find("mismatch"), "and why")
  H.no(globalRead, "a refused contract does not fall back to the global")
  -- a QuestieDB from before GetLibQuestieDB: the global, checked against the contract the adapter was written for
  got, why, checked = QS.Lib(nil, global, "BBQuest")
  H.ok(got == lib and not checked and globalRead, "the global")
  local seen
  H.ok(QS.Check({ RequireContract = function(c)
    seen = c
    return true
  end, Quest = lib.Quest, Npc = lib.Npc,
    Object = lib.Object, Item = lib.Item }), "an old QuestieDB accepted")
  H.eq(seen, QS.OLD_CONTRACT, "checked against contract " .. tostring(QS.OLD_CONTRACT))
end)

local live = QS.Build(lib, geo, { version = QDB_INFO.version, commit = QDB_INFO.commit })
local LM = BBQ.Model.New(live, {}, {})

T("live records have BB Quest's layout (Schema.lua)", function()
  local ids = LM:QuestIds()
  H.ok(#ids > 1000, "quest ids listed: " .. #ids)
  local q = LM:Quest(788)
  H.eq(q.name, "Cutting Teeth", "quest 788 name")
  H.eq(q.level, 2, "level")
  H.eq(q.reqLevel, 1, "required level")
  H.ok(q.startNpcs[1] and q.endNpcs[1], "giver and turn-in")
  H.ok(q.objectives.c and #q.objectives.c > 0, "kill objective")
  local n = LM:Npc(q.objectives.c[1])
  H.ok(n and n.spawns and n.spawns[1411] and #n.spawns[1411] > 0, "objective NPC has Durotar spawns (area -> uiMap worked)")
  H.ok(H.contains(LM:QuestIds(), 4641), "4641 listed")
  H.eq(live.stats.errors, nil, "no conversion errors: " .. tostring(live.stats.lastError))
end)

T("Valley of Trials route on live data", function()
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(LM, p, { level = 1, raceId = 2, classId = 1, faction = "Horde", pos = { map = 1411, x = 43.3, y = 68.5 },
    transitions = NS.ZONE_TRANSITIONS, transports = geo.travel.transports, scope = { [1411] = true } })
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

T("time limits come from BB Quest's own table", function()
  local timed
  for id, secs in pairs(geo.timers) do
    local q = LM:Quest(id)
    if q then
      H.eq(q.timeLimit, secs, "time limit of quest " .. id .. " from Data/Timers.lua")
      timed = true
      break
    end
  end
  H.ok(timed, "a timed quest checked")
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
    transitions = NS.ZONE_TRANSITIONS, transports = geo.travel.transports, scope = { [1458] = true } })
  local route = BBQ.Planner.Plan(M, ctx)
  for _, s in ipairs(route.steps) do H.ok(not H.contains(s.quests, 60860), "never a step: " .. BBQ.Planner.StepText(M, s)) end
  local hiddenLive = 0
  for _, id in ipairs(M:QuestIds()) do
    if set[id] then hiddenLive = hiddenLive + 1 end
  end
  H.note(string.format("Questie's list hides %d of %d live QuestieDB quests", hiddenLive, #M:QuestIds()))
end)

T("live: a level-12 tauren in Mulgore is sent to Ghost Howl for the Demon Scarred Cloak (770)", function()
  LoadAddonFile("Data/Hidden.lua")
  local set = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do set[id] = true end
  local M = BBQ.Model.New(live, {}, { hidden = set })
  local ctx = H.Ctx(M, H.Progress({}), { level = 12, raceId = 6, classId = 1, faction = "Horde", pos = { map = 1412, x = 47, y = 58 },
    transitions = NS.ZONE_TRANSITIONS, transports = geo.travel.transports, scope = { [1412] = true } })
  ctx.progress:SetLog({})
  local ev = BBQ.Eligibility.New(ctx):Evaluate()
  H.eq(ev.state[770], "available", "770")
  H.ok(ev.info[770].starter, "starts from an item")
  -- everything else in reach done, so the item quest is the work left
  local done = {}
  for _, id in ipairs(ev.byState.available) do
    if id ~= 770 then done[id] = true end
  end
  for _, id in ipairs(ev.byState.blocked_prereq or {}) do done[id] = true end
  ctx.progress = H.Progress(done)
  ctx.progress:SetLog({})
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
  local n, placed, drops, vendors, containers, rewards = 0, 0, 0, 0, 0, 0
  for _, id in ipairs(M:QuestIds()) do
    local q = M:Quest(id)
    local item = not M:IsHidden(id) and M:StarterItem(q)
    if item then
      n = n + 1
      local old = BBQ.Objectives.ItemSource(M, item, q.level)
      if old.allDroppers <= BBQ.Objectives.WORLD_DROP and #old.points > 0 then drops = drops + 1 end
      local src = BBQ.Objectives.ItemSource(M, item, q.level, true)
      if not BBQ.Objectives.RandomDrop(src) and #src.points > 0 then placed = placed + 1 end
      if #src.vendors > 0 then vendors = vendors + 1 end
      if #src.containers > 0 then containers = containers + 1 end
      if #src.points == 0 and #src.rewards > 0 then rewards = rewards + 1 end
    end
  end
  H.ok(placed >= drops and placed > 0, "vendors and containers add places, never remove them")
  H.note(string.format("%d quests start from an item; a place to get it is known for %d (drops and objects alone: %d; "
    .. "with a vendor: %d; out of another item: %d; only a quest reward, noted: %d)", n, placed, drops, vendors, containers, rewards))
end)

T("creatures to talk to are marked (Questie's talk icon), and the step says talk to", function()
  -- Touring the Grounds (91294): speak to four residents of Bandarion Keep
  local q = LM:Quest(91294)
  H.ok(q and q.objectives.cv, "talk marks on the record")
  local verbs = {}
  for _, o in ipairs(BBQ.Objectives.For(LM, q)) do verbs[#verbs + 1] = tostring(o.verb) end
  H.eq(table.concat(verbs, ","), "talk,talk,talk,talk", "all four residents")
  local step = { kind = "work", quests = { 91294 }, cluster = { tasks = {} } }
  for _, o in ipairs(BBQ.Objectives.For(LM, q)) do step.cluster.tasks[#step.cluster.tasks + 1] = { quest = 91294, obj = o } end
  local t = BBQ.Planner.StepText(LM, step)
  H.ok(t:find("talk to Jorin Croge", 1, true) and not t:find("kill", 1, true), t)
end)

T("kill credit lists each NPC once (The Tarnished: the root NPC is also credited)", function()
  local q = LM:Quest(91317)
  local seen, dup = {}, false
  for _, n in ipairs(q and q.objectives.k or {}) do
    if seen[n] then dup = true end
    seen[n] = true
  end
  H.ok(q and q.objectives.k and not dup, "no repeats in k")
end)
