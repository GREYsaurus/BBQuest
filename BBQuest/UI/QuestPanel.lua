-- BB Quest: the quest panel (the content of the main window, UI/Window.lua)
-- SPDX-License-Identifier: GPL-3.0-only
-- left: Route (steps and why), Zones (totals), Missing (the zone's open quests and why each isn't done), Ignored, Settings
-- right: the selected quest with its state, prerequisite chain, where the data came from, and its buttons
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local UI = ns.UI
local R, Store, Summary = BBQ.Runtime, BBQ.Store, BBQ.Summary
local EMPTY = BBQ.Util.EMPTY

local L = ns.L

local Wg = UI.W
local TH = Wg.THEME
local ROW_H, SIDE_W, LIST_X, LIST_W, DETAIL_X, DETAIL_W, TOP = 20, 156, 180, 474, 666, 320, -54
local STATE_COLOR = Wg.STATE
local KIND_LABEL = BBQ.STEP_KIND_TEXT
local PRESETS = BBQ.Score.PRESET_ORDER
local SCOPES = { "zone", "level", "continent", "all" }
local CHOICE_W = 190 -- the dropdown box on a settings row
local SCOPE_TEXT = { zone = "Your zone", level = "Zone by level", continent = "This continent", all = "Everywhere" }

-- The point nearest to you among a quest's givers / turn-ins (a quest may be given in several cities): your map first,
-- then the shortest straight line on your continent, else the first listed.
local function nearest(points)
  local pos = R.pos
  if not pos or not pos.map then return points[1] end
  local best, bd
  for _, p in ipairs(points) do
    local d = p.map == pos.map and (pos.x and BBQ.Geo.Straight(R.model, pos, p) or 0) or BBQ.Geo.Straight(R.model, pos, p)
    if d and p.map == pos.map then d = d - 1e6 end -- same map always wins
    if d and (not bd or d < bd) then best, bd = p, d end
  end
  return best or points[1]
end
BBQ.NearestPoint = nearest

-- For a quest started from an item: where the item drops or lies (empty for other quests and random drops).
local function starterPoints(model, q)
  local item = model:StarterItem(q)
  if not item then return {} end
  local src = BBQ.Objectives.ItemSource(model, item, q.level, true)
  if BBQ.Objectives.RandomDrop(src) then return {} end
  local it = model:Item(item)
  for _, p in ipairs(src.points) do p.who = it and it.name end
  return src.points
end


