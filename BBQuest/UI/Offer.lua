-- BB Quest: the offer popups' shared frame
-- SPDX-License-Identifier: GPL-3.0-only
-- the popup under the next-step frame with a question, a reason and two or three buttons. UI/ClassOffer.lua,
-- UI/DungeonOffer.lua and UI/ZoneOffer.lua say what's offered and what the buttons do
-- never in combat, the next route update after combat shows it
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME
local R = BBQ.Runtime

local W, PAD = 300, 10
local offers = {}

-- Under the next-step frame when it shows, else near the top of the screen; the same size as the next-step frame.
local function place(f)
  f:SetScale(BBQ.Store.account.settings.nextScale or 1)
  f:ClearAllPoints()
  local na = BBQ.NextAction and BBQ.NextAction.frame
  if na and na:IsShown() then
    f:SetPoint("TOP", na, "BOTTOM", 0, -6)
  else
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end
end

-- After the next-step frame was moved or resized: every popup that shows follows it.
function UI.PlaceOffers()
  for _, o in ipairs(offers) do o.Place() end
end

-- o = { name = frame name, title, icon,
--       entry = function() -> the offer to show now, or nil,
--       key = the entry's field that tells one offer from another,
--       go, later, no = { text, tip, click = function(entry) } (no: optional; the X does what `later` does) }
-- gives { Create, Place, Refresh, frame }. the caller adds Texts(entry) -> text, why, and maybe Title(entry)
function UI.NewOffer(o)
  local Offer = {}
  offers[#offers + 1] = Offer

  function Offer.Create()
    if Offer.frame then return Offer.frame end
    local f = Wg.Panel(o.name, UIParent, W, 130)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    Wg.Draggable(f)
    f.title = Wg.TitleBar(f, o.title, o.icon)
    Wg.CloseButton(f, function()
      if f.entry then o.later.click(f.entry) end
      f:Hide()
    end)
    f.text = Wg.Font(Wg.Text(f, "GameFontHighlight"), "head", 14)
    f.text:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 8))
    f.text:SetPoint("RIGHT", -PAD, 0)
    f.why = Wg.Font(Wg.Text(f, "GameFontHighlightSmall"), "note", 13)
    f.why:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -4)
    f.why:SetPoint("RIGHT", -PAD, 0)
    Wg.TextColor(f.why, TH.muted)
    local last
    local function button(d)
      local b = UI.makeButton(f, d.text, 84, 20)
      if last then
        b:SetPoint("LEFT", last, "RIGHT", 4, 0)
      else
        b:SetPoint("BOTTOMLEFT", PAD, PAD)
      end
      last = b
      b:SetScript("OnClick", function()
        f:Hide()
        if f.entry then d.click(f.entry) end
      end)
      -- hooked, not set: SetScript would drop the button's own hover border
      b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(d.tip, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      b:HookScript("OnLeave", function() GameTooltip:Hide() end)
      return b
    end
    f.go, f.later = button(o.go), button(o.later)
    f.no = o.no and button(o.no) or nil
    f.go.restBorder = TH.accent -- kept after the mouse passes over it
    Wg.Border(f.go, TH.accent)
    f:Hide()
    Offer.frame = f
    return f
  end

  function Offer.Place()
    if Offer.frame and Offer.frame:IsShown() then place(Offer.frame) end
  end

  function Offer.Refresh()
    local e = o.entry()
    local f = Offer.frame
    if not e then
      if f then f:Hide() end
      return
    end
    if InCombatLockdown and InCombatLockdown() then return end
    f = Offer.Create()
    local was = f:IsShown() and f.entry and f.entry[o.key]
    f.entry = e
    local text, why = Offer.Texts(e)
    if Offer.Title and f.title then f.title:SetText(Offer.Title(e)) end
    f.text:SetText(text)
    f.why:SetText(why)
    local h = Wg.TITLE_H + 8 + (f.text:GetStringHeight() or 14) + 4 + (f.why:GetStringHeight() or 30) + PAD + 20 + PAD + 6
    f:SetHeight(math.max(110, math.min(260, h)))
    if was ~= e[o.key] then
      place(f)
      f:Show()
      Wg.FadeIn(f, 0.25)
    end
  end

  R.OnUpdate(function() Offer.Refresh() end)
  return Offer
end
