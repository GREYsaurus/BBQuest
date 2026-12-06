-- BB Quest: the look (a travel journal: ink-green pages, cream ink, terracotta stamps, dashed rules) and the UI
-- helpers every window is built from
-- Copyright (C) 2026 BB Quest contributors. Theme and widgets adapted from Questwarden's UI/Widgets.lua
-- (C) 2026 GREYsaurus, GPL-3.0-only, so BB Quest looks like Questwarden.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Stock client fonts and textures, plus BB's Tour Guide's own pictures in BBQuest/Media (the stamp is drawn by
-- tools/make_journal_media.py); nothing proprietary is shipped. The theme below is the one place to change colours,
-- W.FONT_* the one place to change fonts.
local _, ns = ...
local UI = ns.UI

local W = {}
UI.W = W

W.FLAT = "Interface\\Buttons\\WHITE8x8"
W.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

W.THEME = {
  bg       = { 0.106, 0.157, 0.141, 0.95 }, -- the page: deep ink green
  panel    = { 0.133, 0.192, 0.173, 0.97 }, -- inner boxes
  raised   = { 0.161, 0.227, 0.204, 1 },    -- buttons, inputs, the selected sidebar entry
  hover    = { 0.208, 0.286, 0.259, 1 },
  border   = { 0.290, 0.373, 0.341, 1 },    -- hairlines and dashed rules
  accent   = { 0.851, 0.545, 0.373, 1 },    -- terracotta: stamps, the margin rule, buttons' text, switches
  text     = { 0.914, 0.894, 0.839, 1 },    -- cream ink
  muted    = { 0.624, 0.702, 0.663, 1 },    -- sage: notes and secondary text
  disabled = { 0.420, 0.478, 0.455, 1 },
  -- meaning colours: good (done, turn-ins), gold (the game's quest yellow: quest names, pick-ups), warn, bad
  good     = { 0.560, 0.860, 0.520, 1 },
  gold     = { 1.000, 0.820, 0.300, 1 },
  warn     = { 0.960, 0.660, 0.330, 1 },
  bad      = { 0.940, 0.450, 0.380, 1 },
}

-- Fonts that ship with every client: the carved Friz Quadrata for what a journal writes large (titles, the step), the
-- narrow Arial for its notes in the margin.
W.FONT_HEAD = "Fonts\\FRIZQT__.TTF"
W.FONT_NOTE = "Fonts\\ARIALN.TTF"
-- Sets a font string to the journal's heading ("head") or note ("note") font; keeps the template's font when the
-- client refuses it.
function W.Font(fs, kind, size, flags)
  if fs and fs.SetFont then fs:SetFont(kind == "note" and W.FONT_NOTE or W.FONT_HEAD, size or 12, flags or "") end
  return fs
end
local T = W.THEME

W.BACKDROP = { bgFile = W.FLAT, edgeFile = W.FLAT, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } }

local function color(tex, c, a)
  if tex.SetColorTexture then tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
  else tex:SetTexture(c[1], c[2], c[3], a or c[4] or 1) end
end
W.Color = color

-- "|cffRRGGBB" for a theme colour.
-- The controller in use: gamepad mode on (C_GamePad, else the GamePadEnable setting) and the controller the active
-- input. The game says which input is active (GAME_PAD_ACTIVE_CHANGED); before it has, the virtual cursor counts.
-- Gamepad mode on with mouse and keyboard in use is not enough (tester, 2026-12-03: the report text was not selected).
W.padActive = nil
local function padEnabled()
  local G = C_GamePad
  if G and G.IsEnabled then
    local ok, on = pcall(G.IsEnabled)
    if ok then return on == true end
  end
  if GetCVar then
    local ok, v = pcall(GetCVar, "GamePadEnable")
    if ok then return v == "1" end
  end
  return false
end
function W.GamePad()
  if not padEnabled() then return false end
  if W.padActive ~= nil then return W.padActive end
  -- no controller input since the reload: only the controller's virtual cursor says it is in use. A connected device
  -- is not enough (tester, 2026-12-03: gamepad mode on, device 5, mouse and keyboard in use, the text not selected)
  if IsGamePadCursorControlEnabled then
    local ok, on = pcall(IsGamePadCursorControlEnabled)
    if ok then return on == true end
  end
  return false
end
-- What the game says about the controller, for the problem report (tester, 2026-12-03: the report text was still not
-- selected with the Gamepad UI setting off): gamepad mode, the GamePadEnable setting, the active device and the last
-- GAME_PAD_ACTIVE_CHANGED.
function W.PadState()
  local G = C_GamePad
  local function call(f) if not f then return "none" end local ok, v = pcall(f) return ok and tostring(v) or "error" end
  local cvar = "none"
  if GetCVar then local ok, v = pcall(GetCVar, "GamePadEnable"); cvar = ok and tostring(v) or "error" end
  return string.format("controller in use %s (IsEnabled %s, GamePadEnable %s, active device %s, active event %s, cursor %s)",
    W.GamePad() and "yes" or "no", call(G and G.IsEnabled), cvar, call(G and G.GetActiveDeviceID), tostring(W.padActive),
    call(IsGamePadCursorControlEnabled))
