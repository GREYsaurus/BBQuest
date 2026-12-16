-- BB Quest: the setup wizard, shown once per character
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A welcome page (why BB's Tour Guide exists, and thanks), then four short pages for this character's own settings
-- (Store.CHAR_KEYS and the quest kinds): how the route picks quests, the area it covers, the kinds of quests it routes, and travel. Every choice applies at once and starts from
-- the character's current values, so "Skip" keeps what is there. Finishing or skipping marks this character as set up
-- (Store.char.setup); closing with the X asks again next login. `/bbq setup` opens it again any time.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME
local R, Store = BBQ.Runtime, BBQ.Store

local Setup = {}
BBQ.Setup = Setup

local W, H, PAD = 440, 420, 14
local PAGES = 5

local PRESET_HELP = {
  strict = "Always the lowest-level quests first, even if that means more walking.",
  balanced = "Lower levels first, but nearby work wins over long trips. A good start.",
  travel = "As little walking as possible, within a wider level range.",
  leveling = "Beta: experience first, like a leveling guide. Skips quests far below you. Goes well with Zone by level.",
}
local SCOPE = {
  { "zone", "This zone", "Only the zone you are in. When it is done, BB's Tour Guide suggests the next zone." },
  { "level", "Zone by level", "One zone for your level at a time. A popup offers the next zone when you reach its level." },
  { "continent", "This continent", "Every zone on your continent." },
  { "all", "Everywhere", "The whole world, boats and zeppelins included." },
}

-- A choice row: title, a muted line under it, an accent border while selected.
local function choice(parent, title, help, onClick)
  local b = CreateFrame("Button", nil, parent, Wg.BACKDROP_TEMPLATE)
  b:SetHeight(42)
  Wg.Skin(b, "raised")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 1)
  Wg.Color(hl, TH.hover, 0.6)
  b.title = Wg.Text(b, "GameFontHighlight")
  b.title:SetPoint("TOPLEFT", 10, -6); b.title:SetPoint("RIGHT", -10, 0)
  b.title:SetText(L[title])
  b.help = Wg.Text(b, "GameFontHighlightSmall")
  b.help:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3); b.help:SetPoint("RIGHT", -10, 0)
  b.help:SetText(L[help])
  Wg.TextColor(b.help, TH.muted)
  function b:Select(on)
    if self.SetBackdropBorderColor then
      local c = on and TH.accent or TH.border
      self:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    end
    Wg.TextColor(self.title, on and TH.accent or TH.text)
  end
  b:SetScript("OnClick", onClick)
  return b
end

-- An on/off row: label on the left, a switch on the right.
local function toggle(parent, label, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(22)
  b.label = Wg.Text(b, "GameFontHighlight")
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetText(L[label])
  b.pill = Wg.Pill(b)
  b.pill:SetPoint("RIGHT", -4, 0)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  Wg.Color(hl, TH.hover, 0.5)
  b:SetScript("OnClick", onClick)
  return b
end

local function page(f)
  local p = CreateFrame("Frame", nil, f)
  p:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 34)); p:SetPoint("BOTTOMRIGHT", -PAD, 44)
  p.heading = Wg.Font(Wg.Text(p, "GameFontNormalLarge"), "head", 16)
  p.heading:SetPoint("TOPLEFT"); p.heading:SetPoint("RIGHT")
  Wg.TextColor(p.heading, TH.accent)
  p.text = Wg.Font(Wg.Text(p, "GameFontHighlightSmall"), "note", 13)
  p.text:SetPoint("TOPLEFT", p.heading, "BOTTOMLEFT", 0, -4); p.text:SetPoint("RIGHT")
  Wg.TextColor(p.text, TH.muted)
  p:Hide()
  return p
end

local function stack(p, rows, gap, top)
  local prev
  for _, r in ipairs(rows) do
    if prev then r:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
    else r:SetPoint("TOPLEFT", p.text, "BOTTOMLEFT", 0, -(top or 10)) end
    r:SetPoint("RIGHT", p, "RIGHT")
    prev = r
  end
end

