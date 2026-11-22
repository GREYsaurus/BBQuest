-- BB Quest: map geometry and travel cost estimates
-- Copyright (C) 2026 BB Quest contributors. World conversion adapted from Questwarden (C) 2026 GREYsaurus.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Honest geography, in this order of trust:
--   * same map, with the map's size known: straight line in yards ("approx.": no terrain, walls or cliffs);
--   * different maps on one continent: through known zone crossings (Data/ZoneTransitions.lua, from
--     Carbonite through OneForAll), straight lines inside each map; without a crossing path, the straight world line (approx.);
--   * flight paths: between flight points this character has discovered, when walking to one, flying and walking on
--     beats walking (flight legs counted as a fraction of walking plus a fixed overhead: ranking weights, not times);
--   * different continents: through a known boat or zeppelin of your faction, with a fixed transfer penalty (a
--     ranking weight, NOT a travel time); without one: unknown;
--   * an instance interior, a map without geometry or a continent without connection: unknown (nil), never 0.
-- Raw map percentages of different maps are never compared.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Geo = {}
BBQ.Geo = Geo

Geo.TRANSFER_PENALTY = 1500  -- yards-equivalent added for a boat / zeppelin ride (ranking only)
Geo.FLIGHT_SPEEDUP = 4      -- a flown yard counts as 1/4 of a walked one (taxis are roughly 4x running speed)
Geo.FLIGHT_DETOUR = 1.15    -- flight routes bend: straight node-to-node distance times this
Geo.FLIGHT_OVERHEAD = 200   -- yards-equivalent per flight: talking to the flight master, take-off and landing
Geo.FLIGHT_NEAREST = 3      -- flight points tried at each end of a trip (the nearest by straight line)
Geo.CACHE_GRID = 2           -- map percent: endpoints within the same 2% cell share a cached cross-map result

-- World position (continent, wx, wy in yards) of a map point; nil when the map has no geometry.
-- rect = { minX, minY, maxX, maxY } from the client's UiMapAssignment; map x runs along -Y, map y along -X.
function Geo.World(model, map, x, y)
  local m = model:Map(map)
  local r = m and m.rect
  if not r or x == nil or y == nil then return nil end
  return m.continent, r[3] - y / 100 * (r[3] - r[1]), r[4] - x / 100 * (r[4] - r[2])
end

function Geo.IsInstance(model, map)
  local m = model:Map(map)
  return m ~= nil and m.instance ~= nil
end

-- Straight-line distance between two points: yards, quality.
-- quality: "map" (same map), "world" (same continent, other map), or nil (unknown: other continent / no geometry).
function Geo.Straight(model, a, b)
  if not (a and b and a.map and b.map) then return nil end
  if a.map == b.map then
    local c1, x1, y1 = Geo.World(model, a.map, a.x, a.y)
    local _, x2, y2 = Geo.World(model, b.map, b.x, b.y)
    if c1 then return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2), "map" end
    return nil, "map-unscaled"
  end
  if Geo.IsInstance(model, a.map) or Geo.IsInstance(model, b.map) then return nil end
  local c1, x1, y1 = Geo.World(model, a.map, a.x, a.y)
  local c2, x2, y2 = Geo.World(model, b.map, b.x, b.y)
  if not c1 or not c2 or c1 ~= c2 then return nil end
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2), "world"
end

-- Travel graph ---------------------------------------------------------------------------------------------------

local Travel = {}
Travel.__index = Travel
Geo.Travel = Travel

