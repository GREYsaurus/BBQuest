-- BB Quest: the route planner
-- Copyright (C) 2026 BB Quest contributors. Replaces Questwarden's segment planner (fixed priorities, zone by
-- zone) with a scored, action-level planner; its rules for exclusive branches, log reserve and "never invent
-- filler" are kept. (C) 2026 GREYsaurus for the parts adapted from Questwarden's Core/Completionist.lua.
-- SPDX-License-Identifier: GPL-3.0-only
-- greedy simulation, same input gives the same route, cheap enough to run in game. up to maxSteps times:
--   1. candidates: pick up (in the level band, room in the log), get item (library book, quest starter), work (clusters
--      of open objectives in the simulated log), turn in, errands (flight point, inn)
--   2. score each from the simulated position (Score.lua), take the cheapest. a nearly full log favours turn-ins, and an
--      errand suggested before goes first
--   3. if that's a work area and an available quest shares the work with a small detour, pick that quest up first
--   4. apply it: log, objectives, turn-ins, newly unlocked follow-ups
-- hard rules: no pickup before its prerequisites are turned in (for real or earlier in the plan), no work before the
-- pickup, nothing ineligible, never over the quest log's size
-- steps say if they can be done right now (`now`) or need earlier steps first
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U, Score, O, C, E = BBQ.Util, BBQ.Score, BBQ.Objectives, BBQ.Cluster, BBQ.Eligibility
local EMPTY = U.EMPTY

local P = {}
BBQ.Planner = P

P.MAX_STEPS = 30
P.HUB = 60            -- yards: pickups / turn-ins this close are one stop ("batching")
P.KEEP_FARTHER = 200  -- yards: the previous first step is not kept when it is this much farther than the better one
P.BATCH_NEAR = 150    -- yards: for a turn-in, the pickups / turn-ins this close count for its batch bonus: the quest
                      -- givers of a village (Kharanos) are one stop, so its turn-ins are not passed over for a far one
                      -- with two givers side by side (Evershine, 950 yards off, went before four in Kharanos)
P.DETOUR_ABS = 150    -- yards: a pickup on the way may add at most max(this, DETOUR_FRAC * trip)
P.DETOUR_FRAC = 0.5
P.LOG_RESERVE = 1     -- free quest-log slots kept (looted quest items, follow-ups handed out at a turn-in)
P.FOUND_HERE = 1      -- cost bonus for a found item (library book) within HUB yards: taken before anything else
P.BOOK_LEVEL_GAP = 5  -- a library book waits while its zone (Model:ZoneLevel) is more than this many levels above you
P.BOOK_NEAR = 150     -- yards: a library book this close to where the route is (questing near it) is picked up; one
                      -- farther away waits until nothing else is left in its zone
