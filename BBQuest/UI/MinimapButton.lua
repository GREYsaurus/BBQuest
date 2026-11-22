-- BB Quest: minimap button (left click: window; right click: next-step frame on/off; drag: move around the minimap)
-- SPDX-License-Identifier: GPL-3.0-only
local _, ns = ...
local UI, BBQ = ns.UI, ns.BBQ
local L = ns.L

local ICON = ns.UI.W and ns.UI.W.ICON or "Interface\\Icons\\INV_Misc_Book_08"

-- On the minimap edge at `angle` (degrees). Square minimaps (GetMinimapShape, set by minimap addons) push the button
-- out to the corners instead of a circle (Questwarden's placement).
local function place(b, angle)
  local r = math.rad(angle or 200)
  local x, y = math.cos(r), math.sin(r)
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then
    local m = math.max(math.abs(x), math.abs(y))
    x, y = x / m, y / m
  end
  local w = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 10
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x * w, y * w)
end

local function create()
  if UI.minimapButton or not Minimap then return end
  local cfg = BBQuestDB.ui.minimap or { angle = 200 }
  BBQuestDB.ui.minimap = cfg
  local b = CreateFrame("Button", "BBQuestMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20)
  bg:SetPoint("CENTER", 0, 1)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 1)
  if icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  -- pressed: the icon moves a pixel, like the game's own minimap buttons
  b:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", 1, 0) end)
  b:SetScript("OnMouseUp", function() icon:SetPoint("CENTER", 0, 1) end)
  place(b, cfg.angle or 200)

  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function(me)
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      cfg.angle = math.deg(math.atan2(py / s - my, px / s - mx))
      place(me, cfg.angle)
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    icon:SetPoint("CENTER", 0, 1)
    cfg.angle = math.floor((cfg.angle or 200) % 360 * 10 + 0.5) / 10
  end)
  b:SetScript("OnClick", function(_, btn)
    if btn == "RightButton" then
      local R = BBQ.Runtime
      if R and BBQ.Store.account then
        local on = not BBQ.Store.Settings().nextAction
        R.SetSetting("nextAction", on)
        ns.Msg(L["Next-step frame: "] .. (on and L["on"] or L["off"]))
      end
    else
      UI.Toggle()
    end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("BB's Tour Guide  |cff999999" .. tostring(ns.VERSION or "") .. "|r")
    GameTooltip:AddLine(L["Left click: quest window"], 1, 1, 1)
    GameTooltip:AddLine(L["Right click: next-step frame on/off"], 1, 1, 1)
    GameTooltip:AddLine(L["/bbq minimap hides this button"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  if cfg.hide then b:Hide() end
  UI.minimapButton = b
end

function UI.SetMinimapButton(show)
  BBQuestDB.ui.minimap = BBQuestDB.ui.minimap or { angle = 200 }
  BBQuestDB.ui.minimap.hide = not show
  create()
  if UI.minimapButton then if show then UI.minimapButton:Show() else UI.minimapButton:Hide() end end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() ns.SafeCall("bbq-minimap", create) end)
