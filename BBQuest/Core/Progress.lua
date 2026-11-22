-- BB Quest: completion evidence and the quest log, per character
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Completion is tri-state: true (done), false (the server says not done), nil (unknown). Evidence, strongest first:
--   1. the player's own mark (Store.manual: "done" / "notdone"), shown as such;
--   2. a turn-in this addon observed for this character (QUEST_TURNED_IN, Store.observed);
--   3. the server's completion flag (C_QuestLog.IsQuestFlaggedCompleted), when the client has the API.
-- Without the API and without (1)/(2) a quest is UNKNOWN, never "incomplete". A false server flag is reported as
-- "not completed per server" - repeatable and some event quests never keep their flag (see docs).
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
    if e.id then log[e.id] = e; n = n + 1 end
  end
  self.log, self.logCount = log, n
end

function Progress:InLog(id) return self.log[id] ~= nil end
function Progress:IsComplete(id) local e = self.log[id]; return e ~= nil and e.complete == true end
function Progress:Entry(id) return self.log[id] end

-- The log line about `name` (an NPC, object or item name), or nil.
local function line(e, name)
  if type(name) ~= "string" or name == "" then return nil end
  local lname = name:lower()
  for _, o in ipairs(e.objectives or EMPTY) do
    if type(o.text) == "string" and o.text:lower():find(lname, 1, true) then return o end
  end
  return nil
end

-- Progress on the log objective about `name`: have, need (numbers), or nil when there is no matching line or it has
-- no count. From the objective's numbers when the client gives them, else from "3/8" in its text.
function Progress:ObjectiveCount(id, name)
  local e = self.log[id]
  local o = e and line(e, name)
  if not o then return nil end
  local have, need = tonumber(o.have), tonumber(o.need)
  if not (have and need) and type(o.text) == "string" then
    local h, n = o.text:match("(%d+)%s*/%s*(%d+)")
    have, need = tonumber(h), tonumber(n)
  end
  if not (have and need) or need <= 0 then return nil end
  return have, need
end

-- Is the log objective about `name` (an NPC, object or item name) finished? true / false / nil (no matching line).
function Progress:ObjectiveFinished(id, name)
  local e = self.log[id]
  if not e then return nil end
  if e.complete then return true end
  if type(name) ~= "string" or name == "" then return nil end
  local lname = name:lower()
  for _, o in ipairs(e.objectives or EMPTY) do
    if type(o.text) == "string" and o.text:lower():find(lname, 1, true) then return o.finished == true end
  end
  return nil
end

-- Events: record what this client saw (persisted in the store; never inferred for other characters).
function Progress:ObserveTurnIn(id, when)
  self.store.observed = self.store.observed or {}
  self.store.observed[id] = when or true
  if self.store.abandoned then self.store.abandoned[id] = nil end
end
function Progress:ObserveAbandon(id, when)
  self.store.abandoned = self.store.abandoned or {}
  self.store.abandoned[id] = when or true
end
