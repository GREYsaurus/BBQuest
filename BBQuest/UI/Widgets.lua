-- BB Quest: the look (flat, dark, one accent colour) and the UI helpers every window is built from
-- Copyright (C) 2026 BB Quest contributors. Theme and widgets adapted from Questwarden's UI/Widgets.lua
-- (C) 2026 GREYsaurus, GPL-3.0-only, so BB Quest looks like Questwarden.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Only stock client textures and fonts are used; nothing proprietary is shipped. The theme below is the one place to
-- change colours.
local _, ns = ...
local UI = ns.UI

local W = {}
UI.W = W

W.FLAT = "Interface\\Buttons\\WHITE8x8"
W.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

W.THEME = {
  bg       = { 0.055, 0.063, 0.078, 0.94 }, -- window background
  panel    = { 0.090, 0.100, 0.122, 0.96 }, -- inner boxes, title bars
  raised   = { 0.140, 0.152, 0.180, 1 },    -- buttons, inputs, the selected sidebar entry
  hover    = { 0.180, 0.196, 0.235, 1 },
  border   = { 0.200, 0.220, 0.265, 1 },
  accent   = { 0.300, 0.720, 0.980, 1 },    -- section headers, selected entry, switches
  text     = { 0.920, 0.930, 0.950, 1 },
  muted    = { 0.600, 0.630, 0.680, 1 },
  disabled = { 0.400, 0.420, 0.460, 1 },
  -- meaning colours: good (done, turn-ins), gold (the game's quest yellow: quest names, pick-ups), warn, bad
  good     = { 0.350, 1.000, 0.400, 1 },
  gold     = { 1.000, 0.820, 0.000, 1 },
  warn     = { 1.000, 0.700, 0.300, 1 },
  bad      = { 1.000, 0.380, 0.320, 1 },
}
local T = W.THEME

W.BACKDROP = { bgFile = W.FLAT, edgeFile = W.FLAT, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } }

local function color(tex, c, a)
  if tex.SetColorTexture then tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
  else tex:SetTexture(c[1], c[2], c[3], a or c[4] or 1) end
end
W.Color = color

-- "|cffRRGGBB" for a theme colour.
function W.Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
function W.TextColor(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- Flat background + 1 px border. `bg` and `border` are theme keys (default "bg" / "border").
function W.Skin(f, bg, border)
  if not f.SetBackdrop then return f end
  f:SetBackdrop(W.BACKDROP)
  local b, e = T[bg or "bg"], T[border or "border"]
  f:SetBackdropColor(b[1], b[2], b[3], b[4])
  f:SetBackdropBorderColor(e[1], e[2], e[3], e[4])
  return f
end

-- Per-frame state of the helpers below, kept apart from the frames' own fields.
local shadows, fades = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })

-- A soft dark edge around a window, so it stands off the game world.
function W.Shadow(f)
  if shadows[f] then return end
  for i, a in ipairs({ 0.22, 0.12 }) do
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetPoint("TOPLEFT", -2 * i, 2 * i)
    t:SetPoint("BOTTOMRIGHT", 2 * i, -2 * i)
    color(t, { 0, 0, 0 }, a)
  end
  shadows[f] = true
end

-- A skinned frame with a shadow.
function W.Panel(name, parent, w, h)
  local f = CreateFrame("Frame", name, parent or UIParent, W.BACKDROP_TEMPLATE)
  f:SetSize(w or 300, h or 200)
  W.Skin(f)
  W.Shadow(f)
  return f
end

-- An inner box (lighter background, border).
function W.Box(parent)
  local f = CreateFrame("Frame", nil, parent, W.BACKDROP_TEMPLATE)
  W.Skin(f, "panel")
  return f
end

-- Fades a frame in when it is shown or its content changes (without animation groups it just shows).
function W.FadeIn(f, seconds)
  if fades[f] == nil then
    local g = f.CreateAnimationGroup and f:CreateAnimationGroup()
    local a = g and g.CreateAnimation and g:CreateAnimation("Alpha")
    if not a then fades[f] = false return end
    if a.SetFromAlpha then a:SetFromAlpha(0); a:SetToAlpha(1) end
    if a.SetDuration then a:SetDuration(seconds or 0.2) end
    fades[f] = g
  end
  if fades[f] then fades[f]:Stop(); fades[f]:Play() end
end

