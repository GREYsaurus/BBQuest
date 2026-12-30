-- BB Quest: the in-game side (data loading, events, live context, commands)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Everything in Core/ is pure Lua (tested offline). This file connects it to the client:
--   * reads quest records from the installed QuestieDB addon (required, see BBQuest.toc); maps, travel and timers are
--     part of BB Quest itself (Data/);
--   * builds the model (base data + Forever overrides), the travel graph and the context
--     (level, race and class ids, faction, quest log, position);
--   * is event driven: quest events mark the evaluation dirty; position changes only re-plan; both are debounced and
--     coalesced (one evaluation per burst of QUEST_LOG_UPDATE); nothing polls the quest database on a timer;
--   * keeps navigation advisory: it shows where to go; it never moves, targets or fights for the player.
local addonName, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

-- QuestieDB, asked for once by name and contract (QuestieSource.Lib); its LibQuestieDB global only for a QuestieDB
-- from before GetLibQuestieDB. QuestieDB loads first (## Dependencies). Nil when refused: QuestieDB tells the player.
ns.LibQuestieDB, ns.LibQuestieDBWhy, ns.LibQuestieDBChecked = BBQ.QuestieSource.Lib(rawget(_G, "GetLibQuestieDB"),
  function() return rawget(_G, "LibQuestieDB") end, addonName)
local U, Store = BBQ.Util, BBQ.Store
local EMPTY = U.EMPTY

local R = { listeners = {}, dirty = true }
BBQ.Runtime = R

R.DEBOUNCE = 0.4      -- seconds: quest events within this window are one update
R.MOVE_YARDS = 40     -- re-plan after moving this far (or changing map)
R.POS_TICK = 2        -- seconds between position checks (cheap: two API calls)
R.SLICE_MS = 4        -- a re-plan while walking runs at most this long per frame, then continues next frame

local L = ns.L
local msg = ns.Msg

-- Listeners: UI parts register function(route, eval) to hear about a new route.
function R.OnUpdate(fn) R.listeners[#R.listeners + 1] = fn end
local function notify()
  for _, fn in ipairs(R.listeners) do ns.SafeCall("bbq-listener", fn, R.route, R.eval) end
end

-- Data ---------------------------------------------------------------------------------------------------------------

-- Dungeon / raid quest membership (Data/Dungeons.lua): [questID] = { name, raid, min }.
local function dungeonQuests()
  local out = {}
  for _, d in ipairs(ns.DUNGEON_QUESTS or EMPTY) do
    local lv = (ns.DUNGEON_LEVELS or EMPTY)[d[1]]
    -- a quest in two dungeons (A Moon-Kissed Blade: Deadmines, Shadowfang Keep) belongs to the first
    for _, id in ipairs(d[4] or EMPTY) do
      out[id] = out[id] or { name = d[1], raid = d[2] and true or false, min = lv and lv[1] or d[3] }
    end
  end
  return out
end

-- Quests the game does not offer: Questie's own computed list when the Questie addon is loaded and initialised
-- (it follows Questie's updates and content phases), else the snapshot in Data/Hidden.lua. Returns set, source, live
-- (true when the set is Questie's own list).
function R.HiddenQuests()
  local loader = rawget(_G, "QuestieLoader")
  if type(loader) == "table" and loader.ImportModule then
    local ok, qc = pcall(loader.ImportModule, loader, "QuestieCorrections")
    local live = ok and type(qc) == "table" and qc.hiddenQuests
    if type(live) == "table" and next(live) then
      local set = {}
      for id, v in pairs(live) do if v == true then set[id] = true end end -- "HIDE_ON_MAP": real quests, kept
      R.AddInvasionQuests(loader, set)
      return set, "Questie's list", true
    end
  end
  local snap = ns.HIDDEN_QUESTS
  local set = {}
  for _, id in ipairs(snap and snap.ids or EMPTY) do set[id] = true end
  return set, (snap and snap.source) or "Questie's list", false
end

-- Questie fills its list in a startup stage a few seconds after PLAYER_LOGIN (QuestieInit.Stages[1] calls
-- QuestieCorrections.Initialize), after the guide built its model, so the model starts on the snapshot and would
-- keep using it even with Questie installed. While Questie is loaded, this checks again every 2 seconds (for up to a
-- minute) and swaps Questie's list in once it is there. Returns true once the model uses Questie's list.
function R.UpgradeHidden()
  if not R.model then return false end
  if R.model.hiddenLive then return true end
  local hidden, source, live = R.HiddenQuests()
  if not live then return false end
  R.model.hidden, R.model.hiddenSource, R.model.hiddenLive = hidden, source, true
  R.hiddenSource = source
  if R.Schedule then R.Schedule(true, "Questie's quest list") end
  return true
end

function R.WatchHidden()
  if R.hiddenTicker or not (R.model and not R.model.hiddenLive) then return end
  if type(rawget(_G, "QuestieLoader")) ~= "table" or not (C_Timer and C_Timer.NewTicker) then return end
  local tries = 0
  R.hiddenTicker = C_Timer.NewTicker(2, function(t)
    tries = tries + 1
    local ok, done = pcall(R.UpgradeHidden)
    if (ok and done) or tries >= 30 then
      if t and t.Cancel then t:Cancel() end
      R.hiddenTicker = nil
    end
  end, 30)
end

-- The Scourge Invasion quests: Questie keeps them out of its hidden list (QuestieQuestBlacklist.InvasionQuests) and
-- hides them only while ContentPhases.IsInvasionActive is false for the current expansion (true on Era only for
-- Season of Discovery). Their givers stand in the capitals only during the invasion.
function R.AddInvasionQuests(loader, set)
  local ok, bl = pcall(loader.ImportModule, loader, "QuestieQuestBlacklist")
  local inv = ok and type(bl) == "table" and bl.InvasionQuests
  if type(inv) ~= "table" then return end
  local ok2, cp = pcall(loader.ImportModule, loader, "ContentPhases")
  local ok3, ex = pcall(loader.ImportModule, loader, "Expansions")
  local active = ok2 and ok3 and type(cp) == "table" and type(cp.IsInvasionActive) == "table" and type(ex) == "table"
    and cp.IsInvasionActive[ex.Current]
  if active then return end
  for id, v in pairs(inv) do if v == true then set[id] = true end end
end

-- Reads the installed QuestieDB addon and builds the model. Returns true, or false and why.
--   * QuestieDB is required (## Dependencies in BBQuest.toc), so the game does not load BB Quest without it. It can
--     still be unusable (an incompatible contract after an update), which is reported, not worked around.
--   * Maps, travel and timers are BB Quest's own (Data/Maps.lua, Travel.lua, Timers.lua).
function R.EnsureData()
  if R.model then return true end
  R.source, R.dataError = "questiedb", nil
  local lib = ns.LibQuestieDB
  local ok, why = BBQ.QuestieSource.Check(lib, ns.LibQuestieDBChecked)
  if not lib and ns.LibQuestieDBWhy then why = ns.LibQuestieDBWhy end
  if not ok then
    R.dataError = L["BB's Tour Guide needs the QuestieDB addon: "] .. tostring(why)
    return false, R.dataError
  end
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local info = meta and { version = meta("QuestieDB", "Version"), commit = meta("QuestieDB", "X-BUILD-COMMIT") } or {}
  local built, data = pcall(BBQ.QuestieSource.Build, lib, BBQuestQuestData or {}, info)
  if not built then
    R.dataError = L["QuestieDB could not be read: "] .. tostring(data)
    return false, R.dataError
  end
  local layers = { { "forever", BBQ.FOREVER_OVERRIDES or {} } }
  local hidden, hiddenSource, hiddenLive = R.HiddenQuests()
  R.hiddenSource = hiddenSource
  R.model = BBQ.Model.New(data, layers, { dungeonQuests = dungeonQuests(), hidden = hidden, hiddenSource = hiddenSource })
  R.model.hiddenLive = hiddenLive
  R.WatchHidden() -- Questie may still be starting up: switch to its list when it is ready
  -- your faction's quest givers where the data has one per faction (Model.TWIN_NPCS); the planner sets it too
  R.model.faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  -- drop chances from QuestieDB's drop tables (optional: without them no percentages are shown)
  local okDrops, drops = pcall(BBQ.DropRates.FromSupport, lib.Support)
  R.model.dropRates = okDrops and drops or nil
  -- quest experience from QuestieDB's QuestXP table for WoW Forever, for the Leveling (beta) preset (Core/Leveling.lua)
  local okXp, xpMod = pcall(function() return lib.Support and lib.Support.Get and lib.Support.Get("QuestXP") end)
  R.model.xp = okXp and type(xpMod) == "table" and type(xpMod.db) == "table" and xpMod.db or nil
  R.travel = nil
  return true
end

-- Context ------------------------------------------------------------------------------------------------------------

function R.Faction() return UnitFactionGroup and UnitFactionGroup("player") or nil end
-- "A" or "H", the letter the flight and inn data use (Horde when the faction is not known yet)
local function factionLetter(f) return (f or R.Faction()) == "Alliance" and "A" or "H" end

-- A quest that may be too hard alone: the game's suggested group size (2 or more) when the log has shown it, else
-- "elite" when its targets include an elite hostile to you. nil for an ordinary quest.
function R.GroupHint(id)
  local n = Store.char and Store.char.groupSize and Store.char.groupSize[id]
  if n and n > 1 then return n end
  local q = R.model and R.model:Quest(id)
  if q and R.model:IsEliteQuest(q, R.Faction()) then return "elite" end
  return nil
end

-- The flight points to remind you to pick up: (all of them, the ones this character has) while the reminders are on
-- (setting flightPoints, its own switch: flying off still collects them); nil when off. Saves without a value: on.
function R.FlightErrands()
  if Store.Settings().flightPoints == false then return nil end
  local nodes = BBQuestQuestData and BBQuestQuestData.travel and BBQuestQuestData.travel.flights
  if not nodes then return nil end
  return nodes, Store.char and Store.char.flights or {}
end

function R.Travel()
  if not R.travel and R.model then
    local tr = BBQuestQuestData and BBQuestQuestData.travel or EMPTY
    local known = Store.Settings().flights ~= false and Store.char and Store.char.flights or nil
    R.travel = BBQ.Geo.Travel.New(R.model, ns.ZONE_TRANSITIONS, tr.transports, R.Faction(), tr.flights, known)
  end
  return R.travel
end

-- Flight points: the game shows which ones this character has discovered only on a flight master's map, so they are
-- recorded each time that map opens (TAXIMAP_OPENED). Returns how many were new.
function R.ReadFlights()
  if not Store.char then return 0 end
  local known = Store.char.flights
  local added = 0
  local function mark(id) if id and not known[id] then known[id] = true; added = added + 1 end end
  local mapID = GetTaxiMapID and GetTaxiMapID()
  if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and mapID then
    local unreachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable or 2
    for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(mapID) or EMPTY) do
      if n.nodeID and n.state ~= unreachable then mark(n.nodeID) end
    end
  elseif NumTaxiNodes and TaxiNodeName and TaxiNodeGetType then
    -- older API: by name. The client says "Crossroads, The Barrens"; Data/Travel.lua says "Crossroads".
    local letter = factionLetter()
    local nodes = BBQuestQuestData and BBQuestQuestData.travel and BBQuestQuestData.travel.flights or EMPTY
    for i = 1, NumTaxiNodes() do
      local kind = TaxiNodeGetType(i)
      if kind == "CURRENT" or kind == "REACHABLE" then
        local name = (TaxiNodeName(i) or ""):match("^([^,]+)")
        for _, f in ipairs(nodes) do
          if f[2] == name and f[6]:find(letter, 1, true) then mark(f[1]) end
        end
      end
    end
  end
  if added > 0 then
    R.travel = nil
    R.cueStep = true
    R.Schedule(false)
  end
  return added
end

-- Hearthstone: where it takes you and whether it is ready. The inn's position is recorded when you set your home
-- (CONFIRM_BINDER gives the new place's name while you stand at the innkeeper; it counts once GetBindLocation agrees).
-- Without a recorded inn, the flight point of the same name stands in (a town's inn is usually near it; approx.).
R.HEARTHSTONE = 6948

function R.HearthReady()
  if R.ItemCount(R.HEARTHSTONE) == 0 then return false end
  local cd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  if cd and GetTime then
    local start, dur = cd(R.HEARTHSTONE)
    if start and start > 0 and dur and dur > 2 and start + dur > GetTime() then return false end -- on cooldown (not the GCD)
  end
  return true
end

function R.Hearth()
  if Store.Settings().hearth == false or not Store.char then return nil end
  local bind = GetBindLocation and GetBindLocation()
  if not bind or bind == "" then return nil end
  local c = Store.char
  if c.pendingInn and c.pendingInn.name == bind then c.inn, c.pendingInn = c.pendingInn, nil end
  local inn = c.inn
  local at
  if inn and inn.name == bind and inn.map then at = { map = inn.map, x = inn.x, y = inn.y, name = bind }
  else
    local letter = factionLetter()
    for _, f in ipairs(BBQuestQuestData and BBQuestQuestData.travel and BBQuestQuestData.travel.flights or EMPTY) do
      if f[2] == bind and f[6]:find(letter, 1, true) then at = { map = f[3], x = f[4], y = f[5], name = bind, approx = true } break end
    end
  end
  if not at or not R.HearthReady() then return nil, at end
  return at
end

-- Innkeepers of your faction (Data/Inns.lua ids, names and places from QuestieDB): { {id, name, map, x, y} }.
function R.Inns()
  local faction = R.Faction()
  if R.innsCache and R.innsCache.faction == faction then return R.innsCache.list end
  local letter = factionLetter(faction)
  local list = {}
  for _, id in ipairs(ns.INNKEEPERS or EMPTY) do
    local n = R.model and R.model:Npc(id)
    if n and type(n.friendly) == "string" and n.friendly:find(letter, 1, true) then
      for map, pts in pairs(n.spawns or EMPTY) do
        for _, p in ipairs(pts) do list[#list + 1] = { id = id, name = n.name, map = map, x = p[1], y = p[2] } end
      end
    end
  end
  R.innsCache = { faction = faction, list = list }
  return list
end

-- Skips an errand step (a flight point or an inn) on this character: not suggested again.
function R.DeclineErrand(key)
  if not (Store.char and key) then return end
  Store.char.declined = Store.char.declined or {}
  Store.char.declined[key] = true
  R.Schedule(false, "skip")
end

-- Errands that reached step 1 stay first (Planner: ctx.pinned) until they are done or skipped. A pinned errand the
-- planner no longer offers is done (flight point known, inn is home), skipped, or switched off in the settings.
function R.PinErrands(route)
  local old, pins = Store.char.pinnedErrands or EMPTY, {}
  for i, st in ipairs(route.steps) do
    if (st.kind == "flight" or st.kind == "sethearth") and (old[st.key] or (i == 1 and st.now)) then pins[st.key] = true end
  end
  Store.char.pinnedErrands = next(pins) and pins or nil
end

function R.FlightCount()
  local n = 0
  for _ in pairs(Store.char and Store.char.flights or EMPTY) do n = n + 1 end
  return n
end

function R.Position()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  if not map then return nil end
  local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return { map = map } end -- an instance: map known, no coordinates
  local x, y = pos:GetXY()
  if not x or (x == 0 and y == 0) then return { map = map } end
  return { map = map, x = x * 100, y = y * 100 }
end

-- The quest log as Progress:SetLog entries. Three ways in, whichever the client has (R.logApi says which was used):
--   * "classic": GetNumQuestLogEntries / GetQuestLogTitle / GetQuestLogLeaderBoard (by log line);
--   * "modern": C_QuestLog.GetNumQuestLogEntries / C_QuestLog.GetInfo, objectives by quest ID;
--   * quests the listing missed (under a collapsed header, or no listing API at all) are found by quest ID with
--     C_QuestLog.IsOnQuest, for every quest in the data, stopping once the log's quest count is reached.
-- The log itself is never expanded or collapsed (that would change the player's quest log and fire more log events).
local function cq() return C_QuestLog or EMPTY end

-- objectives, completion and failure of a quest in the log, by quest ID (C_QuestLog)
local function entryById(id, title)
  local C = cq()
  local e = { id = id, title = title, objectives = {} }
  local objs = C.GetQuestObjectives and C.GetQuestObjectives(id) or EMPTY
  local all = true
  for _, o in ipairs(objs) do
    e.objectives[#e.objectives + 1] = { text = o.text, type = o.type, finished = o.finished and true or false,
      have = o.numFulfilled, need = o.numRequired }
    if not o.finished then all = false end
  end
  local done
  if C.IsComplete then done = C.IsComplete(id)
  elseif IsQuestComplete then done = IsQuestComplete(id) end
  if done == nil then done = all end
  e.complete = done and true or false
  e.failed = C.IsFailed and C.IsFailed(id) and true or false
  -- a quest without objectives (talk-to, deliver) can be turned in as soon as it is accepted
  if #objs == 0 and not e.failed then e.noObjectives = true; e.complete = true end
  return e
end

function R.ReadLog()
  local out = {}
  local C = cq()
  local numQuests
  local byIndex = {} -- log line -> quest id, for the quest timers
  if GetNumQuestLogEntries and GetQuestLogTitle then
    R.logApi = "classic"
    local n, q = GetNumQuestLogEntries()
    numQuests = q
    for i = 1, n or 0 do
      local title, _, suggestedGroup, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
      if not isHeader and questID and questID > 0 then
        byIndex[i] = questID
        local e = { id = questID, title = title, complete = isComplete == 1 or isComplete == true, failed = isComplete == -1, objectives = {},
          group = tonumber(suggestedGroup) }
        local nObj = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
        for j = 1, nObj do
          local text, typ, finished = GetQuestLogLeaderBoard(j, i)
          e.objectives[#e.objectives + 1] = { text = text, type = typ, finished = finished and true or false }
        end
        if nObj == 0 and not e.failed then e.noObjectives = true; e.complete = true end
        out[#out + 1] = e
      end
    end
  elseif C.GetNumQuestLogEntries and C.GetInfo then
    R.logApi = "modern"
    local n, q = C.GetNumQuestLogEntries()
    numQuests = q
    for i = 1, n or 0 do
      local info = C.GetInfo(i)
      local id = info and info.questID
      if info and not info.isHeader and not info.isHidden and id and id > 0 then
        byIndex[i] = id
        local e = entryById(id, info.title)
        e.group = tonumber(info.suggestedGroup)
        out[#out + 1] = e
      end
    end
  else
    R.logApi = "by quest ID"
  end
  R.ReadHiddenLog(out, numQuests)
  R.ReadTimers(out, byIndex)
  -- the game's suggested group size ("Group 3") of quests in the log, kept per character for when you pick one up again
  local groups = Store.char and Store.char.groupSize
  if Store.char and not groups then groups = {}; Store.char.groupSize = groups end
  for _, e in ipairs(out) do if groups and e.group and e.group > 1 then groups[e.id] = e.group end end
  return out
end

-- Timed quests in the log: R.timers = { [questID] = deadline in GetTime() seconds }. The game's quest timers
-- (GetQuestTimers, one per timed quest, matched to its log line), else C_QuestLog.GetTimeAllowed by quest ID.
function R.ReadTimers(out, byIndex)
  local timers, now = {}, GetTime and GetTime() or 0
  if GetQuestTimers and GetQuestIndexForTimer then
    local left = { GetQuestTimers() }
    for i, secs in ipairs(left) do
      local ok, idx = pcall(GetQuestIndexForTimer, i)
      local id = ok and idx and byIndex[idx]
      if id and tonumber(secs) then timers[id] = now + tonumber(secs) end
    end
  end
  local C = cq()
  if not next(timers) and C.GetTimeAllowed then
    for _, e in ipairs(out) do
      local ok, total, elapsed = pcall(C.GetTimeAllowed, e.id)
      if ok and type(total) == "number" and total > 0 and type(elapsed) == "number" then timers[e.id] = now + total - elapsed end
    end
  end
  R.timers = timers
end

-- Seconds left on a timed quest in the log, or nil.
function R.TimeLeft(id)
  local d = R.timers and R.timers[id]
  if not d then return nil end
  return math.max(0, d - (GetTime and GetTime() or 0))
end

-- Items that run out (the tooltip says "Duration: 30 min": The Demon Seed's Flawed Power Stone) make their quest as
-- urgent as a timed one. R.itemTimers = { [questID] = { item = itemID, deadline = GetTime() seconds } }: the quests
-- in the log (not complete) whose item to get first, item handed over or item to collect is in your bags with a
-- duration. Read from the bag item's tooltip; looked at again only after the bags or the log change.
local UNIT_SECS = { sec = 1, second = 1, seconds = 1, min = 60, mins = 60, minute = 60, minutes = 60,
                    hr = 3600, hrs = 3600, hour = 3600, hours = 3600, day = 86400, days = 86400 }
function R.ParseDuration(text)
  if type(text) ~= "string" then return nil end
  local prefix = (type(ITEM_DURATION_MIN) == "string" and ITEM_DURATION_MIN:match("^(.-)%%d")) or "Duration: "
  if prefix == "" or text:sub(1, #prefix) ~= prefix then
    if text:sub(1, 10) ~= "Duration: " then return nil end
    prefix = "Duration: "
  end
  local secs, any = 0, false
  for n, unit in text:sub(#prefix + 1):gmatch("(%d+)%s*(%a+)") do
    local k = UNIT_SECS[unit:lower()]
    if k then secs = secs + tonumber(n) * k; any = true end
  end
  return any and secs or nil
end

-- The bag slot of an item: bag, slot, or nil.
function R.BagSlot(id)
  local C = C_Container or EMPTY
  local slots = C.GetContainerNumSlots or GetContainerNumSlots
  local itemId = C.GetContainerItemID or GetContainerItemID
  if not (slots and itemId) then return nil end
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, slots(bag) or 0 do
      if itemId(bag, slot) == id then return bag, slot end
    end
  end
  return nil
end

-- The tooltip lines of a bag slot.
function R.BagTooltipLines(bag, slot)
  local out = {}
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local data = C_TooltipInfo.GetBagItem(bag, slot)
    for _, l in ipairs(data and data.lines or EMPTY) do out[#out + 1] = l.leftText end
    return out
  end
  if not CreateFrame then return out end
  local tip = R.scanTip
  if not tip then
    tip = CreateFrame("GameTooltip", "BBQuestScanTooltip", nil, "GameTooltipTemplate")
    R.scanTip = tip
  end
  tip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE")
  tip:ClearLines()
  tip:SetBagItem(bag, slot)
  for i = 1, (tip.NumLines and tip:NumLines() or 0) do
    local fs = _G["BBQuestScanTooltipTextLeft" .. i]
    out[#out + 1] = fs and fs:GetText()
  end
  tip:Hide()
  return out
end

-- Seconds left on an item in your bags that runs out, or nil.
function R.ItemDuration(id)
  local bag, slot = R.BagSlot(id)
  if not bag then return nil end
  for _, text in ipairs(R.BagTooltipLines(bag, slot)) do
    local secs = R.ParseDuration(text)
    if secs then return secs end
  end
  return nil
end

function R.ReadItemTimers()
  local model, progress = R.model, R.Progress and R.Progress()
  local out, old, now = {}, R.itemTimers or {}, GetTime and GetTime() or 0
  if not (model and progress and progress.log) then R.itemTimers = out; return out end
  local checked = {}
  for id, e in pairs(progress.log) do
    local q = not e.complete and model:Quest(id)
    if q then
      local items = {}
      if q.sourceItem then items[#items + 1] = q.sourceItem end
      for _, i in ipairs(q.reqSource or EMPTY) do items[#items + 1] = i end
      for _, i in ipairs(q.objectives and q.objectives.i or EMPTY) do items[#items + 1] = i end
      for _, item in ipairs(items) do
        local n = R.ItemCount(item)
        if n and n > 0 then
          if checked[item] == nil then checked[item] = R.ItemDuration(item) or false end
          local secs = checked[item]
          if secs then
            -- the tooltip rounds to the minute: keep the deadline already known for the same item
            local prev = old[id]
            out[id] = { item = item, deadline = (prev and prev.item == item and prev.deadline) or (now + secs) }
            break
          end
        end
      end
    end
  end
  R.itemTimers = out
  return out
end

-- Seconds left on the item a quest in the log runs on, and that item, or nil.
function R.ItemTimeLeft(id)
  local t = R.itemTimers and R.itemTimers[id]
  if not t then return nil end
  return math.max(0, t.deadline - (GetTime and GetTime() or 0)), t.item
end

-- Quests the listing missed, found by quest ID. With a quest count, only while some are missing; without one (no
-- listing API), every quest in the data is asked, up to the log's capacity.
function R.ReadHiddenLog(out, numQuests)
  local C = cq()
  if not R.model or not C.IsOnQuest then return end
  local missing = numQuests and (numQuests - #out) or (R.LogMax() or 40)
  if missing <= 0 then return end
  local seen = {}
  for _, e in ipairs(out) do seen[e.id] = true end
  for _, id in ipairs(R.model:QuestIds()) do
    if not seen[id] and C.IsOnQuest(id) then
      local q = R.model:Quest(id)
      local e = entryById(id, q and q.name)
      e.byId = true
      out[#out + 1] = e
      missing = missing - 1
      if missing == 0 then return end
    end
  end
end

function R.LogMax()
  if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
    local ok, v = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
    if ok and type(v) == "number" and v > 0 then return v end
  end
  if type(MAX_QUESTLOG_QUESTS) == "number" then return MAX_QUESTLOG_QUESTS end
  return nil
end

local function isFlagged(id)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end
  if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(id) and true or false end
  return nil
end
-- How many of an item are in your bags, with whichever API the client has: C_Item.GetItemCount, GetItemCount, or
-- a scan of the bags (C_Container or the older container calls). nil when none of them exists.
function R.ItemCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  if GetItemCount then return GetItemCount(id) or 0 end
  local C = C_Container or EMPTY
  local slots = C.GetContainerNumSlots or GetContainerNumSlots
  local itemId = C.GetContainerItemID or GetContainerItemID
  if not (slots and itemId) then return nil end
  local info = C.GetContainerItemInfo
  local n = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, slots(bag) or 0 do
      if itemId(bag, slot) == id then
        local count = 1
        if info then local i = info(bag, slot); count = type(i) == "table" and i.stackCount or count end
        n = n + count
      end
    end
  end
  return n
end

-- Every item in your bags (not the bank): { [item id] = count }. Empty when the client has no container API.
function R.BagItems()
  local out = {}
  local C = C_Container or EMPTY
  local slots = C.GetContainerNumSlots or GetContainerNumSlots
  local itemId = C.GetContainerItemID or GetContainerItemID
  if not (slots and itemId) then return out end
  local info = C.GetContainerItemInfo
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, slots(bag) or 0 do
      local id = itemId(bag, slot)
      if id then
        local count = 1
        if info then
          local i = info(bag, slot)
          if type(i) == "table" then count = i.stackCount or 1 elseif type(i) == "number" then count = select(2, info(bag, slot)) or 1 end
        end
        out[id] = (out[id] or 0) + count
      end
    end
  end
  return out
end

-- Is it a quest item (item class 12)? nil while the client does not know the item yet.
function R.IsQuestItem(id)
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not (id and instant) then return nil end
  local itemID, _, _, _, _, classId = instant(id)
  if not itemID then return nil end
  return classId == 12
end

-- Leftover quest items in your bags (BBQ.Leftovers): R.leftovers (list) and R.leftoverSet ({ [item id] = entry }).
-- Off with /bbq junk off. Items you chose to keep: Store.char.keepItems.
function R.ReadLeftovers()
  R.leftovers, R.leftoverSet = {}, {}
  local s = Store.Settings()
  if not (R.model and R.progress and R.eval and Store.char) or s.leftovers == false then return end
  local eval = R.eval
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  R.leftovers = BBQ.Leftovers.Find(R.model, R.progress, R.BagItems(), {
    state = function(id) return eval.state[id], eval.info and eval.info[id] end,
    isQuestItem = R.IsQuestItem,
    keep = Store.char.keepItems,
    name = function(id) return info and (info(id)) or nil end,
  })
  for _, e in ipairs(R.leftovers) do R.leftoverSet[e.item] = e end
end
function R.LeftoverKey()
  local t = {}
  for _, e in ipairs(R.leftovers or EMPTY) do t[#t + 1] = e.item .. "x" .. e.count end
  return table.concat(t, ",")
end
-- Why an item can go: "The Essence of Aku'Mai is done".
function R.LeftoverReason(e)
  local eval = R.eval
  return BBQ.Leftovers.Reason(R.model, e, eval and function(id) return eval.state[id] end)
end
-- Keep an item: the guide stops asking you to throw it away (on this character; /bbq junk reset asks again).
function R.KeepItem(id, on)
  if not (Store.char and id) then return end
  Store.char.keepItems = Store.char.keepItems or {}
  Store.char.keepItems[id] = on ~= false or nil
  R.Schedule("items", "keep item")
end

-- Leveling (beta): quests in your log far below you with nothing done yet, to abandon (BBQ.Leveling.AbandonList). Only
-- with the Leveling preset; not quests of a dungeon or class quest run; not quests you chose to keep
-- (Store.char.keepQuests; /bbq abandon reset asks again). Advisory: the next-step frame asks, the game confirms.
-- Quests a run or the route's focus keeps to (a dungeon or class quest run, the way to the next zone): never asked
-- about.
local function abandonSkip()
  local skip = {}
  for _, f in ipairs({ R.RunFocus(), R.ClassFocus() }) do
    for id in pairs(f.set or EMPTY) do skip[id] = true end
    for _, id in ipairs(f.own or EMPTY) do skip[id] = true end
  end
  -- the set the route keeps to (on the way to the next zone too): its quests are the route's
  for id in pairs(R.routeFocus or EMPTY) do skip[id] = true end
  return skip
end
local function abandonOn()
  local s = Store.Settings()
  return s.preset == "leveling" and s.abandon ~= false and R.model and R.progress and Store.char and true or false
end

function R.Abandons()
  if not abandonOn() then return {} end
  return BBQ.Leveling.AbandonList(R.model, R.progress, UnitLevel and UnitLevel("player") or nil,
    { keep = Store.char.keepQuests, skip = abandonSkip(), dungeon = R.DungeonQuestSet() })
end

-- True when the Leveling (beta) route would ask you to abandon the quest as soon as it is in your log (the same rule
-- as R.Abandons, for a quest not taken yet): auto accept leaves it, as the route's own pick-ups do (LV.Drop).
function R.WouldAbandon(id)
  if not (id and abandonOn()) then return false end
  if Store.char.keepQuests and Store.char.keepQuests[id] then return false end
  if abandonSkip()[id] then return false end
  local level = UnitLevel and UnitLevel("player") or nil
  return level ~= nil and BBQ.Leveling.Drop(R.model, id, level, R.DungeonQuestSet()) and true or false
end
-- Every dungeon and raid quest of Data/Dungeons.lua: { [id] = true } (built once).
function R.DungeonQuestSet()
  return BBQ.Leveling.DungeonSet()
end
function R.KeepQuest(id, on)
  if not (Store.char and id) then return end
  Store.char.keepQuests = Store.char.keepQuests or {}
  Store.char.keepQuests[id] = on ~= false or nil
  R.Schedule(nil, "keep quest")
end
-- The game's own question, then the game abandons the quest (its quest log line found again at Yes).
function R.LogIndex(id)
  if GetNumQuestLogEntries and GetQuestLogTitle then
    for i = 1, (GetNumQuestLogEntries()) or 0 do
      local _, _, _, isHeader, _, _, _, qid = GetQuestLogTitle(i)
      if not isHeader and qid == id then return i end
    end
  end
  local C = C_QuestLog or EMPTY
  if C.GetLogIndexForQuestID then return C.GetLogIndexForQuestID(id) end
  return nil
end
function R.AbandonQuest(id)
  -- the classic log API first, as R.ReadLog reads it; else by quest ID
  local i = GetQuestLogTitle and R.LogIndex(id)
  if i and SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
    SelectQuestLogEntry(i); SetAbandonQuest(); AbandonQuest()
    return true
  end
  local C = C_QuestLog or EMPTY
  if C.SetSelectedQuest and C.SetAbandonQuest and C.AbandonQuest then
    C.SetSelectedQuest(id); C.SetAbandonQuest(); C.AbandonQuest()
    return true
  end
  return false
end
function R.AskAbandon(e)
  if not e then return false end
  local W = ns.UI and ns.UI.W
  if not (W and W.Confirm) then return false end
  if not R.LogIndex(e.id) and not (C_QuestLog and C_QuestLog.SetAbandonQuest) then
    ns.Msg(L["Abandon it in your quest log: its line is under a collapsed header."]) return false
  end
  -- its own window, not the game's StaticPopup (taints the gamepad interface: W.Confirm)
  local id = e.id
  W.Confirm(string.format(L["Abandon %s?"], e.name), function()
    local ok, done = ns.SafeCall("bbq-abandon", R.AbandonQuest, id)
    if ok and not done then ns.Msg(L["Abandon it in your quest log: its line is under a collapsed header."]) end
  end)
  return true
end

-- Whether an item can be sold on the auction house, from the client's own item info: not bound when picked up and no
-- quest item (bind type 0 none, 2 on equip, 3 on use; 1 on pickup and 4 quest cannot be sold; item class 12 is
-- Quest). nil while the client does not have the item yet: it is asked for, and GET_ITEM_INFO_RECEIVED follows.
-- Returns sellable, name.
function R.Sellable(id)
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not (id and info) then return nil end
  local name, _, _, _, _, _, _, _, _, _, _, classId, _, bindType = info(id)
  if not name then
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
  end
  if classId == 12 or bindType == nil then return false, name end
  return (bindType == 0 or bindType == 2 or bindType == 3), name
end

-- How many of an item are in your bank (not your bags): the client's count with the bank minus the one without.
-- 0 or nil when the client cannot tell.
function R.BankCount(id)
  local total
  if C_Item and C_Item.GetItemCount then total = C_Item.GetItemCount(id, true)
  elseif GetItemCount then total = GetItemCount(id, true) end
  if not total then return nil end
  local n = total - (R.ItemCount(id) or 0)
  return n > 0 and n or 0
end

local function inBags(id)
  local n = R.ItemCount(id)
  return n ~= nil and n > 0
end
-- An item you have, in your bags or in your bank: the route does not send you to get it again (e.g. a library book
-- left in the bank); the next-step frame says to take it out (NextAction.BankLine).
local function hasItem(id)
  if inBags(id) then return true end
  local b = R.BankCount(id)
  return b ~= nil and b > 0
end
-- How many of an item you have, bags and bank together (an item to get first that takes more than one: five
-- Samophlange Manual Pages).
local function itemCount(id)
  return (R.ItemCount(id) or 0) + (R.BankCount(id) or 0)
end

-- The items some quests need in your bags to show at all (NEEDS_CARRIED): { [item] = true } and a key that changes
-- when one comes or goes.
function R.Carried()
  local out, key = {}, {}
  for _, c in pairs(BBQ.NEEDS_CARRIED or EMPTY) do
    if out[c.item] == nil then
      out[c.item] = inBags(c.item)
      key[#key + 1] = c.item .. (out[c.item] and "+" or "-")
    end
  end
  table.sort(key)
  return out, table.concat(key, ",")
end

-- The items the last route asked about (quest-starting and found items) and the answers: a bag update re-plans only
-- when one of them came or went (most loot touches none of them).
R.itemsAsked, R.countsAsked = {}, {}
local function itemsChanged()
  for id, had in pairs(R.itemsAsked) do
    if hasItem(id) ~= had then return true end
  end
  for id, n in pairs(R.countsAsked) do
    if itemCount(id) ~= n then return true end
  end
  return false
end

-- A short text of what the planner reads from the quest log, to skip updates that change nothing (QUEST_LOG_UPDATE
-- fires far more often than the log changes).
-- The second text is the part the evaluation reads (which quests, complete or failed): when only an objective's count
-- changed (a quest item looted), no quest's state can change, so the route follows without evaluating every quest
-- again in one frame (that caused a stutter after every quest item picked up).
local function logKey(entries)
  local parts, shape = {}, {}
  for _, e in ipairs(entries) do
    local k = e.id .. (e.complete and "c" or "") .. (e.failed and "f" or "")
    parts[#parts + 1], shape[#shape + 1] = k, k
    for _, o in ipairs(e.objectives or EMPTY) do parts[#parts + 1] = e.id .. ":" .. tostring(o.text) .. (o.finished and "+" or "") end
  end
  table.sort(parts); table.sort(shape)
  return table.concat(parts, "|"), table.concat(shape, "|")
end

function R.Progress()
  if not R.progress then
    local api = ((C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted) and { isFlagged = isFlagged } or nil
    R.progress = BBQ.Progress.New(Store.char, api)
    R.completionKnown = api ~= nil
  end
  return R.progress
end

-- Maps the route may use, for the scope setting, plus the zone the player chose to head for (a suggestion).
-- Arriving in that zone ends the detour: from then on the normal scope covers it.
-- The route's maps (nil: everywhere), and the world events' (see below). pause (optional): see R.EventMaps.
function R.ScopeMaps(pos, pause)
  local s = Store.Settings().scope
  local target = Store.char and Store.char.targetZone
  if target and pos and pos.map == target then Store.char.targetZone, target = nil, nil end
  if s == "all" or not pos or not pos.map then return nil end
  local out
  local lz = s == "level" and R.LevelZone() or nil
  if lz then
    out = { [lz.map] = true }
    -- its quest chains may lead into places nearby (Durotar's into Orgrimmar)
    R.eval.chainMaps = R.eval.chainMaps or {}
    R.eval.chainMaps[lz.map] = R.eval.chainMaps[lz.map] or BBQ.LevelZones.ChainMaps(R.model, R.eval, lz.map)
    for m in pairs(R.eval.chainMaps[lz.map]) do out[m] = true end
  elseif s == "zone" or s == "level" then out = { [pos.map] = true }
  else
    local m = R.model:Map(pos.map)
    if not m or not m.continent then out = { [pos.map] = true }
    else
      out = {}
      for id, mm in pairs(R.model.data.maps) do if mm.continent == m.continent then out[id] = true end end
    end
  end
  if target then out[target] = true end
  -- a running world event's quests you can do (Seasonal / Events on): their maps join the route wherever they are,
  -- so you do them before the event ends (e.g. the Darkmoon Faire). The planner puts them first.
  -- Only for the event's own quests: with the whole of Mulgore in the route's area for the Faire, every quest there
  -- was weighed at each re-plan (a walking re-plan went from about 75 to 270 ms when the Faire started), and a low
  -- one there could set the lowest open level.
  local maps, quests = R.EventMaps(pause)
  local extra = 0
  for map in pairs(maps) do if not out[map] then extra = extra + 1 end end
  R.eventMapCount = extra -- for /bbq perf
  return out, extra > 0 and { maps = maps, quests = quests } or nil
end

-- The maps of the world-event quests the last evaluation routes (available, in your log or ready): where they are
-- picked up and turned in; and those quests ({ [id] = true }). Empty when none (or the seasonal / event settings are off: those quests are then
-- excluded, not available). pause (optional): called at each quest while the list of event quests is first built
-- (every quest in the data: 47 ms offline, 133 ms in one frame in game); kept for the session.
function R.EventMaps(pause)
  local out, quests, ev, model = {}, {}, R.eval, R.model
  if not (ev and model) then return out, quests end
  local ids = model.index.eventIds
  if not ids then
    ids = {}
    for _, id in ipairs(model:QuestIds()) do
      if pause then pause() end
      local kind = model:Special(model:Quest(id))
      if kind == "event" or kind == "seasonal" then ids[#ids + 1] = id end
    end
    model.index.eventIds = ids
  end
  local ignored = Store.char and Store.char.ignored or EMPTY
  for _, id in ipairs(ids) do
    local st = ev.state[id]
    if (st == "available" or st == "inprogress" or st == "ready") and not ignored[id] then
      quests[id] = true
      local q = model:Quest(id)
      -- where it is picked up and turned in (the event's own place); not its objectives, which may drop in many
      -- zones (the Faire's turn-ins): those stay in your usual area
      if st == "available" then for _, p in ipairs(model:StartPoints(q)) do out[p.map] = true end end
      for _, p in ipairs(model:EndPoints(q)) do out[p.map] = true end
    end
  end
  return out, quests
end

-- Next-zone suggestions (Core/Suggest.lua) for the current route: zones outside the route's maps with work waiting,
-- ranked with the route preset. Computed on first use per route (cheap enough, but not needed on every re-plan).
function R.Suggestions()
  local route = R.route
  if not route or not R.eval or not R.model then return {} end
  if Store.Settings().booksOnly then return {} end -- books only mode: no other zones' quests
  if not route.suggestions then
    local exclude = R.scopeMaps or (R.pos and R.pos.map and { [R.pos.map] = true }) or {}
    route.suggestions, route.suggestionTotal = BBQ.Suggest.Zones(R.model, R.eval, {
      pos = R.pos, travel = BBQ.Planner.HearthTravel(R.Travel(), (R.Hearth())), preset = Store.Settings().preset,
      exclude = exclude, level = UnitLevel and UnitLevel("player") or nil,
      hasItem = function(id) local h = hasItem(id); R.itemsAsked[id] = h; return h end })
  end
  return route.suggestions, route.suggestionTotal
end

-- Dungeon runs (Core/DungeonRun.lua) ---------------------------------------------------------------------------------
-- Store.char.dungeonRun: the dungeon whose quests the route is following (its name); Store.char.dungeonDeclined:
-- dungeons this character said "no thanks" to. "Not now" (R.snoozed) lasts until the next level or login.
R.snoozed = {}

local function dungeonsOn() return Store.Settings().include.dungeon == true end

-- The run's quests: { [id] = true }, the dungeon's own open quests, and its Data/Dungeons.lua entry; nil without a run.
function R.RunFocus()
  local name = Store.char and Store.char.dungeonRun
  if not name or not R.eval or not R.model or not dungeonsOn() then return nil end
  local d = BBQ.DungeonRun.Find(ns.DUNGEON_QUESTS, name)
  if not d then return nil end
  R.eval.runFocus = R.eval.runFocus or {}
  local e = R.eval.runFocus[name]
  if not e then
    local set, own = BBQ.DungeonRun.DropDoneParts(R.model, R.Progress(), d[1], BBQ.DungeonRun.Chain(R.model, R.eval, d[4]))
    e = { set = set, own = own, dungeon = d }
    R.eval.runFocus[name] = e
  end
  return e
end

-- During a dungeon run: the dungeon's own quests in your log, not done, that no step of the route works on (the data
-- places nothing inside dungeons, so what is left of them is in there). While there
-- are any, the dungeon comes before turn-ins and work elsewhere: the next-step frame says to run it and the arrow
-- leaves the outside step. Picking up another of the dungeon's quests still comes first (take it along). Returns the
-- ids, or nil.
function R.RunFirst()
  local run = R.RunFocus()
  local route = R.route
  if not (run and route) then return nil end
  local own = {}
  for _, id in ipairs(run.dungeon[4] or EMPTY) do own[id] = true end
  -- the route still gathers the dungeon's quests (a pick-up anywhere in it, or a quest of a chain that leads to one:
  -- Leaders of the Fang's chain from The Forgotten Pools, Serpentbloom in Thunder Bluff): follow it first
  for _, s in ipairs(route.steps) do
    if s.kind == "pickup" or s.kind == "getitem" then return nil end
    for _, id in ipairs(s.quests or EMPTY) do if not own[id] then return nil end end
  end
  local placed = {}
  for _, s in ipairs(route.steps) do
    if s.kind == "work" then for _, id in ipairs(s.quests) do placed[id] = true end end
  end
  local progress, out = R.Progress(), {}
  for _, id in ipairs(run.dungeon[4] or EMPTY) do
    local e = progress:Entry(id)
    -- (a quest of several places whose part in this dungeon is done is not: A Moon-Kissed Blade after the lumber)
    -- A ready quest counts too when it is turned in in there (no turn-in place in the data): Deathstalkers in
    -- Shadowfang has no objectives, so the log calls it ready at once, and it ends at Deathstalker Vincent inside
    -- (without this it was left off the list)
    if e and (not e.complete or BBQ.DungeonRun.TurnedInInside(R.model, id)) and not placed[id]
      and BBQ.DungeonRun.LeftHere(R.model, id, run.dungeon[1], e) then
      out[#out + 1] = id
    end
  end
  return #out > 0 and out or nil
end

-- What "Finish these inside first" lists: the R.RunFirst quests, then the dungeon's quests not in your log that you
-- get in there (one that starts from an item found inside, the Glowing Shard; one given inside), as DungeonRun.Inside
-- items.
function R.RunFirstItems(first)
  local run = R.RunFocus()
  local check = function(id) local h = hasItem(id); R.itemsAsked[id] = h; return h end
  local name = run and run.dungeon[1]
  local items = BBQ.DungeonRun.Inside(R.model, R.eval, R.Progress(), first, check, name)
  local progress, extra = R.Progress(), {}
  for _, id in ipairs(run and run.dungeon[4] or EMPTY) do
    if not progress:Entry(id) then extra[#extra + 1] = id end
  end
  for _, it in ipairs(BBQ.DungeonRun.Inside(R.model, R.eval, progress, extra, check, name)) do items[#items + 1] = it end
  return items
end

-- The run's quests you can also do outside the dungeon (Objectives.OutsideDungeon: Deviate Hides, Serpentbloom), done
-- inside on the run: { [id] = dungeon name } until you have been in the run's dungeon (Store.char.dungeonRunEntered,
-- set here when the game says you are in it); nil after that, so what is left is routed outside.
function R.HoldInside(run)
  local name = run.dungeon[1]
  if IsInInstance and GetInstanceInfo and IsInInstance() then
    local d = BBQ.DungeonRun.Find(ns.DUNGEON_QUESTS, (GetInstanceInfo()))
    if d and d[1] == name then Store.char.dungeonRunEntered = name end
  end
  if Store.char.dungeonRunEntered == name then return nil end
  local out
  for _, id in ipairs(run.dungeon[4] or EMPTY) do
    local q = R.model:Quest(id)
    if q and run.set[id] and BBQ.Objectives.OutsideDungeon(R.model, q) then out = out or {}; out[id] = name end
  end
  return out
end

-- Dungeon quests in your log that wait for their dungeon's run (e.g. Smart Drinks comes up on the Wailing Caverns
-- run; every dungeon quest, every preset): the ones you can do outside
-- (Objectives.OutsideDungeon: Smart Drinks, Deviate Hides, Serpentbloom in the cave in front of Wailing Caverns; the
-- others have no place outside anyway), not ready to turn in, and not part of the run going now:
-- { [id] = dungeon name }, or nil. Only with dungeon quests switched on (without them there is no run to wait for).
function R.HoldForRun(run)
  if not (dungeonsOn() and R.model and R.progress) then return nil end
  local out
  for id, e in pairs(R.progress.log or EMPTY) do
    local d = R.model.dungeonQuests[id]
    local q = d and not d.raid and not e.complete and not (run and run.set[id]) and R.model:Quest(id)
    if q and BBQ.Objectives.OutsideDungeon(R.model, q) then out = out or {}; out[id] = d.name or d[1] or "its dungeon" end
  end
  return out
end

-- Inside a dungeon with quests to do there: { dungeon = its Data/Dungeons.lua entry, items = DungeonRun.Inside(...) },
-- else nil. The dungeon is the instance the game says you are in (GetInstanceInfo), matched by name; run or not.
function R.Inside()
  if not (IsInInstance and GetInstanceInfo and R.model and R.eval) then return nil end
  local inside, kind = IsInInstance()
  if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
  local d = BBQ.DungeonRun.Find(ns.DUNGEON_QUESTS, (GetInstanceInfo()))
  if not d then return nil end
  -- the quest-starting items found in here count as asked: looting one refreshes the frame ("Use ...")
  local items = BBQ.DungeonRun.Inside(R.model, R.eval, R.Progress(), d[4],
    function(id) local h = hasItem(id); R.itemsAsked[id] = h; return h end, d[1])
  if #items == 0 then return nil end
  return { dungeon = d, items = items }
end

-- Dungeons worth a run before this character outlevels them; only when dungeon quests are switched on and no run is
-- going. Cached with the evaluation.
function R.DungeonSuggestions()
  if not R.eval or not R.model or not Store.char or not dungeonsOn() or Store.char.dungeonRun then return {} end
  if not R.eval.dungeonSuggestions then
    R.eval.dungeonSuggestions = BBQ.DungeonRun.Suggestions(R.model, R.eval, {
      level = UnitLevel and UnitLevel("player") or 1, dungeons = ns.DUNGEON_QUESTS,
      levels = ns.DUNGEON_LEVELS, progress = R.Progress(),
      declined = Store.char.dungeonDeclined })
  end
  return R.eval.dungeonSuggestions
end

-- The dungeon coming up next (DungeonRun.Next), after the ones to run before you outlevel them; only when dungeon
-- quests are switched on and no run is going. Cached with the evaluation.
function R.NextDungeon()
  if not R.eval or not R.model or not Store.char or not dungeonsOn() or Store.char.dungeonRun then return {} end
  if not R.eval.nextDungeon then
    R.eval.nextDungeon = BBQ.DungeonRun.Next(R.model, R.eval, {
      level = UnitLevel and UnitLevel("player") or 1, dungeons = ns.DUNGEON_QUESTS,
      levels = ns.DUNGEON_LEVELS, declined = Store.char.dungeonDeclined })
  end
  return R.eval.nextDungeon
end

-- The suggestion to show now (not snoozed at this level), or nil.
function R.DungeonOffer()
  if Store.char and Store.char.classRun or R.ClassOffer() or R.ZoneOffer() then return nil end -- one popup, one run at a time
  local level = UnitLevel and UnitLevel("player") or 1
  for _, e in ipairs(R.DungeonSuggestions()) do
    local z = R.snoozed[e.name]
    if e.offer and (not z or level > z) then return e end
  end
  return nil
end

function R.StartRun(name)
  -- a dungeon whose quests are all done (or none can be done) is done: no run
  local d = BBQ.DungeonRun.Find(ns.DUNGEON_QUESTS, name)
  if d and R.eval and R.model then
    local set = BBQ.DungeonRun.Chain(R.model, R.eval, d[4])
    if not next(set) then
      msg(string.format(L["%s is done: none of its quests is left for you (all turned in, or none this character can do)."], d[1]))
      return
    end
  end
  if Store.char.classRun then R.StopClassRun(true) end
  Store.char.dungeonRun = name
  Store.char.dungeonRunEntered = nil
  Store.char.targetZone = nil
  msg(string.format(L["Dungeon run: %s. The route now follows its quests and the quests that lead to them, wherever they are. Stop: /bbq dungeon stop"], name))
  R.Schedule(false)
end
function R.StopRun(quiet)
  if not Store.char.dungeonRun then return end
  if not quiet then msg(string.format(L["Dungeon run stopped: %s."], Store.char.dungeonRun)) end
  Store.char.dungeonRun, Store.char.dungeonRunEntered = nil, nil
  R.Schedule(false)
end
function R.DeclineDungeon(name)
  Store.char.dungeonDeclined = Store.char.dungeonDeclined or {}
  Store.char.dungeonDeclined[name] = true
  if R.eval then R.eval.dungeonSuggestions, R.eval.nextDungeon = nil, nil end
  R.Schedule(false)
end
-- Offers a declined dungeon run again (name), or every one (nil). /bbq dungeon reset; the Ignored page.
function R.UndeclineDungeon(name)
  if name then
    if Store.char.dungeonDeclined then Store.char.dungeonDeclined[name] = nil end
  else
    Store.char.dungeonDeclined = nil
  end
  if R.eval then R.eval.dungeonSuggestions, R.eval.nextDungeon = nil, nil end
  R.Schedule(false)
end
function R.SnoozeDungeon(name)
  R.snoozed[name] = UnitLevel and UnitLevel("player") or 1
  R.Schedule(false)
end

-- Class quest runs (Core/ClassRun.lua) -------------------------------------------------------------------------------
-- Store.char.classRun: the class quest whose chain the route is following (its id); Store.char.classDeclined: class
-- quests this character said "no thanks" to. "Not now" (R.classSnoozed) lasts until the next level or login. One run
-- at a time: starting a class run stops a dungeon run, and the other way round.
R.classSnoozed = {}

-- The run's quests: { set = { [id] = true }, own = the chain's open class quests, id }; nil without a class run.
function R.ClassFocus()
  local id = Store.char and Store.char.classRun
  if not id or not R.eval or not R.model then return nil end
  R.eval.classFocus = R.eval.classFocus or {}
  local e = R.eval.classFocus[id]
  if not e then
    local set, own = BBQ.ClassRun.Focus(R.model, R.eval, id)
    e = { set = set, own = own, id = id }
    R.eval.classFocus[id] = e
  end
  return e
end

-- The class quests to offer a run for (ClassRun.Offers); none while a run is going. Cached with the evaluation.
function R.ClassOffers()
  if not R.eval or not R.model or not Store.char or Store.char.classRun or Store.char.dungeonRun then return {} end
  if Store.Settings().classRuns == false then return {} end
  if not R.eval.classOffers then
    R.eval.classOffers = BBQ.ClassRun.Offers(R.model, R.eval, { declined = Store.char.classDeclined,
      level = UnitLevel and UnitLevel("player") or 1 })
  end
  return R.eval.classOffers
end

-- The class quest to offer now (not snoozed at this level), or nil.
function R.ClassOffer()
  local level = UnitLevel and UnitLevel("player") or 1
  for _, e in ipairs(R.ClassOffers()) do
    local z = R.classSnoozed[e.id]
    if not z or level > z then return e end
  end
  return nil
end

local function classQuestName(id)
  local chain = BBQ.ClassRun.chainOf[id]
  if chain then return chain.name end -- the Cozy Sleeping Bag, not its first quest's name
  local q = R.model and R.model:Quest(id)
  return q and q.name or ("quest " .. tostring(id))
end

R.ClassQuestName = classQuestName

function R.StartClassRun(id)
  if R.eval and R.model and not next((BBQ.ClassRun.Focus(R.model, R.eval, id))) then
    msg(string.format(L["%s is done: nothing of it is left for you to do now."], classQuestName(id)))
    return
  end
  if Store.char.dungeonRun then R.StopRun(true) end
  Store.char.classRun = id
  Store.char.targetZone = nil
  if R.eval then R.eval.classFocus = nil end
  msg(string.format(L["Class quest run: %s. The route now follows only this quest (and what it needs first) until it is done. Stop: /bbq class stop"], classQuestName(id)))
  R.Schedule(false)
end
function R.StopClassRun(quiet)
  if not Store.char.classRun then return end
  if not quiet then msg(string.format(L["Class quest run stopped: %s."], classQuestName(Store.char.classRun))) end
  Store.char.classRun = nil
  R.Schedule(false)
end
function R.DeclineClass(id)
  Store.char.classDeclined = Store.char.classDeclined or {}
  Store.char.classDeclined[id] = true
  if R.eval then R.eval.classOffers = nil end
  R.Schedule(false)
end
-- Offers a declined class quest again (id), or every one (nil). /bbq class reset; the Ignored page.
function R.UndeclineClass(id)
  if id then
    if Store.char.classDeclined then Store.char.classDeclined[id] = nil end
  else
    Store.char.classDeclined = nil
  end
  if R.eval then R.eval.classOffers = nil end
  R.Schedule(false)
end
function R.SnoozeClass(id)
  R.classSnoozed[id] = UnitLevel and UnitLevel("player") or 1
  R.Schedule(false)
end

-- Zone by level (Core/LevelZones.lua; the "level" scope) ---------------------------------------------------------------
-- Store.char.levelZone = { map = the zone the route stays in, since = the level you began it at, next = the zone you
-- are moving on to (while this zone's quests in your log are finished), left = { [map] = true } zones left with work }.
-- "Not now" (R.zoneSnoozed) lasts until the next level or login.
R.zoneSnoozed = nil

local function playerLevel() return UnitLevel and UnitLevel("player") or 1 end

-- The level zone (picking one the first time), or nil when the mode is off or nothing is known yet.
function R.LevelZone()
  if Store.Settings().scope ~= "level" or not Store.char or not R.model or not R.eval then return nil end
  local lz = Store.char.levelZone
  if not lz or not lz.map then
    local map = BBQ.LevelZones.Pick(R.model, R.eval, { level = playerLevel(), pos = R.pos or R.Position(), travel = R.Travel() })
    if not map then return nil end
    lz = { map = map, since = playerLevel(), left = lz and lz.left or {} }
    Store.char.levelZone = lz
    msg(string.format(L["Zone by level: %s. The route stays there until a popup offers the next zone."], R.model:MapName(map)))
  end
  return lz
end

-- The zone to offer now (LevelZones.Offer), or nil: the mode off, moving on already, a run going, the class quest popup
-- up, or "Not now" at this level. Cached with the evaluation.
function R.ZoneOffer()
  local lz = R.LevelZone()
  if not lz or lz.next or Store.char.classRun or Store.char.dungeonRun or R.ClassOffer() then return nil end
  local level = playerLevel()
  if R.zoneSnoozed and level <= R.zoneSnoozed then return nil end
  -- the route planned for the level zone has no step (and not because the log is full): the zone is done for now
  local route = R.route
  local empty = route ~= nil and #(route.steps or EMPTY) == 0 and (route.waitingForRoom or 0) == 0 and not route.logFull
  if R.eval.zoneOffer == nil or R.eval.zoneOfferEmpty ~= empty then
    local e = BBQ.LevelZones.Offer(R.model, R.eval, lz.map,
      { level = level, pos = R.pos, travel = R.Travel(), since = lz.since, empty = empty })
    if e then e.from, e.back = lz.map, lz.left and lz.left[e.map] or nil end
    R.eval.zoneOffer, R.eval.zoneOfferEmpty = e or false, empty
  end
  return R.eval.zoneOffer or nil
end

function R.SnoozeZone()
  R.zoneSnoozed = playerLevel()
  R.Schedule(false)
end

-- "Move on": finish this zone's quests in your log, pick up the ones that lead to `map`, then go there.
function R.MoveOnZone(map)
  local lz = R.LevelZone()
  if not lz or not map then return end
  lz.next = map
  R.wrapStuck = nil
  Store.char.targetZone = nil
  if R.eval then R.eval.zoneOffer = nil end
  msg(string.format(L["Moving on to %s: first the quests in your log from %s, and quests that lead there."],
    R.model:MapName(map), R.model:MapName(lz.map)))
  R.Schedule(false)
end

-- Moving on: the quests to finish first ({ [id] = true }), or nil. With none left, the next zone becomes the level
-- zone (the old one is remembered as left with work, if it has some). Dungeon quests in the log that wait for their
-- dungeon's run (R.HoldForRun) are not among them: the route gives them no step, so moving on would never end. Nor
-- is anything else once a route for the rest came out empty (R.wrapStuck, set after planning): nothing to do first.
function R.LevelWrap()
  local lz = R.LevelZone()
  if not lz or not lz.next then return nil end
  local set = BBQ.LevelZones.WrapFocus(R.model, R.eval, lz.map, lz.next)
  for id in pairs(R.HoldForRun(nil) or EMPTY) do set[id] = nil end
  if next(set) and not R.wrapStuck then return set end
  R.wrapStuck = nil
  local work = BBQ.LevelZones.Work(R.model, R.eval, playerLevel())[lz.map]
  lz.left = lz.left or {}
  lz.left[lz.map] = work and work.count >= BBQ.LevelZones.MIN_WORK or nil
  lz.map, lz.next, lz.since = lz.next, nil, playerLevel()
  lz.left[lz.map] = nil
  R.eval.zoneOffer = nil
  msg(string.format(L["Zone by level: on to %s."], R.model:MapName(lz.map)))
  return nil
end

-- Quests that open in the next levels or after a quest in your log (Core/Upcoming.lua), cached with the route.
function R.Upcoming()
  local route = R.route
  if not route or not R.eval or not R.model then return {}, 0 end
  if not route.upcoming then
    route.upcoming, route.upcomingTotal = BBQ.Upcoming.List(R.model, R.eval, {
      level = UnitLevel and UnitLevel("player") or 1, pos = R.pos, travel = R.Travel(), ahead = Store.Settings().ahead })
  end
  return route.upcoming, route.upcomingTotal
end

-- A problem report about one quest (default: the quest of the next step), as plain text for a CurseForge comment.
-- Names the quest, its state, the route step, your map and position, level, race and class, and the versions; never
-- your character's name or realm. Returns the text, or nil and why.
-- The quest state as one line (Core/Snapshot.lua): character, settings, completed quests, quest log; nil before
-- the first evaluation.
function R.SnapshotText()
  local ev, progress = R.eval, R.progress
  if not (ev and ev.state and progress and Store.char) then return nil end
  local done = {}
  for id, st in pairs(ev.state) do if st == "completed" then done[#done + 1] = id end end
  local log = {}
  for id, e in pairs(progress.log or EMPTY) do
    local objs = {}
    for _, o in ipairs(e.objectives or EMPTY) do objs[#objs + 1] = { have = o.have, need = o.need, finished = o.finished } end
    log[#log + 1] = { id = id, complete = e.complete, objectives = objs }
  end
  local s = Store.Settings()
  local include = {}
  for k in pairs(Store.DEFAULT_INCLUDE) do include[k] = s.include[k] and true or false end
  local _, _, raceId = UnitRace("player")
  local _, _, classId = UnitClass("player")
  return BBQ.Snapshot.Encode({ level = UnitLevel("player"), race = raceId, class = classId, faction = R.Faction(),
    pos = R.pos, preset = s.preset, scope = s.scope, ahead = s.ahead, flights = s.flights, flightPoints = s.flightPoints,
    hearth = s.hearth, include = include, done = done, log = log, ignored = Store.char.ignored,
    ignoredZones = Store.char.ignoredZones })
end

function R.ReportText(id)
  if not R.model then return nil, L["No quest data loaded."] end
  local route = R.route
  if not id and route and route.steps[1] then id = route.steps[1].quests[1] end
  if not id then return nil, L["No quest to report: pick one in the quest window."] end
  local q = R.model:Quest(id)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local m = R.model:Meta()
  local build = GetBuildInfo and select(2, GetBuildInfo()) or "?"
  add(string.format("BB's Tour Guide %s problem report (QuestieDB %s, client build %s)", meta and meta("BBQuest", "Version") or "?",
    tostring(m and m.questiedb and m.questiedb.version or "?"), tostring(build)))
  add(string.format("Quest: %s (%d)", q and q.name or "not in the data", id))
  local st = R.eval and R.eval.state[id]
  if st then add("State: " .. (BBQ.STATE_TEXT[st] or st) .. " - " .. BBQ.Eligibility.Explain(R.model, st, R.eval.info[id])) end
  for i, s in ipairs(route and route.steps or EMPTY) do
    local mine = false
    for _, qid in ipairs(s.quests) do if qid == id then mine = true end end
    if mine then
      local where = s.loc and s.loc.map and string.format("%s (%d) %.1f, %.1f", R.model:MapName(s.loc.map), s.loc.map, s.loc.x or 0, s.loc.y or 0) or "?"
      add(string.format("Route step %d: %s - at %s", i, BBQ.Planner.StepText(R.model, s), where))
      if s.why and #s.why > 0 then add("Why: " .. table.concat(s.why, "; ")) end
      break
    end
  end
  if route and route.notes and route.notes[id] then add("Route note: " .. route.notes[id]) end
  -- the route's settings and its lowest open level at the first step, with the quest that sets it (a report of "not
  -- the lowest quest first" can then say which one the route thinks is lowest)
  local first = route and route.steps[1]
  if first then
    local set, lq = Store.Settings(), first.lowestId and R.model:Quest(first.lowestId)
    local st1 = first.lowestId and R.eval and R.eval.state[first.lowestId]
    add(string.format("Route: preset %s, scope %s, lowest open level %s%s; step 1: %s", tostring(set.preset), tostring(set.scope),
      tostring(first.lowest or "?"), lq and string.format(" (%s, %d, %s)", lq.name or "?", first.lowestId, st1 and (BBQ.STATE_TEXT[st1] or st1) or "?") or "",
      BBQ.Planner.StepText(R.model, first)))
  end
  local p = R.pos
  add("You: " .. (p and p.map and string.format("%s (%d)%s", R.model:MapName(p.map), p.map,
    p.x and string.format(" %.1f, %.1f", p.x, p.y) or "") or "position unknown"))
  local race = UnitRace and UnitRace("player") or "?"
  local class = UnitClass and UnitClass("player") or "?"
  add(string.format("Character: level %d %s %s, %s", UnitLevel and UnitLevel("player") or 0, tostring(race), tostring(class), tostring(R.Faction() or "?")))
  local skills, profs = R.ReadSkills(), {}
  for id, rank in pairs(skills or EMPTY) do profs[#profs + 1] = (BBQ.PROFESSIONS[id] or id) .. " " .. rank end
  table.sort(profs)
  add("Professions: " .. (skills and (#profs > 0 and table.concat(profs, ", ") or "none") or ("not known (" .. tostring(R.skillsNote) .. ")"))
    .. " [" .. tostring(R.skillsApi) .. "]")
  local W = ns.UI and ns.UI.W
  if W and W.PadState then add("Gamepad: " .. W.PadState()) end
  local snap = R.SnapshotText()
  if snap then add("Quest state (to plan this route again; quest numbers only): " .. snap) end
  add("What looks wrong: ")
  return table.concat(lines, "\n")
end

-- Head for a zone: the route covers it next to the current scope until you arrive (nil: stop).
function R.SetTargetZone(map)
  Store.char.targetZone = map
  R.Schedule(false)
end

-- The character's professions: { [skill line id] = rank }, or nil when they cannot be read. GetProfessions /
-- GetProfessionInfo when the client has them (ids, any language); else the classic skill list, names matched in
-- English (BBQ.PROFESSIONS), and nil when a collapsed header may hide one (BB Quest never expands it).
-- R.skillsNote says why when nil; R.skillsApi which way was used.
local profByName
function R.ReadSkills()
  -- the modern call (the Professions window): skill line ids directly, no names to match
  if GetProfessions and GetProfessionInfo then
    local out = {}
    for _, index in pairs({ GetProfessions() }) do
      local _, _, rank, _, _, _, skillLine = GetProfessionInfo(index)
      if skillLine and skillLine > 0 then out[skillLine] = rank or 1 end
    end
    R.skillsNote, R.skillsApi = nil, "GetProfessions"
    return out
  end
  R.skillsApi = "skill list"
  if not (GetNumSkillLines and GetSkillLineInfo) then R.skillsNote = "no skill list API"; return nil end
  if not profByName then
    profByName = {}
    for id, name in pairs(BBQ.PROFESSIONS) do profByName[name:lower()] = id end
  end
  local out = {}
  for i = 1, GetNumSkillLines() or 0 do
    local name, isHeader, isExpanded, rank = GetSkillLineInfo(i)
    if isHeader and not isExpanded then R.skillsNote = "a skill header is collapsed"; return nil end
    local id = not isHeader and name and profByName[name:lower()]
    if id then out[id] = rank or 1 end
  end
  R.skillsNote = nil
  return out
end

local function skillsKey(skills)
  if not skills then return "?" end
  local parts = {}
  for id, rank in pairs(skills) do parts[#parts + 1] = id .. "=" .. rank end
  table.sort(parts)
  return table.concat(parts, ",")
end

-- World events, from the Questie addon when it is loaded: Questie works out which events run now (by date, and the
-- calendar for the Darkmoon Faire) a few seconds after login and lists their quests. nil without Questie.
function R.QuestieEvent()
  local loader = rawget(_G, "QuestieLoader")
  if type(loader) ~= "table" or not loader.ImportModule then return nil end
  local ok, ev = pcall(loader.ImportModule, loader, "QuestieEvent")
  if ok and type(ev) == "table" and type(ev.IsEventQuest) == "function" and type(ev.IsEventActiveForQuest) == "function" then
    return ev
  end
  return nil
end

-- "active" or "inactive" for a quest of a world event Questie knows, else nil.
function R.EventState(id)
  local ev = R.questieEvent
  if not ev then return nil end
  local ok, isEvent = pcall(ev.IsEventQuest, id)
  if not (ok and isEvent) then return nil end
  local ok2, active = pcall(ev.IsEventActiveForQuest, id)
  return (ok2 and active) and "active" or "inactive"
end

-- Changes when Questie has worked out the events (it clears its event list when done) or their quests change.
function R.EventsKey()
  local ev = R.QuestieEvent()
  if not ev then return "" end
  local n = 0
  for _ in pairs(type(ev.activeQuests) == "table" and ev.activeQuests or EMPTY) do n = n + 1 end
  return (ev.eventQuests == nil and "loaded:" or "loading:") .. n
end

function R.Context()
  local s = Store.Settings()
  local skills = R.ReadSkills()
  R.skillsKey = skillsKey(skills)
  local _, _, raceId = UnitRace("player")
  local _, _, classId = UnitClass("player")
  local carried
  carried, R.carriedKey = R.Carried()
  R.questieEvent = R.QuestieEvent()
  R.eventsKey = R.EventsKey()
  return {
    model = R.model, progress = R.Progress(), level = UnitLevel("player"), raceId = raceId, classId = classId,
    faction = R.Faction(), include = s.include, ignored = Store.char.ignored, ahead = s.ahead, skills = skills,
    ignoredZones = Store.char.ignoredZones,
    carried = carried,
    eventState = R.questieEvent and R.EventState or nil,
  }
end

-- Cues and progress ------------------------------------------------------------------------------------------------
-- A sound and a flash of the next-step frame (UI/Cues.lua) when an objective is finished, a quest is ready to turn
-- in, the route moves on because its first step is done, or a turn-in finishes the zone. One cue per update: the
-- biggest news wins.

R.turnedIn = {} -- quests turned in since the last evaluation (QUEST_TURNED_IN)
local CUE_RANK = { step = 1, objective = 2, ready = 3, zone = 4 }

function R.Cue(kind, info)
  if not R.cue or CUE_RANK[kind] > CUE_RANK[R.cue.kind] then R.cue = { kind = kind, info = info } end
end

function R.FlushCue()
  local c = R.cue
  R.cue = nil
  if c and BBQ.UICues then ns.SafeCall("bbq-cue", BBQ.UICues.Play, c.kind, c.info) end
end

-- The quest log changed: cues for finished objectives and quests now ready, and the log for the group (Group.lua).
function R.LogCues(log, key)
  local d = BBQ.Cues.Diff(R.lastLog, log)
  if #d.ready > 0 then R.Cue("ready", d.ready) elseif d.objectives > 0 then R.Cue("objective", d.objectives) end
  if R.lastLog then R.cueStep = true end
  R.lastLog = log
  if key ~= R.lastLogKey and BBQ.Group then BBQ.Group.LogChanged() end
end

-- Quests done / countable in a zone (Summary.Count), cached with the evaluation.
function R.ZoneProgress(map)
  if not (map and R.model and R.eval) then return nil end
  R.eval.zoneCounts = R.eval.zoneCounts or {}
  local t = R.eval.zoneCounts[map]
  if not t then
    t = BBQ.Summary.Count(R.model, R.eval, BBQ.Summary.ZoneIds(R.model, map))
    R.eval.zoneCounts[map] = t
  end
  return t
end

-- After the evaluation: did a turn-in finish its zone?
function R.ZoneCues()
  local ids = R.turnedIn
  R.turnedIn = {}
  local seen = {}
  for id in pairs(ids) do
    local q = R.model:Quest(id)
    local map = q and R.model:HomeMap(q)
    if map and not seen[map] then
      seen[map] = true
      local t = R.ZoneProgress(map)
      if BBQ.Cues.ZoneComplete(t) then R.Cue("zone", { map = map, name = R.model:MapName(map), totals = t }) end
    end
  end
end

-- Updates ------------------------------------------------------------------------------------------------------------

-- Timings of recent updates for /bbq perf: { why, read, eval, plan, frames, ui, skipped } in ms, newest last.
R.perf = {}
R.PERF_KEEP = 30
local function countKeys(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function clockMs() return debugprofilestop and debugprofilestop() or 0 end
-- Where the code that called into Runtime is, as "Planner.lua:812 < Planner.lua:1400" (three calls deep; the
-- Runtime.lua calls on top are skipped).
function R.Where(level)
  local s
  if debugstack then
    s = debugstack(level, 6, 0)
  elseif debug and debug.traceback then
    s = debug.traceback("", level)
  end
  local out = {}
  for file, line in tostring(s or ""):gmatch("([%w_]+%.lua)%]?:(%d+)") do
    if #out < 3 and not (#out == 0 and file == "Runtime.lua") then out[#out + 1] = file .. ":" .. line end
  end
  return #out > 0 and table.concat(out, " < ") or "?"
end
local function perfStart(why)
  local e = { why = why or "?", at = GetTime and GetTime() or 0 }
  R.perf[#R.perf + 1] = e
  if #R.perf > R.PERF_KEEP then table.remove(R.perf, 1) end
  return e
end

-- Full update: quest log, evaluation (when something changed), route.
-- async: the re-plan runs in slices over frames (event-driven updates); direct calls plan at once.
-- R.dirty: evaluate again. R.logCheck: read the log and evaluate only if it changed. R.itemCheck: re-plan only if a
-- quest-starting item the planner asked about came or went.
-- On a flight path: the step stays as it was until you land; the re-plans the game asked for meanwhile
-- (R.HELD_IN_FLIGHT, the position watcher) become one on landing (PLAYER_CONTROL_GAINED, or the position watcher once
-- you are off the taxi).
-- Dead or a ghost (the step changing while you run back to your corpse is confusing): held the same way until you
-- are alive again (PLAYER_UNGHOST / PLAYER_ALIVE, or the position watcher).
function R.InFlight()
  if UnitOnTaxi and UnitOnTaxi("player") then return true end
  return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") and true or false
end
R.HELD_IN_FLIGHT = { zone = true, ["quest log"] = true, bags = true, events = true }

-- An event-driven update that must evaluate runs in R.job's coroutine (R.ReplanSoon's driver): the evaluation pauses
-- every R.SLICE_MS like the route, then the route follows in the same job (unsliced, /bbq perf showed "evaluate
-- 556" in one frame after logging in). The flags are cleared only once its evaluation is done, so a newer update
-- that replaces the job evaluates again.
-- A quest accepted while an evaluation runs is never lost (e.g. Wet Job: accepted, yet the route still said to pick
-- it up): R.flagGen counts the requests to evaluate, and a finished evaluation clears the flags only when no
-- newer request came in while it ran; the log key is kept only once its evaluation is done; a walking re-plan waits
-- for a running evaluation (its route follows anyway), and a full re-plan that ends one asks for a new update.
local function sliced() return coroutine and debugprofilestop and CreateFrame and (R.SLICE_MS or 0) > 0 end
function R.Update(async)
  R.pending = false
  if async and sliced() and Store.char and (R.dirty or R.logCheck or not R.eval) then
    local job
    job = coroutine.create(function() if R.job == job then R.UpdateNow(true, true) end end)
    R.job, R.updateJob = job, job
    R.StartDriver()
    return
  end
  return R.UpdateNow(async)
end

-- Is the running job an update still evaluating?
function R.Evaluating() return R.job ~= nil and R.job == R.updateJob and R.updateEvaluating == R.job end

-- A running evaluation was thrown away: update again (the flags it would have cleared are still set).
local function evaluationLost()
  R.updateEvaluating = nil
  R.pending = false
  R.Schedule("log", R.why)
end

function R.UpdateNow(async, inJob)
  if not Store.char or not R.EnsureData() then notify() return end
  local why = R.why or "update"
  R.why = nil
  local progress = R.Progress()
  local perf = perfStart(why)
  local evaluated = false
  if R.dirty or R.logCheck or not R.eval then
    local gen = R.flagGen or 0
    local t0 = clockMs()
    local log = R.ReadLog()
    local key, shape = logKey(log)
    perf.read = clockMs() - t0
    if not R.dirty and key ~= R.lastLogKey and shape == R.lastLogShape and R.eval then
      -- only objectives moved: the new log for the planner and the cues, then a re-plan spread over frames
      progress:SetLog(log)
      R.LogCues(log, key)
      R.lastLogKey = key
      R.replanNeeded = true
    elseif R.dirty or key ~= R.lastLogKey or not R.eval then
      progress:SetLog(log)
      R.LogCues(log, key)
      t0 = clockMs()
      local ctx = R.Context()
      local yield, spent, frames
      if inJob then
        R.updateEvaluating = R.job
      else
        R.updateEvaluating = nil -- this evaluation stands for any running one
      end
      if inJob then
        R.sliceStart = debugprofilestop()
        spent, frames = 0, 1
        yield = function()
          local now = debugprofilestop()
          if now - R.sliceStart >= R.SLICE_MS then
            spent, frames = spent + now - R.sliceStart, frames + 1
            coroutine.yield()
          end
        end
      end
      local eval = BBQ.Eligibility.New(ctx):Evaluate(yield)
      R.ctx, R.eval = ctx, eval
      if inJob then
        perf.eval, perf.evalFrames = spent + debugprofilestop() - R.sliceStart, frames
      else
        perf.eval = clockMs() - t0
      end
      if inJob then R.updateEvaluating = nil end
      R.lastLogKey, R.lastLogShape = key, shape
      if (R.flagGen or 0) == gen then R.dirty = false end
      evaluated = true
      R.ZoneCues()
    end
    if (R.flagGen or 0) == gen then R.logCheck = false end
  end
  local itemCheck = R.itemCheck
  R.itemCheck = false
  -- an item that runs out came or went (bags), or its quest did (log): re-plan when the quests it hurries changed
  if itemCheck or evaluated or not R.itemTimers then
    local before = {}
    for id in pairs(R.itemTimers or EMPTY) do before[id] = true end
    ns.SafeCall("bbq-itemtimers", R.ReadItemTimers)
    for id in pairs(R.itemTimers or EMPTY) do if not before[id] then R.replanNeeded = true end before[id] = nil end
    if next(before) then R.replanNeeded = true end
  end
  -- leftover quest items: the next-step frame and the bags follow when the list changed
  if itemCheck or evaluated or not R.leftovers then
    local before = R.LeftoverKey()
    ns.SafeCall("bbq-leftovers", R.ReadLeftovers)
    if R.LeftoverKey() ~= before then R.replanNeeded = true end
  end
  if async and not evaluated and not R.replanNeeded then
    -- only checks were asked for: re-plan when a quest-starting item came or went, else nothing changed
    if not (itemCheck and itemsChanged()) then perf.skipped = true return end
  end
  R.replanNeeded = false
  -- flying: what the game did (moving, the zone, the log, bags) waits until you land; what you did (Skip, Ignore,
  -- a setting) does not
  if R.route and R.InFlight() and R.HELD_IN_FLIGHT[why] then R.afterFlight = true; perf.skipped = true return end
  R.perfNow = perf
  if inJob then R.Replan(true) elseif async then R.ReplanSoon() else R.Replan() end
end

-- Re-plans now (async: inside R.job's coroutine, pausing every R.SLICE_MS; see R.ReplanSoon).
function R.Replan(async)
  if not R.eval then return end
  if not async then -- a newer route replaces a re-plan still running
    local lost = R.Evaluating()
    R.job = nil
    if lost then evaluationLost() end
  end
  -- getting ready (position, travel, inns, the scope...): its longest stretch in one frame, for /bbq perf
  local p0 = clockMs()
  local prepFrom, prepLong = p0, 0
  local prepPause = async and function()
    local now = debugprofilestop()
    if now - R.sliceStart >= R.SLICE_MS then
      prepLong = math.max(prepLong, now - prepFrom)
      coroutine.yield()
      prepFrom = debugprofilestop()
    end
  end or nil
  local s = Store.Settings()
  local pos = R.Position()
  local ctx = {}
  for k, v in pairs(R.ctx) do ctx[k] = v end
  ctx.pos = pos and pos.x and pos or nil
  ctx.travel = R.Travel()
  local hearthAt, bind = R.Hearth()
  ctx.hearth = hearthAt
  -- errands: flight points not discovered yet, and making an inn in a new area your home
  ctx.flightNodes, ctx.knownFlights = R.FlightErrands()
  ctx.bind = hearthAt or bind
  ctx.inns = s.hearth ~= false and R.Inns() or nil
  ctx.declined = Store.char.declined
  ctx.pinned = Store.char.pinnedErrands
  ctx.preset = s.preset
  ctx.logMax = R.LogMax()
  ctx.logReserve = s.logReserve
  local wrap = R.LevelWrap() -- zone by level, moving on: may arrive in the next zone first (before the scope is read)
  ctx.scopeMaps, ctx.eventScope = R.ScopeMaps(pos, prepPause)
  -- books only mode (the Books page): every map, the nearest book next, to the librarian at s.booksAt books
  ctx.booksOnly = s.booksOnly == true or nil
  if ctx.booksOnly then
    ctx.scopeMaps, ctx.eventScope = nil, nil
    ctx.bookRunAt = math.max(10, math.min(15, tonumber(s.booksAt) or 10))
  end
  ctx.hasItem = hasItem
  ctx.itemCount = itemCount
  ctx.prev = Store.char.route and Store.char.route.keys and { keys = Store.char.route.keys } or nil
  ctx.actual = R.eval
  ctx.maxSteps = s.maxSteps
  -- timed quests, and quests whose item runs out: both are done first
  if not R.itemTimers then ns.SafeCall("bbq-itemtimers", R.ReadItemTimers) end
  local timers = {}
  for id, d in pairs(R.timers or EMPTY) do timers[id] = d end
  for id, t in pairs(R.itemTimers or EMPTY) do if not timers[id] then timers[id] = t.deadline end end
  ctx.timers = timers
  ctx.itemTimers = R.itemTimers
  ctx.together = BBQ.Group and BBQ.Group.Shared() or nil
  local run = R.RunFocus()
  if run and not next(run.set) then
    msg(string.format(L["Dungeon run done: nothing left to do for %s."], Store.char.dungeonRun))
    Store.char.dungeonRun, Store.char.dungeonRunEntered, run = nil, nil, nil
  end
  if ctx.booksOnly then run = nil end -- a dungeon run waits while books only mode is on
  ctx.focus = run and run.set or nil
  local crun = R.ClassFocus()
  if crun and not next(crun.set) then
    -- emptied because its giver did not offer it (a note made at the giver), not because it was done
    local id = Store.char.classRun
    local note = R.progress and R.progress:NotOffered(id)
    if note then
      local npc = note.npc and R.model and R.model:Npc(note.npc)
      msg(string.format(L["Class quest run stopped: %s was not offered by %s when you talked to them. /bbq why %d"],
        classQuestName(id), npc and npc.name or L["its giver"], id))
    else
      msg(string.format(L["Class quest run done: %s."], classQuestName(id)))
    end
    Store.char.classRun, crun = nil, nil
  end
  if crun and not ctx.booksOnly then ctx.focus = crun.set end
  if wrap and not ctx.focus and not ctx.booksOnly then ctx.focus = wrap end
  ctx.holdInside = run and R.HoldInside(run) or nil
  ctx.holdForRun = R.HoldForRun(run)
  if run then
    ctx.runOwn = {}
    for _, id in ipairs(run.own) do ctx.runOwn[id] = true end
  end
  local clock = debugprofilestop
  local spent, frames = 0, 1
  -- the longest stretch between two pauses and where it ended, for /bbq perf (the route once still took ~17 ms a
  -- frame in game while offline no stretch was over 4 ms)
  local last, gap, gapAt
  local calls = 0
  if async then
    ctx.yield = function()
      local now = clock()
      local g = last and now - last or now - R.sliceStart
      last = now
      calls = calls + 1
      if g > (gap or 0) then
        gap = g
        if g >= R.SLICE_MS then gapAt = R.Where(2) end
      end
      if now - R.sliceStart >= R.SLICE_MS then
        spent = spent + now - R.sliceStart
        frames = frames + 1
        coroutine.yield()
        last = clock()
      end
    end
  end
  local t0 = clock and clock()
  local prep = t0 and math.max(prepLong, t0 - prepFrom)
  if async then R.sliceStart = t0 end
  local asked = {}
  local hi = ctx.hasItem
  ctx.hasItem = function(id) local h = hi(id); asked[id] = h; return h end
  local counted, ic = {}, ctx.itemCount
  if ic then ctx.itemCount = function(id) local n = ic(id); counted[id] = n; return n end end
  local route = BBQ.Planner.Plan(R.model, ctx)
  if async then
    local now = clock()
    spent = spent + now - R.sliceStart
    local g = now - (last or R.sliceStart)
    if g > (gap or 0) then gap, gapAt = g, g >= R.SLICE_MS and "after the last pause" or gapAt end
  else
    spent = t0 and (clock() - t0) or nil
  end
  R.pos, R.scopeMaps, R.route = pos, ctx.scopeMaps, route
  R.routeFocus = ctx.focus -- the set the route keeps to, if any (auto accept: AutoQuest's A.Wanted)
  -- moving on (zone by level) with nothing the route can do first, and not for a full log: on to the next zone at
  -- the next update (R.LevelWrap), not "nothing left here" with the next zone suggested
  if wrap and ctx.focus == wrap and #route.steps == 0 and (route.waitingForRoom or 0) == 0 then
    R.wrapStuck = true
    R.Schedule(false)
  end
  R.itemsAsked, R.countsAsked = asked, counted
  -- a rare quest-starting drop (the Pendant of Myzrael) is the last thing here: while another zone has quests, that
  -- zone is the next step, not the hunt (the route takes the drop only when nothing else is left, so everything
  -- from it on is the drop and its quest)
  if route.steps[1] and route.steps[1].rare and not ctx.booksOnly then
    local ok, zones = pcall(R.Suggestions)
    if ok and zones and zones[1] then
      for i = #route.steps, 1, -1 do route.steps[i] = nil end
    end
  end
  R.planMs, R.planFrames = spent, frames
  Store.char.route = { keys = route.keys }
  if ctx.pos then R.PinErrands(route) end
  if R.cueStep then
    R.cueStep = false
    if BBQ.Cues.StepDone(ctx.prev and ctx.prev.keys, route) then R.Cue("step") end
  end
  local perf = R.perfNow or perfStart(async and "walking" or "re-plan")
  R.perfNow = nil
  perf.plan, perf.frames, perf.gap, perf.gapAt, perf.prep = spent, frames, gap, gapAt, prep
  -- how big the route was, for /bbq perf: a route that suddenly costs more tells why
  local nMaps = 0
  for _ in pairs(ctx.scopeMaps or EMPTY) do nMaps = nMaps + 1 end
  perf.size = { steps = #route.steps, maps = ctx.scopeMaps and nMaps or nil, eventMaps = ctx.scopeMaps and R.eventMapCount or nil,
    pool = #(R.eval.byState.available or EMPTY), log = ctx.progress and ctx.progress.log and countKeys(ctx.progress.log) or nil,
    pauses = async and calls or nil }
  local u0 = clockMs()
  notify()
  R.FlushCue()
  perf.ui = clockMs() - u0
end

-- Re-plan while walking: spread over frames (at most R.SLICE_MS per frame), so moving never stalls the game. A newer
-- request restarts it; any full update in between replaces it. Without coroutines or a frame clock: at once.
local driver
function R.StartDriver()
  if not driver then
    driver = CreateFrame("Frame")
    R.replanDriver = driver
    driver:Hide()
    driver:SetScript("OnUpdate", function(self)
      local job = R.job
      if not job then self:Hide() return end
      R.sliceStart = debugprofilestop()
      local ok, err = coroutine.resume(job)
      if not ok then
        R.job = nil
        ns.SafeCall("bbq-replan", function() error(err, 0) end)
      elseif coroutine.status(job) == "dead" then
        if R.job == job then R.job = nil end
      end
      if not R.job then self:Hide() end
    end)
  end
  driver:Show()
end
function R.ReplanSoon()
  if not sliced() then return R.Replan() end
  if R.Evaluating() then return end -- its own route follows, from where you are then
  local job
  job = coroutine.create(function() if R.job == job then R.Replan(true) end end)
  R.job = job
  R.StartDriver()
end

-- Coalesces bursts: many events -> one update after R.DEBOUNCE seconds, its re-plan spread over frames.
-- dirty: true (evaluate again), false/nil (re-plan), "log" (evaluate and re-plan only if the quest log changed),
-- "items" (re-plan only if a quest-starting item came or went). why: a word for /bbq perf.
function R.Schedule(dirty, why)
  if dirty == "log" then R.logCheck = true
  elseif dirty == "items" then R.itemCheck = true
  elseif dirty then R.dirty = true
  else R.replanNeeded = true end
  if dirty and dirty ~= "items" then R.flagGen = (R.flagGen or 0) + 1 end
  if why and (not R.why or dirty == true) then R.why = why end
  if R.pending then return end
  R.pending = true
  if C_Timer and C_Timer.After then C_Timer.After(R.DEBOUNCE, function() ns.SafeCall("bbq-update", R.Update, true) end)
  else ns.SafeCall("bbq-update", R.Update, true) end
end

-- Position watcher: re-plans (never re-evaluates) after real movement.
local lastPos
local ticks = 0
local function positionTick()
  if not R.eval then return end
  -- every 30 s: Questie finished working out the world events (after login), so evaluate again
  ticks = ticks + 1
  if ticks % 15 == 0 and R.EventsKey() ~= R.eventsKey then R.Schedule(true, "events") return end
  -- landed: the re-plans held during the flight, now
  if R.afterFlight and not R.InFlight() then
    R.afterFlight = nil
    lastPos = R.Position()
    ns.SafeCall("bbq-replan", R.ReplanSoon)
    return
  end
  if R.InFlight() then if R.route then R.afterFlight = true end return end
  local p = R.Position()
  if not p then return end
  local moved
  if not lastPos or lastPos.map ~= p.map then moved = true
  elseif p.x and lastPos.x then
    local d = BBQ.Geo.Straight(R.model, lastPos, p)
    moved = d and d >= R.MOVE_YARDS
  end
  if moved then lastPos = p; ns.SafeCall("bbq-replan", R.ReplanSoon) end
end

-- Events ---------------------------------------------------------------------------------------------------------------

local turnedInNow = {}
local ev = CreateFrame("Frame")
R.frame = ev
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, a1)
  if event == "PLAYER_LOGIN" then
    ns.SafeCall("bbq-login", R.Login)
  elseif event == "QUEST_TURNED_IN" then
    if a1 then
      turnedInNow[a1] = true
      R.turnedIn[a1] = true
      if Store.char then R.Progress():ObserveTurnIn(a1, time and time() or true) end
    end
    R.Schedule(true, "turn-in")
  elseif event == "QUEST_REMOVED" then
    if a1 and not turnedInNow[a1] and Store.char then R.Progress():ObserveAbandon(a1, time and time() or true) end
    turnedInNow[a1 or 0] = nil
    R.Schedule(true, "quest removed")
  elseif event == "CONFIRM_BINDER" then
    -- you are at an innkeeper, asked to make this your home: remember where (it counts once the game confirms)
    local p = R.Position()
    if Store.char and a1 and p and p.x then Store.char.pendingInn = { name = a1, map = p.map, x = p.x, y = p.y } end
  elseif event == "HEARTHSTONE_BOUND" then
    R.cueStep = true
    R.Schedule(false, "home")
  elseif event == "TAXIMAP_OPENED" then
    ns.SafeCall("bbq-flights", R.ReadFlights)
  elseif event == "PLAYER_CONTROL_GAINED" or event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
    -- off a flight path, or alive again: the re-plans held meanwhile (R.Update)
    if R.afterFlight and not R.InFlight() then
      R.afterFlight = nil
      R.Schedule(false, "landed")
    end
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" then
    R.Schedule(false, "zone")
  elseif event == "QUEST_LOG_UPDATE" then
    R.Schedule("log", "quest log")
  elseif event == "BAG_UPDATE_DELAYED" then
    -- an item that makes a quest show came or went: evaluate again
    if R.eval and select(2, R.Carried()) ~= R.carriedKey then R.Schedule(true, "bags") else R.Schedule("items", "bags") end
  elseif event == "SKILL_LINES_CHANGED" then
    -- also fires on every weapon skill-up: evaluate again only when a profession or its rank changed
    if R.eval and skillsKey(R.ReadSkills()) ~= R.skillsKey then R.Schedule(true, "professions") end
  else -- QUEST_ACCEPTED, PLAYER_LEVEL_UP
    R.Schedule(true, event == "QUEST_ACCEPTED" and "accepted" or event == "PLAYER_LEVEL_UP" and "level up" or event)
  end
end)

function R.Login()
  if type(BBQuestDB) ~= "table" or type(BBQuestCharDB) ~= "table" then return end
  Store.Load(BBQuestDB, BBQuestCharDB)
  ns.SafeCall("bbq-look", R.ApplyLook)
  -- one-time Questwarden import, when Questwarden's saved data for this character is loaded
  if QuestwardenCharDB and not (Store.char.imports and Store.char.imports.questwarden) then
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    local rep = Store.ImportQuestwarden(_G, name and (name .. " - " .. realm))
    if rep then msg(string.format(L["Imported from Questwarden: %d category settings, %d skipped item pickups."], rep.kinds, rep.items)) end
  end
  for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP",
                       "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "BAG_UPDATE_DELAYED", "TAXIMAP_OPENED", "CONFIRM_BINDER", "HEARTHSTONE_BOUND",
                       "SKILL_LINES_CHANGED", "PLAYER_CONTROL_GAINED", "PLAYER_UNGHOST", "PLAYER_ALIVE" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  -- the data is loaded when something needs it: the next-action frame (on by default) or the quest window
  if Store.Settings().nextAction or Store.Settings().pins then
    if C_Timer and C_Timer.After then C_Timer.After(3, function() R.Schedule(true) end) else R.Schedule(true) end
  end
  if C_Timer and C_Timer.NewTicker then R.ticker = C_Timer.NewTicker(R.POS_TICK, function() ns.SafeCall("bbq-pos", positionTick) end) end
  -- a character BB Quest has not met yet: the setup wizard, once the login screens are out of the way
  local Setup = BBQ.Setup
  if Setup and Setup.Pending() then
    local function open() if Setup.Pending() then ns.SafeCall("bbq-setup", Setup.Show) end end
    if C_Timer and C_Timer.After then C_Timer.After(4, open) else open() end
  end
  -- once per account: the Discord announcement (UI/Discord.lua), after the login screens and never with the setup wizard
  if ns.UI.MaybeAnnounceDiscord and ns.UI.DiscordAnnounceDue() then
    local function announce() ns.SafeCall("bbq-discord", ns.UI.MaybeAnnounceDiscord) end
    if C_Timer and C_Timer.After then C_Timer.After(6, announce) else announce() end
  end
end

-- Actions used by the UI and the commands ---------------------------------------------------------------------------

function R.SetIgnored(id, on)
  Store.char.ignored[id] = on and true or nil
  R.Schedule(true)
end
-- The zone ignore list (this character's): quests given only in these zones are not picked up.
function R.SetZoneIgnored(map, on)
  local a = Store.char
  a.ignoredZones = a.ignoredZones or {}
  a.ignoredZones[map] = on and true or nil
  if next(a.ignoredZones) == nil then a.ignoredZones = nil end
  R.Schedule(true)
end
function R.ZoneIgnored(map) return map ~= nil and Store.char.ignoredZones ~= nil and Store.char.ignoredZones[map] == true end
-- A zone by its name (any case): the outdoor map of that name; nil when none has it
function R.ZoneByName(name)
  name = name and name:lower()
  if not name or name == "" then return nil end
  local best, bestInside
  for id, m in pairs(R.model.data.maps) do
    if m.name and m.name:lower() == name then
      local inside = m.instance ~= nil
      -- the outdoor zone before a dungeon of the same name; the lowest id between equals (the same every time)
      if not best or (bestInside and not inside) or (bestInside == inside and id < best) then best, bestInside = id, inside end
    end
  end
  return best
end
function R.SetManual(id, state) -- "done" | "notdone" | nil
  Store.char.manual[id] = state
  R.Schedule(true)
end
R.DISPLAY_KEYS = { sounds = true, flash = true, trainer = true, autoQuest = true, theme = true, opacity = true } -- settings that change no route
-- The saved theme and background opacity on every frame of the guide.
function R.ApplyLook()
  local W, s = ns.UI.W, Store.Settings()
  if not W then return end
  W.SetTheme(s.theme)
  W.SetOpacity(s.opacity)
  if ns.UI.frame then ns.UI.SetTitle(ns.UI.frame) end
end
-- The opacity while its slider is dragged: the backgrounds only, no refresh of every list.
function R.DragOpacity(percent)
  Store.Set("opacity", percent)
  ns.UI.W.SetOpacity(percent)
end
function R.SetSetting(key, value)
  Store.Set(key, value)
  if key == "flights" then R.travel = nil end
  if key == "together" and BBQ.Group then BBQ.Group.SetOn(value) end
  if key == "theme" or key == "opacity" then R.ApplyLook() end
  if R.DISPLAY_KEYS[key] then notify() return end
  if key == "preset" or key == "scope" or key == "maxSteps" or key == "logReserve" or key == "flights" or key == "hearth"
    or key == "together" or key == "booksOnly" or key == "booksAt" then R.Schedule(false) else R.Schedule(true) end
end
-- The library books this character can still hand in (found quests the evaluation has available), for the Books
-- page: { id, name, item, held (bags or bank), where (the zones it lies in) }, the carried ones first, then by zone.
function R.Books()
  local out, ev, model = {}, R.eval, R.model
  if not (ev and model) then return out end
  for _, id in ipairs(ev.byState and ev.byState.available or EMPTY) do
    local q = model:Quest(id)
    local found, item = nil, nil
    if q then found, item = model:FoundAt(q) end
    if found then
      local maps, seen = {}, {}
      for _, p in ipairs(model:FoundPoints(q)) do
        if not seen[p.map] then seen[p.map] = true; maps[#maps + 1] = model:MapName(p.map) or "?" end
      end
      table.sort(maps)
      out[#out + 1] = { id = id, name = q.name or ("quest " .. id), item = item, held = hasItem(item) and true or false,
        where = table.concat(maps, ", ") }
    end
  end
  table.sort(out, function(a, b)
    if a.held ~= b.held then return a.held end
    if a.where ~= b.where then return a.where < b.where end
    return a.name < b.name
  end)
  return out
end

function R.SetInclude(kind, on)
  Store.SetInclude(kind, on)
  R.Schedule(true)
end
function R.Refresh()
  R.progress = nil
  R.travel = nil
  R.Schedule(true)
end
function R.ResetChar()
  local old = Store.ResetChar(BBQuestCharDB)
  R.undo = old
  R.progress = nil
  R.Schedule(true)
end
function R.UndoReset()
  if not R.undo then return false end
  BBQuestCharDB.completionist = R.undo
  Store.char = R.undo
  R.undo, R.progress = nil, nil
  R.Schedule(true)
  return true
end

-- Commands (/bbq ...) ---------------------------------------------------------------------------------------------------

local function questLabel(id)
  local q = R.model and R.model:Quest(id)
  return string.format("%s (%d)", q and q.name or "?", id)
end

-- /bbq size: one size for the next-step frame and the main window (1 = normal).
function R.SetSize(sc)
  local W, st = ns.UI.W, Store.account.settings
  sc = math.max(W.SCALE_MIN, math.min(W.SCALE_MAX, sc or 1))
  if math.abs(sc - 1) < 0.02 then sc = 1 end
  st.nextScale = sc ~= 1 and sc or nil
  st.windowScale = st.nextScale
  for _, f in ipairs({ BBQ.NextAction and BBQ.NextAction.frame, ns.UI.frame }) do
    if f then W.SetScaleKeepCorner(f, W.ClampScale(f, sc)); if f.grip then f.grip.Save() end end
  end
  if BBQ.DungeonOffer then BBQ.DungeonOffer.Place() end
  if BBQ.ClassOffer then BBQ.ClassOffer.Place() end
  if BBQ.ZoneOffer then BBQ.ZoneOffer.Place() end
  msg(string.format(L["Size: %d%%"], math.floor(sc * 100 + 0.5)))
end

local HELP = {
  "/bbq - open or close the quest window",
  "/bbq next - print the next steps",
  "/bbq why <id> - state of a quest and why",
  "/bbq log [id] - what BB's Tour Guide reads from your quest log (with an id: that quest's objective lines)",
  "/bbq report [id] - a text about a quest (default: the next step's) to paste into #bug-reports on our Discord",
  "/bbq discord - the link to our Discord: bug reports, ideas, help and release notes",
  "/bbq setup - this character's setup (route, area, quest kinds, travel)",
  "/bbq junk - quest items in your bags no quest needs any more;  /bbq junk on|off|reset",
  "/bbq abandon - Leveling (beta): low quests in your log with nothing done;  /bbq abandon on|off|reset",
  "/bbq dungeon - dungeons you will soon outlevel;  /bbq dungeon <n> - route its quests;  /bbq dungeon stop;  /bbq dungeon reset - offer declined runs again",
  "/bbq class - class quests open for you;  /bbq class <n> - route only that quest until it is done;  /bbq class stop;  /bbq class off|on - the popup;  /bbq class reset - offer declined ones again",
  "/bbq preset strict|balanced|travel|leveling",
  "/bbq scope zone|level|continent|all  (level: Zone by level)",
  "/bbq include <kind> on|off  (dungeon raid group pvp repeatable seasonal event profession reputation)",
  "/bbq ignore|restore <id>",
  "/bbq zone ignore|restore [zone] - this character's zone ignore list (no zone: the one you are in);  /bbq zone list",
  "/bbq done|notdone|clear <id> - your own completion mark",
  "/bbq suggest - zones worth going to next;  /bbq suggest <n> - route there;  /bbq suggest stop",
  "/bbq frame on|off - the next-step frame;  /bbq minimap on|off - the minimap button",
  "/bbq refresh | validate | reset | undo | errors",
  "/bbq perf - how long recent updates took (for stutter reports)",
  "/bbq size <0.6-2> | reset - the size of the guide's frames (or drag the corner grip; right-click it for normal)",
  "/bbq theme journal|dark|parchment|contrast - the guide's colors;  /bbq opacity <0-100> | reset - its backgrounds (0: clear)",
  "/bbq import questwarden",
}

-- /bbq <sub> [args]. "quests" in front is accepted too (/bbq quests next), the form of earlier versions.
function BBQ.Command(cmd)
  local words = {}
  for w in (cmd or ""):gmatch("%S+") do words[#words + 1] = w:lower() end
  if words[1] == "quests" then table.remove(words, 1) end
  local sub, arg, arg2 = words[1], words[2], words[3]
  if not Store.char then msg(L["Not ready yet."]) return end
  if sub == "import" then
    if arg == "questwarden" then
      local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
      local rep, why = Store.ImportQuestwarden(_G, name .. " - " .. realm, true)
      if rep then msg(string.format(L["Imported from Questwarden: %d category settings, %d skipped item pickups."], rep.kinds, rep.items)); R.Schedule(true)
      else msg(tostring(why)) end
    else
      msg("/bbq import questwarden")
    end
    return
  end
  if not sub then
    ns.UI.Toggle()
    return
  end
  if sub == "help" then for _, l in ipairs(HELP) do msg(l) end return end
  if sub == "minimap" and (arg == "on" or arg == "off") then ns.UI.SetMinimapButton(arg == "on") return end
  if sub == "frame" and (arg == "on" or arg == "off") then
    R.SetSetting("nextAction", arg == "on"); msg(L["Next-step frame: "] .. (arg == "on" and L["on"] or L["off"]))
    return
  end
  if sub == "theme" then
    local W = ns.UI.W
    if W.THEMES[arg or ""] then R.SetSetting("theme", arg) end
    msg(L["Color theme: "] .. L[W.THEME_TEXT[W.theme]] .. "  (/bbq theme " .. table.concat(W.THEME_ORDER, "|") .. ")")
    return
  end
  if sub == "opacity" then
    local v = arg == "reset" and 100 or tonumber(arg)
    if v then R.SetSetting("opacity", math.max(0, math.min(100, math.floor(v + 0.5)))) end
    msg(string.format(L["Background opacity: %d%%"], Store.Settings().opacity) .. "  (/bbq opacity 0-100)")
    return
  end
  if sub == "source" then
    -- earlier versions could switch to a packaged copy; there is only QuestieDB now
    local ok, why = R.EnsureData()
    local m = R.model and R.model:Meta()
    msg(ok and string.format(L["Quest data: installed QuestieDB (%d quests)."], m and m.counts and m.counts.quests or 0) or why)
    return
  end
  local ok, why = R.EnsureData()
  if not ok then msg(why) return end
  local id = tonumber(arg)
  if sub == "next" then
    R.Update()
    local route = R.route
    if not route or #route.steps == 0 then msg(L["No route step: nothing available in the selected zones and level band."]) return end
    for i = 1, math.min(5, #route.steps) do
      local s = route.steps[i]
      msg(string.format("%d. %s%s", i, BBQ.Planner.StepText(R.model, s), s.now and "" or " (after earlier steps)"))
    end
  elseif sub == "zone" and (arg == "ignore" or arg == "restore" or arg == "list") then
    if arg == "list" then
      local maps = BBQ.Util.SortedKeys(Store.char.ignoredZones or EMPTY)
      if #maps == 0 then msg(L["You do not ignore any zone."]) return end
      for _, m in ipairs(maps) do msg(R.model:MapName(m) or ("map " .. m)) end
      return
    end
    local name = table.concat(words, " ", 3)
    local map
    if name ~= "" then
      map = R.ZoneByName(name)
      if not map then msg(string.format(L["No zone called %s."], name)) return end
    else
      local pos = R.pos or R.Position()
      map = pos and pos.map
      if not map then msg(L["Your zone is not known."]) return end
    end
    R.SetZoneIgnored(map, arg == "ignore")
    msg(string.format(arg == "ignore" and L["%s: ignored on this character (quests given only there are not picked up)."]
      or L["%s: no longer ignored."], R.model:MapName(map) or ("map " .. map)))
  elseif sub == "suggest" then
    R.Update()
    if arg == "stop" then
      R.SetTargetZone(nil); msg(L["Heading for a zone: stopped."])
      return
    end
    local list = R.Suggestions()
    if #list == 0 then msg(L["No other zone has quests for you right now (within your level, with a known giver)."]) return end
    local n = tonumber(arg)
    if n and list[n] then
      R.SetTargetZone(list[n].map); msg(L["Heading for "] .. BBQ.Suggest.Text(list[n]))
      return
    end
    for i, z in ipairs(list) do msg(string.format("%d. %s", i, BBQ.Suggest.Text(z))) end
    msg(L["/bbq suggest <n> routes there."])
  elseif sub == "junk" then
    if arg == "on" or arg == "off" then
      Store.Settings().leftovers = arg == "on"
      R.Schedule("items", "junk"); msg(arg == "on" and L["Leftover quest items: shown."] or L["Leftover quest items: not shown."])
      return
    end
    if arg == "reset" then
      if Store.char then Store.char.keepItems = nil end
      R.Schedule("items", "junk"); msg(L["Items you kept are suggested again."])
      return
    end
    R.Update()
    if Store.Settings().leftovers == false then msg(L["Leftover quest items are switched off (/bbq junk on)."]) return end
    if #(R.leftovers or EMPTY) == 0 then msg(L["No leftover quest items in your bags."]) return end
    for _, e in ipairs(R.leftovers) do
      msg(string.format(L["Throw away %s (%d): %s."], e.name, e.count, R.LeftoverReason(e)))
    end
  elseif sub == "abandon" then
    if arg == "on" or arg == "off" then
      Store.Settings().abandon = arg == "on"
      R.Schedule(nil, "abandon"); msg(arg == "on" and L["Low quests to abandon: asked."] or L["Low quests to abandon: not asked."])
      return
    end
    if arg == "reset" then
      if Store.char then Store.char.keepQuests = nil end
      R.Schedule(nil, "abandon"); msg(L["Quests you kept are suggested again."])
      return
    end
    R.Update()
    if Store.Settings().preset ~= "leveling" then msg(L["Only the Leveling (beta) route suggests quests to abandon."]) return end
    local list = R.Abandons()
    if #list == 0 then msg(L["No low quests to abandon in your log."]) return end
    for _, e in ipairs(list) do
      msg(string.format(L["Abandon %s (level %d): nothing done yet, %d%% of its experience at your level."], e.name, e.level,
        math.floor(e.share * 100 + 0.5)))
    end
  elseif sub == "class" then
    R.Update()
    if arg == "off" or arg == "on" then
      Store.Settings().classRuns = arg == "on"
      if R.eval then R.eval.classOffers = nil end
      msg(arg == "on" and L["Class quest runs are offered again when a class quest opens."]
        or L["Class quest runs are not offered any more (/bbq class on). /bbq class still lists them."])
      R.Schedule(false)
      return
    end
    if arg == "stop" then
      if Store.char.classRun then R.StopClassRun() else msg(L["No class quest run going."]) end
      return
    end
    if arg == "reset" then
      R.UndeclineClass()
      msg(L["Class quests you said No thanks to are offered again."])
      return
    end
    if Store.char.classRun then
      local run = R.ClassFocus()
      msg(string.format(L["Class quest run: %s (%d quests to do with the ones it needs first). Stop: /bbq class stop"],
        classQuestName(Store.char.classRun), run and #U.SortedKeys(run.set) or 0))
      return
    end
    local list = BBQ.ClassRun.Offers(R.model, R.eval, {})
    local n = tonumber(arg)
    if n and list[n] then R.StartClassRun(list[n].id) return end
    if #list == 0 then msg(L["No class quest open for you right now."]) return end
    for i, e in ipairs(list) do
      msg(string.format("%d. %s (level %s)%s", i, e.name, tostring(e.level or "?"),
        e.ready and L[": ready to turn in"] or e.inLog and L[": in your quest log"] or ""))
    end
    msg(L["/bbq class <n> routes only that quest until it is done."])
  elseif sub == "dungeon" then
    R.Update()
    if arg == "stop" then
      if Store.char.dungeonRun then R.StopRun() else msg(L["No dungeon run going."]) end
      return
    end
    if arg == "reset" then
      R.UndeclineDungeon()
      msg(L["Dungeon runs you said No thanks to are offered again."])
      return
    end
    if not dungeonsOn() then msg(L["Dungeon quests are switched off in Settings (/bbq include dungeon on)."]) return end
    if Store.char.dungeonRun then
      local run = R.RunFocus()
      msg(string.format(L["Dungeon run: %s (%d of its quests left, %d quests to do with the ones leading to them). Stop: /bbq dungeon stop"],
        Store.char.dungeonRun, run and #run.own or 0, run and #U.SortedKeys(run.set) or 0))
      return
    end
    local list = R.DungeonSuggestions()
    local n = tonumber(arg)
    if n and list[n] then R.StartRun(list[n].name) return end
    if arg and not n then
      local name = table.concat(words, " ", 2)
      local d = BBQ.DungeonRun.Find(ns.DUNGEON_QUESTS, name)
      if d then R.StartRun(d[1]) else msg(L["No dungeon of that name: "] .. name) end
      return
    end
    if #list == 0 then msg(L["No dungeon to suggest: none with quests left for you is within 2 levels of its top level."]) return end
    for i, e in ipairs(list) do msg(string.format("%d. %s: %s", i, e.name, table.concat(e.why, "; "))) end
    msg(L["/bbq dungeon <n> routes its quests."])
  elseif sub == "perf" then
    -- recent updates: what started them and how long each part took; a part over ~16 ms is one slow frame
    local function f(v) return v and string.format("%.0f", v) or "-" end
    local worst
    msg(string.format("Last %d updates (ms). Read log runs in one frame; evaluate (after events) and the route are spread over frames (%.0f ms each).", #R.perf, R.SLICE_MS or 0))
    for i = math.max(1, #R.perf - 14), #R.perf do
      local e = R.perf[i]
      local one = math.max(e.read or 0, e.evalFrames and 0 or ((e.eval or 0) + (e.read or 0)), e.ui or 0)
      if not worst or one > worst.one then worst = { e = e, one = one } end
      if e.skipped then msg(string.format("%s: nothing changed (read log %s)", e.why, f(e.read)))
      elseif not e.eval and not e.plan and e ~= R.perfNow then
        -- a background update that a newer one replaced before it finished (shown before as "evaluate -, route -")
        msg(string.format("%s: replaced by a newer update before it finished", e.why))
      else
        msg(string.format("%s: read log %s, evaluate %s%s, route %s over %s frames, display %s", e.why, f(e.read), f(e.eval),
          e.evalFrames and string.format(" over %d frames", e.evalFrames) or "", f(e.plan), tostring(e.frames or "-"), f(e.ui)))
      end
    end
    if worst then msg(string.format("Longest single-frame part: %.0f ms (%s)", worst.one, worst.e.why)) end
    -- inside the route: the longest stretch without a pause, and where it ended (one frame can't be shorter)
    local long, prep
    for i = math.max(1, #R.perf - 14), #R.perf do
      local e = R.perf[i]
      if e.gap and (not long or e.gap > long.gap) then long = e end
      if e.prep and (not prep or e.prep > prep) then prep = e.prep end
    end
    if long then
      msg(string.format("Longest route stretch without a pause: %.0f ms (%s)%s", long.gap, long.why,
        long.gapAt and (" at " .. long.gapAt) or ""))
    end
    if prep then msg(string.format("Getting the route ready: up to %.0f ms in one frame", prep)) end
    local last = R.perf[#R.perf]
    for i = #R.perf, 1, -1 do if R.perf[i].size then last = R.perf[i] break end end
    local z = last and last.size
    if z then
      msg(string.format("Last route: %d steps, %s maps in scope%s, %d quests available, %s in your log, %s pauses",
        z.steps, z.maps and tostring(z.maps) or "all", (z.eventMaps or 0) > 0 and string.format(" (%d for world events)", z.eventMaps) or "",
        z.pool, tostring(z.log or "?"), tostring(z.pauses or "-")))
    end
  elseif sub == "log" then
    -- what BB Quest reads from the quest log, and through which API (for problem reports)
    local C = C_QuestLog or EMPTY
    local has = {}
    for _, f in ipairs({ "GetNumQuestLogEntries", "GetQuestLogTitle", "GetQuestLogLeaderBoard", "IsQuestComplete", "GetItemCount" }) do
      if _G[f] then has[#has + 1] = f end
    end
    if C_Item and C_Item.GetItemCount then has[#has + 1] = "C_Item.GetItemCount" end
    if C_Container and C_Container.GetContainerItemID then has[#has + 1] = "C_Container.GetContainerItemID" end
    for _, f in ipairs({ "GetNumQuestLogEntries", "GetInfo", "GetQuestObjectives", "IsOnQuest", "IsComplete", "GetMaxNumQuestsCanAccept" }) do
      if C[f] then has[#has + 1] = "C_QuestLog." .. f end
    end
    msg("API: " .. (#has > 0 and table.concat(has, ", ") or "none"))
    local log = R.ReadLog()
    msg(string.format("Read %d quests (%s); log size %s", #log, tostring(R.logApi), tostring(R.LogMax() or "unknown")))
    for _, e in ipairs(log) do
      local done = 0
      for _, o in ipairs(e.objectives) do if o.finished then done = done + 1 end end
      msg(string.format("  %d %s: %s, objectives %d/%d%s%s", e.id, tostring(e.title), e.complete and "complete" or "open", done,
        #e.objectives, e.byId and ", found by ID" or "", R.model and not R.model:Quest(e.id) and ", NOT IN THE DATA" or ""))
      -- /bbq log <id>: that quest's objective lines as the game gives them, and what the data expects
      if id and e.id == id then
        for _, o in ipairs(e.objectives) do
          msg(string.format("      \"%s\" (%s)%s%s", tostring(o.text), tostring(o.type), o.finished and " done" or "",
            o.have and o.need and string.format(" %s/%s", tostring(o.have), tostring(o.need)) or ""))
        end
        local q = R.model and R.model:Quest(id)
        if q then
          local names = {}
          for _, o in ipairs(BBQ.Objectives.For(R.model, q)) do names[#names + 1] = (o.verb or o.kind) .. " " .. tostring(o.name) end
          msg("      data: " .. table.concat(names, "; "))
        end
      end
    end
    R.dirty = true; R.Update()
  elseif sub == "setup" then
    if BBQ.Setup then BBQ.Setup.Show() end
  elseif sub == "discord" then
    if ns.UI.ShowDiscord then ns.UI.ShowDiscord() end
    msg(L["Our Discord: "] .. (ns.DISCORD or ""))
  elseif sub == "report" then
    R.Update()
    ns.UI.ShowReport(id)
  elseif sub == "why" and id then
    R.Update()
    local st = R.eval and R.eval.state[id]
    msg(questLabel(id) .. ": " .. BBQ.Eligibility.Explain(R.model, st or "missing", R.eval and R.eval.info[id]))
    local q = R.model:Quest(id)
    if q then
      local parts = {}
      for field, src in pairs(q.src) do if src ~= "upstream" then parts[#parts + 1] = field .. " <- " .. src end end
      if #parts > 0 then table.sort(parts); msg(L["Overridden fields: "] .. table.concat(parts, "; ")) end
    end
  elseif sub == "preset" and BBQ.Score.PRESETS[arg or ""] then
    R.SetSetting("preset", arg); msg(L["Route preset: "] .. BBQ.Score.PRESET_TEXT[arg])
  elseif sub == "scope" and (arg == "zone" or arg == "continent" or arg == "all" or arg == "level") then
    R.SetSetting("scope", arg); msg(L["Route scope: "] .. arg)
  elseif sub == "include" and BBQ.KIND_TEXT[arg or ""] and (arg2 == "on" or arg2 == "off") then
    R.SetInclude(arg, arg2 == "on"); msg(BBQ.KIND_TEXT[arg] .. ": " .. arg2)
  elseif (sub == "ignore" or sub == "restore") and id then
    R.SetIgnored(id, sub == "ignore"); msg(questLabel(id) .. ": " .. sub)
  elseif (sub == "done" or sub == "notdone") and id then
    R.SetManual(id, sub); msg(questLabel(id) .. ": " .. L["marked by you"])
  elseif sub == "clear" and id then
    R.SetManual(id, nil); msg(questLabel(id) .. ": " .. L["your mark removed"])
  elseif sub == "size" and (arg == "reset" or tonumber(arg)) then
    R.SetSize(arg == "reset" and 1 or tonumber(arg))
  elseif sub == "refresh" then
    R.Refresh(); msg(L["Quest state refreshed."])
  elseif sub == "reset" then
    R.ResetChar(); msg(L["This character's quest marks, ignore list and route were reset. /bbq undo restores them (this session only)."])
  elseif sub == "undo" then
    msg(R.UndoReset() and L["Restored."] or L["Nothing to undo."])
  elseif sub == "validate" then
    local problems = R.model:Validate()
    msg(string.format(L["%d data problems."], #problems))
    for i = 1, math.min(15, #problems) do msg("  " .. problems[i]) end
  else
    for _, l in ipairs(HELP) do msg(l) end
  end
end
