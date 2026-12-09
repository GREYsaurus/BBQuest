-- BB Quest: quest experience, for the Leveling (beta) route preset
-- SPDX-License-Identifier: GPL-3.0-only
--
-- An optimized route, closer to a leveling guide, for players who want to use the addon and still level efficiently
-- from 1 to 60. Listed as beta: tuned offline, and being tried on a new character with the Zone by level scope.
--
-- Pure functions (no WoW API). Rewards come from the installed QuestieDB's QuestXP support table for WoW Forever
-- (`model.xp`, [quest] = { quest level, experience }: classic values updated from players' traces, read at runtime like
-- the quest data, never bundled). A quest below you gives less, as in the classic game: all of it up to 5 levels
-- below, then 80, 60, 40, 20% and 10% from 10 levels below. With the preset (Score.PRESETS.leveling), the planner
--   * skips pickups of quests LOW_DIFF or more levels below you (60% of their experience or less), unless one of their
--     follow-ups is worth doing (LeadsOn); a run (class quest, dungeon, zone move) still takes its whole chain;
--   * gives each step a bonus for the experience it brings (Value: the reward against a typical quest of your level).
-- Not modelled: the time a quest takes (kill counts, drop chances), mob experience on the way, rested experience.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

local LV = {}
BBQ.Leveling = LV

