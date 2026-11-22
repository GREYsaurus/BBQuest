-- BB Quest: route markers on the world map (and an optional TomTom waypoint)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Numbered markers for the next route steps on the map being viewed. Markers only show on their own map (raw
-- coordinates of different maps are never mixed). Advisory only: the arrow / waypoint shows a place, nothing moves
-- the character.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store = BBQ.Runtime, BBQ.Store

local Pins = { pool = {} }
BBQ.MapPins = Pins

local COLORS = { pickup = { 1, 0.82, 0.2 }, getitem = { 1, 0.55, 0.15 }, work = { 0.4, 0.8, 1 }, turnin = { 0.4, 1, 0.4 } }
local L = ns.L

local function canvas()
  return WorldMapFrame and (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child or WorldMapFrame)
end

local function pin(i)
  local p = Pins.pool[i]
  if p then return p end
  local parent = canvas()
  if not parent then return nil end
  p = CreateFrame("Button", nil, parent)
  p:SetSize(22, 22)
  p:SetFrameStrata("TOOLTIP")
  p:SetFrameLevel(990)
  p.bg = p:CreateTexture(nil, "ARTWORK")
  p.bg:SetAllPoints()
  p.bg:SetTexture("Interface\\COMMON\\Indicator-Gray")
  p.text = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  p.text:SetPoint("CENTER", 0, 0)
  p:SetScript("OnEnter", function(self)
    local s = self.step
    if not s then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(string.format("%d. %s", s.index, BBQ.Planner.StepText(R.model, s)), 1, 0.82, 0, true)
    for _, line in ipairs(s.why or {}) do GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
    if not s.now then GameTooltip:AddLine(L["After earlier steps of the route"], 0.6, 0.6, 0.6) end
    GameTooltip:AddLine(L["Advisory: positions are approximate"], 0.5, 0.5, 0.5)
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Pins.pool[i] = p
  return p
end

function Pins.Hide()
  for _, p in ipairs(Pins.pool) do p:Hide() end
  if Pins.targetPin then Pins.targetPin:Hide() end
end

-- A single place picked from the quest window ("Show giver on map"): a star marker on its map until another place is
-- picked or the marker is clicked.
function Pins.SetTarget(t)
  Pins.target = t
  Pins.Refresh()
end

local function targetPin()
  if Pins.targetPin then return Pins.targetPin end
  local parent = canvas()
  if not parent then return nil end
  local p = CreateFrame("Button", nil, parent)
  p:SetSize(24, 24)
  p:SetFrameStrata("TOOLTIP")
  p:SetFrameLevel(995)
  p.bg = p:CreateTexture(nil, "ARTWORK")
  p.bg:SetAllPoints()
  p.bg:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  p:SetScript("OnEnter", function(self)
    if not Pins.target then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Pins.target.name or "BB's Tour Guide", 1, 0.82, 0, true)
    GameTooltip:AddLine(L["Click to remove this marker"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p:SetScript("OnClick", function() Pins.target = nil; p:Hide() end)
  Pins.targetPin = p
  return p
end

function Pins.Refresh()
  local s = Store.Settings()
  if not WorldMapFrame or not WorldMapFrame:IsShown() then Pins.Hide() return end
  local parent = canvas()
  local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local w, h = parent:GetWidth(), parent:GetHeight()
  local scale = 1 / math.max(0.2, (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1)
  local t = Pins.target
  if t and t.mapID == mapID and t.x then
    local tp = targetPin()
    if tp then
      tp:SetScale(scale)
      tp:ClearAllPoints()
      tp:SetPoint("CENTER", parent, "TOPLEFT", t.x / 100 * w / scale, -t.y / 100 * h / scale)
      tp:Show()
    end
  elseif Pins.targetPin then
    Pins.targetPin:Hide()
  end
  if not s.pins or not R.route then
    for _, p in ipairs(Pins.pool) do p:Hide() end
    return
  end
  local n = 0
  for i, step in ipairs(R.route.steps) do
    if i > (s.pinCount or 8) then break end
    if step.loc and step.loc.map == mapID and step.loc.x then
      n = n + 1
      local p = pin(n)
      if not p then break end
      p.step = step
      local c = COLORS[step.kind] or COLORS.work
      p.bg:SetVertexColor(c[1], c[2], c[3], step.now and 1 or 0.55)
      p.text:SetText(tostring(i))
      p:SetScale(scale)
      p:ClearAllPoints()
      p:SetPoint("CENTER", parent, "TOPLEFT", step.loc.x / 100 * w / scale, -step.loc.y / 100 * h / scale)
      p:Show()
    end
  end
  for i = n + 1, #Pins.pool do Pins.pool[i]:Hide() end
end

-- TomTom: one waypoint for the first step, replaced when the first step or its place changes. `crazy = true` makes TomTom's arrow
-- point at it, whatever TomTom's own "set arrow to new waypoints" setting is.
function Pins.TomTom()
  local s = Store.Settings()
  local tt = TomTom
  if not (s.tomtom and tt and tt.AddWaypoint) then
    if Pins.uid and tt and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, Pins.uid) end
    Pins.uid, Pins.uidKey = nil, nil
    return
  end
  local step = R.route and R.route.steps[1]
  -- the step's key and place: a step can keep its key while its place moves (the next target of the same quest)
  local key = step and step.loc and step.loc.x and string.format("%s@%d:%.1f,%.1f", step.key, step.loc.map, step.loc.x, step.loc.y)
  if key == Pins.uidKey then return end
  if Pins.uid and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, Pins.uid) end
  Pins.uid, Pins.uidKey = nil, key
  if key then
    local ok, uid = pcall(tt.AddWaypoint, tt, step.loc.map, step.loc.x / 100, step.loc.y / 100,
      { title = BBQ.Planner.ShortText(R.model, step), persistent = false, minimap = true, world = true, crazy = true })
    if ok then Pins.uid = uid end
  end
end

R.OnUpdate(function()
  Pins.Refresh()
  Pins.TomTom()
end)

local hooked
local function hook()
  if hooked or not WorldMapFrame then return end
  hooked = true
  if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() ns.SafeCall("bbq-pins", Pins.Refresh) end) end
  if WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() ns.SafeCall("bbq-pins", Pins.Refresh) end) end
  WorldMapFrame:HookScript("OnShow", function() ns.SafeCall("bbq-pins", Pins.Refresh) end)
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() ns.SafeCall("bbq-pins-hook", hook) end)
