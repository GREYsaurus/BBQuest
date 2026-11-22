-- BB Quest: small UI helpers shared by the window, the quest panel and the next-step frame
-- SPDX-License-Identifier: GPL-3.0-only
local _, ns = ...
local UI = ns.UI

-- A standard red panel button. `b._label` is its font string (the quest panel colours the selected view's button).
function UI.makeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 100, h or 22)
  b:SetText(text or "")
  b._label = b.GetFontString and b:GetFontString() or nil
  return b
end

function ns.NewFS(owner, name, layer, template)
  return owner:CreateFontString(name, layer or "OVERLAY", template or "GameFontHighlightSmall")
end

-- Fills the window's content area (below the title bar).
function UI.PlacePanel(panel, frame)
  panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -30)
  panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
end

-- Hides a scroll frame's bar while everything fits.
function UI.AutoHideScrollBar(sf)
  local bar = sf.ScrollBar or (sf.GetName and sf:GetName() and _G[sf:GetName() .. "ScrollBar"])
  if not bar then return end
  local function update()
    local range = sf:GetVerticalScrollRange() or 0
    if range > 0 then bar:Show() else bar:Hide() end
  end
  sf:HookScript("OnScrollRangeChanged", update)
  update()
end
