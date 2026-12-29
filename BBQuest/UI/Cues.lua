-- BB Quest: sounds and the flash of the next-step frame (when: Core/Cues.lua and Runtime R.Cue)
-- SPDX-License-Identifier: GPL-3.0-only
--
--   objective  an objective finished: a soft ping, one green flash
--   ready      a quest is ready to turn in: the game's quest-complete sound, two green flashes
--   step       the route moved on because its first step is done: a click, one flash in the accent colour
--   zone       a turn-in finished the zone: a fanfare, three gold flashes, and the zone's passport stamp pressed in the
--              middle of the screen (UC.ShowStamp)
-- Settings: "sounds" and "flash" (Settings view). Sounds play on the effects channel, so the game's own sound settings
-- apply.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local Store = BBQ.Store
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
    t:SetTexture(ns.UI.W.FLAT)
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
  -- added light does not show on a light page: there the color itself is laid over it
  if g.tex.SetBlendMode then g.tex:SetBlendMode(ns.UI.W.light and "BLEND" or "ADD") end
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

-- The passport stamp of a finished zone, in the middle of the screen: pressed in (big and faint to its size), held,
-- then faded out. Shown once per finished zone; the chat line says the rest.
UC.STAMP_SIZE = 200
UC.STAMP_TIMES = { press = 0.22, hold = 3.2, fade = 1.0 }
function UC.ShowStamp(info)
  local Wg = ns.UI.W
  local f = UC.stamp
  if not f then
    f = CreateFrame("Frame", "BBQuestZoneStamp", UIParent)
    f:SetSize(UC.STAMP_SIZE, UC.STAMP_SIZE)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("HIGH")
    f.stamp = Wg.Stamp(f, UC.STAMP_SIZE)
    f.stamp:SetPoint("CENTER")
    f:SetScript("OnUpdate", function(self, dt)
      self.t = self.t + (dt or 0)
      local tm = UC.STAMP_TIMES
      local t = self.t
      if t < tm.press then
        local p = t / tm.press
        self:SetAlpha(p); self.stamp:SetScale(1.6 - 0.6 * p)
      elseif t < tm.press + tm.hold then
        self:SetAlpha(1); self.stamp:SetScale(1)
      elseif t < tm.press + tm.hold + tm.fade then
        self:SetAlpha(1 - (t - tm.press - tm.hold) / tm.fade)
      else
        self:Hide()
      end
    end)
    UC.stamp = f
  end
  -- "COMPLETE", the zone's full name, and the quests done with the day: "31 quests  -  27 Nov 2026"
  local t = info.totals
  local day = date and date("%d %b %Y")
  local third = t and string.format(L["%d quests"], t.done) or ""
  if day then third = third .. (third ~= "" and "  -  " or "") .. day end
  f.stamp:Set(L["COMPLETE"], tostring(info.name or "?"):upper(), Wg.THEME.accent, third)
  f.t = 0
  f:SetAlpha(0)
  f:Show()
end

function UC.Play(kind, info)
  local s = Store.Settings()
  if s.sounds ~= false then UC.Sound(kind) end
  if s.flash ~= false then UC.Flash(kind) end
  if kind == "zone" and info then
    ns.Msg(UC.ZoneText(info))
    UC.ShowStamp(info)
  end
end
