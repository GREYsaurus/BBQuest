-- BB Quest: the quest panel (the content of the main window, UI/Window.lua)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Views (left column): Route (the planned steps, why each), Zones (totals with their denominators), Missing (the
-- selected zone's open quests with the reason each is not done), Ignored (restore), Settings. The right column shows
-- the selected quest: state and reason, prerequisite chain, where its data came from, and the actions (ignore /
-- restore, mark done / not done, clear the mark, show on the map).
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local UI = ns.UI
local R, Store, Summary = BBQ.Runtime, BBQ.Store, BBQ.Summary
local EMPTY = BBQ.Util.EMPTY

local L = ns.L

local ROW_H, LIST_X, LIST_W, DETAIL_X, DETAIL_W = 18, 176, 470, 656, 324
local STATE_COLOR = {
  completed = { 0.45, 0.85, 0.45 }, ready = { 0.4, 1, 0.4 }, inprogress = { 0.95, 0.85, 0.4 }, available = { 1, 0.82, 0.2 },
  blocked_prereq = { 0.85, 0.55, 0.3 }, blocked_level = { 0.65, 0.65, 0.8 }, excluded = { 0.55, 0.55, 0.55 },
  unavailable = { 0.45, 0.45, 0.45 }, ineligible = { 0.4, 0.4, 0.4 }, unknown = { 0.8, 0.5, 0.8 }, missing = { 0.9, 0.3, 0.3 },
}
local KIND_LABEL = { pickup = "Pick up", work = "Work", turnin = "Turn in" }
local PRESETS = { "strict", "balanced", "travel" }
local SCOPES = { "zone", "continent", "all" }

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

local function nextOf(list, v)
  for i, x in ipairs(list) do if x == v then return list[i % #list + 1] end end
  return list[1]
end

local function createPanel(frame)
  local panel = CreateFrame("Frame", nil, frame)
  UI.PlacePanel(panel, frame)
  local view, zoneMap, selected = "route", nil, nil

  -- header line: zone totals (always with the denominator explained)
  local header = ns.NewFS(panel, nil, "OVERLAY", "GameFontNormal")
  header:SetPoint("TOPLEFT", LIST_X, -8); header:SetPoint("RIGHT", panel, "RIGHT", -12, 0); header:SetJustifyH("LEFT")
  local sub = ns.NewFS(panel, nil, "OVERLAY", "GameFontDisableSmall")
  sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3); sub:SetPoint("RIGHT", panel, "RIGHT", -12, 0); sub:SetJustifyH("LEFT")

  -- left column: views
  local navButtons = {}
  local function navButton(key, label, y)
    local b = UI.makeButton(panel, L[label], 156, 24)
    b:SetPoint("TOPLEFT", 8, y)
    b:SetScript("OnClick", function() view = key; panel:Refresh() end)
    navButtons[key] = b
    return b
  end
  navButton("route", "Route", -8)
  navButton("zones", "Zones", -36)
  navButton("missing", "Missing here", -64)
  navButton("ignored", "Ignored", -92)
  navButton("settings", "Settings", -120)
  local refresh = UI.makeButton(panel, L["Refresh"], 156, 24); refresh:SetPoint("TOPLEFT", 8, -164)
  refresh:SetScript("OnClick", function() R.Refresh() end)
  local legend = ns.NewFS(panel, nil, "OVERLAY", "GameFontDisableSmall")
  legend:SetPoint("TOPLEFT", 10, -200); legend:SetWidth(152); legend:SetJustifyH("LEFT")
  legend:SetText(L["Navigation is advisory: positions come from QuestieDB data and may be off on WoW Forever. Travel distances are straight-line estimates."])

  -- list
  local sf = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", LIST_X, -44); sf:SetPoint("BOTTOMLEFT", LIST_X, 8); sf:SetWidth(LIST_W)
  local child = CreateFrame("Frame", nil, sf); child:SetSize(LIST_W, 10); sf:SetScrollChild(child)
  if UI.AutoHideScrollBar then UI.AutoHideScrollBar(sf) end
  local rows = {}
  local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, child)
    r:SetSize(LIST_W - 4, ROW_H); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    local hi = r:CreateTexture(nil, "HIGHLIGHT"); hi:SetAllPoints(); hi:SetColorTexture(0.9, 0.66, 0.22, 0.10)
    r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.left:SetPoint("LEFT", 4, 0); r.left:SetPoint("RIGHT", -120, 0); r.left:SetJustifyH("LEFT"); r.left:SetWordWrap(false)
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); r.right:SetPoint("RIGHT", -4, 0); r.right:SetWidth(116); r.right:SetJustifyH("RIGHT"); r.right:SetWordWrap(false)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, btn) if self.onClick then self.onClick(btn) end end)
    r:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      for i2, line in ipairs(self.tip) do if i2 == 1 then GameTooltip:AddLine(line, 1, 0.82, 0, true) else GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true) end end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
  end
  local n
  local function add(left, right, color, onClick, tip)
    n = n + 1
    local r = row(n)
    r.left:SetText(left); r.right:SetText(right or "")
    local c = color or { 0.9, 0.9, 0.9 }
    r.left:SetTextColor(c[1], c[2], c[3])
    r.onClick, r.tip = onClick, tip
    r:Show()
  end

  -- detail pane
  local detail = CreateFrame("Frame", nil, panel)
  detail:SetPoint("TOPLEFT", DETAIL_X, -44); detail:SetPoint("BOTTOMLEFT", DETAIL_X, 8); detail:SetWidth(DETAIL_W)
  local dtext = ns.NewFS(detail, nil, "OVERLAY", "GameFontHighlightSmall")
  dtext:SetPoint("TOPLEFT", 4, -4); dtext:SetWidth(DETAIL_W - 8); dtext:SetJustifyH("LEFT"); dtext:SetJustifyV("TOP")
  local dbtn = {}
  local function detailButton(i, label, fn)
    local b = UI.makeButton(detail, L[label], 156, 22)
    b:SetPoint("BOTTOMLEFT", ((i - 1) % 2) * 162 + 2, 4 + math.floor((i - 1) / 2) * 26)
    b:SetScript("OnClick", function() if selected then fn(selected) end end)
    dbtn[#dbtn + 1] = b
    return b
  end
  local ignoreBtn = detailButton(1, "Ignore", function(id) R.SetIgnored(id, not Store.char.ignored[id]) end)
  detailButton(2, "Show giver on map", function(id)
    local q = R.model and R.model:Quest(id)
    local p = q and (nearest(R.model:StartPoints(q)) or nearest(R.model:EndPoints(q)))
    if p then ns.ShowOnMap({ mapID = p.map, x = p.x, y = p.y, name = q.name .. " - " .. (p.who or "") }) end
  end)
  detailButton(3, "Mark done", function(id) R.SetManual(id, "done") end)
  detailButton(4, "Mark not done", function(id) R.SetManual(id, "notdone") end)
  detailButton(5, "Clear my mark", function(id) R.SetManual(id, nil) end)

  local function showDetail()
    local model, eval = R.model, R.eval
    if not selected or not model or not eval then
      dtext:SetText(L["Select a quest to see its state, why, and its prerequisites."])
      for _, b in ipairs(dbtn) do b:Hide() end
      return
    end
    for _, b in ipairs(dbtn) do b:Show() end
    local id = selected
    local q = model:Quest(id)
    local st, info = eval.state[id] or "missing", eval.info[id]
    local lines = {}
    lines[#lines + 1] = string.format("|cffffd100%s|r  (%d)", q and q.name or "?", id)
    if q then
      lines[#lines + 1] = string.format(L["Level %s, requires %s"], tostring(q.level or "?"), tostring(q.reqLevel or "?"))
      local sp = nearest(model:StartPoints(q))
      local ep = nearest(model:EndPoints(q))
      lines[#lines + 1] = L["Giver: "] .. (sp and string.format("%s, %s (%.1f, %.1f)", sp.who or "?", model:MapName(sp.map), sp.x, sp.y) or L["unknown"])
      lines[#lines + 1] = L["Turn in: "] .. (ep and string.format("%s, %s (%.1f, %.1f)", ep.who or "?", model:MapName(ep.map), ep.x, ep.y) or L["unknown"])
    end
    local c = STATE_COLOR[st] or { 1, 1, 1 }
    lines[#lines + 1] = string.format("|cff%02x%02x%02x%s|r", c[1] * 255, c[2] * 255, c[3] * 255, BBQ.STATE_TEXT[st] or st)
    lines[#lines + 1] = BBQ.Eligibility.Explain(model, st, info)
    if info and info.kind then lines[#lines + 1] = L["Kind: "] .. (BBQ.KIND_TEXT[info.kind] or info.kind) end
    if info and info.flags then
      local fl = {}
      if info.flags.escort then fl[#fl + 1] = L["escort/event"] end
      if info.flags.timed then fl[#fl + 1] = L["timed"] end
      if info.flags.elite then fl[#fl + 1] = L["elite targets"] end
      if #fl > 0 then lines[#lines + 1] = L["Notes: "] .. table.concat(fl, ", ") end
    end
    local chain = Summary.Chain(model, eval, id)
    if #chain > 0 then
      lines[#lines + 1] = " "
      lines[#lines + 1] = L["Prerequisites:"]
      for i = 1, math.min(12, #chain) do
        local e = chain[i]
        local pq = model:Quest(e.id)
        lines[#lines + 1] = string.rep("  ", e.depth + 1) .. (e.kind == "any" and L["one of: "] or "") .. (pq and pq.name or ("quest " .. e.id))
          .. " - " .. (BBQ.STATE_TEXT[e.state] or e.state)
      end
    end
    if q then
      local over = {}
      for field, src in pairs(q.src) do if src ~= "upstream" then over[#over + 1] = field .. ": " .. src end end
      lines[#lines + 1] = " "
      lines[#lines + 1] = (R.source == "questiedb" and L["Data: installed QuestieDB"] or L["Data: packaged copy (QuestieDB Forever via Questwarden)"]) .. (#over > 0 and ("; " .. L["overridden: "] .. table.concat(over, "; ")) or "")
    end
    local fu = model:RequiredBy(id)
    if #fu > 0 then
      local names = {}
      for i = 1, math.min(4, #fu) do local f = model:Quest(fu[i]); names[#names + 1] = f and f.name or fu[i] end
      lines[#lines + 1] = L["Leads to: "] .. table.concat(names, ", ") .. (#fu > 4 and " ..." or "")
    end
    dtext:SetText(table.concat(lines, "\n"))
    ignoreBtn:SetText(Store.char.ignored[id] and L["Restore"] or L["Ignore"])
  end

  local function selectQuest(id) selected = id; showDetail() end

  local function fillRoute()
    local route = R.route
    if not route or #route.steps == 0 then
      add(L["No route step in the selected zones and level band."], nil, { 0.7, 0.7, 0.7 })
      if route and (route.waitingForRoom or 0) > 0 then add(string.format(L["%d quests wait for room in your quest log."], route.waitingForRoom)) end
    else
      for i, s in ipairs(route.steps) do
        local tip = { BBQ.Planner.StepText(R.model, s) }
        for _, w in ipairs(s.why or EMPTY) do tip[#tip + 1] = w end
        if not s.now then tip[#tip + 1] = L["After earlier steps of the route"] end
        local color = s.now and (s.kind == "turnin" and STATE_COLOR.ready or s.kind == "pickup" and STATE_COLOR.available or { 0.55, 0.85, 1 }) or { 0.65, 0.65, 0.65 }
        local where = s.loc and s.loc.map and R.model:MapName(s.loc.map) or "?"
        add(string.format("%d. [%s] %s", i, L[KIND_LABEL[s.kind]], BBQ.Planner.StepText(R.model, s)), where, color,
          function(btn)
            if btn == "RightButton" and s.loc and s.loc.x then
              ns.ShowOnMap({ mapID = s.loc.map, x = s.loc.x, y = s.loc.y, name = BBQ.Planner.StepText(R.model, s) })
            else selectQuest(s.quests[1]) end
          end, tip)
      end
    end
    local notes = route and BBQ.Util.SortedKeys(route.notes) or EMPTY
    if #notes > 0 then
      add(" ", nil)
      add(L["Quests in your log the route cannot place:"], nil, { 1, 0.82, 0.2 })
      for _, id in ipairs(notes) do
        local q = R.model:Quest(id)
        add("  " .. (q and q.name or ("quest " .. id)), route.notes[id], { 0.8, 0.8, 0.8 }, function() selectQuest(id) end, { route.notes[id] })
      end
    end
    if route and route.logAssumed then add(L["Quest log size not reported by the client: 20 assumed."], nil, { 0.6, 0.6, 0.6 }) end
    -- other zones worth going to (Core/Suggest.lua); click: route there until you arrive, right-click: map
    local target = Store.char.targetZone
    if target then
      add(" ", nil)
      add(L["Heading for: "] .. R.model:MapName(target), L["click: stop"], { 0.55, 0.85, 1 }, function() R.SetTargetZone(nil) end,
        { L["The route covers this zone too until you arrive there."] })
    end
    local zones = R.Suggestions()
    if #zones > 0 then
      add(" ", nil)
      add(#route.steps == 0 and L["Nothing left here. Zones worth going to next:"] or L["Other zones with quests for you:"], nil, { 1, 0.82, 0.2 })
      for i, z in ipairs(zones) do
        local tip = { z.name }
        for _, w in ipairs(z.why) do tip[#tip + 1] = w end
        tip[#tip + 1] = L["Click: route there until you arrive. Right-click: show on the map."]
        add(string.format("  %d. %s", i, BBQ.Suggest.Text(z)), L["click: go"], nil, function(btn)
          if btn == "RightButton" and z.point then
            ns.ShowOnMap({ mapID = z.point.map, x = z.point.x, y = z.point.y, name = z.name .. " - " .. (z.point.who or "") })
          else R.SetTargetZone(z.map) end
        end, tip)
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
      add(z.name, right, color, function() zoneMap = z.map; view = "missing"; panel:Refresh() end, tip)
    end
  end

  local function fillMissing()
    local map = zoneMap or (R.pos and R.pos.map)
    if not map then add(L["Your zone is not known. Pick one in Zones."]) return end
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
  end

  local function onoff(v) return v and L["on"] or L["off"] end
  local function fillSettings()
    local s = Store.Settings()
    add(L["Route preset: "] .. BBQ.Score.PRESET_TEXT[s.preset], L["click: change"], nil, function() R.SetSetting("preset", nextOf(PRESETS, s.preset)) end,
      { L["Strict: lowest levels first, narrow level band."], L["Balanced: lower levels first, nearby work within the band wins over long trips."], L["Travel-efficient: wider band, distance weighs most."] })
    add(L["Route scope: "] .. s.scope, L["click: change"], nil, function() R.SetSetting("scope", nextOf(SCOPES, s.scope)) end,
      { L["zone: your current map; continent: maps of this continent; all: everywhere (cross-continent only by known boats/zeppelins)"] })
    add(string.format(L["Quests up to %d levels above you"], s.ahead), L["left +1 / right -1"], nil, function(btn)
      R.SetSetting("ahead", math.max(0, math.min(10, s.ahead + (btn == "RightButton" and -1 or 1)))) end)
    add(L["Next-step frame: "] .. onoff(s.nextAction), nil, nil, function() R.SetSetting("nextAction", not s.nextAction) end)
    add(L["World map markers: "] .. onoff(s.pins), nil, nil, function() R.SetSetting("pins", not s.pins) end)
    local mm = BBQuestDB.ui.minimap
    add(L["Minimap button: "] .. onoff(not (mm and mm.hide)), nil, nil,
      function() ns.UI.SetMinimapButton(mm and mm.hide or false); panel:Refresh() end)
    add(L["TomTom waypoint for the next step: "] .. onoff(s.tomtom) .. (TomTom and "" or (" " .. L["(TomTom not loaded)"])), nil, nil,
      function() R.SetSetting("tomtom", not s.tomtom) end)
    add(" ", nil)
    add(L["Route these kinds (always counted):"], nil, { 1, 0.82, 0.2 })
    for _, k in ipairs(BBQ.KINDS) do
      add("  " .. L[BBQ.KIND_TEXT[k]] .. ": " .. onoff(s.include[k]), nil, nil, function() R.SetInclude(k, not s.include[k]) end)
    end
    add(" ", nil)
    local SOURCES = { "auto", "questiedb", "packaged" }
    local SOURCE_TEXT = { auto = L["installed QuestieDB, else packaged"], questiedb = L["installed QuestieDB only"], packaged = L["packaged copy only"] }
    add(L["Quest data: "] .. SOURCE_TEXT[s.dataSource or "auto"], L["click: change"], nil,
      function() BBQ.Command("quests source " .. nextOf(SOURCES, s.dataSource or "auto")) end,
      { L["The installed QuestieDB addon updates with the CurseForge / Wago app, so BB Quest's quest data does too."],
        L["Packaged copy: the optional BBQuest_QuestData addon, used when QuestieDB is missing."],
        L["Maps, boats and timers always come from BB Quest itself."] })
    add(L["In use: "] .. (R.source == "questiedb" and L["installed QuestieDB"] or L["packaged copy"]), nil, { 0.6, 0.6, 0.6 },
      nil, R.sourceNote and { R.sourceNote } or nil)
    if R.sourceNote then add("  " .. R.sourceNote, nil, { 0.8, 0.6, 0.4 }) end
    if R.hiddenSource then
      add(L["Quests not offered in this game: "] .. R.hiddenSource, nil, { 0.6, 0.6, 0.6 }, nil,
        { L["Promotions, removed and duplicate quests that QuestieDB still lists. Taken from the Questie addon when it is installed, else from BB Quest's copy of its list."] })
    end
    add(L["Import settings from Questwarden"], nil, nil, function() BBQ.Command("import questwarden") end)
    add(L["Check the quest data for problems"], nil, nil, function() BBQ.Command("quests validate") end)
    add(L["Reset this character's marks, ignore list and route"], L["undo: /bbq quests undo"], { 1, 0.5, 0.4 }, function() R.ResetChar() end)
    local meta = R.model and R.model:Meta()
    if meta then
      add(" ", nil)
      add(string.format(L["Data: %d quests, generated %s, schema %d"], meta.counts and meta.counts.quests or 0, tostring(meta.generated), meta.schema or 0), nil, { 0.6, 0.6, 0.6 })
      if R.planMs then add(string.format(L["Last route: %.1f ms"], R.planMs), nil, { 0.6, 0.6, 0.6 }) end
    end
  end

  function panel:Refresh()
    if not panel:IsShown() then return end
    for key, b in pairs(navButtons) do if b._label then b._label:SetTextColor(key == view and 1 or 0.96, key == view and 1 or 0.78, key == view and 1 or 0.34) end end
    n = 0
    if not R.model then
      local ok, why = R.EnsureData()
      if ok then R.Schedule(true) else header:SetText(why or "?") end
    end
    if R.model and R.eval then
      local map = (view == "missing" and zoneMap) or (R.pos and R.pos.map)
      if map then
        local t = Summary.Count(R.model, R.eval, Summary.ZoneIds(R.model, map))
        header:SetText(string.format(L["%s: %d of %d done%s"], R.model:MapName(map), t.done, t.countable, t.pct and string.format(" (%.1f%%)", t.pct) or ""))
        sub:SetText(string.format(L["%d open, %d excluded, %d unknown. Not counted: %d (other race/class, closed branches, no data). Quests the data lacks are not known."],
          t.open, t.excluded, t.unknown, t.notCounted))
      else
        header:SetText("BB Quest"); sub:SetText("")
      end
      if view == "route" then fillRoute() elseif view == "zones" then fillZones() elseif view == "missing" then fillMissing()
      elseif view == "ignored" then fillIgnored() else fillSettings() end
      if not R.completionKnown then add(L["This client does not report completed quests: completion is unknown unless you mark it."], nil, STATE_COLOR.unknown) end
    elseif R.model then
      header:SetText(L["Working out your quests ..."])
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    child:SetHeight(math.max(10, n * ROW_H))
    showDetail()
  end
  panel:SetScript("OnShow", function() if R.eval then panel:Refresh() else R.Schedule(true) end end)
  R.OnUpdate(function() if panel:IsShown() then panel:Refresh() end end)
  return panel
end

BBQ.QuestPanel = { Create = createPanel }
