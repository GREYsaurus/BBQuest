-- BB Quest: minimap button (left click: window; right click: next-step frame on/off; drag: move around the minimap)
-- SPDX-License-Identifier: GPL-3.0-only
local _, ns = ...
local UI, BBQ = ns.UI, ns.BBQ
local L = ns.L

local ICON = "Interface\\Icons\\INV_Misc_Book_08"
local RADIUS = 80

local function place(b, angle)
  local r = math.rad(angle)
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(r) * RADIUS, math.sin(r) * RADIUS)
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
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture(ICON)
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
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
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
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
    GameTooltip:AddLine("BB Quest")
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
