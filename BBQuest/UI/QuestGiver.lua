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

-- The quest of the current step, when it is a pick-up or a turn-in: { ids = { [id] = true }, names = { [name] = true } }.
function QG.Wanted()
  local ids, names = {}, {}
  local route, model = R.route, R.model
  local s = route and route.steps and route.steps[1]
  if s then
    if s.kind == "pickup" or s.kind == "turnin" then
      for _, id in ipairs(s.quests or {}) do
        ids[id] = true
        local q = model and model:Quest(id)
        if q and q.name then names[q.name] = true end
      end
    end
  end
  return { ids = ids, names = names }
end

local function call(obj, method, ...)
  if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
  local fn = obj[method]
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, obj, ...)
  if ok then return a end
end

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
    local c = ns.UI.W.THEME.gold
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

local function later()
  -- the game fills the list in its own handler of the same event: look once it has
  if C_Timer and C_Timer.After then C_Timer.After(0, function() ns.SafeCall("bbq-questgiver", QG.Update) end)
  else ns.SafeCall("bbq-questgiver", QG.Update) end
end

-- scrolling the gossip list reuses its line frames for other quests
local hooked = false
local function hookScroll()
  local box = GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox
  if hooked or not box then return end
  hooked = true
  if type(box.RegisterCallback) == "function" then
    pcall(box.RegisterCallback, box, "OnDataRangeChanged", later, QG)
  end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "GOSSIP_CLOSED", "QUEST_FINISHED" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event)
  if event == "GOSSIP_SHOW" then hookScroll() end
  later()
end)
-- the route moved on (a quest taken or turned in with the window still open): the highlight follows the new step
R.OnUpdate(function() if open() then QG.Update() end end)
