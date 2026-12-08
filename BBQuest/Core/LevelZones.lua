-- BB Quest: zone by level - one zone at a time, for your level, and when to move on
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Routes to zones by level: after Durotar the Barrens, then whichever nearby zone is the next level bracket. On
-- reaching the low end of the next zone's bracket, a popup offers to move on; once accepted, the guide routes the
-- remaining turn-ins of the current zone and no pick-ups except breadcrumbs needed for the next zone. A zone with a
-- large bracket may get a suggestion halfway through, and later one to go back to it (the northern Barrens are lower
-- than the southern Barrens, so players usually do a zone in between). Pure functions (no WoW API):
--   * LevelZones.RANGES: each zone's level range. The classic ranges, and Wowhead's Forever zones guide for the new
--     ones (Zephras Isle 1-12, Riverglades 35-45, Mount Hyjal 55-60); Shen'dralas from its quests' levels (40-45).
--   * A zone's work for you: its quests (by where they are given) open to you now or later (available, waiting for a
--     level or an earlier quest), not grey (at most GREY levels below you), at most AHEAD levels above you, and not
--     class quests (they have their own popup). A zone is worth going to with MIN_WORK of
--     them, so a faction's zones pick themselves (no Westfall for the Horde, no Durotar for the Alliance).
--   * Its start: the higher of its range's low end and the level of its third-lowest work quest. A zone you left half
--     done starts at the quests you left: the southern Barrens after the northern Barrens.
--   * LevelZones.Offer: whether to suggest moving on now, and where:
--       done     - the zone has less than MIN_WORK left: anywhere for your level;
--       halfway  - a large range (LARGE levels or more) at its middle level, if you came in below it: anywhere for your
--                  level, a zone in between or one you left;
--       next     - a zone of a higher range whose low end you reached.
--     Never within STAY levels of arriving (no back and forth), unless the zone is done. Zones are ranked by their
--     start plus their distance (TRAVEL_LEVELS levels for each TRAVEL_YARDS yards), so the nearby zone wins a tie.
--   * LevelZones.Pick: the zone to begin with when the mode is switched on.
--   * LevelZones.ChainMaps: places nearby the route may go to while it stays in a zone, to finish quest
--     chains (Durotar has quests that go into Orgrimmar): the cities on the same continent where the next quest of a
--     chain from this zone is given or turned in. Only cities: a chain into the next zone (Conscript of the Horde, to
--     the Barrens) waits for moving on.
--   * LevelZones.WrapFocus: moving on: this zone's quests in your log, and quests to pick up here that are turned in
--     in the next zone (breadcrumbs); nothing else.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local LZ = {}
BBQ.LevelZones = LZ

LZ.MIN_WORK = 5
LZ.GREY = 5
LZ.LARGE = 10
LZ.STAY = 2
LZ.AHEAD = 10 -- quests further above you are not this zone's work yet (Durotar's level 45 Spider God)
LZ.TRAVEL_YARDS = 2000
LZ.TRAVEL_LEVELS = 5
LZ.UNKNOWN_TRAVEL = 30 -- levels added when the trip there is not known

-- [uiMap] = { min, max }
LZ.RANGES = {
  -- Kalimdor
  [1411] = { 1, 10 },  -- Durotar
  [1412] = { 1, 10 },  -- Mulgore
  [1438] = { 1, 10 },  -- Teldrassil
  [1439] = { 10, 20 }, -- Darkshore
  [1413] = { 10, 25 }, -- The Barrens
  [1442] = { 15, 27 }, -- Stonetalon Mountains
  [1440] = { 18, 30 }, -- Ashenvale
  [1441] = { 25, 35 }, -- Thousand Needles
  [1443] = { 30, 40 }, -- Desolace
  [1445] = { 35, 45 }, -- Dustwallow Marsh
  [2652] = { 40, 45 }, -- Shen'dralas (Forever)
  [1444] = { 40, 50 }, -- Feralas
  [1446] = { 40, 50 }, -- Tanaris
  [1447] = { 45, 55 }, -- Azshara
  [1448] = { 48, 55 }, -- Felwood
  [1449] = { 48, 55 }, -- Un'Goro Crater
  [1452] = { 55, 60 }, -- Winterspring
  [1451] = { 55, 60 }, -- Silithus
  [2482] = { 55, 60 }, -- Mount Hyjal (Forever)
  -- Eastern Kingdoms
  [1429] = { 1, 10 },  -- Elwynn Forest
  [1426] = { 1, 10 },  -- Dun Morogh
  [1420] = { 1, 10 },  -- Tirisfal Glades
  [1436] = { 10, 20 }, -- Westfall
  [1432] = { 10, 20 }, -- Loch Modan
  [1421] = { 10, 20 }, -- Silverpine Forest
  [1433] = { 15, 25 }, -- Redridge Mountains
  [1431] = { 18, 30 }, -- Duskwood
  [1437] = { 20, 30 }, -- Wetlands
  [1424] = { 20, 30 }, -- Hillsbrad Foothills
  [1416] = { 30, 40 }, -- Alterac Mountains
  [1417] = { 30, 40 }, -- Arathi Highlands
  [1434] = { 30, 45 }, -- Stranglethorn Vale
  [2548] = { 35, 45 }, -- Riverglades (Forever)
  [1418] = { 35, 45 }, -- Badlands
  [1435] = { 35, 45 }, -- Swamp of Sorrows
  [1425] = { 40, 50 }, -- The Hinterlands
  [1427] = { 43, 50 }, -- Searing Gorge
  [1419] = { 45, 55 }, -- Blasted Lands
  [1428] = { 50, 58 }, -- Burning Steppes
  [1422] = { 51, 58 }, -- Western Plaguelands
  [1423] = { 53, 60 }, -- Eastern Plaguelands
  -- Forever's own start
  [2521] = { 1, 12 },  -- Zephras Isle
}

