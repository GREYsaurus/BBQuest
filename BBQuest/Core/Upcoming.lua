-- BB Quest: quests that open in the next few levels ("coming up")
-- SPDX-License-Identifier: GPL-3.0-only
--
-- The route leaves out quests the character cannot take yet (Eligibility "blocked_level"). This lists the ones that
-- open within the next `levels` levels, nearest givers first, so a player can plan the next trip. Nothing is routed.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Up = {}
BBQ.Upcoming = Up

Up.LEVELS = 2
Up.MAX = 8

-- o = { level, pos, travel, levels, max }. Returns entries { id, name, opensAt, point (nearest giver, with .who),
-- yards, how }, sorted by the level they open at, then by distance (unknown last); and the total found.
-- Only givers on your continent count when your position is known (straight lines pick the candidates; travel
-- estimates are computed for the shown ones only).
function Up.List(model, eval, o)
  local level, levels = o.level or 1, o.levels or Up.LEVELS
  local max = o.max or Up.MAX
  local pos, travel = o.pos, o.travel
  local found = {}
  for _, id in ipairs(eval.byState.blocked_level or EMPTY) do
    local info = eval.info[id]
    local at = info and info.opensAt
    if at and at > level and at <= level + levels then
      local q = model:Quest(id)
      local best, bd
      for _, p in ipairs(model:StartPoints(q)) do
        local d = pos and BBQ.Geo.Straight(model, pos, p)
        if not pos or d then
          if not best or (d and (not bd or d < bd)) then best, bd = p, d end
        end
      end
      if best then found[#found + 1] = { id = id, name = q.name, opensAt = at, point = best, straight = bd } end
    end
  end
  table.sort(found, function(a, b)
    if a.opensAt ~= b.opensAt then return a.opensAt < b.opensAt end
    local x, y = a.straight or math.huge, b.straight or math.huge
    if x ~= y then return x < y end
    return a.id < b.id
  end)
  local out = {}
  for i = 1, math.min(max, #found) do
    local e = found[i]
    if pos and travel then e.yards, e.how = travel:Cost(pos, e.point) end
    out[i] = e
  end
  return out, #found
end

-- One line: "Level 12: The Ruins of Stonetalon - Seereth Stonebreak, The Barrens (about 900 yards)".
function Up.Text(model, e)
  local where = e.point and e.point.map and model:MapName(e.point.map) or "?"
  local dist = e.yards and string.format(" (about %d yards)", math.floor(e.yards + 0.5)) or ""
  return string.format("Level %d: %s - %s, %s%s", e.opensAt, e.name or ("quest " .. e.id), e.point and e.point.who or "?", where, dist)
end
