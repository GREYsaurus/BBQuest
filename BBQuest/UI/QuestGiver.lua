-- BB Quest: the current step's quest in the quest giver window
-- SPDX-License-Identifier: GPL-3.0-only
--
-- When you talk to a quest giver (the gossip window, or the quest greeting window of an NPC with several quests), the
-- quest of the current step (one to pick up or turn in) gets a gold highlight on its line. Other quests, even ones
-- later in the route, stay plain. Read-only: it never picks an option.
local _, ns = ...
local BBQ = ns.BBQ
local R = BBQ.Runtime

local QG = {}
BBQ.QuestGiver = QG

-- A line's text as a quest name: no colour codes, no "[12] " level in front, no "(Complete)" after.
function QG.Clean(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("^%s*%[[^%]]*%]%s*", ""):gsub("%s*%([^%)]*%)%s*$", "")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Adds a step's quests to `ids` ({ [id] = true }) and `names` ({ [name] = true }).
function QG.AddQuests(step, ids, names)
  for _, id in ipairs(step.quests or {}) do
    ids[id] = true
    local q = R.model and R.model:Quest(id)
    if q and q.name then names[q.name] = true end
  end
end

-- The quest of the current step, when it is a pick-up or a turn-in: { ids = { [id] = true }, names = { [name] = true } }.
function QG.Wanted()
  local ids, names = {}, {}
  local route = R.route
  local s = route and route.steps and route.steps[1]
  if s and (s.kind == "pickup" or s.kind == "turnin") then QG.AddQuests(s, ids, names) end
  return { ids = ids, names = names }
end

local call = BBQ.Util.Call

-- The quest lines of the open window (the modern gossip list scrolls, so only its shown lines are frames).
function QG.Buttons()
  local out, seen = {}, {}
  local function add(b)
    if b and (type(b) == "table" or type(b) == "userdata") and not seen[b] then seen[b] = true; out[#out + 1] = b end
  end
  local function enum(obj, method)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then return end
    local fn = obj[method]
    if type(fn) ~= "function" then return end
    local ok, it, st, k = pcall(fn, obj)
    if not ok or type(it) ~= "function" then return end
    for _ = 1, 100 do
      local a, b = it(st, k)
      if a == nil then return end
      k = a
      add((type(a) == "table" or type(a) == "userdata") and a or b)
    end
  end
  local function scroll(box)
    if not box then return end
    for _, b in ipairs(call(box, "GetFrames") or {}) do add(b) end
    enum(box, "EnumerateFrames")
  end
  local gossip = GossipFrame
  if gossip then
    scroll(gossip.GreetingPanel and gossip.GreetingPanel.ScrollBox)
    scroll(gossip.ScrollBox)
    enum(gossip.titleButtonPool, "EnumerateActive")
  end
  local greeting = QuestFrameGreetingPanel
  if greeting then enum(greeting.titleButtonPool, "EnumerateActive") end
  for i = 1, 32 do add(_G["GossipTitleButton" .. i]); add(_G["QuestTitleButton" .. i]) end
  return out
end

-- The quest a line stands for: its id when the list knows it, and its name.
function QG.LineQuest(b)
  local data = call(b, "GetElementData") or b.elementData
  local info = type(data) == "table" and (type(data.info) == "table" and data.info or data) or nil
  local id = info and tonumber(info.questID) or tonumber(type(b) == "table" and rawget(b, "questID") or nil)
  local text = call(b, "GetText")
  if not text and b.Text then text = call(b.Text, "GetText") end
  if not text and info then text = info.title end
  return id, QG.Clean(text)
end

QG.glows = {}
local function glow(b)
  local g = QG.glows[b]
  if not g then
    g = b:CreateTexture(nil, "OVERLAY")
    g:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    if g.SetBlendMode then g:SetBlendMode("ADD") end
    g:SetAllPoints(b)
    local c = ns.UI.W.GAME.gold
    g:SetVertexColor(c[1], c[2], c[3], 0.9)
    QG.glows[b] = g
  end
  return g
end

local function open()
  return (GossipFrame and call(GossipFrame, "IsShown")) or (QuestFrameGreetingPanel and call(QuestFrameGreetingPanel, "IsShown"))
end

-- Highlights the current step's quest line and clears the rest. Returns how many are highlighted.
function QG.Update()
  for _, g in pairs(QG.glows) do g:Hide() end
  local shown = 0
  if open() then
    local want = QG.Wanted()
    for _, b in ipairs(QG.Buttons()) do
      if call(b, "IsShown") then
        local id, name = QG.LineQuest(b)
        if (id and want.ids[id]) or (not id and name and want.names[name]) then glow(b):Show(); shown = shown + 1 end
      end
    end
  end
  QG.shown = shown
  return shown
end

-- The quests the open giver offers to pick up: { ids = {}, names = {} }, or nil when its list can't be read.
function QG.Offered(event)
  local ids, names = {}, {}
  local function add(id, title)
    if id then ids[id] = true end
    local n = QG.Clean(title)
    if n and n ~= "" then names[n] = true end
  end
  if event == "GOSSIP_SHOW" then
    local G = C_GossipInfo
    if not (G and G.GetAvailableQuests) then return nil end
    local ok, list = pcall(G.GetAvailableQuests)
    if not ok or type(list) ~= "table" then return nil end
    for _, q in ipairs(list) do add(tonumber(q.questID), q.title) end
  elseif event == "QUEST_GREETING" then
    if not (GetNumAvailableQuests and GetAvailableTitle) then return nil end
    for i = 1, GetNumAvailableQuests() or 0 do
      local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
      add(tonumber(id), GetAvailableTitle(i))
    end
  else
    return nil
  end
  return { ids = ids, names = names }
end

-- You talked to a giver the route sends you to for a pick-up, and it did not offer that quest: noted (Progress:
-- ObserveNotOffered), with the other versions of it you could do only one of, so the route drops them. A quest it
-- does offer clears the note. Returns the quest ids noted as not offered.
function QG.NoteOffers(event, npcId, npcName)
  local model, progress, route = R.model, R.progress, R.route
  local offered = (npcId or npcName) and model and progress and QG.Offered(event)
  if not offered then return nil end
  local out = {}
  -- everything it offers is open now: noted, so a quest whose prerequisite the game never flags as done is routed
  -- (Progress:ObserveAvailable)
  local fresh = false
  -- (the greeting window may give titles only: Brakk's Camping 101 quests)
  local open = {}
  for id in pairs(offered.ids) do open[id] = true end
  for name in pairs(offered.names) do
    for _, id in ipairs(model:OfferedNamed(name, npcId, npcName)) do open[id] = true end
  end
  for id in pairs(open) do
    if model:Quest(id) and (progress:Offered(id) == nil or progress:NotOffered(id)) then
      progress:ObserveOffered(id)
      progress:ObserveAvailable(id, npcId)
      -- re-plan only for a quest the guide held back (waiting for a prerequisite, taken for closed, or not for your
      -- race by the data: Eligibility.OfferedAnyway)
      local st = R.eval and R.eval.state and R.eval.state[id]
      if st == "blocked_prereq" or st == "unavailable" or st == "ineligible" then fresh = true end
    end
  end
  for _, s in ipairs(route and route.steps or {}) do
    if s.kind == "pickup" then
      for _, id in ipairs(s.quests or {}) do
        local q = model:Quest(id)
        local fromHere = false
        for _, n in ipairs(q and q.startNpcs or {}) do if n == npcId then fromHere = true end end
        if fromHere and not progress:InLog(id) then
          -- only a quest open now: a later pick-up of the route waits for its prerequisites, and the giver can't
          -- offer it yet (Apothecary Renferrel gives A Recipe For Death 447 now, 451 after 450;
          -- 451 was taken for closed, and the Ruins of Lordaeron run left out The New Plague)
          local openNow = R.eval and R.eval.state and R.eval.state[id] == "available"
          if offered.ids[id] or (q.name and offered.names[q.name]) then
            progress:ObserveOffered(id)
          elseif openNow and progress:Completed(id) ~= true and not progress:NotOffered(id) then
            progress:ObserveNotOffered(id, npcId)
            out[#out + 1] = id
            for other in pairs(model:ExclusiveOf(id)) do
              if not progress:InLog(other) and not progress:NotOffered(other) then progress:ObserveNotOffered(other, npcId, id) end
            end
          end
        end
      end
    end
  end
  if #out > 0 or fresh then R.dirty = true end
  -- a quest it held back is open: once the new route is in, auto quest looks at the window again (otherwise Brakk's
  -- Camping 101 quests were taken only at the second talk)
  if fresh then QG.autoAgain = event end
  return out, fresh
end

local function noteOffers(event)
  local A = BBQ.AutoQuest
  local npcId = A and A.NpcId and A.NpcId()
  local out, fresh = QG.NoteOffers(event, npcId, UnitName and UnitName("npc"))
  if ((out and #out > 0) or fresh) and R.Schedule then R.Schedule(true, "not offered") end
end

local function later(event)
  -- the game fills the list in its own handler of the same event: look once it has
  local function run()
    ns.SafeCall("bbq-questgiver", QG.Update)
    if event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then ns.SafeCall("bbq-questgiver-offers", noteOffers, event) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0, run) else run() end
end

-- scrolling the gossip list reuses its line frames for other quests
local hooked = false
local function hookScroll()
  local box = GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox
  if hooked or not box then return end
  hooked = true
  if type(box.RegisterCallback) == "function" then
    pcall(box.RegisterCallback, box, "OnDataRangeChanged", function() later() end, QG)
  end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "GOSSIP_CLOSED", "QUEST_FINISHED" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event)
  if event == "GOSSIP_SHOW" then hookScroll() end
  later(event)
end)
-- the route moved on (a quest taken or turned in with the window still open): the highlight follows the new step
R.OnUpdate(function()
  local again = QG.autoAgain
  QG.autoAgain = nil
  if not open() then return end
  QG.Update()
  local A = BBQ.AutoQuest
  if again and A then
    local fn = (again == "QUEST_GREETING") and A.Greeting or A.Gossip
    if fn then ns.SafeCall("bbq-autoquest-again", fn) end
  end
end)
