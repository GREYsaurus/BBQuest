-- needs: QuestieDB
-- real data from the installed QuestieDB with my maps and travel: a fresh level-1 Orc Warrior in the Valley of Trials
-- (Durotar, uiMap 1411), built the way the game does it. checks things that must hold for any route, doesn't prove the data
-- matches Forever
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
  for _, s in ipairs(problems) do
    if s:find("cycle") then cycles = cycles + 1 end
  end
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
  H.ok(y and y > 0, "Durotar to the Barrens has an estimate")
  H.ok(label:find("zone borders"), label)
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
      for map, pts in pairs(n.spawns or {}) do
        for _, p in ipairs(pts) do inns[#inns + 1] = { id = id, name = n.name, map = map, x = p[1], y = p[2] } end
      end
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
  local function find(kind)
    for i, s in ipairs(route.steps) do
      if s.kind == kind then return i, s end
    end
  end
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
  for _, s in ipairs(route.steps) do
    H.ok(not seen[s.key], "each step once: " .. s.key)
    seen[s.key] = true
  end
  H.ok(not find("flight") and not find("sethearth"), "flight points and home unknown: no errands")
end)

T("pinned errands stay first wherever you are, until done or skipped", function()
  LoadAddonFile("Data/Inns.lua")
  local inns = {}
  for _, id in ipairs(NS.INNKEEPERS) do
    local n = model:Npc(id)
    if n and type(n.friendly) == "string" and n.friendly:find("H", 1, true) then
      for map, pts in pairs(n.spawns or {}) do
        for _, p in ipairs(pts) do inns[#inns + 1] = { id = id, name = n.name, map = map, x = p[1], y = p[2] } end
      end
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

T("Warsong Supplies (6571): Pixel's saw blades are routed only while you carry a Deadly Blunderbuss to trade", function()
  local p = H.Progress({})
  p:SetLog({ H.Log(6571, false, { { text = "Warsong Saw Blades: 0/1" }, { text = "Warsong Axe Shipment: 0/1" },
    { text = "Warsong Oil: 0/1" }, { text = "Logging Rope: 0/1" } }) })
  local function pixel(has)
    local r = H.Plan(model, p, { pos = { map = 1440, x = 73.7, y = 61.4 }, level = 31, maxSteps = 300, scope = { [1440] = true },
      hasItem = function(id) return has and id == 4369 end })
    for _, s in ipairs(r.steps) do
      if s.kind == "work" then
        for _, t in ipairs(s.cluster.tasks) do
          if t.obj.id == 16742 then return BBQ.Planner.StepText(model, s), r end
        end
      end
    end
    return nil, r
  end
  local t, r = pixel(false)
  H.eq(t, nil, "no blunderbuss: no trip")
  H.ok(tostring(r.notes[6571]):find("Deadly Blunderbuss", 1, true), tostring(r.notes[6571]))
  t = pixel(true)
  H.ok(t and t:find("get Warsong Saw Blades from Pixel (hand in Deadly Blunderbuss)", 1, true), tostring(t))
end)

T("Dwarven Digging (746): its work step says to smash the picks at the forge", function()
  local p = H.Progress({})
  p:SetLog({ H.Log(746, false, { { text = "Broken Tools: 0/5" } }) })
  local r = H.Plan(model, p, { pos = { map = 1412, x = 33.5, y = 53.5 }, level = 10, maxSteps = 300, scope = { [1412] = true } })
  local tip
  for _, s in ipairs(r.steps) do
    if s.kind == "work" and H.contains(s.quests, 746) then
      tip = table.concat(s.tips or {}, " ")
      break
    end
  end
  H.ok(tip and tip:find("Use the Prospector's Picks at the forge", 1, true), tostring(tip))
end)

T("library books: the Alliance brings them to Garion Wendell in Stormwind, the Horde to Owen Thadd in Undercity", function()
  local q = model:Quest(78124) -- Nar'thalas Almanac
  local function who(faction)
    model.faction = faction
    local s, e = model:StartPoints(q)[1], model:EndPoints(q)[1]
    return s and s.who, e and e.who, s and model:MapName(s.map), #model:StartPoints(q)
  end
  local s, e, map, n = who("Alliance")
  H.eq(s, "Garion Wendell")
  H.eq(e, "Garion Wendell")
  H.eq(map, "Stormwind City")
  H.eq(n, 1, "only the Alliance librarian")
  s, e, map, n = who("Horde")
  H.eq(s, "Owen Thadd")
  H.eq(e, "Owen Thadd")
  H.eq(map, "Undercity")
  H.eq(n, 1)
  -- Friend of the Library too, offered while you carry a book
  model.faction = "Alliance"
  H.eq(model:StartPoints(model:Quest(78150))[1].who, "Garion Wendell")
  H.ok(model:BooksFor(model:Quest(78150))[209843], "the almanac counts for it")
  model.faction = nil
end)

T("library book with no listed drop (A Ludite's Guide, 79953): got from the Book in the Swamp of Sorrows first", function()
  local q = model:Quest(79953)
  local found, item = model:FoundAt(q)
  H.ok(found and found[423901], "a found quest at the Book")
  H.eq(item, 215824)
  H.ok(model:BooksFor(model:Quest(79536))[215824], "counts for Greater Friend of the Library")
  model.faction = "Horde"
  local uc = model:StartPoints(q)[1].map
  local r = H.Plan(model, H.Progress({}), { level = 33, pos = { map = uc, x = 77, y = 34.8 }, scope = { [uc] = true }, maxSteps = 300 })
  H.no(H.StepIndex(r, "pickup", 79953), "not at Owen Thadd without the book: " .. H.Describe(model, r))
  local fp = model:FoundPoints(q)[1]
  r = H.Plan(model, H.Progress({}), { level = 33, pos = { map = fp.map, x = fp.x, y = fp.y }, scope = { [fp.map] = true } })
  H.eq(r.steps[1].kind, "getitem", "at the book: get it (" .. H.Describe(model, r) .. ")")
  model.faction = nil
end)

T("Undead Potatoes (84395): a level 36 is not sent to Western Plaguelands for the book; a level 52 is", function()
  H.eq(model:ZoneLevel(1422), 55, "Western Plaguelands is for about level 55")
  H.eq(model:ZoneLevel(1458), nil, "a capital has no zone level")
  local q = model:Quest(84395)
  H.ok(model:FoundAt(q), "a library book")
  model.faction = "Horde"
  local scope = { [1420] = true, [1421] = true, [1422] = true, [1458] = true }
  local pos = { map = 1420, x = 82.0, y = 69.4 }
  local r = H.Plan(model, H.Progress({}), { level = 36, pos = pos, scope = scope, maxSteps = 300 })
  H.no(H.StepIndex(r, "getitem", 84395), "not at level 36: " .. H.Describe(model, r))
  H.ok(r.notes[84395] and r.notes[84395]:find("picked up while you do quests there", 1, true), tostring(r.notes[84395]))
  -- standing in Western Plaguelands at level 36: still too high
  r = H.Plan(model, H.Progress({}), { level = 36, pos = { map = 1422, x = 43, y = 84 }, scope = scope, maxSteps = 300 })
  H.no(H.StepIndex(r, "getitem", 84395), "not at level 36 even there: " .. H.Describe(model, r))
  H.ok(r.notes[84395] and r.notes[84395]:find("a zone for about level 55: routed from level 50", 1, true), tostring(r.notes[84395]))
  r = H.Plan(model, H.Progress({}), { level = 52, pos = { map = 1422, x = 38.2, y = 54.6 }, scope = scope, maxSteps = 300 })
  H.ok(H.StepIndex(r, "getitem", 84395), "at level 52: " .. H.Describe(model, r))
  model.faction = nil
end)

T("a library book in the other faction's capital (Antonidas' autobiography, Ironforge) waits until nothing else is left", function()
  local q = model:Quest(79091)
  local fp = model:FoundPoints(q)[1]
  H.eq(fp.map, 1455, "the book lies in Ironforge")
  model.faction = "Horde"
  -- Ironforge and Tirisfal in scope: Tirisfal's quests come first, the book is held back
  local r = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1455, x = fp.x, y = fp.y }, scope = { [1455] = true, [1420] = true }, maxSteps = 300 })
  local i = H.StepIndex(r, "getitem", 79091)
  H.ok(i == nil or i == #r.steps, "only once nothing else is left: step " .. tostring(i) .. " of " .. #r.steps)
  H.ok(i == nil or i > 1, "not the first step while there is other work")
  -- Ironforge alone: nothing else there, so the book is the step
  r = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1455, x = fp.x, y = fp.y }, scope = { [1455] = true }, maxSteps = 300 })
  H.ok(H.StepIndex(r, "getitem", 79091), "when nothing else is left: " .. H.Describe(model, r))
  model.faction = "Alliance"
  r = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1455, x = fp.x, y = fp.y }, scope = { [1455] = true, [1426] = true }, maxSteps = 300 })
  H.ok(H.StepIndex(r, "getitem", 79091), "the Alliance gets it in its own capital: " .. H.Describe(model, r))
  model.faction = nil
end)

T("books in the other faction's towns: Sentinel Hill and Thelsamar for the Horde, the Sepulcher for the Alliance; shared towns are neither", function()
  local function town(id, faction, map)
    for _, p in ipairs(model:FoundPoints(model:Quest(id))) do
      if p.map == map then return model:EnemyTown(p, faction) end
    end
  end
  H.eq(town(79093, "Horde", 1436), "Sentinel Hill", "Rumi of Gnomeregan in the Westfall inn")
  H.eq(town(79093, "Horde", 1432), "Thelsamar")
  H.eq(town(79093, "Alliance", 1436), nil, "the Alliance's own town")
  H.eq(town(79096, "Alliance", 1421), "The Sepulcher")
  H.eq(town(84398, "Horde", 1423), nil, "Light's Hope Chapel is shared")
  H.eq(town(84399, "Alliance", 1452), nil, "Everlook is shared")
  H.eq(town(79094, "Alliance", 1454), "Orgrimmar")
end)