P.BOOK_RUN = 5        -- library books carried (bags and bank) from which the route takes them to the librarian first
P.BOOK_RUN_FIRST = 8  -- cost bonus for handing them in then: before everything but timed quests and escorts
-- books only mode (ctx.booksOnly): just the library books, Friend of the Library and errands
-- goes to the nearest book anywhere, no zone limits. the other faction's towns only once nothing else is left. to the
-- librarian with ctx.bookRunAt books (10 to 15, the Books page), when I'm in his city, or when there are no more to get
-- a book in a zone far above me (P.BOOK_LEVEL_GAP) is still routed, with a warning (step.highZone)
P.BOOKS_AT = 10       -- books carried before the run to the librarian, in books only mode (default of the setting)
P.TIMED_FIRST = 10    -- cost bonus for the objectives and turn-in of a timed quest in the log: done before anything else
P.FP_NEAR = 250       -- yards: an undiscovered flight point this close is worth the stop
P.INN_NEAR = 250      -- yards: an inn this close may become your home
P.HEARTH_MOVE = 1000  -- yards between the inn your hearthstone is set to and this one, or another map
P.HEARTH_AREA = 800   -- yards around the inn ...
P.HEARTH_AREA_MIN = 3 -- ... with at least this many pick-ups, objectives or turn-ins
P.LOG_FALLBACK = 40   -- assumed log size when the client does not report one: WoW Forever's log holds 40 (shown as an assumption)
P.FULL_LOG = 8        -- cost bonus for the turn-ins of the area with the most of them while the quest log is full
P.TURNIN_AREA = 500   -- yards: ready turn-ins this close together are one area
P.NEARLY_FULL_FREE = 5 -- free quest log slots (of the game's limit) at or below which turn-ins are favoured (35/40)
P.NEARLY_FULL = 1.0   -- cost bonus for every ready turn-in then: it wins over a new pick-up unless that is much nearer
P.EVENT_FIRST = 5    -- cost bonus for a step of a world event's quest: before the rest, after timed quests and escorts
P.TOGETHER = 0.75    -- cost bonus for a step with a quest a group member has in their log too (ctx.together)
P.CLASS_FIRST = 0.3  -- cost bonus for a step of a class quest (only some classes may take it): class quests often give
                     -- a new ability or a strong reward, so they get a slightly higher priority and win a close
                     -- call. About two levels lower (balanced) or a step 150 yards nearer: never a far trip.

local questLevel = U.QuestLevel
-- The level the route ranks a quest by. A found quest (a library book) has none: it can be done at any level and is
-- no fight, so it neither leads the route nor waits for a level: distance decides when it is picked up. The same for a
-- holiday's errands (Model:IsHolidayErrand), rated 60 whatever their required level.
local function routeLevel(model, q)
  if model:FoundAt(q) or model:IsHolidayErrand(q) then return nil end
  return questLevel(q)
end

-- Planning context

local Sim = {}
P._Sim = Sim -- for the tests
Sim.__index = Sim

P.HEARTH_OVERHEAD = 300 -- yards-equivalent for using the hearthstone: the cast and the loading screen (ranking only)

-- Travel with the hearthstone: a trip may start at the inn instead, when innOf() gives one ({ map, x, y, name }).
-- Wraps the travel graph; everything else is read through.
local function hearthProxy(travel, innOf)
  -- Objectives.Spot caches the chosen spot on the travel graph (spotCache). Through the stone the costs differ, so
  -- each inn gets its own cache; with no stone (used up in the plan, or none) the costs are the graph's own, and so
  -- is the cache.
  local caches = {}
  local proxy = setmetatable({}, { __index = function(_, k)
    if k ~= "spotCache" then return travel[k] end
    local h = innOf()
    if not h then
      if not travel.spotCache then travel.spotCache = setmetatable({}, { __mode = "k" }) end
      return travel.spotCache
    end
    if not caches[h] then caches[h] = setmetatable({}, { __mode = "k" }) end
    return caches[h]
  end })
  function proxy.Cost(_, a, b)
    local y, label = travel:Cost(a, b)
    local h = innOf()
    if h then
      local y2, l2 = travel:Cost(h, b)
      if y2 then
        y2 = y2 + P.HEARTH_OVERHEAD
        if not y or y2 < y then return y2, "hearth to " .. (h.name or "your inn") .. ", then " .. (l2 or "approx.") end
      end
    end
    return y, label
  end
  return proxy
end
-- In a plan: while the plan has not used the stone (ctx.hearth when the stone is ready).
local function withHearth(sim, travel)
  return hearthProxy(travel, function() return not sim.hearthUsed and sim.ctx.hearth or nil end)
end

local function newSim(model, ctx)
  local s = setmetatable({ model = model, ctx = ctx }, Sim)
  s.projected, s.projectedLog, s.projectedComplete, s.objDone = {}, {}, {}, {}
  s.pos = ctx.pos
  s.travel = ctx.hearth and ctx.travel and withHearth(s, ctx.travel) or ctx.travel
  s.w = Score.Preset(ctx.preset)
  s.preset = ctx.preset or "balanced"
  local cap = ctx.logMax
  s.logAssumed = cap == nil
  s.logMax = cap or P.LOG_FALLBACK
  s.cap = s.logMax - (ctx.logReserve or P.LOG_RESERVE)
  s.logCount = ctx.progress.logCount or 0
  s.objectives = {}
  s.points = { start = {}, ends = {} }
  s.haveItem, s.itemSources = {}, {}  -- quest-starting items the plan has collected; where such items come from
  s.fpTaken, s.innSet = {}, false     -- errands done in the plan
  s.booksOnly = ctx.booksOnly and true or false
  return s
end

-- Eligibility over the simulated state (the plan's pick-ups, turn-ins and finished objectives), with the same filters
-- as the route's own evaluation: your professions (skills) and the world events running (eventState).
local function simElig(self)
  local c = self.ctx
  return E.New({ model = self.model, progress = c.progress, level = c.level, raceId = c.raceId,
    classId = c.classId, faction = c.faction, include = c.include, ignored = c.ignored, ignoredZones = c.ignoredZones,
    ahead = c.ahead,
    skills = c.skills, eventState = c.eventState, carried = c.carried,
    projected = self.projected, projectedLog = self.projectedLog, projectedComplete = self.projectedComplete })
end
function Sim:Elig()
  if not self.elig then self.elig = simElig(self) end
  return self.elig
end
function Sim:Changed() self.elig = nil end

-- A quest of books only mode: a library book (a found quest) or one a librarian offers while you carry one.
function Sim:BookQuest(id)
  local q = self.model:Quest(id)
  return q ~= nil and (self.model:FoundAt(q) ~= nil or BBQ.Model.NEEDS_A_BOOK[id] == true)
end

function Sim:Objs(id)
  local o = self.objectives[id]
  if not o then
    o = O.For(self.model, self.model:Quest(id))
    self.objectives[id] = o
  end
  return o
end
function Sim:StartPoints(id)
  local p = self.points.start[id]
  if not p then
    p = self.model:StartPoints(self.model:Quest(id))
    self.points.start[id] = p
  end
  return p
end
function Sim:EndPoints(id)
  local p = self.points.ends[id]
  if not p then
    p = self.model:EndPoints(self.model:Quest(id))
    self.points.ends[id] = p
  end
  return p
end

-- Where the item that starts a quest comes from (Objectives.ItemSource), or nil and why not. Kept on the model too
-- (model._starterSources; it does not depend on where you are): its drop camps took 20 ms at every walking re-plan
-- (/bbq perf: about 14 ms a frame against a 4 ms slice).
function Sim:StarterSource(itemId, q)
  local cache = self.itemSources
  local e = cache[itemId]
  if e == nil then
    local level = questLevel(q)
    local kept = self.model._starterSources
    if not kept then
      kept = {}
      self.model._starterSources = kept
    end
    local mkey = itemId .. ":" .. tostring(level)
    e = kept[mkey]
    if e then
      cache[itemId] = e
      return e.src, e.why
    end
    local src = O.ItemSource(self.model, itemId, level, true)
    -- a drop: farmed where its creatures stand together, not at a lone spawn
    if #src.droppers > 0 and #src.objects == 0 and #src.vendors == 0 then src.points = O.FarmPoints(self.model, src.points, self.ctx.yield) end
    local why
    if O.RandomDrop(src) then
      why = "starts from an item that drops at random from many creatures"
    elseif #src.points == 0 and #src.rewards > 0 then
      local names = {}
      for _, r in ipairs(src.rewards) do
        local rq = self.model:Quest(r)
        names[#names + 1] = rq and rq.name or ("quest " .. r)
      end
      why = "starts from an item that is the reward of " .. P.ShortList(names)
    elseif #src.droppers == 0 and #src.objects == 0 and #src.vendors == 0 then
      why = "starts from an item you do not have yet; where it drops is not in the data"
    elseif #src.points == 0 then
      why = "starts from an item; where its source is found is not in the data"
    end
    e = why and { why = why } or { src = src }
    cache[itemId], kept[mkey] = e, e
  end
  return e.src, e.why
end

-- ctx.holdInside = { [questID] = dungeon name }: in the log, work waits for the dungeon (Sim:Tasks)
-- ctx.holdForRun = { [questID] = dungeon name }: dungeon quests in the log that wait for that dungeon's run
-- ctx.runOwn = { [questID] = true }: the run's own quests, only worked once the gathering is done (Candidates)
-- ctx.focus = { [questID] = true }: during a run only these count, on any map (DungeonRun.Chain)
-- ctx.scopeMaps: the route's maps when there's no run, nil = everywhere
function Sim:InScope(map, id)
  -- a timed quest you have taken is finished wherever it leads, run or not
  if id and map ~= nil and self:Timed(id) then return true end
  -- the log is full and the route's area cannot make room: the quests in the log count wherever they are (MakeRoom)
  if self.anywhere and id and map ~= nil and self:InLog(id) then return true end
  local f = self.ctx.focus
  if f then return map ~= nil and id ~= nil and f[id] == true end
  local s = self.ctx.scopeMaps
  if s == nil then return true end
  if map == nil then return false end
  if s[map] then return true end
  -- a running world event's own quests, on its maps (ctx.eventScope = { maps, quests }; Runtime's R.ScopeMaps)
  local e = self.ctx.eventScope
  return e ~= nil and id ~= nil and e.quests[id] == true and e.maps[map] == true
end

-- A ready turn-in close to you while the log is (nearly) full: handed in whatever the route's area. After the first
-- turn-in of a trip that made room (MakeRoom) the log has a free slot again; without this the next plan would go back
-- to the route's area and leave the others there.
function Sim:TurnInNearby(p)
  if self.logMax - self.logCount > P.NEARLY_FULL_FREE or not (self.pos and self.pos.x and self.pos.map == p.map) then return false end
  local d = BBQ.Geo.Straight(self.model, self.pos, p)
  return d ~= nil and d <= P.TURNIN_AREA
end

-- The log is full and the route's area has no quest step: every ready turn-in counts, wherever it is, and with none
-- ready the work of the quests in the log. A run or a class quest (ctx.focus) only leaves its own quests for this when
-- one of them waits for room. Returns the candidates (the given ones when there is nothing better).
function Sim:MakeRoom(cands)
  if self.logCount < self.cap or (self.ctx.focus and self.waitingForRoom == 0) then return cands end
  for _, c in ipairs(cands) do
    if c.kind ~= "flight" and c.kind ~= "sethearth" then return cands end
  end
  local waiting, lowest, lowestId = self.waitingForRoom, self.lowest, self.lowestId
  self.anywhere = true
  local wide = self:Candidates()
  self.anywhere = nil
  self.waitingForRoom = waiting
  local found = false
  for _, c in ipairs(wide) do
    if c.kind == "turnin" or c.kind == "work" then c.makesRoom, found = true, true end
  end
  if found then return wide end
  self.lowest, self.lowestId = lowest, lowestId
  return cands
end

-- Can the quest be picked up in the route's area (a giver there, or the item that starts it found there)?
function Sim:Reachable(id)
  if self.ctx.scopeMaps == nil and not self.ctx.focus then return true end
  for _, p in ipairs(self:StartPoints(id)) do
    if self:InScope(p.map, id) then return true end
  end
  local q = self.model:Quest(id)
  local starter = q and self.model:StarterItem(q)
  if starter then
    local src = self:StarterSource(starter, q)
    for _, p in ipairs(src and src.points or EMPTY) do
      if self:InScope(p.map, id) then return true end
    end
  end
  return false
end

-- Is what is left of a quest in the log in the route's area: its turn-in when it is complete, otherwise an open
-- objective (or, with no placed objective, its turn-in)? True without a scope.
function Sim:LogWorkInScope(id)
  if self.ctx.scopeMaps == nil and not self.ctx.focus then return true end
  if not self:Complete(id) then
    local placed = false
    for _, o in ipairs(self:Objs(id) or EMPTY) do
      if self:ObjectiveOpen(id, o) then
        local spot = O.Spot(self.model, self.travel, o, self.pos)
        if spot then
          placed = true
          if self:InScope(spot.map, id) then return true end
        end
      end
    end
    if placed then return false end
  end
  for _, p in ipairs(self:EndPoints(id)) do
    if self:InScope(p.map, id) then return true end
  end
  return false
end

-- can the route do anything for this quest: hand it in, or reach an open objective?
-- This Is Spinal Axe (96874, level 10) with only Rough Grinding Stone left has no step (crafted, no place in the data), but
-- still set the lowest open level to 10. then every quest of 20 and up scored the same, and a level-30 turn-in nearby
-- beat the level-23 quests
function Sim:LogRoutable(id)
  if self:Complete(id) then return #self:EndPoints(id) > 0 end
  for _, o in ipairs(self:Objs(id) or EMPTY) do
    if self:ObjectiveOpen(id, o) and O.Spot(self.model, self.travel, o, self.pos) then return true end
  end
  return false
end

-- The timed quest whose clock this quest in the log runs on: itself, or a timed quest in the log that needs an item
-- this one rewards (Finding the Antidote gives the Venomtail Antidote that Need for a Cure asks for). nil otherwise.
function Sim:TimedFor(id)
  if not self:InLog(id) then return nil end
  local t, model = self.ctx.timers, self.model
  local function timed(q) return (t and t[q]) or (model:Quest(q) or EMPTY).timeLimit end
  if timed(id) then return id end
  for _, tid in ipairs(self.logIds) do
    if tid ~= id and timed(tid) and self:InLog(tid) and not self:Complete(tid) then
      local tq = model:Quest(tid)
      for _, item in ipairs(tq and tq.objectives and tq.objectives.i or EMPTY) do
        local it = model:Item(item)
        for _, r in ipairs(it and it.questRewards or EMPTY) do
          if r == id then return tid end
        end
      end
    end
  end
  return nil
end
-- A timed quest in the (simulated) log: its clock runs. Timed per the game's quest timers (ctx.timers) or the data.
function Sim:Timed(id) return self:TimedFor(id) ~= nil end

-- An escort quest in the (simulated) log, not done and not failed: taking it starts the escort (Protect Kaya: Kaya
-- sets off at once), so its work goes first like a timed quest's, or the guide sends you off while they walk alone.
function Sim:EscortUnderway(id)
  if not self:InLog(id) or self:Complete(id) then return false end
  local e = self.ctx.progress:Entry(id)
  if e and e.failed then return false end
  local q = self.model:Quest(id)
  return q ~= nil and self.model:IsEscort(q)
end

-- An item objective whose item is the reward of another quest still in the (simulated) log: that quest, else nil.
function Sim:RewardFromLog(o)
  if o.kind ~= "item" or not o.id then return nil end
  local it = self.model:Item(o.id)
  for _, r in ipairs(it and it.questRewards or EMPTY) do
    if self:InLog(r) then return r end
  end
  return nil
end

-- A world event's quest (Model:Special "event" or "seasonal"). Only routed while its event runs and the setting for
-- it is on (Eligibility), so any such step is one you can do now.
function Sim:IsEvent(id)
  local cache = self.model.index.eventKind
  if not cache then
    cache = {}
    self.model.index.eventKind = cache
  end
  local v = cache[id]
  if v == nil then
    local q = self.model:Quest(id)
    local kind = q and self.model:Special(q)
    v = kind == "event" or kind == "seasonal"
    cache[id] = v
  end
  return v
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

-- An item in your bags, or collected earlier in the plan.
function Sim:HasItem(item)
  return self.haveItem[item] or (self.ctx.hasItem and self.ctx.hasItem(item)) or false
end

-- How many of an item you have (bags and bank; ctx.itemCount), or nil when the context cannot count.
function Sim:ItemCount(item)
  return self.ctx.itemCount and self.ctx.itemCount(item) or nil
end

-- do I have enough of an item to get first (o.need: five Samophlange Manual Pages), or collected earlier in the plan?
-- without a count, one in the bags is enough
-- how many are still needed: Model.SOURCE_COUNTS. for ones used a piece at a time (Model.SOURCE_EACH, Dwarven Digging's
-- picks) only what the quest's other objectives still lack
function Sim:SourceNeed(o)
  local need = o.need or 1
  local p = self.ctx.progress
  if need <= 1 or not BBQ.Model.SOURCE_EACH[o.id] or not (p.Entry and p:Entry(o.quest)) then return need end
  local left = 0
  for _, x in ipairs(self:Objs(o.quest)) do
    if not x.source and not x.made then
      local done = O.Done(p, o.quest, x)
      if done == nil then return need end
      if done ~= true then
        local have, of = p:ObjectiveCount(o.quest, x.name)
        left = left + ((have and of) and math.max(of - have, 0) or 1)
      end
    end
  end
  return math.min(need, left)
end

-- Whether a made item (Objectives.For: made) is made already: in your bags, or, when the log wants several (Morrowgrain
-- Research: 10 Morrowgrain; Fetch 'n' Fletch: 20 spears), once the log has them all. One in your bags is not enough.
function Sim:MadeHeld(id, o)
  local have, need = self.ctx.progress:ObjectiveCount(id, o.name)
  if have and need and need > 1 then return have >= need end
  return self:HasItem(o.id)
end

function Sim:HasSource(o)
  if self.haveItem[o.id] then return true end
  local need = self:SourceNeed(o)
  local n = need > 1 and self:ItemCount(o.id)
  if n then return n >= need end
  return self:HasItem(o.id)
end

-- For an objective that is the reward of an NPC's quest: the first item that quest asks for which you do not carry
-- and the data has no place for (nil when there is none).
function Sim:MissingHandIn(o)
  if not o.rewardQuest then return nil end
  for _, item in ipairs(O.HandIns(self.model, o)) do
    if not self:HasItem(item) and not O.Placeable(self.model, item) then return item end
  end
  return nil
end

function Sim:ObjectiveOpen(id, o)
  if self.objDone[id] and self.objDone[id][o.idx] then return false end
  -- an item made from bought ones: no trip of its own (it is made from them and used at the quest's object). One that
  -- is the objective itself (o.combine: the Samophlange Manual) is made where you stand, once you hold the items to
  -- make it from (or got them earlier in the plan) and while you do not hold it yet.
  if o.made then
    if not o.combine or self:MadeHeld(id, o) or O.Done(self.ctx.progress, id, o) == true then return false end
    for _, x in ipairs(self:Objs(id)) do
      if x.source and not (self:HasSource(x) or (self.objDone[id] and self.objDone[id][x.idx])) then return false end
    end
    return true
  end
  -- an item to get first (Objectives.For, source): done once it is in your bags, once what it is made into is (all of
  -- it, Sim:MadeHeld), or once the quest's other objectives are done
  if o.source then
    if self:HasSource(o) then return false end
    local rest, open = false, false
    for _, x in ipairs(self:Objs(id)) do
      if x.made and self:MadeHeld(id, x) then return false end
      if not x.source and not x.made then
        rest = true
        if O.Done(self.ctx.progress, id, x) ~= true then open = true end
      end
    end
    return not rest or open
  end
  -- a found quest's item already in your bags (or collected earlier in the plan): nothing left to do but hand it in
  if o.kind == "item" and self:HasItem(o.id) then
    local _, fi = self.model:FoundAt(self.model:Quest(id))
    if fi == o.id then return false end
  end
  -- not part of the quest in this game (the log lists the rest, and not this one)
  self.unlisted = self.unlisted or {}
  local u = self.unlisted[id]
  if u == nil then
    u = O.Unlisted(self.ctx.progress, id, self:Objs(id)) or false
    self.unlisted[id] = u
  end
  if u and u[o.idx] then return false end
  return O.Done(self.ctx.progress, id, o) ~= true
end

-- A quest offered only while you carry a library book (Model.NEEDS_A_BOOK): one in your bags, or picked up earlier in
-- the plan. True for every other quest.
function Sim:HasBookFor(q)
  local books = self.model:BooksFor(q)
  if not books then return true end
  for item in pairs(books) do
    if self:HasItem(item) then return true end
  end
  return false
end

function Sim:Cost(loc)
  if not self.pos then return nil, "your position is unknown" end
  return self.travel:Cost(self.pos, loc)
end

-- Candidates

-- Is all that is left of a work area items that hardly ever drop (Objectives.RareDrop)? The best chance among them, or
-- nil. Such work waits for everything else: a hundred kills for one of Chapter I's pages, which also drop while you do
-- the zone's other quests. Timed quests and escorts never wait.
function Sim:RareWork(cl)
  local best
  for _, t in ipairs(cl.tasks) do
    local r = O.RareDrop(self.model, t.obj)
    if not r then return nil end
    best = math.max(best or r, r)
  end
  for _, id in ipairs(cl.quests) do
    if self:TimedFor(id) or self:EscortUnderway(id) then return nil end
  end
  return best
end

-- Open objective tasks of quests in the simulated log: { quest, obj, spot }; and notes for work that cannot be placed.
function Sim:Tasks(notes)
  local tasks = {}
  for _, id in ipairs(self.logIds) do
    if self:InLog(id) and not self:Complete(id) then
      -- a quest in your log is routed whatever its kind: you took it, so the settings for new quests do not apply
      local q = self.model:Quest(id)
      local any = false
      if self.ctx.yield then self.ctx.yield() end
      local held = self.ctx.holdInside and self.ctx.holdInside[id]
      if held then
        -- a dungeon quest you can also do outside (Deviate Hides), on a run before you have been in there: done
        -- inside first, so no outside work yet (what is left after the dungeon is routed then)
        any = true
        if notes then notes[id] = "done inside " .. held .. " first; what is left after it is routed outside" end
      end
      local waits = not held and self.ctx.holdForRun and self.ctx.holdForRun[id]
      if waits then
        -- a dungeon quest in the log, no run of its dungeon going: its work waits for the run
        held, any = waits, true
        if notes then notes[id] = "done on a " .. waits .. " run (/bbq dungeon)" end
      end
      -- items to get first (Traditions of the Bluff's four): the rest of the quest waits until they are all got
      local buying = false
      for _, o in ipairs((q and not held) and self:Objs(id) or EMPTY) do
        if o.source and self:ObjectiveOpen(id, o) then
          buying = true
          break
        end
      end
      for _, o in ipairs((q and not held) and self:Objs(id) or EMPTY) do
        local from = self:RewardFromLog(o)
        if buying and not o.source and self:ObjectiveOpen(id, o) then
          any = true
          if notes then notes[id] = notes[id] or "get the items it needs first" end
        elseif from and self:ObjectiveOpen(id, o) then
          -- the item is the reward of another quest in the log: that quest's steps get it (no trip for it here)
          any = true
          if notes then
            local fq = self.model:Quest(from)
            notes[id] = notes[id] or ("the item comes from turning in " .. (fq and fq.name or from))
          end
        elseif self:ObjectiveOpen(id, o) and self:MissingHandIn(o) then
          -- the reward of an NPC's quest for an item you do not carry and the data cannot place (Pixel's Warsong Saw
          -- Blades, for a Deadly Blunderbuss): no trip; planned again once it is in your bags
          any = true
          if notes then
            local it = self.model:Item(self:MissingHandIn(o))
            notes[id] = notes[id] or ("needs a " .. (it and it.name or "?") .. " you do not carry, to trade for " .. (o.name or "?"))
          end
        elseif self:ObjectiveOpen(id, o) then
          any = true
          local spot = O.Spot(self.model, self.travel, o, self.pos, self.ctx.yield)
          if o.combine and not o.atObject and self.pos and self.pos.map then
            spot = { map = self.pos.map, x = self.pos.x, y = self.pos.y, n = 1, yards = 0 }
          end
          if spot and self:InScope(spot.map, id) then
            local have, need = self.ctx.progress:ObjectiveCount(id, o.name)
            -- an item to get first has no log line (the made item's line is not its count): what you hold of it
            if o.source then
              have, need = nil, nil
              local n = self:ItemCount(o.id)
              local want = self:SourceNeed(o)
              if n then have, need = math.min(n, want), want end
            end
            if o.marker and self.ctx.progress.LineAt then
              local _
              _, have, need = self.ctx.progress:LineAt(id, o.idx)
            end
            if not have and o.useName then have, need = self.ctx.progress:ObjectiveCount(id, o.useName) end
            -- one objective, worded differently in the log ("Gaea seed planted: 4/10"): its only line's count
            if not have and #self:Objs(id) == 1 then have, need = self.ctx.progress:OnlyCount(id) end
            local task = { quest = id, obj = o, spot = spot, have = have, need = need }
            if o.verb == "giver" or o.kind == "explore" then task.logText = self.ctx.progress:LineText(id, o.name) end
            -- a marker: the log's own words for its line ("Northern vial placed")
            if o.marker then
              local e = self.ctx.progress:Entry(id)
              local l = e and (e.objectives or EMPTY)[o.idx]
              local t = l and type(l.text) == "string" and l.text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
              if t and t ~= "" then task.logText = t end
            end
            tasks[#tasks + 1] = task
          elseif notes then
            notes[id] = notes[id] or ((spot and (self.ctx.focus and "not part of the dungeon run" or "objectives outside the selected zones"))
              or "objective location unknown")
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
    if self:InLog(id) and self:Complete(id) and (not self.booksOnly or self.anywhere or self:BookQuest(id)) then
      local p, y, label = O.Nearest(self.travel, self:EndPoints(id), self.pos, ctx.yield)
      local inArea = p and self:InScope(p.map, id)
      if inArea or (p and self:TurnInNearby(p)) then
        cands[#cands + 1] = { kind = "turnin", key = "turnin:" .. id, quests = { id }, loc = p, who = p.who, yards = y, label = label,
          makesRoom = not inArea or nil }
      elseif notes then
        notes[id] = p and (self.ctx.focus and "not part of the dungeon run"
          or ("turn in to " .. (p.who or "?") .. " in " .. self.model:MapName(p.map) .. "; routed when you are there"))
          or "turn-in location unknown"
      end
    end
  end
  -- work areas
  local tasks = self:Tasks(notes)
  if self.booksOnly then
    local kept = {}
    for _, t in ipairs(tasks) do
      if self:BookQuest(t.quest) then kept[#kept + 1] = t end
    end
    tasks = kept
  end
  self.tasks = tasks
  local pause = ctx.yield
  for _, cl in ipairs(C.Build(model, tasks)) do
    if pause then pause() end
    local loc = { map = cl.map, x = cl.x, y = cl.y }
    local y, label = self:Cost(loc)
    local rare = self:RareWork(cl)
    cands[#cands + 1] = { kind = "work", key = cl.key, quests = cl.quests, loc = loc, cluster = cl, yards = y, label = label,
      rare = rare and true or nil, rareDrop = rare }
  end
  -- pick-ups: available (in the simulation), in scope, in the level band, with room in the log
  local open = {}
  local elig = self:Elig()
  local lowest, lowestId
  for i, id in ipairs(self.pool) do
    if pause then pause() end -- it yields only once the slice is spent (every 100 quests was 30 ms)
    -- a focused route (the next zone, a run) picks up only its own quests (Sim:InScope): the rest are not weighed or
    -- placed (with the level band off for a focus, every available quest was: 8542 pauses)
    if ctx.focus and not ctx.focus[id] then
      -- left out
    elseif not self:InLog(id) and not self.projected[id] and (not self.booksOnly or self:BookQuest(id)) then
      local st, info = elig:Classify(id)
      if st == "available" then
        local q = model:Quest(id)
        local lvl = routeLevel(model, q)
        local inRange = (not ctx.levelMin or not lvl or lvl >= ctx.levelMin) and (not ctx.levelMax or not lvl or lvl <= ctx.levelMax)
        -- Leveling (beta): not a quest far below you that leads to nothing better (Leveling.lua); a run takes its chain
        if inRange and self.w.leveling and ctx.level and not ctx.focus and BBQ.Leveling then
          local share = BBQ.Leveling.Skip(model, id, ctx.level)
          if share then
            inRange = false
            if notes then
              notes[id] = string.format("the leveling route skips it: %d%% of its experience at your level", math.floor(share * 100 + 0.5))
            end
          end
        end
        if inRange then
          open[#open + 1] = { id = id, q = q, info = info, lvl = lvl }
          -- the lowest open level counts only quests picked up in the route's area: a level-1 quest in a zone far away
          -- would otherwise pull the level band down and hide the zone's own quests
          if lvl and (not lowest or lvl < lowest) and self:Reachable(id) then lowest, lowestId = lvl, id end
        end
      end
    end
  end
  for _, id in ipairs(self.logIds) do
    if pause then pause() end
    -- a quest in the log counts only when what is left of it is in the route's area: a level-10 turn-in in another
    -- zone would otherwise hide every quest of this zone above 10 + band (and the next-zone suggestion, which has no
    -- band, would send you back and forth between two zones)
    if self:InLog(id) and self:LogWorkInScope(id) and self:LogRoutable(id) then
      local q = model:Quest(id)
      local lvl = q and routeLevel(model, q)
      if lvl and (not lowest or lvl < lowest) then lowest, lowestId = lvl, id end
    end
  end
  self.lowest, self.lowestId = lowest, lowestId
  local band = self.w.band
  local room = self.logCount < self.cap
  self.waitingForRoom = 0
  -- library books you carry now (bags or bank): from P.BOOK_RUN on, the route takes them all to the librarian first,
  -- whatever the route's area. Counted once, at the start of the plan.
  -- In books only mode they are counted at every step, books the plan picks up included, from ctx.bookRunAt on.
  if self.booksHeld == nil or self.booksOnly then
    local n = 0
    for _, e in ipairs(open) do
      if pause then pause() end
      local found, fitem = model:FoundAt(e.q)
      if found and (self.booksOnly and self:HasItem(fitem) or (ctx.hasItem and ctx.hasItem(fitem))) then n = n + 1 end
    end
    self.booksHeld = n
    self.bookRun = n >= (self.booksOnly and (ctx.bookRunAt or P.BOOKS_AT) or P.BOOK_RUN)
  end
  local waitBooks = false -- books only: a hand-in waits while there are books to get (see below)
  for i, e in ipairs(open) do
    if pause then pause() end
    if ctx.focus or not e.lvl or not lowest or e.lvl <= lowest + band then -- a run takes its whole chain
      local starter = e.info and e.info.starter
      local found, fitem = model:FoundAt(e.q)
      if found then
        -- a library book: first get it where it lies (no quest yet, no log slot), then bring it to the giver, who
        -- gives the quest and takes it at once
        if not self:HasItem(fitem) then
          -- only in the zone you are doing quests in, whatever the route's area: never a trip for a book. Not
          -- during a dungeon run.
          local here, elsewhere = {}, nil
          for _, fp in ipairs(model:FoundPoints(e.q)) do
            -- books only: wherever it lies, the nearest copy by travel
            if self.booksOnly or (self.pos and fp.map == self.pos.map) then
              here[#here + 1] = fp
            else
              elsewhere = elsewhere or fp
            end
          end
          local p, y, label
          if #here > 0 and not ctx.focus then p, y, label = O.Nearest(self.travel, here, self.pos, pause) end
          if not p and notes and elsewhere then
            notes[e.id] = string.format("the book lies in %s: picked up while you do quests there",
              model:MapName(elsewhere.map) or "?")
          end
          -- not in a zone far above you (Undead Potatoes once sent a level 36 to Western Plaguelands)
          local zl = p and ctx.level and model:ZoneLevel(p.map, pause)
          local high = zl and zl > ctx.level + P.BOOK_LEVEL_GAP or nil
          if high and not self.booksOnly then
            if notes then
              notes[e.id] = string.format("the book lies in %s, a zone for about level %d: routed from level %d",
                model:MapName(p.map) or "?", zl, zl - P.BOOK_LEVEL_GAP)
            end
          elseif p then
            -- in the other faction's town (Ironforge or Sentinel Hill for the Horde, Orgrimmar for the Alliance): only
            -- when nothing else is left, like a rare drop
            local enemy = model:EnemyTown(p, ctx.faction) and true or nil
            -- only while you quest near it (P.BOOK_NEAR from where the route is at that point); one across the zone
            -- waits until nothing else is left in the zone, and is then picked up before the route leaves it
            -- (zoneLast)
            local far = not self.booksOnly and not (y and y <= P.BOOK_NEAR) or nil
            if far and notes and not enemy then
              notes[e.id] = "the book is not near your quests: picked up when the route passes it, or before you leave the zone"
            end
            cands[#cands + 1] = { kind = "getitem", key = "getitem:" .. e.id, quests = { e.id }, item = fitem, found = true,
              loc = p, who = p.who, yards = y, label = label, rare = enemy, enemyCity = enemy,
              zoneLast = (far and not enemy) or nil,
              highZone = high and { level = zl, map = p.map, name = model:MapName(p.map) } or nil }
          end
        else
          local p, y, label = O.Nearest(self.travel, self:StartPoints(e.id), self.pos, pause)
          -- with P.BOOK_RUN books or more, to the librarian wherever he is
          local reach = p and (self.bookRun and not ctx.focus or self:InScope(p.map, e.id))
          -- books only: at the librarian once you carry enough books, when you are in his city, or when no book is
          -- left to get
          local wait = self.booksOnly and p and not self.bookRun and not (self.pos and self.pos.map == p.map) or nil
          if reach and room then
            if wait then waitBooks = true end
            cands[#cands + 1] = { kind = "pickup", key = "pickup:" .. e.id, quests = { e.id }, item = fitem, found = true,
              loc = p, who = p.who, yards = y, label = label, bookRun = self.bookRun or nil, bookWait = wait }
          elseif reach then
            self.waitingForRoom = self.waitingForRoom + 1
          elseif notes then
            local it = model:Item(fitem)
            notes[e.id] = p and string.format("bring %s to %s in %s; routed when you are there", it and it.name or "the item",
              p.who or "?", model:MapName(p.map)) or "where to bring it is not in the data"
          end
        end
      elseif starter and not self:HasItem(starter) then
        -- go where the item drops or lies; the step ends with the quest started from the item
        local src, why = self:StarterSource(starter, e.q)
        local spot = src and O.Spot(model, self.travel, src, self.pos, pause)
        if spot and self:InScope(spot.map, e.id) and room then
          cands[#cands + 1] = { kind = "getitem", key = "getitem:" .. e.id, quests = { e.id }, starter = starter,
            loc = { map = spot.map, x = spot.x, y = spot.y }, yards = spot.yards, label = spot.label,
            source = O.SourceNames(model, src, spot), rare = model:RareStarter(starter) or nil }
        elseif spot and self:InScope(spot.map, e.id) then
          self.waitingForRoom = self.waitingForRoom + 1
        elseif notes then
          notes[e.id] = why or (spot and "starts from an item found outside the selected zones")
            or "starts from an item; where it drops is not in the data"
        end
      elseif not self:HasBookFor(e.q) then
        -- Friend of the Library: the librarian offers it only while you carry one of his books (and the quests of
        -- FOREVER_NEEDS_ITEM, their item)
        if notes then
          local need = BBQ.FOREVER_NEEDS_ITEM and BBQ.FOREVER_NEEDS_ITEM[e.id]
          notes[e.id] = need and need.note or "offered only while you carry a library book; bring one first"
        end
      elseif not room then
        -- only the ones the route would pick up: a quest of another zone does not wait for room
        if starter and self:InScope(self.pos and self.pos.map, e.id) or not starter and self:Reachable(e.id) then
          self.waitingForRoom = self.waitingForRoom + 1
        end
      else
        local p, y, label
        if starter then
          p, y, label = self.pos, 0, "use the item in your bags"
        else
          p, y, label = O.Nearest(self.travel, self:StartPoints(e.id), self.pos, pause)
        end
        if p and self:InScope(p.map, e.id) then
          cands[#cands + 1] = { kind = "pickup", key = "pickup:" .. e.id, quests = { e.id }, loc = p, who = p.who, yards = y, label = label, starter = starter }
        end
      end
    end
  end
  if waitBooks then
    local toGet = false
    for _, c in ipairs(cands) do
      if c.kind == "getitem" and c.found and not c.rare then
        toGet = true
        break
      end
    end
    if toGet then
      local kept = {}
      for _, c in ipairs(cands) do
        if not c.bookWait then kept[#kept + 1] = c end
      end
      cands = kept
    end
  end
  -- a dungeon run gathers first (ctx.runOwn = { [id] = true }, the dungeon's own quests): their work waits while the
  -- route still picks up a quest or does a quest of a chain that leads to one (all of Wailing Caverns' quests are
  -- picked up before any of them is worked). Their turn-ins and chain work stay.
  local own = ctx.runOwn
  if own then
    local gathering = false
    for _, c in ipairs(cands) do
      if c.kind == "pickup" or c.kind == "getitem" then
        gathering = true
        break
      end
      for _, id in ipairs(c.quests or EMPTY) do
        if not own[id] then gathering = true end
      end
      if gathering then break end
    end
    if gathering then
      local kept = {}
      for _, c in ipairs(cands) do
        local ownWork = c.kind == "work"
        if ownWork then
          for _, id in ipairs(c.quests) do
            if not own[id] then ownWork = false end
          end
        end
        if not ownWork then kept[#kept + 1] = c end
      end
      cands = kept
    end
  end
  -- a library book far from your quests (zoneLast): while the zone has anything else, that first; once it has
  -- nothing else, the book before any other zone
  local zoneLast, inZone = false, false
  for _, c in ipairs(cands) do
    if c.zoneLast then
      zoneLast = true
    elseif not c.rare and self.pos and c.loc and c.loc.map == self.pos.map then
      inZone = true
    end
  end
  if zoneLast then
    local kept = {}
    for _, c in ipairs(cands) do
      if c.rare or (inZone and not c.zoneLast) or (not inZone and c.zoneLast) then kept[#kept + 1] = c end
    end
    cands = kept
  end
  -- a rare quest-starting drop (Model.RARE_STARTERS), work with nothing but rare drops left (Sim:RareWork), or a library book in the other faction's capital: only when
  -- there is nothing else to do (Runtime also waits while another zone has quests)
  local other, rare = false, false
  for _, c in ipairs(cands) do
    if c.rare then
      rare = true
    else
      other = true
    end
  end
  if rare and other then
    local kept = {}
    for _, c in ipairs(cands) do
      if not c.rare then
        kept[#kept + 1] = c
      elseif c.rareDrop and notes then
        for _, id in ipairs(c.quests) do
          notes[id] = string.format("a rare drop (about %s of kills): it may drop while you do your other quests; routed when those are done",
            BBQ.DropRates.Text(c.rareDrop))
        end
      end
    end
    cands = kept
  end
  self:Errands(cands)
  return cands
end

-- errands: a flight point nearby I don't have yet, or a new inn when the work has moved far from my hearthstone's
--   ctx.flightNodes: { id, name, map, x, y, factions } (Data/Travel.lua)
--   ctx.knownFlights: { [id] = true }, nil = unknown, so no flight point errands
--   ctx.inns: { {id, name, map, x, y} } of my faction
--   ctx.bind: { map, x, y, name }, where the hearthstone goes. nil = unknown, so no inn errands
--   ctx.declined: { [key] = true }, skipped ones
--   ctx.pinned: { [key] = true }, suggested before. these stay whatever the distance or map until done or skipped, and
--     P.Plan puts them first (Sim:Pinned)
function Sim:Errands(cands)
  local ctx, model, pos = self.ctx, self.model, self.pos
  if not (pos and pos.map and pos.x) then return end
  local G = BBQ.Geo
  local declined = ctx.declined or EMPTY
  local pinned = ctx.pinned or EMPTY
  if ctx.flightNodes and ctx.knownFlights then
    local letter = ctx.faction == "Alliance" and "A" or "H"
    for _, f in ipairs(ctx.flightNodes) do
      local id = f[1]
      local key = "flight:" .. id
      if (f[3] == pos.map or pinned[key]) and (f[6] or ""):find(letter, 1, true) and not ctx.knownFlights[id]
        and not self.fpTaken[id] and not declined[key] then
        local loc = { map = f[3], x = f[4], y = f[5] }
        local d = G.Straight(model, pos, loc)
        if (d and d <= P.FP_NEAR) or pinned[key] then
          local y, label = self:Cost(loc)
          cands[#cands + 1] = { kind = "flight", key = key, quests = {}, loc = loc, yards = y or d, label = label,
                                fp = id, place = f[2], pinned = pinned[key] }
        end
      end
    end
  end
  local bind = ctx.bind
  if ctx.inns and bind and bind.map and not self.innSet then
    for _, inn in ipairs(ctx.inns) do
      local key = "inn:" .. inn.id
      if (inn.map == pos.map or pinned[key]) and not declined[key] then
        local loc = { map = inn.map, x = inn.x, y = inn.y }
        local d = G.Straight(model, pos, loc)
        local far = bind.map ~= inn.map or (G.Straight(model, bind, loc) or math.huge) > P.HEARTH_MOVE
        if far and pinned[key] then
          local y, label = self:Cost(loc)
          cands[#cands + 1] = { kind = "sethearth", key = key, quests = {}, loc = loc, yards = y or d, label = label,
                                who = inn.name, inn = inn.id, pinned = true }
        elseif d and d <= P.INN_NEAR and far then
          -- only where there is work to come back to: pick-ups, objectives or turn-ins around the inn
          local around = 0
          for _, c in ipairs(cands) do
            if (c.kind == "pickup" or c.kind == "work" or c.kind == "turnin") and c.loc and c.loc.map == inn.map then
              local dc = G.Straight(model, c.loc, loc)
              if dc and dc <= P.HEARTH_AREA then around = around + 1 end
            end
          end
          if around >= P.HEARTH_AREA_MIN then
            local y, label = self:Cost(loc)
            cands[#cands + 1] = { kind = "sethearth", key = key, quests = {}, loc = loc, yards = y or d, label = label,
                                  who = inn.name, inn = inn.id, around = around }
          end
        end
      end
    end
  end
end

-- Scoring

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
  -- try the turn-in, then put the simulated state back as it was (a quest picked up earlier in the plan stays in the
  -- simulated log; clearing it made the plan pick the same quest up again)
  local wasProjected, wasLog = self.projected[id], self.projectedLog[id]
  self.projected[id] = true
  self.projectedLog[id] = false
  local probe = simElig(self)
  for _, f in ipairs(self.model:RequiredBy(id)) do
    local st = probe:Classify(f)
    if st == "available" or st == "blocked_level" then out[#out + 1] = f end
  end
  self.projected[id] = wasProjected
  self.projectedLog[id] = wasLog
  table.sort(out)
  return out
end

function Sim:Score(c, cands, stepIndex)
  local model, ctx = self.model, self.ctx
  if c.kind == "flight" or c.kind == "sethearth" then
    -- an errand on the way: the walk there, minus the same bonus a book on the way gets
    c.terms = { L = 0, T = Score.Travel(c.yards, self.w.half), D = 0, S = 0, B = 0, C = 0, St = 0 }
    c.cost = Score.Combine(c.terms, self.w) - P.FOUND_HERE
    return
  end
  local lvl, elite, found
  for _, id in ipairs(c.quests) do
    local q = model:Quest(id)
    local l = q and routeLevel(model, q)
    if l and (not lvl or l < lvl) then lvl = l end
    if q and not l and model:FoundAt(q) then found = true end
    local _, flags = model:Special(q, ctx.faction)
    if flags.elite then elite = true end
  end
  local t = { L = (found and not lvl) and 0 or Score.Level(lvl, self.lowest), T = Score.Travel(c.yards, self.w.half), D = Score.Difficulty(lvl, ctx.level, elite),
              S = 0, B = 0, C = 0, St = 0, unknown = c.yards == nil and self.pos ~= nil }
  if c.kind == "work" then
    t.S = Score.Shared(#c.quests)
  elseif c.kind == "pickup" or c.kind == "getitem" then
    local n, with = self:SharedWithLog(c.quests[1])
    c.sharedWith = with
    t.S = Score.Shared(n > 0 and (1 + math.min(n, 3)) or 1)
    local fu = model:RequiredBy(c.quests[1])
    t.C = 0.3 * Score.Chain(#fu)
  else
    c.unlocks = self:FollowUps(c.quests[1])
    t.C = Score.Chain(#c.unlocks)
  end
  if c.kind == "pickup" or c.kind == "turnin" then
    local k = 0
    for _, o in ipairs(cands) do
      if o ~= c and (o.kind == "pickup" or o.kind == "turnin") and o.loc.map == c.loc.map then
        local d = BBQ.Geo.Straight(model, o.loc, c.loc)
        if d and d <= (c.kind == "turnin" and P.BATCH_NEAR or P.HUB) then k = k + 1 end
      end
    end
    c.batch = k
    t.B = Score.Batch(k)
  end
  local prev = ctx.prev
  if prev and prev.keys then
    if prev.keys[stepIndex] == c.key then
      t.St = 1
    elseif prev.set and prev.set[c.key] then
      t.St = 0.5
    end
  end
  -- Leveling (beta): the experience the action's quests bring (Leveling.lua), against a typical quest of your level; a
  -- pickup's for the walk it commits you to (Leveling.Efficiency)
  if self.w.wX and BBQ.Leveling then
    local v
    for _, id in ipairs(c.quests) do
      local x = BBQ.Leveling.Value(model, id, ctx.level or 1)
      if x and (c.kind == "pickup" or c.kind == "getitem") then x = x * BBQ.Leveling.Efficiency(model, id) end
      -- a quest you have taken is done either way: its work and turn-in count in full, so the route finishes the log
      -- nearby before walking off for new quests (and back again)
      if (c.kind == "work" or c.kind == "turnin") and ctx.progress and ctx.progress:InLog(id) then
        x = math.max(x or 0, BBQ.Leveling.COMMITTED)
      end
      if x then v = (v or 0) + x end
    end
    t.X = Score.XP(v)
    c.xp = v
  end
  c.level, c.terms, c.found = lvl, t, found and not lvl
  c.cost = Score.Combine(t, self.w)
  -- books only: the nearest first, whatever the preset (travel only; the bonuses below still apply)
  if self.booksOnly then c.cost = U.Round(t.T + (t.unknown and Score.UNKNOWN_ROUTE or 0), 6) end
  -- a timed quest you have taken: its objectives and turn-in before anything else
  if c.kind == "work" or c.kind == "turnin" then
    for _, id in ipairs(c.quests) do
      local tid = self:TimedFor(id)
      if tid then
        c.cost = c.cost - P.TIMED_FIRST
        c.timed, c.timedVia = tid, id
        break
      end
    end
  end
  -- an escort under way: its objective before anything else (the turn-in can wait; the escort cannot)
  if c.kind == "work" and not c.timed then
    for _, id in ipairs(c.quests) do
      if self:EscortUnderway(id) then
        c.cost = c.cost - P.TIMED_FIRST
        c.escort = id
        break
      end
    end
  end
  -- a book right where you stand is one click: take it now rather than walk away and come back
  if c.found and c.kind == "getitem" and c.yards and c.yards <= P.HUB then
    c.cost = c.cost - P.FOUND_HERE
    c.here = true
  end
  -- P.BOOK_RUN books or more: hand them in first (timed quests and escorts still lead)
  if c.bookRun and c.kind == "pickup" and not c.timed and not c.escort then c.cost = c.cost - P.BOOK_RUN_FIRST end
  -- Friend of the Library before the book it needs is handed in (the librarian takes the book at once)
  if c.kind == "pickup" and self.model:BooksFor(model:Quest(c.quests[1])) then c.cost = c.cost - P.FOUND_HERE end
  -- a world event's quest (seasonal or event, routed only while the event runs and its setting is on): before the
  -- rest, while it is up; timed quests and escorts still come first
  if c.kind ~= "flight" and c.kind ~= "sethearth" then
    for _, id in ipairs(c.quests or EMPTY) do
      if self:IsEvent(id) then
        c.cost = c.cost - P.EVENT_FIRST
        c.event = id
        break
      end
    end
  end
  -- a class quest (ClassRun.IsClass: a class mask or a class QuestSort): a little ahead of the rest
  if c.kind ~= "flight" and c.kind ~= "sethearth" and BBQ.ClassRun then
    for _, id in ipairs(c.quests or EMPTY) do
      local q = model:Quest(id)
      if BBQ.ClassRun.IsClass(q) then
        c.cost = c.cost - P.CLASS_FIRST
        c.classQuest = id
        break
      end
    end
  end
  -- playing together: a quest a group member has too goes before the rest, so you do it at the same time
  local tg = ctx.together
  if tg then
    for _, id in ipairs(c.quests) do
      if tg[id] then
        c.cost = c.cost - P.TOGETHER
        c.together = { id = id, names = tg[id] }
        break
      end
    end
  end
end

-- Explanation lines for a chosen step.
function Sim:Why(c)
  local model, out = self.model, {}
  if c.kind == "flight" then
    out[#out + 1] = c.pinned and "a flight point you have not discovered yet: talk to the flight master once"
      or "a flight point you have not discovered yet, close by: talk to the flight master once"
    out[#out + 1] = "(already have it? open any flight master's map once so the guide knows which you have)"
    if c.yards then out[#out + 1] = string.format("about %d yards, %s", math.floor(c.yards + 0.5), c.label or "approx.") end
    if c.pinned then out[#out + 1] = "stays first until you have it, or skip it" end
    return out
  elseif c.kind == "sethearth" then
    local b = self.ctx.bind
    if c.around then
      out[#out + 1] = string.format("your hearthstone is set to %s, far from here; %d pick-ups, objectives and turn-ins are around this inn",
        b and b.name or "another inn", c.around)
    else
      out[#out + 1] = string.format("your hearthstone is set to %s, far from this inn", b and b.name or "another inn")
    end
    out[#out + 1] = "talk to the innkeeper and choose \"Make this inn your home\""
    if c.yards then out[#out + 1] = string.format("about %d yards, %s", math.floor(c.yards + 0.5), c.label or "approx.") end
    if c.pinned then out[#out + 1] = "stays first until it is your home, or skip it" end
    return out
  end
  if c.forced then out[#out + 1] = c.forced end
  if c.onTheWay then
    local q = model:Quest(c.onTheWay)
    out[#out + 1] = "on the way to turning in " .. (q and q.name or c.onTheWay) .. ": one more quest to hand in while your log is (nearly) full"
  end
  if c.together then
    local q = model:Quest(c.together.id)
    out[#out + 1] = string.format("%s %s %s too: do it together", BBQ.Together.Names(c.together.names),
      #c.together.names > 1 and "have" or "has", q and q.name or "this quest")
  end
  if c.nearlyFull and not c.fullLog then
    out[#out + 1] = string.format("your quest log is nearly full (%d of %d): turn-ins first", c.nearlyFull, self.logMax)
  end
  if c.fullLog then
    out[#out + 1] = c.fullLogFull
      and string.format("your quest log is full: the most quests to turn in are around here (%d); each turn-in makes room", c.fullLog)
      or string.format("making room in your quest log: %d to turn in around here", c.fullLog)
  end
  if c.timed and c.timedVia ~= c.timed then
    local tq, vq = model:Quest(c.timed), model:Quest(c.timedVia)
    out[#out + 1] = string.format("needed for the timed quest %s: %s gives the item it asks for",
      tq and tq.name or c.timed, vq and vq.name or c.timedVia)
  elseif c.timed and self.ctx.itemTimers and self.ctx.itemTimers[c.timed] then
    local it = model:Item(self.ctx.itemTimers[c.timed].item)
    out[#out + 1] = string.format("%s runs out: finish it before it does", it and it.name or "its item")
  elseif c.timed then
    out[#out + 1] = "timed quest: finish it before its time runs out"
  end
  if c.escort then out[#out + 1] = "escort under way: stay with them until the end, or the quest fails" end
  if c.rareDrop then
    out[#out + 1] = string.format("a rare drop (about %s of kills), so after everything else", BBQ.DropRates.Text(c.rareDrop))
  end
  if c.event then out[#out + 1] = "a world event's quest: done first while the event is up" end
  if c.classQuest then out[#out + 1] = "a class quest: a little ahead of the rest (often a new ability or a strong reward)" end
  if c.level then
    if self.lowest and c.level <= self.lowest then
      out[#out + 1] = string.format("lowest open level (%d)", c.level)
    else
      out[#out + 1] = string.format("level %d (lowest open: %s)", c.level, tostring(self.lowest or "?"))
    end
  end
  if c.found and c.kind == "getitem" and self.booksOnly then
    out[#out + 1] = "books only: the nearest book you can still get"
    if c.highZone then
      out[#out + 1] = string.format("%s is a zone for about level %d: careful there", c.highZone.name or "?", c.highZone.level)
    end
  elseif c.found and c.kind == "getitem" then
    out[#out + 1] = c.here and "a book (or other find) for any level, right here: one click"
      or "a book (or other find) for any level, in the zone you are in"
  elseif c.bookRun then
    out[#out + 1] = string.format("you carry %d library books: they are handed in first", self.booksHeld or 0)
  elseif c.found then
    out[#out + 1] = "it is in your bags: the quest is offered and handed in here, at any level"
  end
  if c.yards then
    out[#out + 1] = string.format("about %d yards, %s", math.floor(c.yards + 0.5), c.label or "approx.")
  elseif self.pos then
    out[#out + 1] = "route unknown: " .. (c.label or "no travel data")
  end
  if c.kind == "work" then
    for _, line in ipairs(C.Describe(model, c.cluster)) do out[#out + 1] = line end
  elseif c.kind == "getitem" and c.found then
    local e = model:EndPoints(model:Quest(c.quests[1]))[1]
    out[#out + 1] = "then bring it to " .. (e and (e.who .. " in " .. model:MapName(e.map)) or "the quest giver")
      .. ": the quest is given and taken there"
  elseif c.kind == "getitem" then
    for _, line in ipairs(P.ItemNotes(model, c)) do out[#out + 1] = line end
  end
  if (c.kind == "pickup" or c.kind == "getitem") and c.sharedWith and next(c.sharedWith) then
    local names = {}
    for _, id in ipairs(U.SortedKeys(c.sharedWith)) do
      local q = model:Quest(id)
      names[#names + 1] = q and q.name or id
    end
    out[#out + 1] = "shares work with " .. table.concat(names, ", ")
  end
  if (c.batch or 0) > 0 then out[#out + 1] = string.format("%d more pick-up/turn-in here", c.batch) end
  if c.unlocks and #c.unlocks > 0 then
    local names = {}
    for _, id in ipairs(c.unlocks) do
      local q = model:Quest(id)
      names[#names + 1] = q and q.name or id
    end
    out[#out + 1] = "unlocks " .. table.concat(names, ", ")
  end
  if c.kept then out[#out + 1] = "kept from the previous route (no clearly better step)" end
  return out
end

-- How to travel to a step, from its travel label, in a few words: { "Use your hearthstone (Razor Hill).",
-- "Fly from Crossroads to Orgrimmar." }, empty when the way is a walk.
function P.TravelTips(label)
  local out = {}
  if not label then return out end
  local inn, rest = label:match("^hearth to (.-), then (.*)$")
  if inn then
    out[#out + 1] = string.format("Use your hearthstone (%s).", inn)
    label = rest
  end
  local from, to = label:match("^fly (.-) to (.-) %(flight")
  if from then out[#out + 1] = string.format("Fly from %s to %s.", from, to) end
  local kind, _, tto = label:match("^by (%a+) (.-) to (.-) %(transfer")
  if kind then out[#out + 1] = string.format("Take the %s to %s.", kind, (tto:gsub("^near ", ""))) end
  return out
end

-- Travel that may start with the hearthstone (h = { map, x, y, name } when it is ready): a trip costs the cheaper of
-- the way from where you are and the way from the inn plus HEARTH_OVERHEAD, labelled "hearth to <inn>, then ...".
-- For the next-zone suggestion; the route itself uses one hearth per plan (withHearth).
function P.HearthTravel(travel, h)
  if not (travel and h) then return travel end
  return hearthProxy(travel, function() return h end)
end

-- The step's tips for the next-step frame: only what to do, in a few words (no distances, no reasons; the reasons
-- stay in step.why for the Route view and map pins). Travel tips (flights, the hearthstone) go in their own list so
-- the frame can colour them: returns tips, travel.
function Sim:Tips(c)
  local model, out = self.model, {}
  local travel = P.TravelTips(c.label)
  -- in another zone and no flight there: name the zone ("Walk to Thunder Bluff."), from the inn after a hearth
  local hearthed = c.label and c.label:find("^hearth to ")
  local from = hearthed and self.ctx.hearth or self.pos
  local flies = c.label and c.label:find("fly ", 1, true)
  if not flies and c.loc and c.loc.map and from and from.map and c.loc.map ~= from.map then
    travel[#travel + 1] = string.format(hearthed and "Then walk to %s." or "Walk to %s.", model:MapName(c.loc.map) or "the next zone")
  end
  if c.kind == "flight" then
    table.insert(travel, 1, "Talk to the flight master to learn this flight point.")
    return out, travel
  end
  if c.kind == "sethearth" then
    table.insert(travel, 1, "Talk to the innkeeper: \"Make this inn your home\".")
    return out, travel
  end
  if c.together then
    out[#out + 1] = string.format("%s %s this quest too.", BBQ.Together.Names(c.together.names),
      #c.together.names > 1 and "have" or "has")
  end
  if c.fullLog and c.fullLogFull then
    out[#out + 1] = "Your quest log is full: turn in quests to make room."
  elseif c.nearlyFull then
    out[#out + 1] = "Your quest log is nearly full: turn-ins first."
  end
  if c.kind == "work" then
    for _, id in ipairs(c.quests or EMPTY) do
      local tip = model:QuestTip(id)
      if tip then out[#out + 1] = tip end
      -- Camping 101: learn the profession there to finish it (unless you have it already)
      local skill, prof = model:CampingSkill(model:Quest(id))
      local skills = self.ctx.skills
      if skill and not (skills and skills[skill]) then
        local who
        for _, o in ipairs(self:Objs(id)) do
          if o.kind == "kill" and o.name then
            who = o.name
            break
          end
        end
        out[#out + 1] = who and string.format("Learn %s from %s to finish this quest.", prof, who)
          or string.format("Learn %s from its trainer to finish this quest.", prof)
      end
    end
  end
  if c.kind == "getitem" and c.found then
    local e = model:EndPoints(model:Quest(c.quests[1]))[1]
    out[#out + 1] = "Then bring it to " .. (e and e.who or "the quest giver") .. "."
  elseif c.kind == "getitem" then
    out[#out + 1] = "Then right-click it in your bags."
  end
  return out, travel
end

-- Quest log full: head for the area where the most quests in the log are ready to turn in, and turn them all in there
-- (each one makes room), before work anywhere else. The area is kept until its turn-ins are done, even once the
-- first one has made room. Ties: the nearer area. Timed quests still come first (P.TIMED_FIRST is larger).
function Sim:FullLog(cands)
  local G, model = BBQ.Geo, self.model
  local ins = {}
  for _, c in ipairs(cands) do
    if c.kind == "turnin" and c.loc then ins[#ins + 1] = c end
  end
  local function near(a, b)
    local d = a.map == b.map and G.Straight(model, a, b)
    return d and d <= P.TURNIN_AREA
  end
  local area = self.turninArea
  if area then
    local any = false
    for _, c in ipairs(ins) do
      if near(c.loc, area) then
        any = true
        break
      end
    end
    if not any then area, self.turninArea = nil, nil end
  end
  local full = self.logCount >= self.cap
  -- nearly full (35 of 40): every ready turn-in is favoured over new pick-ups, before the log is full
  if not full and self.logMax - self.logCount <= P.NEARLY_FULL_FREE then
    for _, c in ipairs(ins) do
      c.cost = c.cost - P.NEARLY_FULL
      c.nearlyFull = self.logCount
    end
  end
  if not area and full and #ins > 0 then
    local bestN, bestY
    for _, c in ipairs(ins) do
      local n = 0
      for _, o in ipairs(ins) do
        if near(o.loc, c.loc) then n = n + 1 end
      end
      local y = c.yards or math.huge
      if not bestN or n > bestN or (n == bestN and y < bestY) then
        bestN, bestY, area = n, y, { map = c.loc.map, x = c.loc.x, y = c.loc.y }
      end
    end
    self.turninArea = area
  end
  if area then
    local n = 0
    for _, c in ipairs(ins) do
      if near(c.loc, area) then n = n + 1 end
    end
    for _, c in ipairs(ins) do
      if near(c.loc, area) then
        c.cost = c.cost - P.FULL_LOG
        c.fullLog, c.fullLogFull = n, full
      end
    end
  end
  self:OnTheWay(cands)
end

-- Log nearly full or full: easy work of quests in your log on the way to the favoured turn-in (or nearer than it) gets
-- the same bonus, so you arrive with more quests to hand in. Easy: not above your level and no elite (difficulty
-- term 0). On the way: no farther than the turn-in, or a detour within P.DETOUR_ABS / P.DETOUR_FRAC of the trip.
function Sim:OnTheWay(cands)
  local target, bonus
  for _, c in ipairs(cands) do
    if c.kind == "turnin" and (c.fullLog or c.nearlyFull) and c.yards and (not target or c.cost < target.cost) then target = c end
  end
  if not target then return end
  bonus = target.fullLog and P.FULL_LOG or P.NEARLY_FULL
  for _, c in ipairs(cands) do
    if c.kind == "work" and c.yards and c.loc and c.terms and c.terms.D == 0 and not c.terms.unknown then
      local on = c.yards <= target.yards
      if not on then
        local leg = self.travel:Cost(c.loc, target.loc)
        local detour = leg and (c.yards + leg - target.yards)
        on = detour ~= nil and detour <= math.max(P.DETOUR_ABS, P.DETOUR_FRAC * target.yards)
      end
      -- before the turn-in it is on the way to
      if on then
        c.cost = math.min(c.cost - bonus, target.cost - 0.001)
        c.onTheWay = target.quests[1]
      end
    end
  end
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

-- Turn-in before pick-up at the same stop: a ready turn-in within P.HUB yards of the chosen pick-up goes first (the
-- quest giver may offer the next quest only after it, and it frees a log slot). The Adventurer is turned in to Eric
-- Brighthammer, who then offers The Great Outdoors, so the turn-in goes first. Nearest one first.
function Sim:TurnInHere(best, cands)
  if not (best.loc and best.loc.map) then return nil end
  local pick, pickD
  for _, c in ipairs(cands) do
    if c.kind == "turnin" and c.loc and c.loc.map == best.loc.map then
      local d = BBQ.Geo.Straight(self.model, c.loc, best.loc)
      if d and d <= P.HUB and (not pick or d < pickD or (d == pickD and c.key < pick.key)) then pick, pickD = c, d end
    end
  end
  return pick
end

-- The first pinned errand (ctx.pinned, see Sim:Errands) among the sorted candidates: it goes before everything else,
-- timed quests included, until it is done or skipped.
function Sim:Pinned(cands)
  for _, c in ipairs(cands) do
    if c.pinned then return c end
  end
  return nil
end

-- Is any objective of the quest still open in the simulation?
function Sim:AnyOpen(id)
  for _, o in ipairs(self:Objs(id)) do
    if self:ObjectiveOpen(id, o) then return true end
  end
  return false
end

function Sim:Apply(c)
  local id = c.quests[1]
  if c.kind == "flight" or c.kind == "sethearth" then
    if c.kind == "flight" then
      self.fpTaken[c.fp] = true
    else
      self.innSet = true
    end
    if c.loc and c.loc.map then self.pos = { map = c.loc.map, x = c.loc.x, y = c.loc.y } end
    self:Changed()
    return
  end
  if c.kind == "getitem" and c.found then
    self.haveItem[c.item] = true -- the item only: the quest comes from its giver
  elseif c.kind == "pickup" or c.kind == "getitem" then
    if c.kind == "getitem" then self.haveItem[c.starter] = true end
    self.projectedLog[id] = true
    self.logCount = self.logCount + 1
    if not self:AnyOpen(id) then self.projectedComplete[id] = true end
    self.logIds[#self.logIds + 1] = id
    table.sort(self.logIds)
  elseif c.kind == "work" then
    for _, t in ipairs(c.cluster.tasks) do
      self.objDone[t.quest] = self.objDone[t.quest] or {}
      self.objDone[t.quest][t.obj.idx] = true
    end
    for _, q in ipairs(c.quests) do
      if not self:AnyOpen(q) then self.projectedComplete[q] = true end
    end
  else
    self.projected[id] = true
    self.projectedLog[id] = false
    self.logCount = self.logCount - 1
    for _, f in ipairs(self.model:RequiredBy(id)) do
      if not self.inPool[f] then
        self.inPool[f] = true
        self.pool[#self.pool + 1] = f
      end
    end
    table.sort(self.pool)
  end
  if c.label and c.label:find("^hearth to ") then self.hearthUsed = true end -- one hearth per plan (an hour's cooldown)
  if c.loc and c.loc.map then self.pos = { map = c.loc.map, x = c.loc.x, y = c.loc.y } end
  self:Changed()
end

-- Is a step doable in the real current state (not only after earlier steps of the plan)?
function Sim:IsNow(c, actual)
  if c.kind == "flight" or c.kind == "sethearth" then return true end
  if c.kind == "pickup" or c.kind == "getitem" then
    if actual.state[c.quests[1]] ~= "available" then return false end
    -- a quest that needs a library book: only with one in your bags now, not one the plan picks up first
    local books = c.kind == "pickup" and self.model:BooksFor(self.model:Quest(c.quests[1]))
    if books then
      for item in pairs(books) do
        if self.ctx.hasItem and self.ctx.hasItem(item) then return true end
      end
      return false
    end
    return true
  end
  if c.kind == "turnin" then return actual.state[c.quests[1]] == "ready" end
  for _, id in ipairs(c.quests) do
    if not self.ctx.progress:InLog(id) then return false end
  end
  return true
end

-- Public entry point

-- gives { steps, notes = {[questID] = text}, actual = Eligibility:Evaluate() result, lowest, preset, logAssumed,
-- waitingForRoom, logFull }
-- ctx.yield (optional): called between steps and while scoring so a coroutine can pause here. careful, never call it
-- inside table.sort
function P.Plan(model, ctx)
  local pause = ctx.yield or function() end
  -- the quest givers of your faction where the data has one per faction (Model.TWIN_NPCS: the librarians)
  if ctx.faction then model.faction = ctx.faction end
  local sim = newSim(model, ctx)
  local actual = ctx.actual or sim:Elig():Evaluate()
  sim:Changed()
  -- the pool: quests available now; follow-ups join when the plan turns in their prerequisite
  sim.pool, sim.inPool = {}, {}
  for _, id in ipairs(actual.byState.available or EMPTY) do
    sim.pool[#sim.pool + 1] = id
    sim.inPool[id] = true
  end
  sim.logIds = {}
  -- a quest in your log that you ignored is not worked or turned in (the Ignore button on its step; Strahnbrad
  -- Mystery stayed on the route otherwise); it still takes its log slot (logCount)
  local ignored = ctx.ignored or EMPTY
  for id in pairs(ctx.progress.log or EMPTY) do
    if model:Quest(id) and not ignored[id] then sim.logIds[#sim.logIds + 1] = id end
  end
  table.sort(sim.logIds)
  local route = { steps = {}, notes = {}, actual = actual, preset = sim.preset, logAssumed = sim.logAssumed }
  for id in pairs(ctx.progress.log or EMPTY) do
    if not model:Quest(id) then route.notes[id] = "not in the guide's data" end
  end
  if ctx.prev and ctx.prev.keys and not ctx.prev.set then ctx.prev.set = U.Set(ctx.prev.keys) end
  local maxSteps = ctx.maxSteps or P.MAX_STEPS
  for stepIndex = 1, maxSteps do
    local cands = sim:MakeRoom(sim:Candidates(stepIndex == 1 and route.notes or nil))
    if #cands == 0 then break end
    pause()
    for i, c in ipairs(cands) do
      sim:Score(c, cands, stepIndex)
      pause()
    end
    sim:FullLog(cands)
    table.sort(cands, Score.Before)
    local best = cands[1]
    -- the bonus for the previous route's step (St) does not keep a trip much farther than the step that wins without
    -- it (Evershine, 950 yards off, was kept over Kharanos's turn-ins after a re-plan)
    local st = best.terms and best.terms.St or 0
    if st > 0 and best.yards then
      for i = 2, #cands do
        local c = cands[i]
        if c.cost > best.cost + st * sim.w.wSt then break end
        if c.yards and best.yards - c.yards > P.KEEP_FARTHER then
          best = c
          break
        end
      end
    end
    -- a pinned errand goes first, but not before a timed quest's work (or one whose item runs out): the clock runs
    local pinned = not (best.timed or best.escort) and sim:Pinned(cands)
    if pinned then
      best = pinned
    elseif stepIndex == 1 and ctx.prev and ctx.prev.keys and ctx.prev.keys[1] and best.key ~= ctx.prev.keys[1] then
      for _, c in ipairs(cands) do
        -- (not a trip much farther than the better step: Evershine was kept 950 yards off)
        local farther = c.yards and best.yards and c.yards - best.yards > P.KEEP_FARTHER
        if c.key == ctx.prev.keys[1] and c.cost - best.cost <= Score.STABILITY_MARGIN and not farther then
          best = c
          best.kept = true
        end
        if c.key == ctx.prev.keys[1] then break end
      end
    end
    if best.kind == "work" and best.cluster and not (best.timed or best.escort) and not pinned then -- a timed quest or an escort waits for no pick-up
      local first = sim:PickupFirst(best, cands)
      if first then
        local names = {}
        for _, id in ipairs(best.quests) do
          local q = model:Quest(id)
          names[#names + 1] = q and q.name or id
        end
        first.forced = "pick up first: its objectives are in the area you are heading to (" .. table.concat(names, ", ") .. ")"
        best = first
      end
    end
    if best.kind == "pickup" and not pinned then
      local first = sim:TurnInHere(best, cands)
      if first then
        first.forced = "turn in first: same stop as the pick-up of " .. ((model:Quest(best.quests[1]) or EMPTY).name or best.quests[1])
        best = first
      end
    end
    best.why = sim:Why(best)
    best.lowest, best.lowestId = sim.lowest, sim.lowestId -- the lowest open level then, and the quest that set it
    best.tips, best.travel = sim:Tips(best)
    best.now = sim:IsNow(best, actual)
    best.index = stepIndex
    route.steps[#route.steps + 1] = best
    -- a step outside the route's area (MakeRoom, TurnInNearby): its note that it waits until you are there no longer holds
    if best.makesRoom then
      for _, id in ipairs(best.quests) do route.notes[id] = nil end
    end
    sim:Apply(best)
    pause()
  end
  route.lowest, route.waitingForRoom = sim.lowest, sim.waitingForRoom
  -- a full log that no step can make room in (only dungeon quests, ignored ones...): the UI says so
  route.logFull = #route.steps == 0 and sim.logCount >= sim.cap or nil
  -- quests the plan picks up but cannot finish (objective places unknown in the data, or beyond the last step): say so
  -- on the pickup step and in the notes instead of silently dropping them
  local open = {}
  sim:Tasks(open)
  for _, s in ipairs(route.steps) do
    local id = s.quests[1]
    if (s.kind == "pickup" or s.kind == "getitem") and sim:InLog(id) and not sim:Complete(id) then
      local why = open[id] or (#route.steps >= maxSteps and "continues after the last planned step") or "objectives not placed by the plan"
      route.notes[id] = route.notes[id] or ("picked up in this plan; " .. why)
      s.why[#s.why + 1] = "then: " .. why
    end
  end
  route.keys = {}
  for i, s in ipairs(route.steps) do route.keys[i] = s.key end
  return route
end

P.NAMES_SHOWN = 3

-- "A, B or C" / "A, B, C or 2 more".
function P.ShortList(list)
  if #list <= P.NAMES_SHOWN + 1 then return U.Join(list, "or") end
  local head = {}
  for i = 1, P.NAMES_SHOWN do head[i] = list[i] end
  head[#head + 1] = (#list - P.NAMES_SHOWN) .. " more"
  return U.Join(head, "or")
end

-- The notes of a "get the item" step: who drops it (with elite / rare marks), its drop chance from QuestieDB's drop
-- tables or that it is not known, and what to do with the item.
function P.ItemNotes(model, s)
  local out, src = {}, s.source or EMPTY
  local it = model:Item(s.starter)
  local item = it and it.name or "the item"
  if #(src.npcs or EMPTY) > 0 then
    local l, ids = {}, {}
    for _, n in ipairs(src.npcs) do
      local rank = n.rank and n.rank > 0 and BBQ.Schema.RANK[n.rank]
      l[#l + 1] = rank and (n.name .. " (" .. rank .. ")") or n.name
      ids[#ids + 1] = n.id
    end
    local chance = model.dropRates and BBQ.DropRates.Text(model.dropRates:Range(s.starter, ids))
    out[#out + 1] = item .. " drops from " .. P.ShortList(l) .. (chance and ("; drop chance about " .. chance .. " per kill (Questie's data)")
      or "; the drop chance is not in the data, so it may take several kills")
  end
  if #(src.objects or EMPTY) > 0 then
    out[#out + 1] = item .. " is found in " .. P.ShortList(src.objects) .. "; click it to pick the item up"
  end
  if #(src.vendors or EMPTY) > 0 then
    out[#out + 1] = item .. " is sold by " .. P.ShortList(src.vendors)
  end
  if #(src.containers or EMPTY) > 0 then
    out[#out + 1] = item .. " comes out of " .. P.ShortList(src.containers) .. "; open or use that from your bags first"
  end
  local q = model:Quest(s.quests[1])
  out[#out + 1] = "then right-click " .. item .. " in your bags to start " .. (q and q.name or "the quest")
  return out
end

local function questNames(model, ids)
  local out = {}
  for _, id in ipairs(ids) do
    local q = model:Quest(id)
    out[#out + 1] = q and q.name or ("quest " .. id)
  end
  return U.Join(out)
end

-- The first thing a quest's objective text says to do: its first sentence, up to " and " or a comma when longer
-- than about 50 letters ("Take the portal to the Rohashi Spires overhead and join ..." -> "Take the portal to the
-- Rohashi Spires overhead"). nil without text.
function P.TextClause(text)
  if type(text) ~= "string" or text == "" then return nil end
  local s = text:gsub("%$[Bb]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
  s = s:match("^(.-[^%.])%.%s") or s:gsub("%.$", "")
  if #s > 50 then
    local cut = s:find(",", 15, true) or s:find(" and ", 15, true)
    if cut then s = s:sub(1, cut - 1) end
  end
  return s ~= "" and s or nil
end

-- The targets of a work step, one per target: { label = "kill Mottled Boar", counts = { {have, need}, ... } }, with
-- progress from the quest log (one count per quest when quests share a target; none when the log has no count).
-- model (optional): adds e.drop, the drop chance of a collect target ("35%"), from QuestieDB's drop tables.
function P.WorkTargets(s, model)
  local order, byLabel = {}, {}
  for _, t in ipairs(s.cluster and s.cluster.tasks or EMPTY) do
    -- the giver kept safe, waited for or watched: the log's own line ("Keep Piznik safe while he mines the
    -- mysterious ore"), else just the name
    local label = t.obj.verb == "giver" and (t.logText or t.obj.name or "?")
    -- a place to reach: the log's own line; when the data and the log only name it after the quest (Confront
    -- Lorthuna read "Explore Confront Lorthuna", then "Confront Lorthuna"), the start of the
    -- quest's objective text ("Take the portal to the Rohashi Spires overhead"), else "go to the marked spot"
    if not label and t.obj.kind == "explore" and not (model and model:IsEscort(model:Quest(t.quest) or EMPTY)) then
      local q = model and model:Quest(t.quest)
      local qname = q and q.name
      if BBQ.Model.EXPLORE_WORDS[t.quest] then
        label = BBQ.Model.EXPLORE_WORDS[t.quest]
      elseif t.logText and t.logText ~= qname then
        label = t.logText
      elseif not t.obj.name or t.obj.name == qname then
        label = P.TextClause(q and q.text) or "go to the marked spot"
      end
    end
    if not label then
      local verb
      if t.obj.verbText then
        verb = t.obj.verbText .. " "
      elseif t.obj.verb == "talk" then
        verb = "talk to "
      elseif t.obj.verb == "use" then
        verb = "use "
      elseif t.obj.kind == "kill" then
        verb = "kill "
      elseif t.obj.kind == "object" then
        verb = "use "
      elseif t.obj.bought then
        verb = "buy "
      elseif t.obj.rewardQuest then
        verb = "get "
      elseif t.obj.kind == "item" then
        verb = "collect "
      elseif model and model:IsEscort(model:Quest(t.quest) or EMPTY) then
        -- an escort's event reads as the log's own line ("Kaya Escorted to Camp Aparaje"), not "explore ..."
        verb = ""
      else
        verb = "explore "
      end
      local what
      if t.obj.marker then
        if t.logText then
          what = t.obj.useName .. " (" .. t.logText .. ")"
        else
          what = t.obj.useName .. " at the marked spot"
        end
      else
        what = t.obj.name or "?"
        if t.obj.useName and t.obj.kind == "kill" then
          what = t.obj.useName .. " on " .. what
        elseif t.obj.useName then
          what = t.obj.useName .. " at " .. what
        end
      end
      label = verb .. what
    end
    -- a bought item: from whom (the vendor near the step's spot)
    if (t.obj.bought or t.obj.rewardQuest) and model then
      local v = O.SourceNames(model, t.obj, t.spot).vendors[1]
      if v then label = label .. " from " .. v end
    end
    -- the reward of that NPC's own quest: what it asks for ("hand in Warsong Report")
    if t.obj.rewardQuest and model then
      local names = {}
      for _, id in ipairs(O.HandIns(model, t.obj)) do
        local it = model:Item(id)
        if it and it.name then names[#names + 1] = it.name end
      end
      -- one that comes out of the item the quest gave you: open it first ("from your Bundle of Reports")
      local q = model:Quest(t.quest)
      local bag = q and q.sourceItem and model:Item(q.sourceItem)
      local opened = bag and O.ComesOutOf(model, t.obj, q.sourceItem) and bag.name
      if #names > 0 then label = label .. " (hand in " .. U.Join(names) .. (opened and (", from your " .. opened) or "") .. ")" end
    end
    local e = byLabel[label]
    if not e then
      e = { label = label, counts = {} }
      byLabel[label] = e
      order[#order + 1] = e
      if model then e.drop = O.DropText(model, t.obj, t.spot) end
    end
    -- one count per quest: a quest's log line shows once even when several of its objectives match it
    e.quests = e.quests or {}
    if t.have and t.need and not e.quests[t.quest] then
      e.quests[t.quest] = true
      e.counts[#e.counts + 1] = { t.have, t.need }
    end
  end
  return order
end

-- "3/8" or "3/8 + 0/4"
function P.CountText(counts)
  local out = {}
  for _, c in ipairs(counts) do out[#out + 1] = c[1] .. "/" .. c[2] end
  return table.concat(out, " + ")
end

-- A short label for a step, for waypoint arrows: "Objectives: A (+1)", "Pick up: A", "Turn in: A", "Get item: A".
local SHORT_KIND = { work = "Objectives", pickup = "Pick up", turnin = "Turn in", getitem = "Get item" }
function P.ShortText(model, s)
  if s.kind == "flight" then return "Flight point: " .. (s.place or "?") end
  if s.kind == "sethearth" then return "Hearthstone: " .. (s.who or "innkeeper") end
  local q = model:Quest(s.quests[1])
  local name = q and q.name or ("quest " .. tostring(s.quests[1]))
  local kind = SHORT_KIND[s.kind] or "Go"
  if s.kind == "pickup" and s.starter then kind = "Start" end
  if s.kind == "pickup" and s.found then kind = "Bring" end
  local more = #s.quests > 1 and string.format(" (+%d)", #s.quests - 1) or ""
  return kind .. ": " .. name .. more
end

-- Heading of a work step, without its targets: "Objectives for A and B".
function P.WorkHeading(model, s) return "Objectives for " .. questNames(model, s.quests) end

-- Text for a step ("Pick up X from Y", "Objectives for A and B: kill Mottled Boar 3/8, ...", "Turn in X at Y").
function P.StepText(model, s)
  local function names(ids) return questNames(model, ids) end
  if s.kind == "flight" then return string.format("Grab the flight point at %s", s.place or "?") end
  if s.kind == "sethearth" then return string.format("Set your hearthstone at %s", s.who or "the innkeeper") end
  if s.kind == "getitem" and s.found then
    local it = model:Item(s.item)
    return string.format("Get %s from %s", it and it.name or "the item", s.who or "?")
  end
  if s.kind == "pickup" and s.found then
    local it = model:Item(s.item)
    return string.format("Bring %s to %s and accept %s", it and it.name or "the item", s.who or "?", names(s.quests))
  end
  if s.kind == "getitem" then
    local it = model:Item(s.starter)
    local item = it and it.name or "the item"
    local src = s.source or EMPTY
    local npcs = {}
    for _, n in ipairs(src.npcs or EMPTY) do npcs[#npcs + 1] = n.name end
    local how = {}
    if #(src.vendors or EMPTY) > 0 then how[#how + 1] = "buy it from " .. P.ShortList(src.vendors) end
    if #npcs > 0 then how[#how + 1] = "kill " .. P.ShortList(npcs) end
    if #(src.objects or EMPTY) > 0 then how[#how + 1] = (#npcs > 0 and "loot it from " or "pick it up from ") .. P.ShortList(src.objects) end
    local text = string.format("Get %s to start %s: %s", item, names(s.quests), #how > 0 and table.concat(how, " or ") or "location in the data")
    if #(src.containers or EMPTY) > 0 then text = text .. " (it comes out of " .. P.ShortList(src.containers) .. ")" end
    return text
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
  local what = {}
  for _, e in ipairs(P.WorkTargets(s, model)) do
    local label = e.drop and (e.label .. " (" .. e.drop .. ")") or e.label
    what[#what + 1] = #e.counts > 0 and (label .. " " .. P.CountText(e.counts)) or label
  end
  return string.format("Objectives for %s: %s", names(s.quests), table.concat(what, ", "))
end
