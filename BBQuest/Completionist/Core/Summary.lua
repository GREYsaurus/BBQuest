-- BB Quest - Completionist: zone totals and the missing list
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Totals always say what they count. For a zone (a quest's home map: where it is picked up, else turned in):
--   countable = every quest BB Quest knows there that this character could ever do; NOT counted are quests for
--               other races / classes / factions ("ineligible"), quests closed for good ("unavailable": the other
--               branch was chosen, a lead-in whose target is taken), and records without data ("missing");
--   done      = completed (any evidence);
--   excluded  = countable, but switched off in the settings or ignored by you (still part of the denominator,
--               shown apart so "100%" never hides them);
--   unknown   = completion cannot be determined on this client.
-- Mutually exclusive quests (one of a group can be done) count ONCE: the group is done when any member is done,
-- and its state is the most advanced state of its members.
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
local BBQ = FLT.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Summary = {}
BBQ.Summary = Summary

local NOT_COUNTED = { ineligible = true, unavailable = true, missing = true }
-- most advanced first: the state a group of exclusive quests shows
local RANK = { completed = 1, ready = 2, inprogress = 3, available = 4, blocked_level = 5, blocked_prereq = 6,
               unknown = 7, excluded = 8, unavailable = 9, ineligible = 10, missing = 11 }

-- Exclusive groups over the given quest ids: { [id] = groupRootId }.
local function groups(model, ids)
  local parent = {}
  local function find(i) while parent[i] and parent[i] ~= i do i = parent[i] end return i end
  for _, id in ipairs(ids) do parent[id] = parent[id] or id end
  for _, id in ipairs(ids) do
    for other in pairs(model:ExclusiveOf(id)) do
      if parent[other] then
        local a, b = find(id), find(other)
        if a ~= b then if a < b then parent[b] = a else parent[a] = b end end
      end
    end
  end
  local out = {}
  for _, id in ipairs(ids) do out[id] = find(id) end
  return out
end

-- Units for counting: list of { ids = {...}, state = s } (an exclusive group is one unit).
function Summary.Units(model, eval, ids)
  local g = groups(model, ids)
  local byRoot, order = {}, {}
  for _, id in ipairs(ids) do
    local r = g[id]
    local u = byRoot[r]
    if not u then u = { ids = {} }; byRoot[r] = u; order[#order + 1] = r end
    u.ids[#u.ids + 1] = id
    local s = eval.state[id] or "missing"
    if not u.state or RANK[s] < RANK[u.state] then u.state = s end
  end
  local out = {}
  for _, r in ipairs(order) do out[#out + 1] = byRoot[r] end
  return out
end

-- Totals for a list of quest ids.
function Summary.Count(model, eval, ids)
  local t = { countable = 0, done = 0, excluded = 0, unknown = 0, open = 0, notCounted = 0, states = {}, quests = #ids }
  for _, u in ipairs(Summary.Units(model, eval, ids)) do
    t.states[u.state] = (t.states[u.state] or 0) + 1
    if NOT_COUNTED[u.state] then t.notCounted = t.notCounted + 1
    else
      t.countable = t.countable + 1
      if u.state == "completed" then t.done = t.done + 1
      elseif u.state == "excluded" then t.excluded = t.excluded + 1
      elseif u.state == "unknown" then t.unknown = t.unknown + 1
      else t.open = t.open + 1 end
    end
  end
  t.pct = t.countable > 0 and math.floor(t.done / t.countable * 1000 + 0.5) / 10 or nil
  return t
end

-- One row per map with quests: { map, name, totals } sorted by name, and the quests without a known home map.
function Summary.Zones(model, eval)
  local rows, homeless = {}, {}
  local byMap = {}
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    local m = q and model:HomeMap(q)
    if m then
      byMap[m] = byMap[m] or {}
      table.insert(byMap[m], id)
    else
      homeless[#homeless + 1] = id
    end
  end
  for map, ids in pairs(byMap) do
    local t = Summary.Count(model, eval, ids)
    if t.countable > 0 then rows[#rows + 1] = { map = map, name = model:MapName(map), totals = t, ids = ids } end
  end
  table.sort(rows, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.map < b.map end)
  return rows, homeless
end

function Summary.ZoneIds(model, map)
  local out = {}
  for _, id in ipairs(model:QuestsOnMap(map)) do out[#out + 1] = id end
  table.sort(out)
  return out
end

-- The missing list of a zone: countable quests not done, grouped by state, lowest level first, with the reason.
-- Returns list of { id, name, level, state, reason }.
function Summary.Missing(model, eval, ids)
  local out = {}
  for _, u in ipairs(Summary.Units(model, eval, ids)) do
    if not NOT_COUNTED[u.state] and u.state ~= "completed" then
      -- the representative of a group: the member in the group's state, lowest id
      local rep
      for _, id in ipairs(u.ids) do if eval.state[id] == u.state and (not rep or id < rep) then rep = id end end
      local q = model:Quest(rep)
      out[#out + 1] = {
        id = rep, name = q and q.name or ("quest " .. rep), level = q and ((q.level and q.level > 0) and q.level or q.reqLevel),
        state = u.state, reason = BBQ.Eligibility.Explain(model, u.state, eval.info[rep]),
        group = #u.ids > 1 and u.ids or nil,
      }
    end
  end
  table.sort(out, function(a, b)
    if a.state ~= b.state then return RANK[a.state] < RANK[b.state] end
    local la, lb = a.level or 999, b.level or 999
    if la ~= lb then return la < lb end
    return a.id < b.id
  end)
  return out
end

-- Prerequisite chain of a quest, depth first: list of { id, depth, state, kind = "all"|"any" } (cycles cut).
function Summary.Chain(model, eval, id, out, depth, seen)
  out, depth, seen = out or {}, depth or 0, seen or {}
  if seen[id] or depth > 12 then return out end
  seen[id] = true
  local q = model:Quest(id)
  for _, p in ipairs(q and q.preAll or EMPTY) do
    out[#out + 1] = { id = p, depth = depth, state = eval.state[p] or "missing", kind = "all" }
    Summary.Chain(model, eval, p, out, depth + 1, seen)
  end
  for _, p in ipairs(q and q.preAny or EMPTY) do
    out[#out + 1] = { id = p, depth = depth, state = eval.state[p] or "missing", kind = "any" }
    Summary.Chain(model, eval, p, out, depth + 1, seen)
  end
  return out
end
