-- BB Quest: the main window (hosts the quest panel) and the map target
-- SPDX-License-Identifier: GPL-3.0-only
-- movable, closes with Escape, position in BBQuestDB.ui.window. the quest panel (UI/QuestPanel.lua) is built the first time
-- it opens. ns.ShowOnMap opens the world map on a place and marks it (UI/MapPins.lua)
local _, ns = ...
local UI, BBQ = ns.UI, ns.BBQ
local L = ns.L

local W, H = 1000, 560

local function savePos(f)
  local p, _, rp, x, y = f:GetPoint()
  BBQuestDB.ui.window = { p, rp, x, y }
end

-- The size the main window was set to (1 = normal); the setup and report popups use it too.
function UI.WindowScale()
  local st = BBQ.Store and BBQ.Store.account and BBQ.Store.account.settings
  return st and st.windowScale or 1
end

-- "BB's Tour Guide  Version 1.2.3"; again after a theme change, as the version's color is written into the text.
function UI.SetTitle(f)
  local Wg = UI.W
  f.title:SetText("BB's Tour Guide  " .. Wg.Hex(Wg.THEME.muted) .. "Version " .. ns.VERSION .. "|r")
end

function UI.Create()
  if UI.frame then return UI.frame end
  local Wg = UI.W
  local f = Wg.Panel("BBQuestFrame", UIParent, W, H)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePos(self)
  end)
  local pos = BBQuestDB.ui.window
  if type(pos) == "table" and type(pos[1]) == "string" then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    f:SetPoint("CENTER")
  end
  -- size grip in the bottom-right corner; the setup and report popups use the same size
  local st = BBQ.Store.account.settings
  Wg.ScaleGrip(f, function() return st.windowScale end, function(sc) st.windowScale = sc end, savePos)

  f.title = Wg.TitleBar(f, "", Wg.ICON)
  UI.SetTitle(f)
  Wg.CloseButton(f)
  -- Escape closes it
  if UISpecialFrames then table.insert(UISpecialFrames, "BBQuestFrame") end

  f:Hide()
  UI.frame = f
  if BBQ.QuestPanel then
    UI.panel = BBQ.QuestPanel.Create(f)
    f:SetScript("OnShow", function()
      if UI.panel and UI.panel:IsShown() and UI.panel.Refresh then UI.panel:Refresh() end
    end)
  end
  return f
end

function UI.Open()
  local f = UI.Create()
  f:Show()
  UI.W.FadeIn(f, 0.15)
  if UI.panel then
    UI.panel:Show()
    UI.panel:Refresh()
  end
end

function UI.Toggle()
  local f = UI.Create()
  if f:IsShown() then
    f:Hide()
  else
    UI.Open()
  end
end

-- Map target: { mapID, x, y (0..100), name }. Opens the world map there and shows a marker. Nothing moves.
function ns.ShowOnMap(target)
  if not target or not target.mapID then return end
  if WorldMapFrame then
    if not WorldMapFrame:IsShown() then
      if ToggleWorldMap then
        ToggleWorldMap()
      elseif ShowUIPanel then
        ShowUIPanel(WorldMapFrame)
      end
    end
    if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(target.mapID) end
  end
  -- after the map shows the target's map, so the marker is placed on it
  if BBQ.MapPins then BBQ.MapPins.SetTarget(target) end
  if target.x then ns.Msg(string.format(L["%s: %.1f, %.1f"], target.name or "?", target.x, target.y)) end
end