function LZ.Range(map)
  local r = map and LZ.RANGES[map]
  return r and { min = r[1], max = r[2] } or nil
end

local function large(r) return r and r.max - r.min >= LZ.LARGE end
local function half(r) return math.floor((r.min + r.max) / 2) end

local WORK = { available = true, blocked_level = true, blocked_prereq = true }

-- The quests given in each ranged zone: { [map] = { ids } } (cached on the model). A quest given in several zones
-- counts in each; found quests (library books) are not given anywhere.
local function given(model)
  local ix = model.index
  if not ix.levelZoneQuests then
    local by = {}
    for _, id in ipairs(model:QuestIds()) do
      local q = model:Quest(id)
      if q and not model:FoundAt(q) then
        local seen = {}
        for _, p in ipairs(model:StartPoints(q)) do
          if p.map and LZ.RANGES[p.map] and not seen[p.map] then
            seen[p.map] = true
            by[p.map] = by[p.map] or {}
            local t = by[p.map]; t[#t + 1] = id
          end
        end
      end
    end
    ix.levelZoneQuests = by
  end
  return ix.levelZoneQuests
end

-- Each ranged zone's work for this character: { [map] = { map, min, max, count, start } }.
function LZ.Work(model, eval, level)
  local out = {}
  for map, ids in pairs(given(model)) do
    local levels = {}
    for _, id in ipairs(ids) do
      if WORK[eval.state[id]] then
        local q = model:Quest(id)
        local lv = U.QuestLevel(q)
        if lv and lv >= level - LZ.GREY and lv <= level + LZ.AHEAD and not BBQ.ClassRun.IsClass(q) then
          levels[#levels + 1] = lv
        end
      end
    end
    local r = LZ.RANGES[map]
    table.sort(levels)
    out[map] = { map = map, min = r[1], max = r[2], count = #levels,
                 start = math.max(r[1], levels[3] or levels[#levels] or r[1]) }
  end
  return out
end

-- About how far the zone is, in levels (its nearest work giver, else its first giver).
local function distance(model, map, o)
  if not (o.pos and o.pos.map and o.travel) then return 0 end
  if o.pos.map == map then return 0 end
  local best, bd
  for _, id in ipairs(given(model)[map] or EMPTY) do
    for _, p in ipairs(model:StartPoints(model:Quest(id))) do
      if p.map == map then
        local d = BBQ.Geo.Straight(model, o.pos, p)
        if not best or (d and (not bd or d < bd)) then best, bd = p, d end
      end
    end
  end
  if not best then return LZ.UNKNOWN_TRAVEL end
  local yards = o.travel:Cost(o.pos, best)
  if not yards then return LZ.UNKNOWN_TRAVEL end
  return LZ.TRAVEL_LEVELS * yards / LZ.TRAVEL_YARDS
end

-- The best zone among `ok(z)`, by start plus distance; nil when none.
local function best(model, work, o, ok)
  local pick, pc
  for map, z in pairs(work) do
    if z.count >= LZ.MIN_WORK and ok(z) then
      local cost = z.start + distance(model, map, o)
      if not pc or cost < pc or (cost == pc and map < pick.map) then pick, pc = z, cost end
    end
  end
  return pick
end

-- o = { level, pos, travel (Geo.Travel), since = the level you arrived at, empty = the route has nothing left here }.
-- Returns nil (stay) or
--   { map, name, min, max, start, count, reason = "done" | "halfway" | "next" }.
function LZ.Offer(model, eval, cur, o)
  local level = o.level or 1
  local work = LZ.Work(model, eval, level)
  local cz, r = work[cur], LZ.Range(cur)
  -- o.empty: the route has nothing left in the zone. Its counted work may all be above you or wait on a prerequisite
  -- (the Barrens at 31): done all the same, or the frame falls back to any zone with a quest (the city you stand in)
  local done = not cz or cz.count < LZ.MIN_WORK or o.empty == true
  if not done and level < (o.since or 0) + LZ.STAY then return nil end
  -- a large range you came into below its middle: its middle level, not the next range's low end (the northern Barrens)
  if not done and large(r) and (o.since or 0) < half(r) and level < half(r) then return nil end
  local reason = done and "done"
    or (large(r) and level >= half(r) and (o.since or 0) < half(r)) and "halfway"
    or "next"
  local function ok(z)
    if z.map == cur or z.min > level then return false end
    return reason ~= "next" or (r ~= nil and z.min > r.min)
  end
  -- a zone whose range reaches your level first, as LZ.Pick does; at 31 with the Barrens empty, the nearest zone open
  -- to you was Mulgore (1-10), counted for a few quests of your level
  local z = best(model, work, o, function(z) return ok(z) and z.max >= level end) or best(model, work, o, ok)
  if not z then return nil end
  return { map = z.map, name = model:MapName(z.map), min = z.min, max = z.max, start = z.start, count = z.count,
           reason = reason }
end

-- The zone to begin with: the one you are in, if it is for your level and has work; else the best for your level (one
-- whose range reaches your level first); else the lowest with work. nil when no zone has work.
function LZ.Pick(model, eval, o)
  local level = o.level or 1
  local work = LZ.Work(model, eval, level)
  local here = o.pos and work[o.pos.map]
  if here and here.count >= LZ.MIN_WORK and here.min <= level then return here.map end
  local z = best(model, work, o, function(z) return z.min <= level and z.max >= level end)
    or best(model, work, o, function(z) return z.min <= level end)
    or best(model, work, o, function() return true end)
  return z and z.map
end

-- Moving on from `cur` to `nxt`: { [questID] = true }: quests in your log given or turned in in `cur`, and quests to
-- pick up in `cur` that are turned in in `nxt`.
function LZ.WrapFocus(model, eval, cur, nxt)
  local set = {}
  local function has(points, map)
    for _, p in ipairs(points) do if p.map == map then return true end end
    return false
  end
  for id, st in pairs(eval.state) do
    if st == "inprogress" or st == "ready" then
      local q = model:Quest(id)
      if q and (has(model:StartPoints(q), cur) or has(model:EndPoints(q), cur)) then set[id] = true end
    elseif st == "available" and nxt then
      local q = model:Quest(id)
      if q and has(model:StartPoints(q), cur) and has(model:EndPoints(q), nxt) then set[id] = true end
    end
  end
  return set
end

-- { [map] = true }: the cities (on `map`'s continent) where quests open to you that follow a quest given or turned in in
-- `map` are given or turned in, and where quests given in `map` are turned in: Durotar's chains into Orgrimmar.
function LZ.ChainMaps(model, eval, map)
  local out = {}
  local home = model:Map(map)
  local cont = home and home.continent
  local function here(q)
    for _, p in ipairs(model:StartPoints(q)) do if p.map == map then return true end end
    for _, p in ipairs(model:EndPoints(q)) do if p.map == map then return true end end
    return false
  end
  local function add(points)
    for _, p in ipairs(points) do
      local m = p.map and model:Map(p.map)
      if m and m.continent == cont and p.map ~= map and BBQ.Model.CAPITALS[p.map] then out[p.map] = true end
    end
  end
  for id, st in pairs(eval.state) do
    if st == "available" or st == "inprogress" or st == "ready" then
      local q = model:Quest(id)
      local follows = false
      for _, list in ipairs({ q and q.preAll or EMPTY, q and q.preAny or EMPTY }) do
        for _, pre in ipairs(list) do
          local pq = model:Quest(pre)
          if pq and here(pq) then follows = true end
        end
      end
      if follows then add(model:StartPoints(q)); add(model:EndPoints(q))
      elseif q and here(q) then add(model:EndPoints(q)) end -- given here, turned in in a city (Neeru Fireblade)
    end
  end
  return out
end
