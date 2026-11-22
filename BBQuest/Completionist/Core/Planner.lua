-- BB Quest - Completionist: the route planner
-- Copyright (C) 2026 BB Quest contributors. Replaces Questwarden's segment planner (fixed priorities, zone by
-- zone) with a scored, action-level planner; its rules for exclusive branches, log reserve and "never invent
-- filler" are kept. (C) 2026 GREYsaurus for the parts adapted from Questwarden's Core/Completionist.lua.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A greedy simulation, deterministic and cheap enough for the game (no global optimisation):
--   repeat up to maxSteps times:
--     1. candidates: pick up (available quests within the level band, if the log has room), work (clusters of
--        open objectives of quests in the - simulated - log), turn in (quests whose objectives are done);
--     2. score each (Score.lua) from the simulated position; take the cheapest (deterministic tie-break);
--     3. pickup-before-travel: if the choice is a work area and an available quest shares that work (same
--        targets or the same area) with a small detour, pick that quest up first;
--     4. apply it to the simulation: the log, objectives, turn-ins and newly unlocked follow-ups change.
-- Dependencies are hard rules: nothing is picked up before its prerequisites are turned in (for real or earlier
-- in the plan), no objective is worked before its quest is picked up, no follow-up before its prerequisite's
-- turn-in, no ineligible quest ever becomes a step, the quest log capacity is kept.
-- Steps say whether they can be done right now (`now`) or depend on earlier steps of the plan.
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
local BBQ = FLT.BBQ
local U, Score, O, C, E = BBQ.Util, BBQ.Score, BBQ.Objectives, BBQ.Cluster, BBQ.Eligibility
local EMPTY = U.EMPTY

local P = {}
BBQ.Planner = P

P.MAX_STEPS = 30
P.HUB = 60            -- yards: pickups / turn-ins this close are one stop ("batching")
P.DETOUR_ABS = 150    -- yards: a pickup on the way may add at most max(this, DETOUR_FRAC * trip)
P.DETOUR_FRAC = 0.5
P.LOG_RESERVE = 1     -- free quest-log slots kept (looted quest items, follow-ups handed out at a turn-in)
P.LOG_FALLBACK = 20   -- assumed log size when the client does not report one (shown as an assumption)

local function questLevel(q) return (q.level and q.level > 0) and q.level or q.reqLevel end

-- Planning context ------------------------------------------------------------------------------------------------

local Sim = {}
Sim.__index = Sim

local function newSim(model, ctx)
  local s = setmetatable({ model = model, ctx = ctx }, Sim)
  s.projected, s.projectedLog, s.projectedComplete, s.objDone = {}, {}, {}, {}
  s.pos = ctx.pos
  s.travel = ctx.travel
  s.w = Score.Preset(ctx.preset)
  s.preset = ctx.preset or "balanced"
  local cap = ctx.logMax
  s.logAssumed = cap == nil
  s.cap = (cap or P.LOG_FALLBACK) - (ctx.logReserve or P.LOG_RESERVE)
  s.logCount = ctx.progress.logCount or 0
  s.objectives = {}
  s.points = { start = {}, ends = {} }
  return s
end

function Sim:Elig()
  if not self.elig then
    local c = self.ctx
    self.elig = E.New({ model = self.model, progress = c.progress, level = c.level, raceId = c.raceId,
      classId = c.classId, faction = c.faction, include = c.include, ignored = c.ignored, ahead = c.ahead,
      projected = self.projected, projectedLog = self.projectedLog, projectedComplete = self.projectedComplete })
  end
  return self.elig
end
function Sim:Changed() self.elig = nil end

function Sim:Objs(id)
  local o = self.objectives[id]
  if not o then o = O.For(self.model, self.model:Quest(id)); self.objectives[id] = o end
  return o
end
function Sim:StartPoints(id)
  local p = self.points.start[id]
  if not p then p = self.model:StartPoints(self.model:Quest(id)); self.points.start[id] = p end
  return p
end
function Sim:EndPoints(id)
  local p = self.points.ends[id]
  if not p then p = self.model:EndPoints(self.model:Quest(id)); self.points.ends[id] = p end
  return p
end

function Sim:InScope(map)
  local s = self.ctx.scopeMaps
  return s == nil or (map ~= nil and s[map] == true)
end

function Sim:InLog(id)
  local v = self.projectedLog[id]
  if v ~= nil then return v end
  return self.ctx.progress:InLog(id)
end

