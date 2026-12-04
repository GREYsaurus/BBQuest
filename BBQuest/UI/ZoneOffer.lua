-- BB Quest: the "next zone" offer (zone by level)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- With the "Zone by level" scope (Core/LevelZones.lua; user, 2026-12-04), a small popup when it is time to move on: you
-- reached the next zone's level, you are halfway through a zone with a large level range, or the zone is nearly done.
-- Same place and look as the class quest offer (UI/ClassOffer.lua), which comes first; the dungeon offer waits for it.
--   Move on  - the route finishes this zone's quests in your log and picks up the quests that lead to the next zone,
--              then takes you there (R.MoveOnZone);
--   Not now  - asks again after your next level-up or login.
-- The X is "Not now". It never shows in combat; the next route update after combat shows it.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME
local R = BBQ.Runtime

local Offer = {}
BBQ.ZoneOffer = Offer

local W, PAD = 300, 10

function Offer.Create()
  if Offer.frame then return Offer.frame end
  local f = Wg.Panel("BBQuestZoneOffer", UIParent, W, 130)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Wg.TitleBar(f, L["Next zone"], "Interface\\Icons\\INV_Misc_Map_01")
  Wg.CloseButton(f, function() R.SnoozeZone() f:Hide() end)
  f.text = Wg.Font(Wg.Text(f, "GameFontHighlight"), "head", 14)
  f.text:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 8)); f.text:SetPoint("RIGHT", -PAD, 0)
  f.why = Wg.Font(Wg.Text(f, "GameFontHighlightSmall"), "note", 13)
  f.why:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -4); f.why:SetPoint("RIGHT", -PAD, 0)
  Wg.TextColor(f.why, TH.muted)
  f.go = UI.makeButton(f, L["Move on"], 84, 20); f.go:SetPoint("BOTTOMLEFT", PAD, PAD)
  f.later = UI.makeButton(f, L["Not now"], 84, 20); f.later:SetPoint("LEFT", f.go, "RIGHT", 4, 0)
  f.go.restBorder = TH.accent
  if f.go.SetBackdropBorderColor then f.go:SetBackdropBorderColor(TH.accent[1], TH.accent[2], TH.accent[3], 1) end
  f.go:SetScript("OnClick", function() f:Hide(); if f.entry then R.MoveOnZone(f.entry.map) end end)
  f.later:SetScript("OnClick", function() f:Hide(); R.SnoozeZone() end)
  local function tip(b, text)
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(text, 1, 1, 1, true); GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  tip(f.go, L["First the quests in your log from this zone, and quests that lead to the next one; no other pickups. Then the route takes you there."])
  tip(f.later, L["Ask again after your next level-up."])
  f:Hide()
  Offer.frame = f
  return f
end

local function place(f)
  f:SetScale(BBQ.Store.account.settings.nextScale or 1)
  f:ClearAllPoints()
  local na = BBQ.NextAction and BBQ.NextAction.frame
  if na and na:IsShown() then f:SetPoint("TOP", na, "BOTTOM", 0, -6)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

function Offer.Place()
  if Offer.frame and Offer.frame:IsShown() then place(Offer.frame) end
end

-- The popup's text for an offer: { text, why }.
function Offer.Texts(e)
  local model = R.model
  local from = model and model:MapName(e.from) or "?"
  local range = string.format(L["levels %d-%d"], e.min, e.max)
  local text
  if e.back then
    text = string.format(L["Head back to %s (%s) for its quests at your level?"], e.name, range)
  elseif e.reason == "halfway" then
    text = string.format(L["You are halfway through %s. Try %s (%s) for a while? It offers to come back later."], from, e.name, range)
  elseif e.reason == "done" then
    text = string.format(L["%s is nearly done. Move on to %s (%s)?"], from, e.name, range)
  else
    text = string.format(L["You reached %s's level (%s). Move on?"], e.name, range)
  end
  local why = {
    string.format(L["First the %s quests in your log, and quests that lead to %s; then the route takes you there."], from, e.name),
    string.format(L["%d quests there for your level."], e.count),
  }
  return text, table.concat(why, "\n")
end

function Offer.Refresh()
  local e = R.ZoneOffer()
  local f = Offer.frame
  if not e then if f then f:Hide() end return end
  if InCombatLockdown and InCombatLockdown() then return end
  f = Offer.Create()
  local was = f:IsShown() and f.entry and f.entry.map
  f.entry = e
  local text, why = Offer.Texts(e)
  f.text:SetText(text)
  f.why:SetText(why)
  local h = Wg.TITLE_H + 8 + (f.text:GetStringHeight() or 14) + 4 + (f.why:GetStringHeight() or 30) + PAD + 20 + PAD + 6
  f:SetHeight(math.max(110, math.min(260, h)))
  if was ~= e.map then place(f); f:Show(); Wg.FadeIn(f, 0.25) end
end

R.OnUpdate(function() Offer.Refresh() end)
