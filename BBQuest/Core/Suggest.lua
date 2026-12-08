-- BB Quest: next-zone suggestions
-- SPDX-License-Identifier: GPL-3.0-only
--
-- When the route has nothing left in the maps it covers, which zone is worth going to next? A candidate zone is any
-- outdoor map outside the route's maps where this character has work waiting:
--   * pickups:  quests in state "available" whose giver stands there;
--   * turn-ins: quests in state "ready" (finished, in the log) whose turn-in is there.
-- Zones are ranked with the route preset's own weights, so the suggestion follows the same priorities as the route
-- (lower levels first, nearby wins, more work in one place wins):
--   cost = wL * level term (the zone's lowest pickup level vs the lowest of all candidates)
--        + wT * travel term (from you to the zone's nearest giver, on a zone-sized scale: TRAVEL_HALF yards give 0.5;
--               the route's own 500-yard scale would make every trip between zones look equally far)
--        + Score.UNKNOWN_ROUTE when that travel is unknown
--        - COUNT_WEIGHT * wS * shared term (more quests in one zone: 1 - 1/n; damped so a far zone with a few more
--               quests does not beat a near one)
-- Pure Lua, no WoW API. Quests without a known giver position (item-started, missing data) are not counted.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Suggest = {}
BBQ.Suggest = Suggest

Suggest.MAX = 3
Suggest.TRAVEL_HALF = 2000
Suggest.COUNT_WEIGHT = 0.5

local questLevel = U.QuestLevel

-- A quest the route would not pick up there: Friend of the Library is offered only while you carry a library book
-- (Model.NEEDS_A_BOOK), and the route waits for one (Planner Sim:HasBookFor). Counting it sent you to Undercity,
-- where the route had nothing, and from there to the next zone, and back.
local function needsABook(model, q, hasItem)
  local books = model:BooksFor(q)
  if not books then return false end
  for item in pairs(books) do if hasItem and hasItem(item) then return false end end
  return true
end

-- o = { pos = {map, x, y} | nil, travel = Geo.Travel | nil, preset = name, exclude = { [map] = true }, max = n,
--       hasItem = function(itemId) -> bool | nil (no book in your bags without it), level = your level }
-- Returns a ranked list of zones:
--   { map, name, pickups = {ids}, turnins = {ids}, minLevel, maxLevel, point = {map, x, y, who}, yards, how, cost, why }
-- and the number of candidate zones before the cut to `max`.
function Suggest.Zones(model, eval, o)
  o = o or {}
  local exclude = o.exclude or EMPTY
  -- Leveling (beta): a pickup the route skips there (far below you, leading to nothing: Leveling.Skip) is no reason to
  -- go. Counting them sent a level 31 Hunter to Thunder Bluff ("7 quests to pick up, level 8-34"), where the route took
  -- none, and the zone stayed the suggestion while standing in it.
  local skipLow = o.preset == "leveling" and o.level and BBQ.Leveling and BBQ.Leveling.Skip
  local zones, order = {}, {}
  local function usable(map)
    if not map or exclude[map] then return false end
    local m = model:Map(map)
    return m ~= nil and m.rect ~= nil and not BBQ.Geo.IsInstance(model, map)
  end
  for _, id in ipairs(model:QuestIds()) do
    local st = eval.state[id]
    local q = model:Quest(id)
    -- a library book is picked up where it lies, not at its giver: not a reason to go to the giver's zone
    -- nor is a quest that starts from a rare drop you do not have (the Pendant of Myzrael)
    local starter = st == "available" and model:StarterItem(q)
    local rare = starter and model:RareStarter(starter) and not (o.hasItem and o.hasItem(starter))
    local skipped = st == "available" and skipLow and skipLow(model, id, o.level)
    if (st == "available" and not skipped and not model:FoundAt(q) and not needsABook(model, q, o.hasItem) and not rare)
      or st == "ready" then
      local pts = st == "available" and model:StartPoints(q) or model:EndPoints(q)
      local counted = {}
      for _, p in ipairs(pts) do
        if usable(p.map) then
          local z = zones[p.map]
          if not z then
            z = { map = p.map, name = model:MapName(p.map), pickups = {}, turnins = {}, points = {} }
            zones[p.map] = z
            order[#order + 1] = p.map
          end
          if not counted[p.map] then
            counted[p.map] = true
            if st == "available" then
              z.pickups[#z.pickups + 1] = id
              local lv = questLevel(q)
              if lv then
                z.minLevel = math.min(z.minLevel or lv, lv)
                z.maxLevel = math.max(z.maxLevel or lv, lv)
              end
            else
              z.turnins[#z.turnins + 1] = id
            end
          end
          z.points[#z.points + 1] = p
        end
      end
    end
  end

  local pos = o.pos and o.pos.map and o.pos.x and o.pos or nil
  local lowest
  for _, map in ipairs(order) do
    local z = zones[map]
    if z.minLevel and (not lowest or z.minLevel < lowest) then lowest = z.minLevel end
  end
  local w = BBQ.Score.Preset(o.preset)
  local list = {}
  for _, map in ipairs(order) do
    local z = zones[map]
    -- the zone's nearest giver by straight line (cheap); the travel estimate is computed once, for that point
    local best, bd = z.points[1], nil
    if pos then
      for _, p in ipairs(z.points) do
        local d = BBQ.Geo.Straight(model, pos, p)
        if d and (not bd or d < bd) then best, bd = p, d end
      end
    end
    z.point = best
    if pos and o.travel then z.yards, z.how = o.travel:Cost(pos, best)
    else z.how = "your position is unknown" end
    local n = #z.pickups + #z.turnins
    local travel = z.yards and z.yards / (z.yards + Suggest.TRAVEL_HALF) or 1
    local cost = w.wL * BBQ.Score.Level(z.minLevel, lowest) + w.wT * travel - Suggest.COUNT_WEIGHT * w.wS * BBQ.Score.Shared(n)
    if z.yards == nil then cost = cost + BBQ.Score.UNKNOWN_ROUTE end
    z.cost = U.Round(cost, 6)
    z.points = nil
    local why = {}
    if #z.pickups > 0 then
      why[#why + 1] = string.format("%d %s to pick up, level %s", #z.pickups, #z.pickups == 1 and "quest" or "quests",
        z.minLevel == z.maxLevel and tostring(z.minLevel or "?") or (tostring(z.minLevel) .. "-" .. tostring(z.maxLevel)))
    end
    if #z.turnins > 0 then why[#why + 1] = string.format("%d to turn in", #z.turnins) end
    why[#why + 1] = z.yards and string.format("about %d yd from you, %s", math.floor(z.yards / 10 + 0.5) * 10, z.how)
      or ("distance unknown: " .. tostring(z.how))
    z.why = why
    list[#list + 1] = z
  end
  table.sort(list, function(a, b)
    if a.cost ~= b.cost then return a.cost < b.cost end
    local la, lb = a.minLevel or 999, b.minLevel or 999
    if la ~= lb then return la < lb end
    return a.map < b.map
  end)
  local total = #list
  local max = o.max or Suggest.MAX
  for i = #list, max + 1, -1 do list[i] = nil end
  return list, total
end

-- One line for chat and the next-step frame.
function Suggest.Text(z)
  local parts = {}
  if #z.pickups > 0 then
    parts[#parts + 1] = string.format("%d %s, level %s", #z.pickups, #z.pickups == 1 and "quest" or "quests",
      z.minLevel == z.maxLevel and tostring(z.minLevel or "?") or (tostring(z.minLevel) .. "-" .. tostring(z.maxLevel)))
  end
  if #z.turnins > 0 then parts[#parts + 1] = string.format("%d to turn in", #z.turnins) end
  if z.yards then parts[#parts + 1] = string.format("~%d yd", math.floor(z.yards / 10 + 0.5) * 10) end
  return z.name .. " (" .. table.concat(parts, ", ") .. ")"
end
