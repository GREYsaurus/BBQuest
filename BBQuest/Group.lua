-- BB Quest: play together, the client side (Core/Together.lua has the message format)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- In a party or raid, BB's Tour Guide sends your quest log (quest ids only) to the group as an addon message when it
-- changes, and reads the logs other members' guides send. The route then puts the quests you share first
-- (Planner: ctx.together). Nothing is sent outside a group, or with "Play together" switched off. Nothing is
-- whispered, posted in chat or sent to anyone outside the group.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store, T = BBQ.Runtime, BBQ.Store, BBQ.Together

local G = { inbox = T.NewInbox(), seq = 0 }
BBQ.Group = G

G.SEND_DELAY = 2 -- seconds: log changes within this window are one message

function G.On() return Store.account ~= nil and Store.Settings().together ~= false end

-- "RAID", "PARTY", or nil when you are not in a group.
function G.Channel()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup then return IsInGroup() and "PARTY" or nil end
  if GetNumRaidMembers and GetNumRaidMembers() > 0 then return "RAID" end
  if GetNumPartyMembers and GetNumPartyMembers() > 0 then return "PARTY" end
  return nil
end

local function shortName(n)
  if not n then return nil end
  if Ambiguate then return Ambiguate(n, "short") end
  return (n:match("^([^%-]+)"))
end

-- The names of the other members of your group: { [name] = true }.
function G.Members()
  local out = {}
  local raid = IsInRaid and IsInRaid() or (GetNumRaidMembers and GetNumRaidMembers() > 0)
  if raid then
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or (GetNumRaidMembers and GetNumRaidMembers()) or 0
    for i = 1, n do local name = UnitName("raid" .. i); if name then out[shortName(name)] = true end end
  else
    for i = 1, 4 do local name = UnitName("party" .. i); if name then out[shortName(name)] = true end end
  end
  local me = UnitName and UnitName("player")
  if me then out[me] = nil end
  return out
end

local function send(text, channel)
  local fn = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
  if fn then pcall(fn, T.PREFIX, text, channel) end
end

-- Sends your quest log to the group (request: also ask the others for theirs).
function G.SendLog(request)
  G.pending = false
  local ch = G.Channel()
  if not ch or not G.On() or not R.lastLog then return end
  G.seq = G.seq % 9999 + 1
  if request or G.wantRequest then send(T.REQUEST, ch) end
  G.wantRequest = false
  for _, m in ipairs(T.Encode(R.lastLog, G.seq)) do send(m, ch) end
end

function G.SendSoon(request)
  if request then G.wantRequest = true end
  if G.pending then return end
  G.pending = true
  if C_Timer and C_Timer.After then C_Timer.After(G.SEND_DELAY, function() ns.SafeCall("bbq-group", G.SendLog) end)
  else G.SendLog() end
end

-- Runtime: the quest log changed (or was read for the first time).
-- Sent only when quests come, go or become ready (a kill that changes a count is no news to the others).
function G.LogChanged()
  if not G.Channel() or not G.On() then return end
  local key = table.concat(T.Encode(R.lastLog, 0), "|")
  if key == G.lastKey and G.introduced then return end
  G.lastKey = key
  G.SendSoon(not G.introduced)
  G.introduced = true
end

-- The quests your group members have: { [id] = { names } }, or nil.
function G.Shared()
  if not G.On() or not G.Channel() then return nil end
  return T.Shared(G.inbox.logs)
end

-- Who shares their quests with you now: sorted names.
function G.Partners()
  local out = {}
  for name in pairs(G.inbox.logs) do out[#out + 1] = name end
  table.sort(out)
  return out
end

-- Is this sender you? Your own messages come back to you. WoW Forever may give the sender in a longer form than
-- UnitName("player") ("Sabrine Grey has this quest too" for the tester's own character, 2026-12-02): your name
-- followed by a space or a hyphen counts too, and the game's full name.
function G.IsMe(sender)
  if type(sender) ~= "string" then return false end
  local me = UnitName and UnitName("player")
  if type(me) ~= "string" or me == "" then return false end
  if sender == me or shortName(sender) == me then return true end
  if sender:sub(1, #me) == me and sender:sub(#me + 1, #me + 1):match("[%s%-]") then return true end
  local full = GetUnitName and GetUnitName("player", true)
  return type(full) == "string" and full ~= "" and sender == full
end

function G.OnMessage(prefix, text, _, sender)
  if prefix ~= T.PREFIX or not G.On() then return end
  local name = shortName(sender)
  if not name or G.IsMe(sender) then return end
  local what = G.inbox:Add(name, text)
  if what == "request" then G.SendSoon()
  elseif what == "log" then R.Schedule(false, "group") end
end

function G.RosterChanged()
  local inGroup = G.Channel() ~= nil
  local gone = G.inbox:Keep(inGroup and G.Members() or nil)
  if inGroup and G.On() then G.SendSoon(true) end
  if not inGroup then G.introduced = false end
  if gone then R.Schedule(false, "group") end
end

-- Switched off: forget what the others sent (they stop hearing from you too).
function G.SetOn(on)
  if not on then G.inbox = T.NewInbox() else G.SendSoon(true) end
end

local ev = CreateFrame("Frame")
G.frame = ev
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    if reg then pcall(reg, T.PREFIX) end
    for _, e in ipairs({ "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PARTY_MEMBERS_CHANGED", "RAID_ROSTER_UPDATE" }) do
      pcall(ev.RegisterEvent, ev, e)
    end
  elseif event == "CHAT_MSG_ADDON" then
    ns.SafeCall("bbq-group", G.OnMessage, ...)
  else
    ns.SafeCall("bbq-group", G.RosterChanged)
  end
end)
