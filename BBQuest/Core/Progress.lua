-- BB Quest: completion evidence and the quest log, per character
-- SPDX-License-Identifier: GPL-3.0-only
-- done, not done or unknown (nil). strongest first: the player's mark, a turn-in I saw, the server's flag
-- a false flag isn't proof, repeatable and some event quests never keep theirs
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local EMPTY = BBQ.Util.EMPTY

local Progress = {}
Progress.__index = Progress
BBQ.Progress = Progress

-- store: the character's BB Quest record (Store.Char); api = { isFlagged = function(id) -> bool|nil } or nil
function Progress.New(store, api)
  return setmetatable({ store = store or {}, api = api, log = {}, logCount = 0 }, Progress)
end

-- true / false / nil, and the evidence ("manual", "observed", "server", "server-no", nil)
function Progress:Completed(id)
  local s = self.store
  local manual = s.manual and s.manual[id]
  if manual == "done" then return true, "manual" end
  if manual == "notdone" then return false, "manual" end
  if s.observed and s.observed[id] then return true, "observed" end
  local f = self.api and self.api.isFlagged
  if f then
    local ok, v = pcall(f, id)
    if ok and v ~= nil then
      if v then return true, "server" end
      return false, "server-no"
    end
  end
  return nil, nil
end

-- Quest log snapshot: list of { id, title, complete = bool, failed = bool,
-- objectives = { { text, type, finished, have, need } } } (Runtime reads it from the client; tests build it).
function Progress:SetLog(entries)
  local log, n = {}, 0
  for _, e in ipairs(entries or EMPTY) do
    if e.id then
      log[e.id] = e
      n = n + 1
    end
  end
  self.log, self.logCount = log, n
end

function Progress:InLog(id) return self.log[id] ~= nil end
function Progress:IsComplete(id)
  local e = self.log[id]
  return e ~= nil and e.complete == true
end
function Progress:Entry(id) return self.log[id] end

-- The log line about `name` (an NPC, object or item name), or nil.
local function line(e, name)
  if type(name) ~= "string" or name == "" then return nil end
  local lname = name:lower()
  -- every line with the name: the one with the least else in it, without its count (Night Web's Hollow: "Night Web
  -- Spider" is also in "Young Night Web Spider slain"; the young ones' 3/10 was shown for both)
  local found, least
  for _, o in ipairs(e.objectives or EMPTY) do
    if type(o.text) == "string" and o.text:lower():find(lname, 1, true) then
      local rest = #(o.text:gsub("%d+%s*/%s*%d+", ""))
      if not least or rest < least then found, least = o, rest end
    end
  end
  if found then return found end
  -- worded differently in the log: take the one line sharing the most words, if only one does
  local words = {}
  for w in lname:gmatch("[%a']+") do
    if #w >= 4 then words[w] = true end
  end
  if not next(words) then return nil end
  local best, bestN, tie = nil, 0, false
  for _, o in ipairs(e.objectives or EMPTY) do
    if type(o.text) == "string" then
      local n, seen = 0, {}
      for w in o.text:lower():gmatch("[%a']+") do
        if words[w] and not seen[w] then
          seen[w] = true
          n = n + 1
        end
      end
      if n > bestN then
        best, bestN, tie = o, n, false
      elseif n > 0 and n == bestN then
        tie = true
      end
    end
  end
  return not tie and best or nil
end

-- A log line's count: have, need (numbers), or nil. From the client's numbers, else from "3/8" in its text.
local function count(o)
  local have, need = tonumber(o.have), tonumber(o.need)
  if not (have and need) and type(o.text) == "string" then
    local h, n = o.text:match("(%d+)%s*/%s*(%d+)")
    have, need = tonumber(h), tonumber(n)
  end
  if not (have and need) or need <= 0 then return nil end
  return have, need
end

-- Progress on the log objective about `name`: have, need (numbers), or nil when there is no matching line or it has
-- no count. From the objective's numbers when the client gives them, else from "3/8" in its text.
function Progress:ObjectiveCount(id, name)
  local e = self.log[id]
  local o = e and line(e, name)
  if not o then return nil end
  return count(o)
end

-- progress of a quest with a single objective line, whatever the log calls it. have, need, or nil
function Progress:OnlyCount(id)
  local e = self.log[id]
  local objs = e and e.objectives or EMPTY
  if #objs ~= 1 then return nil end
  local o = objs[1]
  return count(o)
end

-- the log line at position `idx`, for objectives with no name to match. nil when it isn't there
function Progress:LineAt(id, idx)
  local e = self.log[id]
  if not e then return nil end
  local o = (e.objectives or EMPTY)[idx]
  if e.complete then return true, o and count(o) end
  if not o then return nil end
  return o.finished == true, count(o)
end

-- The log's own words for the objective about `name` (else the quest's only line), without its count: "Keep Piznik
-- safe while he mines the mysterious ore". nil when the log has neither.
function Progress:LineText(id, name)
  local e = self.log[id]
  if not e then return nil end
  local o = line(e, name)
  local objs = e.objectives or EMPTY
  if not o and #objs == 1 then o = objs[1] end
  if not o or type(o.text) ~= "string" then return nil end
  local t = o.text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
  return t ~= "" and t or nil
