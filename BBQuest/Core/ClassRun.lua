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
--   * ClassRun.CHAINS: quest chains offered the same way, though none of their quests is a class quest (user,
--     2026-12-04: "a pop up that will route the sleeping bag quest around level 16 for any players that want to rush to
--     get the sleeping bag item for extra xp"). Offered from the chain's level, or whatever your level once one of its
--     quests is in your log; a run follows the chain as it follows a class quest's.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local CR = {}
BBQ.ClassRun = CR

local OPEN = { available = true, inprogress = true, ready = true }

-- The Cozy Sleeping Bag (its rested experience bonus: Questie's QuestieXP, "Well-Rested (Sleeping Bag in Forever)"):
-- the remains in the Barrens (Horde, 79007) or Westfall (Alliance, 79008), then Stonetalon, Loch Modan's dam and
-- Thoradin's Wall. Its quests need level 14; level 16 to 20 is a sensible time to go.
CR.CHAINS = {
  { key = "sleepingbag", name = "Cozy Sleeping Bag", level = 16,
    ids = { 79007, 79008, 79192, 79980, 79974, 79975, 79976 } },
}
CR.chainOf = {}
for _, c in ipairs(CR.CHAINS) do for _, id in ipairs(c.ids) do CR.chainOf[id] = c end end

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

-- o = { declined = { [id] = true }, level (the character's) }. Returns a list:
--   { id, name, level, inLog = bool, ready = bool, bag = bool (a CHAINS entry), chain }.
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
  -- the chains (CHAINS): at their first open quest, once you reach their level or have one of them in your log
  for _, c in ipairs(CR.CHAINS) do
    local no, first = false, nil
    for _, id in ipairs(c.ids) do
      if declined[id] then no = true end
      if not first and OPEN[eval.state[id]] then first = id end
    end
    if first and not no then
      local st = eval.state[first]
      local inLog = st ~= "available"
      if inLog or (o.level or 0) >= c.level then
        out[#out + 1] = { id = first, name = c.name, inLog = inLog, ready = st == "ready", bag = true, chain = c }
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
      if CR.IsClass(model:Quest(f)) or CR.chainOf[x] and CR.chainOf[f] == CR.chainOf[x] then walk(f, depth + 1) end
    end
  end
  walk(id, 0)
  return ids
end

-- What a run of the class quest `id` routes: { [questID] = true } and the chain's open class quests (sorted).
function CR.Focus(model, eval, id)
  return BBQ.DungeonRun.Chain(model, eval, CR.Line(model, eval, id))
end
