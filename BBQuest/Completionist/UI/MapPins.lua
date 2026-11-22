-- BB Quest - Completionist: route markers on the world map (and an optional TomTom waypoint)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Numbered markers for the next route steps on the map being viewed. Markers only show on their own map (raw
-- coordinates of different maps are never mixed). Advisory only: the arrow / waypoint shows a place, nothing moves
-- the character.
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
local BBQ = FLT.BBQ
local R, Store = BBQ.Runtime, BBQ.Store

local Pins = { pool = {} }
BBQ.MapPins = Pins

local COLORS = { pickup = { 1, 0.82, 0.2 }, work = { 0.4, 0.8, 1 }, turnin = { 0.4, 1, 0.4 } }
-- translations: L["English text"] or L("English text") (the host's FLT.L when it is there)
local function tr(_, s) return (FLT.L and FLT.L[s]) or s end
local L = setmetatable({}, { __index = tr, __call = tr })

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
end

function Pins.Refresh()
  local s = Store.Settings()
  if not s.pins or not R.route or not WorldMapFrame or not WorldMapFrame:IsShown() then Pins.Hide() return end
  local parent = canvas()
  local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local w, h = parent:GetWidth(), parent:GetHeight()
  local scale = 1 / math.max(0.2, (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1)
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

-- TomTom: one waypoint for the first step, replaced when the first step changes.
function Pins.TomTom()
  local s = Store.Settings()
  local tt = TomTom
  if not (s.tomtom and tt and tt.AddWaypoint) then
    if Pins.uid and tt and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, Pins.uid) end
    Pins.uid, Pins.uidKey = nil, nil
    return
  end
  local step = R.route and R.route.steps[1]
  local key = step and step.loc and step.loc.x and step.key
  if key == Pins.uidKey then return end
  if Pins.uid and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, Pins.uid) end
  Pins.uid, Pins.uidKey = nil, key
  if key then
    local ok, uid = pcall(tt.AddWaypoint, tt, step.loc.map, step.loc.x / 100, step.loc.y / 100,
      { title = "BB Quest: " .. BBQ.Planner.StepText(R.model, step), persistent = false, minimap = true, world = true })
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
  if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() FLT.SafeCall("bbq-pins", Pins.Refresh) end) end
  if WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() FLT.SafeCall("bbq-pins", Pins.Refresh) end) end
  WorldMapFrame:HookScript("OnShow", function() FLT.SafeCall("bbq-pins", Pins.Refresh) end)
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() FLT.SafeCall("bbq-pins-hook", hook) end)
