-- BB Quest: the in-game side (data loading, events, live context, commands)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Everything in Core/ is pure Lua (tested offline). This file connects it to the client:
--   * reads quest records from the installed QuestieDB addon (default), or loads the optional packaged copy
--     (BBQuest_QuestData, load on demand) when QuestieDB is missing or not wanted; maps, travel and timers are part
--     of BB Quest itself (Data/);
--   * builds the model (base data + Forever overrides + the user's overrides), the travel graph and the context
--     (level, race and class ids, faction, quest log, position);
--   * is event driven: quest events mark the evaluation dirty; position changes only re-plan; both are debounced and
--     coalesced (one evaluation per burst of QUEST_LOG_UPDATE); nothing polls the quest database on a timer;
--   * keeps navigation advisory: it shows where to go; it never moves, targets or fights for the player.
local ADDON, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U, Store = BBQ.Util, BBQ.Store
local EMPTY = U.EMPTY

local R = { listeners = {}, dirty = true }
BBQ.Runtime = R

R.DATA_ADDON = "BBQuest_QuestData"
R.DEBOUNCE = 0.4      -- seconds: quest events within this window are one update
R.MOVE_YARDS = 40     -- re-plan after moving this far (or changing map)
R.POS_TICK = 2        -- seconds between position checks (cheap: two API calls)

local L = ns.L
local msg = ns.Msg

-- Listeners: UI parts register function(route, eval) to hear about a new route.
function R.OnUpdate(fn) R.listeners[#R.listeners + 1] = fn end
local function notify()
  for _, fn in ipairs(R.listeners) do ns.SafeCall("bbq-listener", fn, R.route, R.eval) end
end

-- Data ---------------------------------------------------------------------------------------------------------------

local function loadAddOn(name)
  local f = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
  if not f then return false, "no LoadAddOn" end
  local ok, reason = f(name)
  return ok and true or false, reason
end

-- Dungeon / raid quest membership (Data/Dungeons.lua): [questID] = { name, raid, min }.
local function dungeonQuests()
  local out = {}
  for _, d in ipairs(ns.DUNGEON_QUESTS or EMPTY) do
    for _, id in ipairs(d[4] or EMPTY) do out[id] = { name = d[1], raid = d[2] and true or false, min = d[3] } end
  end
  return out
end

-- Quests the game does not offer: Questie's own computed list when the Questie addon is loaded and initialised
-- (it follows Questie's updates and content phases), else the snapshot in Data/Hidden.lua. Returns set, source.
function R.HiddenQuests()
  local loader = rawget(_G, "QuestieLoader")
  if type(loader) == "table" and loader.ImportModule then
    local ok, qc = pcall(loader.ImportModule, loader, "QuestieCorrections")
    local live = ok and type(qc) == "table" and qc.hiddenQuests
    if type(live) == "table" and next(live) then
      local set = {}
      for id, v in pairs(live) do if v == true then set[id] = true end end -- "HIDE_ON_MAP": real quests, kept
      return set, "Questie's list"
    end
  end
  local snap = ns.HIDDEN_QUESTS
  local set = {}
  for _, id in ipairs(snap and snap.ids or EMPTY) do set[id] = true end
  return set, (snap and snap.source) or "Questie's list"
end

-- Picks the quest-record source and builds the model. Returns true, or false and why.
--   * "auto" (default): the installed QuestieDB addon when it is there and its contract is compatible, else the
--     packaged copy; "questiedb": QuestieDB only; "packaged": the packaged copy only.
--   * The packaged copy is the optional load-on-demand addon BBQuest_QuestData; it is loaded only when used.
--   * Maps, travel and timers are always BB Quest's own (Data/Maps.lua, Travel.lua, Timers.lua).
function R.EnsureData()
  if R.model then return true end
  local base = BBQuestQuestData or {}
  local data
  R.source, R.sourceNote, R.dataError = "packaged", nil, nil
  local want = Store.Settings().dataSource or "auto"
  if want ~= "packaged" then
    local lib = rawget(_G, "LibQuestieDB")
    local ok, why = BBQ.QuestieSource.Check(lib)
    if ok then
      local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
      local info = meta and { version = meta("QuestieDB", "Version"), commit = meta("QuestieDB", "X-BUILD-COMMIT") } or {}
      local built, live = pcall(BBQ.QuestieSource.Build, lib, base, info)
      if built then data, R.source = live, "questiedb"
      else R.sourceNote = L["QuestieDB could not be read: "] .. tostring(live) end
    else
      R.sourceNote = (want == "questiedb" and L["QuestieDB was chosen but is not usable: "] or L["QuestieDB not used: "]) .. tostring(why)
    end
    if not data and want == "questiedb" then
      R.dataError = R.sourceNote
      return false, R.dataError
    end
  end
  if not data then
    if not base.quests then
      local ok, reason = loadAddOn(R.DATA_ADDON)
      if not ok or not (BBQuestQuestData and BBQuestQuestData.quests) then
        R.dataError = string.format(L["No quest data: install the QuestieDB addon, or enable %s (%s)."], R.DATA_ADDON, tostring(reason or "missing"))
          .. (R.sourceNote and (" " .. R.sourceNote) or "")
        return false, R.dataError
      end
    end
    data = BBQuestQuestData
  end
  local layers = { { "forever", BBQ.FOREVER_OVERRIDES or {} }, { "user", Store.account and Store.account.overrides or {} } }
  local hidden, hiddenSource = R.HiddenQuests()
  R.hiddenSource = hiddenSource
  R.model = BBQ.Model.New(data, layers, { dungeonQuests = dungeonQuests(), hidden = hidden, hiddenSource = hiddenSource })
  R.travel = nil
  return true
end

-- Rebuild after the override layers changed (the base data stays loaded).
function R.ReloadModel()
  R.model = nil
  R.dirty = true
  local ok = R.EnsureData()
  if ok then R.Schedule() end
end

-- Context ------------------------------------------------------------------------------------------------------------

function R.Faction() return UnitFactionGroup and UnitFactionGroup("player") or nil end

function R.Travel()
  if not R.travel and R.model then
    local tr = BBQuestQuestData and BBQuestQuestData.travel or EMPTY
    R.travel = BBQ.Geo.Travel.New(R.model, ns.ZONE_TRANSITIONS, tr.transports, R.Faction())
  end
  return R.travel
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

-- The quest log as Progress:SetLog entries (classic API; C_QuestLog where the classic calls are missing).
function R.ReadLog()
  local out = {}
  local n = GetNumQuestLogEntries and GetNumQuestLogEntries() or 0
  for i = 1, n do
    local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
    if not isHeader and questID and questID > 0 then
      local e = { id = questID, title = title, complete = isComplete == 1 or isComplete == true, failed = isComplete == -1, objectives = {} }
      local nObj = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
      for j = 1, nObj do
        local text, typ, finished = GetQuestLogLeaderBoard(j, i)
        e.objectives[#e.objectives + 1] = { text = text, type = typ, finished = finished and true or false }
      end
      -- a quest without objectives (talk-to, deliver) can be turned in as soon as it is accepted
      if nObj == 0 and not e.failed then e.noObjectives = true; e.complete = true end
      out[#out + 1] = e
    end
  end
  return out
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
local function hasItem(id)
  local n = GetItemCount and GetItemCount(id)
  return n ~= nil and n > 0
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
function R.ScopeMaps(pos)
  local s = Store.Settings().scope
  local target = Store.char and Store.char.targetZone
  if target and pos and pos.map == target then Store.char.targetZone, target = nil, nil end
  if s == "all" or not pos or not pos.map then return nil end
  local out
  if s == "zone" then out = { [pos.map] = true }
  else
    local m = R.model:Map(pos.map)
    if not m or not m.continent then out = { [pos.map] = true }
    else
      out = {}
      for id, mm in pairs(R.model.data.maps) do if mm.continent == m.continent then out[id] = true end end
    end
  end
  if target then out[target] = true end
  return out
end

-- Next-zone suggestions (Core/Suggest.lua) for the current route: zones outside the route's maps with work waiting,
-- ranked with the route preset. Computed on first use per route (cheap enough, but not needed on every re-plan).
function R.Suggestions()
  local route = R.route
  if not route or not R.eval or not R.model then return {} end
  if not route.suggestions then
    local exclude = R.scopeMaps or (R.pos and R.pos.map and { [R.pos.map] = true }) or {}
    route.suggestions, route.suggestionTotal = BBQ.Suggest.Zones(R.model, R.eval, {
      pos = R.pos, travel = R.Travel(), preset = Store.Settings().preset, exclude = exclude })
  end
  return route.suggestions, route.suggestionTotal
end

-- Head for a zone: the route covers it next to the current scope until you arrive (nil: stop).
function R.SetTargetZone(map)
  Store.char.targetZone = map
  R.Schedule(false)
end

function R.Context()
  local s = Store.Settings()
  local _, _, raceId = UnitRace("player")
  local _, _, classId = UnitClass("player")
  return {
    model = R.model, progress = R.Progress(), level = UnitLevel("player"), raceId = raceId, classId = classId,
    faction = R.Faction(), include = s.include, ignored = Store.char.ignored, ahead = s.ahead,
  }
end

-- Updates ------------------------------------------------------------------------------------------------------------

-- Full update: quest log, evaluation (only when dirty), route.
function R.Update()
  R.pending = false
  if not Store.char or not R.EnsureData() then notify() return end
  local progress = R.Progress()
  if R.dirty then
    progress:SetLog(R.ReadLog())
    local ctx = R.Context()
    R.ctx = ctx
    R.eval = BBQ.Eligibility.New(ctx):Evaluate()
    R.dirty = false
  end
  R.Replan()
end

function R.Replan()
  if not R.eval then return end
  local s = Store.Settings()
  local pos = R.Position()
  R.pos = pos
  local ctx = {}
  for k, v in pairs(R.ctx) do ctx[k] = v end
  ctx.pos = pos and pos.x and pos or nil
  ctx.travel = R.Travel()
  ctx.preset = s.preset
  ctx.logMax = R.LogMax()
  ctx.logReserve = s.logReserve
  ctx.scopeMaps = R.ScopeMaps(pos)
  R.scopeMaps = ctx.scopeMaps
  ctx.hasItem = hasItem
  ctx.prev = Store.char.route and Store.char.route.keys and { keys = Store.char.route.keys } or nil
  ctx.actual = R.eval
  ctx.maxSteps = s.maxSteps
  local t0 = debugprofilestop and debugprofilestop()
  R.route = BBQ.Planner.Plan(R.model, ctx)
  R.planMs = t0 and (debugprofilestop() - t0) or nil
  Store.char.route = { keys = R.route.keys }
  notify()
end

-- Coalesces bursts: many events -> one update after R.DEBOUNCE seconds.
function R.Schedule(dirty)
  if dirty then R.dirty = true end
  if R.pending then return end
  R.pending = true
  if C_Timer and C_Timer.After then C_Timer.After(R.DEBOUNCE, function() ns.SafeCall("bbq-update", R.Update) end)
  else ns.SafeCall("bbq-update", R.Update) end
end

-- Position watcher: re-plans (never re-evaluates) after real movement.
local lastPos
local function positionTick()
  if not R.eval then return end
  local p = R.Position()
  if not p then return end
  local moved
  if not lastPos or lastPos.map ~= p.map then moved = true
  elseif p.x and lastPos.x then
    local d = BBQ.Geo.Straight(R.model, lastPos, p)
    moved = d and d >= R.MOVE_YARDS
  end
  if moved then lastPos = p; ns.SafeCall("bbq-replan", R.Replan) end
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
    turnedInNow[a1] = true
    if Store.char and a1 then R.Progress():ObserveTurnIn(a1, time and time() or true) end
    R.Schedule(true)
  elseif event == "QUEST_REMOVED" then
    if a1 and not turnedInNow[a1] and Store.char then R.Progress():ObserveAbandon(a1, time and time() or true) end
    turnedInNow[a1 or 0] = nil
    R.Schedule(true)
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" then
    R.Schedule(false)
  else -- QUEST_ACCEPTED, QUEST_LOG_UPDATE, PLAYER_LEVEL_UP, BAG_UPDATE_DELAYED (quest-starting items)
    R.Schedule(true)
  end
end)

function R.Login()
  if type(BBQuestDB) ~= "table" or type(BBQuestCharDB) ~= "table" then return end
  Store.Load(BBQuestDB, BBQuestCharDB)
  -- one-time Questwarden import, when Questwarden's saved data for this character is loaded
  if QuestwardenCharDB and not (Store.char.imports and Store.char.imports.questwarden) then
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    local rep = Store.ImportQuestwarden(_G, name and (name .. " - " .. realm))
    if rep then msg(string.format(L["Imported from Questwarden: %d category settings, %d skipped item pickups."], rep.kinds, rep.items)) end
  end
  for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP",
                       "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  -- the data is loaded when something needs it: the next-action frame (on by default) or the quest window
  if Store.Settings().nextAction or Store.Settings().pins then
    if C_Timer and C_Timer.After then C_Timer.After(3, function() R.Schedule(true) end) else R.Schedule(true) end
  end
  if C_Timer and C_Timer.NewTicker then R.ticker = C_Timer.NewTicker(R.POS_TICK, function() ns.SafeCall("bbq-pos", positionTick) end) end
end

-- Actions used by the UI and the commands ---------------------------------------------------------------------------

function R.SetIgnored(id, on)
  Store.char.ignored[id] = on and true or nil
  R.Schedule(true)
end
function R.SetManual(id, state) -- "done" | "notdone" | nil
  Store.char.manual[id] = state
  R.Schedule(true)
end
function R.SetSetting(key, value)
  Store.account.settings[key] = value
  if key == "preset" or key == "scope" or key == "maxSteps" or key == "logReserve" then R.Schedule(false) else R.Schedule(true) end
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

local HELP = {
  "/bbq - open or close the quest window",
  "/bbq next - print the next steps",
  "/bbq why <id> - state of a quest and why",
  "/bbq preset strict|balanced|travel",
  "/bbq scope zone|continent|all",
  "/bbq include <kind> on|off  (dungeon raid group pvp repeatable seasonal event profession reputation)",
  "/bbq ignore|restore <id>",
  "/bbq done|notdone|clear <id> - your own completion mark",
  "/bbq source auto|questiedb|packaged - where quest records come from",
  "/bbq suggest - zones worth going to next;  /bbq suggest <n> - route there;  /bbq suggest stop",
  "/bbq frame on|off - the next-step frame;  /bbq minimap on|off - the minimap button",
  "/bbq refresh | validate | reset | undo | errors",
  "/bbq import questwarden",
}

-- Switch the quest-record source and rebuild the model (the evaluation follows).
function R.SetSource(src)
  Store.account.settings.dataSource = src
  R.ReloadModel()
end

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
  if sub == "source" and (arg == "auto" or arg == "questiedb" or arg == "packaged") then
    R.SetSource(arg)
    local m = R.model and R.model:Meta()
    msg(string.format(L["Quest data: %s (%d quests)."], R.source == "questiedb" and L["installed QuestieDB"] or L["packaged copy"],
      m and m.counts and m.counts.quests or 0) .. (R.sourceNote and (" " .. R.sourceNote) or ""))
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
  elseif sub == "scope" and (arg == "zone" or arg == "continent" or arg == "all") then
    R.SetSetting("scope", arg); msg(L["Route scope: "] .. arg)
  elseif sub == "include" and BBQ.KIND_TEXT[arg or ""] and (arg2 == "on" or arg2 == "off") then
    R.SetInclude(arg, arg2 == "on"); msg(BBQ.KIND_TEXT[arg] .. ": " .. arg2)
  elseif (sub == "ignore" or sub == "restore") and id then
    R.SetIgnored(id, sub == "ignore"); msg(questLabel(id) .. ": " .. sub)
  elseif (sub == "done" or sub == "notdone") and id then
    R.SetManual(id, sub); msg(questLabel(id) .. ": " .. L["marked by you"])
  elseif sub == "clear" and id then
    R.SetManual(id, nil); msg(questLabel(id) .. ": " .. L["your mark removed"])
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
