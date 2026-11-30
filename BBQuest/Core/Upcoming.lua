-- BB Quest: quests that open in the next few levels ("coming up")
-- SPDX-License-Identifier: GPL-3.0-only
--
-- The route leaves out quests the character cannot take yet. This lists the ones that open soon, so a player can plan
-- the next trip: those that open within the next `levels` levels (Eligibility "blocked_level"), and those that open
-- once you turn in a quest you are on (Eligibility "blocked_prereq" whose every missing prerequisite is in your log;
-- `after` = those quests). Nothing is routed.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Up = {}
BBQ.Upcoming = Up

Up.LEVELS = 2
Up.MAX = 8

-- The quests in your log (taken or ready to turn in) that a quest blocked only by prerequisites waits for: a list of
-- ids, or nil when one of its missing prerequisites is not in your log (or it waits for something else, an item).
local function waitsOnLog(eval, info)
  if not info or info.item or info.reason ~= "prerequisite" or not info.needs or #info.needs == 0 then return nil end
  local function onLog(id) local s = eval.state[id]; return s == "inprogress" or s == "ready" end
  local after = {}
  for _, n in ipairs(info.needs) do
    if n.any then
      local hit
      for _, p in ipairs(n.any) do if onLog(p) then hit = p break end end
      if not hit then return nil end
      after[#after + 1] = hit
    elseif n.id then
      if not onLog(n.id) then return nil end
      after[#after + 1] = n.id
    else
      return nil
    end
  end
  return after
end

-- o = { level, pos, travel, levels, max, ahead (the difficulty setting) }. Returns entries { id, name, opensAt, after (quest ids in your log it waits
-- for, or nil), point (nearest giver, with .who), yards, how }, and the total found. Order: the quests that open
-- after a turn-in first (opensAt only when that is above your level too), then by the level they open at, then by
-- distance (unknown last). Only givers on your continent count when your position is known (straight lines pick the
-- candidates; travel estimates are computed for the shown ones only).
function Up.List(model, eval, o)
  local level, levels = o.level or 1, o.levels or Up.LEVELS
  local max = o.max or Up.MAX
  local pos, travel = o.pos, o.travel
  local found = {}
  local function add(id, at, after)
    local q = model:Quest(id)
    local best, bd
    for _, p in ipairs(model:StartPoints(q)) do
      local d = pos and BBQ.Geo.Straight(model, pos, p)
      if not pos or d then
        if not best or (d and (not bd or d < bd)) then best, bd = p, d end
      end
    end
    if best then found[#found + 1] = { id = id, name = q.name, opensAt = at, after = after, point = best, straight = bd } end
  end
  for _, id in ipairs(eval.byState.blocked_level or EMPTY) do
    local info = eval.info[id]
    local at = info and info.opensAt
    if at and at > level and at <= level + levels then add(id, at) end
  end
  -- waiting on a quest in your log: its own level counts too (required level, or the difficulty of a quest far above)
  for _, id in ipairs(eval.byState.blocked_prereq or EMPTY) do
    local after = waitsOnLog(eval, eval.info[id])
    if after then
      local q = model:Quest(id)
      local at = math.max(q.reqLevel or 1, (q.level or 0) - (o.ahead or BBQ.Eligibility.DEFAULT_AHEAD))
      if at <= level + levels then add(id, at > level and at or nil, after) end
    end
  end
  table.sort(found, function(a, b)
    if (a.after == nil) ~= (b.after == nil) then return a.after ~= nil end
    local la, lb = a.opensAt or level, b.opensAt or level
    if la ~= lb then return la < lb end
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

-- The quests an entry waits for, by name: "Plainstrider Menace" or "Plainstrider Menace and Raptor Thieves".
function Up.AfterText(model, e)
  local names = {}
  for _, id in ipairs(e.after or EMPTY) do
    local q = model:Quest(id)
    names[#names + 1] = q and q.name or ("quest " .. id)
  end
  return U.Join(names)
end

-- One line: "Level 12: The Ruins of Stonetalon - Seereth Stonebreak, The Barrens (about 900 yards)", or for one that
-- opens after a turn-in "After Plainstrider Menace: Raptor Thieves - Gazrog, ..." ("After X, level 12: ..." when its
-- level is above yours too).
function Up.Text(model, e)
  local where = e.point and e.point.map and model:MapName(e.point.map) or "?"
  local dist = e.yards and string.format(" (about %d yards)", math.floor(e.yards + 0.5)) or ""
  local when
  if e.after then
    when = "After " .. Up.AfterText(model, e) .. (e.opensAt and string.format(", level %d", e.opensAt) or "")
  else
    when = string.format("Level %d", e.opensAt)
  end
  return string.format("%s: %s - %s, %s%s", when, e.name or ("quest " .. e.id), e.point and e.point.who or "?", where, dist)
end
