-- BB Quest: the class quest run offer
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A small popup when a class quest is open for you: one you can pick up now, or one already in your quest log
-- (Core/ClassRun.lua; user, 2026-12-02). Same place and buttons as the dungeon offer (UI/DungeonOffer.lua), which waits
-- while this one is up:
--   Route it   - the route follows only this quest (and what it needs first), on any map, until it is done; once it is
--                turned in, the next class quest of its chain that is open now (R.StartClassRun);
--   Not now    - asks again after your next level-up or login;
--   No thanks  - never asks about this quest again on this character (`/bbq class <n>` still starts a run).
-- The X is "Not now". It never shows in combat; the next route update after combat shows it.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME
local R = BBQ.Runtime

local Offer = {}
BBQ.ClassOffer = Offer

local W, PAD = 300, 10

function Offer.Create()
  if Offer.frame then return Offer.frame end
  local f = Wg.Panel("BBQuestClassOffer", UIParent, W, 130)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f.title = Wg.TitleBar(f, L["Class quest"], "Interface\\Icons\\INV_Misc_Book_11")
  Wg.CloseButton(f, function() if f.entry then R.SnoozeClass(f.entry.id) end f:Hide() end)
  f.text = Wg.Font(Wg.Text(f, "GameFontHighlight"), "head", 14)
  f.text:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 8)); f.text:SetPoint("RIGHT", -PAD, 0)
  f.why = Wg.Font(Wg.Text(f, "GameFontHighlightSmall"), "note", 13)
  f.why:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -4); f.why:SetPoint("RIGHT", -PAD, 0)
  Wg.TextColor(f.why, TH.muted)
  f.go = UI.makeButton(f, L["Route it"], 84, 20); f.go:SetPoint("BOTTOMLEFT", PAD, PAD)
  f.later = UI.makeButton(f, L["Not now"], 84, 20); f.later:SetPoint("LEFT", f.go, "RIGHT", 4, 0)
  f.no = UI.makeButton(f, L["No thanks"], 84, 20); f.no:SetPoint("LEFT", f.later, "RIGHT", 4, 0)
  f.go.restBorder = TH.accent
  if f.go.SetBackdropBorderColor then f.go:SetBackdropBorderColor(TH.accent[1], TH.accent[2], TH.accent[3], 1) end
  f.go:SetScript("OnClick", function() f:Hide(); if f.entry then R.StartClassRun(f.entry.id) end end)
  f.later:SetScript("OnClick", function() f:Hide(); if f.entry then R.SnoozeClass(f.entry.id) end end)
  f.no:SetScript("OnClick", function() f:Hide(); if f.entry then R.DeclineClass(f.entry.id) end end)
  local function tip(b, text)
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(text, 1, 1, 1, true); GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  tip(f.go, L["The route follows only this quest, and what it needs first, wherever it is, until it is done; then the next class quest of its chain. Stop: /bbq class stop"])
  tip(f.later, L["Ask again after your next level-up."])
  tip(f.no, L["Do not suggest this quest again on this character. /bbq class still lists it."])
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

-- The popup's text for an offer: { text, why }. The Cozy Sleeping Bag chain (ClassRun.CHAINS; user, 2026-12-04) has
-- its own words: what the bag gives (Wowhead's Forever guide: 1% more experience a minute resting in it, up to 3%, for
-- two hours) and the danger on the way (its comments: Alliance guards near Loch Modan, about level 30, for the Horde).
function Offer.Texts(e)
  if e.bag then
    local text
    if e.inLog then text = string.format(L["The %s chain is in your quest log. Route only it until you have the bag?"], e.name)
    else text = string.format(L["Rush the %s? Route only its quest chain, across several zones, until you have it?"], e.name) end
    return text, table.concat({
      L["Resting in it gives up to 3% more experience for two hours. The chain also gives 5 Student Fodder."],
      L["It crosses higher-level zones and, for the Horde, Alliance land with guards near Loch Modan: expect some deaths."],
    }, "\n")
  end
  local text
  if e.ready then text = string.format(L["%s is ready to turn in. Route only it until it is done?"], e.name)
  elseif e.inLog then text = string.format(L["%s is in your quest log. Route only it until it is done?"], e.name)
  else text = string.format(L["%s: a class quest for you. Route only it until it is done?"], e.name) end
  local why = { L["Class quests often give a new ability or a strong reward."] }
  if e.level then why[#why + 1] = string.format(L["Quest level %d."], e.level) end
  return text, table.concat(why, "\n")
end

function Offer.Refresh()
  local e = R.ClassOffer()
  local f = Offer.frame
  if not e then if f then f:Hide() end return end
  if InCombatLockdown and InCombatLockdown() then return end
  f = Offer.Create()
  local was = f:IsShown() and f.entry and f.entry.id
  f.entry = e
  local text, why = Offer.Texts(e)
  if f.title then f.title:SetText(e.bag and L["Sleeping bag"] or L["Class quest"]) end
  f.text:SetText(text)
  f.why:SetText(why)
  local h = Wg.TITLE_H + 8 + (f.text:GetStringHeight() or 14) + 4 + (f.why:GetStringHeight() or 30) + PAD + 20 + PAD + 6
  f:SetHeight(math.max(110, math.min(260, h)))
  if was ~= e.id then place(f); f:Show(); Wg.FadeIn(f, 0.25) end
end

R.OnUpdate(function() Offer.Refresh() end)
