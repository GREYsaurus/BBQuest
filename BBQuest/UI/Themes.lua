-- BB Quest: the color themes and the background opacity
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A theme is one table of colors by role (bg, text, accent, ...). W.THEME holds the colors in use: its tables stay the
-- same tables and only their numbers change with the theme, so any file may keep a reference to W.THEME or to one of
-- its colors. The painters below (W.Color, W.TextColor, W.Border, W.Fill, W.Tint, W.Skin) remember which of these colors
-- each texture, text and frame was given, and W.Repaint paints them all again after a change. Text with a color written
-- into it (W.Hex) is set again by the refresh that follows (R.SetSetting).
local _, ns = ...
local UI = ns.UI

local W = {}
UI.W = W

W.FLAT = "Interface\\Buttons\\WHITE8x8"

-- Roles:
--   bg the page; panel inner boxes; raised buttons, inputs, the selected sidebar entry; hover; border hairlines and
--   dashed rules; accent stamps, the margin rule, buttons' text, switches; text; plain text given no color of its own;
--   muted notes and secondary text; disabled; disc the ground of a stamp; knob a switch's knob while on.
--   Meaning: good (done, turn-ins), gold (quest names, pick-ups; the game's quest yellow), warn, bad.
--   light = true: dark ink on a light page (no text shadow, darker quest state colors).
W.THEMES = {
  -- the travel journal: deep ink green, cream ink, terracotta
  journal = {
    bg       = { 0.106, 0.157, 0.141, 0.95 },
    panel    = { 0.133, 0.192, 0.173, 0.97 },
    raised   = { 0.161, 0.227, 0.204, 1 },
    hover    = { 0.208, 0.286, 0.259, 1 },
    border   = { 0.290, 0.373, 0.341, 1 },
    accent   = { 0.851, 0.545, 0.373, 1 },
    text     = { 0.914, 0.894, 0.839, 1 },
    plain    = { 1, 1, 1, 1 },
    muted    = { 0.624, 0.702, 0.663, 1 },
    disabled = { 0.420, 0.478, 0.455, 1 },
    disc     = { 0.064, 0.094, 0.085, 1 },
    knob     = { 1, 1, 1, 1 },
    good     = { 0.560, 0.860, 0.520, 1 },
    gold     = { 1.000, 0.820, 0.300, 1 },
    warn     = { 0.960, 0.660, 0.330, 1 },
    bad      = { 0.940, 0.450, 0.380, 1 },
  },
  -- neutral charcoal with a soft blue
  dark = {
    bg       = { 0.075, 0.078, 0.090, 0.95 },
    panel    = { 0.106, 0.110, 0.126, 0.97 },
    raised   = { 0.157, 0.163, 0.184, 1 },
    hover    = { 0.227, 0.235, 0.267, 1 },
    border   = { 0.290, 0.302, 0.341, 1 },
    accent   = { 0.494, 0.718, 0.945, 1 },
    text     = { 0.914, 0.918, 0.933, 1 },
    plain    = { 1, 1, 1, 1 },
    muted    = { 0.655, 0.671, 0.718, 1 },
    disabled = { 0.435, 0.447, 0.486, 1 },
    disc     = { 0.045, 0.047, 0.054, 1 },
    knob     = { 1, 1, 1, 1 },
    good     = { 0.560, 0.860, 0.520, 1 },
    gold     = { 1.000, 0.820, 0.300, 1 },
    warn     = { 0.960, 0.660, 0.330, 1 },
    bad      = { 0.960, 0.490, 0.440, 1 },
  },
  -- a paper page with brown ink and a red stamp
  parchment = {
    light    = true,
    bg       = { 0.890, 0.827, 0.690, 0.97 },
    panel    = { 0.929, 0.878, 0.761, 0.97 },
    raised   = { 0.839, 0.757, 0.592, 1 },
    hover    = { 0.773, 0.678, 0.494, 1 },
    border   = { 0.596, 0.486, 0.318, 1 },
    accent   = { 0.545, 0.176, 0.094, 1 },
    text     = { 0.196, 0.129, 0.071, 1 },
    plain    = { 0.196, 0.129, 0.071, 1 },
    muted    = { 0.361, 0.267, 0.173, 1 },
    disabled = { 0.545, 0.463, 0.353, 1 },
    disc     = { 0.945, 0.902, 0.800, 1 },
    knob     = { 1, 1, 1, 1 },
    good     = { 0.110, 0.345, 0.110, 1 },
    gold     = { 0.420, 0.267, 0.012, 1 },
    warn     = { 0.525, 0.235, 0.012, 1 },
    bad      = { 0.604, 0.086, 0.070, 1 },
  },
  -- black, white and bright colors, for reading with ease
  contrast = {
    bg       = { 0, 0, 0, 1 },
    panel    = { 0.035, 0.035, 0.035, 1 },
    raised   = { 0.110, 0.110, 0.110, 1 },
    hover    = { 0.260, 0.260, 0.260, 1 },
    border   = { 0.750, 0.750, 0.750, 1 },
    accent   = { 0.350, 0.850, 1.000, 1 },
    text     = { 1, 1, 1, 1 },
    plain    = { 1, 1, 1, 1 },
    muted    = { 0.860, 0.860, 0.860, 1 },
    disabled = { 0.600, 0.600, 0.600, 1 },
    disc     = { 0, 0, 0, 1 },
    knob     = { 0, 0, 0, 1 },
    good     = { 0.450, 1.000, 0.450, 1 },
    gold     = { 1.000, 0.880, 0.250, 1 },
    warn     = { 1.000, 0.700, 0.250, 1 },
    bad      = { 1.000, 0.520, 0.480, 1 },
  },
}
W.THEME_ORDER = { "journal", "dark", "parchment", "contrast" }
W.THEME_TEXT = { journal = "Journal", dark = "Dark", parchment = "Parchment", contrast = "High contrast" }

-- Quest states in the lists. A light theme uses the same colors, darkened to LIGHT_STATE of their brightness.
local STATES = {
  completed = { 0.45, 0.85, 0.45 }, ready = { 0.4, 1, 0.4 }, inprogress = { 0.95, 0.85, 0.4 }, available = { 1, 0.82, 0.2 },
  blocked_prereq = { 0.85, 0.55, 0.3 }, blocked_level = { 0.65, 0.65, 0.8 }, excluded = { 0.55, 0.55, 0.55 },
  unavailable = { 0.45, 0.45, 0.45 }, ineligible = { 0.4, 0.4, 0.4 }, unknown = { 0.8, 0.5, 0.8 }, missing = { 0.9, 0.3, 0.3 },
}
local LIGHT_STATE = 0.45

W.THEME, W.STATE = {}, {}
W.GAME = W.THEMES.journal -- for what is drawn over the game's own dark windows and tooltips: never the theme's

local known = {} -- [color table] = true: the colors that change with the theme
for role, c in pairs(W.THEMES.journal) do
  W.THEME[role] = { c[1], c[2], c[3], c[4] }
  known[W.THEME[role]] = true
end
for state, c in pairs(STATES) do
  W.STATE[state] = { c[1], c[2], c[3], 1 }
  known[W.STATE[state]] = true
end
local T = W.THEME

W.theme, W.light = "journal", false
W.opacity = 1 -- of the backgrounds, 0 to 1
local FADES = { bg = true, panel = true }

-- What each object was painted with. Colors that do not change with the theme are not kept.
local function memory() return setmetatable({}, { __mode = "k" }) end
local textures, textureAlpha, tints, tintAlpha = memory(), memory(), memory(), memory()
local texts, borders, fills, fades, shadows, shadowless = memory(), memory(), memory(), memory(), memory(), memory()

-- A flat color on a texture; alpha: the color's own when unset.
local function paintTexture(t, c, a)
  if t.SetColorTexture then t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
  else t:SetTexture(c[1], c[2], c[3], a or c[4] or 1) end
end
function W.Color(t, c, a)
  textures[t], textureAlpha[t] = known[c] and c or nil, a
  paintTexture(t, c, a)
end

-- A picture (a texture file) tinted with a color.
function W.Tint(t, c, a)
  tints[t], tintAlpha[t] = known[c] and c or nil, a
  t:SetVertexColor(c[1], c[2], c[3], a or 1)
end

local function paintText(fs, c)
  fs:SetTextColor(c[1], c[2], c[3])
  -- the fonts' black shadow smears dark ink on a light page
  if not fs.SetShadowColor then return end
  if W.light and known[c] then fs:SetShadowColor(0, 0, 0, 0); shadowless[fs] = true
  elseif shadowless[fs] then fs:SetShadowColor(0, 0, 0, 1); shadowless[fs] = nil end
end
function W.TextColor(fs, c)
  texts[fs] = known[c] and c or nil
  paintText(fs, c)
end

function W.Border(f, c)
  if not f.SetBackdropBorderColor then return end
  borders[f] = known[c] and c or nil
  f:SetBackdropBorderColor(c[1], c[2], c[3], c[4] or 1)
end

local function paintFill(f, c)
  f:SetBackdropColor(c[1], c[2], c[3], (c[4] or 1) * (fades[f] and W.opacity or 1))
end
-- A frame's background; it fades with the opacity setting when `fade` is set.
function W.Fill(f, c, fade)
  if not f.SetBackdropColor then return end
  fills[f], fades[f] = known[c] and c or nil, fade and true or nil
  paintFill(f, c)
end

W.BACKDROP = { bgFile = W.FLAT, edgeFile = W.FLAT, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } }
-- Flat background + 1 px border. `bg` and `border` are theme keys (default "bg" / "border").
function W.Skin(f, bg, border)
  if not f.SetBackdrop then return f end
  f:SetBackdrop(W.BACKDROP)
  bg = bg or "bg"
  W.Fill(f, T[bg], FADES[bg])
  W.Border(f, T[border or "border"])
  return f