T("library books by zone: only in the zone you are in, whatever the route's area", function()
  model.faction = "Horde"
  -- in Tirisfal with the whole world in scope: the Tirisfal book, not the two in Silverpine
  local r = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1420, x = 60, y = 52 }, maxSteps = 400 })
  H.ok(H.StepIndex(r, "getitem", 79095), "the Apothecary's Primer in Tirisfal: " .. H.Describe(model, r))
  -- a Silverpine book only in Silverpine: never a trip from Tirisfal for it
  for i, st in ipairs(r.steps) do
    if st.kind == "getitem" and (H.contains(st.quests, 78127) or H.contains(st.quests, 79096)) then
      H.eq(r.steps[i - 1] and r.steps[i - 1].loc and r.steps[i - 1].loc.map, 1421, "the step before is in Silverpine")
    end
  end
  -- only while questing near it: the step before a book (or where you start) is within 150
  -- yards of it; else nothing else is left in its zone, so the next step that is no book is in another zone
  local function nearOrLast(r, START)
  for i, st in ipairs(r.steps) do
    if st.kind == "getitem" and st.found and not st.enemyCity then
      local prev = i == 1 and START or r.steps[i - 1].loc
      local d = prev and prev.map == st.loc.map and BBQ.Geo.Straight(model, prev, st.loc)
      local zoneDone = true
      for j = i + 1, #r.steps do
        local n = r.steps[j]
        if not (n.kind == "getitem" and n.found) then
          zoneDone = not (n.loc and n.loc.map == st.loc.map)
          break
        end
      end
      H.ok((d and d <= 150) or zoneDone, string.format("book step %d is %s yards from the step before, and the zone has more: %s",
        i, tostring(d and math.floor(d)), H.Describe(model, r)))
    end
  end
  end
  nearOrLast(r, { map = 1420, x = 60, y = 52 })
  -- from Deathknell, across the zone from the book
  local r2 = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1420, x = 31, y = 64 }, maxSteps = 400 })
  H.ok(H.StepIndex(r2, "getitem", 79095), "the Primer is still picked up: " .. H.Describe(model, r2))
  nearOrLast(r2, { map = 1420, x = 31, y = 64 })
  -- in Silverpine with only Tirisfal in scope: the book where you stand is still picked up
  r = H.Plan(model, H.Progress({}), { level = 20, pos = { map = 1421, x = 63.5, y = 63.2 }, scope = { [1420] = true }, maxSteps = 50 })
  H.ok(H.StepIndex(r, "getitem", 78127), "the Dalaran Digest where you stand: " .. H.Describe(model, r))
  model.faction = nil
end)

