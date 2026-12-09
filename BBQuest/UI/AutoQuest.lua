-- BB Quest: auto accept and turn in
-- SPDX-License-Identifier: GPL-3.0-only
--
-- With the setting on (off by default), talking to a quest giver:
--   * turns in the quests in your log that are ready there, and picks the quests the guide would do there (the route's,
--     or any your settings, level and prerequisites allow; a quest that closes another branch only when the route has
--     it; other quests the giver offers are left for you);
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

-- A quest to pick at the giver: one the route picks up, or any the guide would do (available in its evaluation: your
-- settings, level and prerequisites allow it), not only the route's next 30 steps (with only those, Aid For The
-- Refugees and The Fate of a Loved One were left). A quest that closes another branch only when the route has it;
-- other versions of the same quest (the same name: one per race) close no branch.
function A.Wanted(id, want)
  if not id then return false end
  if want.ids[id] then return true end
  -- the route keeps to a set of quests (on the way to the next zone, a dungeon or class quest run): only its own
  -- pick-ups, or each follow-up taken at a turn-in would join what is left to do here (after a yes to moving on to
  -- Stonetalon, auto accept kept the route in the Barrens)
  if R.routeFocus then return false end
  -- Leveling (beta): not a quest the route would ask you to abandon right away (grey, leading to nothing)
  if R.WouldAbandon and R.WouldAbandon(id) then return false end
  local ev, model = R.eval, R.model
  -- waiting on a prerequisite in the guide's last look: the giver offering it says it is met (a follow-up offered as
  -- you turn in: The Strange Hermit -> The Forest's Bounty, Free the Hollows)
  local st = ev and ev.state[id]
  if not (model and (st == "available" or st == "blocked_prereq")) then return false end
  local q = model:Quest(id)
  -- the level the guide would take it at (the difficulty setting), checked after prerequisites in its own look
  if st == "blocked_prereq" and q and q.level and q.level > 0 and UnitLevel then
    local ahead = Store.Settings().ahead or 3
    if q.level > (UnitLevel("player") or 0) + ahead then return false end
  end
  if not q then return false end
  -- other versions of the same quest (Camping 101: Cooking for each race): no branch to choose
  for other in pairs(model:ExclusiveOf(id)) do
    local o = model:Quest(other)
    if not (o and o.name == q.name) then return false end
  end
  return true
end

local function ignored(id)
  local c = Store.char
  return id and c and c.ignored and c.ignored[id] and true or false
end

-- A dialogue option picked (by you or by auto quest) with an NPC a quest of yours has you talk to: noted for that
-- quest (Progress:ObserveTalk), with auto quest on or off. Not on opening the window: that is no talk yet (Elaadrin
-- Evengale: window opened, nothing picked, the guide moved on). Returns the quest ids noted.
function A.NoteTalk()
  local _, ids, objIds = A.TalkWanted(A.NpcId(), A.NpcName())
  for i, id in ipairs(ids or {}) do R.progress:ObserveTalk(id, objIds[i]) end
  if ids and #ids > 0 then R.dirty = true end
  return ids
end

-- The gossip window: a ready quest to turn in first, else a quest the route picks up, else the dialogue option of a
-- talk objective. Returns what it picked.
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
    if A.Wanted(id, want) and not ignored(id)
      and fresh("available:" .. id) then
      G.SelectAvailableQuest(id); return "pickup", id
    end
  end
  -- a quest of yours has you talk to this NPC: its dialogue option
  local opt = A.TalkOption(G)
  -- noted before the option is picked: picking it may close the window (the talk is noted once, Progress keeps a set)
  if opt and fresh("option:" .. tostring(opt)) then A.NoteTalk(); G.SelectOption(opt); return "option", opt end
  return nil
end

-- The creature id of the NPC you are talking to, or nil.
function A.NpcId()
  local guid = UnitGUID and UnitGUID("npc")
  if type(guid) ~= "string" then return nil end
  -- inside dungeons the GUID comes back secret (indexing it errors while add-on code runs): no id there; the talk
  -- objectives still match the NPC by name
  if issecretvalue and issecretvalue(guid) then return nil end
  -- "Creature-0-[server]-[instance]-[zone]-[npc id]-[spawn]"
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end