function W.Text(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetJustifyV("TOP")
  return fs
end

-- Title strip across the top of a window: slightly lighter, accent line underneath, an icon and the title.
W.TITLE_H = 26
function W.TitleBar(f, text, iconPath)
  local bar = f:CreateTexture(nil, "BORDER")
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("TOPRIGHT", -1, -1)
  bar:SetHeight(W.TITLE_H)
  color(bar, T.panel)
  local line = f:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
  line:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT")
  line:SetHeight(1)
  color(line, T.accent, 0.8)
  local fs = W.Text(f, "GameFontNormal")
  fs:SetJustifyV("MIDDLE")
  W.TextColor(fs, T.text)
  fs:SetText(text or "")
  if iconPath then
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", bar, "LEFT", 8, 0)
    icon:SetTexture(iconPath)
    -- the game's own icons have a frame to trim; BB's Tour Guide's pictures are shown whole
    if icon.SetTexCoord and iconPath:find("Interface\\Icons\\", 1, true) then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  else
    fs:SetPoint("LEFT", bar, "LEFT", 10, 0)
  end
  return fs
end

-- Hover feedback through HookScript, so callers can still set their own OnEnter tooltips.
-- The border lights up while the mouse is over it, then goes back to f.restBorder (a colour; the normal border
-- when unset), so a button drawn with its own border colour keeps it.
local function hoverBorder(f)
  f:HookScript("OnEnter", function(s)
    if s.IsEnabled and not s:IsEnabled() then return end
    if s.SetBackdropBorderColor then s:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end
  end)
  f:HookScript("OnLeave", function(s)
    local c = s.restBorder or T.border
    if s.SetBackdropBorderColor then s:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
  end)
end

-- Flat button. Same API as a template button (SetText, Enable/Disable, OnClick).
function W.Button(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, W.BACKDROP_TEMPLATE)
  b:SetSize(w or 60, h or 20)
  W.Skin(b, "raised")
  b:SetNormalFontObject("GameFontHighlightSmall")
  b:SetHighlightFontObject("GameFontHighlightSmall")
  b:SetDisabledFontObject("GameFontDisableSmall")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  color(hl, T.hover, 0.6)
  b:SetText(text or "")
  hoverBorder(b)
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

-- Small square button showing a stock texture, with a tooltip.
function W.IconButton(parent, texture, size, tooltip, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 16, size or 16)
  b:SetNormalTexture(texture)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  if onClick then b:SetScript("OnClick", onClick) end
  if tooltip then
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(tooltip)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return b
end

-- Flat "x" in the top-right corner (inside the title bar).
function W.CloseButton(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  b:SetPoint("TOPRIGHT", -3, -3)
  local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("CENTER", 0, 1)
  t:SetText("x")
  W.TextColor(t, T.muted)
  b:SetScript("OnEnter", function() t:SetTextColor(1, 0.35, 0.3) end)
  b:SetScript("OnLeave", function() W.TextColor(t, T.muted) end)
  b:SetScript("OnClick", onClick or function() parent:Hide() end)
  return b
end

-- Sidebar entry: text with an accent bar on the left and a lighter background when selected (b:SetSelected(bool)).
function W.NavItem(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 150, h or 28)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  color(bg, T.raised)
  b.bg = bg
  local bar = b:CreateTexture(nil, "ARTWORK")
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("BOTTOMLEFT")
  bar:SetWidth(3)
  color(bar, T.accent)
  b.bar = bar
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("LEFT", 14, 0)
  fs:SetPoint("RIGHT", -6, 0)
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  b.label = fs
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  color(hl, T.hover, 0.5)
  function b:SetSelected(on)
    self.selected = on and true or false
    if self.selected then self.bar:Show(); self.bg:Show(); W.TextColor(self.label, T.text)
    else self.bar:Hide(); self.bg:Hide(); W.TextColor(self.label, T.muted) end
  end
  b:SetSelected(false)
  return b
end

-- A small on/off pill drawn on a row (not clickable itself: the row handles the click). sw:Set(on).
function W.Pill(parent)
  local sw = CreateFrame("Frame", nil, parent, W.BACKDROP_TEMPLATE)
  sw:SetSize(28, 14)
  W.Skin(sw, "raised")
  local knob = sw:CreateTexture(nil, "OVERLAY")
  knob:SetSize(8, 8)
  function sw:Set(on)
    if self.SetBackdropColor then
      local c = on and T.accent or T.raised
      self:SetBackdropColor(c[1], c[2], c[3], 1)
    end
    knob:ClearAllPoints()
    knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
    color(knob, on and { 1, 1, 1 } or T.muted)
  end
  sw:Set(false)
  return sw
end

-- Thin accent thumb on a UIPanelScrollFrameTemplate scroll bar (the arrow buttons stay).
function W.SkinScroll(scroll)
  local bar = scroll.ScrollBar
  if type(bar) ~= "table" then
    local name = scroll.GetName and scroll:GetName()
    bar = name and _G[name .. "ScrollBar"]
  end
  if type(bar) ~= "table" then return end
  local thumb = bar.ThumbTexture
  if type(thumb) ~= "table" and bar.GetThumbTexture then thumb = bar:GetThumbTexture() end
  if type(thumb) == "table" and thumb.SetTexture then
    thumb:SetTexture(W.FLAT)
    if thumb.SetSize then thumb:SetSize(6, 28) end
    color(thumb, T.accent, 0.8)
  end
end

-- Icons for route steps (stock client textures).
W.STEP_ICON = {
  pickup = "Interface\\GossipFrame\\AvailableQuestIcon",
  turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
  work = "Interface\\Icons\\INV_Sword_04",
  getitem = "Interface\\Icons\\INV_Misc_Bag_10",
  flight = "Interface\\Icons\\Ability_Hunter_EagleEye",
  sethearth = "Interface\\Icons\\INV_Misc_Rune_01",
  zone = "Interface\\Icons\\INV_Misc_Map_01",
  none = "Interface\\GossipFrame\\GossipGossipIcon",
}
-- BB's Tour Guide's own pictures (BBQuest/Media, 32-bit TGA): the logo (title bars, next-step frame, addon list), its
-- round cut for the minimap button, and the bug on the "report a problem" button.
W.MEDIA = "Interface\\AddOns\\BBQuest\\Media\\"
W.ICON = W.MEDIA .. "logo"
W.ICON_ROUND = W.MEDIA .. "logo_round"
W.BUG = W.MEDIA .. "bug"

-- Size grip ------------------------------------------------------------------------------------------------------

-- A grip in a frame's bottom-right corner that scales the whole frame, text and buttons included (for big screens and
-- TVs): drag it to grow or shrink, right-click for normal size. The frame keeps its top-left corner while it scales.
-- get() returns the saved scale (nil = normal); set(scale) saves it (nil for normal); moved(frame) runs after each
-- change so the caller can save the new position. The scale never makes the frame larger than the screen.
W.SCALE_MIN, W.SCALE_MAX = 0.6, 2.0
W.GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

function W.ClampScale(f, s)
  s = math.max(W.SCALE_MIN, math.min(W.SCALE_MAX, tonumber(s) or 1))
  local pw, ph, fw, fh = UIParent:GetWidth(), UIParent:GetHeight(), f:GetWidth(), f:GetHeight()
  if pw and fw and fw > 0 then s = math.min(s, pw * 0.98 / fw) end
  if ph and fh and fh > 0 then s = math.min(s, ph * 0.98 / fh) end
  return math.max(W.SCALE_MIN, s)
end

-- Sets the scale and keeps the frame's top-left corner where it is on screen.
function W.SetScaleKeepCorner(f, s)
  local old = f:GetScale() or 1
  local left, top = f:GetLeft(), f:GetTop()
  f:SetScale(s)
  if left and top then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / s, top * old / s)
  end
