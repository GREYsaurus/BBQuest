-- BB Quest: auto accept and turn in
-- SPDX-License-Identifier: GPL-3.0-only
--
-- With the setting on (off by default), talking to a quest giver:
--   * turns in the quests in your log that are ready there, and picks the route's quests to pick up there (only quests a
--     pick-up step of the route has; other quests the giver offers are left for you);
--   * accepts a quest whose details window opens, unless you have ignored it in the guide, or it is an escort, a
--     timed quest or one that flags you for PvP (those you accept yourself, when you are ready: their window stays open);
--   * completes a turn-in and takes the reward when there is nothing to choose; with a choice of rewards it stops and
--     lets you pick.
-- Hold Shift while talking to the giver to do it all by hand. It only presses the quest window's own buttons, the way you
-- would; it never moves you or picks a reward for you.
-- Setting: "autoQuest" (Settings view).
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local R = BBQ.Runtime
local Store = BBQ.Store

local A = {}
BBQ.AutoQuest = A

function A.On()
  if Store.Settings().autoQuest ~= true then return false end
  if IsShiftKeyDown and IsShiftKeyDown() then return false end
  return true
end

local function now() return (GetTime and GetTime()) or os.time() end

-- each quest is picked once every few seconds at most, so a giver that will not take it never loops
A.picked = {}
local function fresh(key)
  local t = A.picked[key]
  if t and now() - t < 3 then return false end
  A.picked[key] = now()
  return true
end

-- The quests the route picks up: { ids = { [id] = true }, names = { [name] = true } }.
function A.RoutePickups()
  local ids, names = {}, {}
  local route, model = R.route, R.model
  for _, s in ipairs(route and route.steps or {}) do
    if s.kind == "pickup" then
      for _, id in ipairs(s.quests or {}) do
        ids[id] = true
        local q = model and model:Quest(id)
        if q and q.name then names[q.name] = true end
      end
    end
  end
  return { ids = ids, names = names }
end

local function ignored(id)
  local c = Store.char
  return id and c and c.ignored and c.ignored[id] and true or false
end

-- The gossip window: a ready quest to turn in first, else a quest the route picks up. Returns what it picked.
function A.Gossip()
  if not A.On() or not C_GossipInfo then return nil end
  local G = C_GossipInfo
  for _, q in ipairs((G.GetActiveQuests and G.GetActiveQuests()) or {}) do
    if q.isComplete and q.questID and fresh("active:" .. q.questID) then
      G.SelectActiveQuest(q.questID); return "turnin", q.questID
    end
  end
  local want = A.RoutePickups()
  for _, q in ipairs((G.GetAvailableQuests and G.GetAvailableQuests()) or {}) do
    local id = q.questID
    if id and want.ids[id] and not ignored(id)
      and fresh("available:" .. id) then
      G.SelectAvailableQuest(id); return "pickup", id
    end
  end
  return nil
end

-- The older greeting window (an NPC with several quests): the same, by line number.
function A.Greeting()
  if not A.On() then return nil end
  for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
    local title, complete = GetActiveTitle(i)
    local id = GetActiveQuestID and GetActiveQuestID(i)
    if complete and fresh("active:" .. tostring(id or title)) then SelectActiveQuest(i); return "turnin", id or title end
  end
  local want = A.RoutePickups()
  for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
    local title = GetAvailableTitle and GetAvailableTitle(i)
    local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
    id = tonumber(id)
    if ((id and want.ids[id]) or (not id and title and want.names[BBQ.QuestGiver and BBQ.QuestGiver.Clean(title) or title]))
      and not ignored(id) and fresh("available:" .. tostring(id or title)) then
      SelectAvailableQuest(i); return "pickup", id or title
    end
  end
  return nil
end

-- An escort, a timed quest (the data's flags) or one that flags you for PvP (Model.PVP_FLAG_IDS): "escort", "timed",
-- "pvp" or nil.
function A.Kept(id)
  local model = R.model
  local q = id and model and model:Quest(id)
  if not q then return nil end
  local _, flags = model:Special(q, R.Faction and R.Faction() or nil)
  return flags.escort and "escort" or flags.timed and "timed" or model:FlagsPvp(q) and "pvp" or nil
end

-- A quest's details window: accept it, unless it is ignored in the guide, or an escort or a timed quest.
function A.Detail()
  if not A.On() then return false end
  local id = GetQuestID and GetQuestID()
  if ignored(id) then return false end
  local kept = A.Kept(id)
  if kept then
    if ns.Msg then
      ns.Msg(kept == "escort" and L["An escort quest: accept it yourself when you are ready."]
        or kept == "pvp" and L["This quest flags you for PvP: accept it yourself when you are ready."]
        or L["A timed quest: accept it yourself when you are ready, its clock starts then."])
    end
    return false
  end
  if QuestGetAutoAccept and QuestGetAutoAccept() then
    -- the game already took it: this only closes the window
    if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
    return true
  end
  AcceptQuest()
  return true
end

-- The turn-in's "what you still need" page: continue when the quest can be completed.
function A.Progress()
  if not A.On() then return false end
  if IsQuestCompletable and IsQuestCompletable() then CompleteQuest(); return true end
  return false
end

-- The reward page: take the reward, unless there is more than one to choose from.
function A.Reward()
  if not A.On() then return false end
  local n = (GetNumQuestChoices and GetNumQuestChoices()) or 0
  if n > 1 then
    if ns.Msg then ns.Msg(L["Choose your reward."]) end
    return false
  end
  GetQuestReward(n)
  return true
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do
  ev:RegisterEvent(e)
end
local HANDLERS = { GOSSIP_SHOW = A.Gossip, QUEST_GREETING = A.Greeting, QUEST_DETAIL = A.Detail,
                   QUEST_PROGRESS = A.Progress, QUEST_COMPLETE = A.Reward }
ev:SetScript("OnEvent", function(_, event)
  local fn = HANDLERS[event]
  if fn then ns.SafeCall("bbq-autoquest", fn) end
end)
