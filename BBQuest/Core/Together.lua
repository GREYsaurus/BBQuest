-- BB Quest: play together (the quest logs of group members who also run BB's Tour Guide)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Pure Lua: the message format and what is shared. The client side (sending, receiving, the group roster) is in
-- Group.lua. Group members running the guide send each other their quest log (quest ids, and which are ready to
-- turn in) as addon messages: nothing but those ids is sent, never a position, a name or a message of yours.
--   "L<v>:<seq>:<i>/<n>:<ids>"  part i of n of a log; ids "123,456c" (c: ready to turn in); an empty log is one
--                               part with no ids
--   "R<v>"                      "send me your log" (sent when you join a group or log in)
-- The route then prefers the quests a partner has too (Planner: ctx.together), so you do them at the same time.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

local T = {}
BBQ.Together = T

T.PREFIX = "BBQuest"
T.VERSION = 1
T.MAX_LEN = 240 -- an addon message holds 255 characters

-- The messages for a quest log (Progress:SetLog entries or { id, complete }).
function T.Encode(log, seq)
  local items = {}
  for _, e in ipairs(log or {}) do
    if type(e.id) == "number" then items[#items + 1] = e.id .. (e.complete and "c" or "") end
  end
  table.sort(items)
  local head = string.format("L%d:%d:", T.VERSION, seq)
  local room = T.MAX_LEN - #head - 8 -- "<i>/<n>:"
  local chunks, cur = {}, {}
  local len = 0
  for _, it in ipairs(items) do
    if #cur > 0 and len + 1 + #it > room then chunks[#chunks + 1] = table.concat(cur, ","); cur, len = {}, 0 end
    cur[#cur + 1] = it
    len = len + #it + (#cur > 1 and 1 or 0)
  end
  chunks[#chunks + 1] = table.concat(cur, ",")
  local out = {}
  for i, c in ipairs(chunks) do out[i] = string.format("%s%d/%d:%s", head, i, #chunks, c) end
  return out
end

T.REQUEST = "R" .. T.VERSION

-- One message: "request", or "log" with seq, part, parts and the ids ({ [id] = true (ready) / false }); nil if unknown.
function T.Decode(text)
  if type(text) ~= "string" then return nil end
  if text == T.REQUEST then return { kind = "request" } end
  local v, seq, i, n, ids = text:match("^L(%d+):(%d+):(%d+)/(%d+):(.*)$")
  if not v or tonumber(v) ~= T.VERSION then return nil end
  local out = { kind = "log", seq = tonumber(seq), part = tonumber(i), parts = tonumber(n), ids = {} }
  for id, c in ids:gmatch("(%d+)(c?)") do out.ids[tonumber(id)] = c == "c" end
  return out
end

-- Collects the parts of each sender's log. inbox.logs[name] = { [id] = ready }, the last complete log of each.
local Inbox = {}
Inbox.__index = Inbox
function T.NewInbox() return setmetatable({ logs = {}, parts = {} }, Inbox) end

-- Returns "request", "log" (a sender's log is complete and replaced), or nil.
function Inbox:Add(sender, text)
  local m = T.Decode(text)
  if not m or not sender then return nil end
  if m.kind == "request" then return "request" end
  local p = self.parts[sender]
  if not p or p.seq ~= m.seq then p = { seq = m.seq, got = {}, count = 0 }; self.parts[sender] = p end
  if not p.got[m.part] then p.got[m.part] = m.ids; p.count = p.count + 1 end
  if p.count < m.parts then return nil end
  local log = {}
  for _, ids in pairs(p.got) do for id, ready in pairs(ids) do log[id] = ready end end
  self.logs[sender], self.parts[sender] = log, nil
  return "log"
end

-- Forgets senders not in `members` (a set of names); all of them without one. Returns true if any was forgotten.
function Inbox:Keep(members)
  local gone = false
  for name in pairs(self.logs) do
    if not (members and members[name]) then self.logs[name] = nil; gone = true end
  end
  for name in pairs(self.parts) do if not (members and members[name]) then self.parts[name] = nil end end
  return gone
end

-- { [questID] = { names, sorted } }: the quests in a partner's log, and who has them. nil when nobody has any.
function T.Shared(logs)
  local out
  for name, log in pairs(logs or {}) do
    for id in pairs(log) do
      out = out or {}
      out[id] = out[id] or {}
      table.insert(out[id], name)
    end
  end
  for _, names in pairs(out or {}) do table.sort(names) end
  return out
end

-- "Nivia" / "Nivia and Sabrine" / "Nivia, Sabrine and Tom"
function T.Names(names)
  if #names <= 1 then return names[1] or "" end
  return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end