end
if CreateFrame then
  local pad = CreateFrame("Frame")
  pcall(pad.RegisterEvent, pad, "GAME_PAD_ACTIVE_CHANGED")
  pad:SetScript("OnEvent", function(_, _, active) W.padActive = active and true or false end)
end

-- A read-only text box to copy from (the Discord link, a problem report): selected and focused for Ctrl+C. Not in
-- gamepad mode: a focused text box takes every key and controller button, and a controller has no Escape to let go of
-- it, so players had to reload (tester, 2026-12-02). There it takes no focus and no clicks (the virtual cursor would
-- give it focus); the text stays readable.
function W.CopyFocus(edit)
  local pad = W.GamePad()
  edit:EnableMouse(not pad)
  if pad then
    if edit.ClearFocus then edit:ClearFocus() end
    return false
  end
  edit:SetFocus()
  edit:HighlightText()
  return true
end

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

-- A dashed rule (a journal's ruled line): short dashes along the frame's width, redrawn when it is resized.
-- Anchor it like any frame; its height is the dash's thickness. W.Dashes(parent, colour key or colour, alpha)
W.DASH, W.GAP = 5, 4
function W.Dashes(parent, c, alpha)
  local d = CreateFrame("Frame", nil, parent)
  d:SetHeight(1)
  d.dashes = {}
  c = type(c) == "string" and T[c] or c or T.border
  local function layout(self)
    local w = self:GetWidth() or 0
    local n = math.max(0, math.floor((w + W.GAP) / (W.DASH + W.GAP)))
    for i = 1, math.max(n, #self.dashes) do
      local t = self.dashes[i]
      if i <= n then
        if not t then t = self:CreateTexture(nil, "ARTWORK"); color(t, c, alpha or 1); self.dashes[i] = t end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", (i - 1) * (W.DASH + W.GAP), 0)
        t:SetPoint("BOTTOMLEFT", (i - 1) * (W.DASH + W.GAP), 0)
        t:SetWidth(W.DASH)
        t:Show()
      elseif t then t:Hide() end
    end
  end
  d:SetScript("OnSizeChanged", layout)
  d.Layout = layout
  return d
end

-- A passport stamp: a dark disc (Media\stamp_disc, so the text reads over any ground), the ink ring (Media\stamp,
-- tilted a little), and inside it a big line, a small line and an optional third line, in the accent colour. Each line
-- is shrunk until it fits inside the ring; a small line still too long at its smallest wraps onto two lines.
-- st:Set(big, small[, colour[, third]]).
W.STAMP_TILT = -12
W.STAMP_INNER = 0.68 -- the widest a line may be, as a share of the stamp (the inner ring is at 0.77)

-- Sets fs to `kind` at `size`, smaller (down to minSize) while it is wider than maxW; then wraps at maxW if allowed.
function W.FitText(fs, kind, size, maxW, minSize, wrap)
  fs:SetWidth(0); fs:SetWordWrap(false)
  local function width()
    return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
  end
  W.Font(fs, kind, size)
  while size > minSize and width() > maxW do
    size = size - 1
    W.Font(fs, kind, size)
  end
  if wrap and width() > maxW then fs:SetWidth(maxW); fs:SetWordWrap(true) end
  return size
end

function W.Stamp(parent, size)
  local st = CreateFrame("Frame", nil, parent)
  st:SetSize(size, size)
  st.size = size
  local disc = st:CreateTexture(nil, "BACKGROUND")
  disc:SetAllPoints()
  disc:SetTexture(W.STAMP_DISC)
  disc:SetVertexColor(T.bg[1] * 0.6, T.bg[2] * 0.6, T.bg[3] * 0.6, 0.72)
  st.disc = disc
  local ring = st:CreateTexture(nil, "ARTWORK")
  ring:SetAllPoints()
  ring:SetTexture(W.STAMP)
  if ring.SetRotation then ring:SetRotation(math.rad(W.STAMP_TILT)) end
  st.ring = ring
  st.big = st:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  st.small = st:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  st.third = st:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  for _, fs in ipairs({ st.big, st.small, st.third }) do fs:SetJustifyH("CENTER") end
  function st:Set(big, small, c, third)
    c = c or T.accent
    local sz = self.size
    local maxW = sz * W.STAMP_INNER
    self.ring:SetVertexColor(c[1], c[2], c[3], 0.95)
    self.big:SetText(big or ""); self.small:SetText(small or ""); self.third:SetText(third or "")
    W.FitText(self.big, "head", math.floor(sz * 0.22 + 0.5), maxW, 8)
    -- the small line may run a little wider (to the inner ring) and smaller: a one-word name cannot wrap
    W.FitText(self.small, "note", math.max(8, math.floor(sz * 0.13 + 0.5)), sz * 0.75, math.max(7, math.floor(sz * 0.08)), true)
    W.FitText(self.third, "note", math.max(8, math.floor(sz * 0.08 + 0.5)), maxW, 8)
    -- the lines as one block, centred in the ring
    local gap = math.max(1, math.floor(sz * 0.02))
    local h1, h2 = self.big:GetStringHeight() or 0, (small and small ~= "") and (self.small:GetStringHeight() or 0) or 0
    local h3 = (third and third ~= "") and (self.third:GetStringHeight() or 0) or 0
    local total = h1 + (h2 > 0 and gap + h2 or 0) + (h3 > 0 and gap * 2 + h3 or 0)
    self.big:ClearAllPoints(); self.big:SetPoint("TOP", self, "CENTER", 0, total / 2)
    self.small:ClearAllPoints(); self.small:SetPoint("TOP", self.big, "BOTTOM", 0, -gap)
    self.third:ClearAllPoints(); self.third:SetPoint("TOP", self.small, "BOTTOM", 0, -gap * 2)
    for _, fs in ipairs({ self.big, self.small, self.third }) do fs:SetTextColor(c[1], c[2], c[3]) end
  end
  st:Set("", "")
  return st
end

function W.Text(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetJustifyV("TOP")
  return fs
end

-- Title across the top of a window, on the page itself: an icon, the title in the heading font, and a dashed
-- terracotta rule underneath.
W.TITLE_H = 26
function W.TitleBar(f, text, iconPath)
  local bar = f:CreateTexture(nil, "BORDER")
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("TOPRIGHT", -1, -1)
  bar:SetHeight(W.TITLE_H)
  color(bar, T.bg, 0)
  local line = W.Dashes(f, T.accent, 0.7)
  line:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 8, 0)
  line:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -8, 0)
  local fs = W.Font(W.Text(f, "GameFontNormal"), "head", 13)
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

-- The buttons' fonts: terracotta text, cream under the mouse (made once; the game's own font without CreateFont).
local buttonFonts
local function fontObject(name, base, c)
  if not CreateFont then return base end
  local fo = _G[name] or CreateFont(name)
  if fo.SetFontObject and _G[base] then fo:SetFontObject(_G[base]) end
  if fo.SetTextColor then fo:SetTextColor(c[1], c[2], c[3]) end
  return name