end

-- A frame holding a secure button (Use item) is protected: in combat the game blocks moving, sizing, scaling,
-- showing and hiding it.
function W.Locked(f)
  return InCombatLockdown and InCombatLockdown() and f.IsProtected and f:IsProtected() and true or false
end

function W.ScaleGrip(f, get, set, moved)
  local g = CreateFrame("Button", nil, f)
  g:SetSize(14, 14)
  g:SetPoint("BOTTOMRIGHT", -2, 2)
  g:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
  g:SetNormalTexture(W.GRIP .. "Up")
  g:SetHighlightTexture(W.GRIP .. "Highlight")
  g:SetPushedTexture(W.GRIP .. "Down")
  g:RegisterForClicks("RightButtonUp")
  local function done()
    local s = f:GetScale() or 1
    if math.abs(s - 1) < 0.02 then s = 1 end
    set(s ~= 1 and s or nil)
    if moved then moved(f) end
  end
  g:SetScript("OnMouseDown", function(self, button)
    if button ~= "LeftButton" or W.Locked(f) then return end
    W.SetScaleKeepCorner(f, f:GetScale() or 1) -- anchor at the top-left corner first
    self:SetScript("OnUpdate", function()
      if W.Locked(f) then return end
      local cx = GetCursorPosition()
      local ui = UIParent:GetEffectiveScale() or 1
      local left = (f:GetLeft() or 0) * (f:GetScale() or 1) -- in UIParent units
      local w = f:GetWidth() or 0
      if not cx or w <= 0 then return end
      local s = W.ClampScale(f, (cx / ui - left) / w)
      if math.abs(s - (f:GetScale() or 1)) > 0.005 then W.SetScaleKeepCorner(f, s) end
    end)
  end)
  g:SetScript("OnMouseUp", function(self, button)
    if button ~= "LeftButton" then return end
    self:SetScript("OnUpdate", nil)
    done()
  end)
  g:SetScript("OnClick", function() -- right-click: normal size
    if W.Locked(f) then return end
    W.SetScaleKeepCorner(f, 1)
    done()
  end)
  g:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L["Drag to resize"], 1, 1, 1)
    GameTooltip:AddLine(ns.L["Right-click: normal size"], 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  g:SetScript("OnLeave", function() GameTooltip:Hide() end)
  g.Save = done -- saves the frame's current scale and position (/bbq size)
  local s = get()
  if s then f:SetScale(W.ClampScale(f, s)) end
  f.grip = g
  return g
end

-- Older helpers, kept for callers -------------------------------------------------------------------------------

-- A flat button.
function UI.makeButton(parent, text, w, h)
  return W.Button(parent, text, w or 100, h or 22)
end

-- Fills the window's content area (below the title bar).
function UI.PlacePanel(panel, frame)
  panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(W.TITLE_H + 2))
  panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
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