function Sim:Complete(id)
  if self.projectedComplete[id] then return true end
  return self.ctx.progress:IsComplete(id)
end

function Sim:ObjectiveOpen(id, o)
  if self.objDone[id] and self.objDone[id][o.idx] then return false end
  return O.Done(self.ctx.progress, id, o) ~= true
end

function Sim:Cost(loc)
  if not self.pos then return nil, "your position is unknown" end
  return self.travel:Cost(self.pos, loc)
end

-- Candidates -------------------------------------------------------------------------------------------------------

-- Open objective tasks of quests in the simulated log: { quest, obj, spot }; and notes for work that cannot be placed.
function Sim:Tasks(notes)
  local tasks = {}
  for _, id in ipairs(self.logIds) do
    if self:InLog(id) and not self:Complete(id) then
      local q = self.model:Quest(id)
      local kind = q and select(1, self.model:Special(q, self.ctx.faction))
      local excluded = kind and not (self.ctx.include or EMPTY)[kind]
      local any, placed = false, false
      for _, o in ipairs(q and self:Objs(id) or EMPTY) do
        if self:ObjectiveOpen(id, o) then
          any = true
          local spot = O.Spot(self.model, self.travel, o, self.pos)
          if spot and self:InScope(spot.map) and not excluded then
            tasks[#tasks + 1] = { quest = id, obj = o, spot = spot }
            placed = true
          elseif notes then
            notes[id] = notes[id] or (excluded and ("in your log, but " .. (BBQ.KIND_TEXT[kind] or kind) .. " quests are excluded")
              or (spot and "objectives outside the selected zones") or "objective location unknown")
          end
        end
      end
      if not any and notes and q then
        -- no open objective we can see: the quest log will say; the data may lack its objectives
        notes[id] = notes[id] or ((#self:Objs(id) == 0) and "no objective data: follow the quest log" or "objectives done? check the quest log")
      end
    end
  end
  return tasks
end

function Sim:Candidates(notes)
  local model, ctx = self.model, self.ctx
  local cands = {}
  -- turn-ins
  for _, id in ipairs(self.logIds) do
    if self:InLog(id) and self:Complete(id) then
      local p, y, label = O.Nearest(self.travel, self:EndPoints(id), self.pos)
      if p and self:InScope(p.map) then
        cands[#cands + 1] = { kind = "turnin", key = "turnin:" .. id, quests = { id }, loc = p, who = p.who, yards = y, label = label }
      elseif notes then
        notes[id] = p and "turn-in outside the selected zones" or "turn-in location unknown"
      end
    end
  end
  -- work areas
  local tasks = self:Tasks(notes)
  self.tasks = tasks
  for _, cl in ipairs(C.Build(model, tasks)) do
    local loc = { map = cl.map, x = cl.x, y = cl.y }
    local y, label = self:Cost(loc)
    cands[#cands + 1] = { kind = "work", key = cl.key, quests = cl.quests, loc = loc, cluster = cl, yards = y, label = label }
  end
  -- pick-ups: available (in the simulation), in scope, in the level band, with room in the log
  local open = {}
  local elig = self:Elig()
  local lowest
  for _, id in ipairs(self.pool) do
    if not self:InLog(id) and not self.projected[id] then
      local st, info = elig:Classify(id)
      if st == "available" then
        local q = model:Quest(id)
        local lvl = questLevel(q)
        local inRange = (not ctx.levelMin or not lvl or lvl >= ctx.levelMin) and (not ctx.levelMax or not lvl or lvl <= ctx.levelMax)
        if inRange then
          open[#open + 1] = { id = id, q = q, info = info, lvl = lvl }
          if lvl and (not lowest or lvl < lowest) then lowest = lvl end
        end
      end
    end
  end
  for _, id in ipairs(self.logIds) do
    if self:InLog(id) then
      local q = model:Quest(id)
      local lvl = q and questLevel(q)
      if lvl and (not lowest or lvl < lowest) then lowest = lvl end
    end
  end
  self.lowest = lowest
  local band = self.w.band
  local room = self.logCount < self.cap
  self.waitingForRoom = 0
  for _, e in ipairs(open) do
    if not e.lvl or not lowest or e.lvl <= lowest + band then
      local starter = e.info and e.info.starter
      if starter and not (ctx.hasItem and ctx.hasItem(starter)) then
        if notes then notes[e.id] = "starts from an item you do not have yet" end
      elseif not room then
        self.waitingForRoom = self.waitingForRoom + 1
      else
        local p, y, label
        if starter then p, y, label = self.pos, 0, "use the item in your bags" else p, y, label = O.Nearest(self.travel, self:StartPoints(e.id), self.pos) end
        if p and self:InScope(p.map) then
          cands[#cands + 1] = { kind = "pickup", key = "pickup:" .. e.id, quests = { e.id }, loc = p, who = p.who, yards = y, label = label, starter = starter }
        end
      end
    end
  end
  return cands
end

-- Scoring ---------------------------------------------------------------------------------------------------------

-- Number of open tasks in the current work areas that this (not yet accepted) quest's objectives share or sit next to.
function Sim:SharedWithLog(id)
  local n, names = 0, {}
  for _, o in ipairs(self:Objs(id)) do
    local spot = O.Spot(self.model, self.travel, o, self.pos)
    for _, t in ipairs(self.tasks or EMPTY) do
      local related = C.Relation({ obj = o }, t)
      local d = spot and spot.map == t.spot.map and BBQ.Geo.Straight(self.model, spot, t.spot)
      if (related and d and d <= C.SHARED_NEAR) or (d and d <= C.NEAR) then
        n = n + 1
        names[t.quest] = related or "nearby"
      end
    end
  end
  return n, names
end

function Sim:FollowUps(id)
  local out = {}
  self.projected[id] = true
  self.projectedLog[id] = false
  local probe = E.New({ model = self.model, progress = self.ctx.progress, level = self.ctx.level, raceId = self.ctx.raceId,
    classId = self.ctx.classId, faction = self.ctx.faction, include = self.ctx.include, ignored = self.ctx.ignored,
    ahead = self.ctx.ahead, projected = self.projected, projectedLog = self.projectedLog, projectedComplete = self.projectedComplete })
  for _, f in ipairs(self.model:RequiredBy(id)) do
    local st = probe:Classify(f)
    if st == "available" or st == "blocked_level" then out[#out + 1] = f end
  end
  self.projected[id] = nil
  self.projectedLog[id] = nil
  table.sort(out)
  return out
end

function Sim:Score(c, cands, stepIndex)
  local model, ctx = self.model, self.ctx
  local lvl, elite
  for _, id in ipairs(c.quests) do
    local q = model:Quest(id)
    local l = q and questLevel(q)
    if l and (not lvl or l < lvl) then lvl = l end
    local _, flags = model:Special(q, ctx.faction)
    if flags.elite then elite = true end
  end
  local t = { L = Score.Level(lvl, self.lowest), T = Score.Travel(c.yards), D = Score.Difficulty(lvl, ctx.level, elite),
              S = 0, B = 0, C = 0, St = 0, unknown = c.yards == nil and self.pos ~= nil }
  if c.kind == "work" then
    t.S = Score.Shared(#c.quests)
  elseif c.kind == "pickup" then
    local n, with = self:SharedWithLog(c.quests[1])
    c.sharedWith = with
    t.S = Score.Shared(n > 0 and (1 + math.min(n, 3)) or 1)
    local fu = model:RequiredBy(c.quests[1])
    t.C = 0.3 * Score.Chain(#fu)
  else
    c.unlocks = self:FollowUps(c.quests[1])
    t.C = Score.Chain(#c.unlocks)
  end
  if c.kind ~= "work" then
    local k = 0
    for _, o in ipairs(cands) do
      if o ~= c and o.kind ~= "work" and o.loc.map == c.loc.map then
        local d = BBQ.Geo.Straight(model, o.loc, c.loc)
        if d and d <= P.HUB then k = k + 1 end
      end
    end
    c.batch = k
    t.B = Score.Batch(k)
  end
  local prev = ctx.prev
  if prev and prev.keys then
    if prev.keys[stepIndex] == c.key then t.St = 1 elseif prev.set and prev.set[c.key] then t.St = 0.5 end
  end
  c.level, c.terms = lvl, t
  c.cost = Score.Combine(t, self.w)
end

-- Explanation lines for a chosen step.
function Sim:Why(c)
  local model, t, out = self.model, c.terms, {}
  if c.forced then out[#out + 1] = c.forced end
  if c.level then
    if self.lowest and c.level <= self.lowest then out[#out + 1] = string.format("lowest open level (%d)", c.level)
    else out[#out + 1] = string.format("level %d (lowest open: %s)", c.level, tostring(self.lowest or "?")) end
  end
  if c.yards then out[#out + 1] = string.format("about %d yards, %s", math.floor(c.yards + 0.5), c.label or "approx.")
  elseif self.pos then out[#out + 1] = "route unknown: " .. (c.label or "no travel data") end
  if c.kind == "work" then
    for _, line in ipairs(C.Describe(model, c.cluster)) do out[#out + 1] = line end
  elseif c.kind == "pickup" and c.sharedWith and next(c.sharedWith) then
    local names = {}
    for _, id in ipairs(U.SortedKeys(c.sharedWith)) do local q = model:Quest(id); names[#names + 1] = q and q.name or id end
    out[#out + 1] = "shares work with " .. table.concat(names, ", ")
  end
  if (c.batch or 0) > 0 then out[#out + 1] = string.format("%d more pick-up/turn-in here", c.batch) end
  if c.unlocks and #c.unlocks > 0 then
    local names = {}
    for _, id in ipairs(c.unlocks) do local q = model:Quest(id); names[#names + 1] = q and q.name or id end
    out[#out + 1] = "unlocks " .. table.concat(names, ", ")
  end
  if c.kept then out[#out + 1] = "kept from the previous route (no clearly better step)" end
  return out
end

-- Pickup-before-travel: an available quest whose objectives are part of the chosen work area, on the way.
function Sim:PickupFirst(best, cands)
  local direct = best.yards
  local pick, pickDetour
  for _, c in ipairs(cands) do
    if c.kind == "pickup" then
      local shares = false
      for _, o in ipairs(self:Objs(c.quests[1])) do
        local spot = O.Spot(self.model, self.travel, o, best.loc)
        for _, t in ipairs(best.cluster.tasks) do
          local related = C.Relation({ obj = o }, t)
          local d = spot and spot.map == t.spot.map and BBQ.Geo.Straight(self.model, spot, t.spot)
          if (related and d and d <= C.SHARED_NEAR) or (d and d <= C.NEAR) then shares = true end
        end
      end
      if shares and c.yards and direct then
        local leg = self.travel:Cost(c.loc, best.loc)
        local detour = leg and (c.yards + leg - direct)
        if detour and detour <= math.max(P.DETOUR_ABS, P.DETOUR_FRAC * direct) then
          if not pick or detour < pickDetour or (detour == pickDetour and c.key < pick.key) then pick, pickDetour = c, detour end
        end
      end
    end
  end
  return pick
end

function Sim:Apply(c)
  local id = c.quests[1]
  if c.kind == "pickup" then
    self.projectedLog[id] = true
    self.logCount = self.logCount + 1
    local hasOpen = false
    for _, o in ipairs(self:Objs(id)) do if self:ObjectiveOpen(id, o) then hasOpen = true end end
    if not hasOpen then self.projectedComplete[id] = true end
    self.logIds[#self.logIds + 1] = id
    table.sort(self.logIds)
  elseif c.kind == "work" then
    for _, t in ipairs(c.cluster.tasks) do
      self.objDone[t.quest] = self.objDone[t.quest] or {}
      self.objDone[t.quest][t.obj.idx] = true
    end
    for _, q in ipairs(c.quests) do
      local open = false
      for _, o in ipairs(self:Objs(q)) do if self:ObjectiveOpen(q, o) then open = true end end
      if not open then self.projectedComplete[q] = true end
    end
  else
    self.projected[id] = true
    self.projectedLog[id] = false
    self.logCount = self.logCount - 1
    for _, f in ipairs(self.model:RequiredBy(id)) do
      if not self.inPool[f] then self.inPool[f] = true; self.pool[#self.pool + 1] = f end
    end
    table.sort(self.pool)
  end
  if c.loc and c.loc.map then self.pos = { map = c.loc.map, x = c.loc.x, y = c.loc.y } end
  self:Changed()
end

-- Is a step doable in the real current state (not only after earlier steps of the plan)?
function Sim:IsNow(c, actual)
  if c.kind == "pickup" then return actual.state[c.quests[1]] == "available" end
  if c.kind == "turnin" then return actual.state[c.quests[1]] == "ready" end
  for _, id in ipairs(c.quests) do if not self.ctx.progress:InLog(id) then return false end end
  return true
end

-- Public entry point -------------------------------------------------------------------------------------------------

-- Returns { steps, notes = {[questID] = text}, actual = Eligibility:Evaluate() result, lowest, preset, logAssumed,
-- waitingForRoom }.
function P.Plan(model, ctx)
  local sim = newSim(model, ctx)
  local actual = ctx.actual or sim:Elig():Evaluate()
  sim:Changed()
  -- the pool: quests available now; follow-ups join when the plan turns in their prerequisite
  sim.pool, sim.inPool = {}, {}
  for _, id in ipairs(actual.byState.available or EMPTY) do sim.pool[#sim.pool + 1] = id; sim.inPool[id] = true end
  sim.logIds = {}
  for id in pairs(ctx.progress.log or EMPTY) do if model:Quest(id) then sim.logIds[#sim.logIds + 1] = id end end
  table.sort(sim.logIds)
  local route = { steps = {}, notes = {}, actual = actual, preset = sim.preset, logAssumed = sim.logAssumed }
  for id in pairs(ctx.progress.log or EMPTY) do
    if not model:Quest(id) then route.notes[id] = "not in BB Quest's data" end
  end
  if ctx.prev and ctx.prev.keys and not ctx.prev.set then ctx.prev.set = U.Set(ctx.prev.keys) end
  local maxSteps = ctx.maxSteps or P.MAX_STEPS
  for stepIndex = 1, maxSteps do
    local cands = sim:Candidates(stepIndex == 1 and route.notes or nil)
    if #cands == 0 then break end
    for _, c in ipairs(cands) do sim:Score(c, cands, stepIndex) end
    table.sort(cands, Score.Before)
    local best = cands[1]
    if stepIndex == 1 and ctx.prev and ctx.prev.keys and ctx.prev.keys[1] and best.key ~= ctx.prev.keys[1] then
      for _, c in ipairs(cands) do
        if c.key == ctx.prev.keys[1] and c.cost - best.cost <= Score.STABILITY_MARGIN then best = c; best.kept = true break end
      end
    end
    if best.kind == "work" and best.cluster then
      local first = sim:PickupFirst(best, cands)
      if first then
        local names = {}
        for _, id in ipairs(best.quests) do local q = model:Quest(id); names[#names + 1] = q and q.name or id end
        first.forced = "pick up first: its objectives are in the area you are heading to (" .. table.concat(names, ", ") .. ")"
        best = first
      end
    end
    best.why = sim:Why(best)
    best.now = sim:IsNow(best, actual)
    best.index = stepIndex
    route.steps[#route.steps + 1] = best
    sim:Apply(best)
  end
  route.lowest, route.waitingForRoom = sim.lowest, sim.waitingForRoom
  -- quests the plan picks up but cannot finish (objective places unknown in the data, or beyond the last step): say so
  -- on the pickup step and in the notes instead of silently dropping them
  local open = {}
  sim:Tasks(open)
  for _, s in ipairs(route.steps) do
    local id = s.quests[1]
    if s.kind == "pickup" and sim:InLog(id) and not sim:Complete(id) then
      local why = open[id] or (#route.steps >= maxSteps and "continues after the last planned step") or "objectives not placed by the plan"
      route.notes[id] = route.notes[id] or ("picked up in this plan; " .. why)
      s.why[#s.why + 1] = "then: " .. why
    end
  end
  route.keys = {}
  for i, s in ipairs(route.steps) do route.keys[i] = s.key end
  return route
end

-- Text for a step ("Pick up X from Y", "Work on A and B: kill Mottled Boar ...", "Turn in X at Y").
function P.StepText(model, s)
  local function names(ids)
    local out = {}
    for _, id in ipairs(ids) do local q = model:Quest(id); out[#out + 1] = q and q.name or ("quest " .. id) end
    return U.Join(out)
  end
  if s.kind == "pickup" then
    if s.starter then
      local it = model:Item(s.starter)
      return string.format("Start %s: use %s from your bags", names(s.quests), it and it.name or "the item")
    end
    return string.format("Pick up %s from %s", names(s.quests), s.who or "?")
  elseif s.kind == "turnin" then
    return string.format("Turn in %s at %s", names(s.quests), s.who or "?")
  end
  local what, seen = {}, {}
  for _, t in ipairs(s.cluster.tasks) do
    local label = (t.obj.kind == "kill" and "kill " or t.obj.kind == "object" and "use " or t.obj.kind == "item" and "collect " or "explore ")
      .. (t.obj.name or "?")
    if not seen[label] then seen[label] = true; what[#what + 1] = label end
  end
  return string.format("Work on %s: %s", names(s.quests), table.concat(what, ", "))
end
