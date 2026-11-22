-- BB Quest: dungeon runs - "you will soon outlevel this dungeon's quests"
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Two pure functions (no WoW API):
--   * DungeonRun.Suggestions: dungeons (not raids) whose open quests this character will soon outlevel. A dungeon is
--     listed when its lowest open quest turns gray within WINDOW levels (or already has), the character is at least
--     the dungeon's grouping level (Data/Dungeons.lua), and it was not declined.
--   * DungeonRun.Chain: the quests a run routes: the dungeon's open quests and every prerequisite still to do, on any
--     map (a run ignores the route's area and level band).
-- "Open" means this character can still do it: available, in the log, ready to turn in, or waiting for a prerequisite
-- that is itself doable now. Quests above your level, for another faction, race or class, closed or not offered in
-- this game are not open.
-- Gray: the classic rule for when a level stops giving full experience (GrayLevel below). It is an approximation of
-- the quest log's gray colour, not read from the game.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local DR = {}
BBQ.DungeonRun = DR

DR.WINDOW = 3 -- suggest a dungeon this many levels before its quests start turning gray

-- The highest quest level that is gray for a character of `level` (classic rule; 0: nothing is gray).
function DR.GrayLevel(level)
  if level <= 5 then return 0 end
  if level < 50 then return level - math.floor(level / 10) - 5 end
  return level - math.floor(level / 5) - 1
end

-- The character level at which a quest of `questLevel` turns gray.
function DR.GrayAt(questLevel)
  for l = 1, 100 do if DR.GrayLevel(l) >= questLevel then return l end end
  return 100
end

local DOING = { available = true, inprogress = true, ready = true }

local function questLevel(q) return (q.level and q.level > 0) and q.level or q.reqLevel end

-- Can this quest be done from where the character stands (itself, or after prerequisites that can)? Adds each such
-- quest that is not completed to `out`. memo: [id] = true/false.
local function reach(model, eval, id, out, memo, depth)
  if memo[id] ~= nil then return memo[id] end
  memo[id] = false -- cycles count as not reachable
  local st = eval.state[id]
  local ok = false
  if st == "completed" then ok = true
  elseif DOING[st] then ok = true; out[id] = true
  elseif st == "blocked_prereq" and depth < 30 then
    local q = model:Quest(id)
    ok = q ~= nil
    for _, p in ipairs(q and q.preAll or EMPTY) do
      if not reach(model, eval, p, out, memo, depth + 1) then ok = false end
    end
    local any = q and q.preAny or EMPTY
    if ok and #any > 0 then
      -- one of them is enough: a done one, else one in progress, else the lowest-level doable one
      local pick
      for _, p in ipairs(any) do if eval.state[p] == "completed" then pick = p break end end
      if not pick then
        for _, p in ipairs(any) do
          local s = eval.state[p]
          if s == "inprogress" or s == "ready" then pick = p break end
        end
      end
      if pick then
        reach(model, eval, pick, out, memo, depth + 1)
      else
        local best, bestLv
        for _, p in ipairs(any) do
          local probe = {}
          if reach(model, eval, p, probe, {}, depth + 1) then
            local pq = model:Quest(p)
            local lv = pq and questLevel(pq) or 999
            if not best or lv < bestLv then best, bestLv = p, lv end
          end
        end
        if best then reach(model, eval, best, out, memo, depth + 1) else ok = false end
      end
    end
    if ok then out[id] = true end
  end
  memo[id] = ok
  return ok
end

-- The quests a run of the dungeon routes: { [id] = true } and the dungeon's own open quest ids (sorted).
function DR.Chain(model, eval, ids)
  local set, own = {}, {}
  for _, id in ipairs(ids or EMPTY) do
    local probe = {}
    if model:Quest(id) and eval.state[id] ~= "completed" and reach(model, eval, id, probe, {}, 0) then
      for k in pairs(probe) do set[k] = true end
      if probe[id] then own[#own + 1] = id end
    end
  end
  table.sort(own)
  return set, own
end

-- o = { level, dungeons = ns.DUNGEON_QUESTS, declined = { [name] = true }, window }
-- Returns a list, most urgent first:
--   { name, min, quests = {own open ids}, chain = n (quests the run routes), lowest, highest, grayAt, grayAll, why }
function DR.Suggestions(model, eval, o)
  local level = o.level or 1
  local window = o.window or DR.WINDOW
  local out = {}
  for _, d in ipairs(o.dungeons or EMPTY) do
    local name, raid, min, ids = d[1], d[2], d[3], d[4]
    if not raid and not (o.declined or EMPTY)[name] and level >= (min or 0) then
      local set, own = DR.Chain(model, eval, ids)
      local lowest, highest
      for _, id in ipairs(own) do
        local lv = questLevel(model:Quest(id))
        if lv then
          lowest = math.min(lowest or lv, lv)
          highest = math.max(highest or lv, lv)
        end
      end
      if lowest then
        local grayAt = DR.GrayAt(lowest)
        if level >= grayAt - window then
          local n = 0
          for _ in pairs(set) do n = n + 1 end
          local e = { name = name, min = min, quests = own, chain = n, lowest = lowest, highest = highest,
                      grayAt = grayAt, grayAll = DR.GrayAt(highest) }
          local why = {}
          why[#why + 1] = string.format("%d %s left, level %s", #own, #own == 1 and "quest" or "quests",
            lowest == highest and tostring(lowest) or (lowest .. "-" .. highest))
          if level >= e.grayAll then why[#why + 1] = "its quests are gray for you now"
          elseif level >= grayAt then why[#why + 1] = string.format("its quests are turning gray; all are gray at level %d", e.grayAll)
          else why[#why + 1] = string.format("its quests start turning gray at level %d (you are %d)", grayAt, level) end
          if n > #own then why[#why + 1] = string.format("with the quests that lead to them: %d to do", n) end
          e.why = why
          out[#out + 1] = e
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.grayAt ~= b.grayAt then return a.grayAt < b.grayAt end
    return a.name < b.name
  end)
  return out
end

-- The dungeon of that name in the list, or nil.
function DR.Find(dungeons, name)
  if not name then return nil end
  local lname = name:lower()
  for _, d in ipairs(dungeons or EMPTY) do if d[1]:lower() == lname then return d end end
  return nil
end
