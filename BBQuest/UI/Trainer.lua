-- BB Quest: the trainer reminder
-- SPDX-License-Identifier: GPL-3.0-only
--
-- At level 4, 8, 12, ... (every Trainer.EVERY levels) a message in the middle of the screen says to visit your class
-- trainer, then fades away on its own. Click-through: it never blocks the game. It never shows in combat: a level-up
-- in combat shows it once combat ends, and combat starting while it shows hides it until combat ends.
-- Setting: "trainer" (Settings view).
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local Store = BBQ.Store

local Trainer = {}
BBQ.Trainer = Trainer

Trainer.EVERY = 4
Trainer.FADE_IN, Trainer.HOLD, Trainer.FADE_OUT = 0.4, 6, 1.5

function Trainer.Due(level)
  return type(level) == "number" and level >= Trainer.EVERY and level % Trainer.EVERY == 0
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

function Trainer.Text(level)
  local class = UnitClass and UnitClass("player")
  local who = class and string.format(L["your %s trainer"], class) or L["your class trainer"]
  return string.format(L["Level %d!"], level), string.format(L["Visit %s to learn new spells."], who)
end

function Trainer.Create()
  if Trainer.frame then return Trainer.frame end
  local f = CreateFrame("Frame", "BBQuestTrainerReminder", UIParent)
  f:SetSize(520, 90)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(false)
  f.title = Wg.Font(f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"), "head", 28, "OUTLINE")
  f.title:SetPoint("TOP", 0, 0)
  Wg.TextColor(f.title, Wg.GAME.accent) -- written over the game world, on no page of its own
  f.text = Wg.Font(f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge"), "note", 18, "OUTLINE")
  f.text:SetPoint("TOP", f.title, "BOTTOM", 0, -8)
  f.text:SetWidth(520)
  f:SetScript("OnUpdate", function(self, dt)
    self.t = (self.t or 0) + (dt or 0)
    local t, a = self.t, 1
    if t < Trainer.FADE_IN then a = t / Trainer.FADE_IN
    elseif t > Trainer.FADE_IN + Trainer.HOLD then a = 1 - (t - Trainer.FADE_IN - Trainer.HOLD) / Trainer.FADE_OUT end
    if a <= 0 then self:Hide(); return end
    self:SetAlpha(a)
  end)
  f:Hide()
  -- events: the level-up, and combat
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_LEVEL_UP")
  ev:RegisterEvent("PLAYER_REGEN_DISABLED")
  ev:RegisterEvent("PLAYER_REGEN_ENABLED")
  ev:SetScript("OnEvent", function(_, event, level)
    if event == "PLAYER_LEVEL_UP" then
      if Trainer.Due(level) then Trainer.Show(level) end
    elseif event == "PLAYER_REGEN_DISABLED" then
      if f:IsShown() then f:Hide(); Trainer.pending = f.level end
    elseif Trainer.pending then
      local lv = Trainer.pending; Trainer.pending = nil
      Trainer.Show(lv)
    end
  end)
  Trainer.frame = f
  return f
end

-- Shows the reminder for this level now, or once combat ends.
function Trainer.Show(level)
  if Store.Settings().trainer == false then return end
  local f = Trainer.Create()
  if inCombat() then Trainer.pending = level; return end
  f.level = level
  local title, text = Trainer.Text(level)
  f.title:SetText(title); f.text:SetText(text)
  f.t = 0; f:SetAlpha(0); f:Show()
end

Trainer.Create()