end

-- A black texture behind a window (W.Shadow): it fades with the background, or it would show through.
function W.ShadowTexture(t, a)
  shadows[t] = a
  paintTexture(t, { 0, 0, 0 }, a * W.opacity)
end

local function paintBackgrounds()
  for f, c in pairs(fills) do paintFill(f, c) end
  for t, a in pairs(shadows) do paintTexture(t, { 0, 0, 0 }, a * W.opacity) end
end

-- Paints everything again in the colors in use. W.fontObjects: { [font object] = color }, the buttons' shared fonts.
W.fontObjects = {}
function W.Repaint()
  for t, c in pairs(textures) do paintTexture(t, c, textureAlpha[t]) end
  for t, c in pairs(tints) do t:SetVertexColor(c[1], c[2], c[3], tintAlpha[t] or 1) end
  for fs, c in pairs(texts) do paintText(fs, c) end
  for fo, c in pairs(W.fontObjects) do paintText(fo, c) end
  for f, c in pairs(borders) do f:SetBackdropBorderColor(c[1], c[2], c[3], c[4] or 1) end
  paintBackgrounds()
end

-- Changes the theme (an unknown one: the journal). What is on screen changes at once.
function W.SetTheme(key)
  local new = W.THEMES[key]
  if not new then key, new = "journal", W.THEMES.journal end
  if key == W.theme then return end
  W.theme, W.light = key, new.light or false
  for role, c in pairs(W.THEME) do
    for i = 1, 4 do c[i] = new[role][i] end
  end
  for state, c in pairs(W.STATE) do
    for i = 1, 3 do c[i] = STATES[state][i] * (W.light and LIGHT_STATE or 1) end
  end
  W.Repaint()
end

-- The backgrounds' opacity in percent (0 clear, 100 as the theme has it). Text, borders, buttons and lists' marks stay.
function W.SetOpacity(percent)
  local o = math.max(0, math.min(100, tonumber(percent) or 100)) / 100
  if o == W.opacity then return end
  W.opacity = o
  paintBackgrounds()
end
