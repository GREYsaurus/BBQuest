-- BB Quest - Completionist: map geometry and travel cost estimates
-- Copyright (C) 2026 BB Quest contributors. World conversion adapted from Questwarden (C) 2026 GREYsaurus.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Honest geography, in this order of trust:
--   * same map, with the map's size known: straight line in yards ("approx.": no terrain, walls or cliffs);
--   * different maps on one continent: through known zone crossings (OneForAll's Map Landmarks transitions, from
--     Carbonite), straight lines inside each map; without a crossing path, the straight world line (approx.);
--   * different continents: through a known boat or zeppelin of your faction, with a fixed transfer penalty (a
--     ranking weight, NOT a travel time); without one: unknown;
--   * an instance interior, a map without geometry or a continent without connection: unknown (nil), never 0.
-- Raw map percentages of different maps are never compared.
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
local BBQ = FLT.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Geo = {}
BBQ.Geo = Geo

Geo.TRANSFER_PENALTY = 1500  -- yards-equivalent added for a boat / zeppelin ride (ranking only)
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
function Travel.New(model, transitions, transports, faction)
  local t = setmetatable({ model = model, pins = {}, byMap = {}, transports = {}, cache = {}, dist = {} }, Travel)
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
  return t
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

-- Cost between two points on one continent: yards, label. Uses zone crossings when the maps differ.
function Travel:Continental(a, b)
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

local function cell(p) return math.floor((p.x or 0) / Geo.CACHE_GRID) .. ":" .. math.floor((p.y or 0) / Geo.CACHE_GRID) end

-- Travel cost from a to b: yards (or nil when unknown), a short label saying how it was estimated.
function Travel:Cost(a, b)
  if not (a and b and a.map and b.map) then return nil, "position unknown" end
  if a.map == b.map then return self:Continental(a, b) end
  if Geo.IsInstance(self.model, a.map) or Geo.IsInstance(self.model, b.map) then return nil, "inside an instance" end
  local key = a.map .. ":" .. cell(a) .. ">" .. b.map .. ":" .. cell(b)
  local c = self.cache[key]
  if c then return c[1], c[2] end
  local ca, cb = Geo.World(self.model, a.map, a.x, a.y), Geo.World(self.model, b.map, b.x, b.y)
  local y, label
  if ca and cb and ca == cb then
    y, label = self:Continental(a, b)
  elseif ca and cb then
    for _, tr in ipairs(self.transports) do
      for _, dir in ipairs({ { tr.a, tr.b }, { tr.b, tr.a } }) do
        local from, to = dir[1], dir[2]
        if Geo.World(self.model, from.map, from.x, from.y) == ca and Geo.World(self.model, to.map, to.x, to.y) == cb then
          local d1 = self:Continental(a, from)
          local d2 = d1 and self:Continental(to, b)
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
  self.cache[key] = { y, label }
  return y, label
end
