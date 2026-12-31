-- DEVELOPMENT ONLY: the planning side of tools/dev/replay.py. Runs in the test runner's Lua state (tests/run.py),
-- with the installed QuestieDB loaded: plans the route from a report's quest state line as the game would.
function Replay(text, steps, why)
  local BBQ = NS.BBQ
  local o = BBQ.Snapshot.Decode(text)
  if not o then return "no quest state line (BBQ1|...) in the text" end
  local data = LiveData()
  LoadAddonFile("Data/Hidden.lua")
  local hidden = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do hidden[id] = true end
  local model = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, { hidden = hidden })
  model.xp = LibQuestieDB.Support and LibQuestieDB.Support.Get("QuestXP") and LibQuestieDB.Support.Get("QuestXP").db
  local done = {}
  for _, id in ipairs(o.done) do done[id] = true end
  local p = H.Progress(done)
  -- the log's lines: counts only; named after the data's objectives in order (the log's own wording is not sent)
  local log = {}
  for _, e in ipairs(o.log) do
    local q = model:Quest(e.id)
    local names = {}
    for _, x in ipairs(q and BBQ.Objectives.For(model, q) or {}) do
      if not x.source then names[#names + 1] = x.name or "?" end
    end
    local objs = {}
    for i, x in ipairs(e.objectives) do
      local text = (names[i] or "?") .. (x.need and string.format(": %d/%d", x.have or 0, x.need) or "")
      objs[i] = { text = text, have = x.have, need = x.need, finished = x.finished }
    end
    log[#log + 1] = H.Log(e.id, e.complete, objs)
  end
  p:SetLog(log)
  local scope
  if o.pos and o.pos.map and o.scope ~= "all" then
    if o.scope == "continent" then
      local m = model:Map(o.pos.map)
      scope = {}
      for id, mm in pairs(data.maps) do
        if m and mm.continent == m.continent then scope[id] = true end
      end
    else
      scope = { [o.pos.map] = true } -- zone (Zone by level: replaced below by the zone it picks)
    end
  end
  local ctx = H.Ctx(model, p, { level = o.level, raceId = o.race, classId = o.class, faction = o.faction,
    pos = o.pos and o.pos.x and o.pos or nil, transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports,
    scope = scope, maxSteps = steps, preset = o.preset, logMax = BBQ.Planner.LOG_FALLBACK, include = o.include, ignored = o.ignored,
    ignoredZones = o.ignoredZones, ahead = o.ahead })
  -- Zone by level: the zone it would begin with (LevelZones.Pick) and the places its chains lead into; the game keeps
  -- its choice from earlier, so a report taken mid-zone may differ
  local lzNote
  if o.scope == "level" then
    ctx.actual = BBQ.Eligibility.New(ctx):Evaluate()
    local lz = BBQ.LevelZones.Pick(model, ctx.actual, { level = o.level, pos = ctx.pos, travel = ctx.travel })
    if lz then
      ctx.scopeMaps = { [lz] = true }
      for m in pairs(BBQ.LevelZones.ChainMaps(model, ctx.actual, lz)) do ctx.scopeMaps[m] = true end
      lzNote = "(Zone by level: " .. tostring(model:MapName(lz)) .. ", the zone it would begin with)"
    end
  end
  local r = BBQ.Planner.Plan(model, ctx)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  add(string.format("level %s race %s class %s %s at %s %s,%s; preset %s, scope %s; %d completed, %d in the log",
    tostring(o.level), tostring(o.race), tostring(o.class), tostring(o.faction), tostring(o.pos and o.pos.map),
    tostring(o.pos and o.pos.x), tostring(o.pos and o.pos.y), tostring(o.preset), tostring(o.scope), #o.done, #o.log))
  if o.scope == "level" then add(lzNote or "(Zone by level: no zone picked; planned in the zone you stand in)") end
  for i, s in ipairs(r.steps) do
    local loc = s.loc and string.format(" @%s %.1f,%.1f", tostring(s.loc.map), s.loc.x or 0, s.loc.y or 0) or ""
    add(string.format("%2d. %s%s", i, BBQ.Planner.StepText(model, s), loc))
  end
  if #r.steps == 0 then add("(no route step)") end
  -- notes for the quests in the log and the one asked about (the route has one for every library book)
  local inLog = {}
  for _, e in ipairs(o.log) do inLog[e.id] = true end
  for id, note in pairs(r.notes or {}) do
    if inLog[id] or id == why then add("note " .. id .. ": " .. note) end
  end
  if why then
    local ev = r.actual
    local st = ev.state[why]
    add(string.format("why %d (%s): %s - %s", why, model:Quest(why) and model:Quest(why).name or "?", tostring(st),
      st and BBQ.Eligibility.Explain(model, st, ev.info[why]) or ""))
  end
  return table.concat(lines, "\n")
end
