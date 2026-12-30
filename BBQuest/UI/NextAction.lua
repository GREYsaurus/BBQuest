-- BB Quest: the "next step" frame
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A small movable frame with the first route step and short notes, and buttons: Map, Ignore (or Go there / Stop run),
-- Settings, plus link in chat, report a problem and Use item. Shown or hidden by the setting; in combat, showing,
-- hiding and resizing wait until combat ends. It never acts on its own.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store = BBQ.Runtime, BBQ.Store

local NA = { cur = {} } -- cur: what the frame shows: { step } or { zone } (a suggestion)
BBQ.NextAction = NA

local L = ns.L
local KIND = BBQ.STEP_KIND_TEXT

local function button(parent, text, w)
  return ns.UI.makeButton(parent, text, w, 20)
end

local HEAD_H, PAD = 24, 8
-- the passport stamp of the zone's progress (top-right) and the room the text leaves for it
NA.STAMP, NA.STAMP_ROOM = 64, 66

function NA.Create()
  if NA.frame then return NA.frame end
  local Wg = ns.UI.W
  local TH = Wg.THEME
  local f = Wg.Panel("BBQuestNextAction", UIParent, 320, 110)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  local function savePos(self)
    local p, _, rp, x, y = self:GetPoint()
    Store.account.settings.nextPos = { p, rp, x, y }
  end
  f:SetScript("OnDragStart", function(self) if not Wg.Locked(self) then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self) end)
  local pos = Store.account.settings.nextPos
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOP", UIParent, "TOP", 0, -120) end
  -- size grip (bottom-right corner; the Use item button sits left of it)
  Wg.ScaleGrip(f, function() return Store.account.settings.nextScale end,
    function(sc) Store.account.settings.nextScale = sc end,
    function(self)
      savePos(self)
      if BBQ.DungeonOffer and BBQ.DungeonOffer.Place then BBQ.DungeonOffer.Place() end
      if BBQ.ClassOffer and BBQ.ClassOffer.Place then BBQ.ClassOffer.Place() end
      if BBQ.ZoneOffer and BBQ.ZoneOffer.Place then BBQ.ZoneOffer.Place() end
    end)

  -- a journal page: the header is a note at the top ("BB's Tour Guide  pick up"), a dashed rule under it
  local strip = f:CreateTexture(nil, "BORDER")
  strip:SetPoint("TOPLEFT", 1, -1); strip:SetPoint("TOPRIGHT", -1, -1); strip:SetHeight(HEAD_H)
  Wg.Color(strip, TH.bg, 0)
  local line = Wg.Dashes(f, TH.border)
  line:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", PAD, 0); line:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", -PAD, 0)
  local logo = f:CreateTexture(nil, "ARTWORK")
  logo:SetSize(14, 14); logo:SetPoint("LEFT", strip, "LEFT", 6, 0); logo:SetTexture(Wg.ICON)
  f.head = Wg.Font(Wg.Text(f, "GameFontNormalSmall"), "note", 12)
  f.head:SetPoint("LEFT", logo, "RIGHT", 6, 0); f.head:SetPoint("RIGHT", strip, "RIGHT", -8, 0); f.head:SetJustifyV("MIDDLE")
  f.head:SetWordWrap(false)
  Wg.TextColor(f.head, TH.text)

  -- the step: icon and text in the heading font, a dashed rule, then the notes in the note font; a terracotta margin
  -- rule on the left, and the zone's passport stamp in the top-right corner
  local bar = f:CreateTexture(nil, "BORDER")
  bar:SetPoint("TOPLEFT", 4, -(HEAD_H + 4)); bar:SetPoint("BOTTOMLEFT", 4, 34); bar:SetWidth(1)
  Wg.Color(bar, TH.accent, 0.8)
  f.stamp = Wg.Stamp(f, NA.STAMP)
  f.stamp:SetPoint("TOPRIGHT", -PAD + 2, -(HEAD_H + 3))
  f.stamp:EnableMouse(true)
  f.stamp:SetScript("OnEnter", function(self)
    if not NA.progress then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(NA.progress, 1, 1, 1)
    GameTooltip:Show()
  end)
  f.stamp:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.stamp:Hide()
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(16, 16); f.icon:SetPoint("TOPLEFT", PAD + 2, -(HEAD_H + PAD))
  f.text = Wg.Font(Wg.Text(f, "GameFontHighlight"), "head", 14)
  f.text:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 6, 0); f.text:SetPoint("RIGHT", -(PAD + NA.STAMP_ROOM), 0)
  Wg.TextColor(f.text, TH.text)
  f.rule = Wg.Dashes(f, TH.border)
  f.rule:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -6); f.rule:SetPoint("RIGHT", -(PAD + NA.STAMP_ROOM), 0)
  f.why = Wg.Font(Wg.Text(f, "GameFontHighlightSmall"), "note", 13)
  f.why:SetPoint("TOPLEFT", f.rule, "BOTTOMLEFT", 0, -6); f.why:SetPoint("RIGHT", -(PAD + NA.STAMP_ROOM), 0)
  Wg.TextColor(f.why, TH.muted)

  f.report = Wg.IconButton(f, Wg.BUG, 14, L["Report a problem with this step"],
    function() ns.UI.ShowReport() end)
  f.report:SetPoint("RIGHT", strip, "RIGHT", -6, 0)
  -- link the step's quest in chat, to ask for help with it
  f.link = Wg.IconButton(f, NA.LINK_ICON, 16, L["Link this quest in chat"], function() NA.LinkInChat(NA.cur.linkIds) end)
  f.link:SetPoint("RIGHT", f.report, "LEFT", -6, 0)
  f.head:SetPoint("RIGHT", f.link, "LEFT", -6, 0)
  f.map = button(f, L["Map"], 64); f.map:SetPoint("BOTTOMLEFT", PAD, PAD)
  f.skip = button(f, L["Ignore"], 64); f.skip:SetPoint("LEFT", f.map, "RIGHT", 4, 0)
  f.open = button(f, L["Settings"], 64); f.open:SetPoint("LEFT", f.skip, "RIGHT", 4, 0)
  f.map:SetScript("OnClick", function()
    -- a leftover quest item: the button throws it away (after the game's question)
    if NA.cur.junk and not NA.cur.step then BBQ.LeftoverUI.ThrowAway(NA.cur.junk.item) return end
    -- Leveling (beta): a low quest with nothing done; the button abandons it (after the game's question)
    if NA.cur.abandon and not NA.cur.step then R.AskAbandon(NA.cur.abandon) return end
    local s, z = NA.cur.step, NA.cur.zone
    if s and s.loc and s.loc.x then ns.ShowOnMap({ mapID = s.loc.map, x = s.loc.x, y = s.loc.y, name = BBQ.Planner.StepText(R.model, s) })
    elseif z and z.point then ns.ShowOnMap({ mapID = z.point.map, x = z.point.x, y = z.point.y, name = z.name .. " - " .. (z.point.who or "") }) end
  end)
  -- "Ignore" for a step; "Go there" when the frame suggests the next zone
  f.skip:SetScript("OnClick", function()
    local s, z = NA.cur.step, NA.cur.zone
    if NA.cur.junk and not s then R.KeepItem(NA.cur.junk.item, true)
    elseif NA.cur.abandon and not s then R.KeepQuest(NA.cur.abandon.id, true)
    elseif s and (s.kind == "flight" or s.kind == "sethearth") then R.DeclineErrand(s.key)
    elseif s then R.SetIgnored(s.quests[1], true)
    elseif z then R.SetTargetZone(z.map)
    elseif NA.cur.run then R.StopRun()
    elseif NA.cur.classRun then R.StopClassRun() end
  end)
  f.skip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(NA.cur.junk and not NA.cur.step and L["Keep it: not suggested again on this character (/bbq junk reset)"]
      or NA.cur.abandon and not NA.cur.step and L["Keep it: not suggested again on this character (/bbq abandon reset)"]
      or NA.cur.zone and not NA.cur.step and L["Route to this zone until you arrive (stop: /bbq suggest stop)"]
      or NA.cur.run and not NA.cur.step and L["Stop the dungeon run: the route goes back to your area and level band"]
      or NA.cur.classRun and not NA.cur.step and L["Stop the class quest run: the route goes back to your area and level band"]
      or NA.cur.step and (NA.cur.step.kind == "flight" or NA.cur.step.kind == "sethearth")
        and L["Skip this: not suggested again on this character"]
      or L["Ignore this quest (restore it in the quest window)"], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  f.skip:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- opens the quest window on its Settings view (the other views are one click away in its sidebar)
  f.open:SetScript("OnClick", function()
    ns.UI.Open()
    if BBQ.QuestPanel and BBQ.QuestPanel.SetView then BBQ.QuestPanel.SetView("settings") end
  end)

  -- "Use item": for a quest that starts from an item already in your bags. A secure action button, so your click uses
  -- the item (the game allows that only for a click by you, and it cannot be changed during combat).
  local tpl = "SecureActionButtonTemplate" .. (Wg.BACKDROP_TEMPLATE and (", " .. Wg.BACKDROP_TEMPLATE) or "")
  local use = CreateFrame("Button", "BBQuestUseItem", f, tpl)
  use:SetSize(88, 20); use:SetPoint("BOTTOMRIGHT", -20, PAD)
  Wg.Skin(use, "raised")
  Wg.Border(use, TH.accent)
  use:RegisterForClicks("AnyUp", "AnyDown")
  use:SetAttribute("type", "item")
  use.icon = use:CreateTexture(nil, "ARTWORK")
  use.icon:SetSize(14, 14); use.icon:SetPoint("LEFT", 4, 0)
  use.label = use:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  use.label:SetPoint("LEFT", use.icon, "RIGHT", 4, 0); use.label:SetPoint("RIGHT", -4, 0)
  use.label:SetText(L["Use item"])
  Wg.TextColor(use.label, TH.plain)
  local hl = use:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 1)
  Wg.Color(hl, TH.hover, 0.6)
  use:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if self.itemId and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemId) end
    local a = Wg.GAME.accent
    GameTooltip:AddLine(L["Click to use it and start the quest."], a[1], a[2], a[3], true)
    GameTooltip:Show()
  end)
  use:SetScript("OnLeave", function() GameTooltip:Hide() end)
  use:Hide()
  f.use = use
  -- changes to the secure button wait for the end of combat
  local wait = CreateFrame("Frame")
  wait:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if NA.pendingUse ~= nil then local id = NA.pendingUse; NA.pendingUse = nil; NA.SetUseItem(id or nil) end
    if NA.pendingLayout then NA.pendingLayout = nil; NA.Layout(f) end
  end)
  f.useWait = wait
  -- an item taken out of the bank changes no route (you had it either way): redraw the step so its bank line goes
  local bags = CreateFrame("Frame")
  bags:RegisterEvent("BAG_UPDATE_DELAYED")
  bags:SetScript("OnEvent", function()
    local step = NA.cur and NA.cur.step
    if f:IsShown() and step and (NA.BankItems(step) ~= nil) ~= (NA.bankShown == true) then
      ns.SafeCall("bbq-bankline", NA.Refresh, R.route)
    end
  end)
  -- an item the client had not loaded: once it has, the step's auction house line can say whether it can be sold
  local items = CreateFrame("Frame")
  items:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  items:SetScript("OnEvent", function()
    if NA.auctionWaiting and f:IsShown() and NA.cur and NA.cur.step then
      NA.auctionWaiting = nil
      ns.SafeCall("bbq-auctionline", NA.Refresh, R.route)
    end
  end)
  -- the countdown of a timed quest: the notes once a second while one shows
  local clock, acc = CreateFrame("Frame", nil, f), 0
  clock:SetScript("OnUpdate", function(_, dt)
    acc = acc + (dt or 0)
    if acc < 1 then return end
    acc = 0
    local step = NA.cur and NA.cur.step
    if NA.ticking and step and f:IsShown() then f.why:SetText(NA.WithProgress(NA.WhyText(step))) end
  end)
  f:Hide()
  NA.frame = f
  return f
