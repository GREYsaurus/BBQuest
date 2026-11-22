-- Vertical slice on the REAL packaged data (BBQuest_QuestData, QuestieDB Forever via Questwarden): a fresh level-1 Orc
-- Warrior in the Valley of Trials (Durotar, uiMap 1411). Checks properties that must hold for any route; it does NOT
-- prove the data matches WoW Forever.
local BBQ = FLT.BBQ
for _, f in ipairs({ "Meta.lua", "Maps.lua", "Quests.lua", "Npcs.lua", "Objects.lua", "Items.lua", "Travel.lua" }) do LoadDataFile(f) end
local data = BBQuestQuestData
LoadAddonFile("Data/ZoneTransitions.lua") -- the host's zone crossings (OneForAll Map Landmarks, from Carbonite)
local model = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, {})
local function clock() return os.clock() end

local ORC, WARRIOR = 2, 1
local START = { map = 1411, x = 43.3, y = 68.5 }

local function plan(o)
  local p = H.Progress(o.done or {})
  p:SetLog(o.log or {})
  local ctx = H.Ctx(model, p, { level = o.level or 1, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = o.pos or START,
    transitions = FLT.ZONE_TRANSITIONS, transports = data.travel.transports, scope = o.scope, maxSteps = o.maxSteps or 30 })
  local t0 = clock()
  local route = BBQ.Planner.Plan(model, ctx)
  return route, clock() - t0, p
end

T("real data loads and validates", function()
  H.eq(#model:QuestIds(), data.meta.counts.quests, "quest count")
  local problems = model:Validate()
  local cycles = 0
  for _, s in ipairs(problems) do if s:find("cycle") then cycles = cycles + 1 end end
  H.eq(cycles, 0, "prerequisite cycles")
  H.note(string.format("real data: %d quests, %d validation notes (dangling prerequisite references)", #model:QuestIds(), #problems))
end)

T("level-1 orc in the Valley of Trials: sensible first route", function()
  local route, secs, p = plan({ scope = { [1411] = true } })
  H.ok(#route.steps > 0, "a route exists")
  H.eq(route.steps[1].kind, "pickup", "first step is a pickup")
  H.eq(route.steps[1].loc.map, 1411, "in Durotar")
  local eval = route.actual
  -- Forever-only "Wayward Weapons" (97279): its item has no known source in the data -> said, not hidden
  if H.StepIndex(route, "pickup", 97279) then H.ok(route.notes[97279] and route.notes[97279]:find("unknown"), "unplaceable quest noted: " .. tostring(route.notes[97279])) end
  -- properties over the whole route
  local turnedIn, inLog = {}, {}
  for i, s in ipairs(route.steps) do
    local id = s.quests[1]
    for _, q in ipairs(s.quests) do
      H.ok(eval.state[q] ~= "ineligible", "ineligible quest " .. q .. " at step " .. i)
    end
    if s.kind == "pickup" then
      local q = model:Quest(id)
      for _, pre in ipairs(q.preAll or {}) do H.ok(turnedIn[pre] or eval.state[pre] == "completed", "step " .. i .. ": quest " .. id .. " before its prerequisite " .. pre) end
      inLog[id] = true
    elseif s.kind == "work" then
      for _, q in ipairs(s.quests) do H.ok(inLog[q] or p:InLog(q), "step " .. i .. ": work on quest " .. q .. " not picked up") end
    else
      H.ok(inLog[id] or p:InLog(id), "step " .. i .. ": turn-in of quest " .. id .. " not picked up")
      turnedIn[id] = true
    end
  end
  local lines = {}
  for i = 1, math.min(12, #route.steps) do lines[#lines + 1] = i .. ". " .. BBQ.Planner.StepText(model, route.steps[i]) end
  H.note("Valley of Trials route (first 12 of " .. #route.steps .. "):\n         " .. table.concat(lines, "\n         "))
  H.note(string.format("planning time (offline Lua 5.1, 30 steps, evaluation included): %.0f ms", secs * 1000))
  H.note(string.format("states for this character: available %d, blocked by prerequisite %d, blocked by level %d, ineligible %d, excluded %d",
    eval.counts.available or 0, eval.counts.blocked_prereq or 0, eval.counts.blocked_level or 0, eval.counts.ineligible or 0, eval.counts.excluded or 0))
end)

T("zone summary of Durotar has explicit totals", function()
  local p = H.Progress({})
  local eval = BBQ.Eligibility.New(H.Ctx(model, p, { level = 1, raceId = ORC, classId = WARRIOR, faction = "Horde" })):Evaluate()
  local t = BBQ.Summary.Count(model, eval, BBQ.Summary.ZoneIds(model, 1411))
  H.ok(t.countable > 0 and t.countable <= t.quests, "countable within the zone's quests")
  H.eq(t.done, 0, "nothing done yet")
  H.note(string.format("Durotar for a new orc warrior: %d quests homed there, %d countable, %d not counted, %d excluded", t.quests, t.countable, t.notCounted, t.excluded))
end)

T("travel across zones uses known borders, never raw coordinates", function()
  local tr = BBQ.Geo.Travel.New(model, FLT.ZONE_TRANSITIONS, data.travel.transports, "Horde")
  local y, label = tr:Cost({ map = 1411, x = 43, y = 68 }, { map = 1413, x = 52, y = 30 }) -- Durotar -> The Barrens
  H.ok(y and y > 0, "Durotar to the Barrens has an estimate"); H.ok(label:find("zone borders"), label)
  local y2, l2 = tr:Cost({ map = 1411, x = 43, y = 68 }, { map = 1429, x = 48, y = 42 }) -- -> Elwynn Forest (other continent)
  H.ok(y2 and l2:find("zeppelin") or y2 == nil, "other continent: by zeppelin or unknown, got " .. tostring(l2))
  H.note("Durotar -> Barrens: " .. math.floor(y) .. " yd (" .. label .. "); Durotar -> Elwynn: " .. tostring(y2 and math.floor(y2)) .. " (" .. tostring(l2) .. ")")
end)
