-- BB Quest: "Join our Discord" - the server's invite link, ready to copy
-- SPDX-License-Identifier: GPL-3.0-only
--
-- The game cannot open a web page, and addons cannot write to the clipboard, so the link is shown selected in an edit
-- box: Ctrl+C copies it, then it goes into a web browser or Discord's "Join a Server". The button is Discord's own
-- blurple so it stands out on the page; it sits in the quest window's title bar and in the report window, and
-- /bbq discord opens the same window.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME

ns.DISCORD = "https://discord.gg/2e2tkJx5k5"
Wg.BLURPLE = { 0.345, 0.396, 0.949, 1 }
Wg.BLURPLE_HOVER = { 0.278, 0.322, 0.769, 1 }
Wg.CHAT_ICON = "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up"

local popup

-- A blurple button with white text and a chat bubble; onClick defaults to opening the link window.
function Wg.DiscordButton(parent, text, w, h, onClick)
  local b = Wg.Button(parent, "", w or 130, h or 20, onClick or function() UI.ShowDiscord() end)
  local c, hv = Wg.BLURPLE, Wg.BLURPLE_HOVER
  if b.SetBackdropColor then b:SetBackdropColor(c[1], c[2], c[3], 1) end
  if b.SetBackdropBorderColor then b:SetBackdropBorderColor(hv[1], hv[2], hv[3], 1) end
  b.restBorder = hv
  local icon = b:CreateTexture(nil, "OVERLAY")
  icon:SetSize(14, 14)
  icon:SetPoint("LEFT", 6, 0)
  icon:SetTexture(Wg.CHAT_ICON)
  local fs = Wg.Font(Wg.Text(b, "GameFontHighlightSmall", "CENTER"), "head", 11)
  fs:SetJustifyV("MIDDLE")
  fs:SetPoint("LEFT", icon, "RIGHT", 4, 0)
  fs:SetPoint("RIGHT", -6, 0)
  fs:SetTextColor(1, 1, 1)
  fs:SetText(text or L["Join our Discord"])
  b.label = fs
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(L["Join our Discord"])
    GameTooltip:AddLine(L["Bug reports, ideas, help and release notes."], 1, 1, 1, true)
    GameTooltip:AddLine(ns.DISCORD, TH.muted[1], TH.muted[2], TH.muted[3])
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function create()
  local f = Wg.Panel("BBQuestDiscord", UIParent, 420, 150)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Wg.TitleBar(f, L["Join our Discord"], Wg.CHAT_ICON)
  Wg.CloseButton(f, function() f:Hide() end)
  local hint = Wg.Text(f, "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 12, -(Wg.TITLE_H + 10)); hint:SetPoint("RIGHT", -12, 0)
  hint:SetText(L["Bug reports, ideas, help and release notes. Press Ctrl+C to copy the link, then paste it into your web browser, or into Discord: + (Add a Server), Join a Server."])
  Wg.TextColor(hint, TH.text)
  local box = Wg.Box(f)
  box:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", -2, -10); box:SetPoint("RIGHT", -10, 0)
  box:SetHeight(28)
  local edit = CreateFrame("EditBox", nil, box)
  edit:SetPoint("TOPLEFT", 8, -4); edit:SetPoint("BOTTOMRIGHT", -8, 4)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal or "GameFontHighlight")
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  -- keep the link as written: typing is undone
  edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(ns.DISCORD); self:HighlightText() end end)
  edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  f.edit = edit
  local done = UI.makeButton(f, L["Close"], 90, 22)
  done:SetPoint("BOTTOMRIGHT", -10, 10)
  done:SetScript("OnClick", function() f:Hide() end)
  if UISpecialFrames then table.insert(UISpecialFrames, "BBQuestDiscord") end
  return f
end

-- Shows the invite link, selected for Ctrl+C.
function UI.ShowDiscord()
  popup = popup or create()
  popup.edit:SetText(ns.DISCORD)
  popup:SetScale(Wg.ClampScale(popup, UI.WindowScale and UI.WindowScale() or 1))
  popup:Show()
  popup.edit:SetFocus()
  popup.edit:HighlightText()
  return popup
end