end

-- The step for the frame. A work step gets one line per target under the quest names, its progress in colour:
-- "Objectives for A and B" / "  kill Mottled Boar   3/8" (accent while open, green once done).
function NA.StepText(step)
  local Pl = BBQ.Planner
  if step.kind ~= "work" or not step.cluster then return Pl.StepText(R.model, step) end
  local Wg = ns.UI.W
  local lines = { Pl.WorkHeading(R.model, step) }
  for _, e in ipairs(Pl.WorkTargets(step, R.model)) do
    local line = "  " .. e.label:sub(1, 1):upper() .. e.label:sub(2)
    if e.drop then line = line .. " " .. Wg.Hex(Wg.THEME.muted) .. "(" .. e.drop .. ")|r" end
    if #e.counts > 0 then
      local done = true
      for _, c in ipairs(e.counts) do if c[1] < c[2] then done = false end end
      line = line .. "   " .. Wg.Hex(done and Wg.THEME.good or Wg.THEME.accent) .. Pl.CountText(e.counts) .. "|r"
    end
    lines[#lines + 1] = line
  end
  -- an item made from bought ones (Prepared Incense) to use here, not in your bags yet: say how it is made
  local said = {}
  for _, t in ipairs(step.cluster.tasks or {}) do
    local id = t.obj.useItem
    if id and not said[id] and not t.obj.source then
      local madeHere = false
      for _, x in ipairs(BBQ.Objectives.For(R.model, R.model:Quest(t.quest))) do
        if x.made and x.id == id then madeHere = true end
      end
      local n = R.ItemCount and R.ItemCount(id)
      if madeHere and not (n and n > 0) then
        said[id] = true
        lines[#lines + 1] = Wg.Hex(Wg.THEME.muted) .. string.format(L["Combine the items you bought into %s first (in your bags)."],
          t.obj.useName or "?") .. "|r"
      end
    end
  end
  -- an objective of these quests that an NPC trades for an item you do not have (Pixel's Warsong Saw Blades, for a
  -- Deadly Blunderbuss): no trip for it, so say what is missing
  local seen = {}
  for _, t in ipairs(step.cluster.tasks or {}) do
    if not seen[t.quest] then
      seen[t.quest] = true
      local q = R.model:Quest(t.quest)
      for _, o in ipairs(q and BBQ.Objectives.For(R.model, q) or {}) do
        local miss
        for _, item in ipairs(BBQ.Objectives.HandIns(R.model, o)) do
          local n = R.ItemCount and R.ItemCount(item)
          if not (n and n > 0) and not BBQ.Objectives.Placeable(R.model, item) then miss = item break end
        end
        if miss and R.progress and BBQ.Objectives.Done(R.progress, t.quest, o) ~= true then
          local giver = R.model:Npc((o.vendors or {})[1] or 0)
          local it = R.model:Item(miss)
          lines[#lines + 1] = Wg.Hex(Wg.THEME.muted) .. string.format(L["%s trades %s for a %s, which you do not have."],
            giver and giver.name or "?", o.name or "?", it and it.name or "?") .. "|r"
        end
      end
    end
  end
  return table.concat(lines, "\n")
end

-- The escort quests of a pickup or work step (names), or nil. A turn-in needs no warning.
function NA.EscortNames(step)
  if not (step and R.model) or (step.kind ~= "pickup" and step.kind ~= "work") then return nil end
  local names = {}
  for _, id in ipairs(step.quests or {}) do
    local q = R.model:Quest(id)
    if q and R.model:IsEscort(q) then names[#names + 1] = q.name end
  end
  return #names > 0 and names or nil
end

-- The quests of a pickup or work step that flag you for PvP (names), or nil (Model.PVP_FLAG_IDS).
function NA.PvpNames(step)
  if not (step and R.model) or (step.kind ~= "pickup" and step.kind ~= "work") then return nil end
  local names = {}
  for _, id in ipairs(step.quests or {}) do
    local q = R.model:Quest(id)
    if q and R.model:FlagsPvp(q) then names[#names + 1] = q.name end
  end
  return #names > 0 and names or nil
end

-- The items the step needs that are in your bank and not your bags (names, in order), or nil: a library book to
-- bring, a quest-starting item, an item to hand in or to use, or one the quest has you collect (e.g. a book left in
-- the bank).
function NA.BankItems(step)
  if not (step and R.model and R.BankCount) then return nil end
  local ids, seen = {}, {}
  local function want(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  want(step.item); want(step.starter)
  for _, t in ipairs(step.cluster and step.cluster.tasks or {}) do want(t.obj.useItem); if t.obj.kind == "item" then want(t.obj.id) end end
  if step.kind == "work" or step.kind == "turnin" then
    for _, id in ipairs(step.quests or {}) do
      local q = R.model:Quest(id)
      want(q and q.sourceItem)
      if step.kind == "turnin" then for _, i in ipairs(q and q.objectives and q.objectives.i or {}) do want(i) end end
    end
  end
  -- a quest offered while you carry a library book: one of them, when none is in your bags
  if step.kind == "pickup" then
    for _, id in ipairs(step.quests or {}) do
      local books = R.model:BooksFor(R.model:Quest(id))
      if books then
        local carried, banked = false, nil
        for item in pairs(books) do
          local n = R.ItemCount(item)
          if n and n > 0 then carried = true end
          local b = R.BankCount(item)
          if b and b > 0 and (not banked or item < banked) then banked = item end
        end
        if not carried then want(banked) end
      end
    end
  end
  local names = {}
  for _, id in ipairs(ids) do
    local n, b = R.ItemCount(id), R.BankCount(id)
    if not (n and n > 0) and b and b > 0 then
      local it = R.model:Item(id)
      names[#names + 1] = it and it.name or ("item " .. id)
    end
  end
  return #names > 0 and names or nil
end

function NA.BankLine(step)
  local names = NA.BankItems(step)
  NA.bankShown = names ~= nil
  if not names then return nil end
  local Wg = ns.UI.W
  return Wg.Hex(Wg.THEME.warn) .. string.format(L["In your bank: %s. Take it out first."], table.concat(names, ", ")) .. "|r"
end

-- The items of a work step's quests that can be bought on the auction house (e.g. Nogg's Ring Redo):
-- their names, nil when none. Only items still short of the count asked for; the client says whether an item can be
-- sold (Runtime.Sellable), so an item it has not loaded yet is left out until it has (GET_ITEM_INFO_RECEIVED).
-- With the quest in your log, only items an open line of it names: the data may list more (Beasts of Thunder Ridge,
-- 96875: Cured Light Hide besides the Rough Lizard Hide the log asks for).
local function logAsks(entry, name)
  if not (entry and entry.objectives and #entry.objectives > 0) then return true end
  local lname = name:lower()
  for _, o in ipairs(entry.objectives) do
    if not o.finished and type(o.text) == "string" and o.text:lower():find(lname, 1, true) then return true end
  end
  return false
end
function NA.AuctionItems(step)
  if not (step and step.kind == "work" and R.model and R.Sellable) then return nil end
  local names, seen = {}, {}
  NA.auctionWaiting = nil
  local function consider(id, item)
    if seen[item] then return end
    seen[item] = true
    local ok, name = R.Sellable(item)
    if ok == nil then NA.auctionWaiting = true end
    if ok and name and logAsks(R.progress and R.progress:Entry(id), name) then names[#names + 1] = name end
  end
  -- the step's own item objectives: not an item of its quests another step gets (Brutal Armor: the Iron Bar under
  -- "Collect Smoky Iron Ingot 0/15")
  local tasks = step.cluster and step.cluster.tasks
  if tasks then
    for _, t in ipairs(tasks) do
      if t.obj and t.obj.kind == "item" and t.obj.id then consider(t.quest or (step.quests or {})[1], t.obj.id) end
    end
  else
    for _, id in ipairs(step.quests or {}) do
      local q = R.model:Quest(id)
      for _, item in ipairs(q and q.objectives and q.objectives.i or {}) do consider(id, item) end
    end
  end
  return #names > 0 and names or nil
end

function NA.AuctionLine(step)
  local names = NA.AuctionItems(step)
  if not names then return nil end
  return string.format(L["Can be bought on the auction house: %s."], table.concat(names, ", "))
end

function NA.PvpWarning(step)
  if not NA.PvpNames(step) then return nil end
  local Wg = ns.UI.W
  return Wg.Hex(Wg.THEME.bad) .. L["PvP: this quest flags you for PvP."] .. "|r"
end

-- The quests of a pickup or work step that may be too hard alone (not escorts, which have their own warning):
-- { { name, hint } }, hint a suggested group size or "elite"; nil when none.
function NA.GroupQuests(step)
  if not (step and R.model and R.GroupHint) or (step.kind ~= "pickup" and step.kind ~= "work") then return nil end
  local out = {}
  for _, id in ipairs(step.quests or {}) do
    local q = R.model:Quest(id)
    local hint = q and not R.model:IsEscort(q) and R.GroupHint(id)
    if hint then out[#out + 1] = { name = q.name, hint = hint } end
  end
  return #out > 0 and out or nil
end

-- Dungeon quests of a pickup or work step that are done outside the dungeon (Objectives.OutsideDungeon): a line
-- saying so, and an orange one when the creatures out there are elites. nil when none.
function NA.OutsideLines(step)
  if not (step and R.model) or (step.kind ~= "pickup" and step.kind ~= "work") then return nil end
  local O = BBQ.Objectives
  local dungeons, seen, elite = {}, {}, false
  for _, id in ipairs(step.quests or {}) do
    local q = R.model:Quest(id)
    if q and O.OutsideDungeon(R.model, q) then
      local d = R.model.dungeonQuests[id].name
      if not seen[d] then seen[d] = true; dungeons[#dungeons + 1] = d end
      if O.OutsideElite(R.model, q, R.Faction()) then elite = true end
    end
  end
  if #dungeons == 0 then return nil end
  local Wg = ns.UI.W
  local lines = { Wg.Hex(Wg.THEME.accent) .. string.format(L["A %s quest you can do outside the dungeon."],
    table.concat(dungeons, ", ")) .. "|r" }
  if elite then lines[2] = Wg.Hex(Wg.THEME.warn) .. L["The creatures there are elite: you may need a group."] .. "|r" end
  return lines
end

-- The elites you must kill for a quest-starting item: the "get the item" step's droppers, when every one of them is
-- an elite hostile to you (a normal creature that drops it too needs no group). Names, or nil.
function NA.EliteDroppers(step)
  if not (step and R.model) or step.kind ~= "getitem" then return nil end
  local src = step.source or {}
  local npcs = src.npcs or {}
  if #npcs == 0 or #(src.objects or {}) > 0 or #(src.vendors or {}) > 0 then return nil end
  local names, faction = {}, R.Faction()
  for _, n in ipairs(npcs) do
    if not (n.id and R.model:IsHostileElite(n.id, faction)) then return nil end
    names[#names + 1] = n.name
  end
  return names
end

-- An orange warning for a step with an elite or group quest, or an item that only elites drop; nil when none.
function NA.GroupWarning(step)
  local drop = NA.EliteDroppers(step)
  if drop then
    local Wg = ns.UI.W
    return Wg.Hex(Wg.THEME.warn) .. L["Dropped by elites: you may need a group."] .. "|r"
  end
  local qs = NA.GroupQuests(step)
  if not qs then return nil end
  local size
  for _, g in ipairs(qs) do
    if type(g.hint) == "number" and (not size or g.hint > size) then size = g.hint end
  end
  local Wg = ns.UI.W
  return Wg.Hex(Wg.THEME.warn) .. (size and string.format(L["Group quest: best with %d players."], size)
    or L["Elite enemies: you may need a group."]) .. "|r"
end

-- The orange "find a group" line for quests (names) with a hint: a suggested group size or "elite". Also used by
-- the quest details.
function NA.GroupText(hint, names)
  local Wg = ns.UI.W
  local what = type(hint) == "number" and string.format(L["Group quest (suggested group: %d)"], hint) or L["Elite quest"]
  return Wg.Hex(Wg.THEME.warn) .. string.format(L["%s: %s. Elite enemies; if it is too hard alone, find a group."],
    what, names) .. "|r"
end

-- "45:00" / "1:02:03"
function NA.Clock(secs)
  secs = math.max(0, math.floor(secs + 0.5))
  local h, m, s = math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
NA.TIME_LOW = 300 -- seconds: the countdown turns red

-- Timed quests of a step: a countdown for one in your log (orange, red in the last 5 minutes), a red warning before
-- you take one. Returns lines (or nil) and whether a countdown is shown.
function NA.TimedLines(step)
  if not (step and R.model) then return nil, false end
  local Wg = ns.UI.W
  local lines, ticking = {}, false
  -- the step's quests, and the timed quest it serves (Finding the Antidote runs on Need for a Cure's clock)
  local ids, seen = {}, {}
  for _, id in ipairs(step.quests or {}) do ids[#ids + 1] = id; seen[id] = true end
  if step.timed and not seen[step.timed] then ids[#ids + 1] = step.timed end
  for _, id in ipairs(ids) do
    local q = R.model:Quest(id)
    local left = R.TimeLeft and R.TimeLeft(id)
    local itemLeft, item
    if R.ItemTimeLeft then itemLeft, item = R.ItemTimeLeft(id) end
    if not left and itemLeft then
      ticking = true
      local it = R.model:Item(item)
      lines[#lines + 1] = Wg.Hex(itemLeft <= NA.TIME_LOW and Wg.THEME.bad or Wg.THEME.warn)
        .. string.format(L["%s runs out: %s left"], it and it.name or "?", NA.Clock(itemLeft)) .. "|r"
    elseif left then
      ticking = true
      lines[#lines + 1] = Wg.Hex(left <= NA.TIME_LOW and Wg.THEME.bad or Wg.THEME.warn)
        .. string.format(L["Timed: %s left"], NA.Clock(left)) .. "|r"
    elseif q and q.timeLimit and (step.kind == "pickup" or step.kind == "getitem") then
      lines[#lines + 1] = Wg.Hex(Wg.THEME.bad) .. string.format(L["Timed: %s to finish once you take it."],
        NA.Clock(q.timeLimit)) .. "|r"
    end
  end
  return #lines > 0 and lines or nil, ticking
end

-- The step's notes, kept short: warnings first (timed, escort, elite/group), then the step's tips (what to do, in a
-- few words; flights and the hearthstone first, in yellow). No distances (TomTom shows them) and no reasons (the
-- Route view and map pins have those).
function NA.WhyText(step)
  local parts = {}
  local timed, ticking = NA.TimedLines(step)
  NA.ticking = ticking
  for _, l in ipairs(timed or {}) do parts[#parts + 1] = l end
  local warn = NA.EscortWarning(step)
  if warn then parts[#parts + 1] = warn end
  local pvp = NA.PvpWarning(step)
  if pvp then parts[#parts + 1] = pvp end
  local bank = NA.BankLine(step)
  if bank then parts[#parts + 1] = bank end
  local auction = NA.AuctionLine(step)
  if auction then parts[#parts + 1] = auction end
  local group = NA.GroupWarning(step)
  if group then parts[#parts + 1] = group end
  local zone = NA.ZoneWarning(step)
  if zone then parts[#parts + 1] = zone end
  for _, l in ipairs(NA.OutsideLines(step) or {}) do parts[#parts + 1] = l end
  local Wg = ns.UI.W
  for _, w in ipairs(step and step.travel or {}) do parts[#parts + 1] = Wg.Hex(Wg.THEME.gold) .. w .. "|r" end
  for _, w in ipairs(step and step.tips or {}) do parts[#parts + 1] = w end
  return table.concat(parts, "\n")
end

-- How far along your zone is: "Durotar: 38/52 quests done" (the stamp's tooltip), or nil (zone unknown, nothing to
-- count). Also returns the zone's totals and name, for the stamp.
function NA.ProgressLine()
  local map = R.pos and R.pos.map
  local t = map and R.ZoneProgress(map)
  if not t or t.countable == 0 then return nil end
  local name = R.model:MapName(map)
  return string.format(L["%s: %d/%d quests done"], name, t.done, t.countable), t, name
end

-- The zone's name as a stamp prints it: capitals, without a leading "The", the first word when it is long
-- ("Stonetalon Mountains" -> "STONETALON").
function NA.StampName(name)
  name = tostring(name or ""):gsub("^The ", "")
  if #name > 10 then name = name:match("^(%S+)") or name end
  -- still long ("Stonetalon"): cut it like a stamp's border would, without "..."
  if #name > 10 then name = name:sub(1, 9) .. "." end
  return name:upper()
end

-- The passport stamp: the zone's progress ("38/52", "DUROTAR"), green once every quest there is done; hidden when the
-- zone has nothing to count.
function NA.SetStamp(f, t, name)
  if not f.stamp then return end
  if not t then f.stamp:Hide() return end
  local TH = ns.UI.W.THEME
  local done = t.done >= t.countable
  f.stamp:Set(done and L["DONE"] or (t.done .. "/" .. t.countable), NA.StampName(name), done and TH.good or TH.accent)
  f.stamp:Show()
end

-- The notes as they are shown (the zone's progress moved to the stamp; kept for the countdown's refresh).
function NA.WithProgress(text)
  return text
end

-- An orange warning for a book (books only mode) in a zone far above your level, or nil.
function NA.ZoneWarning(step)
  local h = step and step.highZone
  if not h then return nil end
  local Wg = ns.UI.W
  return Wg.Hex(Wg.THEME.warn) .. string.format(L["%s is a zone for about level %d: the creatures there are far above you."],
    h.name or "?", h.level or 0) .. "|r"
end

-- A red warning for a step with an escort quest, or nil.
function NA.EscortWarning(step)
  local names = NA.EscortNames(step)
  if not names then return nil end
  local Wg = ns.UI.W
  return Wg.Hex(Wg.THEME.bad) .. L["Escort: stay close and keep them alive."] .. "|r"
end

-- Shows "Use item" for an item id, or hides it (nil). Deferred to the end of combat when needed.
function NA.SetUseItem(id)
  local f = NA.frame
  if not f or not f.use then return end
  local use = f.use
  if use.itemId == id and (id ~= nil) == (use:IsShown() and true or false) then return end
  if InCombatLockdown and InCombatLockdown() then
    NA.pendingUse = id or false
    f.useWait:RegisterEvent("PLAYER_REGEN_ENABLED")
    return
  end
  use.itemId = id
  if id then
    use:SetAttribute("item", "item:" .. id)
    local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
    use.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_Note_01")
    use:Show()
  else
    use:SetAttribute("item", nil)
    use:Hide()
  end
end

-- The item to offer under "Use item": the step's quest-starting item, when it is in your bags.
function NA.UsableItem(step)
  -- a work step at an object where the quest's own item is used (the Hissing Serum at Othmar's Head)
  if step and step.kind == "work" and step.cluster then
    for _, t in ipairs(step.cluster.tasks or {}) do
      local u = t.obj and t.obj.useItem
      if u then local n = R.ItemCount(u); if n and n > 0 then return u end end
    end
    -- an item the quest giver handed you, in your bags, that the game says has a "Use:" effect (an item with no use,
    -- like a letter, gets no button), or that this step's items come out of: open it (the Bundle of Reports of The
    -- Warsong Reports; gone from your bags once opened, and the button with it)
    local itemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    for _, t in ipairs(step.cluster.tasks or {}) do
      local q = R.model:Quest(t.quest)
      local u = q and q.sourceItem
      if u and ((itemSpell and itemSpell(u)) or BBQ.Objectives.ComesOutOf(R.model, t.obj, u)) then
        local n = R.ItemCount(u); if n and n > 0 then return u end
      end
    end
    -- an item the quest has you get first, in your bags, that the game says has a "Use:" effect: used here to make
    -- what the step collects (The Sacred Flame: the Etched Phial, filled at the flame)
    for _, t in ipairs(step.cluster.tasks or {}) do
      local q = R.model:Quest(t.quest)
      for _, o in ipairs(q and BBQ.Objectives.For(R.model, q) or {}) do
        if o.source and o.id and itemSpell and itemSpell(o.id) then
          local n = R.ItemCount(o.id); if n and n > 0 then return o.id end
        end
      end
    end
  end
  local id = step and step.starter
  if not id or (step.kind ~= "pickup" and step.kind ~= "getitem") then return nil end
  local n = R.ItemCount(id)
  return n and n > 0 and id or nil
end

-- Height to fit the step text and the notes above the buttons. The texts get an explicit width first, so their
-- wrapped height is known when measured (anchors alone may not be resolved yet).
-- The frame holds the secure Use item button, so in combat the game blocks sizing, showing and hiding it (a re-plan
-- during a fight did that: ADDON_ACTION_BLOCKED). Those wait for the end of combat; the text still updates.
local Wg_Locked = ns.UI.W.Locked
function NA.Defer(f)
  NA.pendingLayout = true
  f.useWait:RegisterEvent("PLAYER_REGEN_ENABLED")
end
-- Shows (sized to fit) or hides the frame as NA.want says, now or after combat.
function NA.Layout(f)
  if Wg_Locked(f) then NA.Defer(f) return end
  if NA.want then NA.Fit(f); f:Show() else f:Hide() end
end

NA.MAX_H = 480
-- Width: wide enough for the longest line (a target with its count: "Buy Essence of Agony from Ezekiel Graves 0/1"),
-- from MIN_W up to MAX_W; longer lines wrap. The size grip scales the frame, so this is measured unscaled.
NA.MIN_W, NA.MAX_W = 360, 560
local INNER = PAD + 2 + 16 + 6 + PAD + NA.STAMP_ROOM
function NA.WantWidth(f)
  local m = NA.measure
  if not m then
    m = f:CreateFontString(nil, "OVERLAY"); m:Hide(); m:SetWordWrap(false); NA.measure = m
  end
  local want = NA.MIN_W
  for _, fs in ipairs({ f.text, f.why }) do
    local fo = fs.GetFontObject and fs:GetFontObject()
    fo = fo or rawget(_G, "GameFontHighlight") -- a font string measures only with a font set
    if fo then m:SetFontObject(fo) end
    -- the journal fonts are set on the string itself (W.Font): measure with those
    local path, size, flags
    if fs.GetFont then path, size, flags = fs:GetFont() end
    if type(path) == "string" and size and m.SetFont then m:SetFont(path, size, flags or "") end
    for line in tostring(fs:GetText() or ""):gmatch("[^\n]+") do
      m:SetText(line)
      local lw = (m.GetUnboundedStringWidth and m:GetUnboundedStringWidth()) or m:GetStringWidth() or 0
      if lw + INNER + 4 > want then want = lw + INNER + 4 end
    end
  end
  return math.min(NA.MAX_W, math.ceil(want))
end
function NA.Fit(f)
  if Wg_Locked(f) then NA.Defer(f) return end
  f:SetWidth(NA.WantWidth(f))
  local w = (f:GetWidth() or 320) - INNER
  f.text:SetWidth(w); f.why:SetWidth(w)
  local h = HEAD_H + PAD + f.text:GetStringHeight() + 13 + f.why:GetStringHeight() + PAD + 34
  f:SetHeight(math.max(HEAD_H + NA.STAMP + 40, math.min(NA.MAX_H, math.ceil(h))))
end

-- The quests of the dungeon you are in, for the next-step frame: name (quest yellow, done ones green), then the log's
-- objectives (done ones green) or what to do.
function NA.InsideText(items)
  local Wg = ns.UI.W
  local gold, good, muted = Wg.Hex(Wg.THEME.gold), Wg.Hex(Wg.THEME.good), Wg.Hex(Wg.THEME.muted)
  local out = {}
  for _, it in ipairs(items) do
    if it.done and it.find then
      out[#out + 1] = gold .. it.name .. "|r " .. muted .. string.format(L["- find %s in here and turn it in"], it.find) .. "|r"
    elseif it.done then
      out[#out + 1] = good .. it.name .. "|r " .. muted .. (it.who
        and string.format(L["- done: turn in to %s in %s"], it.who, R.model:MapName(it.map) or "?")
        or L["- done: turn it in here"]) .. "|r"
    elseif it.pickup then
      out[#out + 1] = gold .. it.name .. "|r " .. muted .. L["- pick it up in here"] .. "|r"
    elseif it.starter then
      -- a quest that starts from an item found in here: where it is, then use it
      local st = it.starter
      out[#out + 1] = gold .. it.name .. "|r"
      if st.have then
        out[#out + 1] = "   " .. good .. string.format(L["Use %s to start it."], st.name) .. "|r"
      elseif st.kind == "object" and st.from[1] == st.name then
        -- the item lies in the world under its own name (the Crest of Lordaeron)
        out[#out + 1] = "   " .. string.format(L["Starts from %s: find it in here and click it."], st.name)
      elseif #st.from > 0 then
        local from = table.concat(st.from, ", ", 1, math.min(#st.from, 2)) .. (#st.from > 2 and ", ..." or "")
        out[#out + 1] = "   " .. string.format(st.kind == "object" and L["Starts from %s: loot it from %s."]
          or L["Starts from %s: dropped by %s."], st.name, from)
      else
        out[#out + 1] = "   " .. string.format(L["Starts from %s, found in here."], st.name)
      end
    else
      out[#out + 1] = gold .. it.name .. "|r"
      for _, o in ipairs(it.objectives) do
        out[#out + 1] = "   " .. (o.finished and good or "") .. o.text .. (o.finished and "|r" or "")
      end
      if #it.objectives == 0 then
        out[#out + 1] = "   " .. muted .. (it.inside and L["turn it in in here"] or L["see the quest log"]) .. "|r"
      end
      -- a quest of several places: the rest is done elsewhere
      if it.elsewhere and #it.elsewhere > 0 then
        out[#out + 1] = "   " .. muted .. L["Elsewhere: "] .. table.concat(it.elsewhere, ", ") .. "|r"
      end
    end
  end
  return table.concat(out, "\n")
end

-- Link in chat ------------------------------------------------------------------------------------------------------

NA.LINK_ICON = "Interface\\AddOns\\BBQuest\\Media\\chat"
NA.LINK_MAX = 3 -- quest links per message (a chat line holds 255 characters)

-- A quest's chat link: the game's own when the quest is in your log, else built from the data (id, level, name).
function NA.QuestLink(id)
  if GetNumQuestLogEntries and GetQuestLogTitle and GetQuestLink then
    for i = 1, GetNumQuestLogEntries() or 0 do
      local _, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
      if not isHeader and questID == id then
        local ok, link = pcall(GetQuestLink, i)
        if ok and type(link) == "string" and link ~= "" then return link end
      end
    end
  end
  local q = R.model and R.model:Quest(id)
  if not (q and q.name) then return nil end
  local level = q.level and q.level > 0 and q.level or (q.reqLevel or 0)
  return string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", id, level, q.name)
end

-- Puts the links of the quests into the chat box (opening it when it is closed), for you to add a question and send.
-- Nothing is sent by the guide.
function NA.LinkInChat(ids)
  local links = {}
  for _, id in ipairs(ids or {}) do
    if #links >= NA.LINK_MAX then break end
    local link = NA.QuestLink(id)
    if link then links[#links + 1] = link end
  end
  if #links == 0 then return false end
  local text = table.concat(links, " ") .. " "
  if ChatEdit_InsertLink and ChatEdit_InsertLink(text) then return true end
  if ChatFrame_OpenChat then ChatFrame_OpenChat(text) return true end
  return false
end

function NA.Refresh(route)
  local s = Store.Settings()
  if not s.nextAction or not Store.account then
    NA.want = false
    if NA.frame then NA.Layout(NA.frame) end
    return
  end
  local f = NA.Create()
  local step = route and route.steps[1]
  local Wg = ns.UI.W
  local muted = Wg.Hex(Wg.THEME.muted)
  local prevKey = NA.cur.step and NA.cur.step.key
  NA.cur = { step = step }
  NA.ticking = false
  f.skip:SetText(L["Ignore"])
  f.map:SetText(L["Map"]); f.map:SetWidth(64)
  local icon = Wg.STEP_ICON.none
  local inside = R.model and R.Inside()
  local run = R.model and R.RunFocus()
  local first = run and R.RunFirst()
  if not R.model then
    f.head:SetText("BB's Tour Guide"); f.text:SetText(R.dataError or L["Quest data not loaded."]); f.why:SetText("")
  elseif inside then
    -- inside a dungeon: its quests from the log (nothing inside a dungeon has a place in the data)
    NA.cur.run, NA.cur.step, step = run, nil, nil
    icon = Wg.STEP_ICON.work
    if run then f.skip:SetText(L["Stop run"]) end
    f.head:SetText("BB's Tour Guide  " .. muted .. L["inside the dungeon"] .. "|r")
    f.text:SetText(string.format(L["In %s"], inside.dungeon[1]))
    f.why:SetText(NA.InsideText(inside.items))
    local ids = {}
    for _, it in ipairs(inside.items) do
      ids[#ids + 1] = it.id
      -- a quest-starting item from in here in your bags: the Use item button starts the quest
      if it.starter and it.starter.have and not NA.cur.insideUse then NA.cur.insideUse = it.starter.id end
    end
    NA.cur.linkIds = ids
  elseif run and (not step or first) then
    -- a dungeon run with nothing left outside the dungeon, or quests in the log to finish in there first
    NA.cur.run, NA.cur.step, step = run, nil, nil
    icon = Wg.STEP_ICON.zone
    f.skip:SetText(L["Stop run"])
    f.head:SetText("BB's Tour Guide  " .. muted .. L["dungeon run"] .. "|r")
    f.text:SetText(string.format(L["Run %s"], run.dungeon[1]))
    if first then
      local items = R.RunFirstItems(first)
      f.why:SetText(L["Finish these inside first:"] .. "\n" .. NA.InsideText(items))
      NA.cur.linkIds = first
      for _, it in ipairs(items) do
        if it.starter and it.starter.have and not NA.cur.insideUse then NA.cur.insideUse = it.starter.id end
      end
    else
      -- nothing in the log yet: what you get in there (An Ancient Grudge, picked up inside the Hall of Thanes)
      local items = R.RunFirstItems({})
      local text = string.format(L["%d quests to do inside."], #run.own)
      f.why:SetText(#items > 0 and (text .. "\n" .. NA.InsideText(items)) or text)
    end
  elseif R.leftovers and R.leftovers[1] then
    -- a quest item no quest of yours needs any more: throw it away (marked in your bags), or keep it
    local e = R.leftovers[1]
    NA.cur.junk, NA.cur.step, step = e, nil, nil
    icon = Wg.STEP_ICON.discard
    f.skip:SetText(L["Keep"])
    f.map:SetText(L["Throw Away"]); f.map:SetWidth(84)
    f.head:SetText("BB's Tour Guide  " .. muted .. L["bag space"] .. "|r")
    f.text:SetText(string.format(L["Throw away %s (%d)"], e.name, e.count))
    local lines = { string.format(L["No quest of yours needs it: %s."], R.LeftoverReason(e)),
      Wg.Hex(Wg.THEME.muted) .. L["Marked in your bags with a red X."] .. "|r" }
    if #R.leftovers > 1 then
      lines[#lines + 1] = Wg.Hex(Wg.THEME.muted) .. string.format(L["%d more leftover quest items (/bbq junk)."], #R.leftovers - 1) .. "|r"
    end
    f.why:SetText(table.concat(lines, "\n"))
    NA.cur.linkIds = e.quests
  elseif R.model and R.Abandons()[1] then
    -- Leveling (beta): a quest far below you with nothing done yet: abandon it (the game asks first), or keep it
    local list = R.Abandons()
    local e = list[1]
    NA.cur.abandon, NA.cur.step, step = e, nil, nil
    icon = Wg.STEP_ICON.discard
    f.skip:SetText(L["Keep"])
    f.map:SetText(L["Abandon"]); f.map:SetWidth(84)
    f.head:SetText("BB's Tour Guide  " .. muted .. L["quest log"] .. "|r")
    f.text:SetText(string.format(L["Abandon %s"], e.name))
    local lines = { string.format(L["Level %d, nothing done yet: %d%% of its experience at your level."],
      e.level, math.floor(e.share * 100 + 0.5)) }
    if #list > 1 then
      lines[#lines + 1] = Wg.Hex(Wg.THEME.muted) .. string.format(L["%d more low quests with nothing done (/bbq abandon)."], #list - 1) .. "|r"
    end
    f.why:SetText(table.concat(lines, "\n"))
    NA.cur.linkIds = { e.id }
  elseif not step and R.ClassFocus() then
    -- a class quest run with nothing placed on the map right now (an objective inside a dungeon, or not in the data)
    local crun = R.ClassFocus()
    NA.cur.classRun = crun
    icon = Wg.STEP_ICON.zone
    f.skip:SetText(L["Stop run"])
    f.head:SetText("BB's Tour Guide  " .. muted .. L["class quest run"] .. "|r")
    local q = R.model:Quest(crun.own[1] or crun.id)
    f.text:SetText(q and q.name or L["Class quest run"])
    f.why:SetText(L["Nothing of it is placed on the map right now: check its quest text. Stop the run to go back to the route."])
    NA.cur.linkIds = crun.own
  elseif not step then
    local waiting = route and route.waitingForRoom or 0
    -- nothing left where the route looks: suggest the next zone (not when the log is just full)
    local full = route and route.logFull
    local zone = waiting == 0 and not full and R.Suggestions()[1] or nil
    if zone then
      NA.cur.zone = zone
      icon = Wg.STEP_ICON.zone
      f.skip:SetText(L["Go there"])
      f.head:SetText("BB's Tour Guide  " .. muted .. L["nothing left here"] .. "|r")
      f.text:SetText(L["Next zone: "] .. zone.name)
      -- what is there, then how to get there in yellow (hearthstone, flight, zeppelin or boat); no distance
      local lines = { zone.why[1] }
      for _, t in ipairs(BBQ.Planner.TravelTips(zone.how)) do lines[#lines + 1] = Wg.Hex(Wg.THEME.gold) .. t .. "|r" end
      f.why:SetText(table.concat(lines, "\n"))
    else
      f.head:SetText("BB's Tour Guide  " .. muted .. (BBQ.Score.PRESET_TEXT[s.preset] or s.preset) .. "|r")
      f.text:SetText(full and L["Your quest log is full, and none of its quests can be routed."]
        or L["No route step in the selected zones and level band."])
      f.why:SetText(full and L["Finish or abandon one to make room. Dungeon quests wait for a dungeon run."]
        or waiting > 0 and string.format(L["%d quests wait for room in your quest log."], waiting)
        or L["No other zone has quests for you right now."])
    end
  else
    icon = Wg.STEP_ICON[step.kind] or icon
    local run = R.RunFocus()
    local crun = not run and R.ClassFocus()
    f.head:SetText(string.format("BB's Tour Guide  %s%s%s%s|r", muted, L[KIND[step.kind]], step.now and "" or (" " .. L["(after earlier steps)"]),
      run and ("  -  " .. run.dungeon[1]) or crun and ("  -  " .. L["class quest run"]) or ""))
    f.text:SetText(NA.StepText(step))
    f.why:SetText(NA.WhyText(step))
    NA.cur.linkIds = step.quests
  end
  local zt, zname
  NA.progress, zt, zname = nil, nil, nil
  if R.model then NA.progress, zt, zname = NA.ProgressLine() end
  NA.SetStamp(f, zt, zname)
  -- the dashed rule only when there are notes under it
  local notes = f.why:GetText()
  f.rule:SetShown(notes ~= nil and notes ~= "")
  f.icon:SetTexture(icon)
  f.link:SetShown(NA.cur.linkIds ~= nil and #NA.cur.linkIds > 0)
  NA.SetUseItem(NA.UsableItem(step) or NA.cur.insideUse)
  NA.want = true
  NA.Layout(f)
  -- the game can settle text wrapping a frame later; measure again then
  if C_Timer and C_Timer.After then C_Timer.After(0, function() NA.Fit(f) end) end
  if step and step.key ~= prevKey then Wg.FadeIn(f, 0.25) end
end

R.OnUpdate(function(route) NA.Refresh(route) end)