LV.LOW_DIFF = 7 -- pickups this many levels below you or more are skipped (60% of their experience or less)
LV.MULT = { [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 }
-- the experience value given to the work and turn-in of quests already in your log (Score.XP: 2 is the full bonus)
LV.COMMITTED = 2
-- quests in your log this many levels below you or more, with nothing done, are suggested for abandoning: the game's
-- grey (6 levels below: a level 19's log shows 13 and below grey)
LV.ABANDON_DIFF = 6

-- Share of a quest's experience at `diff` = your level - the quest's level.
function LV.Mult(diff)
  if diff <= 5 then return 1 end
  return LV.MULT[diff] or 0.1
end

-- The full reward and the quest level the table gives, or nil.
function LV.Base(model, id)
  local x = model.xp and model.xp[id]
  if type(x) ~= "table" or not x[2] then return nil end
  return x[2], x[1]
end

local function questLevel(model, id)
  local _, ql = LV.Base(model, id)
  if ql and ql > 0 then return ql end
  local q = model:Quest(id)
  return q and q.level and q.level > 0 and q.level or nil
end

-- Experience at `level`, or nil when the table does not have the quest.
function LV.Reward(model, id, level)
  local xp = LV.Base(model, id)
  if not xp then return nil end
  local ql = questLevel(model, id)
  return math.floor(xp * (ql and LV.Mult(level - ql) or 1))
end

-- A typical full reward of a quest of this level: the median of the table's quests of that level (and the next
-- levels down when one has too few). Cached on the model.
function LV.Ref(model, level)
  if not model.xp then return nil end
  local by = model._xpRef
  if not by then
    local lists = {}
    for _, x in pairs(model.xp) do
      if type(x) == "table" and x[1] and x[1] > 0 and x[2] and x[2] > 0 then
        local l = lists[x[1]] or {}
        lists[x[1]] = l
        l[#l + 1] = x[2]
      end
    end
    by = {}
    for l, list in pairs(lists) do
      if #list >= 5 then table.sort(list); by[l] = list[math.floor((#list + 1) / 2)] end
    end
    model._xpRef = by
  end
  for l = level, 1, -1 do if by[l] then return by[l] end end
  return nil
end

-- Per-level answers kept on the model (the planner asks the same ones at every step of every plan; without
-- the cache, a little stutter running around with the preset): { value = {}, skip = {} }, false for "nil".
local function cache(model, level)
  local c = model._lvCache
  if not c then c = {}; model._lvCache = c end
  local l = c[level]
  if not l then l = { value = {}, skip = {} }; c[level] = l end
  return l
end

-- The experience of a quest at `level` against a typical quest of that level (1 = typical), or nil when unknown.
function LV.Value(model, id, level)
  local c = cache(model, level).value
  local v = c[id]
  if v ~= nil then return v or nil end
  local r = LV.Reward(model, id, level)
  local ref = r and LV.Ref(model, level)
  v = (ref and ref > 0) and r / ref or nil
  c[id] = v or false
  return v
end

-- How far a quest makes you walk: straight-line yards from its giver to the nearest place of each objective in turn,
-- then to its turn-in (same continent; nil when a part has no place). An estimate of the work a pickup commits you to,
-- kept on the model (it does not depend on where you are).
function LV.Footprint(model, id)
  local cache = model._lvFoot
  if not cache then cache = {}; model._lvFoot = cache end
  local v = cache[id]
  if v ~= nil then return v or nil end
  local q = model:Quest(id)
  local Geo, O = BBQ.Geo, BBQ.Objectives
  local starts = q and model:StartPoints(q)
  local at = starts and starts[1]
  local total = at and 0 or nil
  local function nearest(points)
    local best, bd
    for _, p in ipairs(points or {}) do
      local d = Geo.Straight(model, at, p)
      if d and (not bd or d < bd) then best, bd = p, d end
    end
    return best, bd
  end
  if total and O then
    for _, o in ipairs(O.For(model, q) or {}) do
      local pts = o.points and O.CampPoints(model, o) or nil
      if pts and #pts > 0 then
        local p, d = nearest(pts)
        if not p then total = nil break end
        total, at = total + d, p
      end
    end
  end
  if total then
    local p, d = nearest(model:EndPoints(q))
    total = p and total + d or nil
  end
  cache[id] = total or false
  return total
end

-- A pickup's worth for the walk it commits you to: 1 for a quest of FOOT_REF yards, more for a shorter one, less for a
-- longer one (EFF_MIN..EFF_MAX); 1 when the walk is unknown. The planner weighs a pickup's experience with it (not a
-- turn-in's or a work area's: that walk is under way). Tuned offline with the travel curve of the preset.
LV.FOOT_REF = 800
LV.EFF_MIN, LV.EFF_MAX = 0.5, 1.5
function LV.Efficiency(model, id)
  local f = LV.FOOT_REF and LV.Footprint(model, id)
  if not f then return 1 end
  local e = 2 * LV.FOOT_REF / (f + LV.FOOT_REF)
  return math.max(LV.EFF_MIN, math.min(LV.EFF_MAX, e))
end

-- Does a follow-up of this quest (directly, or one more step on) give a fair share of its experience at `level`?
-- `diff`: how far below you a follow-up may be and still count (default LOW_DIFF); `maxDepth`: how many steps down
-- the chain to look (default 3, CHAIN_DEPTH for abandoning).
LV.CHAIN_DEPTH = 12
function LV.LeadsOn(model, id, level, depth, diff, maxDepth)
  depth, diff, maxDepth = depth or 0, diff or LV.LOW_DIFF, maxDepth or 3
  if depth > maxDepth then return false end
  for _, f in ipairs(model:RequiredBy(id) or {}) do
    local ql = questLevel(model, f)
    if ql and level - ql < diff then return true end
    if LV.LeadsOn(model, f, level, depth + 1, diff, maxDepth) then return true end
  end
  return false
end

-- Is this pickup skipped at `level`: far below you, and leading to nothing worth more? Returns the share (0..1) when
-- skipped.
function LV.Skip(model, id, level)
  local c = cache(model, level).skip
  local v = c[id]
  if v ~= nil then return v or nil end
  local ql = questLevel(model, id)
  if ql and level - ql >= LV.LOW_DIFF and not LV.LeadsOn(model, id, level) then v = LV.Mult(level - ql) end
  -- nor one it would then ask you to abandon (LV.Drop: grey and leading to nothing: Boulderslide
  -- Ravine at 26 was picked up, then suggested for abandoning, over and over: its follow-up is 6 levels below)
  if not v and ql and LV.Drop(model, id, level, LV.DungeonSet()) then v = LV.Mult(level - ql) end
  c[id] = v or false
  return v
end

-- Every dungeon and raid quest of Data/Dungeons.lua: { [id] = true } (built once).
function LV.DungeonSet()
  if LV.dungeonSet then return LV.dungeonSet end
  local set = {}
  for _, d in ipairs(ns.DUNGEON_QUESTS or {}) do
    for _, id in ipairs(d[4] or {}) do set[id] = true end
  end
  LV.dungeonSet = set
  return set
end

-- Has nothing of this log quest been done yet? Every objective line unfinished with no count started; a quest with no
-- objectives (talk to, deliver) is a turn-in, so it counts as worked; complete or failed quests are not "untouched".
function LV.Untouched(progress, id)
  local e = progress:Entry(id)
  if not e or e.complete or e.failed or e.noObjectives then return false end
  local objs = e.objectives or {}
  if #objs == 0 then return false end
  for i = 1, #objs do
    local finished, have = progress:LineAt(id, i)
    if finished or (have and have > 0) then return false end
  end
  return true
end

-- Is this quest, or a follow-up of it (up to 6 steps on), a dungeon quest (`dungeon`: { [id] = true }) or a class
-- quest (BBQ.ClassRun.IsClass)?
function LV.InSpecialChain(model, id, dungeon, depth, seen)
  depth, seen = depth or 0, seen or {}
  if seen[id] or depth > 6 then return false end
  seen[id] = true
  if dungeon and dungeon[id] then return true end
  local CR = BBQ.ClassRun
  if CR and CR.IsClass(model:Quest(id)) then return true end
  for _, f in ipairs(model:RequiredBy(id) or {}) do
    if LV.InSpecialChain(model, f, dungeon, depth + 1, seen) then return true end
  end
  return false
end

-- A lead into a new zone (kept for moving to a new zone in the Zone by level scope): a breadcrumb in the data, or a
-- quest turned in only in other zones than where it is given (cities aside: Durotar's quests turned in in Orgrimmar
-- are no move).
function LV.ZoneLead(model, id)
  local q = model:Quest(id)
  if not q then return false end
  if q.breadcrumbFor then return true end
  local starts, ends = model:StartPoints(q) or {}, model:EndPoints(q) or {}
  if #starts == 0 or #ends == 0 then return false end
  local from = {}
  for _, p in ipairs(starts) do if p.map then from[p.map] = true end end
  local caps = BBQ.Model and BBQ.Model.CAPITALS or {}
  local elsewhere = false
  for _, p in ipairs(ends) do
    if p.map and from[p.map] then return false end
    if p.map and not caps[p.map] then elsewhere = true end
  end
  return elsewhere
end

-- Not worth having at `level`: ABANDON_DIFF or more levels below you (grey), with no follow-up down its chain that is
-- not grey (to CHAIN_DEPTH), not in a chain to a dungeon or class quest, and no lead into a new zone. The abandon
-- suggestion (AbandonList) and the pickup skip (Skip) both use it, so the route never picks up what it then asks you
-- to abandon.
function LV.Drop(model, id, level, dungeon)
  local ql = questLevel(model, id)
  return ql ~= nil and level - ql >= LV.ABANDON_DIFF
    and not LV.LeadsOn(model, id, level, 0, LV.ABANDON_DIFF, LV.CHAIN_DEPTH)
    and not LV.InSpecialChain(model, id, dungeon) and not LV.ZoneLead(model, id)
end

-- Quests in your log the leveling route suggests abandoning: low-level quests not worked at all. ABANDON_DIFF or more
-- levels below you (grey), nothing of them done yet, no follow-up anywhere down its chain that is not grey (LeadsOn to
-- CHAIN_DEPTH: a chain that leads to higher-level quests is kept for when you come back to the zone), not kept
-- (opts.keep: { [id] = true }), not part of a run (opts.skip), and not in a chain to a dungeon or class quest
-- (opts.dungeon: { [id] = true }; it will be done eventually), and not a lead into a new zone (ZoneLead). Advisory:
-- the guide never abandons a quest by itself. Returns { { id, name, level, share } }, the least worth first.
function LV.AbandonList(model, progress, level, opts)
  opts = opts or {}
  local out = {}
  if not level then return out end
  for id, e in pairs(progress.log or {}) do
    local ql = questLevel(model, id)
    if ql and not (opts.keep and opts.keep[id]) and not (opts.skip and opts.skip[id])
      and LV.Untouched(progress, id) and LV.Drop(model, id, level, opts.dungeon) then
      local q = model:Quest(id)
      out[#out + 1] = { id = id, name = (q and q.name) or e.title or ("#" .. id), level = ql, share = LV.Mult(level - ql) }
    end
  end
  table.sort(out, function(a, b)
    if a.share ~= b.share then return a.share < b.share end
    if a.level ~= b.level then return a.level < b.level end
    return a.id < b.id
  end)
  return out
end