end

-- Is the log objective about `name` (an NPC, object or item name) finished? true / false / nil (no matching line).
function Progress:ObjectiveFinished(id, name)
  local e = self.log[id]
  if not e then return nil end
  if e.complete then return true end
  local o = line(e, name)
  if o then return o.finished == true end
  return nil
end

-- The finished state of the one log line that none of `names` (all of a quest's objectives) is about: true / false,
-- or nil when there is no such single line. Lines are matched as ObjectiveFinished matches them.
function Progress:UnnamedLine(id, names)
  local e = self.log[id]
  if not e then return nil end
  if e.complete then return true end
  local claimed = {}
  for _, n in ipairs(names or EMPTY) do
    local o = line(e, n)
    if o then claimed[o] = true end
  end
  local left
  for _, o in ipairs(e.objectives or EMPTY) do
    if not claimed[o] then
      if left then return nil end
      left = o
    end
  end
  if not left then return nil end
  return left.finished == true
end

-- NPCs whose dialogue you opened for a quest's "talk to" objective (AutoQuest), per character until the quest
-- leaves the log: for a log line shared by several NPCs, which of them are behind you.
function Progress:ObserveTalk(id, npcId)
  local t = self.store.talked or {}
  self.store.talked = t
  t[id] = t[id] or {}
  t[id][npcId] = true
end
function Progress:Talked(id, npcId)
  local t = self.store.talked
  return t ~= nil and t[id] ~= nil and t[id][npcId] == true
end

-- quests a giver didn't offer when I talked to it. the game does that for done quests it never reports as done
-- cleared when a giver does offer it
function Progress:ObserveNotOffered(id, npcId, via)
  local t = self.store.notOffered or {}
  self.store.notOffered = t
  t[id] = { npc = npcId, via = via or id }
  if self.store.offered then self.store.offered[id] = nil end
end
-- quests a giver offered me: { [id] = creature id }. so its prerequisites are done, whatever the game reports
function Progress:ObserveAvailable(id, npcId)
  local t = self.store.offered or {}
  self.store.offered = t
  t[id] = npcId or true
end
function Progress:Offered(id)
  local t = self.store.offered
  return t and t[id] or nil
end
function Progress:ObserveOffered(id)
  local t = self.store.notOffered
  if not t then return end
  for k, v in pairs(t) do
    if k == id or (type(v) == "table" and v.via == id) then t[k] = nil end
  end
end
-- A note that turned out wrong (made while the quest still waited for a prerequisite): forgotten, with the versions
-- noted through it.
function Progress:ForgetNotOffered(id)
  self:ObserveOffered(id)
end
function Progress:NotOffered(id)
  local t = self.store.notOffered
  return t and t[id] or nil
end

-- Events: record what this client saw (persisted in the store; never inferred for other characters).
function Progress:ObserveTurnIn(id, when)
  self.store.observed = self.store.observed or {}
  self.store.observed[id] = when or true
  if self.store.abandoned then self.store.abandoned[id] = nil end
  if self.store.talked then self.store.talked[id] = nil end
  if self.store.offered then self.store.offered[id] = nil end
end
function Progress:ObserveAbandon(id, when)
  self.store.abandoned = self.store.abandoned or {}
  self.store.abandoned[id] = when or true
  if self.store.talked then self.store.talked[id] = nil end
end