local function createPanel(frame)
  local panel = CreateFrame("Frame", nil, frame)
  UI.PlacePanel(panel, frame)
  local view, zoneMap, selected = "route", nil, nil

  -- header: zone totals (always with the denominator explained), written on the page with a terracotta margin rule
  local strip = panel:CreateTexture(nil, "BORDER")
  strip:SetPoint("TOPLEFT", LIST_X - 4, -6)
  strip:SetPoint("TOPRIGHT", -12, -6)
  strip:SetHeight(40)
  Wg.Color(strip, TH.bg, 0)
  local stripBar = panel:CreateTexture(nil, "ARTWORK")
  stripBar:SetPoint("TOPLEFT", strip, "TOPLEFT")
  stripBar:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT")
  stripBar:SetWidth(1)
  Wg.Color(stripBar, TH.accent, 0.8)
  local header = Wg.Font(Wg.Text(panel, "GameFontNormal"), "head", 15)
  header:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, -4)
  header:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
  Wg.TextColor(header, TH.text)
  local sub = Wg.Font(Wg.Text(panel, "GameFontHighlightSmall"), "note", 13)
  sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)
  sub:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
  sub:SetWordWrap(false)
  Wg.TextColor(sub, TH.muted)
  -- Settings only: a blurple "Join our Discord" button at the right of the header (UI/Discord.lua)
  local discord = Wg.DiscordButton and Wg.DiscordButton(panel, nil, 150, 26)
  if discord then
    discord:SetPoint("RIGHT", strip, "RIGHT", -8, 0)
    discord:Hide()
  end
  panel.discord = discord
  local function headerRight(gap)
    header:SetPoint("RIGHT", strip, "RIGHT", -10 - gap, 0)
    sub:SetPoint("RIGHT", strip, "RIGHT", -10 - gap, 0)
  end

  -- sidebar: one entry per view (accent bar on the selected one), like Questwarden's settings menu
  local navButtons = {}
  local VIEWS = { { "route", "Route" }, { "zones", "Zones" }, { "missing", "Missing here" }, { "ignored", "Ignored" }, { "books", "Books" }, { "settings", "Settings" }, { "looks", "Looks" } }
  for i, v in ipairs(VIEWS) do
    local b = Wg.NavItem(panel, L[v[2]], SIDE_W, 28)
    b:SetPoint("TOPLEFT", 12, -6 - (i - 1) * 30)
    b:SetScript("OnClick", function()
      view = v[1]
      panel:Refresh()
    end)
    navButtons[v[1]] = b
  end
  local refresh = UI.makeButton(panel, L["Refresh"], SIDE_W, 24)
  refresh:SetPoint("TOPLEFT", 12, -6 - #VIEWS * 30 - 12)
  refresh:SetScript("OnClick", function() R.Refresh() end)
  local legend = Wg.Text(panel, "GameFontHighlightSmall")
  legend:SetPoint("BOTTOMLEFT", 14, 14)
  legend:SetWidth(SIDE_W - 4)
  Wg.TextColor(legend, TH.muted)
  legend:SetText(L["Navigation is advisory: positions come from QuestieDB data and may be off on WoW Forever. Travel distances are straight-line estimates."])

  -- list, in an inset box
  local listBox = Wg.Box(panel)
  listBox:SetPoint("TOPLEFT", LIST_X - 4, TOP + 4)
  listBox:SetPoint("BOTTOMLEFT", LIST_X - 4, 10)
  listBox:SetWidth(LIST_W + 8)
  local sf = CreateFrame("ScrollFrame", "BBQuestListScroll", panel, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", LIST_X, TOP)
  sf:SetPoint("BOTTOMLEFT", LIST_X, 14)
  sf:SetWidth(LIST_W - 22)
  Wg.SkinScroll(sf)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(LIST_W - 22, 10)
  sf:SetScrollChild(child)
  if UI.AutoHideScrollBar then UI.AutoHideScrollBar(sf) end
  local rows = {}
  local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, child)
    r:SetSize(LIST_W - 24, ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    local hi = r:CreateTexture(nil, "HIGHLIGHT")
    hi:SetAllPoints()
    Wg.Color(hi, TH.hover, 0.6)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(14, 14)
    r.icon:SetPoint("LEFT", 4, 0)
    r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.left:SetJustifyH("LEFT")
    r.left:SetWordWrap(false)
    if r.left.GetFont then r.baseFont = { r.left:GetFont() } end -- a row used as a heading gets this back
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right:SetPoint("RIGHT", -6, 0)
    r.right:SetWidth(116)
    r.right:SetJustifyH("RIGHT")
    r.right:SetWordWrap(false)
    Wg.TextColor(r.right, TH.muted)
    r.line = Wg.Dashes(r, TH.border)
    r.slider = false -- made for the row that needs one
    r.pill = Wg.Pill(r)
    r.pill:SetPoint("RIGHT", -8, 0)
    r.choice = Wg.Choice(r, CHOICE_W)
    r.choice:SetPoint("RIGHT", -6, 0)
    r.choice:Hide()
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, btn)
      if self.onClick then self.onClick(btn, self.choice) end
    end)
    r:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      for i2, line in ipairs(self.tip) do
        if i2 == 1 then
          GameTooltip:AddLine(line, 1, 0.82, 0, true)
        else
          GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true)
        end
      end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
  end
  local n
  -- opts: { icon = texture, toggle = true/false (an on/off pill instead of the right text), header = true,
  --         choice = text (a dropdown box showing the chosen value; onClick gets the box, to open Wg.Menu under it),
  --         slider = { value, onChange } (percent) }
  local function add(left, right, color, onClick, tip, opts)
    opts = opts or EMPTY
    n = n + 1
    local r = row(n)
    r.left:ClearAllPoints()
    if opts.icon then
      r.icon:SetTexture(opts.icon)
      r.icon:Show()
      r.left:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    else
      r.icon:Hide()
      r.left:SetPoint("LEFT", opts.header and 4 or 8, 0)
    end
    r.left:SetPoint("RIGHT", (opts.choice or opts.slider) and -(CHOICE_W + 12) or -124, 0)
    r.left:SetText(left)
    r.right:SetText((opts.toggle == nil and not opts.choice and not opts.slider) and (right or "") or "")
    local c = color or TH.text
    if opts.header then c = TH.accent end
    r.left:SetFontObject(opts.header and "GameFontNormal" or "GameFontHighlightSmall") -- before the colour: it resets it
    -- a font set on the string (W.Font) outlives SetFontObject: set the row's own font back explicitly
    if opts.header then
      Wg.Font(r.left, "head", 13)
    elseif r.baseFont and r.baseFont[1] and r.left.SetFont then
      r.left:SetFont(r.baseFont[1], r.baseFont[2], r.baseFont[3] or "")
    end
    Wg.TextColor(r.left, c)
    if opts.header then
      r.line:ClearAllPoints()
      r.line:SetPoint("LEFT", r.left, "LEFT", (r.left:GetStringWidth() or 0) + 8, 0)
      r.line:SetPoint("RIGHT", -6, 0)
      r.line:Show()
      r.left:SetPoint("RIGHT", -6, 0)
    else
      r.line:Hide()
    end
    if opts.toggle ~= nil then
      r.pill:Set(opts.toggle)
      r.pill:Show()
    else
      r.pill:Hide()
    end
    if opts.choice then
      r.choice:Set(opts.choice)
      r.choice:Show()
    else
      r.choice:Hide()
    end
    if opts.slider then
      if not r.slider then
        r.slider = Wg.Slider(r, CHOICE_W, function(v)
          if r.onSlide then r.onSlide(v) end
        end)
        r.slider:SetPoint("RIGHT", -50, 0)
      end
      r.onSlide = opts.slider[2]
      r.slider:Set(opts.slider[1])
      r.slider:Show()
    elseif r.slider then
      r.slider:Hide()
    end
    r.onClick, r.tip = onClick, tip
    r:Show()
  end
  -- a section header in the list: accent text with a thin line, after a gap
  local function section(text)
    if n > 0 then add(" ", nil) end
    add(text, nil, nil, nil, nil, { header = true })
  end

  -- detail pane, in an inset box: quest name on top, then the facts, buttons at the bottom
  local detail = Wg.Box(panel)
  detail:SetPoint("TOPLEFT", DETAIL_X, TOP + 4)
  detail:SetPoint("BOTTOMLEFT", DETAIL_X, 10)
  detail:SetWidth(DETAIL_W)
  local dtitle = Wg.Font(Wg.Text(detail, "GameFontNormal"), "head", 14)
  dtitle:SetPoint("TOPLEFT", 10, -10)
  dtitle:SetWidth(DETAIL_W - 20)
  local dline = Wg.Dashes(detail, TH.border)
  dline:SetPoint("TOPLEFT", dtitle, "BOTTOMLEFT", 0, -6)
  dline:SetPoint("RIGHT", detail, "RIGHT", -10, 0)
  local dtext = Wg.Text(detail, "GameFontHighlightSmall")
  dtext:SetPoint("TOPLEFT", dline, "BOTTOMLEFT", 0, -6)
  dtext:SetWidth(DETAIL_W - 20)
  local dbtn = {}
  local function detailButton(i, label, fn)
    local b = UI.makeButton(detail, L[label], (DETAIL_W - 26) / 2, 22)
    b:SetPoint("BOTTOMLEFT", 10 + ((i - 1) % 2) * ((DETAIL_W - 26) / 2 + 6), 10 + math.floor((i - 1) / 2) * 26)
    b:SetScript("OnClick", function()
      if selected then fn(selected) end
    end)
    dbtn[#dbtn + 1] = b
    return b
  end
  local ignoreBtn = detailButton(1, "Ignore", function(id) R.SetIgnored(id, not Store.char.ignored[id]) end)
  detailButton(2, "Show giver on map", function(id)
    local q = R.model and R.model:Quest(id)
    local p = q and (nearest(R.model:StartPoints(q)) or nearest(starterPoints(R.model, q)) or nearest(R.model:EndPoints(q)))
    if p then ns.ShowOnMap({ mapID = p.map, x = p.x, y = p.y, name = q.name .. " - " .. (p.who or "") }) end
  end)
  detailButton(3, "Mark done", function(id) R.SetManual(id, "done") end)
  detailButton(4, "Mark not done", function(id) R.SetManual(id, "notdone") end)
  detailButton(5, "Clear my mark", function(id) R.SetManual(id, nil) end)
  detailButton(6, "Report a problem", function(id) ns.UI.ShowReport(id) end)

  local function showDetail()
    local model, eval = R.model, R.eval
    if not selected or not model or not eval then
      dtitle:SetText(L["Quest details"])
      Wg.TextColor(dtitle, TH.muted)
      dtext:SetText(L["Select a quest to see its state, why, and its prerequisites."])
      for _, b in ipairs(dbtn) do b:Hide() end
      return
    end
    for _, b in ipairs(dbtn) do b:Show() end
    local id = selected
    local q = model:Quest(id)
    local st, info = eval.state[id] or "missing", eval.info[id]
    local lines = {}
    dtitle:SetText(string.format("%s  %s(%d)|r", q and q.name or "?", Wg.Hex(TH.muted), id))
    Wg.TextColor(dtitle, TH.gold)
    if q then
      lines[#lines + 1] = string.format(L["Level %s, requires %s"], tostring(q.level or "?"), tostring(q.reqLevel or "?"))
      local sp = nearest(model:StartPoints(q))
      local ep = nearest(model:EndPoints(q))
      local starter = not sp and model:StarterItem(q)
      if starter then
        local it = model:Item(starter)
        local src = BBQ.Objectives.ItemSource(model, starter, q.level, true)
        local where = BBQ.Objectives.SourceNames(model, src, nearest(src.points))
        local how = {}
        local npcs = {}
        for _, n in ipairs(where.npcs) do npcs[#npcs + 1] = n.name end
        if #where.vendors > 0 then how[#how + 1] = L["sold by "] .. BBQ.Planner.ShortList(where.vendors) end
        if #npcs > 0 then how[#how + 1] = L["drops from "] .. BBQ.Planner.ShortList(npcs) end
        if #where.objects > 0 then how[#how + 1] = L["found in "] .. BBQ.Planner.ShortList(where.objects) end
        if #where.containers > 0 then how[#how + 1] = L["comes out of "] .. BBQ.Planner.ShortList(where.containers) end
        if #src.rewards > 0 then
          local rn = {}
          for _, r in ipairs(src.rewards) do
            local rq = model:Quest(r)
            rn[#rn + 1] = rq and rq.name or ("quest " .. r)
          end
          how[#how + 1] = L["reward of "] .. BBQ.Planner.ShortList(rn)
        end
        if BBQ.Objectives.RandomDrop(src) then how = { L["a random drop from many creatures"] } end
        lines[#lines + 1] = L["Starts from: "] .. (it and it.name or ("item " .. starter))
          .. (#how > 0 and (" (" .. table.concat(how, "; ") .. ")") or (" (" .. L["source not in the data"] .. ")"))
      else
        lines[#lines + 1] = L["Giver: "] .. (sp and string.format("%s, %s (%.1f, %.1f)", sp.who or "?", model:MapName(sp.map), sp.x, sp.y) or L["unknown"])
      end
      lines[#lines + 1] = L["Turn in: "] .. (ep and string.format("%s, %s (%.1f, %.1f)", ep.who or "?", model:MapName(ep.map), ep.x, ep.y) or L["unknown"])
    end
    local c = STATE_COLOR[st] or TH.plain
    lines[#lines + 1] = Wg.Hex(c) .. (BBQ.STATE_TEXT[st] or st) .. "|r"
    lines[#lines + 1] = BBQ.Eligibility.Explain(model, st, info)
    if info and info.kind then lines[#lines + 1] = L["Kind: "] .. (BBQ.KIND_TEXT[info.kind] or info.kind) end
    if info and info.flags then
      local fl = {}
      if info.flags.escort then fl[#fl + 1] = L["escort/event"] end
      if info.flags.timed then fl[#fl + 1] = L["timed"] end
      if info.flags.elite then fl[#fl + 1] = L["elite targets"] end
      if #fl > 0 then lines[#lines + 1] = L["Notes: "] .. table.concat(fl, ", ") end
    end
    if BBQ.Objectives.OutsideDungeon(model, q) then
      lines[#lines + 1] = Wg.Hex(TH.accent) .. string.format(L["A %s quest you can do outside the dungeon: everything it needs is in front of the entrance or elsewhere outside."],
        model.dungeonQuests[id].name) .. "|r"
      if BBQ.Objectives.OutsideElite(model, q, R.Faction()) then
        lines[#lines + 1] = Wg.Hex(TH.warn) .. L["The creatures there are elite: you may need a group."] .. "|r"
      end
    end
    if model:FlagsPvp(q) then
      lines[#lines + 1] = Wg.Hex(TH.bad) .. L["PvP: this quest flags you for PvP."] .. "|r"
    end
    if model:IsEscort(q) then
      lines[#lines + 1] = Wg.Hex(TH.bad) .. L["Escort quest: stay close and keep the NPC alive, or the quest fails. Easier in a group."] .. "|r"
    else
      local hint = R.GroupHint(id)
      if hint then lines[#lines + 1] = BBQ.NextAction.GroupText(hint, q.name) end
    end
    local chain = Summary.Chain(model, eval, id)
    if #chain > 0 then
      lines[#lines + 1] = " "
      lines[#lines + 1] = Wg.Hex(TH.accent) .. L["Prerequisites:"] .. "|r"
      for i = 1, math.min(12, #chain) do
        local e = chain[i]
        local pq = model:Quest(e.id)
        lines[#lines + 1] = string.rep("  ", e.depth + 1) .. (e.kind == "any" and L["one of: "] or "") .. (pq and pq.name or ("quest " .. e.id))
          .. " - " .. (BBQ.STATE_TEXT[e.state] or e.state)
      end
    end
    if q then
      local over = {}
      for field, src in pairs(q.src) do
        if src ~= "upstream" then over[#over + 1] = field .. ": " .. src end
      end
      lines[#lines + 1] = " "
      lines[#lines + 1] = L["Data: installed QuestieDB"] .. (#over > 0 and ("; " .. L["overridden: "] .. table.concat(over, "; ")) or "")
    end
    local fu = model:RequiredBy(id)
    if #fu > 0 then
      local names = {}
      for i = 1, math.min(4, #fu) do
        local f = model:Quest(fu[i])
        names[#names + 1] = f and f.name or fu[i]
      end
      lines[#lines + 1] = L["Leads to: "] .. table.concat(names, ", ") .. (#fu > 4 and " ..." or "")
    end
    dtext:SetText(table.concat(lines, "\n"))
    ignoreBtn:SetText(Store.char.ignored[id] and L["Restore"] or L["Ignore"])
  end

  local function selectQuest(id)
    selected = id
    showDetail()
  end
  BBQ.QuestPanel.Select = selectQuest -- show a quest's details (commands, tests)
  BBQ.QuestPanel.detailText = dtext -- for the tests
  -- switch view (next-step frame, tests)
  BBQ.QuestPanel.SetView = function(v)
    view = v
    panel:Refresh()
  end
  BBQ.QuestPanel.GetView = function() return view end
  -- for the tests
  BBQ.QuestPanel.Rows = function()
    local out = {}
    for i = 1, n or 0 do out[i] = rows[i] end
    return out
  end

  local function fillRoute()
    local route = R.route
    local run = R.RunFocus()
    if run then
      section(L["Dungeon run"])
      add(string.format(L["%s: %d of its quests left"], run.dungeon[1], #run.own), L["click: stop"], TH.text, function() R.StopRun() end,
        { run.dungeon[1], L["The route follows this dungeon's quests and the quests that lead to them, wherever they are."],
          L["Objectives inside the dungeon are not placed on the map: run the dungeon with them in your log."] },
        { icon = Wg.STEP_ICON.zone })
      section(L["Route"])
    end
    local crun = R.ClassFocus()
    if crun then
      local q = R.model:Quest(crun.own[1] or crun.id)
      section(L["Class quest run"])
      add(q and q.name or tostring(crun.id), L["click: stop"], TH.text, function() R.StopClassRun() end,
        { q and q.name or L["Class quest run"], L["The route follows only this class quest, and what it needs first, wherever it is, until it is done; then the next class quest of its chain."],
          L["Stop: /bbq class stop"] },
        { icon = Wg.STEP_ICON.zone })
      section(L["Route"])
    end
    if Store.Settings().booksOnly then
      add(L["Books only mode: the route has only library books."], L["click: Books"], TH.accent, function()
        view = "books"
        panel:Refresh()
      end,
        { L["Books only mode"], L["Switch it off on the Books page to get your quests back."] })
    end
    if not route or #route.steps == 0 then
      add(run and L["Nothing more to pick up or turn in for this run: the rest is inside the dungeon."]
        or route and route.logFull and L["Your quest log is full, and none of its quests can be routed."]
        or L["No route step in the selected zones and level band."], nil, TH.muted, nil, nil, { icon = Wg.STEP_ICON.none })
      if route and (route.waitingForRoom or 0) > 0 then add(string.format(L["%d quests wait for room in your quest log."], route.waitingForRoom)) end
    else
      for i, s in ipairs(route.steps) do
        local tip = { L[KIND_LABEL[s.kind]] .. ": " .. BBQ.Planner.StepText(R.model, s) }
        for _, w in ipairs(s.why or EMPTY) do tip[#tip + 1] = w end
        if not s.now then tip[#tip + 1] = L["After earlier steps of the route"] end
        local color = TH.text
        if not s.now then
          color = TH.muted
        elseif s.kind == "turnin" then
          color = STATE_COLOR.ready
        elseif s.kind == "pickup" or s.kind == "getitem" then
          color = STATE_COLOR.available
        end
        local where = s.loc and s.loc.map and R.model:MapName(s.loc.map) or "?"
        local escort = BBQ.NextAction and BBQ.NextAction.EscortNames(s)
        if escort then table.insert(tip, 2, Wg.Hex(Wg.GAME.bad) .. L["Escort quest: keep the NPC alive, or the quest fails."] .. "|r") end
        local pvp = BBQ.NextAction and BBQ.NextAction.PvpWarning(s)
        if pvp then table.insert(tip, 2, pvp) end
        local timed = BBQ.NextAction and BBQ.NextAction.TimedLines(s)
        for _, l in ipairs(timed or EMPTY) do table.insert(tip, 2, l) end
        local group = BBQ.NextAction and BBQ.NextAction.GroupWarning(s)
        if group then table.insert(tip, 2, group) end
        local zone = BBQ.NextAction and BBQ.NextAction.ZoneWarning(s)
        if zone then table.insert(tip, 2, zone) end
        add(string.format("%d. %s%s%s%s%s%s", i, BBQ.Planner.StepText(R.model, s),
            s.together and (" " .. Wg.Hex(TH.good) .. L["(together)"] .. "|r") or "",
            escort and (" " .. Wg.Hex(TH.bad) .. L["(escort)"] .. "|r") or "",
            pvp and (" " .. Wg.Hex(TH.bad) .. L["(PvP)"] .. "|r") or "",
            group and (" " .. Wg.Hex(TH.warn) .. L["(group)"] .. "|r") or "",
            timed and (" " .. Wg.Hex(TH.bad) .. L["(timed)"] .. "|r") or ""), where, color,
          function(btn)
            if btn == "RightButton" and s.loc and s.loc.x then
              ns.ShowOnMap({ mapID = s.loc.map, x = s.loc.x, y = s.loc.y, name = BBQ.Planner.StepText(R.model, s) })
            else
              selectQuest(s.quests[1])
            end
          end, tip, { icon = Wg.STEP_ICON[s.kind] })
      end
    end
    local notes = route and BBQ.Util.SortedKeys(route.notes) or EMPTY
    if #notes > 0 then
      section(L["Quests the route cannot place"])
      for _, id in ipairs(notes) do
        local q = R.model:Quest(id)
        add(q and q.name or ("quest " .. id), route.notes[id], TH.text, function() selectQuest(id) end, { q and q.name or ("quest " .. id), route.notes[id] })
      end
    end
    if route and route.logAssumed then add(L["Quest log size not reported by the client: 40 assumed."], nil, TH.muted) end
    -- other zones worth going to (Core/Suggest.lua); click: route there until you arrive, right-click: map
    local lz = Store.Settings().scope == "level" and Store.char.levelZone
    if lz and lz.map then
      local rg = BBQ.LevelZones.Range(lz.map)
      section(L["Zone by level"])
      add(R.model:MapName(lz.map) .. (rg and string.format(" (%d-%d)", rg.min, rg.max) or ""),
        lz.next and string.format(L["moving on to %s"], R.model:MapName(lz.next)) or nil, TH.text, nil,
        { L["Zone by level"], L["The route stays in this zone. A popup offers the next zone when you reach its level, or halfway through a zone with a large level range."] },
        { icon = Wg.STEP_ICON.zone })
    end
    local target = Store.char.targetZone
    if target then
      section(L["Heading for"])
      add(R.model:MapName(target), L["click: stop"], TH.text, function() R.SetTargetZone(nil) end,
        { L["The route covers this zone too until you arrive there."] }, { icon = Wg.STEP_ICON.zone })
    end
    local soon, soonTotal = R.Upcoming()
    if #soon > 0 then
      section(L["Coming up"])
      for _, e in ipairs(soon) do
        local tip = { e.name }
        if e.after then
          tip[#tip + 1] = string.format(L["Opens once you turn in %s. Not in the route yet."], BBQ.Upcoming.AfterText(R.model, e))
          if e.opensAt then tip[#tip + 1] = string.format(L["And at level %d."], e.opensAt) end
        else
          tip[#tip + 1] = string.format(L["Opens at level %d. Not in the route yet."], e.opensAt)
        end
        if e.how then tip[#tip + 1] = e.how end
        tip[#tip + 1] = L["Click: details. Right-click: show the giver on the map."]
        add(BBQ.Upcoming.Text(R.model, e), nil, TH.muted, function(btn)
          if btn == "RightButton" and e.point and e.point.x then
            ns.ShowOnMap({ mapID = e.point.map, x = e.point.x, y = e.point.y, name = e.name .. " - " .. (e.point.who or "") })
          else
            selectQuest(e.id)
          end
        end, tip, { icon = Wg.STEP_ICON.pickup })
      end
      if soonTotal > #soon then add(string.format(L["and %d more"], soonTotal - #soon), nil, TH.muted) end
    end
    local dungeons = R.DungeonSuggestions()
    if #dungeons > 0 then
      section(L["Dungeons you will soon outlevel"])
      for _, e in ipairs(dungeons) do
        local tip = { e.name }
        for _, w in ipairs(e.why) do tip[#tip + 1] = w end
        tip[#tip + 1] = L["Click: route its quests and the quests that lead to them, wherever they are."]
        add(e.name .. "  " .. Wg.Hex(TH.muted) .. e.why[1] .. "|r", L["click: route it"], nil, function() R.StartRun(e.name) end, tip,
          { icon = Wg.STEP_ICON.zone })
      end
    end
    local nextUp = R.NextDungeon()
    if #nextUp > 0 then
      section(L["Dungeon coming up next"])
      for _, e in ipairs(nextUp) do
        local when = e.opensIn > 0 and string.format(L["in %d levels"], e.opensIn) or L["you can go now"]
        if e.opensIn == 1 then when = L["in 1 level"] end
        local tip = { e.name, string.format(L["Dungeon level %d-%d."], e.min, e.max),
          string.format(L["%d of its quests are for you, %d of them open now."], e.quests, e.open),
          L["Not in the route yet: it is offered to route a few levels before you outlevel it."] }
        if e.open > 0 then tip[#tip + 1] = L["Click: route its quests and the quests that lead to them, wherever they are."] end
        add(e.name .. "  " .. Wg.Hex(TH.muted) .. string.format(L["level %d-%d, %s"], e.min, e.max, when) .. "|r",
          e.open > 0 and L["click: route it"] or nil, TH.muted, e.open > 0 and function() R.StartRun(e.name) end or nil, tip,
          { icon = Wg.STEP_ICON.zone })
      end
    end
    local zones = R.Suggestions()
    if #zones > 0 then
      section(#route.steps == 0 and L["Nothing left here: zones worth going to next"] or L["Other zones with quests for you"])
      for i, z in ipairs(zones) do
        local tip = { z.name }
        for _, w in ipairs(z.why) do tip[#tip + 1] = w end
        tip[#tip + 1] = L["Click: route there until you arrive. Right-click: show on the map."]
        add(string.format("%d. %s", i, BBQ.Suggest.Text(z)), L["click: go"], nil, function(btn)
          if btn == "RightButton" and z.point then
            ns.ShowOnMap({ mapID = z.point.map, x = z.point.x, y = z.point.y, name = z.name .. " - " .. (z.point.who or "") })
          else
            R.SetTargetZone(z.map)
          end
        end, tip, { icon = Wg.STEP_ICON.zone })
      end
    end
  end

  local function fillZones()
    local zones = Summary.Zones(R.model, R.eval)
    for _, z in ipairs(zones) do
      local t = z.totals
      local right = string.format("%d / %d  %s", t.done, t.countable, t.pct and (t.pct .. "%") or "")
      local tip = { z.name, string.format(L["%d done of %d countable (exclusive branches count once)"], t.done, t.countable),
        string.format(L["%d open, %d excluded by settings, %d completion unknown"], t.open, t.excluded, t.unknown),
        string.format(L["%d not counted: other race/class/faction, closed branches, missing data"], t.notCounted) }
      local color = t.done == t.countable and STATE_COLOR.completed or nil
      local off = R.ZoneIgnored(z.map)
      if off then right, color = L["ignored"], TH.muted end
      tip[#tip + 1] = off and L["Right-click: stop ignoring this zone."]
        or L["Right-click: ignore this zone on this character (quests given only there are not picked up)."]
      add(z.name, right, color, function(btn)
        if btn == "RightButton" then
          R.SetZoneIgnored(z.map, not off)
          panel:Refresh()
          return
        end
        zoneMap = z.map
        view = "missing"
        panel:Refresh()
      end, tip)
    end
  end

  local function fillMissing()
    local map = zoneMap or (R.pos and R.pos.map)
    if not map then
      add(L["Your zone is not known. Pick one in Zones."])
      return
    end
    local ids = Summary.ZoneIds(R.model, map)
    local list = Summary.Missing(R.model, R.eval, ids)
    if #list == 0 then add(L["Nothing missing here."], nil, STATE_COLOR.completed) end
    for _, m in ipairs(list) do
      local label = string.format("[%s] %s%s", tostring(m.level or "?"), m.name, m.group and (" " .. L["(one of a choice)"]) or "")
      add(label, BBQ.STATE_TEXT[m.state], STATE_COLOR[m.state], function() selectQuest(m.id) end, { m.name, m.reason })
    end
  end

  local function fillIgnored()
    local ids = BBQ.Util.SortedKeys(Store.char.ignored)
    if #ids == 0 then add(L["You have not ignored any quest."]) end
    for _, id in ipairs(ids) do
      local q = R.model:Quest(id)
      add((q and q.name or ("quest " .. id)) .. " (" .. id .. ")", L["click: restore"], nil, function() R.SetIgnored(id, false) end)
    end
    -- this character's zone ignore list; the same as /bbq zone restore
    section(L["Zones you ignore"])
    local zones = BBQ.Util.SortedKeys(Store.char.ignoredZones or EMPTY)
    if #zones == 0 then add(L["You do not ignore any zone. Right-click one in Zones to ignore it."]) end
    for _, m in ipairs(zones) do
      local name = R.model:MapName(m) or ("map " .. m)
      add(name, L["click: restore"], nil, function()
        R.SetZoneIgnored(m, false)
        panel:Refresh()
      end,
        { name, L["Quests given only in this zone are not picked up on this character. Quests you have already taken there are still routed."] })
    end
    -- quest items you chose to keep instead of throwing away, with a reset; the same as /bbq junk reset, one at a
    -- time or all
    section(L["Quest items you kept"])
    local kept = BBQ.Util.SortedKeys(Store.char.keepItems or EMPTY)
    if #kept == 0 then add(L["You have not kept any quest item."]) end
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    for _, item in ipairs(kept) do
      local name = info and (info(item)) or nil
      add(name or string.format(L["item %d"], item), L["click: suggest again"], nil, function()
        R.KeepItem(item, false)
        panel:Refresh()
      end, { name or tostring(item), L["The guide asks again whether to throw it away, if no quest of yours needs it."] })
    end
    if #kept > 0 then
      add(L["Suggest every kept item again"], L["click: reset"], TH.accent, function()
        Store.char.keepItems = nil
        R.Schedule("items", "junk")
        panel:Refresh()
      end, { L["Suggest every kept item again"], L["Same as /bbq junk reset."] })
    end
    -- low quests you chose to keep when the Leveling (beta) route asked to abandon them; the same as /bbq abandon
    -- reset, one at a time or all
    section(L["Quests you kept from abandoning"])
    local keptQ = BBQ.Util.SortedKeys(Store.char.keepQuests or EMPTY)
    if #keptQ == 0 then add(L["You have not kept any quest from abandoning."]) end
    for _, id in ipairs(keptQ) do
      local q = R.model:Quest(id)
      add((q and q.name or ("quest " .. id)) .. " (" .. id .. ")", L["click: ask again"], nil, function()
        R.KeepQuest(id, false)
        panel:Refresh()
      end, { q and q.name or tostring(id), L["The Leveling (beta) route asks again whether to abandon it, while it is far below you with nothing done."] })
    end
    if #keptQ > 0 then
      add(L["Ask about every kept quest again"], L["click: reset"], TH.accent, function()
        Store.char.keepQuests = nil
        R.Schedule(nil, "abandon")
        panel:Refresh()
      end, { L["Ask about every kept quest again"], L["Same as /bbq abandon reset."] })
    end
    -- class quest and dungeon run popups answered with No thanks; the same as /bbq class reset and /bbq dungeon
    -- reset, one at a time or all
    section(L["Class quests you said No thanks to"])
    local classes = BBQ.Util.SortedKeys(Store.char.classDeclined or EMPTY)
    if #classes == 0 then add(L["You have not said No thanks to any class quest."]) end
    for _, id in ipairs(classes) do
      local name = R.ClassQuestName(id)
      add(name .. " (" .. id .. ")", L["click: offer again"], nil, function()
        R.UndeclineClass(id)
        panel:Refresh()
      end, { name, L["The class quest popup offers a run for it again when it is open for you."] })
    end
    if #classes > 0 then
      add(L["Offer every declined class quest again"], L["click: reset"], TH.accent, function()
        R.UndeclineClass()
        panel:Refresh()
      end, { L["Offer every declined class quest again"], L["Same as /bbq class reset."] })
    end
    section(L["Dungeon runs you said No thanks to"])
    local dungeons = BBQ.Util.SortedKeys(Store.char.dungeonDeclined or EMPTY)
    if #dungeons == 0 then add(L["You have not said No thanks to any dungeon run."]) end
    for _, name in ipairs(dungeons) do
      add(name, L["click: offer again"], nil, function()
        R.UndeclineDungeon(name)
        panel:Refresh()
      end, { name, L["The dungeon popup offers a run for it again when you are close to outleveling it."] })
    end
    if #dungeons > 0 then
      add(L["Offer every declined dungeon run again"], L["click: reset"], TH.accent, function()
        R.UndeclineDungeon()
        panel:Refresh()
      end, { L["Offer every declined dungeon run again"], L["Same as /bbq dungeon reset."] })
    end
  end

  -- Books: books only mode, when to hand them in, and the books this character can still get
  local function fillBooks()
    local s = Store.Settings()
    section(L["Library books (this character)"])
    add(L["Books only mode"], nil, nil, function()
      R.SetSetting("booksOnly", not s.booksOnly)
      panel:Refresh()
    end,
      { L["Books only mode"], L["The route has nothing but the library books: it goes to the nearest book you can still get, anywhere, and to the librarian once you carry enough of them."],
        L["The faction rules stay: your own faction's librarian, and books in the other faction's towns only once nothing else is left. A book in a zone far above your level gets a warning."] },
      { toggle = s.booksOnly == true })
    local counts = {}
    for i = 10, 15 do counts[#counts + 1] = { value = i, text = string.format(L["%d books"], i) } end
    local at = math.max(10, math.min(15, tonumber(s.booksAt) or 10))
    add(L["Hand them in at"], nil, nil, function(_, box)
      Wg.Menu(box, counts, at, function(v) R.SetSetting("booksAt", v) end)
    end, { L["Hand them in at"], L["In books only mode, the route takes your books to the librarian once you carry this many (bags and bank), when you are in his city, or when there is no book left to get."],
      L["Without books only mode, it takes them there at 5."] }, { choice = string.format(L["%d books"], at) })
    local books = R.Books()
    local held = 0
    for _, b in ipairs(books) do
      if b.held then held = held + 1 end
    end
    section(string.format(L["You carry %d"], held))
    for _, b in ipairs(books) do
      if b.held then add(b.name, b.where, STATE_COLOR.ready, function() selectQuest(b.id) end, { b.name, b.where }) end
    end
    if held == 0 then add(L["No library book in your bags or bank."], nil, TH.muted) end
    section(string.format(L["To find (%d)"], #books - held))
    for _, b in ipairs(books) do
      if not b.held then add(b.name, b.where, STATE_COLOR.available, function() selectQuest(b.id) end, { b.name, b.where }) end
    end
    if #books - held == 0 then add(L["No library book left for you to find."], nil, TH.muted) end
  end

  local function fillSettings()
    local s = Store.Settings()
    section(L["Route (this character)"])
    add(L["Run the setup again"], nil, nil, function()
      if BBQ.Setup then BBQ.Setup.Show() end
    end,
      { L["Setup"], L["Route style, area, quest kinds and travel for this character, one page at a time."] })
    -- route preset and scope: dropdowns
    local presetTip = { strict = L["Lowest levels first, narrow level band."],
      balanced = L["Lower levels first; nearby work within the band wins over long trips."],
      travel = L["Wider level band; distance weighs most."],
      leveling = L["Experience first: skips quests far below you and favours quests worth more experience for the walk. Beta: tuned offline and still changing."] }
    local presets = {}
    for i, v in ipairs(PRESETS) do presets[i] = { value = v, text = L[BBQ.Score.PRESET_TEXT[v]], tip = presetTip[v] } end
    add(L["Route preset"], nil, nil, function(_, box)
      Wg.Menu(box, presets, s.preset, function(v) R.SetSetting("preset", v) end)
    end, { L["Route preset"], L["How the route weighs quest level against travel."] }, { choice = L[BBQ.Score.PRESET_TEXT[s.preset]] })
    local scopeTip = { zone = L["Only the zone you are in."],
      level = L["One zone for your level at a time; a popup offers the next zone when you reach its level."],
      continent = L["Every zone on this continent."],
      all = L["Everywhere; to another continent only by the boats and zeppelins it knows."] }
    local scopes = {}
    for i, v in ipairs(SCOPES) do scopes[i] = { value = v, text = L[SCOPE_TEXT[v]], tip = scopeTip[v] } end
    add(L["Route scope"], nil, nil, function(_, box)
      Wg.Menu(box, scopes, s.scope, function(v) R.SetSetting("scope", v) end)
    end, { L["Route scope"], L["The area the route plans in."] }, { choice = L[SCOPE_TEXT[s.scope] or s.scope] })
    add(string.format(L["Flight paths (%d known)"], R.FlightCount()), nil, nil, function() R.SetSetting("flights", not s.flights) end,
      { L["Flight paths"], L["Counts flights between the flight points this character has discovered when estimating travel."],
        L["Discovered points are read from a flight master's map: open one once to update the list."] },
      { toggle = s.flights and true or false })
    add(L["Flight point reminders"], nil, nil, function() R.SetSetting("flightPoints", s.flightPoints == false) end,
      { L["Flight point reminders"], L["A step to pick up a flight point you have not discovered when the route passes near it."],
        L["Separate from flight paths: with flight paths off the route walks everywhere, and still reminds you to pick them up."] },
      { toggle = s.flightPoints ~= false })
    local hearth, home = R.Hearth()
    home = hearth or home
    add(L["Hearthstone"] .. (home and (": " .. home.name .. (home.approx and (" " .. L["(near its flight point)"]) or "")) or ""),
      nil, nil, function() R.SetSetting("hearth", not s.hearth) end,
      { L["Hearthstone"], L["Suggests hearthing when the stone is ready and your inn is nearer the next step than walking."],
        L["Your inn's place is recorded when you set your home at an innkeeper; until then the flight point of the same name stands in."] },
      { toggle = s.hearth and true or false })
    add(string.format(L["Quests up to %d levels above you"], s.ahead), L["left +1 / right -1"], nil, function(btn)
      R.SetSetting("ahead", math.max(0, math.min(10, s.ahead + (btn == "RightButton" and -1 or 1))))
    end)
    section(L["Display (all characters)"])
    add(L["Next-step frame"], nil, nil, function() R.SetSetting("nextAction", not s.nextAction) end, nil, { toggle = s.nextAction and true or false })
    add(L["World map markers"], nil, nil, function() R.SetSetting("pins", not s.pins) end, nil, { toggle = s.pins and true or false })
    local mm = BBQuestDB.ui.minimap
    add(L["Minimap button"], nil, nil, function()
      ns.UI.SetMinimapButton(mm and mm.hide or false)
      panel:Refresh()
    end, nil,
      { toggle = not (mm and mm.hide) })
    add(L["Sounds"], nil, nil, function()
      R.SetSetting("sounds", not s.sounds)
      panel:Refresh()
    end,
      { L["Sounds"], L["A sound when an objective is finished, a quest is ready to turn in, the next step comes up, or you finish a zone."] },
      { toggle = s.sounds ~= false })
    add(L["Flash the next-step frame"], nil, nil, function()
      R.SetSetting("flash", not s.flash)
      panel:Refresh()
    end,
      { L["Flash the next-step frame"], L["The next-step frame lights up for the same moments: green for progress, gold for a finished zone."] },
      { toggle = s.flash ~= false })
    add(L["Trainer reminder"], nil, nil, function()
      R.SetSetting("trainer", s.trainer == false)
      panel:Refresh()
    end,
      { L["Trainer reminder"], L["At level 4, 8, 12 and so on, a message in the middle of the screen reminds you to visit your class trainer. It fades away on its own and never shows in combat."] },
      { toggle = s.trainer ~= false })
    add(L["Auto accept and turn in"], nil, nil, function()
      R.SetSetting("autoQuest", s.autoQuest ~= true)
      panel:Refresh()
    end,
      { L["Auto accept and turn in"], L["At a quest giver, turns in your quests that are ready there, picks up the quests the guide would do there, and accepts and completes them for you."],
        L["With a choice of rewards it stops and lets you pick. Escort and timed quests, and quests you ignored in the guide, you accept yourself. Hold Shift while talking to the giver to do it by hand."] },
      { toggle = s.autoQuest == true })
    local partners = BBQ.Group and BBQ.Group.Partners() or {}
    add(L["Play together"] .. (#partners > 0 and (": " .. BBQ.Together.Names(partners)) or ""), nil, nil,
      function()
        R.SetSetting("together", s.together == false)
        panel:Refresh()
      end,
      { L["Play together"], L["In a group, the guide shares your quest log (quest ids only) with members who also run BB's Tour Guide, and puts the quests you both have first, so you do them together."],
        #partners > 0 and string.format(L["Sharing with %s now."], BBQ.Together.Names(partners))
          or L["Nobody in your group shares with you right now (not in a group, or they don't run the guide)."] },
      { toggle = s.together ~= false })
    add(L["TomTom waypoint for the next step"] .. (TomTom and "" or (" " .. Wg.Hex(TH.muted) .. L["(TomTom not loaded)"] .. "|r")), nil, nil,
      function() R.SetSetting("tomtom", not s.tomtom) end, nil, { toggle = s.tomtom and true or false })
    section(L["Route these kinds (this character; always counted)"])
    for _, k in ipairs(BBQ.KINDS) do
      add(L[BBQ.KIND_TEXT[k]], nil, nil, function() R.SetInclude(k, not s.include[k]) end, nil, { toggle = s.include[k] and true or false })
    end
    section(L["Quest data"])
    local qmeta = R.model and R.model:Meta()
    local qdb = qmeta and qmeta.questiedb
    add(L["Quest data: installed QuestieDB"] .. (qdb and qdb.version and (" " .. qdb.version) or ""), nil, TH.text, nil,
      { L["Quest data"], L["The installed QuestieDB addon updates with the CurseForge / Wago app, so the guide's quest data does too."],
        L["Maps, boats and timers come with the guide itself."] })
    if R.dataError then add(R.dataError, nil, TH.bad) end
    if R.hiddenSource then
      add(L["Quests not offered in this game: "] .. R.hiddenSource, nil, TH.muted, nil,
        { L["Promotions, removed and duplicate quests that QuestieDB still lists. Taken from the Questie addon when it is installed, else from the guide's own copy of its list."] })
    end
    section(L["Tools"])
    add(L["Import settings from Questwarden"], nil, nil, function() BBQ.Command("import questwarden") end)
    add(L["Check the quest data for problems"], nil, nil, function() BBQ.Command("quests validate") end)
    add(L["Reset this character's marks, ignore list and route"], L["undo: /bbq quests undo"], TH.bad, function() R.ResetChar() end)
    local meta = qmeta
    if meta then
      section(L["About"])
      add(string.format(L["Data: %d quests, generated %s, schema %d"], meta.counts and meta.counts.quests or 0, tostring(meta.generated), meta.schema or 0), nil, TH.muted)
      if R.planMs then
        local t = string.format(L["Last route: %.1f ms"], R.planMs)
        if (R.planFrames or 1) > 1 then t = t .. string.format(L[" (spread over %d frames)"], R.planFrames) end
        add(t, nil, TH.muted)
      end
    end
  end

  -- the guide's looks: color theme and background opacity, the same for all characters
  local function fillLooks()
    local s = Store.Settings()
    section(L["Looks (all characters)"])
    local themeTip = { journal = L["Ink green, cream and terracotta: the guide's own look."],
      dark = L["Neutral charcoal with a soft blue."],
      parchment = L["Brown ink on paper. Its dark text reads best with the background opacity at 50% or more."],
      contrast = L["Black, white and bright colors, easiest to read."] }
    local themes = {}
    for i, v in ipairs(Wg.THEME_ORDER) do themes[i] = { value = v, text = L[Wg.THEME_TEXT[v]], tip = themeTip[v] } end
    add(L["Color theme"], nil, nil, function(_, box)
      Wg.Menu(box, themes, Wg.theme, function(v)
        R.SetSetting("theme", v)
        panel:Refresh()
      end)
    end, { L["Color theme"], L["The colors of all of the guide's windows. Changes at once."] }, { choice = L[Wg.THEME_TEXT[Wg.theme]] })
    add(L["Background opacity"], nil, nil, nil,
      { L["Background opacity"], L["Lower lets the game show through the guide's windows. Text, icons and buttons stay solid."] },
      { slider = { s.opacity, R.DragOpacity } })
    add(L["Back to the normal look"], L["click: reset"], TH.accent, function()
      Store.Set("opacity", 100)
      R.SetSetting("theme", "journal")
      panel:Refresh()
    end)
  end

  function panel:Refresh()
    if not panel:IsShown() then return end
    for key, b in pairs(navButtons) do b:SetSelected(key == view) end
    if discord then
      discord:SetShown(view == "settings")
      headerRight(view == "settings" and 166 or 0)
    end
    n = 0
    if not R.model then
      local ok, why = R.EnsureData()
      if ok then
        R.Schedule(true)
      else
        header:SetText(why or "?")
      end
    end
    if R.model and R.eval then
      local map = (view == "missing" and zoneMap) or (R.pos and R.pos.map)
      if map then
        local t = Summary.Count(R.model, R.eval, Summary.ZoneIds(R.model, map))
        header:SetText(string.format(L["%s: %d of %d done%s"], R.model:MapName(map), t.done, t.countable, t.pct and string.format(" (%.1f%%)", t.pct) or ""))
        sub:SetText(string.format(L["%d open, %d excluded, %d unknown. Not counted: %d (other race/class, closed branches, no data). Quests the data lacks are not known."],
          t.open, t.excluded, t.unknown, t.notCounted))
      else
        header:SetText("BB's Tour Guide")
        sub:SetText(L["Your zone is not known yet."])
      end
      if view == "route" then
        fillRoute()
      elseif view == "zones" then
        fillZones()
      elseif view == "missing" then
        fillMissing()
      elseif view == "ignored" then
        fillIgnored()
      elseif view == "books" then
        fillBooks()
      elseif view == "looks" then
        fillLooks()
      else
        fillSettings()
      end
      if not R.completionKnown then add(L["This client does not report completed quests: completion is unknown unless you mark it."], nil, STATE_COLOR.unknown) end
    elseif R.model then
      header:SetText(L["Working out your quests ..."])
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    child:SetHeight(math.max(10, n * ROW_H))
    showDetail()
  end
  panel:SetScript("OnShow", function()
    if R.eval then
      panel:Refresh()
    else
      R.Schedule(true)
    end
  end)
  R.OnUpdate(function()
    if panel:IsShown() then panel:Refresh() end
  end)
  return panel
end

BBQ.QuestPanel = { Create = createPanel }
