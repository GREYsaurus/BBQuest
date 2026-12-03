-- BB Quest: class quest runs - "a class quest for you: route only it until it's done"
-- SPDX-License-Identifier: GPL-3.0-only
--
-- User, 2026-12-02: "could we make class quests kind of like dungeon runs? when a class quest becomes available you get
-- a pop up that routes only the class quest until it's done. and if you've already picked up a class quest the pop up
-- comes up too". Pure functions (no WoW API):
--   * ClassRun.IsClass: a class quest (a class QuestSort: Schema.SORT_CLASS, or a requiredClasses mask of at most
--     MAX_CLASSES classes).
--   * ClassRun.Offers: the class quests to offer a run for: open for this character now (available, in the log or
--     ready to turn in), not declined. In your log first, then the lowest level.
--   * ClassRun.Focus: what a run of a class quest routes: that quest, or once it is turned in the next class quest of
--     its chain that is open now, with every prerequisite still to do (DungeonRun.Chain: on any map). Empty when the
--     chain has nothing open now (done, or the next one needs a higher level): the run is over, and that next quest is
--     offered on its own once it opens.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local CR = {}
BBQ.ClassRun = CR

local OPEN = { available = true, inprogress = true, ready = true }

CR.MAX_CLASSES = 3 -- a mask allowing more classes is an ordinary quest with an exception, not a class quest

-- How many classes a class mask allows (bits 1 to 11).
local function classCount(mask)
  local n = 0
  for c = 1, 11 do if U.HasBit(mask, c) then n = n + 1 end end
  return n
end

-- A class quest: filed under a class (QuestSort), or open to a few classes only. Vile Familiars (792) is open to every
-- class but the warlock (who gets his own version): its mask lists eight classes, so it is no class quest.
function CR.IsClass(q)
  if not q then return false end
  if BBQ.Schema.SORT_CLASS[q.sort or 0] ~= nil then return true end
  local mask = q.classes or 0
  return mask ~= 0 and classCount(mask) <= CR.MAX_CLASSES
end

-- o = { declined = { [id] = true }, progress (the quest log) }. Returns a list:
--   { id, name, level, inLog = bool, ready = bool }.
function CR.Offers(model, eval, o)
  o = o or EMPTY
  local declined = o.declined or EMPTY
  local out = {}
  for id, st in pairs(eval.state or EMPTY) do
    if OPEN[st] and not declined[id] then
      local q = model:Quest(id)
      if CR.IsClass(q) then
        out[#out + 1] = { id = id, name = q.name or ("quest " .. id), level = U.QuestLevel(q),
                          inLog = st ~= "available", ready = st == "ready" }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.inLog ~= b.inLog then return a.inLog end
    local la, lb = a.level or 999, b.level or 999
    if la ~= lb then return la < lb end
    return a.id < b.id
  end)
  return out
end

-- The open class quests of the chain from `id`: id itself while it is not turned in, else the class quests that follow
-- it (Model:RequiredBy), on each branch the first one not turned in.
function CR.Line(model, eval, id)
  local ids, seen = {}, {}
  local function walk(x, depth)
    if seen[x] or depth > 30 then return end
    seen[x] = true
    if eval.state[x] ~= "completed" then ids[#ids + 1] = x return end
    for _, f in ipairs(model:RequiredBy(x) or EMPTY) do
      if CR.IsClass(model:Quest(f)) then walk(f, depth + 1) end
    end
  end
  walk(id, 0)
  return ids
end

-- What a run of the class quest `id` routes: { [questID] = true } and the chain's open class quests (sorted).
function CR.Focus(model, eval, id)
  return BBQ.DungeonRun.Chain(model, eval, CR.Line(model, eval, id))
end
