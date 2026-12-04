-- BB Quest: the dungeon-run offer
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A small popup from 2 levels below a dungeon's top level until that level (Core/DungeonRun.lua), only while
-- dungeon quests are switched on in Settings and no run is going:
--   Route it   - the route follows that dungeon's quests and the quests leading to them, on any map (R.StartRun);
--   Not now    - asks again after your next level-up or login;
--   No thanks  - never asks about this dungeon again on this character (`/bbq dungeon <name>` still starts a run).
-- The X is "Not now".
-- It never shows in combat; the next route update after combat shows it.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME
local R = BBQ.Runtime

local Offer = {}
BBQ.DungeonOffer = Offer

local W, PAD = 300, 10

function Offer.Create()
  if Offer.frame then return Offer.frame end
  local f = Wg.Panel("BBQuestDungeonOffer", UIParent, W, 130)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Wg.TitleBar(f, L["Dungeon before you outlevel it"], "Interface\\Icons\\INV_Misc_Key_03")
  Wg.CloseButton(f, function() if f.entry then R.SnoozeDungeon(f.entry.name) end f:Hide() end)
  f.text = Wg.Font(Wg.Text(f, "GameFontHighlight"), "head", 14)
  f.text:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 8)); f.text:SetPoint("RIGHT", -PAD, 0)
  f.why = Wg.Font(Wg.Text(f, "GameFontHighlightSmall"), "note", 13)
  f.why:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -4); f.why:SetPoint("RIGHT", -PAD, 0)
  Wg.TextColor(f.why, TH.muted)
  f.go = UI.makeButton(f, L["Route it"], 84, 20); f.go:SetPoint("BOTTOMLEFT", PAD, PAD)
  f.later = UI.makeButton(f, L["Not now"], 84, 20); f.later:SetPoint("LEFT", f.go, "RIGHT", 4, 0)
  f.no = UI.makeButton(f, L["No thanks"], 84, 20); f.no:SetPoint("LEFT", f.later, "RIGHT", 4, 0)
  f.go.restBorder = TH.accent -- kept after the mouse passes over it
  if f.go.SetBackdropBorderColor then f.go:SetBackdropBorderColor(TH.accent[1], TH.accent[2], TH.accent[3], 1) end
  f.go:SetScript("OnClick", function() f:Hide(); if f.entry then R.StartRun(f.entry.name) end end)
  f.later:SetScript("OnClick", function() f:Hide(); if f.entry then R.SnoozeDungeon(f.entry.name) end end)
  f.no:SetScript("OnClick", function() f:Hide(); if f.entry then R.DeclineDungeon(f.entry.name) end end)
  -- hooked, not set: SetScript would drop the button's own hover border
  local function tip(b, text)
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(text, 1, 1, 1, true); GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  tip(f.go, L["The route follows this dungeon's quests and the quests that lead to them, wherever they are, until they are done. Stop: /bbq dungeon stop"])
  tip(f.later, L["Ask again after your next level-up."])
  tip(f.no, L["Do not suggest this dungeon again on this character. /bbq dungeon <name> still routes it."])
  f:Hide()
  Offer.frame = f
  return f
end

-- Under the next-step frame when it shows, else near the top of the screen; the same size as the next-step frame.
local function place(f)
  f:SetScale(BBQ.Store.account.settings.nextScale or 1)
  f:ClearAllPoints()
  local na = BBQ.NextAction and BBQ.NextAction.frame
  if na and na:IsShown() then f:SetPoint("TOP", na, "BOTTOM", 0, -6)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

-- After the next-step frame was resized.
function Offer.Place()
  if Offer.frame and Offer.frame:IsShown() then place(Offer.frame) end
end

-- Dungeons inside the other faction's city: a warning for that faction (user, 2026-12-04). The Hall of Thanes is in
-- Ironforge, so the Horde die to its guards on the way and corpse run in.
Offer.ENEMY_CITY = {
  ["Hall of Thanes"] = { faction = "Horde", text = "The Hall of Thanes is inside Ironforge: as Horde, expect to die to the city guards and corpse run in to reach it." },
}

-- The popup's text for an offer: { text, why }.
function Offer.Texts(e)
  local text = string.format(L["%s: you will soon outlevel it. Do its quests now?"], e.name)
  local why = {}
  for _, w in ipairs(e.why or {}) do why[#why + 1] = w end
  local enemy = Offer.ENEMY_CITY[e.name]
  if enemy and UnitFactionGroup and UnitFactionGroup("player") == enemy.faction then why[#why + 1] = L[enemy.text] end
  return text, table.concat(why, "\n")
end

function Offer.Refresh()
  local e = R.DungeonOffer()
  local f = Offer.frame
  if not e then if f then f:Hide() end return end
  if InCombatLockdown and InCombatLockdown() then return end
  f = Offer.Create()
  local was = f:IsShown() and f.entry and f.entry.name
  f.entry = e
  local text, why = Offer.Texts(e)
  f.text:SetText(text)
  f.why:SetText(why)
  local h = Wg.TITLE_H + 8 + (f.text:GetStringHeight() or 14) + 4 + (f.why:GetStringHeight() or 30) + PAD + 20 + PAD + 6
  f:SetHeight(math.max(110, math.min(260, h)))
  if was ~= e.name then place(f); f:Show(); Wg.FadeIn(f, 0.25) end
end

R.OnUpdate(function() Offer.Refresh() end)