function Setup.Create()
  if Setup.frame then return Setup.frame end
  local f = Wg.Panel("BBQuestSetup", UIParent, W, H)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Wg.TitleBar(f, L["BB's Tour Guide setup"], Wg.ICON)
  Wg.CloseButton(f, function() f:Hide() end) -- asks again next login
  f.intro = Wg.Text(f, "GameFontHighlightSmall")
  f.intro:SetPoint("TOPLEFT", PAD, -(Wg.TITLE_H + 10)); f.intro:SetPoint("RIGHT", -PAD, 0)
  Wg.TextColor(f.intro, TH.muted)
  f.pages = {}

  -- 1: welcome, why BB's Tour Guide exists, and thanks
  local p0 = page(f)
  p0.heading:SetText(L["Welcome to BB's Tour Guide"])
  p0.text:SetText(L["Thank you for downloading BB's Tour Guide and giving it a try!"])
  p0.body = Wg.Text(p0, "GameFontHighlight")
  p0.body:SetPoint("TOPLEFT", p0.text, "BOTTOMLEFT", 0, -14); p0.body:SetPoint("RIGHT")
  p0.body:SetSpacing(3)
  p0.body:SetText(L["I made BB's Tour Guide for my wife, first and foremost. She doesn't care about being efficient or leveling fast. She just wants to do all the things, so I made this to help her with exactly that: it tells her where all the things are."]
    .. "\n\n" .. L["So it is not a speed-leveling guide. It won't find you the fastest way to the level cap; it shows you every quest your character can still do, and a sensible order to do them in."]
    .. "\n\n" .. L["Want to level faster? Try the Leveling (beta) route on the next page: it puts experience first and skips quests far below you. It is still being tuned."]
    .. "\n\n" .. L["The next pages set up the route for this character. Have fun out there!"])
  f.pages[1] = p0

  -- 2: how the route picks quests, and how far above your level it looks
  local p1 = page(f)
  p1.heading:SetText(L["How should the route pick quests?"])
  p1.text:SetText(L["You can change all of this later in Settings."])
  p1.choices = {}
  for _, k in ipairs(BBQ.Score.PRESET_ORDER) do
    p1.choices[k] = choice(p1, BBQ.Score.PRESET_TEXT[k], PRESET_HELP[k], function() R.SetSetting("preset", k); Setup.Sync() end)
  end
  stack(p1, { p1.choices.strict, p1.choices.balanced, p1.choices.travel, p1.choices.leveling }, 6)
  p1.ahead = Wg.Text(p1, "GameFontHighlight")
  p1.ahead:SetPoint("TOPLEFT", p1.choices.leveling, "BOTTOMLEFT", 2, -16)
  p1.minus = UI.makeButton(p1, "-", 24, 20)
  p1.plus = UI.makeButton(p1, "+", 24, 20)
  p1.plus:SetPoint("RIGHT", p1, "RIGHT", 0, 0); p1.plus:SetPoint("TOP", p1.ahead, "TOP", 0, 3)
  p1.minus:SetPoint("RIGHT", p1.plus, "LEFT", -4, 0)
  p1.minus:SetScript("OnClick", function() local s = Store.Settings(); R.SetSetting("ahead", math.max(0, (s.ahead or 3) - 1)); Setup.Sync() end)
  p1.plus:SetScript("OnClick", function() local s = Store.Settings(); R.SetSetting("ahead", math.min(10, (s.ahead or 3) + 1)); Setup.Sync() end)
  f.pages[2] = p1

  -- 3: the area the route covers
  local p2 = page(f)
  p2.heading:SetText(L["Which area should the route cover?"])
  p2.text:SetText(L["A smaller area keeps the route close by."])
  p2.choices = {}
  local rows = {}
  for _, e in ipairs(SCOPE) do
    p2.choices[e[1]] = choice(p2, e[2], e[3], function() R.SetSetting("scope", e[1]); Setup.Sync() end)
    rows[#rows + 1] = p2.choices[e[1]]
  end
  stack(p2, rows, 6)
  f.pages[3] = p2

  -- 4: the kinds of quests the route includes
  local p3 = page(f)
  p3.heading:SetText(L["Which kinds of quests should be routed?"])
  p3.text:SetText(L["Switched-off kinds are still counted in the zone totals; they just stay out of the route."])
  p3.toggles = {}
  rows = {}
  for _, k in ipairs(BBQ.KINDS) do
    p3.toggles[k] = toggle(p3, BBQ.KIND_TEXT[k], function() R.SetInclude(k, not Store.Settings().include[k]); Setup.Sync() end)
    rows[#rows + 1] = p3.toggles[k]
  end
  stack(p3, rows, 2, 8)
  f.pages[4] = p3

  -- 5: travel
  local p4 = page(f)
  p4.heading:SetText(L["Travel"])
  p4.text:SetText(L["BB's Tour Guide only points the way. It never moves your character."])
  p4.flights = toggle(p4, "Count flight paths", function() R.SetSetting("flights", not Store.Settings().flights); Setup.Sync() end)
  p4.flightPoints = toggle(p4, "Remind me to pick up flight points", function()
    R.SetSetting("flightPoints", Store.Settings().flightPoints == false); Setup.Sync() end)
  p4.hearth = toggle(p4, "Suggest the hearthstone", function() R.SetSetting("hearth", not Store.Settings().hearth); Setup.Sync() end)
  stack(p4, { p4.flights, p4.flightPoints, p4.hearth }, 4, 12)
  p4.note = Wg.Text(p4, "GameFontHighlightSmall")
  p4.note:SetPoint("TOPLEFT", p4.hearth, "BOTTOMLEFT", 4, -12); p4.note:SetPoint("RIGHT", p4, "RIGHT")
  Wg.TextColor(p4.note, TH.muted)
  p4.note:SetText(L["Flight paths count once BB's Tour Guide has seen them: open a flight master's map once on this character. With flight paths off the route walks everywhere; the reminders to pick up flight points you pass are their own switch. The hearthstone is suggested when it is ready and your inn is closer than walking; that switch also turns on reminders to make a new inn your home when there are quests around it."])
  f.pages[5] = p4

  -- bottom row: Skip on the left; Back and Next / Finish on the right; the page number in between
  f.skip = UI.makeButton(f, L["Skip"], 70, 22)
  f.skip:SetPoint("BOTTOMLEFT", PAD, 12)
  f.skip:SetScript("OnClick", function() Setup.Done() end)
  f.next = UI.makeButton(f, L["Next"], 80, 22)
  f.next:SetPoint("BOTTOMRIGHT", -PAD, 12)
  f.next:SetScript("OnClick", function()
    if f.page < PAGES then Setup.Show(f.page + 1) else Setup.Done() end
  end)
  f.back = UI.makeButton(f, L["Back"], 70, 22)
  f.back:SetPoint("RIGHT", f.next, "LEFT", -6, 0)
  f.back:SetScript("OnClick", function() if f.page > 1 then Setup.Show(f.page - 1) end end)
  f.step = Wg.Text(f, "GameFontHighlightSmall", "CENTER")
  f.step:SetPoint("BOTTOM", 0, 18)
  Wg.TextColor(f.step, TH.muted)
  if UISpecialFrames then table.insert(UISpecialFrames, "BBQuestSetup") end
  f:Hide()
  Setup.frame = f
  return f
end

-- Shows the current values on every page.
function Setup.Sync()
  local f = Setup.frame
  if not f then return end
  local s = Store.Settings()
  for k, b in pairs(f.pages[2].choices) do b:Select(s.preset == k) end
  f.pages[2].ahead:SetText(string.format(L["Quests up to %d levels above you"], s.ahead or 3))
  for k, b in pairs(f.pages[3].choices) do b:Select(s.scope == k) end
  for k, b in pairs(f.pages[4].toggles) do b.pill:Set(s.include[k] and true or false) end
  f.pages[5].flights.pill:Set(s.flights ~= false)
  f.pages[5].flightPoints.pill:Set(s.flightPoints ~= false)
  f.pages[5].hearth.pill:Set(s.hearth ~= false)
end

-- Opens the wizard on a page (default 1).
function Setup.Show(n)
  local f = Setup.Create()
  n = n or 1
  f.page = n
  for i, p in ipairs(f.pages) do if i == n then p:Show() else p:Hide() end end
  local name = UnitName and UnitName("player")
  f.intro:SetText(string.format(L["Settings for %s. Every choice applies right away."], name or L["this character"]))
  f.step:SetText(string.format(L["Step %d of %d"], n, PAGES))
  f.back:SetShown(n > 1)
  f.next:SetText(n < PAGES and L["Next"] or L["Finish"])
  Setup.Sync()
  f:SetScale(Wg.ClampScale(f, UI.WindowScale()))
  f:Show()
end

-- Marks this character as set up and closes the wizard.
function Setup.Done()
  if Store.char then Store.char.setup = (time and time()) or true end
  if Setup.frame then Setup.frame:Hide() end
end

-- Whether this character still needs the wizard.
function Setup.Pending()
  return Store.char ~= nil and not Store.char.setup and not Store.newer
end
