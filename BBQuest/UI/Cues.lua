-- BB Quest: sounds and the flash of the next-step frame (when: Core/Cues.lua and Runtime R.Cue)
-- SPDX-License-Identifier: GPL-3.0-only
--
--   objective  an objective finished: a soft ping, one green flash
--   ready      a quest is ready to turn in: the game's quest-complete sound, two green flashes
--   step       the route moved on because its first step is done: a click, one flash in the accent colour
--   zone       a turn-in finished the zone: a fanfare, three gold flashes, a big message in the middle of the screen
-- Settings: "sounds" and "flash" (Settings view). Sounds play on the effects channel, so the game's own sound settings
-- apply.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store = BBQ.Runtime, BBQ.Store
local L = ns.L

local UC = {}
BBQ.UICues = UC

local KIT = SOUNDKIT or {}
UC.SOUND = {
  objective = KIT.MAP_PING or 3175,
  ready = KIT.IG_QUEST_LIST_COMPLETE or 878,
  step = KIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856,
  zone = 888, -- the level-up fanfare
}
UC.PULSES = { objective = 1, ready = 2, step = 1, zone = 3 }
UC.PULSE_SECONDS = 0.45
UC.MIN_GAP = 1 -- seconds between two sounds

local function color(kind)
  local TH = ns.UI.W.THEME
  if kind == "zone" then return TH.gold end
  if kind == "step" then return TH.accent end
  return TH.good
end

-- The flash: a coloured glow over the frame that pulses in and out. glow[frame] = { tex, anim }.
local glow = setmetatable({}, { __mode = "k" })
function UC.Flash(kind)
  local f = BBQ.NextAction and BBQ.NextAction.frame
  if not f or not f:IsShown() then return end
  local g = glow[f]
  if not g then
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetPoint("TOPLEFT", 1, -1); t:SetPoint("BOTTOMRIGHT", -1, 1)
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    if t.SetBlendMode then t:SetBlendMode("ADD") end
    t:SetAlpha(0)
    local anim = CreateFrame("Frame", nil, f)
    anim:Hide()
    anim:SetScript("OnUpdate", function(self, dt)
      self.t = self.t + (dt or 0)
      local total = UC.PULSE_SECONDS * self.pulses
      if self.t >= total then t:SetAlpha(0); self:Hide() return end
      local phase = (self.t % UC.PULSE_SECONDS) / UC.PULSE_SECONDS -- 0..1 per pulse: up, then down
      t:SetAlpha(0.45 * (phase < 0.5 and phase * 2 or (1 - phase) * 2))
    end)
    g = { tex = t, anim = anim }
    glow[f] = g
  end
  local c = color(kind)
  g.tex:SetVertexColor(c[1], c[2], c[3])
  g.anim.t, g.anim.pulses = 0, UC.PULSES[kind] or 1
  g.anim:Show()
  UC.flashed = (UC.flashed or 0) + 1
end

function UC.Sound(kind)
  if not PlaySound then return end
  local now = GetTime and GetTime() or 0
  if UC.last and now - UC.last < UC.MIN_GAP and kind ~= "zone" then return end
  UC.last = now
  pcall(PlaySound, UC.SOUND[kind], "SFX")
end

-- A finished zone: a big message in the middle of the screen and a line in chat.
function UC.ZoneText(info)
  local t = info.totals
  local text = string.format(L["%s complete! All %d quests you can do there are done."], info.name or "?", t.done)
  if t.excluded > 0 then text = text .. " " .. string.format(L["(%d switched off or ignored)"], t.excluded) end
  return text
end

function UC.Play(kind, info)
  local s = Store.Settings()
  if s.sounds ~= false then UC.Sound(kind) end
  if s.flash ~= false then UC.Flash(kind) end
  if kind == "zone" and info then
    local text = UC.ZoneText(info)
    ns.Msg(text)
    if RaidNotice_AddMessage and RaidWarningFrame then
      local c = ns.UI.W.THEME.gold
      pcall(RaidNotice_AddMessage, RaidWarningFrame, text, { r = c[1], g = c[2], b = c[3] })
    end
  end
end