end
function W.ButtonFonts()
  if not buttonFonts then
    buttonFonts = { fontObject("BBQuestButtonFont", "GameFontHighlightSmall", T.accent),
                    fontObject("BBQuestButtonFontHover", "GameFontHighlightSmall", T.text) }
  end
  return buttonFonts[1], buttonFonts[2]
end

-- Flat button: an outlined label on the page. Same API as a template button (SetText, Enable/Disable, OnClick).
function W.Button(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, W.BACKDROP_TEMPLATE)
  b:SetSize(w or 60, h or 20)
  W.Skin(b, "raised")
  local normal, hover = W.ButtonFonts()
  b:SetNormalFontObject(normal)
  b:SetHighlightFontObject(hover)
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

-- A yes/no question in BB's Tour Guide's own window (W.confirm, made once): `text`, and `onYes` on Yes. Not the game's
-- StaticPopup: shown from addon code, its shared frames taint the gamepad interface until /reload (tester,
-- 2026-12-06: "taint (activeBar)" after a throw-away question). Returns the window.
function W.Confirm(text, onYes)
  local f = W.confirm
  if not f then
    f = W.Panel("BBQuestConfirm", UIParent, 320, 112)
    f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    f:SetFrameStrata("DIALOG")
    if f.SetToplevel then f:SetToplevel(true) end
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f:EnableMouse(true)
    f.text = W.Font(W.Text(f, "GameFontHighlight", "CENTER"), "note", 13)
    f.text:SetPoint("TOPLEFT", 16, -18)
    f.text:SetPoint("TOPRIGHT", -16, -18)
    if f.text.SetWordWrap then f.text:SetWordWrap(true) end
    W.TextColor(f.text, T.text)
    f.yes = W.Button(f, YES or "Yes", 110, 24, function()
      local fn = f.onYes
      f.onYes = nil
      f:Hide()
      if fn then fn() end
    end)
    f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 14)
    f.no = W.Button(f, NO or "No", 110, 24, function() f.onYes = nil; f:Hide() end)
    f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 14)
    W.confirm = f
  end
  f.text:SetText(text or "")
  f.onYes = onYes
  f:Show()
  if f.Raise then f:Raise() end
  return f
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

