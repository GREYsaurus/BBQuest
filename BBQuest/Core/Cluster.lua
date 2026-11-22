-- BB Quest: shared work between quests
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Groups open objectives into work areas from actual data relationships, never from similar titles:
--   * shared kill   - two kill objectives on the same NPC: one kill counts for every quest that needs that NPC
--                     (how quest kill credit works); "confirmed shared progress";
--   * shared mobs   - item objectives dropped by the same NPCs, or a kill target that also drops another quest's
--                     item: the same farming spot, but each item drops on its own roll - progress is NOT guaranteed
--                     to come together;
--   * same object   - the same game object is used or looted for both;
--   * nearby        - different targets whose chosen spots are close (simple geographic proximity).
-- Objectives on different maps, or on an instance map and an outdoor map, are never grouped.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U, Geo = BBQ.Util, BBQ.Geo
local EMPTY = U.EMPTY

local C = {}
BBQ.Cluster = C

C.NEAR = 150         -- yards: different targets this close are one work area
C.SHARED_NEAR = 400  -- yards: the same targets this close are one work area (the mobs roam between the spots)

C.RELATION_TEXT = {
  kill = "same mobs to kill - each kill counts for every quest that needs it",
  mobs = "same mobs drop the items - drops roll separately, so progress may not come together",
  object = "same objects",
  nearby = "nearby",
}
local STRENGTH = { kill = 4, object = 3, mobs = 2, nearby = 1 }

-- How two objective tasks relate: "kill" | "mobs" | "object" | nil (no shared targets).
function C.Relation(a, b)
  local shared = false
  for t in pairs(a.obj.targets) do if b.obj.targets[t] then shared = t break end end
  if not shared then return nil end
  if shared:find("^object:") then return "object" end
  if a.obj.kind == "kill" and b.obj.kind == "kill" then return "kill" end
  return "mobs"
end

-- tasks: list of { quest = id, obj = objective (Objectives.For), spot = {map,x,y} }.
-- Returns clusters: list of { map, x, y, tasks = {...}, quests = {ids sorted}, relations = { {a, b, kind} },
-- strongest = "kill"|"mobs"|"object"|"nearby"|nil }. Deterministic: tasks are processed in (quest, idx) order.
function C.Build(model, tasks)
  table.sort(tasks, function(a, b)
    if a.quest ~= b.quest then return a.quest < b.quest end
    return a.obj.idx < b.obj.idx
  end)
  local parent = {}
  for i = 1, #tasks do parent[i] = i end
  local function find(i) while parent[i] ~= i do parent[i] = parent[parent[i]]; i = parent[i] end return i end
  local rel = {}
  for i = 1, #tasks do
    for j = i + 1, #tasks do
      local a, b = tasks[i], tasks[j]
      if a.spot.map == b.spot.map then
        local d = Geo.Straight(model, a.spot, b.spot)
        local linked, kind = false, nil
        if a.quest ~= b.quest then
          kind = C.Relation(a, b)
          if kind and d and d <= C.SHARED_NEAR then linked = true
          elseif d and d <= C.NEAR then linked, kind = true, kind or "nearby" end
        elseif d and d <= C.NEAR then
          -- the same quest's objectives in one place are one piece of work (never described as shared)
          linked, kind = true, "nearby"
        end
        if linked then
          local ri, rj = find(i), find(j)
          if ri ~= rj then if ri < rj then parent[rj] = ri else parent[ri] = rj end end
          rel[#rel + 1] = { i, j, kind }
        end
      end
    end
  end
  local byRoot, order = {}, {}
  for i, t in ipairs(tasks) do
    local r = find(i)
    if not byRoot[r] then byRoot[r] = { tasks = {}, relations = {}, map = t.spot.map }; order[#order + 1] = r end
    table.insert(byRoot[r].tasks, t)
  end
  for _, e in ipairs(rel) do
    local c = byRoot[find(e[1])]
    c.relations[#c.relations + 1] = { a = tasks[e[1]], b = tasks[e[2]], kind = e[3] }
    if not c.strongest or STRENGTH[e[3]] > STRENGTH[c.strongest] then c.strongest = e[3] end
  end
  local out = {}
  for _, r in ipairs(order) do
    local c = byRoot[r]
    local sx, sy, seen = 0, 0, {}
    c.quests = {}
    for _, t in ipairs(c.tasks) do
      sx, sy = sx + t.spot.x, sy + t.spot.y
      if not seen[t.quest] then seen[t.quest] = true; c.quests[#c.quests + 1] = t.quest end
    end
    table.sort(c.quests)
    c.x, c.y = sx / #c.tasks, sy / #c.tasks
    c.key = "work:" .. table.concat(c.quests, ",") .. "@" .. c.map
    out[#out + 1] = c
  end
  return out
end

-- Short description of a cluster's shared work, e.g. "Sting of the Scorpid + Cutting Teeth: same mobs to kill ...".
function C.Describe(model, c)
  local seen, parts = {}, {}
  for _, r in ipairs(c.relations) do
    if r.kind ~= "nearby" then
      local key = math.min(r.a.quest, r.b.quest) .. ":" .. math.max(r.a.quest, r.b.quest) .. ":" .. r.kind
      if not seen[key] then
        seen[key] = true
        local qa, qb = model:Quest(r.a.quest), model:Quest(r.b.quest)
        parts[#parts + 1] = string.format("%s + %s: %s (%s)", qa and qa.name or r.a.quest, qb and qb.name or r.b.quest,
          C.RELATION_TEXT[r.kind], r.a.obj.name or "?")
      end
    end
  end
  if #parts == 0 and #c.quests > 1 then parts[1] = "objectives close together" end
  return parts
end