-- transitions: list of { mapID, x, y, targetMapID } (one pin on each side of a crossing);
-- transports: list of { kind, faction ("A"|"H"|"AH"), {map, x, y, name}, {map, x, y, name} }; faction: "Alliance"|"Horde".
-- flights: list of { nodeId, name, map, x, y, faction, { linked nodeIds } } (Data/Travel.lua); known: set of node ids
-- this character has discovered. Only known nodes of the character's faction are used; nil or empty: no flights.
function Travel.New(model, transitions, transports, faction, flights, known)
  local t = setmetatable({ model = model, pins = {}, byMap = {}, transports = {}, cache = {}, dist = {},
                           nodes = {}, fly = {}, walkCache = {} }, Travel)
  for _, p in ipairs(transitions or EMPTY) do
    if model:Map(p[1]) and model:Map(p[1]).rect then
      local pin = { map = p[1], x = p[2], y = p[3], to = p[4], i = #t.pins + 1 }
      t.pins[pin.i] = pin
      t.byMap[pin.map] = t.byMap[pin.map] or {}
      table.insert(t.byMap[pin.map], pin)
    end
  end
  -- each pin links to the nearest pin on its target map that leads back (the other side of the same crossing)
  for _, pin in ipairs(t.pins) do
    local best, bd
    for _, o in ipairs(t.byMap[pin.to] or EMPTY) do
      if o.to == pin.map then
        local d = Geo.Straight(model, pin, o)
        if d and (not bd or d < bd) then best, bd = o, d end
      end
    end
    pin.other = best
  end
  local letter = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
  for _, tr in ipairs(transports or EMPTY) do
    if letter and tr[2]:find(letter, 1, true) then
      t.transports[#t.transports + 1] = { kind = tr[1], a = { map = tr[3][1], x = tr[3][2], y = tr[3][3], name = tr[3][4] },
                                          b = { map = tr[4][1], x = tr[4][2], y = tr[4][3], name = tr[4][4] } }
    end
  end
  if letter and known then t:BuildFlights(flights, known, letter) end
  return t
end

-- Known flight nodes and the flight cost between every pair of them (shortest over the known network; a flight may
-- not pass a node the character has not discovered).
function Travel:BuildFlights(flights, known, letter)
  local byId = {}
  for _, f in ipairs(flights or EMPTY) do
    local id = f[1]
    local cont = known[id] and f[6]:find(letter, 1, true) and Geo.World(self.model, f[3], f[4], f[5])
    if cont then
      local n = { id = id, name = f[2], map = f[3], x = f[4], y = f[5], continent = cont, links = f[7] or EMPTY }
      byId[id] = n
      self.nodes[#self.nodes + 1] = n
      self.nodesOn = self.nodesOn or {}
      self.nodesOn[cont] = self.nodesOn[cont] or {}
      table.insert(self.nodesOn[cont], n)
    end
  end
  local function hop(a, b)
    local y = Geo.Straight(self.model, a, b)
    return y and y * Geo.FLIGHT_DETOUR / Geo.FLIGHT_SPEEDUP
  end
  for _, src in ipairs(self.nodes) do
    local d, done = { [src.id] = 0 }, {}
    while true do
      local u, du
      for id, v in pairs(d) do
        if not done[id] and (not du or v < du or (v == du and id < u)) then u, du = id, v end
      end
      if not u then break end
      done[u] = true
      for _, lid in ipairs(byId[u].links) do
        local o = byId[lid]
        local w = o and hop(byId[u], o)
        if w and (d[lid] == nil or du + w < d[lid]) then d[lid] = du + w end
      end
    end
    self.fly[src.id] = d
  end
end

-- Single-source shortest paths from pin `src` over the pin graph (cached per pin).
function Travel:FromPin(src)
  local d = self.dist[src.i]
  if d then return d end
  d = { [src.i] = 0 }
  local done = {}
  while true do
    local u, du
    for i, v in pairs(d) do
      if not done[i] and (not du or v < du or (v == du and i < u)) then u, du = i, v end
    end
    if not u then break end
    done[u] = true
    local pu = self.pins[u]
    local function relax(o, w)
      if w and (d[o.i] == nil or du + w < d[o.i]) then d[o.i] = du + w end
    end
    if pu.other then relax(pu.other, Geo.Straight(self.model, pu, pu.other) or 0) end
    for _, o in ipairs(self.byMap[pu.map]) do if o ~= pu then relax(o, Geo.Straight(self.model, pu, o)) end end
  end
  self.dist[src.i] = d
  return d
end

-- Walking cost between two points on one continent: yards, label. Uses zone crossings when the maps differ.
function Travel:Walk(a, b)
  if a.map == b.map then
    local y, q = Geo.Straight(self.model, a, b)
    if y then return y, "straight line on this map (approx.)" end
    return nil, q == "map-unscaled" and "map size unknown" or "unknown"
  end
  local best
  for _, pa in ipairs(self.byMap[a.map] or EMPTY) do
    local d1 = Geo.Straight(self.model, a, pa)
    if d1 then
      local dist = self:FromPin(pa)
      for _, pb in ipairs(self.byMap[b.map] or EMPTY) do
        local mid = dist[pb.i]
        local d2 = mid and Geo.Straight(self.model, pb, b)
        if d2 and (not best or d1 + mid + d2 < best) then best = d1 + mid + d2 end
      end
    end
  end
  if best then return best, "via zone borders, straight lines inside zones (approx.)" end
  local y = Geo.Straight(self.model, a, b)
  if y then return y, "straight line across zones, no border data (approx.)" end
  return nil, "no known route"
end

-- A number for the point's map and CACHE_GRID cell (numbers, not strings: this runs tens of thousands of times a plan).
local floor = math.floor
local function cell(p)
  local cx = floor((p.x or 0) / Geo.CACHE_GRID) + 128
  local cy = floor((p.y or 0) / Geo.CACHE_GRID) + 128
  if cx < 0 then cx = 0 elseif cx > 255 then cx = 255 end
  if cy < 0 then cy = 0 elseif cy > 255 then cy = 255 end
  return p.map * 65536 + cx * 256 + cy
end
Geo.Cell = cell

-- Walking distance from a flight node to every zone-crossing pin (computed once per node): [pin index] = yards.
function Travel:NodePins(n)
  local d = self.nodePins and self.nodePins[n.id]
  if d then return d end
  self.nodePins = self.nodePins or {}
  d = {}
  for _, pb in ipairs(self.byMap[n.map] or EMPTY) do
    local leg = Geo.Straight(self.model, pb, n)
    if leg then
      for i, v in pairs(self:FromPin(pb)) do
        if d[i] == nil or v + leg < d[i] then d[i] = v + leg end
      end
    end
  end
  self.nodePins[n.id] = d
  return d
end

-- Walking cost between a point and a flight node (walking is symmetric here), cached per map cell. Same as
-- Travel:Walk, through the node's precomputed distances to the zone crossings.
function Travel:WalkNode(p, n)
  local row = self.walkCache[n.id]
  if not row then row = {}; self.walkCache[n.id] = row end
  local key = cell(p)
  local c = row[key]
  if c ~= nil then return c or nil end
  if p.map == n.map then
    c = Geo.Straight(self.model, p, n)
  else
    local d = self:NodePins(n)
    for _, pa in ipairs(self.byMap[p.map] or EMPTY) do
      local mid = d[pa.i]
      local leg = mid and Geo.Straight(self.model, p, pa)
      if leg and (not c or leg + mid < c) then c = leg + mid end
    end
    c = c or Geo.Straight(self.model, p, n) -- no border data: the straight line, as Travel:Walk does
  end
  row[key] = c or false
  return c
end

-- Cost between two points on one continent: yards, label. Walking, or walking to a known flight point, flying and
-- walking on, whichever is less.
function Travel:Continental(a, b)
  local w, label = self:Walk(a, b)
  if #self.nodes < 2 then return w, label end
  local cont, s = Geo.World(self.model, a.map, a.x, a.y), Geo.Straight(self.model, a, b)
  if not cont then return w, label end
  -- no flight can beat walking that is shorter than one flight's overhead plus the straight line flown
  if w and s and w <= Geo.FLIGHT_OVERHEAD + s / Geo.FLIGHT_SPEEDUP then return w, label end
  -- the flight points nearest each end (by straight line) get an exact walking estimate; farther ones are not tried
  local on = self.nodesOn and self.nodesOn[cont]
  if not on or #on < 2 then return w, label end
  local function nearest(p)
    local _, px, py = Geo.World(self.model, p.map, p.x, p.y)
    local list = {}
    for _, n in ipairs(on) do
      local _, nx, ny = Geo.World(self.model, n.map, n.x, n.y)
      list[#list + 1] = { n = n, d = (px - nx) ^ 2 + (py - ny) ^ 2 }
    end
    table.sort(list, function(x, y) if x.d ~= y.d then return x.d < y.d end return x.n.id < y.n.id end)
    local out = {}
    for i = 1, math.min(Geo.FLIGHT_NEAREST, #list) do out[i] = { n = list[i].n, y = self:WalkNode(p, list[i].n) } end
    return out
  end
  local from, to = nearest(a), nearest(b)
  local best, bf, bt
  for _, f in ipairs(from) do
    local d = f.y and self.fly[f.n.id]
    if d then
      for _, t in ipairs(to) do
        local air = t.y and t.n ~= f.n and d[t.n.id]
        if air then
          local y = f.y + Geo.FLIGHT_OVERHEAD + air + t.y
          if not best or y < best then best, bf, bt = y, f.n, t.n end
        end
      end
    end
  end
  if best and (not w or best < w) then
    return best, string.format("fly %s to %s (flight counted as a quarter of walking, approx.)", bf.name, bt.name), bf, bt
  end
  return w, label
end

-- The border crossing to walk to first on the way from a to b (both on one continent, different maps): the pin on
-- a's map that starts the shortest walk, or nil without border data.
function Travel:ExitPin(a, b)
  local best, bp
  for _, pa in ipairs(self.byMap[a.map] or EMPTY) do
    local d1 = Geo.Straight(self.model, a, pa)
    if d1 then
      local dist = self:FromPin(pa)
      for _, pb in ipairs(self.byMap[b.map] or EMPTY) do
        local mid = dist[pb.i]
        local d2 = mid and Geo.Straight(self.model, pb, b)
        if d2 and (not best or d1 + mid + d2 < best) then best, bp = d1 + mid + d2, pa end
      end
    end
  end
  return bp
end

-- Where to head first from a to reach b, on a's own map, for an arrow that leads the way instead of pointing across
-- the continent: nil when b is on a's map (go straight there), else { map, x, y, kind, to, name }:
--   kind "border": the zone crossing into map `to` (walk out of this zone);
--   kind "flight": the flight master `name`, when flying is the cheaper way (Travel:Continental);
--   kind "boat" / "zeppelin" / ...: the dock `name` of the cheapest crossing to b's continent.
-- The same choices Travel:Cost makes, so the arrow follows the route the estimate assumes.
function Travel:NextHop(a, b, depth)
  if not (a and b and a.map and b.map) or a.map == b.map then return nil end
  if Geo.IsInstance(self.model, a.map) or Geo.IsInstance(self.model, b.map) then return nil end
  depth = (depth or 0) + 1
  if depth > 3 then return nil end
  local ca, cb = Geo.World(self.model, a.map, a.x, a.y), Geo.World(self.model, b.map, b.x, b.y)
  if not (ca and cb) then return nil end
  -- p on another map: head for it first (a flight master is walked to; a dock may be flown to)
  local function onMyMap(p, hop, walk)
    if p.map == a.map then return hop end
    if walk then
      local pin = self:ExitPin(a, p)
      return pin and { map = pin.map, x = pin.x, y = pin.y, kind = "border", to = pin.to } or hop
    end
    return self:NextHop(a, p, depth) or hop
  end
  if ca ~= cb then
    local y, pick
    for _, tr in ipairs(self.transports) do
      for _, dir in ipairs({ { tr.a, tr.b }, { tr.b, tr.a } }) do
        local from, to = dir[1], dir[2]
        if Geo.World(self.model, from.map, from.x, from.y) == ca and Geo.World(self.model, to.map, to.x, to.y) == cb then
          local d1 = self:Cost(a, from)
          local d2 = d1 and self:Cost(to, b)
          if d2 and (not y or d1 + d2 < y) then y, pick = d1 + d2, { from = from, to = to, kind = tr.kind } end
        end
      end
    end
    if not pick then return nil end
    local f = pick.from
    return onMyMap(f, { map = f.map, x = f.x, y = f.y, kind = pick.kind, name = f.name, to = pick.to.name })
  end
  local _, _, bf, bt = self:Continental(a, b)
  if bf then
    return onMyMap(bf, { map = bf.map, x = bf.x, y = bf.y, kind = "flight", name = bf.name, to = bt.name }, true)
  end
  local pin = self:ExitPin(a, b)
  return pin and { map = pin.map, x = pin.x, y = pin.y, kind = "border", to = pin.to } or nil
end

-- Travel cost from a to b: yards (or nil when unknown), a short label saying how it was estimated.
function Travel:Cost(a, b)
  if not (a and b and a.map and b.map) then return nil, "position unknown" end
  if a.map == b.map and #self.nodes < 2 then return self:Continental(a, b) end
  if a.map ~= b.map and (Geo.IsInstance(self.model, a.map) or Geo.IsInstance(self.model, b.map)) then return nil, "inside an instance" end
  local ka, kb = cell(a), cell(b)
  local row = self.cache[ka]
  if not row then row = {}; self.cache[ka] = row end
  local c = row[kb]
  if c then return c[1], c[2] end
  local ca, cb = Geo.World(self.model, a.map, a.x, a.y), Geo.World(self.model, b.map, b.x, b.y)
  local y, label
  if a.map == b.map then
    y, label = self:Continental(a, b)
  elseif ca and cb and ca == cb then
    y, label = self:Continental(a, b)
  elseif ca and cb then
    for _, tr in ipairs(self.transports) do
      for _, dir in ipairs({ { tr.a, tr.b }, { tr.b, tr.a } }) do
        local from, to = dir[1], dir[2]
        if Geo.World(self.model, from.map, from.x, from.y) == ca and Geo.World(self.model, to.map, to.x, to.y) == cb then
          local d1 = self:Cost(a, from) -- same continent: cached per cell like any other cost
          local d2 = d1 and self:Cost(to, b)
          if d2 and (not y or d1 + Geo.TRANSFER_PENALTY + d2 < y) then
            y = d1 + Geo.TRANSFER_PENALTY + d2
            label = string.format("by %s %s to %s (transfer counted as a fixed penalty, not a time)", tr.kind, from.name or "?", to.name or "?")
          end
        end
      end
    end
    if not y then label = "no known connection between these continents" end
  else
    label = "map size unknown"
  end
  row[kb] = { y, label }
  return y, label
end