-- A dropdown box drawn on a row: the chosen value and a down arrow (not clickable itself: the row opens W.Menu).
-- box:Set(text).
W.ARROW_DOWN = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up"
function W.Choice(parent, w)
  local box = CreateFrame("Frame", nil, parent, W.BACKDROP_TEMPLATE)
  box:SetSize(w or 190, 16)
  W.Skin(box, "raised")
  local arrow = box:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(16, 16); arrow:SetPoint("RIGHT", 0, 0); arrow:SetTexture(W.ARROW_DOWN)
  local fs = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", 6, 0); fs:SetPoint("RIGHT", arrow, "LEFT", -2, 0); fs:SetJustifyH("LEFT"); fs:SetWordWrap(false)
  W.TextColor(fs, T.text)
  box.label = fs
  function box:Set(text) fs:SetText(text or "") end
  return box
end

-- A dropdown list under `anchor`: items = { { value, text, tip } }; the current value is marked; a click on an item
-- calls onPick(value) and closes the list. One shared list: a click anywhere else, Escape, or opening it again from
-- the same anchor closes it.
local menu
local MENU_ROW = 20
function W.Menu(anchor, items, current, onPick)
  if not menu then
    menu = CreateFrame("Frame", "BBQuestMenu", UIParent, W.BACKDROP_TEMPLATE)
    W.Skin(menu, "raised")
    W.Shadow(menu)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    if menu.SetClampedToScreen then menu:SetClampedToScreen(true) end
    menu:EnableMouse(true)
    menu.buttons = {}
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "BBQuestMenu" end
    menu:SetScript("OnEvent", function(self)
      if self:IsMouseOver() or (self.anchor and self.anchor:IsMouseOver()) then return end
      self:Hide()
    end)
    -- a click elsewhere closes it (pcall: a client without the event still closes it with Escape or its row)
    menu:SetScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnHide", function(self) pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN"); self.anchor = nil end)
    menu:Hide()
  end
  if menu:IsShown() and menu.anchor == anchor then menu:Hide() return end
  local width = math.max(anchor:GetWidth() or 0, 160)
  for i, it in ipairs(items) do
    local b = menu.buttons[i]
    if not b then
      b = CreateFrame("Button", nil, menu)
      b:SetHeight(MENU_ROW)
      local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); color(hl, T.hover, 0.8)
      b.bar = b:CreateTexture(nil, "ARTWORK"); b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT"); b.bar:SetWidth(3)
      color(b.bar, T.accent)
      b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      b.label:SetPoint("LEFT", 10, 0); b.label:SetPoint("RIGHT", -6, 0); b.label:SetJustifyH("LEFT"); b.label:SetWordWrap(false)
      b:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.text or "", 1, 0.82, 0, true)
        GameTooltip:AddLine(self.tip, 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      b:SetScript("OnClick", function(self) local pick = menu.onPick; menu:Hide(); if pick then pick(self.value) end end)
      menu.buttons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 1, -1 - (i - 1) * MENU_ROW); b:SetPoint("RIGHT", menu, "RIGHT", -1, 0)
    b.value, b.tip, b.text = it.value, it.tip, it.text
    b.label:SetText(it.text)
    if it.value == current then b.bar:Show(); W.TextColor(b.label, T.accent) else b.bar:Hide(); W.TextColor(b.label, T.text) end
    b:Show()
  end
  for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
  menu:SetSize(width, #items * MENU_ROW + 2)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  menu.anchor, menu.onPick = anchor, onPick
  -- the list goes with the window: closed when its box is hidden
  if not anchor.bbqMenuHooked and anchor.HookScript then
    anchor.bbqMenuHooked = true
    anchor:HookScript("OnHide", function(self) if menu.anchor == self then menu:Hide() end end)
  end
  menu:Show()
  return menu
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
  discard = "Interface\\Buttons\\UI-GroupLoot-Pass-Up", -- a leftover quest item to throw away (red X)
  none = "Interface\\GossipFrame\\GossipGossipIcon",
}
-- BB's Tour Guide's own pictures (BBQuest/Media, 32-bit TGA): the logo (title bars, next-step frame, addon list), its
-- round cut for the minimap button, and the bug on the "report a problem" button.
W.MEDIA = "Interface\\AddOns\\BBQuest\\Media\\"
W.ICON = W.MEDIA .. "logo"
W.ICON_ROUND = W.MEDIA .. "logo_round"
W.BUG = W.MEDIA .. "bug"
W.STAMP = W.MEDIA .. "stamp"
W.STAMP_DISC = W.MEDIA .. "stamp_disc"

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