T("five library books carried (bags or bank): the route takes them to the librarian first, wherever you are", function()
  model.faction = "Horde"
  local items = {}
  for _, id in ipairs({ 78127, 79095, 79096, 78143, 78145 }) do
    local _, it = model:FoundAt(model:Quest(id))
    items[#items + 1] = it
  end
  local function carrying(n)
    local set = {}
    for i = 1, n do set[items[i]] = true end
    return function(id) return set[id] == true end
  end
  local pos, scope = { map = 1413, x = 51.5, y = 30.4 }, { [1413] = true }
  local r = H.Plan(model, H.Progress({}), { level = 25, pos = pos, scope = scope, hasItem = carrying(5), maxSteps = 20 })
  local first = r.steps[1]
  H.ok(first and first.kind == "pickup" and first.loc.map == 1458, "first: hand in at the librarian in Undercity: " .. H.Describe(model, r))
  local handed = 0
  for i = 1, 5 do
    local st = r.steps[i]
    if st and st.kind == "pickup" and st.loc.map == 1458 then handed = handed + 1 end
  end
  H.eq(handed, 5, "all five in one visit: " .. H.Describe(model, r))
  r = H.Plan(model, H.Progress({}), { level = 25, pos = pos, scope = scope, hasItem = carrying(4), maxSteps = 60 })
  for _, st in ipairs(r.steps) do H.no(st.kind == "pickup" and st.loc and st.loc.map == 1458, "four books: no trip to Undercity: " .. H.Describe(model, r)) end
  model.faction = nil
end)

T("Valuable Vantages (98095): place the Apothecary Vials at the three marked spots, not kill Credit", function()
  local objs = BBQ.Objectives.For(model, model:Quest(98095))
  H.eq(#objs, 3)
  for _, o in ipairs(objs) do
    H.eq(o.verb, "use")
    H.ok(o.marker, "a marker")
    H.eq(o.useItem, 279395)
    H.eq(o.useName, "Apothecary Vials")
  end
  local p = H.Progress({})
  p:SetLog({ H.Log(98095, false) })
  local r = H.Plan(model, p, { level = 34, pos = { map = 1424, x = 74.1, y = 73.3 }, scope = { [1424] = true }, maxSteps = 300 })
  local i = H.StepIndex(r, "work", 98095)
  H.ok(i, "a work step: " .. H.Describe(model, r))
  local labels = {}
  for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do labels[#labels + 1] = t.label end
  local s = table.concat(labels, "; ")
  H.ok(s:find("use Apothecary Vials at the marked spot", 1, true) and not s:find("Credit"), s)
  -- the log names the peaks, not "Credit": each marker is the line at its position (seen in game: Western, Northern,
  -- Southern; the southern vial placed at 74.3, 72.9)
  p = H.Progress({})
  p:SetLog({ H.Log(98095, false, { { text = "Western vial placed: 0/1", finished = false },
    { text = "Northern vial placed: 0/1", finished = false }, { text = "Southern vial placed: 1/1", finished = true } }) })
  r = H.Plan(model, p, { level = 34, pos = { map = 1424, x = 74.3, y = 72.9 }, scope = { [1424] = true }, maxSteps = 300 })
  i = H.StepIndex(r, "work", 98095)
  H.ok(i, "the northern vial is still routed: " .. H.Describe(model, r))
  local north = false
  for _, t in ipairs(r.steps[i].cluster.tasks) do
    H.no(t.quest == 98095 and t.obj.idx == 3, "the southern one is done")
    if t.quest == 98095 and t.obj.idx == 2 then
      north = true
      H.eq(t.have, 0)
      H.eq(t.need, 1)
    end
  end
  H.ok(north, "the northern one, 0/1")
  local said = {}
  for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do said[#said + 1] = t.label end
  H.ok(table.concat(said, "; "):find("use Apothecary Vials (Northern vial placed)", 1, true), table.concat(said, "; "))
  -- the others with such markers and an item
  H.eq(BBQ.Objectives.For(model, model:Quest(98067))[1].useName, model:Item(279378).name, "Eyes of the Sentinels")
  H.eq(BBQ.Objectives.For(model, model:Quest(92753))[1].verb, "use", "Destruction in Deadmines")
end)

T("Discipline (99134): use the Executor's Motivator on Deathguards, one line, not a kill line for each of 23", function()
  -- the step said Kill for every Deathguard, but the quest is to use the item on five of them. Kill credit from any
  -- of 23 friendly Deathguards for one log line, "Deathguards motivated: 0/5"
  local q = model:Quest(99134)
  local objs = BBQ.Objectives.For(model, q)
  H.eq(#objs, 1, "one objective")
  local o = objs[1]
  H.eq(o.verb, "use")
  H.ok(o.marker, "the log's line")
  H.eq(o.useItem, q.sourceItem)
  H.ok(o.targets["npc:1496"] and o.targets["npc:275103"], "any of the Deathguards")
  H.ok(#o.points >= 23, "everywhere they stand: " .. #o.points)
  local p = H.Progress({})
  p:SetLog({ H.Log(99134, false, { { text = "Deathguards motivated: 0/5", finished = false } }) })
  local r = H.Plan(model, p, { level = 14, pos = { map = 1420, x = 57.8, y = 51.2 }, scope = { [1420] = true }, maxSteps = 300 })
  local i = H.StepIndex(r, "work", 99134)
  H.ok(i, "a work step: " .. H.Describe(model, r))
  local said = {}
  for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do said[#said + 1] = t.label end
  local s = table.concat(said, "; ")
  H.ok(s:find("use Executor's Motivator (Deathguards motivated)", 1, true), s)
  H.no(s:find("kill Deathguard", 1, true), s)
  -- Lazy Peons (5441) stays as it was: one creature, the Blackjack used on it
  local lp = BBQ.Objectives.For(model, model:Quest(5441))
  H.eq(#lp, 1)
  H.eq(lp[1].verb, "use")
  H.no(lp[1].marker)
end)

T("Crystal in the Mountains (635) starts from the Pendant of Myzrael, a rare drop held back", function()
  H.ok(model:RareStarter(model:StarterItem(model:Quest(635))), "its item is a rare starter")
end)

T("library books, Alliance route: a human carrying the almanac in Stormwind hands it to Garion Wendell", function()
  model.faction = "Alliance"
  local sw = model:StartPoints(model:Quest(78124))[1].map
  local r = H.Plan(model, H.Progress({}), { faction = "Alliance", raceId = 1, level = 20, pos = { map = sw, x = 49, y = 86 },
    scope = { [sw] = true }, maxSteps = 300, hasItem = function(id) return id == 209843 end })
  local i = H.StepIndex(r, "pickup", 78124)
  H.ok(i, "the almanac is accepted: " .. H.Describe(model, r))
  H.ok(BBQ.Planner.StepText(model, r.steps[i]):find("Garion Wendell", 1, true), BBQ.Planner.StepText(model, r.steps[i]))
  H.ok(H.StepIndex(r, "turnin", 78124), "and handed in")
  H.ok(H.StepIndex(r, "pickup", 78150), "Friend of the Library, while you carry a book")
  model.faction = nil
end)

T("Strahnbrad Mystery (95534): the Singed Note is farmed in Strahnbrad, not at the lone wizard by Sofera's Naze", function()
  local r = H.Plan(model, H.Progress({}), { level = 35, pos = { map = 1416, x = 58.4, y = 70.5 }, scope = { [1416] = true },
    maxSteps = 300 })
  local i = H.StepIndex(r, "getitem", 95534)
  H.ok(i, "routed: " .. H.Describe(model, r))
  local loc = r.steps[i].loc
  H.eq(loc.map, 1416)
  H.ok(loc.y > 38 and loc.y < 48 and loc.x > 58 and loc.x < 65, string.format("Strahnbrad: %.1f, %.1f", loc.x, loc.y))
end)

T("Strahnbrad Mystery (95534): its work step says to use dynamite or an AoE fire spell", function()
  local p = H.Progress({})
  p:SetLog({ H.Log(95534, false) })
  local r = H.Plan(model, p, { level = 35, pos = { map = 1416, x = 61.0, y = 58.8 }, scope = { [1416] = true }, maxSteps = 300 })
  local tip
  for _, s in ipairs(r.steps) do
    if s.kind == "work" and H.contains(s.quests, 95534) then
      tip = table.concat(s.tips or {}, " ")
      break
    end
  end
  H.ok(tip and tip:find("Use dynamite or an AoE fire spell", 1, true), tostring(tip) .. " / " .. H.Describe(model, r))
end)

T("Ignore on a quest in your log (Strahnbrad Mystery, 95534): no longer worked or turned in", function()
  local p = H.Progress({})
  p:SetLog({ H.Log(95534, false) })
  local o = { level = 35, pos = { map = 1416, x = 61.0, y = 58.8 }, scope = { [1416] = true }, maxSteps = 300 }
  local r = H.Plan(model, p, o)
  H.ok(H.StepIndex(r, "work", 95534), "worked while not ignored")
  o.ignored = { [95534] = true }
  r = H.Plan(model, p, o)
  H.no(H.StepIndex(r, "work", 95534), "ignored: " .. H.Describe(model, r))
  p:SetLog({ H.Log(95534, true) })
  H.no(H.StepIndex(H.Plan(model, p, o), "turnin", 95534), "nor turned in once complete")
end)

T("Among the Faithful (92528): hide behind the Wardrobe, not kill it", function()
  local o = BBQ.Objectives.For(model, model:Quest(92528))[1]
  H.eq(o.verbText, "hide behind")
  local p = H.Progress({})
  p:SetLog({ H.Log(92528, false) })
  local r = H.Plan(model, p, { level = 8, pos = { map = 2521, x = 48, y = 53 }, scope = { [2521] = true }, maxSteps = 300 })
  local i = H.StepIndex(r, "work", 92528)
  H.ok(i, "routed: " .. H.Describe(model, r))
  local said = {}
  for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do said[#said + 1] = t.label end
  H.ok(table.concat(said, "; "):find("hide behind Wardrobe", 1, true), table.concat(said, "; "))
  H.eq(BBQ.Objectives.For(model, model:Quest(93926))[1].verbText, "talk to or inspect", "The Western Watch: Peacekeeper Vaaniel")
  local tithe = {}
  for _, o in ipairs(BBQ.Objectives.For(model, model:Quest(92679))) do tithe[o.name] = o.verbText end
  H.eq(tithe["Aamelia Windfield"], "talk to", "Blood Tithe")
  H.eq(tithe["Alvarion Windfield"], "listen to")
  local healed, other = 0, {}
  for _, o in ipairs(BBQ.Objectives.For(model, model:Quest(94489))) do
    if o.verbText == "heal" then
      healed = healed + 1
    else
      other[#other + 1] = o.name .. ":" .. tostring(o.verb)
    end
  end
  H.eq(healed, 7, "The Wounds of Betrayal: seven druids to heal")
  H.eq(table.concat(other, ","), "Jorel Windsinger:talk", "and Jorel to find")
end)

T("A Last Request: log lines worded differently ('Collect and read the note', 'Raani's Favorite Feather') still count", function()
  local id
  for _, qid in ipairs(model:QuestIds()) do
    if model:Quest(qid).name == "A Last Request" and model:Quest(qid).level == 8 then id = qid end
  end
  H.ok(id, "the quest")
  local p = H.Progress({})
  p:SetLog({ H.Log(id, false, { { text = "Collect and read the note: 1/1", finished = true },
    { text = "Skypriest Aanders slain: 0/1", finished = false }, { text = "Raani's Favorite Feather: 1/1", finished = true },
    { text = "Shadowsong Family Signet: 1/1", finished = true } }) })
  local left = {}
  for _, o in ipairs(BBQ.Objectives.For(model, model:Quest(id))) do
    if BBQ.Objectives.Done(p, id, o) ~= true then left[#left + 1] = o.name end
  end
  H.eq(table.concat(left, ", "), "Skypriest Aanders", "only the kill is left")
end)

T("quest text wording: talk to, inspect, free, use on; kill quests stay kill", function()
  local function verbs(qid)
    local out = {}
    for _, o in ipairs(BBQ.Objectives.For(model, model:Quest(qid))) do out[o.name or o.useName] = o.verbText or o.verb end
    return out
  end
  H.eq(verbs(93065)["Valennia Stormfist"], "talk to", "Prepare for Battle")
  H.eq(verbs(97017)["Gray Ram"], "inspect", "Your First Riding Ram: a three-letter name")
  H.eq(verbs(97045)["Brown Horse"], "inspect", "Your First Horse: 'horses'")
  H.eq(verbs(96996)["Stormy Galestrider"], "inspect", "'striders' is the end of Galestrider")
  H.eq(verbs(503)["Gol'dir"], "free", "Gol'dir")
  H.eq(verbs(91770)["Fraxinus"], "use it on", "Bark Bite: apply the poultice")
  H.eq(verbs(1560)["Torta"], "bring Tooga to", "Tooga's Quest")
  -- Kodo Roundup: the Kombobulator on any of three kodos, one log line ("Kodos Rounded up: 0/5"): one objective
  H.eq(verbs(5561)["Kodo Kombobulator"], "use", "Kodo Roundup")
  H.eq(#BBQ.Objectives.For(model, model:Quest(5561)), 1, "one line, not one per kodo")
  -- a hostile target the text says to find and destroy is still a kill
  local kills, n = 0, 0
  for _, qid in ipairs(model:QuestIds()) do
    for _, o in ipairs(BBQ.Objectives.For(model, model:Quest(qid))) do
      if o.kind == "kill" then
        n = n + 1
        if not o.verbText then kills = kills + 1 end
      end
    end
  end
  H.ok(n - kills < 250, "only a few hundred non-kill wordings out of " .. n .. ", got " .. (n - kills))
end)

T("Confront Lorthuna (92646) and The Grand Skyseer (92700) are for every Horde race, not only Tauren", function()
  local done = {}
  for _, id in ipairs({ 92579, 92640, 92699, 92700, 92701, 92860, 92871, 92880, 92881, 93065, 93320 }) do done[id] = true end
  local eval = BBQ.Eligibility.New(H.Ctx(model, H.Progress(done), { level = 35, raceId = 5, classId = 2, faction = "Horde" })):Evaluate()
  H.ok(eval.state[92646] ~= "ineligible", "Confront Lorthuna for an Undead: " .. tostring(eval.state[92646]))
  H.eq(eval.state[93835], "ineligible", "its Alliance twin is not")
  local fresh = BBQ.Eligibility.New(H.Ctx(model, H.Progress({}), { level = 35, raceId = 5, classId = 2, faction = "Horde" })):Evaluate()
  H.ok(fresh.state[92700] ~= "ineligible", "The Grand Skyseer for an Undead: " .. tostring(fresh.state[92700]))
end)

T("Confront Lorthuna (92646): its place to reach says to take the portal and join Elaadrin and Ayessa, not 'explore Confront Lorthuna'", function()
  local function said(lines)
    local p = H.Progress({})
    p:SetLog({ H.Log(92646, false, lines) })
    local r = H.Plan(model, p, { level = 35, pos = { map = 2521, x = 65, y = 50 }, scope = { [2521] = true }, maxSteps = 300 })
    local i = H.StepIndex(r, "work", 92646)
    H.ok(i, "routed: " .. H.Describe(model, r))
    local out = {}
    for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do out[#out + 1] = t.label end
    return table.concat(out, "; ")
  end
  local words = "take the portal up to the Rohashi Spires, then join Elaadrin and Ayessa"
  H.eq(said({ { text = "Confront Lorthuna: 0/1", finished = false } }), words, "hand-kept words (Model.EXPLORE_WORDS)")
  H.eq(said({}), words, "no line read yet")
  -- without them: the start of the quest's objective text
  local saved = BBQ.Model.EXPLORE_WORDS[92646]
  BBQ.Model.EXPLORE_WORDS[92646] = nil
  H.eq(said({ { text = "Confront Lorthuna: 0/1", finished = false } }), "Take the portal to the Rohashi Spires overhead",
    "the log names it after the quest too (in game): the quest's text")
  H.eq(said({ { text = "Portal taken: 0/1", finished = false } }), "Portal taken", "a log line of its own")
  BBQ.Model.EXPLORE_WORDS[92646] = saved
end)

-- Items to get first that take several (Model.SOURCE_COUNTS, offline scan 2026-11-30): one is not enough to combine,
-- and one used a piece at a time (Model.SOURCE_EACH) counts only what the quest still lacks.
local function sourceSteps(qid, lines, bag, o)
  local p = H.Progress({})
  p:SetLog({ H.Log(qid, false, lines) })
  local r = H.Plan(model, p, { level = o.level, faction = "Horde", raceId = o.race or 5, classId = 2, pos = o.pos,
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [o.pos.map] = true }, maxSteps = 200,
    hasItem = function(id) return (bag[id] or 0) > 0 end, itemCount = function(id) return bag[id] or 0 end })
  local texts = {}
  for _, s in ipairs(r.steps) do
    if s.kind == "work" and H.contains(s.quests, qid) then
      for _, e in ipairs(BBQ.Planner.WorkTargets(s, model)) do texts[#texts + 1] = e.label .. " " .. BBQ.Planner.CountText(e.counts) end
    end
  end
  return table.concat(texts, " || ")
end

T("To Kill With Purpose (6022): one Living Rot of seven is not ground yet", function()
  local o = { level = 58, pos = { map = 1423, x = 54, y = 60 } }
  local lines = { { text = "Coagulated Rot: 0/1", finished = false } }
  local t = sourceSteps(6022, lines, { [15447] = 1 }, o)
  local a, b = t:find("collect Living Rot 1/7", 1, true), t:find("combine Living Rot", 1, true)
  H.ok(a and (not b or a < b), "one: " .. t)
  t = sourceSteps(6022, lines, { [15447] = 7 }, o)
  H.ok(t:find("combine Living Rot into Coagulated Rot", 1, true) and not t:find("collect Living Rot", 1, true), "seven: " .. t)
end)

T("Dwarven Digging (746): picks still to get are the Broken Tools still to make", function()
  local o = { level = 10, race = 6, pos = { map = 1412, x = 47, y = 58 } }
  local PICK = 4702
  local t = sourceSteps(746, { { text = "Broken Tools: 0/5", finished = false } }, { [PICK] = 1 }, o)
  H.ok(t:find("Prospector's Pick 1/5", 1, true), "none made: " .. t)
  t = sourceSteps(746, { { text = "Broken Tools: 2/5", finished = false } }, { [PICK] = 1 }, o)
  H.ok(t:find("Prospector's Pick 1/3", 1, true), "two made: " .. t)
  t = sourceSteps(746, { { text = "Broken Tools: 2/5", finished = false } }, { [PICK] = 3 }, o)
  H.ok(not t:find("Prospector's Pick", 1, true), "enough picks: " .. t)
end)

T("Morrowgrain Research (3786): three Morrowgrain of ten in your bags is not done", function()
  local o = { level = 52, race = 6, pos = { map = 1449, x = 50, y = 50 } }
  local SOIL, SEEDS, GRAIN = 11018, 11022, 11040
  local t = sourceSteps(3786, { { text = "Morrowgrain: 3/10", finished = false } }, { [GRAIN] = 3, [SEEDS] = 1 }, o)
  H.ok(t:find("collect Un'Goro Soil 0/2", 1, true), "three of ten: " .. t)
  t = sourceSteps(3786, { { text = "Morrowgrain: 3/10", finished = false } }, { [GRAIN] = 3, [SEEDS] = 1, [SOIL] = 2 }, o)
  H.ok(t:find("into Morrowgrain 3/10", 1, true) and not t:find("collect Un'Goro Soil", 1, true), "soil held: " .. t)
  t = sourceSteps(3786, { { text = "Morrowgrain: 10/10", finished = true } }, { [GRAIN] = 10 }, o)
  H.ok(not t:find("Un'Goro Soil", 1, true) and not t:find("into Morrowgrain", 1, true), "all ten: " .. t)
end)

T("Samophlange Manual (3924): one page of five does not take the pages off the step; five do", function()
  local COVER, PAGE = 11147, 11148
  local function run(bag)
    local p = H.Progress({})
    p:SetLog({ H.Log(3924, false, { { text = "Samophlange Manual: 0/1", finished = false } }) })
    local r = H.Plan(model, p, { level = 36, faction = "Horde", raceId = 5, classId = 2, pos = { map = 1413, x = 61.1, y = 4.0 },
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [1413] = true }, maxSteps = 200,
      hasItem = function(id) return (bag[id] or 0) > 0 end, itemCount = function(id) return bag[id] or 0 end })
    local texts = {}
    for _, s in ipairs(r.steps) do
      if s.kind == "work" and H.contains(s.quests, 3924) then
        for _, e in ipairs(BBQ.Planner.WorkTargets(s, model)) do texts[#texts + 1] = e.label .. " " .. BBQ.Planner.CountText(e.counts) end
      end
    end
    if #texts == 0 then
      for i, s in ipairs(r.steps) do texts[#texts + 1] = BBQ.Planner.StepText(model, s) end
    end
    return table.concat(texts, " || ")
  end
  local t = run({ [PAGE] = 1 })
  H.ok(t:find("Samophlange Manual Page 1/5", 1, true) and t:find("Samophlange Manual Cover 0/1", 1, true), t)
  t = run({ [PAGE] = 5 })
  H.ok(not t:find("collect Samophlange Manual Page", 1, true) and t:find("Samophlange Manual Cover 0/1", 1, true), t)
  t = run({ [PAGE] = 5, [COVER] = 1 })
  H.ok(not t:find("collect Samophlange", 1, true), "all held: " .. t)
  -- all held, not combined yet: a step to combine them where you stand (the route used to move on)
  H.ok(t:find("combine Samophlange Manual Page and Samophlange Manual Cover into Samophlange Manual 0/1", 1, true), t)
  -- a page still to find: it comes first, the combine step after it
  t = run({ [PAGE] = 4, [COVER] = 1 })
  local a, b = t:find("collect Samophlange Manual Page 4/5", 1, true), t:find("combine", 1, true)
  H.ok(a and b and a < b, "four pages: " .. t)
  -- combined: nothing left but the turn-in
  t = run({ [11149] = 1 })
  H.ok(not t:find("combine", 1, true) and not t:find("collect Samophlange", 1, true), "combined: " .. t)
end)

-- Books only mode
local function bookQuest(id)
  local q = model:Quest(id)
  return q and (model:FoundAt(q) or BBQ.Model.NEEDS_A_BOOK[id]) and true or false
end

T("books only mode: nothing but books, the nearest next, anywhere; the other faction's towns last", function()
  model.faction = "Horde"
  local pos = { map = 1420, x = 60, y = 52 }
  local r = H.Plan(model, H.Progress({}), { level = 36, pos = pos, booksOnly = true, maxSteps = 60 })
  H.ok(#r.steps > 5, "a route: " .. H.Describe(model, r))
  local enemySeen = false
  for i, st in ipairs(r.steps) do
    if st.kind ~= "flight" and st.kind ~= "sethearth" then
      for _, id in ipairs(st.quests) do H.ok(bookQuest(id), "step " .. i .. " is a book: " .. BBQ.Planner.StepText(model, st)) end
    end
    if st.kind == "getitem" then
      if st.enemyCity then
        enemySeen = true
      else
        H.no(enemySeen, "a book in the other faction's town before step " .. i .. ": " .. H.Describe(model, r))
      end
    end
  end
  -- the first book is the nearest one: no other book this character can get is nearer
  local first = r.steps[1]
  H.eq(first.kind, "getitem", "first: get a book: " .. H.Describe(model, r))
  local travel = H.Ctx(model, H.Progress({}), {}).travel
  for _, b in ipairs(model:QuestIds()) do
    local q = model:Quest(b)
    if b ~= first.quests[1] and model:FoundAt(q) then
      for _, p in ipairs(model:FoundPoints(q)) do
        local c = travel:Cost(pos, p)
        if c and c < first.yards - 1 and not model:EnemyTown(p, "Horde") and r.notes[b] == nil then
          -- only books this character can do count; one it cannot is not in the route at all
          local listed = H.StepIndex(r, "getitem", b)
          H.no(listed, string.format("%s (%d yards) is nearer than the first step (%d yards)", q.name, c, first.yards))
        end
      end
    end
  end
  model.faction = nil
end)

T("books only mode: to the librarian at the chosen count (10 to 15), not at 5", function()
  model.faction = "Horde"
  local pos = { map = 1420, x = 60, y = 52 }
  local r = H.Plan(model, H.Progress({}), { level = 36, pos = pos, booksOnly = true, maxSteps = 60 })
  local items = {}
  for _, st in ipairs(r.steps) do
    if st.kind == "getitem" and not st.enemyCity then items[#items + 1] = st.item end
  end
  H.ok(#items >= 12, "enough books for the test: " .. #items)
  local function carrying(n)
    local set = {}
    for i = 1, n do set[items[i]] = true end
    return function(id) return set[id] == true end
  end
  local far = { map = 1413, x = 51.5, y = 30.4 } -- the Barrens: Undercity is far
  r = H.Plan(model, H.Progress({}), { level = 36, pos = far, booksOnly = true, bookRunAt = 12, hasItem = carrying(12), maxSteps = 30 })
  H.ok(r.steps[1].kind == "pickup" and r.steps[1].loc.map == 1458, "12 of 12: to Undercity first: " .. H.Describe(model, r))
  local handed = 0
  for _, st in ipairs(r.steps) do
    if st.kind == "getitem" then break end
    if st.kind == "pickup" and st.loc.map == 1458 and model:FoundAt(model:Quest(st.quests[1])) then handed = handed + 1 end
  end
  H.eq(handed, 12, "all twelve in one visit, before the next book: " .. H.Describe(model, r))
  -- 11 of 12: one more book first, then the run
  r = H.Plan(model, H.Progress({}), { level = 36, pos = far, booksOnly = true, bookRunAt = 12, hasItem = carrying(11), maxSteps = 30 })
  H.eq(r.steps[1].kind, "getitem", "11 of 12: a book first: " .. H.Describe(model, r))
  H.ok(r.steps[2] and r.steps[2].kind == "pickup" and r.steps[2].loc.map == 1458, "then the run: " .. H.Describe(model, r))
  -- 5 carried: no run (the normal route would go at 5)
  r = H.Plan(model, H.Progress({}), { level = 36, pos = far, booksOnly = true, bookRunAt = 10, hasItem = carrying(5), maxSteps = 4 })
  for _, st in ipairs(r.steps) do H.no(st.kind == "pickup" and st.loc.map == 1458, "five books: no run yet: " .. H.Describe(model, r)) end
  -- in Undercity with a few books: handed in there
  r = H.Plan(model, H.Progress({}), { level = 36, pos = { map = 1458, x = 77, y = 75 }, booksOnly = true, hasItem = carrying(3), maxSteps = 6 })
  H.ok(r.steps[1].kind == "pickup" and r.steps[1].loc.map == 1458, "in Undercity: handed in: " .. H.Describe(model, r))
  model.faction = nil
end)

T("books only mode: a book in a zone far above you is routed, with a warning", function()
  model.faction = "Horde"
  local r = H.Plan(model, H.Progress({}), { level = 36, pos = { map = 1422, x = 43, y = 84 }, booksOnly = true, maxSteps = 10 })
  local i = H.StepIndex(r, "getitem", 84395)
  H.ok(i, "Undead Potatoes in Western Plaguelands at level 36: " .. H.Describe(model, r))
  local st = r.steps[i]
  H.eq(st.highZone and st.highZone.level, 55, "warned: a zone for about level 55")
  local said = false
  for _, w in ipairs(st.why) do
    if w:find("a zone for about level 55", 1, true) then said = true end
  end
  H.ok(said, "the reason says so")
  -- without books only mode it still waits (unchanged)
  r = H.Plan(model, H.Progress({}), { level = 36, pos = { map = 1422, x = 43, y = 84 }, scope = { [1422] = true }, maxSteps = 300 })
  H.no(H.StepIndex(r, "getitem", 84395), "normal route: not at 36")
  model.faction = nil
end)

T("Camping quests (WoW Forever's sort -666) are ordinary quests, not a world event that goes first", function()
  -- a level 4 Dwarf Hunter in Coldridge Valley was sent 1,500 yards to The Great Outdoors
  -- (96608, "a world event's quest: done first") away from the quests in their log
  local camping = {}
  for _, id in ipairs({ 96608, 95998, 96627, 97979 }) do
    camping[id] = true
    local q = model:Quest(id)
    if q then H.eq(model:Special(q), nil, (q.name or id) .. " (" .. id .. ") is an ordinary quest") end
  end
  model.faction = "Alliance"
  local include = { event = true, seasonal = true, dungeon = true, group = true, reputation = true }
  local r = H.Plan(model, H.Progress({}), { level = 4, raceId = 3, classId = 3, faction = "Alliance", include = include,
    pos = { map = 1426, x = 22.0, y = 80.2 }, maxSteps = 30 })
  -- (a holiday running on the day of the test puts its own quests first, rightly)
  for _, st in ipairs(r.steps) do
    if camping[(st.quests or {})[1]] then
      for _, w in ipairs(st.why or {}) do H.no(w:find("world event", 1, true), "not a world event step: " .. w) end
    end
  end
  H.ok(r.steps[1] and not (r.steps[1].kind == "pickup" and r.steps[1].quests and r.steps[1].quests[1] == 96608),
    "The Great Outdoors is not first: " .. H.Describe(model, r))
  model.faction = nil
end)

T("The Adventurer is turned in to Eric Brighthammer before The Great Outdoors is picked up from him", function()
  -- a level 5 Dwarf Hunter with The Adventurer (96628) ready: the route picked up The Great Outdoors (96608) from
  -- the same NPC first
  model.faction = "Alliance"
  local done = { [282] = true }
  local p = H.Progress(done)
  p:SetLog({ H.Log(96628, true, {}) })
  local r = H.Plan(model, p, { level = 5, raceId = 3, classId = 3, faction = "Alliance",
    pos = { map = 1426, x = 48.8, y = 49.1 }, scope = { [1426] = true }, maxSteps = 30 })
  local t, k = H.StepIndex(r, "turnin", 96628), H.StepIndex(r, "pickup", 96608)
  H.ok(t, "the turn-in is routed: " .. H.Describe(model, r))
  H.ok(not k or t < k, "turn in (" .. tostring(t) .. ") before the pick-up (" .. tostring(k) .. "): " .. H.Describe(model, r))
  model.faction = nil
end)

T("Camping 101: Cooking says to learn Cooking from Gremlock Pilsnor, unless you know it", function()
  -- the step said only "talk to Gremlock Pilsnor 1/1"; the quest needs Cooking learned
  model.faction = "Alliance"
  local q = model:Quest(96629)
  H.ok(q and q.name == "Camping 101: Cooking", "96629 is Camping 101: Cooking")
  local function tipsFor(skills)
    local p = H.Progress({ [282] = true })
    p:SetLog({ H.Log(96629, false, { { text = "Talk to Gremlock Pilsnor: 0/1", finished = false } }) })
    local ctx = H.Ctx(model, p, { level = 6, raceId = 3, classId = 3, faction = "Alliance",
      pos = { map = 1426, x = 49.6, y = 48.5 }, scope = { [1426] = true }, maxSteps = 30 })
    ctx.skills = skills
    local r = BBQ.Planner.Plan(model, ctx)
    local i = H.StepIndex(r, "work", 96629)
    H.ok(i, "the quest is worked: " .. H.Describe(model, r))
    return table.concat(r.steps[i].tips or {}, " | ")
  end
  local t = tipsFor({ [393] = 32 })
  H.ok(t:find("Learn Cooking from Gremlock Pilsnor to finish this quest.", 1, true), "without Cooking: " .. t)
  t = tipsFor({ [393] = 32, [185] = 1 })
  H.no(t:find("Learn Cooking", 1, true), "with Cooking: no tip: " .. t)
  model.faction = nil
end)

T("Brakk's Camping 101: Cooking and Skinning are routed for a skinner once Brakk offers them", function()
  -- a level 11 Orc Hunter (Skinning 59) in Durotar: Brakk offered Camping 101: Cooking (96655) and Camping 101:
  -- Skinning (97908), the route never did. Skinning: a profession quest, and profession quests are off. Cooking: it
  -- needs The Great Outdoors, which the game did not report as done.
  model.faction = "Horde"
  local COOK, SKIN = 96655, 97908
  local brakk = model:Quest(COOK).startNpcs[1]
  H.eq(model:Quest(SKIN).startNpcs[1], brakk, "both from Brakk")
  local done = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    if q.level and q.level > 0 and q.level <= 9 and q.sort ~= -666 then done[id] = true end
  end
  local function run(offered, skills)
    local p = H.Progress(done)
    p:SetLog({ H.Log(837, false, {}) })
    -- Brakk no longer offers The Great Outdoors (96604, done; never flagged): noted with its other versions
    p:ObserveNotOffered(96604, brakk)
    for other in pairs(model:ExclusiveOf(96604)) do p:ObserveNotOffered(other, brakk, 96604) end
    if offered then
      p:ObserveAvailable(COOK, brakk)
      p:ObserveAvailable(SKIN, brakk)
    end
    local ctx = H.Ctx(model, p, { level = 11, raceId = ORC, classId = 3, faction = "Horde",
      pos = { map = 1411, x = 52.0, y = 47.2 }, scope = { [1411] = true }, maxSteps = 40 })
    ctx.skills = skills
    return BBQ.Planner.Plan(model, ctx), ctx
  end
  local r = run(true, { [393] = 59, [165] = 1 })
  H.ok(H.StepIndex(r, "pickup", COOK), "Cooking picked up: " .. H.Describe(model, r))
  H.ok(H.StepIndex(r, "pickup", SKIN), "Skinning picked up: " .. H.Describe(model, r))
  -- before Brakk offered them: The Great Outdoors looks closed, so they did too
  r = run(false, { [393] = 59 })
  H.no(H.StepIndex(r, "pickup", COOK), "not offered yet: Cooking looks closed")
  -- no Skinning: Camping 101: Skinning is still a profession quest for someone else
  r = run(true, { [165] = 1 })
  H.no(H.StepIndex(r, "pickup", SKIN), "not a skinner: not routed")
  H.ok(H.StepIndex(r, "pickup", COOK), "Cooking still is")
  model.faction = nil
end)

T("As Above, So Below and The One That Got Away: offered to an Orc by their givers, so taken whatever the race mask", function()
  -- a level 15 Orc Hunter in Tirisfal: Hilda the Breaker and Ephram Barbaro offered them, the data's race mask
  -- leaves Orcs out, auto accept left them
  model.faction = "Horde"
  for _, id in ipairs({ 99152, 99153 }) do
    local q = model:Quest(id)
    local function state(offered)
      local p = H.Progress({})
      if offered then p:ObserveAvailable(id, q.startNpcs[1]) end
      return BBQ.Eligibility.New(H.Ctx(model, p, { level = 15, raceId = ORC, classId = 3, faction = "Horde" })):Classify(id)
    end
    -- not open before the giver offers it: the older data's race mask left Orcs out ("ineligible"); QuestieDB as
    -- installed on 2026-12-06 has Orcs in it and a prerequisite instead ("blocked_prereq")
    local before = state(false)
    H.ok(before == "ineligible" or before == "blocked_prereq", q.name .. ": not open by the data alone, got " .. tostring(before))
    H.eq(state(true), "available", q.name .. ": offered to this Orc")
  end
  -- a quest with a version for each race under one name (Camping 101: Cooking): the offer by its title is this
  -- race's version, so the others stay closed
  local COOK = 96655
  local p = H.Progress({})
  for _, id in ipairs(model:QuestsNamed(model:Quest(COOK).name)) do p:ObserveAvailable(id, 1) end
  local ev = BBQ.Eligibility.New(H.Ctx(model, p, { level = 11, raceId = ORC, classId = 3, faction = "Horde" }))
  local others = 0
  for _, id in ipairs(model:QuestsNamed(model:Quest(COOK).name)) do
    local mask = model:Quest(id).races or 0
    if id ~= COOK and mask ~= 0 and not BBQ.Util.HasBit(mask, BBQ.Eligibility.RaceBit(ORC)) then
      local st = ev:Classify(id)
      H.ok(st ~= "available", id .. " another race's version: " .. tostring(st))
      others = others + 1
    end
  end
  H.ok(others > 0, "other races' versions checked")
  model.faction = nil
end)

T("Marla's Last Wish (6395): with Samuel's Remains, the route goes to Marla's Grave to bury them", function()
  -- with the remains in the bags, the route never went back to the grave. The log's one line, "Samuel's Remains
  -- Buried: 0/1", names the item to get first, so the grave looked like no objective of the game's
  local id = 6395
  local function plan(text, done, holding)
    local p = H.Progress({})
    p:SetLog({ H.Log(id, false, { { text = text, finished = done } }) })
    return H.Plan(model, p, { level = 15, raceId = ORC, classId = 3, faction = "Horde", pos = { map = 1420, x = 55, y = 50 },
      scope = { [1420] = true }, maxSteps = 60, hasItem = function(i) return holding and i == 16333 end,
      itemCount = function(i) return (holding and i == 16333) and 1 or 0 end })
  end
  local r = plan("Samuel's Remains Buried: 0/1", false, true)
  local i = H.StepIndex(r, "work", id)
  H.ok(i, "the grave is routed: " .. H.Describe(model, r))
  local said = {}
  for _, t in ipairs(BBQ.Planner.WorkTargets(r.steps[i], model)) do said[#said + 1] = t.label end
  local s = table.concat(said, "; ")
  H.ok(s:find("use Samuel's Remains at Marla's Grave", 1, true), s)
  H.no(s:find("collect Samuel's Remains", 1, true), "the remains are held: " .. s)
  -- buried: nothing left but the turn-in
  r = plan("Samuel's Remains Buried: 1/1", true, false)
  H.no(H.StepIndex(r, "work", id), "buried: no work step")
end)

T("Hidden Enemies: the Lieutenant's Insignia is farmed at Skull Rock, not at the six Burning Blade on Thunder Ridge", function()
  -- a level 11 Orc Hunter at Durotar 41.4, 24.9 was sent to 42.3, 26.7 (six Burning Blade
  -- spawns) for a 20% drop; Skull Rock (about 53, 9) has some thirty
  model.faction = "Horde"
  local p = H.Progress({})
  p:SetLog({ H.Log(5726, false, { { text = "Lieutenant's Insignia: 0/1", finished = false } }) })
  local ctx = H.Ctx(model, p, { level = 11, raceId = ORC, classId = 3, faction = "Horde",
    pos = { map = 1411, x = 41.4, y = 24.9 }, scope = { [1411] = true }, maxSteps = 60 })
  ctx.focus = { [5726] = true }
  local r = BBQ.Planner.Plan(model, ctx)
  local i = H.StepIndex(r, "work", 5726)
  H.ok(i, "worked: " .. H.Describe(model, r))
  local loc = r.steps[i].loc
  H.ok(loc.map == 1411 and loc.x > 50 and loc.y < 13, string.format("at Skull Rock, not %.1f, %.1f", loc.x, loc.y))
  model.faction = nil
end)

T("Threat from Below: Orgnil offering the first one by title does not open its follow-up of the same name", function()
  -- 99051 in the log (Naga Spinefin 0/9): the route said to pick up 99052 from Orgnil Soulscar, "Orgnil Soulscar
  -- offered it": noted when Orgnil's window listed "Threat from Below" (99051)
  model.faction = "Horde"
  local orgnil = model:Quest(99052).startNpcs[1]
  local ids = model:OfferedNamed("Threat from Below", orgnil)
  H.deepEq(ids, { 99051 }, "only the first: the follow-up needs a quest of the same name")
  -- a stale note (from before the fix) does not count while what it needs is in the log
  local p = H.Progress({ [99049] = true })
  p:SetLog({ H.Log(99051, false, { { text = "Naga Spinefin: 0/9", finished = false } }) })
  p:ObserveAvailable(99052, orgnil)
  local ctx = H.Ctx(model, p, { level = 11, raceId = ORC, classId = 3, faction = "Horde",
    pos = { map = 1411, x = 52.2, y = 43.2 }, scope = { [1411] = true } })
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  H.eq(eval.state[99052], "blocked_prereq", "waits for 99051, in the log")
  model.faction = nil
end)

T("drop camps are worked out once per objective and fast: Identifying the Brood's 384 spawns", function()
  -- stutters in 0.9.5: each route update built its objectives anew and compared every spawn with
  -- every other one, up to 76 ms in one frame
  local O = BBQ.Objectives
  local function obj()
    for _, o in ipairs(O.For(model, model:Quest(1169))) do
      if o.kind == "item" and #o.points > 300 then return o end
    end
  end
  local a = obj()
  H.ok(a, "an item objective with hundreds of spawns")
  local t0 = os.clock()
  local first = O.CampPoints(model, a)
  local ms = (os.clock() - t0) * 1000
  H.ok(#first > 0 and #first <= #a.points, "camps found")
  H.ok(ms < 25, string.format("first time fast: %.1f ms", ms))
  local b = obj()
  H.ok(b.points ~= a.points, "a new route update has its own spawn list")
  H.ok(O.CampPoints(model, b) == first, "worked out once: the next route update reuses it")
end)

T("Kharanos turn-ins come before the 950-yard trip to turn in Evershine", function()
  -- a level 7 Dwarf Hunter south of Kharanos with Evershine (318), The Grizzled Den (313),
  -- Flintfire's Shipment (98321) and Secure the Mountain (98323) ready: the route went 950 yards to Rejold Barleybrew
  -- first (two givers side by side there), past the turn-ins in Kharanos, whose givers stand 50-150 yards apart
  model.faction = "Alliance"
  local done = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    if q.level and q.level > 0 and q.level <= 5 then done[id] = true end
  end
  for _, id in ipairs({ 282, 96628, 96608, 96629, 317 }) do done[id] = true end
  local p = H.Progress(done)
  p:SetLog({ H.Log(313, true, {}), H.Log(318, true, {}), H.Log(98321, true, {}), H.Log(98323, true, {}),
             H.Log(384, false, { { text = "Crag Boar Rib: 6/6", finished = true }, { text = "Rhapsody Malt: 0/1", finished = false } }),
             H.Log(5541, false, { { text = "Rumbleshot's Ammo: 0/1", finished = false } }),
             H.Log(97277, false, { { text = "Gozwin's Mechanic's Log: 0/1", finished = false },
                                   { text = "Snow Leopard Prowler slain: 0/1", finished = false } }) })
  local r = H.Plan(model, p, { level = 7, raceId = 3, classId = 3, faction = "Alliance",
    pos = { map = 1426, x = 45.3, y = 64.1 }, scope = { [1426] = true }, maxSteps = 12 })
  local ever = H.StepIndex(r, "turnin", 318)
  for _, id in ipairs({ 98321, 98323 }) do
    local i = H.StepIndex(r, "turnin", id)
    H.ok(i and (not ever or i < ever), (model:Quest(id).name) .. " (" .. tostring(i) .. ") before Evershine ("
      .. tostring(ever) .. "): " .. H.Describe(model, r))
  end
  -- the route before the change started with Evershine: it is not kept (a much farther trip)
  r = H.Plan(model, p, { level = 7, raceId = 3, classId = 3, faction = "Alliance",
    pos = { map = 1426, x = 45.3, y = 64.1 }, scope = { [1426] = true }, maxSteps = 12, prev = { keys = { "turnin:318" } } })
  H.ok(r.steps[1].key ~= "turnin:318", "the old first step, 950 yards off, is not kept: " .. H.Describe(model, r))
  model.faction = nil
end)

T("The Way of the Hunter (92482) is for hunters: its class mask also has Paladin, its quest category says Hunter", function()
  -- a level 36 undead paladin was sent to Zephras Isle for it. QuestieDB's mask is 278 (Paladin,
  -- Hunter, Priest, Warlock); the category (QuestSort -261) is Hunter.
  local UNDEAD, PALADIN, HUNTER, WARRIOR = 5, 2, 3, 1
  local function state(id, classId)
    local ctx = H.Ctx(model, H.Progress({}), { level = 36, raceId = UNDEAD, classId = classId, faction = "Horde", pos = START })
    return (BBQ.Eligibility.New(ctx):Classify(id))
  end
  H.eq(state(92482, PALADIN), "ineligible", "paladin: not for you")
  H.ok(state(92482, HUNTER) ~= "ineligible", "hunter: " .. tostring(state(92482, HUNTER)))
  -- a mask without the category's class: the mask stands (A Scribbled Letter: category Warrior, mask Hunter)
  H.eq(state(92479, WARRIOR) == "ineligible" or state(92479, WARRIOR) == "unknown", true, "92479 warrior: the mask says hunter")
end)

T("strict, everywhere: This Is Spinal Axe with only a crafted item left doesn't hold the lowest open level at 10", function()
  -- a level 36 undead paladin in Desolace, strict, scope everywhere, 26 quests in the log
  -- This Is Spinal Axe (96874, level 10) only has Rough Grinding Stone left (crafted, nowhere in the data), so no step. it still
  -- set the lowest open level to 10, everything else scored the same, and the level-30 turn-in of Alliance Relations came
  -- before the level-23 quests
  local LOGIDS = { 95534, 6571, 1362, 96874, 515, 676, 557, 503, 1432, 6521, 1068, 1095, 1088, 185, 190, 575, 194, 1153,
    4841, 1147, 5361, 1066, 1196, 1131, 97985, 1164 }
  local COMPLETE = { [1362] = true, [1432] = true, [1095] = true, [1153] = true, [5361] = true, [97985] = true }
  local OBJ = { [96874] = { { text = "Weathered Spine: 5/5", finished = true }, { text = "Rough Grinding Stone: 0/5", finished = false } } }
  local inlog, done = {}, {}
  for _, id in ipairs(LOGIDS) do inlog[id] = true end
  for _, id in ipairs(model:QuestIds()) do
    if (model:Quest(id).level or 99) <= 24 and not inlog[id] then done[id] = true end
  end
  local p = H.Progress(done)
  local log = {}
  for _, id in ipairs(LOGIDS) do log[#log + 1] = H.Log(id, COMPLETE[id] or false, OBJ[id]) end
  p:SetLog(log)
  local ctx = H.Ctx(model, p, { level = 36, raceId = 5, classId = 2, faction = "Horde", pos = { map = 1443, x = 25.0, y = 71.4 },
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, preset = "strict", logMax = 40, maxSteps = 6 })
  local route = BBQ.Planner.Plan(model, ctx)
  local desc = H.Describe(model, route)
  H.ok(route.lowest and route.lowest > 10, "lowest open level not 10: " .. tostring(route.lowest) .. " || " .. desc)
  local first = model:Quest(route.steps[1].quests[1])
  H.ok(first.level <= 25, "the first step is low level work: " .. desc)
  H.no(H.contains(route.steps[1].quests, 1432), "not the level-30 turn-in first")
end)

T("Important Heirlooms (96403) is not for the Horde: Thom Filch stands in Ironforge", function()
  -- a level 36 undead paladin was sent to Thom Filch (QuestieDB 1.1.8 gives the quest to both factions, and he is
  -- friendly to both)
  local function classify(raceId, faction)
    local ctx = H.Ctx(model, H.Progress({}), { level = 36, raceId = raceId, classId = 1, faction = faction, pos = START })
    return BBQ.Eligibility.New(ctx):Classify(96403)
  end
  local st, info = classify(5, "Horde")
  H.eq(st, "ineligible", "Horde: not for you")
  -- QuestieDB 1.1.9 (2026-12-02) lists Alliance races for it, so the race check closes it before the town check
  H.ok(tostring(info.reason):find("Ironforge", 1, true) or info.reason == "race", "says why: " .. tostring(info.reason))
  H.ok(classify(3, "Alliance") ~= "ineligible", "Alliance: still offered")
  -- An Ancient Grudge, given inside the dungeon, stays for both
  local ctx = H.Ctx(model, H.Progress({}), { level = 36, raceId = 5, classId = 1, faction = "Horde", pos = START })
  H.ok(BBQ.Eligibility.New(ctx):Classify(96395) ~= "ineligible", "An Ancient Grudge: Horde too")
end)

T("leftover quest items: kept while a quest that uses them can still need them", function()
  local LO, SAPPHIRE, ESSENCE = BBQ.Leftovers, 16784, 6563
  H.ok(H.contains(LO.Uses(model)[SAPPHIRE] or {}, ESSENCE), "The Essence of Aku'Mai uses the sapphire")
  local quest = function() return true end
  local function find(st, reason, opts)
    local o = { state = function() return st, reason and { reason = reason } end, isQuestItem = quest }
    for k, v in pairs(opts or {}) do o[k] = v end
    return #LO.Find(model, H.Progress({}), { [SAPPHIRE] = 3 }, o)
  end
  H.eq(find("completed"), 1, "done: leftover")
  H.eq(find("unavailable", "other branch"), 1, "closed: leftover")
  H.eq(find("ineligible", "class"), 1, "not for you: leftover")
  H.eq(find("unavailable", "event not running"), 0, "its event comes back: kept")
  H.eq(find("blocked_level"), 0, "a level away: kept")
  H.eq(find("excluded", "kind"), 0, "a kind you switched off: kept")
  H.eq(find("available"), 0, "to do: kept")
  H.eq(find("completed", nil, { isQuestItem = function() return false end }), 0, "not a quest item: never")
  H.eq(find("completed", nil, { isQuestItem = function() return nil end }), 0, "unknown item class: never")
  H.eq(find("completed", nil, { keep = { [SAPPHIRE] = true } }), 0, "kept by you")
  H.eq(#LO.Find(model, H.Progress({}), { [999999] = 1 }, { state = function() return "completed" end, isQuestItem = quest }), 0,
    "an item no quest uses: never")
end)

T("Cozy Sleeping Bag: offered from level 16, and a run follows its chain across the zones to the bag", function()
  -- a pop-up around level 16 offers to route the sleeping bag chain, for players who want the bag's extra experience
  -- early. Horde: ... and that note you found (79007, the Barrens) -> Stepping Stones (79192) -> Scramble (79980) ->
  -- Wet Job (79974) -> Eagle's Fist (79975) -> This Must Be The Place (79976).
  local CR = BBQ.ClassRun
  local function evalAt(level, done)
    local p = H.Progress(done or {})
    local ctx = H.Ctx(model, p, { level = level, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = START,
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, maxSteps = 10 })
    return BBQ.Eligibility.New(ctx):Evaluate(), ctx
  end
  local function bag(list)
    for _, e in ipairs(list) do
      if e.bag then return e end
    end
  end
  local eval = evalAt(15)
  H.no(bag(CR.Offers(model, eval, { level = 15 })), "level 15: not yet")
  local ctx
  eval, ctx = evalAt(16)
  local e = bag(CR.Offers(model, eval, { level = 16 }))
  H.ok(e, "level 16: offered")
  H.eq(e and e.id, 79007, "from the Horde start in the Barrens")
  H.eq(e and e.name, "Cozy Sleeping Bag", "named for the bag")
  H.no(bag(CR.Offers(model, eval, { level = 16, declined = { [79007] = true } })), "No thanks: not again")
  local set, own = CR.Focus(model, eval, 79007)
  H.deepEq(own, { 79007 }, "the run starts at the Barrens note")
  ctx.focus = set
  local route = BBQ.Planner.Plan(model, ctx)
  H.eq(route.steps[1] and route.steps[1].key, "pickup:79007", "routed first, far from Durotar: " .. H.Describe(model, route))
  -- the run follows the chain, though none of it is a class quest
  eval = evalAt(16, { [79007] = true })
  set, own = CR.Focus(model, eval, 79007)
  H.deepEq(own, { 79192 }, "then Stepping Stones")
  eval = evalAt(16, { [79007] = true, [79192] = true, [79980] = true, [79974] = true, [79975] = true })
  set, own = CR.Focus(model, eval, 79007)
  H.deepEq(own, { 79976 }, "the last one: the satchel with the bag")
  eval = evalAt(16, { [79007] = true, [79192] = true, [79980] = true, [79974] = true, [79975] = true, [79976] = true })
  H.eq(next((CR.Focus(model, eval, 79007))), nil, "all done: the run is over")
  H.no(bag(CR.Offers(model, eval, { level = 16 })), "and no longer offered")
  -- one of its quests already in your log: offered whatever your level
  local p = H.Progress({ [79007] = true })
  p:SetLog({ H.Log(79192, false) })
  eval = BBQ.Eligibility.New(H.Ctx(model, p, { level = 15, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = START })):Evaluate()
  e = bag(CR.Offers(model, eval, { level = 15 }))
  H.eq(e and e.id, 79192, "in your log: offered at that quest")
  H.ok(e and e.inLog, "marked as in your log")
end)

T("zone by level: when the route has nothing left in the level zone, the next zone is offered at once (the Barrens at 31)", function()
  -- a level 31 Hunter (Leveling, Zone by level) arrived in the Barrens at 31: the route had nothing there, the zone
  -- still counted 5 or more quests (above you, or waiting on a prerequisite) and it was too soon to offer the next
  -- zone, so the frame fell back to "Next zone: Thunder Bluff", the city you stood in
  local LZ = BBQ.LevelZones
  local p = H.Progress({})
  local ctx = H.Ctx(model, p, { level = 31, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = START })
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  local travel = BBQ.Geo.Travel.New(model, NS.ZONE_TRANSITIONS, data.travel.transports, "Horde")
  local o = { level = 31, pos = { map = 1456, x = 40, y = 52 }, travel = travel, since = 31 }
  H.no(LZ.Offer(model, eval, 1413, o), "work counted, just arrived: stay (as before)")
  o.empty = true
  local e = LZ.Offer(model, eval, 1413, o)
  H.ok(e and e.map ~= 1413, "nothing left in the route there: another zone, " .. tostring(e and model:MapName(e.map)))
  H.note("zone by level at 31, the Barrens empty: " .. tostring(e and model:MapName(e.map)))
  H.eq(e and e.reason, "done", "offered as done")
  local r = e and LZ.Range(e.map)
  H.ok(r and r.min <= 31 and r.max >= 31, "a zone for level 31, not a starting zone: " .. tostring(r and (r.min .. "-" .. r.max)))
end)

T("zone by level: Durotar, the northern Barrens, a zone in between, back to the Barrens; other start zones lead on", function()
  -- zone by level: after Durotar the Barrens, then the nearby zone of the next level bracket. A zone with a wide
  -- bracket can suggest another zone halfway through and a return later: the northern Barrens are lower than the
  -- southern Barrens, so a zone in between is the usual way
  local LZ = BBQ.LevelZones
  local TAUREN, UNDEAD = 6, 5
  local function evalAt(level, race, done, log)
    local p = H.Progress(done or {})
    if log then p:SetLog(log) end
    local ctx = H.Ctx(model, p, { level = level, raceId = race or ORC, classId = WARRIOR, faction = "Horde", pos = START })
    return BBQ.Eligibility.New(ctx):Evaluate()
  end
  local travel = BBQ.Geo.Travel.New(model, NS.ZONE_TRANSITIONS, data.travel.transports, "Horde")
  local BARRENS = { map = 1413, x = 51.5, y = 30.3 }
  local function o(level, pos, since) return { level = level, pos = pos or START, travel = travel, since = since or 1 } end
  local function name(e) return e and model:MapName(e.map) or "none" end
  local eval = evalAt(1)
  H.eq(LZ.Pick(model, eval, o(1)), 1411, "level 1 in Durotar: Durotar")
  H.no(LZ.Offer(model, eval, 1411, o(1)), "level 1: stay")
  eval = evalAt(10)
  local e = LZ.Offer(model, eval, 1411, o(10))
  H.eq(e and e.map, 1413, "level 10 in Durotar: on to the Barrens, not " .. name(e))
  -- the Barrens (10-25) is a large range: at 15 you stay, at its halfway level (17) a zone in between
  H.no(LZ.Offer(model, evalAt(15), 1413, o(15, BARRENS, 10)), "level 15: the Barrens still")
  -- Durotar done, and the Barrens' quests up to level 16 (the northern Barrens)
  local barrensLow = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    local p = model:StartPoints(q)[1]
    if p and (p.map == 1411 or p.map == 1413 and q.level and q.level <= 16) then barrensLow[id] = true end
  end
  e = LZ.Offer(model, evalAt(17, ORC, barrensLow), 1413, o(17, BARRENS, 10))
  H.ok(e and (e.map == 1442 or e.map == 1440), "level 17, the northern Barrens done: Stonetalon or Ashenvale, not " .. name(e))
  H.eq(e and e.reason, "halfway", "because the Barrens is half done")
  -- in that zone at its own halfway level: back to the Barrens' higher quests
  local mid = e and e.map or 1442
  local r = LZ.Range(mid)
  local half = math.floor((r.min + r.max) / 2)
  e = LZ.Offer(model, evalAt(half, ORC, barrensLow), mid, o(half, { map = mid, x = 50, y = 50 }, 17))
  H.eq(e and e.map, 1413, "level " .. half .. " in " .. model:MapName(mid) .. ": back to the Barrens, not " .. name(e))
  -- just arrived: no offer for two levels (unless the zone runs out)
  H.no(LZ.Offer(model, evalAt(18, ORC, barrensLow), mid, o(18, { map = mid, x = 50, y = 50 }, 17)), "arrived at 17: stay at 18")
  e = LZ.Offer(model, evalAt(10, TAUREN), 1412, o(10, { map = 1412, x = 46.5, y = 60 }))
  H.eq(e and e.map, 1413, "Tauren after Mulgore: the Barrens, not " .. name(e))
  e = LZ.Offer(model, evalAt(10, UNDEAD), 1420, o(10, { map = 1420, x = 61, y = 52 }))
  H.eq(e and e.map, 1421, "Undead after Tirisfal: Silverpine Forest, not " .. name(e))
  -- a level 20 who turns the mode on in Orgrimmar: a zone for that level, not Durotar
  local pick = LZ.Pick(model, evalAt(20), o(20, { map = 1454, x = 50, y = 50 }))
  r = LZ.Range(pick)
  H.ok(r and r.min <= 20 and r.max >= 20, "level 20: a zone for level 20 (" .. tostring(pick and model:MapName(pick)) .. ")")
  -- moving on: this zone's quests in your log, and breadcrumbs to the next zone; no other pickups
  eval = evalAt(10, ORC, nil, { H.Log(4402, false) }) -- Galgar's Cactus Apple Surprise, given in the Valley of Trials
  local set = LZ.WrapFocus(model, eval, 1411, 1413)
  H.ok(set[4402], "a Durotar quest in your log is finished")
  local crumbs = {}
  for id in pairs(set) do
    if eval.state[id] == "available" then
      crumbs[#crumbs + 1] = id
      local ends = false
      for _, p in ipairs(model:EndPoints(model:Quest(id))) do
        if p.map == 1413 then ends = true end
      end
      H.ok(ends, "a pickup only when it is turned in in the Barrens: " .. tostring(model:Quest(id).name))
    end
  end
  H.ok(#crumbs > 0, "breadcrumbs to the Barrens: " .. #crumbs)
end)

T("zone by level: Durotar's quest chains may lead the route into Orgrimmar", function()
  -- the route may go into a place close by to finish a quest chain: Durotar has quests that go into Orgrimmar
  local done = { [806] = true, [828] = true, [827] = true } -- Durotar's quests up to level 10, the Burning Blade's start
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    local sp = model:StartPoints(q)[1]
    if sp and sp.map == 1411 and q.level and q.level <= 10 then done[id] = true end
  end
  local p = H.Progress(done)
  local eval = BBQ.Eligibility.New(H.Ctx(model, p, { level = 10, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = START })):Evaluate()
  local maps = BBQ.LevelZones.ChainMaps(model, eval, 1411)
  H.ok(maps[1454], "Orgrimmar: Neeru Fireblade (829) is turned in there, and Ak'Zeloth given there")
  H.no(maps[1413], "not the Barrens: that waits for moving on")
  for m in pairs(maps) do H.eq(model:Map(m).continent, model:Map(1411).continent, "on Kalimdor: " .. model:MapName(m)) end
end)

T("the first evaluation of a new model pauses through its one-off work too (quest list, indexes); same result", function()
  -- /bbq perf after a reload: "evaluate 544 over 32 frames": about 17 ms a frame, because the
  -- quest list (427 ms offline) and the indexes (187 ms) were built in one call before the evaluation's first pause
  local fresh = BBQ.Model.New(LiveData(), { { "forever", BBQ.FOREVER_OVERRIDES } }, {})
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(fresh, p, { level = 19, raceId = 2, classId = 3, faction = "Horde" })
  local pauses, longest, last = 0, 0, os.clock()
  local co = coroutine.create(function()
    return BBQ.Eligibility.New(ctx):Evaluate(function()
      local now = os.clock()
      longest = math.max(longest, (now - last) * 1000)
      pauses = pauses + 1
      coroutine.yield()
      last = os.clock()
    end)
  end)
  local ok, eval = coroutine.resume(co)
  while coroutine.status(co) ~= "dead" do
    ok, eval = coroutine.resume(co)
    H.ok(ok, tostring(eval))
  end
  local n = #fresh:QuestIds()
  H.ok(pauses > n / 5 + n / 20, string.format("paused in the quest list and indexes too: %d pauses for %d quests", pauses, n))
  H.note(string.format("cold evaluation: %d pauses, longest stretch between two %.1f ms", pauses, longest))
  local again = BBQ.Eligibility.New(ctx):Evaluate()
  local diff = 0
  for id, st in pairs(again.state) do
    if eval.state[id] ~= st then diff = diff + 1 end
  end
  H.eq(diff, 0, "the same states as an evaluation at once")
  H.ok(fresh.index.built and #fresh:RequiredBy(870) > 0, "the indexes published whole")
end)

T("a walking re-plan pauses often enough: no stretch between two pauses over 10 ms (level 21 Orc Hunter, Stonetalon)", function()
  -- /bbq perf while walking: "route 157 over 11 frames", about 14 ms a frame against a 4 ms slice,
  -- because the pick-up search paused only every 100 quests (offline: 30 ms) and its placing every 10 (24 ms)
  local done = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    local sp = model:StartPoints(q)[1]
    if sp and q.level and q.level <= 17 and (sp.map == 1411 or sp.map == 1413 or sp.map == 1454) then done[id] = true end
  end
  local p = H.Progress(done)
  p:SetLog({})
  local base = H.Ctx(model, p, { level = 21, raceId = ORC, classId = 3, faction = "Horde", pos = { map = 1442, x = 39.6, y = 49.9 },
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, maxSteps = 30 })
  local log = {}
  for _, id in ipairs(BBQ.Eligibility.New(base):Evaluate().byState.available) do
    local q = model:Quest(id)
    local sp = model:StartPoints(q)[1]
    if sp and sp.map == 1442 and #log < 12 then log[#log + 1] = { id = id, title = q.name, objectives = {} } end
  end
  p:SetLog(log)
  base.actual = BBQ.Eligibility.New(base):Evaluate()
  local xp = model.xp
  model.xp = LibQuestieDB.Support.Get("QuestXP").db
  for _, preset in ipairs({ "balanced", "leveling" }) do
    for _, scope in ipairs({ "zone", "all" }) do
      local ctx = {}
      for k, v in pairs(base) do ctx[k] = v end
      ctx.preset, ctx.scopeMaps = preset, scope == "zone" and { [1442] = true } or nil
      local longest, pauses, last = 0, 0, os.clock()
      ctx.yield = function()
        longest = math.max(longest, (os.clock() - last) * 1000)
        pauses = pauses + 1
        coroutine.yield()
        last = os.clock()
      end
      local co = coroutine.create(function() return BBQ.Planner.Plan(model, ctx) end)
      local ok, r
      repeat
        ok, r = coroutine.resume(co)
        H.ok(ok, tostring(r))
      until coroutine.status(co) == "dead"
      H.ok(#r.steps > 5, preset .. "/" .. scope .. ": a route")
      H.ok(longest <= 10, string.format("%s/%s: longest stretch between two pauses %.0f ms (%d pauses)", preset, scope, longest, pauses))
      H.note(string.format("%s/%s: %d steps, %d pauses, longest stretch %.0f ms", preset, scope, #r.steps, pauses, longest))
    end
  end
  model.xp = xp
end)

T("the distance to each start point and spawn can pause (the first route after logging in, nothing cached yet)", function()
  -- /bbq perf: "Longest route stretch without a pause: 26 ms (Questie's quest list) at
  -- Planner.lua:634": one quest's nearest start point or drop spawn, worked out cold, in one stretch
  local O = BBQ.Objectives
  local n = 0
  local function yield() n = n + 1 end
  local pts = { { map = 1411, x = 40, y = 60 }, { map = 1411, x = 41, y = 61 }, { map = 1411, x = 42, y = 62 } }
  O.Nearest({}, pts, nil, yield)
  H.ok(n >= 3, "nearest start point: a pause at each point: " .. n)
  local o = { kind = "item", id = 4890, quest = 790, idx = 1, droppers = { 3102 }, points = {} }
  for i = 1, 30 do o.points[i] = { map = 1411, x = 40 + i % 5, y = 60 + i % 7 } end
  n = 0
  local spot = O.Spot(model, {}, o, nil, yield)
  H.ok(spot and n >= 30, "drop spawns: a pause at each spawn: " .. n)
end)

T("a focused route (on the way to the next zone, a run) weighs only its own quests: no work on the rest", function()
  -- zone by level, after saying yes to Stonetalon: a walking re-plan went from about 75 to 320 ms (8542 pauses):
  -- with a focus the level band is off, so every available quest was placed on the map, then left out
  local done = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    local sp = model:StartPoints(q)[1]
    if sp and q.level and q.level <= 17 and (sp.map == 1411 or sp.map == 1413 or sp.map == 1454) then done[id] = true end
  end
  local p = H.Progress(done)
  p:SetLog({})
  local base = H.Ctx(model, p, { level = 21, raceId = ORC, classId = 3, faction = "Horde", pos = { map = 1413, x = 51.5, y = 30.3 },
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, maxSteps = 30 })
  base.actual = BBQ.Eligibility.New(base):Evaluate()
  local focus, n = {}, 0
  for _, id in ipairs(base.actual.byState.available) do
    local sp = model:StartPoints(model:Quest(id))[1]
    if sp and sp.map == 1413 and n < 3 then
      focus[id] = true
      n = n + 1
    end
  end
  local function run(f)
    local ctx = {}
    for k, v in pairs(base) do ctx[k] = v end
    ctx.focus, ctx.scopeMaps = f, { [1413] = true }
    local pauses = 0
    ctx.yield = function() pauses = pauses + 1 end
    return BBQ.Planner.Plan(model, ctx), pauses
  end
  local free, freePauses = run(nil)
  local r, pauses = run(focus)
  H.ok(#r.steps > 0, "a focused route")
  for _, s in ipairs(r.steps) do
    for _, id in ipairs(s.quests or {}) do H.ok(focus[id], "only the focus: " .. tostring(s.key)) end
  end
  H.ok(pauses < 4000, string.format("little work for three quests: %d pauses (the zone's route: %d over %d steps)", pauses, freePauses, #free.steps))
end)

T("A Taste of Darkness (95771) is no quest to take on Forever: a level 7 Human Paladin gets no class run or route step for it", function()
  local HUMAN, PALADIN = 1, 2
  local GOLDSHIRE = { map = 1429, x = 42.1, y = 65.9 }
  local p = H.Progress({})
  p:SetLog({})
  local ctx = H.Ctx(model, p, { level = 7, raceId = HUMAN, classId = PALADIN, faction = "Alliance", pos = GOLDSHIRE,
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, maxSteps = 30 })
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  local st, info = BBQ.Eligibility.New(ctx):Classify(95771)
  H.eq(st, "unavailable", "not offered: " .. tostring(st))
  H.ok(info and info.reason and info.reason:find("Charred Note", 1, true), "says why: " .. tostring(info and info.reason))
  for _, e in ipairs(BBQ.ClassRun.Offers(model, eval, { level = 7 })) do
    H.ok(e.id ~= 95771, "no class run for it")
  end
  ctx.preset = "leveling"
  local route = BBQ.Planner.Plan(model, ctx)
  for _, s in ipairs(route.steps) do
    for _, q in ipairs(s.quests or {}) do H.ok(q ~= 95771, "no route step for it") end
  end
end)

T("An Apple Treat (91738) is routed only while you carry a Thunder Applejack (Applejack Still, a Shiny Red Apple)", function()
  local HUMAN, PALADIN = 1, 2
  local WESTBROOK = { map = 1429, x = 24.5, y = 72.8 }
  -- as in game: the quests up to level 6 done, so the route's lowest open level is about 6
  local done = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    if q and q.level and q.level > 0 and q.level <= 6 then done[id] = true end
  end
  local function route(carry)
    local p = H.Progress(done)
    p:SetLog({})
    local ctx = H.Ctx(model, p, { level = 8, raceId = HUMAN, classId = PALADIN, faction = "Alliance", pos = WESTBROOK,
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, maxSteps = 30, preset = "leveling",
      scope = { [1429] = true }, hasItem = function(item) return carry and item == 247824 end })
    return BBQ.Planner.Plan(model, ctx)
  end
  local function picks(r)
    for _, s in ipairs(r.steps) do
      if s.kind == "pickup" then
        for _, q in ipairs(s.quests) do
          if q == 91738 then return true end
        end
      end
    end
    return false
  end
  local without = route(false)
  H.no(picks(without), "without the Applejack: no pickup at Sergeant De Vries")
  local note = without.notes[91738] or ""
  H.ok(note:find("Thunder Applejack", 1, true), "the note says what to bring: " .. note)
  H.ok(picks(route(true)), "with one in your bags: picked up")
end)

T("PvP quests off: Darkspear Islands (WoW Forever's battleground) and the marks of every battleground count as PvP", function()
  -- a level 36 Undead Warrior in the Undercity was sent to Conflict at Darkspear Islands with PvP quests off
  local ids = { 98887, 98888, 98895, 98903, 98908, 98910, 98916, 96917, 8367, 8371, 8385, 8388, 8368, 8370 }
  for _, id in ipairs(ids) do
    H.eq((model:Special(model:Quest(id))), "pvp", model:Quest(id).name .. " (" .. id .. ")")
  end
  H.no(model:Special(model:Quest(5342)) == "pvp", "The Last Barov (world PvP) stays an ordinary quest with a warning")
  local function state(include)
    local ctx = H.Ctx(model, H.Progress({}), { level = 36, raceId = 5, classId = 1, faction = "Horde",
      pos = { map = 1458, x = 66.0, y = 45.5 }, scope = { [1458] = true }, include = include,
      transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports })
    local r = BBQ.Planner.Plan(model, ctx)
    H.no(not include.pvp and H.StepIndex(r, "pickup", 98887), "not routed with PvP quests off")
    return r.actual.state[98887], r.actual.info[98887]
  end
  local st, info = state({})
  H.eq(st, "excluded", "PvP quests off")
  H.eq(BBQ.Eligibility.Explain(model, st, info), "Excluded: PvP quests are switched off", "and says why")
  H.eq((state({ pvp = true })), "available", "PvP quests on")
end)