-- Is there an open "talk to" objective for this NPC in your log (the data marks it, or the guide words it "talk
-- to" / "listen to"), or an item it gives through its dialogue? The Strange Hermit (93159): its dialogue was left to
-- the player.
-- npcName: the NPC's name as the game shows it; matches too, for a copy of the NPC under another creature id than the
-- data's (Desperate Times: Elaadrin Evengale in the sanctum was not known by id).
-- Returns true/false, the quest ids, and for each the objective's NPC id (as the data has it).
function A.TalkWanted(npcId, npcName)
  local model, progress = R.model, R.progress
  if not ((npcId or npcName) and model and progress) then return false end
  local ids, objIds = {}, {}
  for id, e in pairs(progress.log or {}) do
    local q = not e.complete and model:Quest(id)
    if q and not ignored(id) then
      for _, o in ipairs(BBQ.Objectives.For(model, q)) do
        local talk = o.verb == "talk" or (o.verbText and (o.verbText:find("talk", 1, true) or o.verbText:find("listen", 1, true)))
        local here = talk and (o.id == npcId or (npcName ~= nil and o.name == npcName))
        -- an item a friendly NPC gives you through its dialogue (the data lists the NPC as dropping it): The Fate of a
        -- Loved One's Heirloom from Resaan Nimbuswalker ("Retrieve the heirloom.")
        if not here and o.kind == "item" and npcId then
          local n = model:Npc(npcId)
          if n and type(n.friendly) == "string" and n.friendly ~= "" then
            for _, d in ipairs(o.droppers or {}) do if d == npcId then here = true end end
          end
        end
        if here and BBQ.Objectives.Done(progress, id, o) ~= true then ids[#ids + 1] = id; objIds[#ids] = o.id; break end
      end
    end
  end
  return #ids > 0, ids, objIds
end

-- The name of the NPC you are talking to, or nil.
function A.NpcName()
  local n = UnitName and UnitName("npc")
  return type(n) == "string" and n ~= "" and n or nil
end

-- The dialogue option to pick for such an objective: the one the game marks as a quest's ("(Quest)"), else the only
-- option there is. nil when there is no such objective, or several options and none marked (left to you).
function A.TalkOption(G)
  if not (G.GetOptions and G.SelectOption) or not A.TalkWanted(A.NpcId(), A.NpcName()) then return nil end
  local opts = G.GetOptions() or {}
  local QUEST_FLAG = 1 -- Enum.GossipOptionRecFlags.QuestLabelPrepend
  for _, o in ipairs(opts) do
    local flagged = type(o.flags) == "number" and o.flags % 2 == QUEST_FLAG
    if flagged or (type(o.name) == "string" and o.name:find("^%(Quest%)")) then return o.gossipOptionID end
  end
  if #opts == 1 then return opts[1].gossipOptionID end
  return nil
end

-- The older greeting window (an NPC with several quests): the same, by line number.
-- A title in the greeting window, which may give no quest id: the quests of that name this giver starts
-- (Model:OfferedNamed), one the guide would do; not the same title from another giver (Camping 101: Cooking has one
-- for each race). A giver the data does not know: the route's pick-ups by title.
function A.TitleWanted(title, want)
  local name = title and (BBQ.QuestGiver and BBQ.QuestGiver.Clean(title) or title)
  if not name then return false end
  local ids = R.model and R.model:OfferedNamed(name, A.NpcId(), A.NpcName()) or {}
  for _, id in ipairs(ids) do if A.Wanted(id, want) then return true end end
  return #ids == 0 and want.names[name] == true
end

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
    if ((id and A.Wanted(id, want)) or (not id and A.TitleWanted(title, want)))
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
  -- an escort by its objective's words (Model:IsEscort), not the game's "party accept" flag, which also marks scripted
  -- events: Hidden Enemies (5727, speak to Neeru Fireblade) was left to you
  return model:IsEscort(q) and "escort" or flags.timed and "timed" or model:FlagsPvp(q) and "pvp" or nil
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
  -- the route keeps to a set of quests (a dungeon or class quest run, on the way to the next zone): only its own,
  -- also a follow-up offered the moment you turn in (a Wailing Caverns run once took another quest that way)
  local focus = R.routeFocus
  if focus and id and id > 0 and not focus[id] and not A.RoutePickups().ids[id] then
    if ns.Msg then
      ns.Msg(L["Not part of the route you are on (a run or the way to the next zone): accept it yourself if you want it."])
    end
    return false
  end
  -- Leveling (beta): a quest the route would ask you to abandon at once (grey, leading to nothing), unless the route
  -- picks it up itself; mostly a follow-up offered the moment you turn in
  if id and id > 0 and R.WouldAbandon and R.WouldAbandon(id) and not A.RoutePickups().ids[id] then
    if ns.Msg then
      ns.Msg(L["Too low for the Leveling (beta) route, which would ask you to abandon it: accept it yourself if you want it."])
    end
    return false
  end
  if QuestGetAutoAccept and QuestGetAutoAccept() then
    -- the game already took it: this only closes the window
    if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
    return true
  end
  AcceptQuest()
  -- a follow-up the giver offers the moment you turn in (To Valanaar -> The Grand Skyseer, The Fate of the Den ->
  -- Unnerving Silence): the accept right away did not take. Again shortly after, while the same
  -- quest's window is still open and the quest is not in your log.
  if C_Timer and C_Timer.After and id and id > 0 then
    for _, delay in ipairs(A.RETRY) do
      C_Timer.After(delay, function() ns.SafeCall("bbq-autoquest", A.Retry, id) end)
    end
  end
  return true
end

A.RETRY = { 0.3, 1.0 }

-- Accept the quest again if its details window is still open and it is not in your log yet.
function A.Retry(id)
  if not A.On() then return false end
  if not (GetQuestID and GetQuestID() == id) then return false end
  local shown = QuestFrame and QuestFrame.IsShown and QuestFrame:IsShown()
  if not shown then return false end
  local inLog = (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(id))
    or (GetQuestLogIndexByID and (GetQuestLogIndexByID(id) or 0) > 0)
  if inLog then return false end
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

-- an option you pick yourself
if hooksecurefunc and C_GossipInfo and type(C_GossipInfo.SelectOption) == "function" then
  hooksecurefunc(C_GossipInfo, "SelectOption", function() ns.SafeCall("bbq-talk", A.NoteTalk) end)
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
