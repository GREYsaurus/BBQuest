-- BB Quest: route markers on the world map, and the TomTom waypoint (leading zone by zone to a step elsewhere)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Numbered markers for the next route steps on the map being viewed. Markers only show on their own map (raw
-- coordinates of different maps are never mixed). Advisory only: the arrow / waypoint shows a place, nothing moves
-- the character.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store = BBQ.Runtime, BBQ.Store
local L = ns.L

local Pins = { pool = {} }
BBQ.MapPins = Pins

local COLORS = { pickup = { 1, 0.82, 0.2 }, getitem = { 1, 0.55, 0.15 }, work = { 0.4, 0.8, 1 }, turnin = { 0.4, 1, 0.4 } }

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

-- A single place shown with ns.ShowOnMap (the next-step frame's Map button, right-click in the Route view, "Show giver
-- on map"): a star marker on its map until another place is picked or the marker is clicked.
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
  -- dead or a ghost: TomTom's corpse arrow points at your body; leave the arrow alone (our waypoint stays, and is
  -- pointed at again once you are alive: PLAYER_ALIVE / PLAYER_UNGHOST below)
  if Pins.Dead() then Pins.uidKey = nil; return end
  local step = R.route and R.route.steps[1]
  -- a dungeon run with quests to finish inside first: the frame says "Run <dungeon>", not the outside step
  if step and R.RunFirst and R.RunFirst() then step = nil end
  local target = step and step.loc and step.loc.x and step.loc
  local stepKey, short = step and step.key, nil
  if not step then
    -- nothing left here: lead to the suggested next zone (its nearest quest giver), as the next-step frame says
    local zone = Pins.NextZone()
    local p = zone and zone.point
    if p and p.map and p.x then
      target, stepKey = p, "zone:" .. zone.map
      short = string.format(L["Next zone: %s"], zone.name or "?")
    end
  end
  -- on another map, the arrow leads the way: the next zone border (or flight master, or dock) on this map first,
  -- then the next one after each zone change (the route re-plans then), instead of pointing across the continent
  local hop = target and Pins.Hop(target)
  local at = hop or target
  -- the step's key and place: a step can keep its key while its place moves (the next target of the same quest)
  local key = at and string.format("%s@%d:%.1f,%.1f", stepKey, at.map, at.x, at.y)
  if key == Pins.uidKey then return end
  if Pins.uid and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, Pins.uid) end
  Pins.uid, Pins.uidKey = nil, key
  if key then
    short = short or BBQ.Planner.ShortText(R.model, step)
    -- a hop stays until the zone changes (TomTom would clear it on arrival, a few steps before the border)
    local ok, uid = pcall(tt.AddWaypoint, tt, at.map, at.x / 100, at.y / 100,
      { title = hop and Pins.HopText(hop, short) or short, persistent = false, minimap = true, world = true, crazy = true,
        cleardistance = hop and 0 or nil })
    if ok then Pins.uid = uid end
  end
end

-- Dead or a ghost (released, running back to your body).
function Pins.Dead()
  return UnitIsDeadOrGhost ~= nil and UnitIsDeadOrGhost("player") == true
end

-- The zone the next-step frame suggests when the route has no step (and the log is not just full), or nil.
-- Not inside a dungeon, and not during a dungeon run: the frame then says what to do there ("Run <dungeon>"), not
-- "Next zone". The data has no dungeon entrances, so the arrow points nowhere then.
function Pins.NextZone()
  local route = R.route
  if not route or #route.steps > 0 or (route.waitingForRoom or 0) > 0 or route.logFull or not R.Suggestions then return nil end
  if (R.Inside and R.Inside()) or (R.RunFocus and R.RunFocus()) then return nil end
  return R.Suggestions()[1]
end

-- The first stop on the way to `target` when it is on another map than you (Travel:NextHop), or nil.
function Pins.Hop(target)
  local pos, tr = R.pos, R.model and R.Travel()
  if not (pos and pos.map and tr and tr.NextHop) or pos.map == target.map then return nil end
  local ok, hop = pcall(tr.NextHop, tr, pos, target)
  return ok and hop or nil
end

-- The arrow's label for a hop: where it leads, then the step. "To The Barrens, then: Pick up ..."
function Pins.HopText(hop, short)
  local M = R.model
  local first
  if hop.kind == "border" then
    first = string.format(L["To %s"], M:MapName(hop.to) or "?")
  elseif hop.kind == "flight" then
    first = string.format(L["Fly from %s to %s"], hop.name or "?", hop.to or "?")
  else
    first = string.format(L["Take the %s at %s to %s"], hop.kind, hop.name or "?", hop.to or "?")
  end
  return first .. ", " .. L["then: "] .. short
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
-- alive again (resurrected, at the spirit healer or back in your body): the arrow points to the next step again
f:RegisterEvent("PLAYER_ALIVE")
f:RegisterEvent("PLAYER_UNGHOST")
f:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then ns.SafeCall("bbq-pins-hook", hook)
  else ns.SafeCall("bbq-pins", Pins.TomTom) end
end)
