-- BB Quest: leftover quest items, items in your bags no quest of yours needs any more
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A quest item is a leftover when the data knows at least one quest that uses it (an objective, the item that starts
-- the quest, an item the quest hands you or needs you to bring), none of those quests is in your log, and every one
-- of them is done or closed to this character (another branch, not your class or race, ...). A quest that is only
-- waiting (level, an earlier quest, an event that is not running now, a kind you switched off) still needs it.
-- Sapphire of Aku'Mai after The Essence of Aku'Mai (tester, 2026-12-01). Advisory: the guide never deletes an item.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local EMPTY = BBQ.Util.EMPTY

local LO = {}
BBQ.Leftovers = LO

-- States in which a quest will never need its items again.
LO.CLOSED = { completed = true, ineligible = true, unavailable = true }

local function list(v)
  if v == nil then return EMPTY end
  if type(v) == "table" then return v end
  return { v }
end

-- item id -> { quest ids that use it } (built once per model)
function LO.Uses(model)
  if model._leftoverUses then return model._leftoverUses end
  local uses = {}
  local function add(item, id)
    item = tonumber(type(item) == "table" and item[1] or item)
    if not item then return end
    local t = uses[item] or {}
    uses[item] = t
    for _, x in ipairs(t) do if x == id then return end end
    t[#t + 1] = id
  end
  for _, id in ipairs(model:QuestIds()) do
    local q = model:Quest(id)
    if q then
      for _, i in ipairs(q.objectives and q.objectives.i or EMPTY) do add(i, id) end
      for _, i in ipairs(list(q.startItems)) do add(i, id) end
      for _, i in ipairs(list(q.sourceItem)) do add(i, id) end
      for _, i in ipairs(list(q.reqSource)) do add(i, id) end
    end
  end
  model._leftoverUses = uses
  return uses
end

-- Does this quest still need its items? state(id) -> state, info (an Eligibility evaluation).
local function needed(id, progress, state)
  if progress:InLog(id) then return true end
  if progress:Completed(id) == true then return false end
  local st, info = state(id)
  if not LO.CLOSED[st] then return true end
  if st == "unavailable" and info and info.reason == "event not running" then return true end -- next year
  return false
end

-- bags: { [item id] = count }; o = { state = function(id) -> state, info; isQuestItem = function(item) -> bool|nil;
-- keep = { [item id] = true } (items you chose to keep); name = function(item) -> string }.
-- Returns a list, sorted by name: { item, name, count, quests = { ids } }.
function LO.Find(model, progress, bags, o)
  o = o or EMPTY
  local uses = LO.Uses(model)
  local out = {}
  for item, count in pairs(bags or EMPTY) do
    local qs = uses[item]
    if qs and count > 0 and not (o.keep and o.keep[item]) and (not o.isQuestItem or o.isQuestItem(item) == true) then
      local left = true
      for _, id in ipairs(qs) do
        if needed(id, progress, o.state) then left = false break end
      end
      if left then
        local it = model:Item(item)
        out[#out + 1] = { item = item, name = (o.name and o.name(item)) or (it and it.name) or ("item " .. item),
          count = count, quests = qs }
      end
    end
  end
  table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.item < b.item end)
  return out
end

-- Why it can go: "The Essence of Aku'Mai is done" / "... are done or closed to you".
function LO.Reason(model, e, state)
  local names = {}
  local allDone = true
  for _, id in ipairs(e.quests) do
    local q = model:Quest(id)
    names[#names + 1] = q and q.name or ("quest " .. id)
    if state and state(id) ~= "completed" then allDone = false end
  end
  local shown = {}
  for i = 1, math.min(#names, 2) do shown[i] = names[i] end
  local who = table.concat(shown, ", ") .. (#names > 2 and string.format(" and %d more", #names - 2) or "")
  if #names == 1 then
    return who .. (allDone and " is done" or " is done or closed to you")
  end
  return who .. (allDone and " are done" or " are done or closed to you")
end
