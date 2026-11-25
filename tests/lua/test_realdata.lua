-- needs: QuestieDB
-- Vertical slice on REAL data (the installed QuestieDB addon, loaded offline, with BB Quest's maps and travel data): a
-- fresh level-1 Orc Warrior in the Valley of Trials (Durotar, uiMap 1411), built the way the game builds it (Forever
-- overrides, the hidden-quest list). Checks properties that must hold for any route; it does NOT prove the data matches
-- WoW Forever.
local BBQ = NS.BBQ
local data = LiveData()
LoadAddonFile("Data/Hidden.lua")
local hidden = {}
for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do hidden[id] = true end
local model = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, { hidden = hidden })
local function clock() return os.clock() end

local ORC, WARRIOR = 2, 1
local START = { map = 1411, x = 43.3, y = 68.5 }

local function plan(o)
  local p = H.Progress(o.done or {})
  p:SetLog(o.log or {})
  local ctx = H.Ctx(model, p, { level = o.level or 1, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = o.pos or START,
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = o.scope, maxSteps = o.maxSteps or 30 })
  local t0 = clock()
  local route = BBQ.Planner.Plan(model, ctx)
  return route, clock() - t0, p
end

T("real data loads and validates", function()
  H.ok(#model:QuestIds() > 1000 and #model:QuestIds() <= data.meta.counts.quests, "quest count " .. #model:QuestIds())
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
  -- every quest the route picks up is either worked on later in the route or has a note saying why not (never dropped
  -- silently). Example from older data: "Wayward Weapons" (97279), whose item had no known source.
  for _, s in ipairs(route.steps) do
    local id = s.quests[1]
    if s.kind == "pickup" and #BBQ.Objectives.For(model, model:Quest(id)) > 0 then
      H.ok(H.StepIndex(route, "work", id) or H.StepIndex(route, "turnin", id) or route.notes[id],
        "quest " .. id .. " picked up, then neither worked on nor noted")
    end
  end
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
  local tr = BBQ.Geo.Travel.New(model, NS.ZONE_TRANSITIONS, data.travel.transports, "Horde")
  local y, label = tr:Cost({ map = 1411, x = 43, y = 68 }, { map = 1413, x = 52, y = 30 }) -- Durotar -> The Barrens
  H.ok(y and y > 0, "Durotar to the Barrens has an estimate"); H.ok(label:find("zone borders"), label)
  local y2, l2 = tr:Cost({ map = 1411, x = 43, y = 68 }, { map = 1429, x = 48, y = 42 }) -- -> Elwynn Forest (other continent)
  H.ok(y2 and l2:find("zeppelin") or y2 == nil, "other continent: by zeppelin or unknown, got " .. tostring(l2))
  H.note("Durotar -> Barrens: " .. math.floor(y) .. " yd (" .. label .. "); Durotar -> Elwynn: " .. tostring(y2 and math.floor(y2)) .. " (" .. tostring(l2) .. ")")
end)

T("the arrow leads zone by zone: out of Durotar, out of the Barrens, then Thunder Bluff", function()
  local tr = BBQ.Geo.Travel.New(model, NS.ZONE_TRANSITIONS, data.travel.transports, "Horde")
  local tb = { map = 1456, x = 60, y = 50 }
  local h1 = tr:NextHop({ map = 1411, x = 43, y = 68 }, tb)
  H.ok(h1 and h1.kind == "border" and h1.to == 1413 and h1.map == 1411, "Durotar: to the Barrens first, got " .. tostring(h1 and h1.to))
  local h2 = tr:NextHop({ map = 1413, x = 52, y = 30 }, tb)
  H.ok(h2 and h2.kind == "border" and h2.to == 1412 and h2.map == 1413, "the Barrens: to Mulgore, got " .. tostring(h2 and h2.to))
  local h3 = tr:NextHop({ map = 1412, x = 48, y = 60 }, tb)
  H.ok(h3 and h3.to == 1456, "Mulgore: up into Thunder Bluff, got " .. tostring(h3 and h3.to))
  H.eq(tr:NextHop(tb, { map = 1456, x = 40, y = 40 }), nil, "same map: no hop")
  H.note(string.format("hops: Durotar %.1f,%.1f; Barrens %.1f,%.1f; Mulgore %.1f,%.1f", h1.x, h1.y, h2.x, h2.y, h3.x, h3.y))
end)

T("a timed quest comes first even from Orgrimmar with the route set to that zone (Need for a Cure, Finding the Antidote)", function()
  local route = plan({ level = 9, pos = { map = 1454, x = 50, y = 50 }, scope = { [1454] = true },
    log = { H.Log(812, false), H.Log(813, false) }, maxSteps = 6 })
  for i = 1, 4 do H.ok(route.steps[i] and route.steps[i].timed == 812, "step " .. i .. " serves the timed quest") end
  local s = route.steps[1]
  H.ok(s and s.timed == 812, "first step serves Need for a Cure: " .. (s and s.key or "none"))
end)

T("errands at the Crossroads: grab its flight point, make its inn your home (hearthstone in Razor Hill)", function()
  LoadAddonFile("Data/Inns.lua")
  local inns = {}
  for _, id in ipairs(NS.INNKEEPERS) do
    local n = model:Npc(id)
    if n and type(n.friendly) == "string" and n.friendly:find("H", 1, true) then
      for map, pts in pairs(n.spawns or {}) do for _, p in ipairs(pts) do inns[#inns + 1] = { id = id, name = n.name, map = map, x = p[1], y = p[2] } end end
    end
  end
  local p = H.Progress({})
  p:SetLog({})
  local function run(known, bind, declined)
    local ctx = H.Ctx(model, p, { level = 12, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = { map = 1413, x = 51.6, y = 30.2 },
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [1413] = true }, maxSteps = 8 })
    ctx.flightNodes, ctx.knownFlights, ctx.inns, ctx.bind, ctx.declined = data.travel.flights, known, inns, bind, declined
    return BBQ.Planner.Plan(model, ctx)
  end
  local razorHill = { map = 1411, x = 51.5, y = 41.6, name = "Razor Hill" }
  local route = run({ [23] = true }, razorHill)
  for i, s in ipairs(route.steps) do H.note(i .. ". " .. BBQ.Planner.StepText(model, s)) end
  local function find(kind) for i, s in ipairs(route.steps) do if s.kind == kind then return i, s end end end
  local fi, fs = find("flight")
  local hi, hs = find("sethearth")
  H.ok(fi and fs.place == "Crossroads" and fi <= 3, "flight point early: " .. tostring(fi))
  H.ok(hi and hs.who == "Innkeeper Boorand Plainswind" and hi <= 4, "the Crossroads inn: " .. tostring(hi) .. " " .. tostring(hs and hs.who))
  H.ok(table.concat(hs.why, "|"):find("set to Razor Hill", 1, true), table.concat(hs.why, "|"))
  -- discovered / already home / skipped: nothing
  route = run({ [23] = true, [25] = true }, { map = 1413, x = 51.9, y = 29.9, name = "The Crossroads" })
  H.ok(not find("flight") and not find("sethearth"), "known flight point, home already here")
  route = run({ [23] = true }, razorHill, { ["flight:25"] = true, ["inn:3934"] = true })
  H.ok(not find("flight") and not find("sethearth"), "skipped on this character")
  route = run(nil, nil)
  -- regression: scoring a turn-in (Sim:FollowUps) dropped quests picked up earlier from the simulated log, so the
  -- route picked "Wharfmaster Dizzywig" (1492) up three times
  local seen = {}
  for _, s in ipairs(route.steps) do H.ok(not seen[s.key], "each step once: " .. s.key); seen[s.key] = true end
  H.ok(not find("flight") and not find("sethearth"), "flight points and home unknown: no errands")
end)

T("pinned errands stay first wherever you are, until done or skipped", function()
  LoadAddonFile("Data/Inns.lua")
  local inns = {}
  for _, id in ipairs(NS.INNKEEPERS) do
    local n = model:Npc(id)
    if n and type(n.friendly) == "string" and n.friendly:find("H", 1, true) then
      for map, pts in pairs(n.spawns or {}) do for _, p in ipairs(pts) do inns[#inns + 1] = { id = id, name = n.name, map = map, x = p[1], y = p[2] } end end
    end
  end
  local p = H.Progress({})
  p:SetLog({})
  local razorHill = { map = 1411, x = 51.5, y = 41.6, name = "Razor Hill" }
  -- far from both (the south of the Barrens), with a timed quest in the log: pinned errands still come first
  local function run(known, pinned, declined)
    local ctx = H.Ctx(model, p, { level = 12, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = { map = 1413, x = 45, y = 70 },
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [1413] = true }, maxSteps = 6 })
    ctx.flightNodes, ctx.knownFlights, ctx.inns, ctx.bind, ctx.declined = data.travel.flights, known, inns, razorHill, declined
    ctx.pinned = pinned
    return BBQ.Planner.Plan(model, ctx)
  end
  local route = run({ [23] = true }, nil)
  H.ok(route.steps[1] and route.steps[1].kind ~= "flight" and route.steps[1].kind ~= "sethearth", "not pinned, far away: not first")
  local pins = { ["flight:25"] = true, ["inn:3934"] = true }
  route = run({ [23] = true }, pins)
  for i, s in ipairs(route.steps) do H.note(i .. ". " .. BBQ.Planner.StepText(model, s)) end
  local first, second = route.steps[1], route.steps[2]
  H.ok(first and second and ((first.key == "flight:25" and second.key == "inn:3934") or (first.key == "inn:3934" and second.key == "flight:25")),
    "both pinned errands first: " .. tostring(first and first.key) .. ", " .. tostring(second and second.key))
  H.ok(table.concat(route.steps[1].why, "|"):find("stays first", 1, true), table.concat(route.steps[1].why, "|"))
  -- done (flight point known) or skipped (the inn): gone
  route = run({ [23] = true, [25] = true }, pins, { ["inn:3934"] = true })
  for _, s in ipairs(route.steps) do H.ok(s.key ~= "flight:25" and s.key ~= "inn:3934", "done or skipped: " .. s.key) end
end)

T("Traditions of the Bluff: buy the four items in Thunder Bluff first, then use the incense at the burner", function()
  local TRAD, HERBS, CEDAR, SINEW, FLINT, INCENSE = 97485, 278079, 278080, 278081, 278083, 278078
  local function run(bags)
    local p = H.Progress({})
    p:SetLog({ H.Log(TRAD, false, { { text = "Incense Burner used: 0/1", finished = false } }) })
    local ctx = H.Ctx(model, p, { level = 24, raceId = 5, classId = 2, faction = "Horde", pos = { map = 1456, x = 53, y = 86 },
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [1456] = true }, maxSteps = 6,
      hasItem = function(id) return bags[id] == true end })
    local route = BBQ.Planner.Plan(model, ctx)
    local texts = {}
    for _, s in ipairs(route.steps) do
      if s.kind == "work" and s.quests[1] == TRAD then texts[#texts + 1] = BBQ.Planner.StepText(model, s) end
    end
    return table.concat(texts, " || ")
  end
  -- nothing bought, standing next to the burner: the four buys, each from its vendor, come before it
  local t = run({})
  H.ok(t:find("buy Bundle of Herbs from Nida", 1, true) and t:find("buy Sinew Thread from Mahu", 1, true), t)
  H.ok(t:find("buy Bundle of Dried Cedar Twigs", 1, true) and t:find("buy Ceremonial Flint and Tinder", 1, true), t)
  local first = t:match("^(.-) || ") or t
  H.ok(not first:find("Incense Burner", 1, true) and t:find("use Prepared Incense at Incense Burner", 1, true),
    "the burner waits until all four are bought: " .. t)
  -- three bought: only the fourth is left to buy
  t = run({ [HERBS] = true, [CEDAR] = true, [SINEW] = true })
  first = t:match("^(.-) || ") or t
  H.ok(first:find("buy Ceremonial Flint and Tinder", 1, true) and not t:find("Bundle of Herbs", 1, true)
    and not first:find("Incense Burner", 1, true), t)
  -- all four bought, or combined into Prepared Incense: to the burner with it
  for _, bags in ipairs({ { [HERBS] = true, [CEDAR] = true, [SINEW] = true, [FLINT] = true }, { [INCENSE] = true } }) do
    t = run(bags)
    H.ok(t:find("use Prepared Incense at Incense Burner", 1, true) and not t:find("buy", 1, true), t)
  end
end)
