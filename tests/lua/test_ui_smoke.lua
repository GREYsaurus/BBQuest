-- needs: QuestieDB
-- loads every file of BBQuest.toc in order against a mock client where every frame method exists and does nothing. shows
-- they load, wire up and run without Lua errors. says nothing about layout or the real API, that needs the game
-- (docs/BBQUEST_TESTING.md)
local BBQ = NS.BBQ

-- mock client
local NUM = { GetWidth = 400, GetHeight = 300, GetStringHeight = 12, GetStringWidth = 50, GetVerticalScrollRange = 0,
              GetEffectiveScale = 1, GetCanvasScale = 1, GetFrameLevel = 5 }
local frames = {}
local function mock(kind)
  local obj = { _kind = kind, _scripts = {}, _shown = true, _events = {} }
  return setmetatable(obj, { __index = function(t, k)
    if k == "SetScript" then return function(self, ev, fn) self._scripts[ev] = fn end end
    if k == "HookScript" then
      return function(self, ev, fn)
        local old = self._scripts[ev]
        self._scripts[ev] = old and function(...)
          old(...)
          fn(...)
        end or fn
      end
    end
    if k == "SetBackdropBorderColor" then return function(self, r, g, b) rawset(self, "_border", { r, g, b }) end end
    if k == "SetBackdropColor" then return function(self, r, g, b, a) rawset(self, "_back", { r, g, b, a }) end end
    if k == "SetTextColor" then return function(self, r, g, b) rawset(self, "_color", { r, g, b }) end end
    if k == "SetColorTexture" then return function(self, r, g, b, a) rawset(self, "_fill", { r, g, b, a }) end end
    if k == "GetScript" then return function(self, ev) return self._scripts[ev] end end
    if k == "RegisterEvent" then return function(self, ev) self._events[ev] = true end end
    if k == "UnregisterEvent" then return function(self, ev) self._events[ev] = nil end end
    if k == "Show" then return function(self)
      self._shown = true
      if self._scripts.OnShow then self._scripts.OnShow(self) end
    end end
    if k == "Hide" then return function(self) self._shown = false end end
    if k == "SetShown" then return function(self, v)
      if v then
        self:Show()
      else
        self:Hide()
      end
    end end
    if k == "IsShown" or k == "IsVisible" or k == "IsEnabled" then return function(self) return self._shown end end
    if k == "SetText" then return function(self, s) self._text = s end end
    if k == "GetText" then return function(self) return self._text end end
    if k == "SetAttribute" then return function(self, a, v)
      local t = rawget(self, "_attr") or {}
      rawset(self, "_attr", t)
      t[a] = v
    end end
    if k == "GetAttribute" then return function(self, a)
      local t = rawget(self, "_attr")
      return t and t[a]
    end end
    if k == "GetPoint" then return function() return "TOP", nil, "TOP", 0, 0 end end
    if k == "GetCenter" then return function() return 100, 100 end end
    if k == "GetFont" then return function() return nil end end
    if NUM[k] then return function() return NUM[k] end end
    if k:find("^Create") or k == "GetFontString" then return function(self) return mock(k) end end
    if k:find("^Get") then return function() return nil end end
    return function() end
  end })
end
function CreateFrame(kind, name, parent, template)
  local f = mock(kind)
  if template and template:find("ScrollFrame") then f.ScrollBar = mock("Slider") end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent, Minimap, GameTooltip = mock("Frame"), mock("Frame"), mock("GameTooltip")
WorldMapFrame = mock("Frame")
WorldMapFrame.ScrollContainer = mock("Frame")
WorldMapFrame.ScrollContainer.Child = mock("Frame")
WorldMapFrame:Hide()
local shownMap = 1411
WorldMapFrame.GetMapID = function() return shownMap end
WorldMapFrame.SetMapID = function(_, id) shownMap = id end
function ToggleWorldMap() WorldMapFrame:Show() end
function hooksecurefunc() end
UISpecialFrames = {}
SlashCmdList = {}
local messages = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) messages[#messages + 1] = s end }
function GetCursorPosition() return 0, 0 end
C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return mock("Ticker") end }
function UnitRace() return "Orc", "Orc", 2 end
function UnitClass() return "Warrior", "WARRIOR", 1 end
function UnitLevel() return 1 end
function UnitFactionGroup() return "Horde" end
function UnitName() return "Tester" end
function GetRealmName() return "Realm" end
function GetItemCount() return 0 end
local SKILLS = { { "Professions", true, true }, { "Mining", false, false, 75 }, { "Secondary Skills", true, true },
                 { "Fishing", false, false, 10 }, { "Weapon Skills", true, true }, { "Axes", false, false, 12 } }
function GetNumSkillLines() return #SKILLS end
function GetSkillLineInfo(i)
  local l = SKILLS[i]
  return l[1], l[2], l[3], l[4]
end
function debugprofilestop() return os.clock() * 1000 end
MAX_QUESTLOG_QUESTS = 20
local LOG = {}
function GetNumQuestLogEntries() return #LOG end
function GetQuestLogTitle(i)
  local e = LOG[i]
  return e.title, 1, e.group, false, false, e.failed and -1 or e.complete and 1 or nil, nil, e.id
end
function GetNumQuestLeaderBoards(i) return #LOG[i].obj end
function GetQuestLogLeaderBoard(j, i)
  local o = LOG[i].obj[j]
  return o[1], "monster", o[2]
end
local flagged = {}
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return flagged[id] == true end }
-- the installed QuestieDB is loaded offline (tests/questiedb_env.py, which also provides its C_AddOns metadata);
-- BB Quest's own version is added on top
local qdbAddOns = C_AddOns or {}
C_AddOns = setmetatable({
  GetAddOnMetadata = function(name, key)
    if name == "BBQuest" and key == "Version" then return "test" end
    return qdbAddOns.GetAddOnMetadata and qdbAddOns.GetAddOnMetadata(name, key)
  end,
}, { __index = qdbAddOns })
C_Map = { GetBestMapForUnit = function() return 1411 end,
          GetPlayerMapPosition = function() return { GetXY = function() return 0.433, 0.685 end } end }

-- QuestieDB's GetLibQuestieDB, noting who asks for which contract
local qdbAsked, realGetLib = {}, GetLibQuestieDB
if realGetLib then
  GetLibQuestieDB = function(contract, name, ...)
    qdbAsked[#qdbAsked + 1] = { contract, name }
    return realGetLib(contract, name, ...)
  end
end

-- load every file of the TOC that the runner has not loaded yet (it loads Core/ and Data/ForeverOverrides.lua)
local loaded = {}
for line in io.lines(ROOT .. "/BBQuest/BBQuest.toc") do
  local f = line:gsub("\r", ""):gsub("\\", "/")
  if f ~= "" and not f:find("^#") and not f:find("^Core/") and f ~= "Data/ForeverOverrides.lua" then
    LoadAddonFile(f)
    loaded[#loaded + 1] = f
  end
end
local R = BBQ.Runtime
R.SLICE_MS = 0 -- plan at once here, so each check sees the route its event made (the slice test turns it on)

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end
local function slash(s) SlashCmdList.BBQUEST(s) end

T("every TOC file loads standalone", function()
  H.ok(#loaded >= 12, "files loaded: " .. #loaded)
  H.ok(R and BBQ.QuestPanel and BBQ.MapPins and BBQ.NextAction and NS.UI.Toggle, "modules present")
  H.ok(SlashCmdList.BBQUEST and SLASH_BBQUEST1 == "/bbq", "slash command registered")
  H.ok(BBQuestQuestData and BBQuestQuestData.maps and BBQuestQuestData.travel and BBQuestQuestData.timers, "geometry is part of the addon")
  H.eq(BBQuestQuestData.quests, nil, "BB Quest ships no quest records")
  H.eq(#NS.DUNGEON_QUESTS > 30, true, "dungeon table")
end)

T("login creates saved variables, reads QuestieDB and plans a route", function()
  -- keys 0.1.0 (the OneForAll-hosted build) left in the account table must not be misread
  BBQuestDB = { window = { height = 500, alpha = 0.9 }, minimap = 7 }
  fire("ADDON_LOADED", "BBQuest")
  H.ok(type(BBQuestDB) == "table" and type(BBQuestCharDB) == "table", "saved variables created")
  H.eq(BBQuestDB.window.height, 500, "0.1.0 keys left alone")
  -- QuestieDB comes from GetLibQuestieDB (contract 6, by name), not the LibQuestieDB global, which is going away
  H.ok(realGetLib ~= nil, "the installed QuestieDB has GetLibQuestieDB")
  H.eq(#qdbAsked, 1, "asked once")
  H.eq(qdbAsked[1] and qdbAsked[1][1], 6, "contract 6")
  H.eq(qdbAsked[1] and qdbAsked[1][2], "BBQuest", "by the addon's name")
  local global = LibQuestieDB
  LibQuestieDB = nil
  fire("PLAYER_LOGIN")
  LibQuestieDB = global
  H.ok(R.model, "model built: " .. tostring(R.dataError))
  H.eq(R.source, "questiedb", "quest records from QuestieDB")
  H.ok(R.route and #R.route.steps > 0, "route planned")
  H.eq(R.route.steps[1].key, "pickup:4641", "first step: Your Place In The World")
  H.ok(BBQ.NextAction.frame and BBQ.NextAction.frame.text._text:find("Your Place"), "next-step frame shows it")
  H.ok(NS.UI.minimapButton, "minimap button created")
end)

T("quest events update the route", function()
  LOG = { { id = 4641, title = "Your Place In The World", complete = true, obj = {} } }
  fire("QUEST_ACCEPTED", 4641)
  H.eq(R.route.steps[1].key, "turnin:4641", "after accepting: turn in")
  fire("QUEST_TURNED_IN", 4641)
  flagged[4641] = true
  LOG = {}
  fire("QUEST_REMOVED", 4641)
  H.eq(BBQuestCharDB.completionist.observed[4641] ~= nil, true, "turn-in observed")
  H.eq(BBQuestCharDB.completionist.abandoned[4641], nil, "a turn-in is not an abandon")
  H.ok(R.route.steps[1].key ~= "turnin:4641" and R.route.steps[1].key ~= "pickup:4641", "route moved on: " .. R.route.steps[1].key)
end)

T("window opens with the quest panel and every view renders", function()
  slash("")
  H.ok(NS.UI.frame and NS.UI.frame._shown, "window shown by /bbq")
  H.ok(NS.UI.panel, "panel built inside the window")
  for _ = 1, 5 do NS.UI.panel:Refresh() end
  slash("")
  H.eq(NS.UI.frame._shown, false, "second /bbq closes it")
  H.ok(H.contains(UISpecialFrames, "BBQuestFrame"), "Escape closes it")
end)

T("commands run (new and old forms)", function()
  for _, c in ipairs({ "next", "why 788", "preset strict", "scope continent", "include dungeon on", "ignore 788", "restore 788",
                       "done 788", "clear 788", "validate", "refresh", "reset", "undo", "help", "import questwarden",
                       "frame off", "frame on", "minimap off", "minimap on", "errors", "quests next", "Quests Preset Balanced",
                       "source packaged", "source auto", "nonsense" }) do
    slash(c)
  end
  H.eq(BBQ.Store.Settings().preset, "balanced", "preset set (case-insensitive, old 'quests' prefix)")
  H.eq(BBQuestDB.ui.minimap.hide, false, "minimap button back on")
  H.ok(#messages > 15, "messages printed")
  H.eq(#NS.errors, 0, "no captured errors: " .. (NS.errors[1] and NS.errors[1].err or ""))
end)

T("map pins place markers only for the shown map", function()
  BBQ.Store.account.settings.pins = true
  WorldMapFrame:Show()
  shownMap = 1411
  BBQ.MapPins.Refresh()
  local shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do
    if p._shown then shown = shown + 1 end
  end
  H.ok(shown > 0, "markers on Durotar")
  shownMap = 1429
  BBQ.MapPins.Refresh()
  shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do
    if p._shown then shown = shown + 1 end
  end
  H.eq(shown, 0, "none on Elwynn Forest")
end)

T("show on map opens the map there with one target marker", function()
  WorldMapFrame:Hide()
  NS.ShowOnMap({ mapID = 1411, x = 42.1, y = 67.3, name = "Kaltunk" })
  H.ok(WorldMapFrame._shown, "world map opened")
  H.eq(shownMap, 1411, "on the target's map")
  H.ok(BBQ.MapPins.targetPin and BBQ.MapPins.targetPin._shown, "target marker shown")
  shownMap = 1429
  BBQ.MapPins.Refresh()
  H.eq(BBQ.MapPins.targetPin._shown, false, "not on another map")
end)

T("zone suggestions: commands, heading for a zone, and the frame when nothing is left", function()
  slash("suggest")
  local list = R.Suggestions()
  H.ok(#list > 0, "suggestions for the orc in Durotar")
  slash("suggest 1")
  local target = BBQuestCharDB.completionist.targetZone
  H.eq(target, list[1].map, "heading for the first suggestion")
  H.ok(R.scopeMaps and R.scopeMaps[target] and R.scopeMaps[1411], "route covers here and there")
  slash("suggest stop")
  H.eq(BBQuestCharDB.completionist.targetZone, nil, "stopped")
  -- nothing left here: the frame suggests the next zone and "Go there" heads for it
  R.route = { steps = {}, notes = {}, keys = {}, waitingForRoom = 0 }
  BBQ.NextAction.Refresh(R.route)
  local f = BBQ.NextAction.frame
  H.ok(BBQ.NextAction.cur.zone and f.text._text:find("Next zone"), "frame suggests: " .. tostring(f.text._text))
  H.eq(f.skip._text, "Go there", "button relabelled")
  local zone = BBQ.NextAction.cur.zone
  f.skip._scripts.OnClick(f.skip)
  H.eq(BBQuestCharDB.completionist.targetZone, zone.map, "Go there heads for it")
  -- arriving there ends the detour
  R.ScopeMaps({ map = zone.map, x = 50, y = 50 })
  H.eq(BBQuestCharDB.completionist.targetZone, nil, "cleared on arrival")
  H.eq(#NS.errors, 0, "no captured errors: " .. (NS.errors[1] and NS.errors[1].err or ""))
end)

T("hidden quests: Questie's live list when Questie is loaded, else the snapshot", function()
  local set, src = R.HiddenQuests()
  H.ok(set[60860] and src:find("snapshot"), "snapshot without Questie: " .. src)
  QuestieLoader = { ImportModule = function(_, name)
    if name == "QuestieCorrections" then return { hiddenQuests = { [111] = true, [222] = "HIDE_ON_MAP" } } end
  end }
  set, src = R.HiddenQuests()
  H.eq(src, "Questie's list", "live list used")
  H.ok(set[111] and not set[222] and not set[60860], "only `true` entries, from Questie itself")
  -- Scourge Invasion quests: Questie keeps them apart and hides them while the invasion is not active
  H.ok(set[9265] == nil, "no invasion list given, nothing added")
  local invasionOn = false
  QuestieLoader = { ImportModule = function(_, name)
    if name == "QuestieCorrections" then return { hiddenQuests = { [111] = true } } end
    if name == "QuestieQuestBlacklist" then return { InvasionQuests = { [9265] = true } } end
    if name == "ContentPhases" then return { IsInvasionActive = { [1] = invasionOn } } end
    if name == "Expansions" then return { Current = 1 } end
  end }
  set = R.HiddenQuests()
  H.ok(set[9265] and set[111], "invasion not active: its quests are hidden")
  invasionOn = true
  set = R.HiddenQuests()
  H.ok(not set[9265] and set[111], "invasion active: its quests are offered")
  H.ok(("," .. table.concat(NS.HIDDEN_QUESTS.ids, ",") .. ","):find(",9265,", 1, true), "the snapshot hides 9265 too")
  QuestieLoader = { ImportModule = function() error("not initialised") end }
  set, src = R.HiddenQuests()
  H.ok(set[60860], "a failing Questie falls back to the snapshot")
  QuestieLoader = nil
end)

T("hidden quests: Questie's list replaces the snapshot once Questie finishes starting up", function()
  H.ok(R.EnsureData(), "model built")
  local model = R.model
  local savedHidden, savedSource, savedLive, savedR = model.hidden, model.hiddenSource, model.hiddenLive, R.hiddenSource
  local savedTimer = C_Timer.NewTicker
  -- at login Questie is loaded but its startup stage has not filled the list yet
  local qc = { hiddenQuests = {} }
  QuestieLoader = { ImportModule = function(_, name)
    if name == "QuestieCorrections" then return qc end
  end }
  local _, src0 = R.HiddenQuests()
  model.hidden, model.hiddenSource, model.hiddenLive, R.hiddenSource = R.HiddenQuests()
  model.hiddenLive = false
  H.ok(src0:find("snapshot") and model:IsHidden(60860), "the snapshot stands in at first: " .. src0)
  local tick
  C_Timer.NewTicker = function(_, fn)
    tick = fn
    return { Cancel = function() tick = nil end }
  end
  R.hiddenTicker = nil
  R.WatchHidden()
  H.ok(tick, "a check is scheduled while Questie is still starting")
  tick({ Cancel = function() tick = nil end })
  H.ok(not model.hiddenLive, "still the snapshot while Questie's list is empty")
  -- Questie's startup stage ran
  qc.hiddenQuests = { [111] = true }
  tick({ Cancel = function() tick = nil end })
  H.eq(model.hiddenSource, "Questie's list", "the model switched to Questie's list")
  H.eq(R.hiddenSource, "Questie's list", "the Settings page shows Questie's list")
  H.ok(model:IsHidden(111) and not model:IsHidden(60860), "Questie's ids are used, the snapshot's are gone")
  H.eq(R.hiddenTicker, nil, "the checks stop")
  C_Timer.NewTicker, QuestieLoader = savedTimer, nil
  model.hidden, model.hiddenSource, model.hiddenLive, R.hiddenSource = savedHidden, savedSource, savedLive, savedR
  R.Schedule(true, "test: back to the snapshot") -- evaluate again, without the test's Questie list
end)

T("errands pin when they reach step 1 and unpin when the planner stops offering them", function()
  local c = BBQuestCharDB.completionist
  local saved = c.pinnedErrands
  c.pinnedErrands = nil
  R.PinErrands({ steps = { { kind = "pickup", key = "pickup:1", now = true }, { kind = "flight", key = "flight:25", now = true } } })
  H.eq(c.pinnedErrands, nil, "an errand at step 2 is not pinned")
  R.PinErrands({ steps = { { kind = "flight", key = "flight:25", now = true }, { kind = "sethearth", key = "inn:1", now = true } } })
  H.ok(c.pinnedErrands and c.pinnedErrands["flight:25"] and not c.pinnedErrands["inn:1"], "step 1 errand pinned")
  R.PinErrands({ steps = { { kind = "pickup", key = "pickup:1", now = true }, { kind = "flight", key = "flight:25", now = true } } })
  H.ok(c.pinnedErrands["flight:25"], "stays pinned wherever it is")
  R.PinErrands({ steps = { { kind = "pickup", key = "pickup:1", now = true } } })
  H.eq(c.pinnedErrands, nil, "no longer offered (done or skipped): unpinned")
  c.pinnedErrands = saved
end)

T("show giver on map picks the giver nearest to you, not the first listed", function()
  local pts = { { map = 1455, x = 18.1, y = 51.5, who = "Innkeeper Firebrew" }, { map = 1411, x = 52, y = 41, who = "Near innkeeper" } }
  R.pos = { map = 1411, x = 50, y = 40 }
  H.eq(BBQ.NearestPoint(pts).who, "Near innkeeper", "same map wins")
  R.pos = { map = 1454, x = 50, y = 50 } -- Orgrimmar: Durotar is on this continent, Ironforge is not
  H.eq(BBQ.NearestPoint(pts).who, "Near innkeeper", "same continent wins")
  R.pos = nil
  H.eq(BBQ.NearestPoint(pts).who, "Innkeeper Firebrew", "no position: first listed")
end)

T("a quest started from an item: details say where the item comes from, and the step has its own label", function()
  local q
  for _, id in ipairs(R.model:QuestIds()) do
    local rec = R.model:Quest(id)
    local item = R.model:StarterItem(rec)
    if item then
      local src = BBQ.Objectives.ItemSource(R.model, item, rec.level)
      if #src.droppers > 0 and #src.points > 0 and src.allDroppers <= BBQ.Objectives.WORLD_DROP then
        q = rec
        break
      end
    end
  end
  H.ok(q, "fallback data has an item-started quest with a known dropper")
  NS.UI.Open()
  H.ok(BBQ.QuestPanel.Select, "panel created")
  BBQ.QuestPanel.Select(q.id)
  R.pos = { map = 1411, x = 50, y = 50 }
  local step = { kind = "getitem", quests = { q.id }, starter = R.model:StarterItem(q), loc = { map = 1411, x = 50, y = 50 }, why = {},
    source = { npcs = { { name = "Test Mob", rank = 0 } }, objects = {} }, now = true, index = 1, key = "getitem:" .. q.id }
  H.ok(BBQ.Planner.StepText(R.model, step):find("kill Test Mob", 1, true), "step text")
end)

T("a flight master's map records discovered flight points, and travel then flies", function()
  BBQ.Store.char.flights = {}
  R.travel = nil
  GetTaxiMapID = function() return 1414 end
  -- Crossroads (25) and Orgrimmar (23) discovered; Thunder Bluff (22) shown but not reachable
  C_TaxiMap = { GetAllTaxiNodes = function() return {
    { nodeID = 25, state = 0 }, { nodeID = 23, state = 1 }, { nodeID = 22, state = 2 } } end }
  H.eq(R.ReadFlights(), 2, "two new points")
  H.ok(BBQ.Store.char.flights[25] and BBQ.Store.char.flights[23] and not BBQ.Store.char.flights[22], "only the reachable ones")
  H.eq(R.ReadFlights(), 0, "nothing new the second time")
  H.eq(R.FlightCount(), 2, "count")
  -- Crossroads (The Barrens) to the middle of Orgrimmar: flown now
  local y, label = R.Travel():Cost({ map = 1413, x = 51.5, y = 30.5 }, { map = 1454, x = 50, y = 60 })
  H.ok(y and label:find("fly Crossroads to Orgrimmar", 1, true), "Crossroads -> Orgrimmar: " .. tostring(label))
  -- the older name-based API
  C_TaxiMap = nil
  BBQ.Store.char.flights = {}
  NumTaxiNodes = function() return 2 end
  TaxiNodeName = function(i) return ({ "Crossroads, The Barrens", "Orgrimmar, Durotar" })[i] end
  TaxiNodeGetType = function(i) return ({ "CURRENT", "REACHABLE" })[i] end
  H.eq(R.ReadFlights(), 2, "two points by name")
  H.ok(BBQ.Store.char.flights[25] and BBQ.Store.char.flights[23], "names matched to node ids")
  -- switching flights off falls back to walking
  R.SetSetting("flights", false)
  local y2, l2 = R.Travel():Cost({ map = 1413, x = 51.5, y = 30.5 }, { map = 1454, x = 50, y = 60 })
  H.ok(not l2:find("fly"), "flights off: " .. tostring(l2))
  H.ok(not y2 or y2 > y, "walking costs more")
  -- and the route has no flying (walking everywhere); the reminders to pick up flight points you pass are their own
  -- switch and stay on (a player who walks everywhere to save the gold still collects them)
  R.dirty = true
  R.Update()
  for _, s in ipairs(R.route.steps) do
    local text = BBQ.Planner.StepText(R.model, s)
    H.ok(not text:lower():find("fly ", 1, true), "flights off, no flying: " .. text)
  end
  local nodes, known = R.FlightErrands()
  H.ok(nodes and #nodes > 0 and known and known[25], "flying off: flight points still to pick up are suggested")
  R.SetSetting("flightPoints", false)
  nodes = R.FlightErrands()
  H.no(nodes, "flight point reminders off: none")
  R.SetSetting("flights", true)
  H.no(R.FlightErrands(), "reminders off with flying on: still none")
  R.SetSetting("flightPoints", true)
  H.ok(R.FlightErrands(), "both on")
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  local row
  for _, f in ipairs(frames) do
    local l = rawget(f, "left")
    if f._shown and l and l._text == "Flight point reminders" then row = f end
  end
  H.ok(row, "a switch on the Settings page")
  row._scripts.OnClick(row, "LeftButton")
  H.eq(BBQ.Store.Settings().flightPoints, false, "click: off")
  row._scripts.OnClick(row, "LeftButton")
  H.eq(BBQ.Store.Settings().flightPoints, true, "click: on")
  R.SetSetting("flights", true)
  NumTaxiNodes, TaxiNodeName, TaxiNodeGetType, GetTaxiMapID = nil, nil, nil, nil
  H.note(string.format("Crossroads -> Orgrimmar: %d yd flying (%s), %s walking", y, label, tostring(y2 and math.floor(y2))))
end)

T("report a problem: a text about the quest, without the character's name", function()
  R.Update()
  R.pos = { map = 1411, x = 43.5, y = 68.2 }
  local step = R.route and R.route.steps[1]
  H.ok(step, "a route to report on")
  local id = step.quests[1]
  local text = R.ReportText()
  H.ok(text:find("Quest: " .. R.model:Quest(id).name .. " (" .. id .. ")", 1, true), "defaults to the next step's quest:\n" .. text)
  H.ok(text:find("Route step 1: ", 1, true), "names the step")
  H.ok(text:find("You: Durotar (1411) 43.5, 68.2", 1, true), "where you stand")
  H.ok(text:find("What looks wrong: ", 1, true), "ends with a prompt")
  -- the quest state, to plan the route again offline (quest numbers only)
  local snap = BBQ.Snapshot.Decode(text)
  H.ok(snap, "a quest state line:\n" .. text)
  local done = 0
  for _, st in pairs(R.eval.state) do
    if st == "completed" then done = done + 1 end
  end
  H.eq(#snap.done, done, "every completed quest")
  local inLog = 0
  for _ in pairs(R.progress.log or {}) do inLog = inLog + 1 end
  H.eq(#snap.log, inLog, "the quest log")
  H.eq(snap.pos.map, 1411, "where you stand")
  H.eq(snap.level, UnitLevel("player"), "level")
  local name = UnitName and UnitName("player")
  if name then H.no(text:find(name, 1, true), "no character name") end
  local t2 = R.ReportText(60860)
  -- hidden by Questie: "Not offered in this game", or, since QuestieDB files it under a world event (2026-11-28),
  -- "Its world event is not running now"
  H.ok(t2:find("(60860)", 1, true) and (t2:find("Not offered in this game", 1, true)
    or t2:find("Its world event is not running now", 1, true)), "any quest, with its state:\n" .. t2)
  local texts, mkText = {}, NS.UI.W.Text
  NS.UI.W.Text = function(...)
    local t = mkText(...)
    texts[#texts + 1] = t
    return t
  end
  BBQ.Command("report")
  NS.UI.W.Text = mkText
  H.ok(_G.BBQuestReport and _G.BBQuestReport:IsShown(), "the popup opens")
  -- where to paste it: the Discord first (the main place for reports since 2026-12-02)
  local hint
  for _, t in ipairs(texts) do
    local s = rawget(t, "_text")
    if s and s:find("Ctrl+C", 1, true) then hint = s end
  end
  H.ok(hint and hint:find("#bug-reports on the guide's Discord (discord.gg/2e2tkJx5k5)", 1, true), "hint names the Discord:\n" .. tostring(hint))
  BBQ.Command("report 60860")
  H.note(t2)
end)

T("Join our Discord: a blurple button on the Settings page only, a window with the link to copy, /bbq discord", function()
  NS.UI.Open()
  BBQ.QuestPanel.SetView("route")
  local d = NS.UI.panel.discord
  H.ok(d, "the Settings page has a Discord button")
  H.no(d:IsShown(), "not on the route page")
  BBQ.QuestPanel.SetView("settings")
  H.ok(d:IsShown(), "shown on the Settings page")
  H.eq(rawget(d.label, "_text"), "Join our Discord", "its label")
  d._scripts.OnClick(d)
  local w = _G.BBQuestDiscord
  H.ok(w and w:IsShown(), "the click opens the link window")
  H.eq(w.edit:GetText(), "https://discord.gg/2e2tkJx5k5", "the invite link, ready to copy")
  w.edit._scripts.OnTextChanged(w.edit, true)
  H.eq(w.edit:GetText(), "https://discord.gg/2e2tkJx5k5", "typing cannot change it")
  w:Hide()
  BBQ.Command("discord")
  H.ok(w:IsShown(), "/bbq discord opens it too")
  H.ok(messages[#messages]:find("discord.gg/2e2tkJx5k5", 1, true), tostring(messages[#messages]))
  BBQ.QuestPanel.SetView("route")
  H.no(d:IsShown(), "hidden again away from Settings")
  w:Hide()
end)

T("Discord announcement: once per account at login, never again once closed; after combat; not with the setup wizard", function()
  local Store, UI = BBQ.Store, NS.UI
  local setup = Store.char.setup
  Store.account.discordSeen = nil
  -- the setup wizard is due on this character: it comes first, the announcement waits for a later login
  Store.char.setup = nil
  H.no(UI.DiscordAnnounceDue(), "not with the setup wizard")
  H.no(UI.MaybeAnnounceDiscord(), "nothing shown")
  Store.char.setup = setup or true
  H.ok(UI.DiscordAnnounceDue(), "due for someone already using the addon")
  -- in combat: waits for combat to end
  local lockdown = InCombatLockdown
  InCombatLockdown = function() return true end
  H.no(UI.MaybeAnnounceDiscord(), "not in combat")
  local waiter
  for _, f in ipairs(frames) do
    if f._events and f._events.PLAYER_REGEN_ENABLED and f._scripts.OnEvent then waiter = f end
  end
  H.ok(waiter, "waits for combat to end")
  InCombatLockdown = function() return false end
  waiter._scripts.OnEvent(waiter, "PLAYER_REGEN_ENABLED")
  InCombatLockdown = lockdown
  local w = _G.BBQuestDiscord
  H.ok(w and w:IsShown(), "shown once combat ends")
  H.ok(w.hint:GetText():find("has a Discord now", 1, true) and w.hint:GetText():find("shows only once", 1, true), w.hint:GetText())
  H.eq(w.done:GetText(), "Got it", "its button")
  H.eq(w.edit:GetText(), "https://discord.gg/2e2tkJx5k5", "the link, ready to copy")
  H.no(Store.account.discordSeen, "not remembered while still open")
  w.done._scripts.OnClick(w.done)
  if w._scripts.OnHide then w._scripts.OnHide(w) end
  H.no(w:IsShown(), "Got it closes it")
  H.ok(Store.account.discordSeen, "remembered for the account")
  H.no(UI.DiscordAnnounceDue(), "never due again")
  H.no(UI.MaybeAnnounceDiscord(), "and never shown again")
  -- the plain window afterwards has its normal text and button, and closing it remembers nothing new
  UI.ShowDiscord()
  H.ok(w.hint:GetText():find("^Bug reports"), w.hint:GetText())
  H.eq(w.done:GetText(), "Close", "its button")
  w:Hide()
end)

T("gamepad mode: the Discord and report windows do not take the keyboard focus, so the controller keeps working", function()
  -- players on WoW Forever's gamepad mode had to reload after a window popped up: a focused text
  -- box takes every key and controller button, and a controller has no Escape to let go of it
  local UI = NS.UI
  local savedPad = C_GamePad
  local function opened(show, edit)
    local focused, mouse = false, nil
    rawset(edit, "SetFocus", function() focused = true end)
    rawset(edit, "EnableMouse", function(_, v) mouse = v end)
    show()
    return focused, mouse
  end
  UI.ShowDiscord()
  local w = _G.BBQuestDiscord
  w:Hide()
  C_GamePad = { IsEnabled = function() return false end }
  local focused, mouse = opened(function() UI.ShowDiscord() end, w.edit)
  H.ok(focused, "keyboard and mouse: the link is selected for Ctrl+C")
  H.ok(mouse ~= false, "and can be clicked")
  w:Hide()
  -- gamepad mode on, but no controller connected: mouse and keyboard, so selected for Ctrl+C (the report text used to
  -- be left unselected with gamepad mode on)
  C_GamePad = { IsEnabled = function() return true end, GetActiveDeviceID = function() return nil end }
  focused = opened(function() UI.ShowDiscord() end, w.edit)
  H.ok(focused, "gamepad mode on, no controller: selected")
  w:Hide()
  -- a device connected but no controller input since the reload (seen in game: device 5, no event): selected
  C_GamePad.GetActiveDeviceID = function() return 5 end
  focused = opened(function() UI.ShowDiscord() end, w.edit)
  H.ok(focused, "a device but no controller input: selected")
  w:Hide()
  -- the controller's virtual cursor on: in use
  local savedCursor = IsGamePadCursorControlEnabled
  IsGamePadCursorControlEnabled = function() return true end
  focused = opened(function() UI.ShowDiscord() end, w.edit)
  H.no(focused, "the virtual cursor on: no focus")
  w:Hide()
  IsGamePadCursorControlEnabled = savedCursor
  -- a controller connected, then the mouse used: the game says the controller is not the active input
  C_GamePad.GetActiveDeviceID = function() return 1 end
  fire("GAME_PAD_ACTIVE_CHANGED", false)
  focused = opened(function() UI.ShowDiscord() end, w.edit)
  H.ok(focused, "controller connected but the mouse in use: selected")
  w:Hide()
  fire("GAME_PAD_ACTIVE_CHANGED", true)
  focused, mouse = opened(function() UI.ShowDiscord() end, w.edit)
  H.no(focused, "gamepad: no focus")
  H.eq(mouse, false, "and the virtual cursor cannot give it one")
  w:Hide()
  UI.ShowReport()
  local r = _G.BBQuestReport
  r:Hide()
  focused, mouse = opened(function() UI.ShowReport() end, r.edit)
  H.no(focused, "the report window too")
  H.eq(mouse, false)
  r:Hide()
  -- the report says what the game told us, so a wrong guess can be seen in the next report
  local text = R.ReportText(R.route.steps[1] and R.route.steps[1].quests[1] or 1)
  H.ok(text:find("Gamepad: controller in use yes (IsEnabled true, GamePadEnable", 1, true), text)
  H.ok(text:find("active device 1, active event true, cursor ", 1, true), text)
  C_GamePad = savedPad
end)

T("hearthstone: the inn recorded at the innkeeper, else the town's flight point; nothing while on cooldown; settings render", function()
  GetBindLocation = function() return "Crossroads" end
  GetItemCount = function(id) return id == 6948 and 1 or 0 end
  local cooling = false
  GetItemCooldown = function()
    if cooling then return 100, 3600, 1 end
    return 0, 0, 1
  end
  GetTime = function() return 200 end
  BBQ.Store.char.inn, BBQ.Store.char.pendingInn = nil, nil
  local h = R.Hearth()
  H.ok(h and h.approx and h.map == 1413, "no inn recorded: the Crossroads flight point stands in")
  BBQ.Store.char.pendingInn = { name = "Crossroads", map = 1413, x = 51.5, y = 29.8 }
  h = R.Hearth()
  H.ok(h and not h.approx and h.x == 51.5, "the recorded inn once the game agrees")
  H.eq(BBQ.Store.char.inn.name, "Crossroads", "kept")
  cooling = true
  local ready, home = R.Hearth()
  H.eq(ready, nil, "on cooldown: no hearth")
  H.eq(home.name, "Crossroads", "but the home is still known")
  cooling = false
  R.SetSetting("hearth", false)
  H.eq(R.Hearth(), nil, "switched off")
  R.SetSetting("hearth", true)
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  BBQ.QuestPanel.SetView("route")
  GetBindLocation, GetItemCount, GetItemCooldown = nil, nil, nil
end)

T("settings: route preset and scope are dropdowns; picking an entry sets it", function()
  local st = BBQ.Store.Settings()
  local oldPreset, oldScope = st.preset, st.scope
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  -- the rows with a dropdown box, by their label
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local c, l = rawget(f, "choice"), rawget(f, "left")
      if c and c._shown and l and l._text == label then return f end
    end
  end
  local presetRow, scopeRow = rowOf("Route preset"), rowOf("Route scope")
  H.ok(presetRow and scopeRow, "two dropdown rows")
  H.eq(presetRow.choice.label._text, BBQ.Score.PRESET_TEXT[st.preset], "the box shows the chosen preset")
  presetRow._scripts.OnClick(presetRow, "LeftButton")
  local menu = _G.BBQuestMenu
  H.ok(menu and menu._shown, "the list opens")
  H.eq(#menu.buttons >= 3 and menu.buttons[3].value, "travel", "three presets listed")
  menu.buttons[3]._scripts.OnClick(menu.buttons[3])
  H.eq(st.preset, "travel", "picked")
  H.no(menu._shown, "the list closes after a pick")
  scopeRow = rowOf("Route scope")
  scopeRow._scripts.OnClick(scopeRow, "LeftButton")
  H.ok(menu._shown, "the scope list opens")
  scopeRow._scripts.OnClick(scopeRow, "LeftButton")
  H.no(menu._shown, "clicking the row again closes it")
  scopeRow._scripts.OnClick(scopeRow, "LeftButton")
  local zone
  for _, b in ipairs(menu.buttons) do
    if b._shown and b.value == "zone" then zone = b end
  end
  zone._scripts.OnClick(zone)
  H.eq(st.scope, "zone", "scope picked")
  R.SetSetting("preset", oldPreset)
  R.SetSetting("scope", oldScope)
  BBQ.QuestPanel.SetView("route")
end)

T("books page: books only mode switch and the hand-in count dropdown (10 to 15)", function()
  local st = BBQ.Store.Settings()
  local oldOn, oldAt = st.booksOnly, st.booksAt
  NS.UI.Open()
  BBQ.QuestPanel.SetView("books")
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local l = rawget(f, "left")
      if f._shown and l and l._text == label then return f end
    end
  end
  local mode = rowOf("Books only mode")
  H.ok(mode, "the books only switch")
  mode._scripts.OnClick(mode, "LeftButton")
  H.eq(st.booksOnly, not oldOn, "switched")
  local at = rowOf("Hand them in at")
  H.ok(at and rawget(at, "choice") and at.choice._shown, "the count is a dropdown")
  H.eq(at.choice.label._text, "10 books", "10 by default")
  at._scripts.OnClick(at, "LeftButton")
  local menu = _G.BBQuestMenu
  local n, pick = 0, nil
  for _, b in ipairs(menu.buttons) do
    if b._shown then
      n = n + 1
      if b.value == 13 then pick = b end
    end
  end
  H.eq(n, 6, "10 to 15")
  pick._scripts.OnClick(pick)
  H.eq(st.booksAt, 13, "picked 13")
  R.SetSetting("booksOnly", oldOn)
  R.SetSetting("booksAt", oldAt)
  BBQ.QuestPanel.SetView("route")
end)

T("quests under a collapsed quest-log header still count as in the log", function()
  -- Classic lists only the expanded part of the log, but GetNumQuestLogEntries' second return counts every quest.
  -- Proof of Demise (374) sits under a collapsed header; Your Place In The World (4641) is visible.
  local oldNum, oldTitle, oldBoards = GetNumQuestLogEntries, GetQuestLogTitle, GetNumQuestLeaderBoards
  local visible = { { header = true, title = "Tirisfal Glades", collapsed = true },
                    { header = true, title = "Durotar" },
                    { id = 4641, title = "Your Place In The World" } }
  GetNumQuestLogEntries = function() return #visible, 2 end
  GetQuestLogTitle = function(i)
    local e = visible[i]
    return e.title, 1, nil, e.header or false, e.collapsed or false, nil, nil, e.id or 0
  end
  GetNumQuestLeaderBoards = function() return 1 end
  local oldLB = GetQuestLogLeaderBoard
  GetQuestLogLeaderBoard = function() return "Something slain: 0/1", "monster", false end
  local asked = 0
  C_QuestLog.IsOnQuest = function(id)
    asked = asked + 1
    return id == 374
  end
  C_QuestLog.GetQuestObjectives = function(id)
    return { { text = "Scarlet Warrior slain: 3/10", type = "monster", finished = false } }
  end
  local log = R.ReadLog()
  local byId = {}
  for _, e in ipairs(log) do byId[e.id] = e end
  H.eq(#log, 2, "both quests read")
  H.ok(byId[374] and byId[374].title == "Proof of Demise" and byId[374].complete == false, "the hidden quest, open")
  H.eq(#byId[374].objectives, 1, "its objectives from C_QuestLog")
  local n = asked
  GetNumQuestLogEntries = function() return #visible, 1 end
  R.ReadLog()
  H.eq(asked, n, "nothing hidden: no lookups")
  -- the route no longer asks to pick it up
  GetNumQuestLogEntries = function() return #visible, 2 end
  R.dirty = true
  R.Update()
  for _, s in ipairs(R.route.steps) do H.ok(s.key ~= "pickup:374", "no pickup for a quest in the log") end
  H.ok(R.Progress():InLog(374), "in the log")
  GetNumQuestLogEntries, GetQuestLogTitle, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = oldNum, oldTitle, oldBoards, oldLB
  C_QuestLog.IsOnQuest, C_QuestLog.GetQuestObjectives = nil, nil
  R.dirty = true
  R.Update()
end)

T("the quest log through C_QuestLog only (no classic calls), and by quest ID with no listing at all", function()
  local oldNum, oldTitle, oldBoards, oldLB = GetNumQuestLogEntries, GetQuestLogTitle, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard
  GetNumQuestLogEntries, GetQuestLogTitle, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = nil, nil, nil, nil
  local lines = { { title = "Tirisfal Glades", isHeader = true },
                  { title = "Proof of Demise", questID = 374 },
                  { title = "Your Place In The World", questID = 4641 } }
  C_QuestLog.GetNumQuestLogEntries = function() return #lines, 2 end
  C_QuestLog.GetInfo = function(i) return lines[i] end
  C_QuestLog.GetQuestObjectives = function(id)
    if id == 374 then return { { text = "Scarlet Insignia Ring: 4/10", type = "item", finished = false } } end
    return {}
  end
  C_QuestLog.IsComplete = function(id) return id == 4641 end
  local log = R.ReadLog()
  H.eq(R.logApi, "modern", "C_QuestLog used")
  H.eq(#log, 2, "both quests")
  local byId = {}
  for _, e in ipairs(log) do byId[e.id] = e end
  H.ok(byId[374] and not byId[374].complete and #byId[374].objectives == 1, "Proof of Demise open, 1 objective")
  H.ok(byId[4641] and byId[4641].complete, "a quest without objectives can be turned in")
  R.dirty = true
  R.Update()
  H.ok(R.Progress():InLog(374), "in the log")
  for _, s in ipairs(R.route.steps) do H.ok(s.key ~= "pickup:374", "no pickup for a quest in the log") end
  BBQ.Command("log")
  local before = #messages
  BBQ.Command("log 374")
  local said = table.concat(messages, "\n", before + 1)
  H.ok(said:find("Scarlet Insignia Ring: 4/10", 1, true) and said:find("data: ", 1, true), "objective lines and the data:\n" .. said)
  -- a work step in the next-step frame: the quest names, then one line per target with its count
  for _, s in ipairs(R.route.steps) do
    if s.kind == "work" then
      local t = BBQ.NextAction.StepText(s)
      H.ok(t:find("^Objectives for ") and t:find("\n  ", 1, true), "one line per target:\n" .. t)
      if s.key:find("374") or t:find("Proof of Demise", 1, true) then H.ok(t:find("4/10", 1, true), "count shown:\n" .. t) end
      break
    end
  end
  -- no listing API at all: found by quest ID
  C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetInfo = nil, nil
  C_QuestLog.IsOnQuest = function(id) return id == 374 end
  log = R.ReadLog()
  H.eq(R.logApi, "by quest ID", "no listing")
  H.ok(#log == 1 and log[1].id == 374 and log[1].byId, "found by ID")
  GetNumQuestLogEntries, GetQuestLogTitle, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = oldNum, oldTitle, oldBoards, oldLB
  C_QuestLog.IsOnQuest, C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete = nil, nil, nil
  R.dirty = true
  R.Update()
end)

T("use item: the next-step frame offers the quest-starting item in your bags, never changed during combat", function()
  local count, combat = 0, false
  C_Item = { GetItemCount = function(id) return id == 4881 and count or 0 end, GetItemIconByID = function() return 134939 end }
  InCombatLockdown = function() return combat end
  local step = { kind = "pickup", starter = 4881, quests = { 4641 }, key = "pickup:4641", why = {}, now = true }
  local route = { steps = { step }, keys = { step.key } }
  BBQ.NextAction.Refresh(route)
  local use = _G.BBQuestUseItem
  H.ok(use and not use:IsShown(), "not in the bags: no button")
  count = 1
  BBQ.NextAction.Refresh(route)
  H.ok(use:IsShown(), "in the bags: the button shows")
  H.eq(use:GetAttribute("type"), "item")
  H.eq(use:GetAttribute("item"), "item:4881", "uses that item")
  H.eq(R.ItemCount(4881), 1, "bag count through C_Item")
  combat, count = true, 0
  -- the frame holds a secure button, so in combat it is protected: sizing, showing or hiding it is blocked by the game
  -- (ADDON_ACTION_BLOCKED from a re-plan during a fight)
  local f = BBQ.NextAction.frame
  local blocked = {}
  f.IsProtected = function() return true end
  for _, m in ipairs({ "SetHeight", "Show", "Hide", "SetScale", "StartMoving" }) do
    local orig = f[m]
    f[m] = function(self, ...)
      if combat then blocked[#blocked + 1] = m end
      return orig(self, ...)
    end
  end
  BBQ.NextAction.Refresh(route)
  BBQ.NextAction.Refresh({ steps = { { kind = "work", quests = { 4641 }, key = "w2", why = { "a much longer note" }, cluster = { tasks = {} } } }, keys = { "w2" } })
  H.ok(use:IsShown(), "in combat: left as it is")
  H.eq(#blocked, 0, "no protected frame call in combat: " .. table.concat(blocked, ", "))
  combat = false
  f.useWait._scripts.OnEvent(f.useWait, "PLAYER_REGEN_ENABLED")
  H.ok(not use:IsShown(), "after combat: hidden")
  H.ok(f:IsShown() and not BBQ.NextAction.pendingLayout, "after combat: laid out")
  f.IsProtected, f.SetHeight, f.Show, f.Hide, f.SetScale, f.StartMoving = nil, nil, nil, nil, nil, nil
  BBQ.NextAction.Refresh({ steps = { { kind = "work", quests = { 4641 }, key = "w", why = {}, cluster = { tasks = {} } } }, keys = { "w" } })
  H.ok(not use:IsShown(), "other steps: no button")
  C_Item, InCombatLockdown = nil, nil
  R.dirty = true
  R.Update()
end)

T("TomTom is optional: only QuestieDB is required in the TOC; TomTom (or an add-on with its API) loads first when present; without it nothing breaks", function()
  local deps, opt
  for line in io.lines(ROOT .. "/BBQuest/BBQuest.toc") do
    deps = deps or line:match("^## Dependencies:%s*(.-)%s*$")
    opt = opt or line:match("^## OptionalDeps:%s*(.-)%s*$")
  end
  H.eq(deps, "QuestieDB", "required: QuestieDB only")
  H.ok(opt and opt:find("TomTom", 1, true), "TomTom among the optional ones: " .. tostring(opt))
  local saved = TomTom
  TomTom = nil
  local ok, err = pcall(BBQ.MapPins.TomTom)
  H.ok(ok, "no TomTom: the waypoint step does nothing: " .. tostring(err))
  TomTom = saved
end)

T("TomTom: the waypoint follows the step when its place moves but its key stays", function()
  local added, removed = {}, 0
  TomTom = { AddWaypoint = function(_, map, x, y, o)
    added[#added + 1] = { map, x, y, o.title }
    return #added
  end,
             RemoveWaypoint = function() removed = removed + 1 end }
  local saved, savedPos = R.route, R.pos
  R.pos = { map = 1420, x = 50, y = 50 } -- on the step's map: the arrow points straight at it
  local step = { kind = "work", key = "work:91294@1420", quests = { 4641 }, loc = { map = 1420, x = 22.7, y = 44.7 }, why = {} }
  R.route = { steps = { step }, keys = { step.key } }
  BBQ.MapPins.uidKey = nil
  BBQ.MapPins.TomTom()
  H.eq(#added, 1, "first point")
  BBQ.MapPins.TomTom()
  H.eq(#added, 1, "unchanged: not re-added")
  step.loc = { map = 1420, x = 30.0, y = 52.0 }
  BBQ.MapPins.TomTom()
  H.eq(#added, 2, "same key, new place: a new point")
  H.eq(added[2][2], 0.30, "at the new place")
  H.eq(removed, 1, "the old point removed")
  -- on another map: the arrow leads to the next hop first, with a label saying where, and stays until the zone changes
  local hopTo
  local realHop = BBQ.MapPins.Hop
  BBQ.MapPins.Hop = function(t) return hopTo end
  R.pos = { map = 1411, x = 50, y = 50 }
  hopTo = { map = 1411, x = 34.0, y = 42.0, kind = "border", to = 1413 }
  BBQ.MapPins.TomTom()
  H.eq(#added, 3, "a hop: a new point")
  H.eq(added[3][1], 1411, "on your map")
  H.eq(added[3][2], 0.34, "at the border")
  H.ok(added[3][4]:find("^To ") and added[3][4]:find("then: ", 1, true), "labelled: " .. tostring(added[3][4]))
  -- nothing left here: the arrow leads to the suggested next zone
  hopTo = nil
  R.route = { steps = {}, keys = {}, waitingForRoom = 0,
              suggestions = { { map = 1420, name = "Tirisfal Glades", point = { map = 1420, x = 61.0, y = 52.0 } } } }
  BBQ.MapPins.TomTom()
  H.eq(#added, 4, "a point for the next zone")
  H.eq(added[4][1], 1420)
  H.eq(added[4][2], 0.61)
  H.eq(added[4][4], "Next zone: Tirisfal Glades")
  -- a dungeon run with nothing left outside: the frame says "Run <dungeon>", so no next-zone arrow
  local realRun = R.RunFocus
  R.RunFocus = function() return { dungeon = { "Ruins of Lordaeron" }, own = { 1 }, set = {} } end
  BBQ.MapPins.TomTom()
  H.eq(#added, 4, "dungeon run: no next zone")
  H.eq(removed, 4, "the zone's point removed")
  R.RunFocus = realRun
  BBQ.MapPins.TomTom()
  H.eq(#added, 5, "run over: the next zone again")
  R.route.waitingForRoom = 2
  BBQ.MapPins.TomTom()
  H.eq(#added, 5, "the log is just full: no next zone")
  H.eq(removed, 5, "the zone's point removed")
  BBQ.MapPins.Hop = realHop
  R.route, R.pos, TomTom = saved, savedPos, nil
  BBQ.MapPins.TomTom()
end)

T("setup wizard: opens once on a new character, choices are this character's, Finish marks it done", function()
  local Setup, f = BBQ.Setup, BBQ.Setup.frame
  H.ok(f and f._shown, "opened at login on a character without setup")
  H.eq(f.page, 1, "on the first page")
  H.eq(f.step._text, "Step 1 of 5", "step shown")
  H.ok(f.pages[1].text._text:find("Thank you", 1, true) and f.pages[1].body._text:find("not a speed-leveling guide", 1, true)
    and f.pages[1].body._text:find("my wife", 1, true), "the welcome page: why it exists, and thanks")
  H.ok(f.pages[1].body._text:find("Leveling (beta)", 1, true), "and points to the Leveling (beta) route")
  f.next._scripts.OnClick()
  H.eq(f.page, 2, "then the settings")
  local c = BBQuestCharDB.completionist
  local before = { preset = c.settings.preset, flights = c.settings.flights, dungeon = c.settings.include.dungeon }
  f.pages[2].choices.travel._scripts.OnClick()
  H.eq(c.settings.preset, "travel", "preset written for this character")
  f.pages[2].plus._scripts.OnClick()
  H.eq(c.settings.ahead, (BBQuestDB.completionist.settings.ahead), "levels above written to both")
  f.next._scripts.OnClick()
  H.eq(f.page, 3, "next page")
  f.pages[3].choices.continent._scripts.OnClick()
  H.eq(c.settings.scope, "continent", "scope")
  f.next._scripts.OnClick()
  f.pages[4].toggles.dungeon._scripts.OnClick()
  H.eq(c.settings.include.dungeon, not before.dungeon, "kind switched")
  f.next._scripts.OnClick()
  H.eq(f.next._text, "Finish", "last page says Finish")
  f.pages[5].flights._scripts.OnClick()
  H.eq(c.settings.flights, not (before.flights ~= false), "flights switched")
  f.back._scripts.OnClick()
  H.eq(f.page, 4, "back")
  f.next._scripts.OnClick()
  f.next._scripts.OnClick()
  H.ok(c.setup and not f._shown and not Setup.Pending(), "Finish marks this character and closes")
  slash("setup")
  H.ok(f._shown and f.page == 1, "/bbq setup opens it again")
  f.skip._scripts.OnClick()
  H.ok(not f._shown, "Skip closes")
  R.SetSetting("preset", before.preset)
  R.SetSetting("scope", "zone")
  R.SetSetting("flights", before.flights)
  R.SetInclude("dungeon", before.dungeon)
  R.dirty = true
  R.Update()
end)

T("inside Ragefire Chasm: the next-step frame lists its quests from the log, not 'Run Ragefire Chasm'", function()
  local savedLog = LOG
  LOG = { { id = 5723, title = "Testing an Enemy's Strength", obj = { { "Ragefire Trogg slain: 3/8", false }, { "Ragefire Shaman slain: 8/8", true } } },
          { id = 5728, title = "Hidden Enemies", complete = true, obj = {} } }
  IsInInstance = function() return true, "party" end
  GetInstanceInfo = function() return "Ragefire Chasm", "party" end
  R.dirty = true
  R.Update()
  local f = BBQ.NextAction.frame
  H.eq(f.text._text, "In Ragefire Chasm", "titled by the dungeon")
  H.ok(f.head._text:find("inside the dungeon", 1, true), f.head._text)
  local why = f.why._text
  H.ok(why:find("Testing an Enemy's Strength", 1, true) and why:find("Ragefire Trogg slain: 3/8", 1, true), "objectives with counts: " .. why)
  H.ok(why:find("Hidden Enemies", 1, true) and why:find("turn in to Thrall in Orgrimmar", 1, true), "done one: where to turn it in: " .. why)
  IsInInstance = function() return false end
  R.dirty = true
  R.Update()
  H.ok(f.text._text ~= "In Ragefire Chasm", "outside again: the route")
  IsInInstance, GetInstanceInfo, LOG = nil, nil, savedLog
  R.dirty = true
  R.Update()
end)

T("link in chat: the step's quest goes into the chat box, the game's link when it is in the log", function()
  local NA = BBQ.NextAction
  local opened
  local oldOpen, oldInsert, oldLink = ChatFrame_OpenChat, ChatEdit_InsertLink, GetQuestLink
  ChatFrame_OpenChat = function(text) opened = text end
  ChatEdit_InsertLink = function() return false end -- no chat box open
  GetQuestLink = function(i) return "|cffffff00|Hquest:" .. LOG[i].id .. ":1|h[" .. LOG[i].title .. "]|h|r" end
  R.dirty = true
  R.Update()
  local f = NA.frame
  local step = R.route.steps[1]
  H.ok(f.link:IsShown(), "shown with a quest step")
  f.link._scripts.OnClick(f.link)
  local q = R.model:Quest(step.quests[1])
  H.ok(opened and opened:find("|Hquest:" .. step.quests[1] .. ":", 1, true) and opened:find("[" .. q.name .. "]", 1, true),
    "link of the step's quest: " .. tostring(opened))
  -- a quest in the log: the game's own link
  local savedLog = LOG
  LOG = { { id = 5723, title = "Testing an Enemy's Strength", obj = {} } }
  H.eq(NA.QuestLink(5723), "|cffffff00|Hquest:5723:1|h[Testing an Enemy's Strength]|h|r", "from GetQuestLink")
  LOG = savedLog
  -- an open chat box: inserted there
  local inserted
  ChatEdit_InsertLink = function(text)
    inserted = text
    return true
  end
  opened = nil
  H.ok(NA.LinkInChat({ step.quests[1] }) and inserted and not opened, "inserted into the open chat box")
  H.ok(not NA.LinkInChat({}), "nothing to link")
  ChatFrame_OpenChat, ChatEdit_InsertLink, GetQuestLink = oldOpen, oldInsert, oldLink
end)

T("In Search of Thaelrid (1198) is Alliance only: the Forever correction gives it the chain's race mask", function()
  local wasOn = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  R.dirty = true
  R.Update()
  local q = R.model:Quest(1198)
  H.ok(tostring(q.src.races):find("^forever"), "race mask from the Forever corrections")
  local st, info = R.eval.state[1198], R.eval.info[1198] or {}
  H.eq(st, "ineligible", "not for an orc: " .. tostring(info.reason))
  for _, e in ipairs(R.NextDungeon()) do
    if e.name == "Blackfathom Deeps" then H.note("Blackfathom Deeps quests for an orc: " .. e.quests) end
  end
  R.SetInclude("dungeon", wasOn)
  R.dirty = true
  R.Update()
end)

T("route view: the dungeon coming up next, after the ones you will soon outlevel", function()
  local level = UnitLevel
  local wasOn = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  UnitLevel = function() return 18 end
  R.dirty = true
  R.Update()
  local nextUp = R.NextDungeon()
  local names = {}
  for _, e in ipairs(nextUp) do names[#names + 1] = string.format("%s %d-%d (%d, %d open)", e.name, e.min, e.max, e.quests, e.open) end
  H.note("level 18 orc, next: " .. table.concat(names, " | "))
  H.ok(#nextUp > 0, "something comes up next at level 18")
  local suggested = {}
  for _, e in ipairs(R.DungeonSuggestions()) do suggested[e.name] = true end
  local byName = {}
  for _, e in ipairs(nextUp) do
    byName[e.name] = e
    H.no(suggested[e.name], "not also in the soon-outleveled list: " .. e.name)
    H.ok(18 < e.max - 2, "not in the suggestion window yet: " .. e.name)
    H.eq(e.min, nextUp[1].min, "the lowest range only: " .. e.name)
  end
  H.ok(byName["Wailing Caverns"], "Wailing Caverns comes up next")
  H.no(byName["The Deadmines"], "The Deadmines: no quests for an orc")
  -- the route view lists it under its own header
  NS.UI.Open()
  BBQ.QuestPanel.SetView("route")
  local header, row
  for _, r in ipairs(BBQ.QuestPanel.Rows()) do
    local t = r.left._text or ""
    if t == "Dungeon coming up next" then
      header = true
    elseif header and not row and t:find("Wailing Caverns", 1, true) then
      row = r
    end
  end
  H.ok(header, "section shown")
  H.ok(row and row.left._text:find("level 15-24", 1, true), "row names the level range")
  -- at level 5 it is a dungeon still a few levels away
  UnitLevel = function() return 5 end
  R.dirty = true
  R.Update()
  local low = R.NextDungeon()
  H.ok(low[1] and low[1].opensIn > 0, "level 5: opens in " .. tostring(low[1] and low[1].opensIn) .. " levels (" .. tostring(low[1] and low[1].name) .. ")")
  -- dungeon quests off: nothing
  R.SetInclude("dungeon", false)
  R.dirty = true
  R.Update()
  H.eq(#R.NextDungeon(), 0, "dungeon quests off: nothing")
  R.SetInclude("dungeon", wasOn)
  UnitLevel = level
  R.dirty = true
  R.Update()
  NS.UI.frame:Hide()
end)

T("class quest run: offered for a class quest, Route it routes only it, stop ends it; it holds the dungeon popup back", function()
  local level = UnitLevel
  UnitLevel = function() return 10 end
  R.dirty = true
  R.Update()
  local offers = R.ClassOffers()
  local names = {}
  for _, e in ipairs(offers) do names[#names + 1] = e.name .. " (" .. tostring(e.level) .. ")" end
  H.note("level 10 orc warrior, class quests open: " .. table.concat(names, " | "))
  for _, e in ipairs(offers) do H.no(e.id == 792, "Vile Familiars (every class but the warlock) is no class quest") end
  H.ok(#offers > 0, "a class quest to offer")
  for _, e in ipairs(offers) do H.ok(BBQ.ClassRun.IsClass(R.model:Quest(e.id)), "a class quest: " .. e.name) end
  local f = _G.BBQuestClassOffer
  H.ok(f and f:IsShown() and f.entry, "popup shown")
  H.eq(R.DungeonOffer(), nil, "one popup at a time: the dungeon offer waits")
  local id = f.entry.id
  f.later._scripts.OnClick()
  H.ok(not f:IsShown() or f.entry.id ~= id, "Not now hides it")
  R.classSnoozed = {}
  R.dirty = true
  R.Update()
  H.ok(f:IsShown() and f.entry.id == id, "offered again (next level / login)")
  f.go._scripts.OnClick()
  H.eq(BBQuestCharDB.completionist.classRun, id, "run started")
  R.dirty = true
  R.Update()
  local run = R.ClassFocus()
  H.ok(run and run.set[id], "the run routes the quest")
  for _, s in ipairs(R.route.steps) do
    for _, q in ipairs(s.quests) do H.ok(run.set[q], "every step is part of the run: " .. BBQ.Planner.StepText(R.model, s)) end
  end
  H.note("class run route: " .. (R.route.steps[1] and BBQ.Planner.StepText(R.model, R.route.steps[1]) or "no step"))
  H.ok(not f:IsShown(), "no popup during a run")
  slash("class")
  H.ok(messages[#messages]:find("Class quest run:", 1, true), messages[#messages])
  slash("class stop")
  H.eq(BBQuestCharDB.completionist.classRun, nil, "stopped")
  BBQ.ClassOffer.frame.no._scripts.OnClick()
  H.ok(BBQuestCharDB.completionist.classDeclined[id], "No thanks remembered for this character")
  slash("class off")
  R.dirty = true
  R.Update()
  H.eq(#R.ClassOffers(), 0, "/bbq class off: no popup")
  slash("class on")
  BBQuestCharDB.completionist.classDeclined = nil
  UnitLevel = level
  R.dirty = true
  R.Update()
end)

T("zone by level: stays in Durotar, offers the Barrens at 10, moving on picks up only breadcrumbs, then the Barrens", function()
  -- zone by level: at the lowest level of the next zone's bracket, a pop-up asks whether to move on to that zone
  local level = UnitLevel
  local LZ = BBQ.LevelZones
  BBQ.Store.Settings().classRuns = false -- the class quest popup would come first
  BBQuestCharDB.completionist.levelZone = nil
  UnitLevel = function() return 10 end
  slash("scope level")
  R.dirty = true
  R.Update()
  local lz = BBQuestCharDB.completionist.levelZone
  H.eq(lz and lz.map, 1411, "begins in Durotar, where you are")
  H.ok(R.scopeMaps and R.scopeMaps[1411] and not R.scopeMaps[1413], "the route stays in Durotar")
  H.eq(R.ZoneOffer(), nil, "just begun at level 10: no popup for two levels")
  lz.since = 1 -- as if you began Durotar at level 1
  R.dirty = true
  R.Update()
  local f = _G.BBQuestZoneOffer
  H.ok(f and f:IsShown() and f.entry and f.entry.map == 1413, "level 10: the Barrens offered")
  H.ok(f.text._text:find("The Barrens", 1, true), f.text._text)
  H.eq(R.DungeonOffer(), nil, "one popup at a time")
  f.later._scripts.OnClick()
  R.dirty = true
  R.Update()
  H.ok(not f:IsShown(), "Not now: not again at this level")
  R.zoneSnoozed = nil
  R.dirty = true
  R.Update()
  H.ok(f:IsShown(), "next level (or login): offered again")
  f.go._scripts.OnClick()
  H.eq(lz.next, 1413, "moving on to the Barrens")
  R.dirty = true
  R.Update()
  local wrap = LZ.WrapFocus(R.model, R.eval, 1411, 1413)
  H.ok(#R.route.steps > 0, "something to do first")
  for _, st in ipairs(R.route.steps) do
    for _, q in ipairs(st.quests) do
      H.ok(wrap[q], "only this zone's quests in your log and breadcrumbs: " .. BBQ.Planner.StepText(R.model, st))
    end
  end
  H.ok(not f:IsShown(), "no popup while moving on")
  -- the breadcrumbs done: on to the Barrens
  local was = {}
  for id in pairs(wrap) do
    was[id] = flagged[id]
    flagged[id] = true
  end
  R.dirty = true
  R.Update()
  H.eq(lz.map, 1413, "in the Barrens now")
  H.eq(lz.next, nil, "no longer moving on")
  H.ok(R.scopeMaps[1413], "the route covers the Barrens")
  local said = false
  for _, m in ipairs(messages) do
    if m:find("on to The Barrens", 1, true) then said = true end
  end
  H.ok(said, "said in chat")
  for id in pairs(wrap) do flagged[id] = was[id] end
  -- a dungeon quest in the log waits for its dungeon's run (Blueleaf Tubers, Razorfen Kraul): it is not something to
  -- finish before moving on, or moving on never ends ("nothing left here" and the next zone suggested while in it)
  local savedWrap, savedHold = LZ.WrapFocus, R.HoldForRun
  LZ.WrapFocus = function() return { [1221] = true } end
  R.HoldForRun = function() return { [1221] = "Razorfen Kraul" } end
  lz.map, lz.next = 1411, 1413
  R.dirty = true
  R.Update()
  H.eq(lz.map, 1413, "held for its dungeon: on to the Barrens")
  R.HoldForRun = savedHold
  -- anything else the route cannot place (no step for it): the route is empty, so moving on ends too
  LZ.WrapFocus = function() return { [999999] = true } end
  lz.map, lz.next = 1411, 1413
  R.dirty = true
  R.Update()
  R.dirty = true
  R.Update()
  H.eq(lz.map, 1413, "nothing to do for it: on to the Barrens")
  H.eq(lz.next, nil, "no longer moving on")
  H.ok(#R.route.steps > 0, "a route in the Barrens")
  LZ.WrapFocus = savedWrap
  slash("scope zone")
  BBQuestCharDB.completionist.levelZone = nil
  BBQ.Store.Settings().classRuns = nil
  UnitLevel = level
  R.dirty = true
  R.Update()
end)

T("sleeping bag popup: from level 16, Route it follows the Cozy Sleeping Bag chain from the Barrens", function()
  -- around level 16 a pop-up offers to route the sleeping bag quest chain
  local level = UnitLevel
  local function bagOffer()
    for _, e in ipairs(R.ClassOffers()) do
      if e.bag then return e end
    end
  end
  UnitLevel = function() return 15 end
  R.dirty = true
  R.Update()
  H.no(bagOffer(), "level 15: not offered")
  UnitLevel = function() return 16 end
  R.dirty = true
  R.Update()
  H.ok(bagOffer(), "level 16: offered")
  -- class quests come first: say no thanks to them so the bag's popup shows
  BBQuestCharDB.completionist.classDeclined = {}
  for _, e in ipairs(R.ClassOffers()) do
    if not e.bag then BBQuestCharDB.completionist.classDeclined[e.id] = true end
  end
  R.eval.classOffers = nil
  R.dirty = true
  R.Update()
  local f = _G.BBQuestClassOffer
  H.ok(f and f:IsShown() and f.entry and f.entry.bag, "the sleeping bag popup")
  H.eq(f.title._text, "Sleeping bag", "its title")
  H.ok(f.text._text:find("Cozy Sleeping Bag", 1, true), f.text._text)
  H.ok(f.why._text:find("3%", 1, true) and f.why._text:find("Loch Modan", 1, true), f.why._text)
  f.go._scripts.OnClick()
  H.eq(BBQuestCharDB.completionist.classRun, 79007, "run started at the Barrens note")
  H.ok(messages[#messages]:find("Cozy Sleeping Bag", 1, true), messages[#messages])
  R.dirty = true
  R.Update()
  H.eq(R.route.steps[1] and R.route.steps[1].key, "pickup:79007",
    "routed first: " .. (R.route.steps[1] and BBQ.Planner.StepText(R.model, R.route.steps[1]) or "no step"))
  slash("class stop")
  H.ok(messages[#messages]:find("Cozy Sleeping Bag", 1, true), messages[#messages])
  BBQ.ClassOffer.frame.no._scripts.OnClick()
  R.dirty = true
  R.Update()
  H.no(bagOffer(), "No thanks: not offered again")
  BBQuestCharDB.completionist.classDeclined = nil
  UnitLevel = level
  R.dirty = true
  R.Update()
end)

T("dungeon run: offered only with dungeons on, Route it follows the chain, stop ends it", function()
  BBQ.Store.Settings().classRuns = false -- the class quest popup would come first
  local level = UnitLevel
  UnitLevel = function() return 18 end
  local wasOn = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", false)
  R.dirty = true
  R.Update()
  H.eq(#R.DungeonSuggestions(), 0, "dungeon quests off: nothing offered")
  H.ok(not (_G.BBQuestDungeonOffer and _G.BBQuestDungeonOffer:IsShown()), "no popup")
  R.SetInclude("dungeon", true)
  R.dirty = true
  R.Update()
  local list = R.DungeonSuggestions()
  local names = {}
  for _, e in ipairs(list) do names[#names + 1] = e.name .. " (" .. table.concat(e.why, "; ") .. ")" end
  H.note("level 18 orc: " .. table.concat(names, " | "))
  H.ok(#list > 0, "something to offer at level 18")
  local byName = {}
  for _, e in ipairs(list) do
    byName[e.name] = e
    H.ok(18 >= e.max - 2, "within 2 levels of the top: " .. e.name)
  end
  -- offered by the quests I have there, not by faction: An Ancient Grudge (given inside, both factions) puts the Hall of
  -- Thanes on the list for the Horde, its Alliance-only quests don't. Ragefire Chasm comes first (more quests, same top level)
  -- (QuestieDB 1.1.8 lists Important Heirlooms, 96403, for both factions too)
  local thanes = byName["Hall of Thanes"] and byName["Hall of Thanes"].quests or {}
  H.ok(H.contains(thanes, 96395), "Hall of Thanes: An Ancient Grudge: " .. table.concat(thanes, ","))
  for _, id in ipairs({ 96393, 96394, 98423 }) do
    H.no(H.contains(thanes, id), "no Alliance-only quest: " .. id)
  end
  H.eq(list[1].name, "Ragefire Chasm", "the same top level: the dungeon with more of your quests first")
  for _, d in ipairs(NS.DUNGEON_QUESTS) do
    if d[1] == "The Stockade" then
      local _, own = BBQ.DungeonRun.Chain(R.model, R.eval, d[4])
      H.eq(#own, 0, "The Stockade: no quests for an orc, so never offered")
    end
  end
  local f = _G.BBQuestDungeonOffer
  H.ok(f and f:IsShown() and f.entry, "popup shown")
  local name = f.entry.name
  -- the mouse passes over "Route it": its tooltip shows, and its accent border stays afterwards
  local accent, tipShown = NS.UI.W.THEME.accent, false
  local oldShow = GameTooltip.Show
  GameTooltip.Show = function() tipShown = true end
  f.go._scripts.OnEnter(f.go)
  f.go._scripts.OnLeave(f.go)
  GameTooltip.Show = oldShow
  H.ok(tipShown, "Route it shows its tooltip")
  H.ok(f.go._border and f.go._border[1] == accent[1] and f.go._border[3] == accent[3], "Route it keeps its accent border after the mouse leaves")
  f.later._scripts.OnClick()
  -- Not now: this one goes; the next one waiting (Hall of Thanes) may take its place
  H.ok(not f:IsShown() or f.entry.name ~= name, "Not now hides it")
  H.ok(R.DungeonOffer() == nil or R.DungeonOffer().name ~= name, "not offered again at this level")
  R.snoozed = {}
  R.dirty = true
  R.Update()
  H.ok(f:IsShown() and f.entry.name == name, "offered again (next level / login)")
  f.go._scripts.OnClick()
  H.eq(BBQuestCharDB.completionist.dungeonRun, name, "run started")
  local run = R.RunFocus()
  H.ok(run and next(run.set), "run has quests")
  for _, s in ipairs(R.route.steps) do
    for _, id in ipairs(s.quests) do H.ok(run.set[id], "every step is part of the run: " .. BBQ.Planner.StepText(R.model, s)) end
  end
  H.note("run route: " .. (R.route.steps[1] and BBQ.Planner.StepText(R.model, R.route.steps[1]) or "no step") .. " (" .. #R.route.steps .. " steps)")
  H.ok(BBQ.NextAction.frame.head._text:find(name, 1, true) or #R.route.steps == 0, "next-step frame names the run")
  slash("dungeon")
  slash("dungeon stop")
  H.eq(BBQuestCharDB.completionist.dungeonRun, nil, "stopped")
  BBQ.DungeonOffer.frame.no._scripts.OnClick()
  H.ok(BBQuestCharDB.completionist.dungeonDeclined[name], "No thanks remembered for this character")
  slash("dungeon " .. name:lower())
  H.eq(BBQuestCharDB.completionist.dungeonRun, name, "/bbq dungeon <name> still starts it")
  R.StopRun(true)
  -- a Horde run of the Hall of Thanes, nothing left outside: the frame names An Ancient Grudge, picked up inside
  R.StartRun("Hall of Thanes")
  R.dirty = true
  R.Update()
  local full = R.route
  BBQ.NextAction.Refresh({ steps = {}, notes = {} })
  local why = tostring(BBQ.NextAction.frame.why._text)
  H.ok(why:find("An Ancient Grudge", 1, true) and why:find("pick it up in here", 1, true), "Hall of Thanes run: " .. why)
  R.route = full
  R.StopRun(true)
  slash("dungeon the stockade")
  H.eq(BBQuestCharDB.completionist.dungeonRun, nil, "a dungeon with nothing left is done: no run")
  H.ok(messages[#messages]:find("The Stockade is done", 1, true), messages[#messages])
  BBQuestCharDB.completionist.dungeonDeclined = nil
  BBQ.Store.Settings().classRuns = nil
  R.SetInclude("dungeon", wasOn)
  UnitLevel = level
  R.dirty = true
  R.Update()
end)

T("dungeon quests done outside: Serpentbloom and Deviate Hides in the cave in front of Wailing Caverns, with a note", function()
  local m, O, NA = R.model, BBQ.Objectives, BBQ.NextAction
  H.ok(O.OutsideDungeon(m, m:Quest(962)), "Serpentbloom: the flowers are in the outer cave")
  H.ok(O.OutsideDungeon(m, m:Quest(1486)), "Deviate Hides: the Deviates of the outer cave drop them")
  H.ok(not O.OutsideDungeon(m, m:Quest(2936)), "The Spider God: an area trigger at the entrance does not count")
  H.ok(not O.OutsideDungeon(m, m:Quest(6981)), "The Glowing Shard: starts from an item found inside")
  H.ok(not O.OutsideDungeon(m, m:Quest(97292)), "Unending Torment: WoW Forever's own dungeon, its head is inside")
  local lines = NA.OutsideLines({ kind = "work", quests = { 1486 } })
  H.ok(lines and lines[1]:find("Wailing Caverns quest you can do outside the dungeon", 1, true), "the note: " .. tostring(lines and lines[1]))
  H.ok(lines and lines[2] and lines[2]:find("elite", 1, true), "the Deviates out there are elite")
  H.ok(NA.WhyText({ kind = "pickup", quests = { 962 } }):find("outside the dungeon", 1, true), "in the frame's notes")
  H.eq(NA.OutsideLines({ kind = "turnin", quests = { 962 } }), nil, "no note on the turn-in")
end)

T("dungeon lists checked against Wowhead's WoW Forever guide: the quests it added are dungeon quests", function()
  local dq = R.model.dungeonQuests
  local want = { [95036] = "The Deadmines", [2926] = "Gnomeregan", [1951] = "Scarlet Monastery: Library",
    [95775] = "The Drowned City", [95787] = "The Drowned City", [95788] = "The Drowned City",
    [94973] = "Krol'dok Stronghold", [94980] = "Krol'dok Stronghold", [6821] = "Upper Blackrock Spire" }
  for id, name in pairs(want) do
    H.ok(R.model:Quest(id), "in the data: " .. id)
    H.eq(dq[id] and dq[id].name, name, R.model:Quest(id) and R.model:Quest(id).name or tostring(id))
  end
  H.ok(BBQ.Objectives.OutsideDungeon(R.model, R.model:Quest(2926)), "Gnogaine's phials can be filled outside")
end)

T("a turn-in or removal event with no quest id is ignored, not an error", function()
  local ok, err = pcall(fire, "QUEST_TURNED_IN")
  H.ok(ok, "QUEST_TURNED_IN without an id: " .. tostring(err))
  ok, err = pcall(fire, "QUEST_REMOVED")
  H.ok(ok, "QUEST_REMOVED without an id: " .. tostring(err))
end)

T("next-step frame: the Settings button opens the window on Settings", function()
  local f = BBQ.NextAction.frame
  H.eq(f.open._text, "Settings", "button label")
  NS.UI.frame:Hide()
  BBQ.QuestPanel.SetView("route")
  f.open._scripts.OnClick()
  H.ok(NS.UI.frame._shown, "window open")
  H.eq(BBQ.QuestPanel.GetView(), "settings", "on the Settings view")
  BBQ.QuestPanel.SetView("route")
  NS.UI.frame:Hide()
end)

T("walking re-plan runs in slices over several frames; a full update replaces it", function()
  local slice = R.SLICE_MS
  R.SLICE_MS = 0.2
  R.dirty = true
  R.Update()
  local before = R.route
  R.ReplanSoon()
  local d = R.replanDriver
  H.ok(d and d:IsShown() and R.job, "running in the background")
  H.ok(R.route == before, "the old route stays until the new one is done")
  local n = 0
  while R.job and n < 10000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  H.no(R.job, "finished")
  H.no(d:IsShown(), "driver stops")
  H.ok(R.route ~= before and #R.route.steps == #before.steps, "new route, same plan")
  H.ok((R.planFrames or 1) > 1, "spread over frames: " .. tostring(R.planFrames))
  H.eq(R.route.keys[1], before.keys[1], "same first step")
  R.ReplanSoon()
  d._scripts.OnUpdate(d)
  R.Update()
  H.no(R.job, "a full update cancels the running re-plan")
  d._scripts.OnUpdate(d)
  H.no(d:IsShown(), "driver stops")
  R.SLICE_MS = slice
end)

T("/bbq perf names the longest route stretch without a pause and where it was", function()
  -- /bbq perf showed "route 194 over 11 frames" in game while offline no stretch was over 4 ms
  local slice, plan = R.SLICE_MS, BBQ.Planner.Plan
  R.SLICE_MS = 0.2
  R.dirty = true
  R.Update()
  BBQ.Planner.Plan = function(model, ctx)
    ctx.yield()
    local t = os.clock() + 0.003
    while os.clock() < t do end -- a 3 ms stretch with no pause
    ctx.yield()
    return plan(model, ctx)
  end
  R.ReplanSoon()
  local d, n = R.replanDriver, 0
  while R.job and n < 10000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  BBQ.Planner.Plan = plan
  local e = R.perf[#R.perf]
  H.ok(e.gap and e.gap >= 2.5, "the stretch is measured: " .. tostring(e.gap))
  H.ok(e.gapAt and e.gapAt:find("test_ui_smoke.lua"), "and where it ended: " .. tostring(e.gapAt))
  H.ok(e.prep and e.prep >= 0, "getting ready is timed: " .. tostring(e.prep))
  local from = #messages + 1
  slash("perf")
  local all = table.concat(messages, "\n", from)
  H.ok(all:find("Longest route stretch without a pause: %d+ ms %(walking%) at test_ui_smoke.lua:%d+"), all)
  H.ok(all:find("Getting the route ready"), "getting ready shown")
  H.ok(all:find("Last route: %d+ steps, .- maps in scope.-, %d+ quests available, %d+ in your log, %d+ pauses"), "route size shown")
  R.SLICE_MS = slice
end)

T("getting the first route ready pauses too: the list of world-event quests is built over frames", function()
  -- /bbq perf after logging in: "Getting the route ready (before its first pause): up to 133 ms";
  -- offline the event quest list (every quest in the data) took 47 ms of it
  local Store = BBQ.Store
  local slice, ids, scope = R.SLICE_MS, R.model.index.eventIds, Store.Settings().scope
  R.SLICE_MS = 0.2
  Store.Settings().scope = "zone"
  R.dirty = true
  R.Update()
  R.model.index.eventIds = nil -- cold, as after logging in
  R.ReplanSoon()
  local d, n = R.replanDriver, 0
  d._scripts.OnUpdate(d)
  H.ok(R.job and not R.model.index.eventIds, "the first frame paused while building the list")
  while R.job and n < 100000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  local e = R.perf[#R.perf]
  H.ok(R.model.index.eventIds and #R.model.index.eventIds == #ids, "the list is built, the same: " .. #(R.model.index.eventIds or {}))
  H.ok(e.prep and e.prep < 10, "no long frame getting ready: " .. tostring(e.prep))
  Store.Settings().scope = scope
  R.model.index.eventIds = ids
  R.SLICE_MS = slice
end)

T("an event's evaluation runs in slices over several frames too, then the route (no 556 ms frame)", function()
  -- /bbq perf: "bags: read log 0, evaluate 556, route 409 over 72 frames": the first evaluation
  -- after logging in (offline: 653 ms cold, 40 ms after) ran in one frame
  local slice = R.SLICE_MS
  R.SLICE_MS = 0.2
  R.dirty = true
  R.Update()
  local before, beforeEval = R.route, R.eval
  local inLog = beforeEval.state[747]
  R.Schedule(true, "bags") -- C_Timer.After runs at once here: R.Update(true)
  local d = R.replanDriver
  H.ok(d and d:IsShown() and R.job, "evaluating in the background")
  H.ok(R.eval == beforeEval, "the old evaluation stays until the new one is done")
  local n = 0
  while R.job and n < 100000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  H.no(R.job, "finished")
  H.ok(R.eval ~= beforeEval and R.eval.state[747] == inLog, "a new evaluation, same states")
  H.ok(R.route ~= before and R.route.keys[1] == before.keys[1], "then the route, same first step")
  local e = R.perf[#R.perf]
  H.ok(e.why == "bags" and (e.evalFrames or 1) > 1, "evaluation spread over frames: " .. tostring(e.evalFrames))
  -- a newer update while it runs: not lost
  R.Schedule(true, "bags")
  d._scripts.OnUpdate(d)
  R.Schedule(true, "accepted")
  n = 0
  while R.job and n < 100000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  H.no(R.dirty, "evaluated by the newer job")
  H.no(R.job, "finished")
  local found
  for _, e in ipairs(R.perf) do
    if e.why == "bags" and not e.eval and not e.plan then found = true end
  end
  H.ok(found, "the replaced update is in /bbq perf")
  slash("perf")
  local said
  for _, m in ipairs(messages) do
    if m:find("bags: replaced by a newer update before it finished", 1, true) then said = true end
  end
  H.ok(said, "/bbq perf says it was replaced, not dashes")
  -- the first evaluation after logging in (no evaluation yet): sliced too
  R.eval = nil
  R.Schedule(true)
  H.ok(R.job, "the first evaluation runs in the background")
  n = 0
  while R.job and n < 100000 do
    d._scripts.OnUpdate(d)
    n = n + 1
  end
  H.ok(R.eval and R.eval.state[747] == inLog and (R.perf[#R.perf].evalFrames or 1) > 1, "first evaluation over frames: " .. tostring(R.perf[#R.perf].evalFrames))
  R.SLICE_MS = slice
  R.dirty = true
  R.Update()
end)

T("a quest accepted while an evaluation runs is not lost (walking, or the accept landing mid-evaluation)", function()
  -- Wet Job (79974): accepted, but the step did not move on: the route still said to pick it up, the guide had it as
  -- Available
  local slice, after = R.SLICE_MS, C_Timer.After
  R.SLICE_MS = 0.2
  R.dirty = true
  R.Update()
  local id
  for qid, st in pairs(R.eval.state) do
    if st == "available" and (not id or qid < id) and R.model:Quest(qid) and R.model:Quest(qid).name then id = qid end
  end
  H.ok(id, "an available quest to accept")
  local d = R.replanDriver or (R.StartDriver() or R.replanDriver)
  local function run()
    local n = 0
    while R.job and n < 100000 do
      d._scripts.OnUpdate(d)
      n = n + 1
    end
  end
  -- 1. accepted, and you walk on while its evaluation runs: the walking re-plan must not throw the evaluation away
  LOG[#LOG + 1] = { id = id, title = "Accepted", obj = { { "Thing: 0/1", false } } }
  R.Schedule(true, "accepted")
  H.ok(R.job, "evaluating in the background")
  d._scripts.OnUpdate(d)
  R.ReplanSoon() -- walking
  run()
  H.eq(R.eval.state[id], "inprogress", "accepted quest seen after walking during its evaluation")
  -- the next quest-log event finds it too, even when the evaluation was thrown away by a full re-plan
  LOG[#LOG] = nil
  R.dirty = true
  R.Update()
  H.eq(R.eval.state[id], "available", "dropped again")
  LOG[#LOG + 1] = { id = id, title = "Accepted", obj = { { "Thing: 0/1", false } } }
  R.Schedule(true, "accepted")
  d._scripts.OnUpdate(d)
  R.Replan() -- a setting changed: a full re-plan at once
  run()
  H.eq(R.eval.state[id], "inprogress", "accepted quest seen after a full re-plan during its evaluation")
  LOG[#LOG] = nil
  R.dirty = true
  R.Update()
  -- 2. accepted while another evaluation runs, the update waiting out its debounce (C_Timer.After not at once)
  local timers = {}
  C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
  R.pending = false
  R.Schedule(true, "bags")
  local fn = table.remove(timers, 1)
  fn() -- the bags update starts its evaluation
  H.ok(R.job, "bags evaluation running")
  d._scripts.OnUpdate(d)
  LOG[#LOG + 1] = { id = id, title = "Accepted", obj = { { "Thing: 0/1", false } } }
  R.Schedule(true, "accepted") -- waits for its debounce
  run() -- the bags evaluation finishes first (it read the log before the accept)
  while #timers > 0 do
    table.remove(timers, 1)()
    run()
  end
  H.eq(R.eval.state[id], "inprogress", "accepted quest seen after its update waited for a running evaluation")
  C_Timer.After = after
  LOG[#LOG] = nil
  R.SLICE_MS = slice
  R.pending = false
  R.dirty = true
  R.Update()
end)

T("quest log and bag events that change nothing are skipped; /bbq perf lists updates", function()
  R.dirty = true
  R.Update()
  local eval, route = R.eval, R.route
  fire("QUEST_LOG_UPDATE")
  local last = R.perf[#R.perf]
  H.eq(last.why, "quest log", "recorded as a quest-log update")
  H.ok(last.skipped, "log unchanged: skipped")
  H.ok(R.eval == eval and R.route == route, "no new evaluation or route")
  fire("BAG_UPDATE_DELAYED")
  H.ok(R.perf[#R.perf].skipped and R.route == route, "no quest item came or went: skipped")
  fire("ZONE_CHANGED")
  H.ok(R.route ~= route and not R.perf[#R.perf].skipped, "a zone change still re-plans")
  fire("QUEST_ACCEPTED")
  H.ok(R.eval ~= eval and R.perf[#R.perf].eval, "an accepted quest evaluates again")
  -- an objective count goes up (a quest item looted): the route follows, but no quest's state can change, so no new
  -- evaluation of every quest in one frame (that was a stutter after every quest item picked up)
  LOG[#LOG + 1] = { id = 4641, title = "Your Place In The World", obj = { { "Item looted: 1/3", false } } }
  R.dirty = true
  R.Update()
  eval, route = R.eval, R.route
  LOG[#LOG].obj[1] = { "Item looted: 2/3", false }
  fire("QUEST_LOG_UPDATE")
  H.ok(R.eval == eval, "a count changed: no new evaluation")
  H.no(R.perf[#R.perf].skipped, "but not skipped")
  H.ok(R.route ~= route, "the route follows")
  H.eq(R.Progress():OnlyCount(4641), 2, "the log is read again")
  LOG[#LOG].complete, LOG[#LOG].obj[1] = true, { "Item looted: 3/3", true }
  fire("QUEST_LOG_UPDATE")
  H.ok(R.eval ~= eval, "the quest complete: evaluated again")
  LOG[#LOG] = nil
  R.dirty = true
  R.Update()
  slash("perf")
end)

T("professions read from the skill list; a weapon skill-up does not evaluate again", function()
  H.deepEq(R.ReadSkills(), { [186] = 75, [356] = 10 }, "Mining and Fishing, not Axes")
  R.dirty = true
  R.Update()
  local eval = R.eval
  SKILLS[6][4] = 13
  fire("SKILL_LINES_CHANGED")
  H.ok(R.eval == eval, "weapon skill-up: nothing")
  SKILLS[2][4] = 76
  fire("SKILL_LINES_CHANGED")
  H.ok(R.eval ~= eval, "mining went up: evaluated again")
  SKILLS[1][3] = false
  H.eq(R.ReadSkills(), nil, "a collapsed header: not known")
  H.ok(R.skillsNote:find("collapsed"), R.skillsNote)
  SKILLS[1][3] = true
  H.ok(R.ReportText(R.route.steps[1] and R.route.steps[1].quests[1] or 1):find("Professions: Fishing 10, Mining 76", 1, true), "in the report")

  -- the modern Professions window's API wins: skill line ids, no names
  _G.GetProfessions = function() return 1, nil, nil, nil, 4 end
  _G.GetProfessionInfo = function(i)
    if i == 1 then return "Mining", "", 21, 75, 2, 0, 186 end
    if i == 4 then return "Cooking", "", 1, 75, 1, 0, 185 end
  end
  H.deepEq(R.ReadSkills(), { [186] = 21, [185] = 1 }, "Mining 21 and Cooking 1")
  H.ok(R.ReportText(1):find("Professions: Cooking 1, Mining 21 [GetProfessions]", 1, true), "report says which API")
  _G.GetProfessions, _G.GetProfessionInfo = nil, nil
end)

T("drop chances: read from QuestieDB's drop tables and shown in gray on collect targets", function()
  R.dirty = true
  R.Update()
  H.ok(R.model.dropRates, "drop tables found")
  H.eq(R.model.dropRates:Rate(4892, 3121), 35, "Durotar Tiger Fur from Durotar Tiger")
  local step = { kind = "work", quests = { 1 }, cluster = { tasks = { {
    quest = 1, obj = BBQ.Objectives.ItemSource(R.model, 4892, 8), spot = { map = 1411, x = 50, y = 50 }, have = 1, need = 4 } } } }
  local text = BBQ.NextAction.StepText(step)
  H.ok(text:find("Collect Durotar Tiger Fur |c", 1, true) and text:find("(35%)|r", 1, true), text)
end)

T("size grip: dragging scales the next-step frame from its top-left corner; right-click and /bbq size reset it", function()
  local f = BBQ.NextAction.Create()
  local st = BBQ.Store.account.settings
  -- a frame whose top-left corner sits at screen (100, 500), whatever its scale
  local sc, pt = 1, nil
  f.SetScale = function(_, s) sc = s end
  f.GetScale = function() return sc end
  f.GetLeft = function() return 100 / sc end
  f.GetTop = function() return 500 / sc end
  f.SetPoint = function(_, p, _, rp, x, y) pt = { p, rp, x, y } end
  f.GetPoint = function() return pt[1], UIParent, pt[2], pt[3], pt[4] end
  UIParent.GetWidth = function() return 1920 end
  UIParent.GetHeight = function() return 1080 end
  local cursor = GetCursorPosition
  GetCursorPosition = function() return 740, 300 end
  local g = f.grip
  H.ok(g, "the frame has a grip")
  g._scripts.OnMouseDown(g, "LeftButton")
  g._scripts.OnUpdate(g)
  g._scripts.OnMouseUp(g, "LeftButton")
  H.eq(math.floor(sc * 100 + 0.5), 160, "right edge follows the cursor: 640 / 400 wide")
  H.eq(math.floor(st.nextScale * 100 + 0.5), 160, "size saved")
  H.eq(pt[1] .. " " .. pt[2], "TOPLEFT BOTTOMLEFT", "anchored at the top-left corner")
  H.eq(math.floor(pt[3] * sc + 0.5) .. " " .. math.floor(pt[4] * sc + 0.5), "100 500", "corner stays put")
  H.eq(st.nextPos[1], "TOPLEFT", "position saved with it")
  GetCursorPosition = function() return 5000, 300 end
  g._scripts.OnMouseDown(g, "LeftButton")
  g._scripts.OnUpdate(g)
  g._scripts.OnMouseUp(g, "LeftButton")
  H.eq(sc, 2, "never more than twice")
  g._scripts.OnClick(g, "RightButton")
  H.eq(sc, 1, "right-click: normal size")
  H.eq(st.nextScale, nil, "normal size not saved")

  local main, msc = NS.UI.Create(), 1
  main.SetScale = function(_, s) msc = s end
  main.GetScale = function() return msc end
  slash("size 1.5")
  H.eq(msc, 1.5, "main window scaled")
  H.eq(sc, 1.5, "/bbq size 1.5")
  H.eq(st.nextScale, 1.5)
  H.eq(st.windowScale, 1.5, "the main window too")
  H.ok(messages[#messages]:find("150%", 1, true), messages[#messages])
  slash("size reset")
  H.eq(sc, 1, "/bbq size reset")
  H.eq(st.nextScale, nil)
  H.eq(st.windowScale, nil)
  GetCursorPosition = cursor
  UIParent.GetWidth, UIParent.GetHeight = nil, nil
end)

T("escort quests: a red warning on their pickup and work steps, none on the turn-in or other quests", function()
  R.dirty = true
  R.Update()
  H.ok(R.model:IsEscort(R.model:Quest(99123)), "Lost in the Shadows: \"Escort Pal'juh out of Kolkar Crag.\"")
  H.ok(R.model:IsEscort(R.model:Quest(4322)), "Jail Break! by id")
  H.ok(not R.model:IsEscort(R.model:Quest(28)), "Trial of the Lake: party-accept flag only, no escort")
  local warn = BBQ.NextAction.EscortWarning({ kind = "pickup", quests = { 99123 } })
  H.ok(warn and warn:find("Escort: stay close and keep them alive.", 1, true) and warn:find("^|cff"), tostring(warn))
  H.eq(BBQ.NextAction.EscortWarning({ kind = "turnin", quests = { 99123 } }), nil, "no warning on the turn-in")
  H.eq(BBQ.NextAction.EscortWarning({ kind = "pickup", quests = { 28 } }), nil, "none for other quests")
end)

T("elite and group quests: an orange warning to find a group if it is too hard alone", function()
  R.dirty = true
  R.Update()
  local NA = BBQ.NextAction
  -- an elite quest from the data: its targets include an elite hostile to the Horde, outside any dungeon
  local elite
  for _, id in ipairs(R.model:QuestIds()) do
    local q = R.model:Quest(id)
    local killsElite = false
    for _, n in ipairs((q.objectives or {}).c or {}) do
      if R.model:IsHostileElite(n, "Horde") then killsElite = true end
    end
    if killsElite and R.model:IsEliteQuest(q, "Horde") and not R.model:IsEscort(q) then
      elite = q
      break
    end
  end
  H.ok(elite, "an elite quest exists in the data")
  -- a quest item only an elite drops: Assault on Fenris Isle, Thule's Head from Thule Ravenclaw
  H.ok(R.model:IsEliteQuest(R.model:Quest(442), "Horde"), "Assault on Fenris Isle is an elite quest")
  local fw = NA.GroupWarning({ kind = "work", quests = { 442 } })
  H.ok(fw and fw:find("Elite enemies: you may need a group.", 1, true), "Fenris Isle warns: " .. tostring(fw))
  H.ok(not R.model:IsEliteQuest(R.model:Quest(1486), "Horde"), "Deviate Hides: ordinary creatures drop the hides too")
  H.eq((R.model:Special(R.model:Quest(442), "Horde")), nil, "a warning only: Fenris Isle stays an ordinary quest, routed")
  local w = NA.GroupWarning({ kind = "pickup", quests = { elite.id } })
  H.ok(w and w:find(NS.UI.W.Hex(NS.UI.W.THEME.warn), 1, true) == 1 and w:find("Elite enemies: you may need a group.", 1, true),
    tostring(w))
  H.ok(NA.WhyText({ kind = "work", quests = { elite.id }, why = { "x" } }):find("need a group", 1, true), "in the step's notes")
  H.eq(NA.GroupWarning({ kind = "turnin", quests = { elite.id } }), nil, "none on the turn-in")
  H.eq(NA.GroupWarning({ kind = "pickup", quests = { 99123 } }), nil, "an escort has its own warning")
  H.eq(NA.GroupWarning({ kind = "pickup", quests = { 28 } }), nil, "none for an ordinary quest")
  NS.UI.Open()
  BBQ.QuestPanel.Select(elite.id)
  local details = BBQ.QuestPanel.detailText._text or ""
  H.ok(details:find("Elite quest: " .. elite.name, 1, true) and details:find("find a group", 1, true), "the quest details say it too")
  -- the game's "Group 3" tag, read from the log and kept after the quest leaves it
  LOG[#LOG + 1] = { id = 28, title = "Trial of the Lake", complete = false, group = 3, obj = {} }
  R.ReadLog()
  table.remove(LOG)
  R.ReadLog()
  w = NA.GroupWarning({ kind = "pickup", quests = { 28 } })
  H.ok(w and w:find("Group quest: best with 3 players.", 1, true), tostring(w))
  BBQ.Store.char.groupSize = nil
  -- a quest-starting item that only elites drop
  local eliteNpc, normalNpc
  for _, n in ipairs(elite.objectives.c or {}) do
    if R.model:IsHostileElite(n, "Horde") then
      eliteNpc = n
      break
    end
  end
  for _, id in ipairs(R.model:QuestIds()) do
    for _, n in ipairs((R.model:Quest(id).objectives or {}).c or {}) do
      local x = R.model:Npc(n)
      if x and (x.rank or 0) == 0 then
        normalNpc = n
        break
      end
    end
    if normalNpc then break end
  end
  local function drop(ids)
    local npcs = {}
    for _, id in ipairs(ids) do npcs[#npcs + 1] = { id = id, name = R.model:Npc(id).name, rank = R.model:Npc(id).rank } end
    return { kind = "getitem", quests = { 28 }, starter = 1, source = { npcs = npcs, objects = {} } }
  end
  w = NA.GroupWarning(drop({ eliteNpc }))
  H.ok(w and w:find("Dropped by elites: you may need a group.", 1, true), tostring(w))
  H.eq(NA.GroupWarning(drop({ eliteNpc, normalNpc })), nil, "a normal creature drops it too: no warning")
  H.eq(NA.GroupWarning(drop({ normalNpc })), nil, "normal creatures only: no warning")
end)

T("world events: Questie's live answer closes quests of events that are not running", function()
  local old = rawget(_G, "QuestieLoader")
  local QE = { activeQuests = { [7] = true }, eventQuests = {} }
  function QE.IsEventQuest(id) return id == 7 or id == 8 end
  function QE.IsEventActiveForQuest(id) return QE.activeQuests[id] == true end
  _G.QuestieLoader = { ImportModule = function(_, name) return name == "QuestieEvent" and QE or {} end }
  R.dirty = true
  R.Update()
  H.eq(R.EventState(7), "active")
  H.eq(R.EventState(8), "inactive")
  H.eq(R.EventState(1), nil, "not an event quest")
  H.eq(R.eventsKey, "loading:1", "Questie still working out the events")
  QE.eventQuests = nil
  H.eq(R.EventsKey(), "loaded:1", "done: the key changes, so the next check evaluates again")
  _G.QuestieLoader = old
end)

T("timed quests: the game's timer read from the log, a countdown on the step, a warning before taking one", function()
  local now = 1000
  GetTime = function() return now end
  LOG[#LOG + 1] = { id = 812, title = "Need for a Cure", complete = false, obj = { { "Venomtail Poison Sac: 0/4", false } } }
  local line = #LOG
  GetQuestTimers = function() return 2400 end
  GetQuestIndexForTimer = function(i) return i == 1 and line or nil end
  R.ReadLog()
  H.eq(R.TimeLeft(812), 2400, "40 minutes left")
  now = now + 61
  H.eq(math.floor(R.TimeLeft(812)), 2339, "it counts down")
  local NA = BBQ.NextAction
  local lines, ticking = NA.TimedLines({ kind = "work", quests = { 812 } })
  H.ok(ticking and lines[1]:find("Timed: 38:59 left", 1, true), tostring(lines and lines[1]))
  now = now + 2100
  lines = NA.TimedLines({ kind = "turnin", quests = { 812 } })
  H.ok(lines[1]:find(NS.UI.W.Hex(NS.UI.W.THEME.bad), 1, true) == 1 and lines[1]:find("3:59 left", 1, true), "red in the last 5 minutes: " .. lines[1])
  table.remove(LOG, line)
  GetQuestTimers, GetQuestIndexForTimer = nil, nil
  R.ReadLog()
  H.eq(R.TimeLeft(812), nil, "not in the log: no timer")
  lines, ticking = NA.TimedLines({ kind = "pickup", quests = { 812 } })
  H.ok(not ticking and lines[1]:find("Timed: 45:00 to finish once you take it.", 1, true), lines[1])
  H.eq(NA.TimedLines({ kind = "pickup", quests = { 788 } }), nil, "an untimed quest: nothing")
  local text = NA.WhyText({ kind = "pickup", quests = { 812 }, why = { "level 9" }, tips = { "Go now." } })
  H.ok(text:find("\nGo now.$") and not text:find("level 9", 1, true), "warning first, then the tips; no reasons: " .. text)
  text = NA.WhyText({ kind = "turnin", quests = { 788 }, travel = { "Fly from Crossroads to Orgrimmar." }, tips = { "Go now." } })
  H.eq(text, NS.UI.W.Hex(NS.UI.W.THEME.gold) .. "Fly from Crossroads to Orgrimmar.|r\nGo now.", "travel first, in yellow")
end)

T("BB's Tour Guide's own pictures: the logo, its round cut and the bug are 32-bit TGAs the game can load", function()
  local W = NS.UI.W
  for _, path in ipairs({ W.ICON, W.ICON_ROUND, W.BUG }) do
    local name = path:match("Media\\([%w_]+)$")
    H.ok(name and path:find("Interface\\AddOns\\BBQuest\\Media\\", 1, true) == 1, "addon path: " .. path)
    local f = io.open(ROOT .. "/BBQuest/Media/" .. tostring(name) .. ".tga", "rb")
    H.ok(f, "file exists: " .. tostring(name))
    if f then
      local h = f:read(18)
      f:close()
      local w, ht = h:byte(13) + 256 * h:byte(14), h:byte(15) + 256 * h:byte(16)
      local pow2 = function(n) return n > 0 and n <= 1024 and math.floor(math.log(n) / math.log(2) + 0.5) == math.log(n) / math.log(2) end
      H.eq(h:byte(3), 2, name .. ": uncompressed true-colour")
      H.eq(h:byte(17), 32, name .. ": 32 bits with alpha")
      H.ok(pow2(w) and pow2(ht), name .. ": power-of-two size " .. w .. "x" .. ht)
    end
  end
  local toc = io.open(ROOT .. "/BBQuest/BBQuest.toc", "rb"):read("*a")
  H.ok(toc:find("## IconTexture: Interface\\AddOns\\BBQuest\\Media\\logo", 1, true), "the addon list shows the logo")
end)

T("cues: a sound and a flash for a finished objective, a quest ready to turn in, a finished zone; the zone's progress shows", function()
  local played, clock = {}, 0
  PlaySound = function(id) played[#played + 1] = id end
  GetTime = function()
    clock = clock + 5
    return clock
  end
  local UC, NA = BBQ.UICues, BBQ.NextAction
  local saved = LOG
  local function last() return played[#played] end
  LOG = { { id = 788, title = "Cutting Teeth", complete = false, obj = { { "Mottled Boar slain: 9/10", false }, { "Other: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local n, flashes = #played, UC.flashed or 0
  LOG[1].obj[1] = { "Mottled Boar slain: 10/10", true }
  fire("QUEST_LOG_UPDATE")
  H.eq(last(), UC.SOUND.objective, "objective finished: a ping")
  H.eq(#played, n + 1, "one sound")
  H.ok((UC.flashed or 0) > flashes, "and a flash")
  LOG[1].obj[2] = { "Other: 1/1", true }
  LOG[1].complete = true
  fire("QUEST_LOG_UPDATE")
  H.eq(last(), UC.SOUND.ready, "ready to turn in: the quest-complete sound")
  -- a turn-in that finishes its zone
  local zp = R.ZoneProgress
  R.ZoneProgress = function() return { done = 3, open = 0, unknown = 0, excluded = 1, countable = 4 } end
  local before = #messages
  R.turnedIn[788] = true
  R.dirty = true
  R.Update()
  H.eq(last(), UC.SOUND.zone, "the fanfare")
  H.ok(messages[#messages]:find("complete! All 3 quests you can do there are done. (1 switched off or ignored)", 1, true), tostring(messages[#messages]))
  H.ok(#messages > before, "a line in chat")
  local st = UC.stamp
  H.ok(st and st._shown and st.stamp.big._text == "COMPLETE" and st.stamp.small._text == "DUROTAR",
    "the zone's stamp in the middle of the screen: " .. tostring(st and st.stamp.small._text))
  H.ok(st.stamp.third._text:find("^3 quests"), "the quests done (and the day) inside the ring: " .. tostring(st.stamp.third._text))
  st._scripts.OnUpdate(st, 10)
  H.no(st._shown, "gone after a few seconds")
  R.ZoneProgress = zp
  -- sounds off: the flash only
  R.SetSetting("sounds", false)
  n, flashes = #played, UC.flashed
  LOG[1].complete = false
  LOG[1].obj[2] = { "Other: 0/1", false }
  R.dirty = true
  R.Update()
  LOG[1].obj[2] = { "Other: 1/1", true }
  LOG[1].complete = true
  fire("QUEST_LOG_UPDATE")
  H.eq(#played, n, "no sound")
  H.ok(UC.flashed > flashes, "still a flash")
  R.SetSetting("sounds", true)
  -- the zone's progress is the passport stamp in the frame's corner (its tooltip has the full line), not a note
  local why = NA.frame.why._text
  H.ok(NA.frame.stamp._shown and NA.frame.stamp.small._text == "DUROTAR", "the stamp: " .. tostring(NA.frame.stamp.small._text))
  H.ok(NA.frame.stamp.big._text:find("^%d+/%d+$"), "the count: " .. tostring(NA.frame.stamp.big._text))
  H.ok(NA.progress:find("Durotar: ", 1, true) and NA.progress:find("quests done", 1, true), NA.progress)
  H.no(why:find("quests done", 1, true), "not in the notes: " .. why)
  H.eq(NA.StampName("Stonetalon Mountains"), "STONETALON")
  H.eq(NA.StampName("Hillsbrad Foothills"), "HILLSBRAD")
  H.eq(NA.StampName("Durotar"), "DUROTAR")
  H.eq(NA.StampName("The Barrens"), "BARRENS")
  H.no(why:find("yards", 1, true) or why:find("level %d"), "no distance or reasons in the step box: " .. why)
  LOG = saved
  PlaySound, GetTime = nil, nil
  R.dirty = true
  R.Update()
end)

T("play together: the log goes to the group, a member's log puts shared quests first, leaving forgets it", function()
  local sent = {}
  local oldName = UnitName
  local inGroup = false
  C_ChatInfo = { SendAddonMessage = function(p, text, ch) sent[#sent + 1] = { p, text, ch } end }
  IsInGroup = function() return inGroup end
  IsInRaid = function() return false end
  UnitName = function(u)
    if u == "party1" then return inGroup and "Nivia" or nil end
    return "Tester"
  end
  local G, TG = BBQ.Group, BBQ.Together
  G.SendLog(true)
  H.eq(#sent, 0, "not in a group: nothing sent")
  inGroup = true
  fire("GROUP_ROSTER_UPDATE")
  H.eq(sent[1] and sent[1][2], "R1", "joining asks the others for their logs")
  H.eq(sent[1][3], "PARTY")
  H.ok(sent[2] and sent[2][2]:find("^L1:%d+:1/1:"), "and sends this log: " .. tostring(sent[2] and sent[2][2]))
  -- Nivia has a quest of this route that is not first
  local idx, id
  for i, s in ipairs(R.route.steps) do
    if i > 1 and s.kind == "pickup" then
      idx, id = i, s.quests[1]
      break
    end
  end
  H.ok(id, "a later pickup in the route")
  fire("CHAT_MSG_ADDON", "BBQuest", TG.Encode({ { id = id } }, 1)[1], "PARTY", "Nivia-Realm")
  H.deepEq(G.Partners(), { "Nivia" })
  local now = H.StepIndex(R.route, "pickup", id)
  H.ok(now and now < idx, string.format("shared quest moved up: %d -> %s", idx, tostring(now)))
  H.ok(R.route.steps[now].together and table.concat(R.route.steps[now].why, "|"):find("Nivia has ", 1, true), "the step says so")
  H.ok(table.concat(R.route.steps[now].tips, "|"):find("Nivia has this quest too.", 1, true), "and the step box, briefly")
  local count = #sent
  fire("CHAT_MSG_ADDON", "BBQuest", "R1", "PARTY", "Nivia-Realm")
  H.ok(#sent > count, "a request is answered with this log")
  fire("CHAT_MSG_ADDON", "BBQuest", TG.Encode({ { id = 1 } }, 1)[1], "PARTY", "Tester")
  H.deepEq(G.Partners(), { "Nivia" }, "your own messages are not a partner")
  -- the sender in a longer form than UnitName("player") gives (with Play together on, your own character, in a longer
  -- form, was shown as a partner who has this quest too)
  for _, me in ipairs({ "Tester Grey", "Tester-Some Realm", "Tester - Realm" }) do
    fire("CHAT_MSG_ADDON", "BBQuest", TG.Encode({ { id = 1 } }, 1)[1], "PARTY", me)
    H.deepEq(G.Partners(), { "Nivia" }, "your own messages as " .. me)
  end
  fire("CHAT_MSG_ADDON", "BBQuest", TG.Encode({ { id = 1 } }, 1)[1], "PARTY", "Testerella")
  H.ok(G.inbox.logs.Testerella, "a member whose name only starts like yours is a partner")
  G.inbox.logs.Testerella = nil
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  inGroup = false
  fire("GROUP_ROSTER_UPDATE")
  H.deepEq(G.Partners(), {}, "out of the group: forgotten")
  for _, s in ipairs(R.route.steps) do H.no(s.together, "no shared steps left") end
  R.SetSetting("together", false)
  inGroup = true
  count = #sent
  G.LogChanged()
  G.SendLog()
  H.eq(#sent, count, "switched off: nothing sent")
  R.SetSetting("together", true)
  inGroup = false
  C_ChatInfo, IsInGroup, IsInRaid, UnitName = nil, nil, nil, oldName
end)

T("next zone: the frame says how to get there, in yellow (hearthstone, zeppelin)", function()
  local saved = R.route
  R.route = { steps = {}, keys = {}, waitingForRoom = 0, notes = {},
              suggestions = { { map = 215, name = "Mulgore", pickups = { 1 }, turnins = {}, point = { map = 215, x = 47, y = 60 },
                why = { "18 quests to pick up, level 2-10", "about 6130 yd from you" },
                how = "hearth to Undercity, then by zeppelin near Undercity to near Orgrimmar (transfer counted as a fixed penalty, not a time)" } } }
  local NA = BBQ.NextAction
  NA.Refresh(R.route)
  local gold = NS.UI.W.Hex(NS.UI.W.THEME.gold)
  H.eq(NA.frame.text._text, "Next zone: Mulgore")
  local why = NA.frame.why._text
  H.ok(why:find("18 quests to pick up, level 2-10\n" .. gold .. "Use your hearthstone (Undercity).|r\n" .. gold
    .. "Take the zeppelin to Orgrimmar.|r", 1, true), why)
  H.no(why:find("yd", 1, true), "no distance")
  R.route = saved
  NA.Refresh(R.route)
end)

T("TomTom: dead or a ghost, the corpse arrow is left alone; alive again, the arrow points to the step", function()
  local added, removed = {}, 0
  TomTom = { AddWaypoint = function(_, map, x, y, o)
    added[#added + 1] = { map, x, y, o.title }
    return #added
  end,
             RemoveWaypoint = function() removed = removed + 1 end }
  local saved, savedPos = R.route, R.pos
  R.pos = { map = 1420, x = 50, y = 50 }
  local step = { kind = "work", key = "work:1@1420", quests = { 4641 }, loc = { map = 1420, x = 22.7, y = 44.7 }, why = {} }
  R.route = { steps = { step }, keys = { step.key } }
  BBQ.MapPins.uidKey = nil
  BBQ.MapPins.TomTom()
  H.eq(#added, 1, "alive: the step's point")
  local dead = true
  UnitIsDeadOrGhost = function(u) return u == "player" and dead end
  step.loc = { map = 1420, x = 30, y = 52 } -- the route moves on while you run back
  BBQ.MapPins.TomTom()
  H.eq(#added, 1, "a ghost: nothing added (TomTom's corpse arrow stays)")
  H.eq(removed, 0, "nothing removed")
  dead = false
  fire("PLAYER_UNGHOST")
  H.eq(#added, 2, "back in your body: the arrow points to the step again")
  H.eq(added[2][2], 0.30, "at its new place")
  UnitIsDeadOrGhost = nil
  R.route, R.pos, TomTom = saved, savedPos, nil
  BBQ.MapPins.TomTom()
end)

T("trainer reminder: at level 4, 8, 12, ...; fades on its own; never in combat; can be switched off", function()
  local TR = BBQ.Trainer
  local f = TR.frame
  H.ok(f and not f:IsShown(), "hidden at first")
  H.ok(TR.Due(4) and TR.Due(8) and TR.Due(12) and TR.Due(60), "every 4 levels")
  H.no(TR.Due(2) or TR.Due(3) or TR.Due(5) or TR.Due(0) or TR.Due(nil), "not between")
  fire("PLAYER_LEVEL_UP", 5)
  H.no(f:IsShown(), "level 5: nothing")
  fire("PLAYER_LEVEL_UP", 8)
  H.ok(f:IsShown(), "level 8: shown")
  H.eq(f.title._text, "Level 8!")
  H.eq(f.text._text, "Visit your Warrior trainer to learn new spells.")
  f._scripts.OnUpdate(f, TR.FADE_IN + TR.HOLD + TR.FADE_OUT + 0.1)
  H.no(f:IsShown(), "gone on its own")
  -- a level-up in combat: shown once combat ends
  local combat = true
  InCombatLockdown = function() return combat end
  fire("PLAYER_LEVEL_UP", 12)
  H.no(f:IsShown(), "not in combat")
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  H.ok(f:IsShown() and f.title._text == "Level 12!", "after combat")
  -- combat starting while it shows: hidden, back after combat
  combat = true
  fire("PLAYER_REGEN_DISABLED")
  H.no(f:IsShown(), "hidden when combat starts")
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  H.ok(f:IsShown(), "back after combat")
  f:Hide()
  InCombatLockdown = nil
  -- switched off
  R.SetSetting("trainer", false)
  fire("PLAYER_LEVEL_UP", 16)
  H.no(f:IsShown(), "off: nothing")
  R.SetSetting("trainer", true)
end)

T("inside Ruins of Lordaeron: the quests that start from the Abominable Head and the Crest are listed, Use item once looted", function()
  local savedLevel, bags = UnitLevel, {}
  UnitLevel = function() return 22 end
  local savedCount = GetItemCount
  GetItemCount = function(id) return bags[id] or 0 end
  IsInInstance = function() return true, "party" end
  GetInstanceInfo = function() return "Ruins of Lordaeron", "party" end
  R.dirty = true
  R.Update()
  local NA = BBQ.NextAction
  local why = NA.frame.why._text
  H.ok(why:find("Unending Torment", 1, true) and why:find("Starts from Abominable Head: dropped by ", 1, true), "the head: " .. why)
  H.ok(why:find("Crest of Lordaeron", 1, true) and why:find("Starts from Crest of Lordaeron: find it in here and click it.", 1, true), "the crest: " .. why)
  bags[280438] = 1 -- the Abominable Head looted: the bag event alone refreshes the frame
  fire("BAG_UPDATE_DELAYED")
  why = NA.frame.why._text
  H.ok(why:find("Use Abominable Head to start it.", 1, true), "looted: use it: " .. why)
  H.eq(NA.cur.insideUse, 280438, "the Use item button gets the head")
  IsInInstance, GetInstanceInfo, UnitLevel, GetItemCount = nil, nil, savedLevel, savedCount
  R.dirty = true
  R.Update()
end)

T("dungeon run: a quest of the dungeon still to finish inside comes after the chains, before its own turn-ins elsewhere", function()
  local savedLevel, savedLog = UnitLevel, LOG
  UnitLevel = function() return 22 end
  local include = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  LOG = { { id = 97288, title = "Unending Torment", obj = { { "Toxic Skullcap: 0/1", false }, { "Blisterweed: 1/1", true },
            { "Essence of Agony: 0/1", false } } },
          { id = 92401, title = "A Frightened Request", complete = true, obj = {} } }
  R.StartRun("Ruins of Lordaeron")
  R.dirty = true
  R.Update()
  H.ok(R.route.steps[1], "the route itself has an outside step: " .. tostring(R.route.steps[1] and R.route.steps[1].key))
  -- the run still gathers the dungeon's quests (Rear Guard Patrol, A Recipe For Death ... lead to them): the route first
  local f = BBQ.NextAction.frame
  H.eq(R.RunFirst(), nil, "chain quests left outside: follow the route")
  H.ok(f.text._text ~= "Run Ruins of Lordaeron", "the route's step: " .. tostring(f.text._text))
  -- only the dungeon's own quests left outside (the turn-in of A Frightened Request): run the dungeon first
  local full = R.route
  local own = {}
  for _, st in ipairs(full.steps) do
    if st.kind == "turnin" and st.quests[1] == 92401 then own[1] = st end
  end
  H.ok(own[1], "the turn-in of A Frightened Request is in the route")
  R.route = { steps = own, notes = {} }
  H.deepEq(R.RunFirst(), { 97288 }, "Unending Torment is left inside")
  BBQ.NextAction.Refresh(R.route)
  H.eq(f.text._text, "Run Ruins of Lordaeron", "the frame says to run the dungeon")
  local why = f.why._text
  H.ok(why:find("Finish these inside first:", 1, true) and why:find("Unending Torment", 1, true)
    and why:find("Toxic Skullcap: 0/1", 1, true), "what is left: " .. why)
  H.no(why:find("Frightened", 1, true), "not the turn-in")
  -- the arrow leaves the turn-in alone too
  local added = {}
  TomTom = { AddWaypoint = function(_, m, x, y, o)
    added[#added + 1] = o.title
    return #added
  end, RemoveWaypoint = function() end }
  BBQ.MapPins.uidKey = nil
  BBQ.MapPins.TomTom()
  H.eq(#added, 0, "no arrow to the turn-in: " .. tostring(added[1]))
  -- done inside: the turn-ins again
  LOG[1].complete = true
  for _, o in ipairs(LOG[1].obj) do o[2] = true end
  R.dirty = true
  R.Update()
  H.eq(R.RunFirst(), nil, "nothing left inside")
  H.ok(f.text._text ~= "Run Ruins of Lordaeron", "the outside steps again: " .. f.text._text)
  TomTom = nil
  R.StopRun(true)
  R.SetInclude("dungeon", include)
  UnitLevel, LOG = savedLevel, savedLog
  R.dirty = true
  R.Update()
end)

T("Wailing Caverns run with Deviate Eradication in the log: the chains and pick-ups outside come first", function()
  local savedLevel, savedLog = UnitLevel, LOG
  UnitLevel = function() return 23 end
  local include = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  LOG = { { id = 1487, title = "Deviate Eradication", obj = { { "Deviate Ravager slain: 0/7", false },
            { "Deviate Viper slain: 0/7", false }, { "Deviate Shambler slain: 0/7", false }, { "Deviate Dreadfang slain: 0/7", false } } } }
  R.StartRun("Wailing Caverns")
  R.dirty = true
  R.Update()
  for _, id in ipairs({ 962, 959, 914, 870 }) do
    H.ok(H.StepIndex(R.route, "pickup", id), "the run picks up " .. R.model:Quest(id).name)
  end
  H.eq(R.RunFirst(), nil, "quests still to gather: no 'finish these inside first'")
  H.ok(BBQ.NextAction.frame.text._text ~= "Run Wailing Caverns", "the frame shows the route: " .. tostring(BBQ.NextAction.frame.text._text))
  -- Deviate Hides in the log: done in the dungeon on the run, not in the cave in front of it
  LOG[#LOG + 1] = { id = 1486, title = "Deviate Hides", obj = { { "Deviate Hide: 0/20", false } } }
  R.dirty = true
  R.Update()
  H.no(H.StepIndex(R.route, "work", 1486), "no outside work for the hides before the dungeon")
  H.ok(R.route.notes[1486] and R.route.notes[1486]:find("done inside Wailing Caverns first", 1, true), tostring(R.route.notes[1486]))
  -- only the dungeon's own quests left: the hides are listed with what to finish inside
  local full = R.route
  R.route = { steps = {}, notes = {} }
  H.ok(H.contains(R.RunFirst() or {}, 1486), "finish inside: the hides too")
  -- the list also names the quest that starts from an item found inside (Glowing Shard, from Mutanus)
  local text = BBQ.NextAction.InsideText(R.RunFirstItems(R.RunFirst()))
  H.ok(text:find("Glowing Shard", 1, true) and text:find("Starts from", 1, true), "the item-started quest: " .. text)
  R.route = full
  -- in the dungeon, then out again with hides still missing: now the cave outside
  IsInInstance = function() return true, "party" end
  GetInstanceInfo = function() return "Wailing Caverns", "party" end
  R.dirty = true
  R.Update()
  H.eq(BBQ.Store.char.dungeonRunEntered, "Wailing Caverns", "been inside on this run")
  IsInInstance, GetInstanceInfo = nil, nil
  R.dirty = true
  R.Update()
  H.ok(H.StepIndex(R.route, "work", 1486), "after the dungeon: the hides left are routed outside")
  R.StopRun(true)
  H.eq(BBQ.Store.char.dungeonRunEntered, nil, "a new run starts outside again")
  R.SetInclude("dungeon", include)
  UnitLevel, LOG = savedLevel, savedLog
  R.dirty = true
  R.Update()
end)

T("Skyborne: race ids 95/96 are the race masks' bits 33/34, so Reading the Leylines (92597) is for a High Order Skyborne", function()
  local E = BBQ.Eligibility
  H.eq(E.RaceBit(95), 33, "High Order")
  H.eq(E.RaceBit(96), 34, "Windshaper")
  H.eq(E.RaceBit(2), 2, "Orc")
  H.eq(E.RaceBit(nil), nil, "unknown")
  local savedRace, savedFaction, savedFlagged = UnitRace, UnitFactionGroup, flagged[92461]
  -- the case: a High Order Skyborne (Alliance) who has done Harmony in Balance (92461)
  UnitRace = function() return "High Order Skyborne", "Skyborne", 95 end
  UnitFactionGroup = function() return "Alliance" end
  flagged[92461] = true
  R.dirty = true
  R.Update()
  local st, info = R.eval.state[92597], R.eval.info[92597] or {}
  H.ok(st ~= "ineligible" and st ~= "unknown", "High Order: " .. tostring(st) .. " " .. tostring(info.reason))
  -- a Windshaper Skyborne (Horde) does not get it
  UnitRace = function() return "Windshaper Skyborne", "Skyborne", 96 end
  UnitFactionGroup = function() return "Horde" end
  R.dirty = true
  R.Update()
  H.eq(R.eval.state[92597], "ineligible", "Windshaper: not for them")
  UnitRace, UnitFactionGroup, flagged[92461] = savedRace, savedFaction, savedFlagged
  R.dirty = true
  R.Update()
end)

T("The Ancient Hilt (93161) only shows with the Night Watchman's Torch: left out of the route until it is in your bags", function()
  local savedCount, savedC = GetItemCount, C_Item
  local torch = false
  GetItemCount = function(id, ...)
    if id == 280612 then return torch and 1 or 0 end
    return savedCount and savedCount(id, ...) or 0
  end
  C_Item = nil
  -- its record counts as an event quest (its QuestSort): on, as in the case
  local wasEvent = BBQ.Store.Settings().include.event
  R.SetInclude("event", true)
  R.dirty = true
  R.Update()
  H.note("93161 for the orc: " .. tostring(R.eval.state[93161]) .. " " .. tostring(R.eval.info[93161].reason) .. " " .. tostring(R.eval.info[93161].kind))
  H.eq(R.eval.state[93161], "blocked_prereq", "no torch: waits")
  H.eq(R.eval.info[93161].item, 280612, "for the torch")
  local why = BBQ.Eligibility.Explain(R.model, "blocked_prereq", R.eval.info[93161])
  H.ok(why:find("Night Watchman's Torch", 1, true), why)
  for _, s in ipairs(R.route.steps) do
    for _, id in ipairs(s.quests) do H.ok(id ~= 93161 and id ~= 97029, "not routed: " .. BBQ.Planner.StepText(R.model, s)) end
  end
  -- the torch comes into the bags: the bag update evaluates again, and the quest opens
  torch = true
  fire("BAG_UPDATE_DELAYED")
  R.Update()
  H.ok(R.eval.state[93161] ~= "blocked_prereq", "with the torch: " .. tostring(R.eval.state[93161]))
  torch = false
  GetItemCount, C_Item = savedCount, savedC
  R.SetInclude("event", wasEvent)
  R.dirty = true
  R.Update()
end)

T("A Moon-Kissed Blade: each dungeon run lists only its own part (lumber: Deadmines, ingot: Shadowfang Keep, gem: a quest outside)", function()
  local savedLevel, savedLog, savedRace, savedClass = UnitLevel, LOG, UnitRace, UnitClass
  UnitLevel = function() return 23 end
  -- the case: an Undead paladin (the quest is for them only)
  UnitRace = function() return "Undead", "Scourge", 5 end
  UnitClass = function() return "Paladin", "PALADIN", 2 end
  local include = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  local DR = BBQ.DungeonRun
  local function blade(lumber)
    return { id = 95036, title = "A Moon-Kissed Blade", obj = { { "Collect the note from Trevan: 1/1", true },
      { "Whitestone Oak Lumber: " .. (lumber and "1/1" or "0/1"), lumber }, { "Enchanted Silver Ingot: 0/1", false },
      { "Purified Kor Gem: 0/1", false } } }
  end
  -- the lumber still to get: the Deadmines lists the lumber only, and where the rest is
  -- the test character (an orc warrior) has nothing there of its own, so an update ends the run: set it after each
  local function update(log)
    LOG = log
    R.dirty = true
    R.Update()
    BBQ.Store.char.dungeonRun = "The Deadmines"
  end
  update({ blade(false) })
  local full = R.route
  R.route = { steps = {}, notes = {} }
  H.ok(H.contains(R.RunFirst() or {}, 95036), "lumber to get: finish it inside the Deadmines")
  H.ok(H.contains(R.RunFocus().own, 95036), "lumber to get: one of the Deadmines run's quests")
  local text = BBQ.NextAction.InsideText(R.RunFirstItems(R.RunFirst()))
  H.ok(text:find("Whitestone Oak Lumber", 1, true), text)
  H.no(text:find("Ingot: 0/1", 1, true) or text:find("Gem: 0/1", 1, true), "no objectives of other places: " .. text)
  H.ok(text:find("Enchanted Silver Ingot in Shadowfang Keep", 1, true) and text:find("Purified Kor Gem from Seeking the Kor Gem", 1, true),
    "says where the rest is: " .. text)
  -- the lumber done (the case seen in game): nothing of it left in the Deadmines
  update({ blade(true) })
  R.route = { steps = {}, notes = {} }
  H.no(H.contains(R.RunFirst() or {}, 95036), "lumber done: not 'finish these inside first' in the Deadmines")
  H.no(H.contains(R.RunFocus().own, 95036), "lumber done: no longer one of the Deadmines run's quests")
  local list = BBQ.DungeonRun.Suggestions(R.model, R.eval, { level = 23, dungeons = { { "The Deadmines", false, 15, { 95036 } } },
    levels = NS.DUNGEON_LEVELS, progress = R.Progress() })
  H.eq(#list, 0, "lumber done: the Deadmines is not offered for it")
  -- Old Fire-Eye (the end of the chain, outdoors in Silverpine Forest) is no Deadmines quest: with the lumber done,
  -- the Deadmines run had "1 quests to do inside" and nothing to do; now nothing is left there
  H.eq(R.model.dungeonQuests[95140], nil, "Old Fire-Eye: not a dungeon quest")
  for _, d in ipairs(NS.DUNGEON_QUESTS) do
    if d[1] == "The Deadmines" then
      local set, own = DR.DropDoneParts(R.model, R.Progress(), d[1], DR.Chain(R.model, R.eval, d[4]))
      H.eq(#own, 0, "nothing left in the Deadmines: " .. table.concat(own, ","))
    end
  end
  -- so the run ends by itself on the next update: no need to go back in
  BBQ.Store.char.dungeonRun = "The Deadmines"
  R.dirty = true
  R.Update()
  H.eq(BBQ.Store.char.dungeonRun, nil, "the Deadmines run is done")
  BBQ.Store.char.dungeonRun = "The Deadmines"
  -- in Shadowfang Keep: the ingot, and the gem from its quest outside
  local items = DR.Inside(R.model, R.eval, R.Progress(), { 95036 }, nil, "Shadowfang Keep")
  text = BBQ.NextAction.InsideText(items)
  H.ok(text:find("Enchanted Silver Ingot: 0/1", 1, true), text)
  H.no(text:find("Whitestone", 1, true), "not the lumber: " .. text)
  H.ok(text:find("Purified Kor Gem from Seeking the Kor Gem", 1, true), text)
  R.route = full
  BBQ.Store.char.dungeonRun = nil
  R.SetInclude("dungeon", include)
  UnitLevel, LOG, UnitRace, UnitClass = savedLevel, savedLog, savedRace, savedClass
  R.dirty = true
  R.Update()
end)

T("Unending Torment's items in Undercity: buy the Toxic Skullcap from Tawny Grisette, the Essence of Agony from a vendor", function()
  local savedLevel, savedLog, savedMap = UnitLevel, LOG, C_Map.GetBestMapForUnit
  UnitLevel = function() return 22 end
  C_Map.GetBestMapForUnit = function() return 1458 end
  LOG = { { id = 97291, title = "Unending Torment", obj = { { "Toxic Skullcap: 0/1", false }, { "Blisterweed: 1/1", true },
            { "Essence of Agony: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local text = {}
  for _, st in ipairs(R.route.steps) do
    if st.kind == "work" then
      for _, q in ipairs(st.quests) do
        if q == 97291 then text[#text + 1] = BBQ.NextAction.StepText(st) end
      end
    end
  end
  local all = table.concat(text, " / ")
  H.ok(all:find("Buy Toxic Skullcap from Tawny Grisette", 1, true), "the skullcap: " .. all)
  H.ok(all:find("Buy Essence of Agony from ", 1, true), "the essence: " .. all)
  H.no(all:find("Blisterweed", 1, true), "Blisterweed is done: " .. all)
  H.eq(R.RunFirst(), nil, "nothing left 'inside'")
  UnitLevel, LOG, C_Map.GetBestMapForUnit = savedLevel, savedLog, savedMap
  R.dirty = true
  R.Update()
end)

T("Beer Basted Boar Ribs (384): buy the Rhapsody Malt from an innkeeper, though the data also says he drops it", function()
  -- the step said "Collect Rhapsody Malt 0/1", not where to buy it (QuestieDB lists Innkeeper
  -- Belm and the other sellers as dropping it too)
  local savedLevel, savedLog, savedMap, savedPos = UnitLevel, LOG, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
  local savedRace, savedFaction = UnitRace, UnitFactionGroup
  UnitLevel = function() return 7 end
  UnitRace = function() return "Dwarf", "Dwarf", 3 end
  UnitFactionGroup = function() return "Alliance" end
  C_Map.GetBestMapForUnit = function() return 1426 end
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.453, 0.641 end } end
  LOG = { { id = 384, title = "Beer Basted Boar Ribs", obj = { { "Crag Boar Rib: 6/6", true }, { "Rhapsody Malt: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local text = {}
  for _, st in ipairs(R.route.steps) do
    if st.kind == "work" and H.contains(st.quests, 384) then text[#text + 1] = BBQ.NextAction.StepText(st) end
  end
  local all = table.concat(text, " / ")
  H.ok(all:find("Buy Rhapsody Malt from ", 1, true), "where to buy it: " .. all .. " || route: " .. H.Describe(R.model, R.route) .. " || note: " .. tostring(R.route.notes[384]))
  H.no(all:find("Collect Rhapsody Malt", 1, true), "not 'collect': " .. all)
  UnitLevel, LOG, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedLevel, savedLog, savedMap, savedPos
  UnitRace, UnitFactionGroup = savedRace, savedFaction
  R.dirty = true
  R.Update()
end)

T("next-step frame: wide enough for its longest line (360 to 560), so a target and its count stay on one line", function()
  local NA = BBQ.NextAction
  local f = NA.frame
  NA.WantWidth(f) -- creates the measuring string
  local m = NA.measure
  m.GetUnboundedStringWidth = function(self) return #(self._text or "") * 6 end
  local savedText, savedWhy = f.text._text, f.why._text
  f.text._text, f.why._text = "Short", "Undercity: 20/126 quests done"
  H.eq(NA.WantWidth(f), 360, "short text: the normal width")
  f.text._text = "Objectives for Unending Torment\n  Buy Essence of Agony from Ezekiel Graves   0/1"
  local w = NA.WantWidth(f)
  H.ok(w > 360 and w <= 560, "a long line: wider: " .. w)
  H.eq(w, math.ceil(#"  Buy Essence of Agony from Ezekiel Graves   0/1" * 6 + 8 + 2 + 16 + 6 + 8 + NA.STAMP_ROOM + 4),
    "measured from the longest line, leaving room for the stamp")
  f.text._text = string.rep("x", 200)
  H.eq(NA.WantWidth(f), 560, "at most 560")
  local set
  local realSet = f.SetWidth
  f.SetWidth = function(_, v) set = v end
  NA.Fit(f)
  H.eq(set, 560, "Fit sets it")
  f.SetWidth, f.text._text, f.why._text = realSet, savedText, savedWhy
  m.GetUnboundedStringWidth = nil
end)

T("vendor window: the items a quest in the log still needs glow, a chat line says what to buy (Unending Torment)", function()
  local savedLog = LOG
  LOG = { { id = 97291, title = "Unending Torment", obj = { { "Toxic Skullcap: 0/1", false }, { "Blisterweed: 1/1", true },
            { "Essence of Agony: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local Mer = BBQ.Merchant
  local w = Mer.Wanted()
  H.ok(w[281246] and w[8923], "the skullcap and the essence are wanted")
  H.no(w[281300], "Blisterweed is done")
  local stock = { 159, 281246, 2320, 8923 } -- water, Toxic Skullcap, thread, Essence of Agony
  function GetMerchantNumItems() return #stock end
  function GetMerchantItemLink(i) return stock[i] and ("|Hitem:" .. stock[i] .. "::::|h[x]|h") end
  MERCHANT_ITEMS_PER_PAGE = 10
  MerchantFrame = { page = 1, selectedTab = 1 }
  for i = 1, 10 do _G["MerchantItem" .. i .. "ItemButton"] = CreateFrame("Button") end
  local before = #messages
  fire("MERCHANT_SHOW")
  H.eq(Mer.shown, 2, "two buttons glow")
  H.ok(Mer.glows[_G.MerchantItem2ItemButton] and Mer.glows[_G.MerchantItem4ItemButton], "slots 2 and 4")
  H.no(Mer.glows[_G.MerchantItem1ItemButton], "not the water")
  H.ok(#messages > before and messages[#messages]:find("Buy here: Toxic Skullcap (Unending Torment), Essence of Agony (Unending Torment)", 1, true),
    tostring(messages[#messages]))
  -- bought the skullcap: the log says 1/1, the next update leaves only the essence
  LOG[1].obj[1] = { "Toxic Skullcap: 1/1", true }
  R.dirty = true
  R.Update()
  fire("MERCHANT_SHOW")
  H.eq(Mer.shown, 1, "only the essence now")
  H.no(Mer.glows[_G.MerchantItem2ItemButton]:IsShown(), "the skullcap's glow is off")
  -- the buyback tab: nothing glows
  MerchantFrame.selectedTab = 2
  fire("MERCHANT_UPDATE")
  H.eq(Mer.shown, 0, "buyback: no glow")
  -- a vendor with nothing wanted: no chat line
  stock = { 159 }
  MerchantFrame.selectedTab = 1
  before = #messages
  fire("MERCHANT_SHOW")
  H.eq(#messages, before, "nothing to buy here: no line")
  H.eq(Mer.shown, 0)
  GetMerchantNumItems, GetMerchantItemLink, MerchantFrame = nil, nil, nil
  for i = 1, 10 do _G["MerchantItem" .. i .. "ItemButton"] = nil end
  LOG = savedLog
  R.dirty = true
  R.Update()
end)

T("Unending Torment (97292): use the Hissing Serum at Othmar's Head, with the Use item button", function()
  local savedLevel, savedLog, savedMap, savedCount = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount
  UnitLevel = function() return 21 end
  C_Map.GetBestMapForUnit = function() return 1458 end
  GetItemCount = function(id) return id == 281327 and 1 or 0 end
  LOG = { { id = 97292, title = "Unending Torment", obj = { { "Hissing Serum administered: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local step
  for _, s in ipairs(R.route.steps) do
    if s.kind == "work" and s.quests[1] == 97292 then
      step = s
      break
    end
  end
  H.ok(step, "a work step")
  local text = BBQ.NextAction.StepText(step)
  H.ok(text:find("Use Hissing Serum at Othmar's Head", 1, true), text)
  H.ok(text:find("0/1", 1, true), "the count from the log line: " .. text)
  H.eq(BBQ.NextAction.UsableItem(step), 281327, "the Use item button gets the serum")
  LOG[1].obj[1] = { "Hissing Serum administered: 1/1", true }
  R.dirty = true
  R.Update()
  for _, s in ipairs(R.route.steps) do H.no(s.kind == "work" and s.quests[1] == 97292, "done: no more work step") end
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount = savedLevel, savedLog, savedMap, savedCount
  R.dirty = true
  R.Update()
end)

T("Traditions of the Bluff (97485): buy the four items, then combine them and use the incense at the burner", function()
  local savedLevel, savedLog, savedMap, savedCount = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount
  local bags = {}
  UnitLevel = function() return 24 end
  C_Map.GetBestMapForUnit = function() return 1456 end
  GetItemCount = function(id) return bags[id] or 0 end
  LOG = { { id = 97485, title = "Traditions of the Bluff", obj = { { "Incense Burner used: 0/1", false } } } }
  local function first()
    R.dirty = true
    R.Update()
    for _, s in ipairs(R.route.steps) do
      if s.kind == "work" and s.quests[1] == 97485 then return s end
    end
  end
  local text = BBQ.NextAction.StepText(first())
  H.ok(text:find("Buy Bundle of Herbs from Nida Winterhoof", 1, true) and text:find("Buy Ceremonial Flint and Tinder", 1, true), text)
  H.no(text:find("Incense Burner", 1, true), "the burner after the buying: " .. text)
  bags = { [278079] = 1, [278080] = 1, [278081] = 1, [278083] = 1 }
  local step = first()
  text = BBQ.NextAction.StepText(step)
  H.ok(text:find("Use Prepared Incense at Incense Burner", 1, true), text)
  H.ok(text:find("Combine the items you bought into Prepared Incense first", 1, true), "how it is made: " .. text)
  bags = { [278078] = 1 }
  step = first()
  text = BBQ.NextAction.StepText(step)
  H.no(text:find("Combine", 1, true), "made: no combine line: " .. text)
  H.eq(BBQ.NextAction.UsableItem(step), 278078, "the Use item button gets the incense")
  -- the vendor window: the items still to buy glow, the ones in your bags do not
  local Mer = BBQ.Merchant
  bags = { [278079] = 1 }
  R.dirty = true
  R.Update()
  local w = Mer.Wanted()
  H.ok(w[278080] and w[278081] and w[278083], "the three not bought are wanted")
  H.no(w[278079], "the herbs are in the bags")
  local stock = { 2320, 278080 } -- Coarse Thread, Bundle of Dried Cedar Twigs (Nata Dawnstrider)
  function GetMerchantNumItems() return #stock end
  function GetMerchantItemLink(i) return stock[i] and ("|Hitem:" .. stock[i] .. "::::|h[x]|h") end
  MERCHANT_ITEMS_PER_PAGE = 10
  MerchantFrame = CreateFrame("Frame")
  MerchantFrame.page, MerchantFrame.selectedTab = 1, 1
  MerchantFrame:Show()
  for i = 1, 10 do _G["MerchantItem" .. i .. "ItemButton"] = CreateFrame("Button") end
  local before = #messages
  fire("MERCHANT_SHOW")
  H.eq(Mer.shown, 1, "the twigs glow")
  H.ok(Mer.glows[_G.MerchantItem2ItemButton] and Mer.glows[_G.MerchantItem2ItemButton]:IsShown(), "slot 2")
  H.ok(#messages > before and messages[#messages]:find("Buy here: Bundle of Dried Cedar Twigs (Traditions of the Bluff)", 1, true),
    tostring(messages[#messages]))
  -- bought with the window open: the glow goes off
  bags[278080] = 1
  fire("BAG_UPDATE_DELAYED")
  H.eq(Mer.shown, 0, "bought: no glow")
  GetMerchantNumItems, GetMerchantItemLink, MerchantFrame = nil, nil, nil
  for i = 1, 10 do _G["MerchantItem" .. i .. "ItemButton"] = nil end
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount = savedLevel, savedLog, savedMap, savedCount
  R.dirty = true
  R.Update()
end)

T("Kyle's Gone Missing! (99411): get the Tender Strider Meat, then use it on Kyle (not kill him), with the Use item button", function()
  local savedLevel, savedLog, savedMap, savedCount = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount
  local bags = {}
  UnitLevel = function() return 7 end
  C_Map.GetBestMapForUnit = function() return 1412 end
  GetItemCount = function(id) return bags[id] or 0 end
  LOG = { { id = 99411, title = "Kyle's Gone Missing!", obj = { { "Kyle Fed: 0/1", false } } } }
  local function work()
    R.dirty = true
    R.Update()
    for _, s in ipairs(R.route.steps) do
      if s.kind == "work" and H.contains(s.quests, 99411) then return s end
    end
  end
  local text = BBQ.NextAction.StepText(work())
  H.ok(text:find("Collect Tender Strider Meat", 1, true), "the meat first: " .. text)
  H.no(text:find("Kyle the Frenzied", 1, true), "Kyle after the meat: " .. text)
  bags = { [287505] = 1 }
  local step = work()
  text = BBQ.NextAction.StepText(step)
  H.ok(text:find("Use Tender Strider Meat on Kyle the Frenzied", 1, true), text)
  H.no(text:find("Kill", 1, true), "Kyle is fed, not killed: " .. text)
  H.eq(BBQ.NextAction.UsableItem(step), 287505, "the Use item button gets the meat")
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount = savedLevel, savedLog, savedMap, savedCount
  R.dirty = true
  R.Update()
end)

T("Lazy Peons (5441) and Hidden Enemies (5727): items the giver hands you get the Use item button", function()
  local savedLevel, savedLog, savedMap, savedCount, savedSpell = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell
  UnitLevel = function() return 5 end
  C_Map.GetBestMapForUnit = function() return 1411 end
  GetItemCount = function(id) return id == 16114 and 1 or 0 end
  LOG = { { id = 5441, title = "Lazy Peons", obj = { { "Peons Awoken: 0/5", false } } } }
  R.dirty = true
  R.Update()
  local step
  for _, s in ipairs(R.route.steps) do
    if s.kind == "work" and H.contains(s.quests, 5441) then
      step = s
      break
    end
  end
  H.ok(step, "a work step")
  H.ok(BBQ.NextAction.StepText(step):find("Use Foreman's Blackjack on Lazy Peon", 1, true), BBQ.NextAction.StepText(step))
  H.eq(BBQ.NextAction.UsableItem(step), 16114, "the Foreman's Blackjack, used on a friendly peon")
  -- Hidden Enemies: the Lieutenant's Insignia the giver hands you is used on no creature of the quest: the button
  -- comes from the item itself, only when the game says it has a use
  C_Map.GetBestMapForUnit = function() return 1454 end
  UnitLevel = function() return 16 end
  GetItemCount = function(id) return id == 14544 and 1 or 0 end
  LOG = { { id = 5727, title = "Hidden Enemies", obj = { { "Gossip Thrall: 0/1", false } } } }
  R.dirty = true
  R.Update()
  step = nil
  for _, s in ipairs(R.route.steps) do
    if s.kind == "work" and H.contains(s.quests, 5727) then
      step = s
      break
    end
  end
  H.ok(step, "a work step for Hidden Enemies")
  GetItemSpell = function(id) return id == 14544 and "Use" or nil end
  H.eq(BBQ.NextAction.UsableItem(step), 14544, "the Lieutenant's Insignia")
  GetItemSpell = function() return nil end
  H.eq(BBQ.NextAction.UsableItem(step), nil, "an item with no use: no button")
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell = savedLevel, savedLog, savedMap, savedCount, savedSpell
  R.dirty = true
  R.Update()
end)

T("The Warsong Reports (6543): the Bundle of Reports gets the Use item button until it is opened", function()
  local savedLevel, savedLog, savedMap, savedCount, savedSpell = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell
  UnitLevel = function() return 31 end
  C_Map.GetBestMapForUnit = function() return 1440 end
  GetItemSpell = function() return nil end -- a bundle you open has no "Use:" spell
  GetItemCount = function(id) return id == 16783 and 1 or 0 end
  LOG = { { id = 6543, title = "The Warsong Reports", obj = { { "Warsong Runner Update: 0/1", false },
    { "Warsong Scout Update: 0/1", false }, { "Warsong Outrider Update: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local step
  for _, s in ipairs(R.route.steps) do
    if s.kind == "work" and H.contains(s.quests, 6543) then
      step = s
      break
    end
  end
  H.ok(step, "a work step")
  local text = BBQ.NextAction.StepText(step)
  H.ok(text:find("hand in Warsong Report, from your Bundle of Reports", 1, true) and not text:find("buy", 1, true), text)
  H.eq(BBQ.NextAction.UsableItem(step), 16783, "the Bundle of Reports, still unopened")
  GetItemCount = function(id) return id == 16746 and 3 or 0 end
  H.eq(BBQ.NextAction.UsableItem(step), nil, "opened: no button")
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell = savedLevel, savedLog, savedMap, savedCount, savedSpell
  R.dirty = true
  R.Update()
end)

T("Warsong Supplies (6571): Pixel's saw blades are a trade for a Deadly Blunderbuss, said in the frame until you carry one", function()
  local savedLevel, savedLog, savedMap, savedCount, savedSpell = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell
  local savedPos = C_Map.GetPlayerMapPosition
  UnitLevel = function() return 31 end
  C_Map.GetBestMapForUnit = function() return 1440 end
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.737, 0.614 end } end -- by Pixel
  GetItemSpell = function() return nil end
  GetItemCount = function() return 0 end
  LOG = { { id = 6571, title = "Warsong Supplies", obj = { { "Warsong Saw Blades: 0/1", false }, { "Warsong Axe Shipment: 0/1", false },
    { "Warsong Oil: 0/1", false }, { "Logging Rope: 0/1", false } } } }
  local function sawStep()
    R.dirty = true
    R.Update()
    local any, saw
    for _, s in ipairs(R.route.steps) do
      if s.kind == "work" and H.contains(s.quests, 6571) then
        any = any or s
        for _, t in ipairs(s.cluster.tasks) do
          if t.obj.id == 16742 then saw = s end
        end
      end
    end
    return saw, any
  end
  local saw, any = sawStep()
  H.ok(not saw, "no blunderbuss: no trip to Pixel")
  H.ok(any, "the quest's other objectives are still routed")
  local text = BBQ.NextAction.StepText(any)
  H.ok(text:find("Pixel trades Warsong Saw Blades for a Deadly Blunderbuss, which you do not have.", 1, true), text)
  GetItemCount = function(id) return id == 4369 and 1 or 0 end
  sawStep()
  H.ok(not tostring((R.route.notes or {})[6571]):find("Blunderbuss", 1, true), "with a blunderbuss: no note (the planner test has the trip)")
  C_Map.GetPlayerMapPosition = savedPos
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell = savedLevel, savedLog, savedMap, savedCount, savedSpell
  R.dirty = true
  R.Update()
end)

T("Digging for Answers (94727) flags you for PvP: a red note on its pickup and work steps, kept from auto accept", function()
  local NA = BBQ.NextAction
  H.ok(tostring(NA.PvpWarning({ kind = "pickup", quests = { 94727 } })):find("flags you for PvP", 1, true), "pickup")
  H.ok(tostring(NA.PvpWarning({ kind = "work", quests = { 94727 } })):find("flags you for PvP", 1, true), "work")
  H.eq(NA.PvpWarning({ kind = "turnin", quests = { 94727 } }), nil, "turn-in: no note")
  H.eq(NA.PvpWarning({ kind = "pickup", quests = { 6571 } }), nil, "another quest: no note")
  H.ok(NA.WhyText({ kind = "pickup", quests = { 94727 } }):find("flags you for PvP", 1, true), "in the next-step frame")
  H.eq(BBQ.AutoQuest.Kept(94727), "pvp")
  H.ok(NA.PvpWarning({ kind = "work", quests = { 7843 } }), "The Final Message to the Wildhammer: into Aerie Peak")
  -- not battleground quests: the PvP setting (battlegrounds only) does not hide them
  H.ok(R.model:Special(R.model:Quest(7843), "Horde") ~= "pvp", "keeps its own kind")
end)

T("The Sacred Flame (1195): the Etched Phial gets the Use item button at the flame", function()
  local savedLevel, savedLog, savedMap, savedCount, savedSpell = UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell
  UnitLevel = function() return 31 end
  C_Map.GetBestMapForUnit = function() return 1440 end
  GetItemSpell = function(id) return id == 5867 and "Fill Phial" or nil end
  GetItemCount = function(id) return id == 5867 and 1 or 0 end
  LOG = { { id = 1195, title = "The Sacred Flame", obj = { { "Filled Etched Phial: 0/1", false } } } }
  R.dirty = true
  R.Update()
  local step = { kind = "work", quests = { 1195 }, cluster = { tasks = {} } }
  for _, o in ipairs(BBQ.Objectives.For(R.model, R.model:Quest(1195))) do
    if o.id == 5868 then step.cluster.tasks[1] = { quest = 1195, obj = o } end
  end
  H.ok(step.cluster.tasks[1], "the filled phial objective")
  H.eq(BBQ.NextAction.UsableItem(step), 5867, "the Etched Phial")
  GetItemSpell = function() return nil end
  H.eq(BBQ.NextAction.UsableItem(step), nil, "an item with no use: no button")
  UnitLevel, LOG, C_Map.GetBestMapForUnit, GetItemCount, GetItemSpell = savedLevel, savedLog, savedMap, savedCount, savedSpell
  R.dirty = true
  R.Update()
end)

T("a library book in the bank: not collected again; the step says to take it out of the bank", function()
  local savedLevel, savedMap, savedPos, savedCount = UnitLevel, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition, GetItemCount
  UnitLevel = function() return 33 end
  C_Map.GetBestMapForUnit = function() return 1458 end
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.734, 0.33 end, x = 0.734, y = 0.33 } end
  local inBank = true
  GetItemCount = function(id, bank)
    if id ~= 215824 then return 0 end
    return (bank or not inBank) and 1 or 0
  end
  R.dirty = true
  R.Update()
  local step
  for _, s in ipairs(R.route.steps) do
    H.no(s.kind == "getitem" and s.item == 215824, "not sent to the Swamp of Sorrows for it")
    if s.kind == "pickup" and s.quests[1] == 79953 then step = step or s end
  end
  H.ok(step, "bring it to Owen Thadd")
  local line = BBQ.NextAction.BankLine(step)
  H.ok(line and line:find("In your bank: A Luddite's Guide to Caring for Your Demonic Pet. Take it out first.", 1, true), tostring(line))
  inBank = false
  H.eq(BBQ.NextAction.BankLine(step), nil, "in your bags: no line")
  UnitLevel, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition, GetItemCount = savedLevel, savedMap, savedPos, savedCount
  R.dirty = true
  R.Update()
end)

T("Nogg's Ring Redo (2950): a work step names its items that can be bought on the auction house", function()
  local savedInfo, savedC = GetItemInfo, C_Item
  C_Item = nil
  local q = R.model:Quest(2950)
  local items = q and q.objectives and q.objectives.i or {}
  H.ok(#items > 0, "Nogg's Ring Redo asks for items")
  local step = { kind = "work", quests = { 2950 } }
  local bind, class, loaded = 0, 7, true
  GetItemInfo = function(id)
    if not loaded then return nil end
    return "Item " .. id, nil, 1, 1, 1, "Trade Goods", "Parts", 20, "", 0, 0, class, 0, bind
  end
  local line = BBQ.NextAction.AuctionLine(step)
  H.ok(line and line:find("Can be bought on the auction house: Item " .. items[1], 1, true), tostring(line))
  H.ok(BBQ.NextAction.WhyText(step):find("auction house", 1, true), "shown in the step's notes")
  bind = 1
  H.eq(BBQ.NextAction.AuctionLine(step), nil, "bound when picked up: no line")
  bind, class = 0, 12
  H.eq(BBQ.NextAction.AuctionLine(step), nil, "a quest item: no line")
  class, loaded = 7, false
  H.eq(BBQ.NextAction.AuctionLine(step), nil, "not loaded yet: no line")
  H.ok(BBQ.NextAction.auctionWaiting, "waits for the item info")
  loaded = true
  H.eq(BBQ.NextAction.AuctionLine({ kind = "turnin", quests = { 2950 } }), nil, "only on work steps")
  GetItemInfo, C_Item = savedInfo, savedC
end)

T("Beasts of Thunder Ridge: the auction house line names only items the quest log still asks for", function()
  -- the step showed "Can be bought on the auction house: Cured Light Hide." under "Collect Rough Lizard Hide 2/5";
  -- the data lists both items for 96875, the log asks only for the Rough Lizard Hide (which cannot be bought)
  local savedInfo, savedC, savedLog = GetItemInfo, C_Item, R.progress.log
  C_Item = nil
  local q = R.model:Quest(96875)
  H.ok(q and H.contains(q.objectives.i, 4231) and H.contains(q.objectives.i, 275720), "the data lists both hides")
  GetItemInfo = function(id)
    local name = id == 4231 and "Cured Light Hide" or id == 275720 and "Rough Lizard Hide" or nil
    if not name then return savedInfo(id) end
    return name, nil, 1, 1, 1, "Trade Goods", "Leather", 20, "", 0, 0, id == 275720 and 12 or 7, 0, 0
  end
  local step = { kind = "work", quests = { 96875 } }
  R.progress:SetLog({ { id = 96875, title = "Beasts of Thunder Ridge",
    objectives = { { text = "Rough Lizard Hide: 2/5", finished = false } } } })
  H.eq(BBQ.NextAction.AuctionLine(step), nil, "Cured Light Hide is not asked for: no line")
  -- a log that asks for it, not yet done: named; done: not
  R.progress:SetLog({ { id = 96875, title = "Beasts of Thunder Ridge",
    objectives = { { text = "Rough Lizard Hide: 2/5", finished = false }, { text = "Cured Light Hide: 0/1", finished = false } } } })
  H.ok((BBQ.NextAction.AuctionLine(step) or ""):find("Cured Light Hide", 1, true), "asked for: named")
  R.progress:SetLog({ { id = 96875, title = "Beasts of Thunder Ridge",
    objectives = { { text = "Rough Lizard Hide: 2/5", finished = false }, { text = "Cured Light Hide: 1/1", finished = true } } } })
  H.eq(BBQ.NextAction.AuctionLine(step), nil, "already have it: no line")
  GetItemInfo, C_Item = savedInfo, savedC
  R.progress.log = savedLog
end)

T("Brutal Armor: a step for the Smoky Iron Ingot does not name the Iron Bar, which another step gets", function()
  -- the step showed "Collect Smoky Iron Ingot 0/15" with "Can be bought on the auction house: Iron Bar."; Brutal
  -- Armor (1838) asks for four items, and the step was only for the ingots
  local savedInfo, savedC, savedLog = GetItemInfo, C_Item, R.progress.log
  C_Item = nil
  local q = R.model:Quest(1838)
  H.ok(q and H.contains(q.objectives.i, 7126) and H.contains(q.objectives.i, 3575), "ingots and bars")
  local NAMES = { [7126] = "Smoky Iron Ingot", [3575] = "Iron Bar" }
  GetItemInfo = function(id)
    if not NAMES[id] then return savedInfo and savedInfo(id) end
    return NAMES[id], nil, 1, 1, 1, "Trade Goods", "Metal", 20, "", 0, 0, id == 7126 and 12 or 7, 0, 0
  end
  R.progress:SetLog({ { id = 1838, title = "Brutal Armor", objectives = {
    { text = "Smoky Iron Ingot: 0/15", finished = false }, { text = "Iron Bar: 0/10", finished = false } } } })
  local function step(items)
    local tasks = {}
    for _, id in ipairs(items) do tasks[#tasks + 1] = { quest = 1838, obj = { kind = "item", id = id, name = NAMES[id] } } end
    return { kind = "work", quests = { 1838 }, cluster = { tasks = tasks } }
  end
  H.eq(BBQ.NextAction.AuctionLine(step({ 7126 })), nil, "the ingot step: no line")
  H.ok((BBQ.NextAction.AuctionLine(step({ 3575 })) or ""):find("Iron Bar", 1, true), "the bar step: named")
  GetItemInfo, C_Item = savedInfo, savedC
  R.progress.log = savedLog
end)

T("a running world event's quests (Darkmoon Faire in Mulgore) join the route's maps wherever you are", function()
  local savedEval = R.eval
  R.eval = { state = { [7899] = "available" } } -- Small Furry Paws, Yebb Neblegear at the Faire
  H.ok(R.EventMaps()[1412], "Mulgore")
  local maps, events = R.ScopeMaps({ map = 1416, x = 50, y = 50 })
  H.ok(events and events.maps[1412] and events.quests[7899], "its map and quest join the route from Alterac")
  -- only the event's own quests: not every quest in Mulgore (a walking re-plan went from about 75 to 270 ms when the
  -- Faire started)
  H.no(maps[1412], "Mulgore is not the route's area for every quest")
  local sim = setmetatable({ ctx = { scopeMaps = maps, eventScope = events } }, { __index = BBQ.Planner._Sim })
  sim.Timed = function() return false end
  H.ok(sim:InScope(1412, 7899), "the Faire quest is in scope on Mulgore")
  H.no(sim:InScope(1412, 749), "another Mulgore quest (The Ravaged Caravan) is not")
  H.ok(sim:InScope(1416, 749), "the usual area stays, for any quest")
  R.eval = { state = { [7899] = "excluded" } }
  H.no(R.EventMaps()[1412], "events off (excluded): not")
  R.eval = savedEval
end)

T("quest giver window: the current step's quest gets a highlight, a later step's stays plain", function()
  local QG = BBQ.QuestGiver
  H.eq(QG.Clean("|cff00ff00[12] Ceasing Operations (Complete)|r"), "Ceasing Operations", "colour, level and suffix stripped")
  -- the current step picks up Your Place In The World; a later one turns in Cutting Teeth
  local savedRoute = R.route
  R.route = { steps = { { kind = "pickup", key = "pickup:4641", quests = { 4641 } },
                        { kind = "turnin", key = "turnin:788", quests = { 788 } } } }
  local step, later = R.route.steps[1], 788
  H.no(QG.Wanted().ids[later], "a later step's quest is not wanted")
  local id = step.quests[1]
  local name = R.model:Quest(id).name
  H.ok(QG.Wanted().ids[id], "the step's quest is wanted")
  -- the modern gossip list: lines carry their quest id
  local function line(data, text)
    local b = CreateFrame("Button")
    b.GetElementData = function() return data end
    b:SetText(text)
    return b
  end
  local lines = { line({ info = { questID = id, title = name } }, name),
                  line({ info = { questID = later, title = R.model:Quest(later).name } }, R.model:Quest(later).name),
                  line({ info = { name = "Let me browse your goods." } }, "Let me browse your goods.") }
  GossipFrame = CreateFrame("Frame")
  GossipFrame:Show()
  GossipFrame.GreetingPanel = { ScrollBox = { GetFrames = function() return lines end } }
  fire("GOSSIP_SHOW")
  H.eq(QG.shown, 1, "one line highlighted")
  H.ok(QG.glows[lines[1]] and QG.glows[lines[1]]:IsShown(), "the route's quest")
  H.no(QG.glows[lines[2]], "a quest of a later step")
  H.no(QG.glows[lines[3]], "a dialogue option")
  -- closed: the highlight goes away
  GossipFrame:Hide()
  fire("GOSSIP_CLOSED")
  H.eq(QG.shown, 0)
  H.no(QG.glows[lines[1]]:IsShown(), "highlight off")
  GossipFrame = nil
  -- the older greeting window: numbered buttons with only their text
  QuestFrameGreetingPanel = CreateFrame("Frame")
  QuestFrameGreetingPanel:Show()
  QuestTitleButton1 = CreateFrame("Button")
  QuestTitleButton1:SetText("Some Other Quest")
  QuestTitleButton2 = CreateFrame("Button")
  QuestTitleButton2:SetText("[5] " .. name)
  fire("QUEST_GREETING")
  H.eq(QG.shown, 1, "greeting: one line")
  H.ok(QG.glows[QuestTitleButton2]:IsShown(), "matched by name")
  QuestFrameGreetingPanel, QuestTitleButton1, QuestTitleButton2 = nil, nil, nil
  R.route = savedRoute
end)

T("auto accept and turn in: off by default; turns in, picks the route's quests, accepts (not escorts or timed), completes, stops for a reward choice", function()
  local A = BBQ.AutoQuest
  local Store = BBQ.Store
  local calls = {}
  local function rec(name) return function(...) calls[#calls + 1] = { name, ... } end end
  local savedRoute, savedShift = R.route, IsShiftKeyDown
  R.route = { steps = { { kind = "turnin", key = "turnin:788", quests = { 788 } },
                        { kind = "pickup", key = "pickup:4641", quests = { 4641 } } } }
  local active, available = {}, {}
  C_GossipInfo = { GetActiveQuests = function() return active end, GetAvailableQuests = function() return available end,
                   SelectActiveQuest = rec("SelectActiveQuest"), SelectAvailableQuest = rec("SelectAvailableQuest") }
  AcceptQuest, CompleteQuest, GetQuestReward = rec("AcceptQuest"), rec("CompleteQuest"), rec("GetQuestReward")
  local completable, choices, questId = true, 0, 4641
  function IsQuestCompletable() return completable end
  function GetNumQuestChoices() return choices end
  function GetQuestID() return questId end
  IsShiftKeyDown = function() return false end
  A.picked = {}
  -- off by default: nothing happens
  H.eq(Store.Settings().autoQuest, false, "off by default")
  active = { { questID = 788, title = "Cutting Teeth", isComplete = true } }
  fire("GOSSIP_SHOW")
  fire("QUEST_DETAIL")
  fire("QUEST_PROGRESS")
  fire("QUEST_COMPLETE")
  H.eq(#calls, 0, "setting off: nothing pressed")
  R.SetSetting("autoQuest", true)
  -- the gossip window: the ready quest first
  available = { { questID = 4641, title = "Your Place In The World" }, { questID = 999999, title = "Not Routed" } }
  fire("GOSSIP_SHOW")
  H.eq(calls[1][1], "SelectActiveQuest")
  H.eq(calls[1][2], 788, "turns in the ready quest")
  -- turned in: the window shows again with the route's pickup, not the other quest
  active = { { questID = 1, title = "Not Ready", isComplete = false } }
  fire("GOSSIP_SHOW")
  H.eq(calls[2][1], "SelectAvailableQuest")
  H.eq(calls[2][2], 4641, "the route's pickup")
  fire("GOSSIP_SHOW")
  H.eq(#calls, 2, "not the unrouted quest, not the unfinished one, and not the same pick again at once")
  -- details: accept; ignored in the guide: left alone
  fire("QUEST_DETAIL")
  H.eq(calls[3][1], "AcceptQuest")
  Store.char.ignored[4641] = true
  fire("QUEST_DETAIL")
  H.eq(#calls, 3, "an ignored quest is not accepted")
  Store.char.ignored[4641] = nil
  -- an escort (The Defias Brotherhood, 155) and a timed quest (A Meal Served Cold, 212): accepted by hand
  local before = #messages
  -- Hidden Enemies (5727): the game's "party accept" flag, but no escort (speak to Neeru Fireblade)
  H.no(R.model:IsEscort(R.model:Quest(5727)), "5727 is no escort")
  local nCalls = #calls
  questId = 5727
  fire("QUEST_DETAIL")
  H.eq(#calls, nCalls + 1, "Hidden Enemies is accepted")
  H.eq(calls[#calls][1], "AcceptQuest")
  if #calls > nCalls then table.remove(calls) end
  questId = 155
  fire("QUEST_DETAIL")
  H.eq(#calls, 3, "an escort quest is not accepted")
  H.ok(messages[#messages]:find("escort", 1, true), tostring(messages[#messages]))
  questId = 212
  fire("QUEST_DETAIL")
  H.eq(#calls, 3, "a timed quest is not accepted")
  H.ok(messages[#messages]:find("timed", 1, true) and #messages == before + 2, tostring(messages[#messages]))
  questId = 4641
  -- the turn-in pages: complete, then the one reward
  fire("QUEST_PROGRESS")
  H.eq(calls[4][1], "CompleteQuest")
  completable = false
  fire("QUEST_PROGRESS")
  H.eq(#calls, 4, "not completable: waits")
  choices = 1
  fire("QUEST_COMPLETE")
  H.eq(calls[5][1], "GetQuestReward")
  H.eq(calls[5][2], 1, "the only reward")
  choices = 0
  fire("QUEST_COMPLETE")
  H.eq(calls[6][2], 0, "no reward to choose")
  before = #messages
  choices = 3
  fire("QUEST_COMPLETE")
  H.eq(#calls, 6, "a choice of rewards: stops")
  H.ok(#messages > before, "says to choose")
  -- Shift held: all by hand
  IsShiftKeyDown = function() return true end
  A.picked = {}
  active = { { questID = 788, title = "Cutting Teeth", isComplete = true } }
  fire("GOSSIP_SHOW")
  fire("QUEST_DETAIL")
  choices = 0
  fire("QUEST_COMPLETE")
  H.eq(#calls, 6, "Shift: nothing pressed")
  R.SetSetting("autoQuest", false)
  R.route, IsShiftKeyDown = savedRoute, savedShift
  C_GossipInfo, AcceptQuest, CompleteQuest, GetQuestReward = nil, nil, nil, nil
  IsQuestCompletable, GetNumQuestChoices, GetQuestID = nil, nil, nil
end)

T("auto accept: a follow-up offered at a turn-in (The Grand Skyseer, 92700) is accepted again if the first press did not take", function()
  local A = BBQ.AutoQuest
  local n, onQuest, shown, qid = 0, false, true, 92700
  local saved = { AcceptQuest, GetQuestID, QuestFrame, C_QuestLog, IsShiftKeyDown }
  AcceptQuest = function() n = n + 1 end
  GetQuestID = function() return qid end
  QuestFrame = { IsShown = function() return shown end }
  C_QuestLog = setmetatable({ IsOnQuest = function() return onQuest end }, { __index = saved[4] })
  IsShiftKeyDown = function() return false end
  R.SetSetting("autoQuest", true)
  H.ok(A.Retry(92700), "window still open, not in the log: pressed again")
  H.eq(n, 1)
  onQuest = true
  H.no(A.Retry(92700), "in the log: not again")
  onQuest, qid = false, 1
  H.no(A.Retry(92700), "another quest's window: not")
  qid, shown = 92700, false
  H.no(A.Retry(92700), "window closed: not")
  R.SetSetting("autoQuest", false)
  shown = true
  H.no(A.Retry(92700), "setting off: not")
  AcceptQuest, GetQuestID, QuestFrame, C_QuestLog, IsShiftKeyDown = saved[1], saved[2], saved[3], saved[4], saved[5]
end)

T("auto accept: picks any quest the guide would do at the giver, not only the route's next steps (Aid For The Refugees)", function()
  local A = BBQ.AutoQuest
  local savedEval = R.eval
  local want = { ids = {}, names = {} }
  R.eval = { state = { [94896] = "available", [94484] = "available", [94897] = "blocked_level" } }
  H.ok(A.Wanted(94896, want), "available, not on the route: picked")
  H.no(A.Wanted(94484, want), "Unnerving Silence closes A Sacrifice in Vain: only when the route has it")
  want.ids[94484] = true
  H.ok(A.Wanted(94484, want), "on the route: picked")
  H.no(A.Wanted(94897, want), "not available to you: left")
  -- offered as you turn in its prerequisite (The Strange Hermit -> Free the Hollows): the guide's last look still
  -- waits on it, the giver offering it says it is met
  local savedLevel = UnitLevel
  UnitLevel = function() return 12 end
  R.eval = { state = { [93172] = "blocked_prereq" } }
  H.ok(A.Wanted(93172, want), "follow-up offered at the turn-in: picked")
  UnitLevel = function() return 5 end
  H.no(A.Wanted(93172, want), "but not above the levels you take quests at")
  UnitLevel = savedLevel
  R.eval = savedEval
end)

T("auto accept: on the way to the next zone (or on a run), only the route's own pick-ups", function()
  -- zone by level, Leveling (beta): said yes to Stonetalon; the route finished the Barrens quests in
  -- the log, auto accept took the follow-ups offered at each turn-in, and they kept the route in the Barrens
  local A = BBQ.AutoQuest
  local savedEval, savedFocus = R.eval, R.routeFocus
  local want = { ids = { [94484] = true }, names = {} }
  R.eval = { state = { [94896] = "available", [94484] = "available" } }
  R.routeFocus = { [94484] = true }
  H.no(A.Wanted(94896, want), "a quest the guide would do, not on the focused route: left")
  H.ok(A.Wanted(94484, want), "the route's pick-up: picked")
  R.routeFocus = nil
  H.ok(A.Wanted(94896, want), "no focus: any quest the guide would do, as before")
  R.eval, R.routeFocus = savedEval, savedFocus
end)

T("auto accept: a quest offered at a turn-in during a run is left unless the run has it (Wailing Caverns)", function()
  -- turning in quests for a Wailing Caverns run, auto accept took another quest offered at the
  -- turn-in. The details window (a follow-up offered at once) accepted any quest, focus or not.
  local A = BBQ.AutoQuest
  local n, qid = 0, 94896
  local saved = { AcceptQuest, GetQuestID, IsShiftKeyDown, R.routeFocus, R.route, C_Timer }
  AcceptQuest = function() n = n + 1 end
  GetQuestID = function() return qid end
  IsShiftKeyDown = function() return false end
  C_Timer = nil
  R.route = { steps = {} }
  R.SetSetting("autoQuest", true)
  R.routeFocus = { [94484] = true }
  local before = #messages
  H.no(A.Detail(), "not in the run: not accepted")
  H.eq(n, 0)
  H.ok(#messages > before, "says why")
  qid = 94484
  H.ok(A.Detail(), "in the run: accepted")
  H.eq(n, 1)
  R.routeFocus, qid = nil, 94896
  H.ok(A.Detail(), "no focus: accepted as before")
  H.eq(n, 2)
  R.SetSetting("autoQuest", false)
  AcceptQuest, GetQuestID, IsShiftKeyDown, R.routeFocus, R.route, C_Timer =
    saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
end)

T("auto accept, Leveling (beta): never takes a quest the route would then ask you to abandon (at the giver, or offered at a turn-in)", function()
  -- Leveling picked up extra quests when picking up or turning in, then asked to abandon them right away: the route
  -- skipped them, auto accept took them anyway (any quest the guide would do, and every details window)
  local A = BBQ.AutoQuest
  local saved = { UnitLevel, R.eval, AcceptQuest, GetQuestID, IsShiftKeyDown, R.route, C_Timer, R.routeFocus,
    BBQ.Store.Settings().preset, BBQ.Store.char.keepQuests }
  local n = 0
  UnitLevel = function() return 18 end
  AcceptQuest = function() n = n + 1 end
  GetQuestID = function() return 790 end
  IsShiftKeyDown = function() return false end
  C_Timer, R.routeFocus = nil, nil
  R.route = { steps = {} }
  R.SetSetting("autoQuest", true)
  local want = { ids = {}, names = {} }
  R.SetSetting("preset", "leveling")
  -- a setting change rebuilds the route: the test's own, empty one after it
  R.route = { steps = {} }
  R.eval = { state = { [790] = "available" } }
  H.no(A.Wanted(790, want), "Sarkoth (level 3) at 18: not picked at the giver")
  local before = #messages
  H.no(A.Detail(), "not accepted when its window opens (a follow-up offered at a turn-in)")
  H.eq(n, 0)
  H.ok(#messages > before and messages[#messages]:find("accept it yourself", 1, true), "says why: " .. tostring(messages[#messages]))
  want.ids[790] = true
  H.ok(A.Wanted(790, want), "the route's own pick-up: picked")
  R.route = { steps = { { kind = "pickup", quests = { 790 } } } }
  H.ok(A.Detail(), "the route's own pick-up: accepted")
  H.eq(n, 1)
  R.route = { steps = {} }
  want.ids[790] = nil
  BBQ.Store.char.keepQuests = { [790] = true }
  H.ok(A.Wanted(790, want), "a quest you chose to keep: picked")
  BBQ.Store.char.keepQuests = saved[10]
  R.SetSetting("preset", "balanced")
  H.ok(A.Wanted(790, want), "another preset: picked as before")
  H.ok(A.Detail(), "another preset: accepted as before")
  H.eq(n, 2)
  R.SetSetting("autoQuest", false)
  R.SetSetting("preset", saved[9])
  UnitLevel, R.eval, AcceptQuest, GetQuestID, IsShiftKeyDown, R.route, C_Timer, R.routeFocus =
    saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7], saved[8]
end)

T("auto accept: the dialogue option for a talk objective in your log (The Strange Hermit, 93159)", function()
  local A = BBQ.AutoQuest
  local savedLog, savedGuid, savedLevel = LOG, UnitGUID, UnitLevel
  UnitLevel = function() return 12 end
  LOG = { { id = 93159, title = "The Strange Hermit", obj = { { "Strange Hermit: 0/1", false } } } }
  R.dirty = true
  R.Update()
  UnitGUID = function() return "Creature-0-5250-0-1-251684-0000ABCDEF" end
  H.eq(A.NpcId(), 251684, "the hermit")
  -- inside a dungeon the game hands out the NPC's GUID as a secret string (indexing it errors): no id, no error
  local secretGuid = "Creature-0-5250-0-1-251684-0000ABCDEF"
  issecretvalue = function(v) return v == secretGuid end
  H.eq(A.NpcId(), nil, "a secret GUID: no id")
  issecretvalue = nil
  H.ok(A.TalkWanted(251684), "an open talk objective for him")
  local opts = {}
  local G = { GetOptions = function() return opts end, SelectOption = function() end }
  opts = { { gossipOptionID = 7, name = "Who are you?" } }
  H.eq(A.TalkOption(G), 7, "the only option")
  opts = { { gossipOptionID = 7, name = "Goodbye" }, { gossipOptionID = 8, name = "(Quest) Tell me more.", flags = 1 } }
  H.eq(A.TalkOption(G), 8, "the quest's option")
  opts = { { gossipOptionID = 7, name = "Goodbye" }, { gossipOptionID = 9, name = "Train me." } }
  H.eq(A.TalkOption(G), nil, "several, none marked: left to you")
  UnitGUID = function() return "Creature-0-5250-0-1-251685-0000ABCDEF" end
  opts = { { gossipOptionID = 7, name = "Who are you?" } }
  H.eq(A.TalkOption(G), nil, "another NPC: nothing")
  -- an item a friendly NPC gives through its dialogue: Resaan's Heirloom (The Fate of a Loved One, 94897)
  LOG = { { id = 94897, title = "The Fate of a Loved One", obj = { { "Resaan's Heirloom: 0/1", false } } } }
  R.dirty = true
  R.Update()
  UnitGUID = function() return "Creature-0-5250-0-1-259013-0000ABCDEF" end
  opts = { { gossipOptionID = 11, name = "Retrieve the heirloom." } }
  H.eq(A.TalkOption(G), 11, "Retrieve the heirloom.")
  LOG = { { id = 94897, title = "The Fate of a Loved One", obj = { { "Resaan's Heirloom: 1/1", true } } } }
  R.dirty = true
  R.Update()
  H.eq(A.TalkOption(G), nil, "got it: nothing")
  LOG, UnitGUID, UnitLevel = savedLog, savedGuid, savedLevel
  R.dirty = true
  R.Update()
end)

T("Desperate Times (92640): each Windshaper has a log line that names neither; the dialogue option picked by name", function()
  local A = BBQ.AutoQuest
  local savedLog, savedGuid, savedLevel, savedName = LOG, UnitGUID, UnitLevel, UnitName
  UnitLevel = function() return 35 end
  if R.progress.store.talked then R.progress.store.talked[92640] = nil end
  -- the log as seen in game
  local function log(w, h)
    LOG = { { id = 92640, title = "Desperate Times", obj = { { "Speak with Valennia Stormfist: 1/1", true },
      { "Recruit the Windshapers: " .. (w and 1 or 0) .. "/1", w }, { "Recruit the High Order: " .. (h and 1 or 0) .. "/1", h } } } }
    R.dirty = true
    R.Update()
  end
  local function left()
    local out = {}
    for _, o in ipairs(BBQ.Objectives.For(R.model, R.model:Quest(92640))) do
      if BBQ.Objectives.Done(R.progress, 92640, o) ~= true then out[#out + 1] = o.name end
    end
    table.sort(out)
    return table.concat(out, ", ")
  end
  log(false, false)
  H.eq(left(), "Ayessa Dawnsinger, Elaadrin Evengale", "both, whatever your faction")
  -- the window opened, nothing picked: still to do (Elaadrin)
  local savedG, savedOn, picked = C_GossipInfo, A.On, nil
  A.On = function() return false end
  UnitGUID = function() return "Creature-0-5250-0-1-999999-0000ABCDEF" end
  UnitName = function(u)
    if u == "npc" then return "Elaadrin Evengale" end
    return savedName and savedName(u)
  end
  local opts = { { gossipOptionID = 21, name = "Zephras Isle is in need of the High Order!" } }
  C_GossipInfo = { GetActiveQuests = function() return {} end, GetAvailableQuests = function() return {} end,
    GetOptions = function() return opts end, SelectOption = function(o) picked = o end }
  A.Gossip()
  H.no(R.progress:Talked(92640, 252475), "auto quest off, window only: not noted")
  -- auto quest on: his option, known by name (the sanctum's Elaadrin under another creature id than the data's)
  A.On = function() return true end
  H.eq(A.Gossip(), "option", "his option")
  H.eq(picked, 21)
  -- his log line says what is done, not the note
  H.eq(left(), "Ayessa Dawnsinger, Elaadrin Evengale", "his line still 0/1: both left")
  log(false, true)
  H.eq(left(), "Ayessa Dawnsinger", "Recruit the High Order 1/1: Ayessa left")
  UnitGUID = function() return "Creature-0-5250-0-1-251968-0000ABCDEF" end
  UnitName = function(u)
    if u == "npc" then return "Ayessa Dawnsinger" end
    return savedName and savedName(u)
  end
  opts = { { gossipOptionID = 22, name = "Zephras Isle is in need of the Windshapers!" } }
  H.eq(A.Gossip(), "option", "her option")
  H.eq(picked, 22)
  log(true, true)
  H.eq(left(), "", "both lines finished")
  C_GossipInfo, A.On, UnitName = savedG, savedOn, savedName
  R.progress:ObserveAbandon(92640)
  H.no(R.progress:Talked(92640, 252475), "abandoned: forgotten")
  LOG, UnitGUID, UnitLevel = savedLog, savedGuid, savedLevel
  R.dirty = true
  R.Update()
end)

T("The Demon Seed (924): its Flawed Power Stone runs out (Duration: 30 min), so the quest goes first like a timed one", function()
  H.eq(R.ParseDuration("Duration: 30 min"), 1800, "minutes")
  H.eq(R.ParseDuration("Duration: 1 hour 5 min"), 3900, "hours and minutes")
  H.eq(R.ParseDuration("Duration: 45 sec"), 45, "seconds")
  H.eq(R.ParseDuration("Use: Place upon the Altar of Fire"), nil, "not a duration")
  local savedLog, savedLevel, savedCount, savedMap = LOG, UnitLevel, GetItemCount, C_Map.GetBestMapForUnit
  local savedC, savedTip = C_Container, C_TooltipInfo
  UnitLevel = function() return 18 end
  LOG = { { id = 924, title = "The Demon Seed", obj = { { "The Altar of Fire: 0/1", false } } } }
  local bag = {}
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
                  GetContainerItemID = function(b, s) return b == 0 and bag[s] or nil end }
  C_TooltipInfo = { GetBagItem = function(b, s)
    return { lines = { { leftText = "Flawed Power Stone" }, { leftText = "Quest Item" }, { leftText = "Unique" },
                       { leftText = "Use: Place upon the Altar of Fire" }, { leftText = "Duration: 30 min" } } }
  end }
  GetItemCount = function(id)
    for _, v in pairs(bag) do
      if v == id then return 1 end
    end
    return 0
  end
  -- no stone in the bags: an ordinary quest
  R.dirty = true
  R.Update()
  H.no(R.itemTimers[924], "no stone: not hurried")
  -- the stone in the bags: the route does it first, the panel shows its clock
  bag[3] = 4986
  R.Schedule("items")
  R.Update()
  H.ok(R.itemTimers[924] and R.itemTimers[924].item == 4986, "the stone's quest is hurried")
  local left = R.ItemTimeLeft(924)
  H.ok(left and left > 1790 and left <= 1800, "about 30 minutes left: " .. tostring(left))
  local step = R.route.steps[1]
  H.ok(step and H.contains(step.quests, 924), "first step is The Demon Seed: " .. tostring(step and step.key))
  H.eq(step.timed, 924, "as a timed quest")
  local lines = BBQ.NextAction.TimedLines(step)
  H.ok(lines and lines[1]:find("Flawed Power Stone runs out: ", 1, true), tostring(lines and lines[1]))
  H.ok(table.concat(step.why or {}, " | "):find("Flawed Power Stone runs out", 1, true), "the reason says so")
  -- used up or run out: gone from the bags, an ordinary quest again
  bag[3] = nil
  R.Schedule("items")
  R.Update()
  H.no(R.itemTimers[924], "the stone is gone")
  LOG, UnitLevel, GetItemCount, C_Map.GetBestMapForUnit = savedLog, savedLevel, savedCount, savedMap
  C_Container, C_TooltipInfo = savedC, savedTip
  R.dirty = true
  R.Update()
end)

T("an escort you have taken (Protect Kaya, 6523) comes first, until it is done or failed", function()
  local savedLevel, savedLog, savedMap = UnitLevel, LOG, C_Map.GetBestMapForUnit
  UnitLevel = function() return 18 end
  C_Map.GetBestMapForUnit = function() return 1442 end
  LOG = { { id = 6523, title = "Protect Kaya", obj = { { "Kaya Escorted to Camp Aparaje", false } } } }
  R.dirty = true
  R.Update()
  local s = R.route.steps[1]
  H.eq(s.key, "work:6523@1442", "the escort first, not a nearer pick-up: " .. tostring(s.key))
  H.ok(table.concat(s.why, " ; "):find("escort under way", 1, true), "why: " .. table.concat(s.why, " ; "))
  local text = BBQ.NextAction.frame.text._text
  H.ok(text:find("Kaya Escorted to Camp Aparaje", 1, true) and not text:find("Explore", 1, true), "the log's line: " .. text)
  -- failed (Kaya died): no longer pinned first
  LOG[1].failed = true
  R.dirty = true
  R.Update()
  H.ok(R.route.steps[1].key ~= "work:6523@1442", "a failed escort does not lead: " .. tostring(R.route.steps[1].key))
  UnitLevel, LOG, C_Map.GetBestMapForUnit = savedLevel, savedLog, savedMap
  R.dirty = true
  R.Update()
end)

T("on a flight path the step stays until you land; what you do still re-plans", function()
  R.dirty = true
  R.Update()
  H.ok(R.route, "a route")
  local oldTaxi = UnitOnTaxi
  UnitOnTaxi = function() return true end
  local before = R.route
  fire("ZONE_CHANGED_NEW_AREA")
  fire("QUEST_LOG_UPDATE")
  H.ok(R.route == before, "the zone and the log changing in flight: same route")
  H.ok(R.afterFlight, "a re-plan waits for the landing")
  -- what you do (a setting, Skip): at once
  R.Schedule(false)
  H.ok(R.route ~= before, "your own action re-plans in flight")
  before = R.route
  fire("ZONE_CHANGED")
  H.ok(R.route == before, "still flying: same route")
  -- landed
  UnitOnTaxi = function() return false end
  fire("PLAYER_CONTROL_GAINED")
  H.ok(R.route ~= before, "landed: re-planned")
  H.ok(not R.afterFlight, "nothing waits any more")
  UnitOnTaxi = oldTaxi
end)

T("dead or a ghost: the step stays until you are alive again; what you do still re-plans", function()
  -- the guide changing while you run back to your corpse is confusing
  R.dirty = true
  R.Update()
  H.ok(R.route, "a route")
  local old = UnitIsDeadOrGhost
  UnitIsDeadOrGhost = function() return true end
  local before = R.route
  fire("ZONE_CHANGED_NEW_AREA")
  fire("QUEST_LOG_UPDATE")
  H.ok(R.route == before, "the zone and the log changing as a ghost: same route")
  H.ok(R.afterFlight, "a re-plan waits until you are alive")
  R.Schedule(false)
  H.ok(R.route ~= before, "your own action still re-plans")
  before = R.route
  fire("ZONE_CHANGED")
  fire("PLAYER_ALIVE") -- released your spirit: still a ghost
  H.ok(R.route == before, "still a ghost: same route")
  UnitIsDeadOrGhost = function() return false end
  fire("PLAYER_UNGHOST")
  H.ok(R.route ~= before, "alive again: re-planned")
  H.ok(not R.afterFlight, "nothing waits any more")
  UnitIsDeadOrGhost = old
end)

T("Shadowfang Keep run: Deathstalkers in Shadowfang (no objectives, turned in inside) stays on 'finish these inside first'", function()
  -- a level 26 Undead Warrior had 1098 in the log, but the run listed only The Book of Ur and
  -- Arugal Must Die. A quest with no objectives is ready at once, and the list skipped every ready quest.
  local savedLevel, savedLog, savedRace = UnitLevel, LOG, UnitRace
  UnitLevel = function() return 26 end
  UnitRace = function() return "Undead", "Scourge", 5 end
  local include = BBQ.Store.Settings().include.dungeon
  R.SetInclude("dungeon", true)
  LOG = { { id = 1013, title = "The Book of Ur", obj = { { "Book of Ur: 0/1", false } } },
          { id = 1014, title = "Arugal Must Die", obj = { { "Head of Arugal: 0/1", false } } },
          { id = 1098, title = "Deathstalkers in Shadowfang", complete = true, obj = {} } }
  R.StartRun("Shadowfang Keep")
  R.dirty = true
  R.Update()
  local full = R.route
  R.route = { steps = {}, notes = {} }
  local first = R.RunFirst() or {}
  for _, id in ipairs({ 1013, 1014, 1098 }) do H.ok(H.contains(first, id), "listed: " .. id) end
  local text = BBQ.NextAction.InsideText(R.RunFirstItems(first))
  H.ok(text:find("Deathstalkers in Shadowfang", 1, true) and text:find("find Deathstalker Vincent in here", 1, true),
    "what to do: " .. text)
  R.route = full
  R.StopRun(true)
  R.SetInclude("dungeon", include)
  UnitLevel, LOG, UnitRace = savedLevel, savedLog, savedRace
  R.dirty = true
  R.Update()
end)

T("Camping 101: Blacksmithing done in Tirisfal: Brakk in Durotar doesn't offer 97900, so no version of it is routed", function()
  -- a level 27 undead warrior did it in Tirisfal; the server flags neither 97952 nor 97900, and
  -- the guide sent them to Brakk, who did not have it
  local QG, model, progress = BBQ.QuestGiver, R.model, R.progress
  local brakk = model:Quest(97900).startNpcs[1]
  local savedG, savedRoute = C_GossipInfo, R.route
  -- what the Camping 101 quests need is done, as it was in the case (a note says nothing before that)
  local pre, wasFlagged = {}, {}
  for _, id in ipairs({ 97900, 97952, 97928 }) do
    local q = model:Quest(id)
    for _, p in ipairs(q.preAll or {}) do pre[p] = true end
    for _, p in ipairs(q.preAny or {}) do pre[p] = true end
  end
  for p in pairs(pre) do
    wasFlagged[p] = flagged[p]
    flagged[p] = true
  end
  local offered = { { questID = 12345, title = "Something Else" } }
  C_GossipInfo = { GetAvailableQuests = function() return offered end, GetActiveQuests = function() return {} end }
  R.route = { steps = { { kind = "pickup", quests = { 97900 } } } }
  -- open now in the guide's look, as it was in the case (only a quest open now can be noted)
  local savedState = R.eval.state
  R.eval.state = setmetatable({ [97900] = "available" }, { __index = savedState })
  H.eq(#QG.NoteOffers("GOSSIP_SHOW", 999999), 0, "another NPC: nothing noted")
  local out = QG.NoteOffers("GOSSIP_SHOW", brakk)
  H.eq(out and out[1], 97900, "Brakk didn't offer it: noted")
  H.ok(progress:NotOffered(97900), "97900 not offered")
  H.eq(progress:NotOffered(97952).via, 97900, "the Tirisfal version too, through 97900")
  H.ok(progress:NotOffered(97928), "and the Mulgore one")
  R.eval.state = savedState
  R.route = savedRoute
  R.dirty = true
  R.Update()
  for _, step in ipairs(R.route.steps) do H.no(H.contains(step.quests or {}, 97900) or H.contains(step.quests or {}, 97928), "not routed") end
  H.eq(R.eval.state[97900], "unavailable", "97900 unavailable")
  H.eq(R.eval.info[97952].reason, "not offered", "97952: not offered")
  local text = BBQ.Eligibility.Explain(model, "unavailable", { reason = "not offered", npc = brakk })
  H.ok(text:find("did not offer it", 1, true), text)
  text = BBQ.Eligibility.Explain(model, "unavailable", { reason = "not offered", npc = brakk, other = 97900 })
  H.ok(text:find("another version of it", 1, true), text)
  -- the giver offers it after all: forgotten, with the versions noted through it
  R.route = { steps = { { kind = "pickup", quests = { 97900 } } } }
  R.eval.state = setmetatable({ [97900] = "available" }, { __index = R.eval.state })
  offered = { { questID = 97900, title = "Camping 101: Blacksmithing" } }
  QG.NoteOffers("GOSSIP_SHOW", brakk)
  H.no(progress:NotOffered(97900), "offered: cleared")
  H.no(progress:NotOffered(97952), "and its other versions")
  for p in pairs(pre) do flagged[p] = wasFlagged[p] end
  C_GossipInfo, R.route = savedG, savedRoute
  R.dirty = true
  R.Update()
end)

T("a giver not offering a quest the route takes later (after its prerequisites) is no note: A Recipe For Death", function()
  -- Ruins of Lordaeron run, "/bbq why 451": "Apothecary Renferrel did not offer it when you
  -- talked to them" - he gives 447 now and 451 only after 450; the run then left out The New Plague (95216)
  local QG, model, progress = BBQ.QuestGiver, R.model, R.progress
  local renferrel = model:Quest(451).startNpcs[1]
  H.eq(model:Quest(447).startNpcs[1], renferrel, "he gives the first part too")
  local savedG, savedRoute, savedState = C_GossipInfo, R.route, R.eval.state
  -- 447 already taken: he offers something else (the same title would count as offered)
  C_GossipInfo = { GetAvailableQuests = function() return { { questID = 12345, title = "Something Else" } } end,
    GetActiveQuests = function() return {} end }
  R.eval.state = setmetatable({ [447] = "available", [451] = "blocked_prereq" }, { __index = savedState })
  R.route = { steps = { { kind = "turnin", quests = { 447 } }, { kind = "pickup", quests = { 451 } } } }
  local out = QG.NoteOffers("GOSSIP_SHOW", renferrel)
  H.eq(#out, 0, "451 waits for 450: not noted")
  H.no(progress:NotOffered(451), "no note on 451")
  R.eval.state = savedState
  -- a note made that way by an earlier version: dropped while 450 is not done, so the chain is routed again
  progress:ObserveNotOffered(451, renferrel)
  R.route = savedRoute
  R.dirty = true
  R.Update()
  H.no(R.eval.state[451] == "unavailable" and (R.eval.info[451] or {}).reason == "not offered", "451 not taken for closed: " .. tostring(R.eval.state[451]))
  H.no(progress:NotOffered(451), "the note is dropped")
  C_GossipInfo = savedG
  R.dirty = true
  R.Update()
end)

local function forgetOffers(progress, ...)
  for _, id in ipairs({ ... }) do
    for _, k in ipairs({ "offered", "observed", "notOffered" }) do
      if progress.store[k] then progress.store[k][id] = nil end
    end
  end
end

T("a giver's offered quests are noted as open: Brakk's Camping 101: Cooking without The Great Outdoors flagged", function()
  -- Brakk offered Camping 101: Cooking (96655); the guide waited for The Great Outdoors
  local QG, model, progress = BBQ.QuestGiver, R.model, R.progress
  local brakk = model:Quest(96655).startNpcs[1]
  local savedG, savedRoute = C_GossipInfo, R.route
  C_GossipInfo = { GetAvailableQuests = function() return { { questID = 96655, title = "Camping 101: Cooking" } } end,
                   GetActiveQuests = function() return {} end }
  R.route = { steps = {} }
  H.no(progress:Offered(96655), "not noted yet")
  local out, fresh = QG.NoteOffers("GOSSIP_SHOW", brakk)
  H.eq(#out, 0, "nothing not offered")
  H.ok(fresh, "a quest the guide held back: re-plan")
  H.eq(progress:Offered(96655), brakk, "noted with its giver")
  H.no(select(2, QG.NoteOffers("GOSSIP_SHOW", brakk)), "the second time: nothing new")
  progress:ObserveTurnIn(96655)
  H.no(progress:Offered(96655), "turned in: forgotten")
  forgetOffers(progress, 96655)
  -- the greeting window (QUEST_GREETING) gives titles only: matched to the quests of that name Brakk gives, by his
  -- creature id or, under another id, by his name
  local savedN, savedT, savedI = GetNumAvailableQuests, GetAvailableTitle, GetAvailableQuestInfo
  GetNumAvailableQuests = function() return 2 end
  GetAvailableTitle = function(i) return ({ "Camping 101: Cooking", "Camping 101: Skinning" })[i] end
  GetAvailableQuestInfo = function() return false, 0, false, false, nil end
  progress:ObserveNotOffered(97908, brakk)
  QG.NoteOffers("QUEST_GREETING", brakk)
  H.eq(progress:Offered(96655), brakk, "Cooking: by title")
  H.eq(progress:Offered(97908), brakk, "Skinning: by title")
  H.no(progress:NotOffered(97908), "an old not-offered note on it is cleared")
  H.no(progress:Offered(96629), "not the Dwarf version of the same name")
  forgetOffers(progress, 96655, 97908)
  QG.NoteOffers("QUEST_GREETING", 999999, model:Npc(brakk).name)
  H.ok(progress:Offered(96655), "a copy of Brakk under another id: by his name")
  forgetOffers(progress, 96655, 97908)
  GetNumAvailableQuests, GetAvailableTitle, GetAvailableQuestInfo = savedN, savedT, savedI
  C_GossipInfo, R.route = savedG, savedRoute
  R.dirty = true
  R.Update()
end)

T("auto accept: Brakk's Camping 101 quests are taken at the first talk, once the guide sees he offers them", function()
  -- the first talk only noted them (the route did not have them yet); the second took them
  local QG, model, progress = BBQ.QuestGiver, R.model, R.progress
  local brakk = model:Quest(96655).startNpcs[1]
  local saved = { GetNumAvailableQuests, GetAvailableTitle, GetAvailableQuestInfo, GetNumActiveQuests, SelectAvailableQuest,
                  QuestFrameGreetingPanel, UnitLevel, UnitGUID, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition }
  -- standing at Brakk, as in the case: the route takes Cooking from him once it is open
  local at = R.model:NpcPoints(brakk)[1]
  C_Map.GetBestMapForUnit = function() return at.map end
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return at.x / 100, at.y / 100 end } end
  local picked = {}
  GetNumAvailableQuests = function() return 2 end
  GetAvailableTitle = function(i) return ({ "Camping 101: Cooking", "Camping 101: Skinning" })[i] end
  GetAvailableQuestInfo = function() return false, 0, false, false, nil end
  GetNumActiveQuests = function() return 0 end
  SelectAvailableQuest = function(i) picked[#picked + 1] = i end
  UnitLevel = function() return 11 end
  UnitGUID = function(u)
    if u == "npc" then return "Creature-0-1-2-3-" .. brakk .. "-0000" end
  end
  QuestFrameGreetingPanel = CreateFrame("Frame")
  QuestFrameGreetingPanel:Show()
  R.SetSetting("autoQuest", true)
  BBQ.AutoQuest.picked = {}
  -- waiting for The Great Outdoors, the greeting window gives titles only: taken by its title, from this giver
  R.dirty = true
  R.Update()
  H.eq(R.eval.state[96655], "blocked_prereq", "Cooking held back")
  H.eq(BBQ.AutoQuest.Greeting(), "pickup", "taken: Brakk offers it, so what it needs is done")
  H.eq(picked[1], 1, "Camping 101: Cooking")
  picked = {}
  BBQ.AutoQuest.picked = {}
  -- a "not offered" note from 0.9.9 or earlier, made while The Great Outdoors was not flagged done: a giver can't
  -- offer a quest before its prerequisites, so the note is dropped (seen with A Recipe For Death)
  progress:ObserveNotOffered(96655, brakk)
  R.dirty = true
  R.Update()
  H.eq(R.eval.state[96655], "blocked_prereq", "Cooking not taken for closed")
  H.no(progress:NotOffered(96655), "the note is dropped")
  -- the guide notes the offer, re-plans, and auto accept looks again while the window is open
  BBQ.AutoQuest.picked = {}
  local _, fresh = QG.NoteOffers("QUEST_GREETING", brakk)
  H.ok(fresh, "held back: re-plan")
  R.dirty = true
  R.Update()
  H.eq(picked[1], 1, "Camping 101: Cooking taken at the first talk")
  H.eq(QG.autoAgain, nil, "only once")
  R.SetSetting("autoQuest", false)
  GetNumAvailableQuests, GetAvailableTitle, GetAvailableQuestInfo, GetNumActiveQuests, SelectAvailableQuest,
    QuestFrameGreetingPanel, UnitLevel, UnitGUID, C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = unpack(saved, 1, 10)
  forgetOffers(progress, 96655, 97908)
  R.dirty = true
  R.Update()
end)

T("leftover quest items: Sapphire of Aku'Mai after The Essence of Aku'Mai, a step to throw it away, marked in the bags", function()
  -- three Sapphires of Aku'Mai (16784) left in the bags after The Essence of Aku'Mai (6563)
  local SAPPHIRE, ESSENCE = 16784, 6563
  local savedC, savedInstant, savedBaganator, savedBagnon = C_Container, GetItemInfoInstant, Baganator, Bagnon
  local savedLevel = UnitLevel
  UnitLevel = function() return 30 end
  local bags = { [0] = { [1] = SAPPHIRE, [2] = 6948 } }
  C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and 16 or 0 end,
    GetContainerItemID = function(bag, slot) return bags[bag] and bags[bag][slot] end,
    GetContainerItemInfo = function(bag, slot) return { stackCount = bags[bag][slot] == SAPPHIRE and 3 or 1 } end,
  }
  GetItemInfoInstant = function(id) return id, "Quest", "Quest", "", 0, (id == SAPPHIRE) and 12 or 15 end
  H.eq(R.BagItems()[SAPPHIRE], 3, "three in the bags")
  -- the quest not done: nothing to throw away
  flagged[ESSENCE] = nil
  R.dirty = true
  R.Update()
  H.eq(#R.leftovers, 0, "The Essence of Aku'Mai still to do: kept")
  -- in the log: kept
  local savedLog = LOG
  LOG = { { id = ESSENCE, title = "The Essence of Aku'Mai", obj = { { "Sapphire of Aku'Mai: 3/20", false } } } }
  R.dirty = true
  R.Update()
  H.eq(#R.leftovers, 0, "in the log: kept")
  LOG = savedLog
  -- done: a leftover, the next-step frame asks to throw it away
  flagged[ESSENCE] = true
  R.dirty = true
  R.Update()
  H.eq(#R.leftovers, 1, "one leftover")
  H.eq(R.leftovers[1].item, SAPPHIRE)
  H.eq(R.leftovers[1].count, 3)
  H.no(R.leftoverSet[6948], "the hearthstone is no quest item")
  local NA = BBQ.NextAction
  H.ok(NA.frame.text._text:find("Throw away ", 1, true), "the step: " .. tostring(NA.frame.text._text))
  H.ok(NA.frame.why._text:find("The Essence of Aku'Mai is done", 1, true), "why: " .. tostring(NA.frame.why._text))
  H.eq(NA.frame.skip._text, "Keep", "the second button keeps it")
  -- marked in the bags: a stock bag button
  local LU = BBQ.LeftoverUI
  local frame = CreateFrame("Frame", "ContainerFrame1")
  frame.GetName = function() return "ContainerFrame1" end
  local b1, b2 = CreateFrame("Button", "ContainerFrame1Item1", frame), CreateFrame("Button", "ContainerFrame1Item2", frame)
  b1.GetBagID = function() return 0 end
  b1.GetID = function() return 1 end
  b2.GetBagID = function() return 0 end
  b2.GetID = function() return 2 end
  LU.UpdateStock()
  H.ok(rawget(b1, "bbqLeftover") and rawget(b1, "bbqLeftover").x, "the sapphire's slot: a red X")
  H.no(rawget(b2, "bbqLeftover"), "the hearthstone's slot: nothing")
  -- Baganator: a corner widget for the item
  local reg
  Baganator = { API = { RegisterCornerWidget = function(label, id, onUpdate, onInit, pos) reg = { label = label, id = id, onUpdate = onUpdate, onInit = onInit, pos = pos } end,
    RequestItemButtonsRefresh = function() end } }
  LU.baganator = nil
  LU.HookBaganator()
  H.ok(reg and reg.id == "bbquest_leftover", "Baganator widget registered")
  H.eq(reg.onUpdate(nil, { itemID = SAPPHIRE }), true, "Baganator: shown on the sapphire")
  H.eq(reg.onUpdate(nil, { itemID = 6948 }), false, "Baganator: not on the hearthstone")
  H.ok(reg.onInit(CreateFrame("Button")), "Baganator: the X texture")
  -- Bagnon: its item class's UpdateBorder is hooked
  local hooked
  local savedHook = hooksecurefunc
  hooksecurefunc = function(t, name, fn)
    if t == Bagnon.Item and name == "UpdateBorder" then hooked = fn end
  end
  Bagnon = { Item = { UpdateBorder = function() end } }
  LU.bagnon = nil
  LU.HookBagnon()
  hooksecurefunc = savedHook
  H.ok(hooked, "Bagnon hooked")
  local nb = CreateFrame("Button")
  nb.info = { itemID = SAPPHIRE }
  hooked(nb)
  H.ok(rawget(nb, "bbqLeftover") and rawget(nb, "bbqLeftover").x, "Bagnon button: a red X")
  -- tooltip line
  local lines = {}
  local tt = { AddLine = function(_, s) lines[#lines + 1] = s end }
  H.ok(LU.TooltipLine(tt, SAPPHIRE), "tooltip line")
  H.ok(lines[1]:find("no quest of yours needs this", 1, true), lines[1] or "")
  -- /bbq junk lists it
  slash("junk")
  H.ok(messages[#messages]:find("Throw away Sapphire", 1, true) or messages[#messages]:find("Throw away", 1, true), messages[#messages])
  -- Throw away: the button puts the stack on the cursor and the game's own question deletes it. Add-on code never
  -- calls DeleteCursorItem: the game blocks it (ADDON_ACTION_BLOCKED from DeleteCursorItem after a click on Yes)
  H.eq(NA.frame.map._text, "Throw Away", "the first button: Throw Away")
  local savedPopups, savedShow, savedCursor, savedDelete, savedClear = StaticPopupDialogs, StaticPopup_Show, GetCursorInfo, DeleteCursorItem, ClearCursor
  local shown, cursor, deleteCalls = nil, nil, 0
  StaticPopupDialogs = {}
  StaticPopup_Show = function(which, a, b, data) shown = { which = which, text = a, data = data } end
  C_Container.PickupContainerItem = function(bag, slot) cursor = bags[bag][slot] end
  GetCursorInfo = function()
    if cursor then return "item", cursor end
  end
  DeleteCursorItem = function() deleteCalls = deleteCalls + 1 end
  ClearCursor = function() cursor = nil end
  local nMsg0 = #messages
  NA.frame.map._scripts.OnClick()
  H.eq(shown, nil, "not the game's pop-up from add-on code")
  local ask = NS.UI.W.confirm
  H.no(ask and ask._shown, "no question of its own: the game asks")
  H.eq(cursor, SAPPHIRE, "the sapphires are on the cursor")
  H.eq(deleteCalls, 0, "DeleteCursorItem never called")
  H.ok(#messages > nMsg0 and messages[#messages]:find("outside your bags", 1, true), "says how: " .. tostring(messages[#messages]))
  H.ok(messages[#messages]:find("Sapphire of Aku'Mai (3)", 1, true), "names the stack: " .. tostring(messages[#messages]))
  -- holding something else: left alone
  cursor = 6948
  NA.frame.map._scripts.OnClick()
  H.eq(cursor, 6948, "holding something else: not swapped")
  H.ok(messages[#messages]:find("Put down what you are holding first", 1, true), tostring(messages[#messages]))
  cursor = nil
  -- with a controller: nothing on the cursor; the chat says how to do it from the bags
  local savedPad = NS.UI.W.GamePad
  NS.UI.W.GamePad = function() return true end
  local nMsg = #messages
  NA.frame.map._scripts.OnClick()
  H.eq(cursor, nil, "controller: nothing picked up")
  H.eq(deleteCalls, 0, "controller: nothing deleted")
  H.ok(#messages > nMsg and messages[#messages]:find("from your bags", 1, true), "controller: says how: " .. tostring(messages[#messages]))
  NS.UI.W.GamePad = savedPad
  -- the player drops it and says Yes to the game: gone
  bags[0][1] = nil
  R.Schedule("items", "bags")
  R.Update()
  H.eq(#R.leftovers, 0, "nothing left to throw away")
  H.eq(NA.frame.map._text, "Map", "the button is Map again")
  bags[0][1] = SAPPHIRE
  StaticPopupDialogs, StaticPopup_Show, GetCursorInfo, DeleteCursorItem, ClearCursor = savedPopups, savedShow, savedCursor, savedDelete, savedClear
  R.Schedule("items", "bags")
  R.Update()
  -- Keep: not asked again on this character
  NA.frame.skip._scripts.OnClick()
  R.Update()
  H.eq(#R.leftovers, 0, "kept: no longer suggested")
  slash("junk reset")
  R.Update()
  H.eq(#R.leftovers, 1, "/bbq junk reset: suggested again")
  slash("junk off")
  R.Update()
  H.eq(#R.leftovers, 0, "/bbq junk off: none")
  slash("junk on")
  R.Update()
  H.eq(#R.leftovers, 1, "/bbq junk on: back")
  LU.Mark(b1, false)
  flagged[ESSENCE] = nil
  C_Container, GetItemInfoInstant, Baganator, Bagnon, UnitLevel = savedC, savedInstant, savedBaganator, savedBagnon, savedLevel
  R.dirty = true
  R.Update()
end)

T("zone by level popup: a zone name that begins with The reads right (not 'the The Barrens')", function()
  local text, why = BBQ.ZoneOffer.Texts({ from = 1413, map = 1441, name = "Thousand Needles", min = 25, max = 35,
    count = 16, back = true })
  H.no(why:find("the The ", 1, true), "why: " .. why)
  H.ok(why:find("The Barrens", 1, true), "still names the zone: " .. why)
  H.no(text:find("the The ", 1, true), "text: " .. text)
end)

T("Hall of Thanes popup: the Horde are told it is inside Ironforge and they will corpse run in; the Alliance are not", function()
  local Offer = NS.BBQ.DungeonOffer
  local e = { name = "Hall of Thanes", why = { "1 quest left; dungeon level 11-19" } }
  local _, why = Offer.Texts(e)
  H.ok(why:find("Ironforge", 1, true) and why:find("corpse run", 1, true), "Horde warning: " .. why)
  local saved = UnitFactionGroup
  UnitFactionGroup = function() return "Alliance" end
  local _, why2 = Offer.Texts(e)
  UnitFactionGroup = saved
  H.no(why2:find("corpse run", 1, true), "no warning for the Alliance: " .. why2)
  local _, why3 = Offer.Texts({ name = "Ragefire Chasm", why = { "x" } })
  H.no(why3:find("corpse run", 1, true), "no warning elsewhere")
end)

T("leveling preset: listed as Leveling (beta) in the dropdown and the setup, /bbq preset leveling, the route still plans", function()
  local st = BBQ.Store.Settings()
  local old = st.preset
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  local row
  for _, f in ipairs(frames) do
    local c, l = rawget(f, "choice"), rawget(f, "left")
    if c and c._shown and l and l._text == "Route preset" then row = f end
  end
  row._scripts.OnClick(row, "LeftButton")
  local menu = _G.BBQuestMenu
  local b
  for _, x in ipairs(menu.buttons) do
    if x._shown and x.value == "leveling" then b = x end
  end
  H.ok(b, "Leveling listed")
  b._scripts.OnClick(b)
  H.eq(st.preset, "leveling", "picked")
  H.eq(BBQ.Score.PRESET_TEXT.leveling, "Leveling (beta)", "named as beta")
  BBQ.Setup.Show()
  BBQ.Setup.Sync()
  H.ok(BBQ.Setup.frame.pages[2].choices.leveling, "a setup choice")
  BBQ.Setup.frame:Hide()
  R.SetSetting("preset", "balanced")
  slash("preset leveling")
  H.eq(st.preset, "leveling", "slash command")
  R.dirty = true
  R.Update()
  H.ok(R.route and R.route.preset == "leveling", "the route plans with it")
  R.SetSetting("preset", old)
  BBQ.QuestPanel.SetView("route")
end)

T("leveling: a low quest in the log with nothing done: the next-step frame asks to abandon it (the game asks first), or keep it", function()
  -- the leveling preset suggests abandoning low quests in the log that have not been worked on at all
  local savedLevel, savedLog, oldPreset = UnitLevel, LOG, BBQ.Store.Settings().preset
  local savedPopups, savedShow = StaticPopupDialogs, StaticPopup_Show
  local savedSel, savedSet, savedAb = SelectQuestLogEntry, SetAbandonQuest, AbandonQuest
  UnitLevel = function() return 18 end
  LOG = { { id = 790, title = "Sarkoth", obj = { { "Sarkoth's Mangled Claw: 0/1", false } } } }
  local NA = BBQ.NextAction
  R.SetSetting("preset", "balanced")
  R.dirty = true
  R.Update()
  H.eq(#R.Abandons(), 0, "balanced route: never asked")
  H.no((NA.frame.text._text or ""):find("Abandon ", 1, true), "balanced: a route step")
  R.SetSetting("preset", "leveling")
  R.dirty = true
  R.Update()
  H.eq(#R.Abandons(), 1, "leveling: Sarkoth, level 3, nothing done")
  H.ok(NA.frame.text._text:find("Abandon Sarkoth", 1, true), "the step: " .. tostring(NA.frame.text._text))
  H.ok(NA.frame.why._text:find("10%", 1, true), "why: " .. tostring(NA.frame.why._text))
  H.eq(NA.frame.map._text, "Abandon", "the first button: Abandon")
  H.eq(NA.frame.skip._text, "Keep", "the second button: Keep")
  -- Abandon: the game's question first; only Yes abandons it
  local shown, selected, abandoned
  StaticPopupDialogs = {}
  StaticPopup_Show = function(which, a, b, data) shown = { which = which, text = a, data = data } end
  SelectQuestLogEntry = function(i) selected = i end
  SetAbandonQuest = function() end
  AbandonQuest = function() abandoned = selected end
  NA.frame.map._scripts.OnClick()
  H.eq(shown, nil, "not the game's pop-up (it taints the gamepad interface)")
  local ask = NS.UI.W.confirm
  H.ok(ask and ask._shown and ask.text._text:find("Sarkoth", 1, true), "asked first, in its own window")
  H.eq(abandoned, nil, "nothing abandoned before Yes")
  ask.no._scripts.OnClick()
  H.no(ask._shown, "No: closed")
  H.eq(abandoned, nil, "No: nothing abandoned")
  NA.frame.map._scripts.OnClick()
  ask.yes._scripts.OnClick()
  H.eq(abandoned, 1, "Yes: its log line is abandoned")
  -- /bbq abandon lists it
  slash("abandon")
  H.ok(messages[#messages]:find("Abandon Sarkoth", 1, true), messages[#messages])
  -- worked on: not asked
  LOG = { { id = 790, title = "Sarkoth", obj = { { "Sarkoth's Mangled Claw: 1/1", true } } } }
  R.dirty = true
  R.Update()
  H.eq(#R.Abandons(), 0, "objective done: not asked")
  LOG = { { id = 790, title = "Sarkoth", obj = { { "Sarkoth's Mangled Claw: 0/1", false } } } }
  R.dirty = true
  R.Update()
  -- Keep: not asked again on this character; /bbq abandon reset asks again
  NA.frame.skip._scripts.OnClick()
  R.Update()
  H.eq(#R.Abandons(), 0, "kept")
  H.no(NA.frame.text._text:find("Abandon ", 1, true), "kept: the route again")
  slash("abandon reset")
  R.Update()
  H.eq(#R.Abandons(), 1, "reset: asked again")
  -- a quest the route keeps to (on the way to the next zone, a run): not asked (Boulderslide Ravine was picked up
  -- and asked to abandon over and over)
  local savedFocus = R.routeFocus
  R.routeFocus = { [790] = true }
  H.eq(#R.Abandons(), 0, "part of the route's focus: not asked")
  R.routeFocus = savedFocus
  slash("abandon off")
  R.Update()
  H.eq(#R.Abandons(), 0, "/bbq abandon off")
  slash("abandon on")
  R.Update()
  H.eq(#R.Abandons(), 1, "/bbq abandon on")
  StaticPopupDialogs, StaticPopup_Show = savedPopups, savedShow
  SelectQuestLogEntry, SetAbandonQuest, AbandonQuest = savedSel, savedSet, savedAb
  UnitLevel, LOG = savedLevel, savedLog
  R.SetSetting("preset", oldPreset)
  R.dirty = true
  R.Update()
end)

T("dungeon quests in the log wait for their dungeon's run: Smart Drinks is not worked in the cave before a Wailing Caverns run", function()
  -- a level 19 Orc Hunter, leveling preset, was shown "Objectives for Smart Drinks: collect Wailing Essence" in the
  -- Barrens; the quest belongs to the Wailing Caverns run. Every dungeon quest in the log waits for its dungeon's run
  -- (turn-ins stay routed).
  local SMART = 1491
  local savedLevel, savedLog = UnitLevel, LOG
  local include = BBQ.Store.Settings().include.dungeon
  UnitLevel = function() return 19 end
  local savedMap, savedPos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
  C_Map.GetBestMapForUnit = function() return 1413 end -- the Crossroads, as in the report
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.510, 0.319 end } end
  R.SetInclude("dungeon", true)
  R.StopRun()
  LOG = { { id = SMART, title = "Smart Drinks", obj = { { "Wailing Essence: 0/6", false } } } }
  R.dirty = true
  R.Update()
  H.no(H.StepIndex(R.route, "work", SMART), "no run: not worked in the cave")
  local note = R.route.notes and R.route.notes[SMART] or ""
  H.ok(note:find("Wailing Caverns run", 1, true), "its note says why: " .. note)
  -- on the run it comes up
  R.StartRun("Wailing Caverns")
  R.dirty = true
  R.Update()
  H.ok(R.RunFocus() and R.RunFocus().set[SMART], "part of the Wailing Caverns run")
  H.no((R.route.notes and R.route.notes[SMART] or ""):find("Wailing Caverns run", 1, true), "on the run: not held for it")
  R.StopRun()
  -- ready to turn in: the turn-in is routed without a run
  LOG = { { id = SMART, title = "Smart Drinks", complete = true, obj = { { "Wailing Essence: 6/6", true } } } }
  R.dirty = true
  R.Update()
  H.no((R.HoldForRun(nil) or {})[SMART], "ready to turn in: not held")
  H.no((R.route.notes and R.route.notes[SMART] or ""):find("run", 1, true), "ready to turn in: no run note")
  -- with dungeon quests switched off there is no run to wait for: worked as before
  R.SetInclude("dungeon", false)
  LOG = { { id = SMART, title = "Smart Drinks", obj = { { "Wailing Essence: 0/6", false } } } }
  R.dirty = true
  R.Update()
  H.eq(R.HoldForRun(nil), nil, "dungeon quests off: nothing held")
  H.no((R.route.notes and R.route.notes[SMART] or ""):find("run", 1, true), "dungeon quests off: no run note")
  R.SetInclude("dungeon", include)
  UnitLevel, LOG = savedLevel, savedLog
  C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedMap, savedPos
  R.dirty = true
  R.Update()
end)

T("ignored page: quest items you kept from throwing away, each suggested again on a click, or all reset", function()
  -- the Ignored page has a reset button for quest items kept from throwing away
  local savedKeep, savedInfo = BBQ.Store.char.keepItems, GetItemInfo
  BBQ.Store.char.keepItems = { [16784] = true, [5810] = true }
  GetItemInfo = function(id)
    if id == 16784 then return "Sapphire of Aku'Mai" end
  end
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local l = rawget(f, "left")
      if f._shown and l and l._text == label then return f end
    end
  end
  NS.UI.Open()
  BBQ.QuestPanel.SetView("ignored")
  H.ok(rowOf("Quest items you kept"), "a section for them")
  local one = rowOf("Sapphire of Aku'Mai")
  H.ok(one, "listed by name")
  H.ok(rowOf("item 5810"), "an item the client does not know yet: by id")
  one._scripts.OnClick(one, "LeftButton")
  H.no(BBQ.Store.char.keepItems[16784], "click: suggested again")
  H.ok(BBQ.Store.char.keepItems[5810], "the other still kept")
  BBQ.QuestPanel.SetView("ignored")
  local all = rowOf("Suggest every kept item again")
  H.ok(all, "the reset row")
  all._scripts.OnClick(all, "LeftButton")
  H.eq(next(BBQ.Store.char.keepItems or {}), nil, "reset: none kept")
  BBQ.QuestPanel.SetView("ignored")
  H.no(rowOf("Suggest every kept item again"), "nothing kept: no reset row")
  H.ok(rowOf("You have not kept any quest item."), "says so")
  BBQ.Store.char.keepItems, GetItemInfo = savedKeep, savedInfo
  BBQ.QuestPanel.SetView("route")
end)

T("ignored page: class quests and dungeon runs you said No thanks to, each offered again on a click, or all reset; /bbq class reset and /bbq dungeon reset", function()
  local savedC, savedD = BBQ.Store.char.classDeclined, BBQ.Store.char.dungeonDeclined
  BBQ.Store.char.classDeclined = { [790] = true, [4402] = true }
  BBQ.Store.char.dungeonDeclined = { ["Ragefire Chasm"] = true, ["Wailing Caverns"] = true }
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local l = rawget(f, "left")
      if f._shown and l and l._text == label then return f end
    end
  end
  NS.UI.Open()
  BBQ.QuestPanel.SetView("ignored")
  H.ok(rowOf("Class quests you said No thanks to"), "a section for class quests")
  H.ok(rowOf("Dungeon runs you said No thanks to"), "a section for dungeon runs")
  local name = R.model:Quest(790).name
  local one = rowOf(name .. " (790)")
  H.ok(one, "a class quest, by name and id")
  one._scripts.OnClick(one, "LeftButton")
  H.no(BBQ.Store.char.classDeclined[790], "click: offered again")
  H.ok(BBQ.Store.char.classDeclined[4402], "the other still declined")
  BBQ.QuestPanel.SetView("ignored")
  local rfc = rowOf("Ragefire Chasm")
  H.ok(rfc, "a dungeon run, by name")
  rfc._scripts.OnClick(rfc, "LeftButton")
  H.no(BBQ.Store.char.dungeonDeclined["Ragefire Chasm"], "click: offered again")
  H.ok(BBQ.Store.char.dungeonDeclined["Wailing Caverns"], "the other still declined")
  BBQ.QuestPanel.SetView("ignored")
  local allC = rowOf("Offer every declined class quest again")
  H.ok(allC, "the class reset row")
  allC._scripts.OnClick(allC, "LeftButton")
  H.eq(next(BBQ.Store.char.classDeclined or {}), nil, "class reset: none declined")
  BBQ.QuestPanel.SetView("ignored")
  local allD = rowOf("Offer every declined dungeon run again")
  H.ok(allD, "the dungeon reset row")
  allD._scripts.OnClick(allD, "LeftButton")
  H.eq(next(BBQ.Store.char.dungeonDeclined or {}), nil, "dungeon reset: none declined")
  BBQ.QuestPanel.SetView("ignored")
  H.no(rowOf("Offer every declined class quest again"), "none declined: no reset row")
  H.ok(rowOf("You have not said No thanks to any class quest."), "says so")
  H.ok(rowOf("You have not said No thanks to any dungeon run."), "says so")
  BBQ.Store.char.classDeclined = { [790] = true }
  BBQ.Store.char.dungeonDeclined = { ["Ragefire Chasm"] = true }
  slash("class reset")
  H.eq(next(BBQ.Store.char.classDeclined or {}), nil, "/bbq class reset")
  H.ok(messages[#messages]:find("offered again", 1, true), messages[#messages])
  slash("dungeon reset")
  H.eq(next(BBQ.Store.char.dungeonDeclined or {}), nil, "/bbq dungeon reset")
  H.ok(messages[#messages]:find("offered again", 1, true), messages[#messages])
  BBQ.Store.char.classDeclined, BBQ.Store.char.dungeonDeclined = savedC, savedD
  BBQ.QuestPanel.SetView("route")
end)

T("ignored page: low quests you kept from abandoning (Leveling (beta)), each asked about again on a click, or all reset", function()
  local savedKeep = BBQ.Store.char.keepQuests
  BBQ.Store.char.keepQuests = { [790] = true, [4402] = true }
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local l = rawget(f, "left")
      if f._shown and l and l._text == label then return f end
    end
  end
  NS.UI.Open()
  BBQ.QuestPanel.SetView("ignored")
  H.ok(rowOf("Quests you kept from abandoning"), "a section for them")
  local name = R.model:Quest(790).name
  local one = rowOf(name .. " (790)")
  H.ok(one, "listed by name and id")
  one._scripts.OnClick(one, "LeftButton")
  H.no(BBQ.Store.char.keepQuests[790], "click: asked again")
  H.ok(BBQ.Store.char.keepQuests[4402], "the other still kept")
  BBQ.QuestPanel.SetView("ignored")
  local all = rowOf("Ask about every kept quest again")
  H.ok(all, "the reset row")
  all._scripts.OnClick(all, "LeftButton")
  H.eq(next(BBQ.Store.char.keepQuests or {}), nil, "reset: none kept")
  BBQ.QuestPanel.SetView("ignored")
  H.no(rowOf("Ask about every kept quest again"), "nothing kept: no reset row")
  H.ok(rowOf("You have not kept any quest from abandoning."), "says so")
  BBQ.Store.char.keepQuests = savedKeep
  BBQ.QuestPanel.SetView("route")
end)

T("play recorder (development copy only, tools/dev): not in the add-on; on at login there, /bbq record off pauses it; saves route steps, quests (on the route or not), experience, levels, deaths and places", function()
  H.eq(BBQ.PlayLog, nil, "the add-on itself has no recorder")
  for line in io.lines(ROOT .. "/BBQuest/BBQuest.toc") do H.no(line:find("PlayLog", 1, true), "not in the add-on's TOC") end
  py_load(ROOT .. "/tools/dev/PlayLog.lua", "BBQuest", NS)
  local PL = BBQ.PlayLog
  H.ok(PL, "the development copy's recorder is loaded")
  local xp, xpMax = 0, 400
  local savedXP, savedMax = UnitXP, UnitXPMax
  UnitXP = function() return xp end
  UnitXPMax = function() return xpMax end
  BBQuestCharDB.playLog = nil
  PL.frame._scripts.OnEvent(PL.frame, "PLAYER_LOGIN")
  local log = BBQuestCharDB.playLog
  H.ok(log and log.on and #log.entries >= 1, "on at login in the development copy, saved per character")
  H.eq(log.entries[1][2], "S", "a session line first")
  local function lastG()
    for i = #log.entries, 1, -1 do
      if log.entries[i][2] == "G" then return log.entries[i] end
    end
  end
  local g0 = lastG()
  H.ok(g0 and g0[3]:find("preset=", 1, true) and g0[3]:find("scope=", 1, true) and g0[3]:find("autoQuest=", 1, true),
    "every setting at the session start: " .. tostring(g0 and g0[3]))
  local nG = #log.entries
  PL.Tick()
  H.eq(lastG(), g0, "unchanged settings: no new line")
  local savedPreset = BBQ.Store.Settings().preset
  BBQ.Store.Set("preset", savedPreset == "leveling" and "balanced" or "leveling")
  PL.Tick()
  H.ok(lastG() ~= g0 and #log.entries > nG, "a changed setting: a new line")
  BBQ.Store.Set("preset", savedPreset)
  local function last(code)
    for i = #log.entries, 1, -1 do
      if log.entries[i][2] == code then return log.entries[i] end
    end
  end
  fire("QUEST_LOG_UPDATE")
  PL.Route(R.route)
  local r = last("R")
  H.ok(r and r[3] == R.route.steps[1].kind, "the route's first step: " .. tostring(r and r[3]))
  -- the steps after it, with how full the log is
  local n = last("N")
  H.ok(n and type(n[3]) == "number" and type(n[4]) == "number", "the log's count and size")
  local s2 = R.route.steps[2]
  H.eq(n and n[5]:match("^%a*"), s2 and s2.kind or "", "the second step's kind first")
  local _, listed = (n and n[5] or ""):gsub(":", "")
  H.eq(listed, math.max(0, math.min(#R.route.steps, 6) - 1), "steps 2 to 6")
  -- the quest state the route came from, once a session: completed quests and the log with its counts
  local j = last("J")
  H.ok(j, "a quest state line at the session's first route")
  local doneIds, nDone = {}, 0
  for id in tostring(j and j[3]):gmatch("%d+") do
    doneIds[tonumber(id)] = true
    nDone = nDone + 1
  end
  local want = 0
  for id, st in pairs(R.eval.state) do
    if st == "completed" then
      want = want + 1
      H.ok(doneIds[id], "completed " .. id .. " listed")
    end
  end
  H.eq(nDone, want, "every completed quest, nothing else")
  H.eq(type(j and j[4]), "string", "the quest log")
  H.eq(j and j[6], 1411, "where you stood")
  local nJ = 0
  PL.Route({ steps = {} })
  PL.Route(R.route)
  for _, e in ipairs(log.entries) do
    if e[2] == "J" then nJ = nJ + 1 end
  end
  H.eq(nJ, 1, "once a session")
  local firstId, at
  for i, s in ipairs(R.route.steps) do
    if s.kind == "pickup" then
      firstId, at = s.quests[1], i
      break
    end
  end
  H.ok(firstId, "a pickup in the route")
  fire("QUEST_ACCEPTED", 2, firstId)
  H.eq(last("A")[3], firstId, "accepted, with its id")
  H.eq(last("A")[4], at == 1 and 1 or 2, "a step of the route")
  fire("QUEST_ACCEPTED", 999999)
  H.eq(last("A")[3], 999999, "the id alone works too")
  H.eq(last("A")[4], 0, "not on the route")
  fire("QUEST_TURNED_IN", 4641, 300, 25)
  H.eq(last("T")[3], 4641, "turned in")
  H.eq(last("T")[4], 300, "its experience")
  xp = 300
  fire("PLAYER_XP_UPDATE", "player")
  xp = 345
  fire("PLAYER_XP_UPDATE", "player")
  xp = 390
  fire("PLAYER_XP_UPDATE", "player")
  xp, xpMax = 20, 900
  fire("PLAYER_LEVEL_UP", 2)
  fire("PLAYER_XP_UPDATE", "player")
  H.eq(last("L")[3], 2, "level up")
  PL.Tick()
  local k = last("K")
  H.ok(k and k[3] == 120, "experience not from quests (kills, exploring): " .. tostring(k and k[3]))
  H.eq(last("P")[3], 1411, "a place")
  fire("PLAYER_DEAD")
  H.ok(last("D"), "a death")
  -- more for improving the guide: givers, offers, objectives, kills, combat, hearth, mount and speed, real map sizes
  local g = { UnitGUID = UnitGUID, GetQuestID = GetQuestID, info = C_Map.GetMapInfo,
    wpos = C_Map.GetWorldPosFromMapPos, V = CreateVector2D, mounted = IsMounted, speed = GetUnitSpeed }
  UnitGUID = function(u)
    if u == "npc" then return "Creature-0-1-2-3-3143-0000AB" end
    if u == "player" then return "Player-1-00000001" end
  end
  fire("QUEST_ACCEPTED", 3, 4641)
  H.eq(last("A")[6], 3143, "the giver's NPC id")
  H.eq(last("A")[7], 1411, "and where you stood")
  GetQuestID = function() return 788 end
  fire("QUEST_DETAIL")
  H.eq(last("Q")[3], 788, "a quest offered")
  H.eq(last("Q")[4], 3143, "by whom")
  -- the quest window is closed by the time an accept or turn-in registers: the giver comes from the last window
  UnitGUID = function(u)
    if u == "player" then return "Player-1-00000001" end
  end
  fire("QUEST_ACCEPTED", 999998)
  H.eq(last("A")[6], 3143, "the giver from the quest window, after it closed")
  H.eq(last("A")[4], 0, "not on the route")
  fire("QUEST_TURNED_IN", 788, 200, 0)
  H.eq(last("T")[7], 3143, "the NPC handed in to, after the window closed")
  fire("QUEST_ACCEPTED", 999997)
  H.eq(last("A")[4], 3, "a follow-up offered at the turn-in, not off the route")
  H.no(PL.frame._events.COMBAT_LOG_EVENT_UNFILTERED, "never the combat log event (protected for add-ons in this client)")
  fire("CHAT_MSG_COMBAT_XP_GAIN", "Scorpid Worker dies, you gain 45 experience.")
  H.eq(last("k")[3], "Scorpid Worker", "a kill, from the experience message")
  H.eq(last("k")[4], 45, "and its experience")
  local savedName, savedDead = UnitName, UnitIsDead
  UnitName = function(u) return u == "target" and "Vile Familiar" or savedName(u) end
  UnitIsDead = function(u) return u == "target" end
  UnitGUID = function(u)
    if u == "target" then return "Creature-0-1-2-3-3101-00000C" end
  end
  fire("CHAT_MSG_COMBAT_XP_GAIN", "Vile Familiar dies, you gain 60 experience. (+30 exp Rested bonus)")
  H.eq(last("k")[3], "Vile Familiar", "with a rested bonus")
  H.eq(last("k")[4], 60, "the kill's own experience")
  H.eq(last("k")[5], 3101, "the creature's id when it is your dead target")
  UnitName, UnitIsDead = savedName, savedDead
  local n1 = #log.entries
  fire("CHAT_MSG_COMBAT_XP_GAIN", "You gain 20 experience.")
  H.eq(#log.entries, n1, "other experience messages are not kills")
  fire("PLAYER_REGEN_DISABLED")
  H.eq(last("C")[3], 1, "combat")
  fire("PLAYER_REGEN_ENABLED")
  H.eq(last("C")[3], 0, "out of combat")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690)
  H.eq(last("H")[3], 1411, "hearthstone, and from where")
  -- in a town (resting: an inn or a city) or not, at the session start and when it changes: playlog.py counts a long
  -- stretch standing still in town as away, and outside town as waiting (for a spawn)
  local savedResting = IsResting
  IsResting = function() return true end
  fire("PLAYER_UPDATE_RESTING")
  H.eq(last("Z")[3], 1, "resting: in town")
  IsResting = function() return false end
  fire("PLAYER_UPDATE_RESTING")
  H.eq(last("Z")[3], 0, "left town")
  IsResting = savedResting
  C_Map.GetMapInfo = function(m) return { name = "Durotar", mapType = 3, parentMapID = 1414 } end
  CreateVector2D = function(x, y) return { x = x, y = y } end
  C_Map.GetWorldPosFromMapPos = function(m, v) return 1, { GetXY = function() return -1000 - 5000 * v.x, 2000 - 6000 * v.y end } end
  IsMounted = function() return true end
  GetUnitSpeed = function() return 11.2 end
  BBQuestCharDB.playLog.maps = nil
  PL.Tick()
  local m = last("M")
  H.ok(m and m[3] == 1411 and m[4] == "Durotar" and m[8] == -1000 and m[10] == -6000, "the map's real corners")
  -- a "secret" value (no arithmetic allowed in this client) is left out, not an error
  local SECRET = setmetatable({}, { __mul = function() error("attempt to perform arithmetic on a secret number value") end })
  issecretvalue = function(v) return v == SECRET end
  GetUnitSpeed = function() return SECRET end
  H.eq(PL.Round(SECRET), nil, "a secret value: left out")
  H.eq(PL.Round(12.34), 12.3, "a plain number: rounded")
  local savedPos = C_Map.GetPlayerMapPosition
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.5 end } end -- moved: a new place
  local okTick, tickErr = pcall(PL.Tick)
  H.ok(okTick, "the tick goes on with a secret speed: " .. tostring(tickErr))
  local p = last("P")
  H.ok(p and p[4] == 50 and p[8] == nil, "the place is kept, the speed left out")
  C_Map.GetPlayerMapPosition = savedPos
  issecretvalue = nil
  local n0 = #log.entries
  PL.Map(1411)
  H.eq(#log.entries, n0, "once per map")
  local savedProgress = R.progress
  local have = 2
  R.progress = { log = { [4641] = { objectives = { {} } } }, LineAt = function() return false, have end }
  PL.Objectives()
  have = 3
  PL.Objectives()
  local o = last("O")
  H.ok(o and o[3] == 4641 and o[5] == 3 and o[7] == 1411, "an objective count went up, and where")
  R.progress = savedProgress
  UnitGUID, GetQuestID, C_Map.GetMapInfo = g.UnitGUID, g.GetQuestID, g.info
  C_Map.GetWorldPosFromMapPos, CreateVector2D, IsMounted, GetUnitSpeed = g.wpos, g.V, g.mounted, g.speed
  slash("record off")
  local n = #log.entries
  fire("QUEST_TURNED_IN", 790, 100, 0)
  H.eq(#log.entries, n, "off: nothing more")
  H.no(log.on, "off")
  slash("record clear")
  H.eq(#BBQuestCharDB.playLog.entries, 0, "cleared")
  PL.frame._scripts.OnEvent(PL.frame, "PLAYER_LOGIN")
  H.ok(BBQuestCharDB.playLog.on, "on again at the next login")
  slash("record on")
  local cap = PL.CAP
  PL.CAP = 50
  for i = 1, 80 do PL.Add("Z", i) end
  H.ok(#BBQuestCharDB.playLog.entries <= 50, "kept to the cap: " .. #BBQuestCharDB.playLog.entries)
  H.eq(BBQuestCharDB.playLog.entries[#BBQuestCharDB.playLog.entries][3], 80, "the newest kept")
  PL.CAP = cap
  slash("record off")
  slash("record clear")
  UnitXP, UnitXPMax = savedXP, savedMax
end)

T("class quest run: when its giver did not offer the quest, the run stops and says so (not 'done')", function()
  local level = UnitLevel
  UnitLevel = function() return 10 end
  R.dirty = true
  R.Update()
  local offers = R.ClassOffers()
  H.ok(#offers > 0, "a class quest to offer")
  local id = offers[1].id
  R.StartClassRun(id)
  R.dirty = true
  R.Update()
  H.eq(BBQuestCharDB.completionist.classRun, id, "run started")
  R.Progress():ObserveNotOffered(id, 3143)
  R.dirty = true
  R.Update()
  H.eq(BBQuestCharDB.completionist.classRun, nil, "the run ended")
  local said = messages[#messages] or ""
  H.ok(said:find("not offered", 1, true) and said:find(tostring(id), 1, true), "says the giver did not offer it: " .. said)
  H.no(said:find("done", 1, true), "not 'done'")
  R.Progress():ForgetNotOffered(id)
  BBQuestCharDB.completionist.classDeclined = { [id] = true }
  R.dirty = true
  R.Update()
  BBQuestCharDB.completionist.classDeclined = nil
  UnitLevel = level
  R.dirty = true
  R.Update()
end)

T("zone ignore list (this character's): /bbq zone ignore and restore, the Zones page's right-click, the Ignored page", function()
  local function rowOf(label)
    for _, f in ipairs(frames) do
      local l = rawget(f, "left")
      if f._shown and l and l._text == label then return f end
    end
  end
  local function pickupsIn(map)
    local n = 0
    for _, s in ipairs(R.route.steps) do
      if s.kind == "pickup" and s.loc and s.loc.map == map then n = n + 1 end
    end
    return n
  end
  BBQ.Store.char.ignoredZones = nil
  R.dirty = true
  R.Update()
  H.ok(pickupsIn(1411) > 0, "Durotar's quests are picked up")
  H.eq(BBQ.LevelZones.Pick(R.model, R.eval, { level = UnitLevel("player"), pos = R.pos, travel = R.Travel() }), 1411,
    "Zone by level picks it while not ignored")
  local before = #messages
  slash("zone ignore")
  H.ok(BBQ.Store.char.ignoredZones and BBQ.Store.char.ignoredZones[1411], "the zone you are in, on this character")
  H.ok(messages[#messages] and messages[#messages]:find("Durotar", 1, true), "says which zone: " .. tostring(messages[#messages]))
  R.dirty = true
  R.Update()
  H.eq(pickupsIn(1411), 0, "nothing picked up in an ignored zone")
  local lzo = { level = UnitLevel("player"), pos = R.pos, travel = R.Travel() }
  H.ok(BBQ.LevelZones.Pick(R.model, R.eval, lzo) ~= 1411, "Zone by level does not pick it")
  for _, z in ipairs(R.Suggestions()) do H.ok(z.map ~= 1411, "not suggested") end
  slash("zone ignore Mulgore")
  H.ok(BBQ.Store.char.ignoredZones[1412], "a zone by name")
  slash("zone list")
  local listed = table.concat(messages, "\n", before + 1)
  H.ok(listed:find("Durotar", 1, true) and listed:find("Mulgore", 1, true), "listed")
  NS.UI.Open()
  BBQ.QuestPanel.SetView("ignored")
  H.ok(rowOf("Zones you ignore"), "a section on the Ignored page")
  local mul = rowOf("Mulgore")
  H.ok(mul, "an ignored zone, by name")
  mul._scripts.OnClick(mul, "LeftButton")
  H.no(BBQ.Store.char.ignoredZones[1412], "click: restored")
  BBQ.QuestPanel.SetView("zones")
  local dur = rowOf("Durotar")
  H.ok(dur and rawget(dur, "right")._text:find("ignored", 1, true), "the Zones page marks it")
  dur._scripts.OnClick(dur, "RightButton")
  H.no(BBQ.Store.char.ignoredZones, "right-click: restored, the list empty")
  BBQ.QuestPanel.SetView("zones")
  dur = rowOf("Durotar")
  dur._scripts.OnClick(dur, "RightButton")
  H.ok(BBQ.Store.char.ignoredZones[1411], "right-click again: ignored")
  slash("zone restore")
  H.no(BBQ.Store.char.ignoredZones, "/bbq zone restore: the zone you are in")
  R.dirty = true
  R.Update()
  H.ok(pickupsIn(1411) > 0, "routed again")
end)

T("color themes: every theme is complete and readable, and choosing one repaints what is already on screen", function()
  local W, errs = NS.UI.W, #NS.errors
  -- WCAG contrast of two colours
  local function lum(c)
    local function ch(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * ch(c[1]) + 0.7152 * ch(c[2]) + 0.0722 * ch(c[3])
  end
  local function contrast(a, b)
    local x, y = lum(a), lum(b)
    if x < y then x, y = y, x end
    return (x + 0.05) / (y + 0.05)
  end
  H.ok(#W.THEME_ORDER >= 4 and W.THEME_ORDER[1] == "journal", "the journal look and at least three more")
  local low = {}
  for _, key in ipairs(W.THEME_ORDER) do
    H.ok(W.THEME_TEXT[key], key .. " has a name")
    W.SetTheme(key)
    for role in pairs(W.THEMES.journal) do H.ok(W.THEMES[key][role] ~= nil, key .. " has " .. role) end
    for _, ground in ipairs({ "bg", "panel", "raised" }) do
      for _, role in ipairs({ "text", "plain", "muted", "accent", "good", "gold", "warn", "bad" }) do
        local min = (ground == "raised" and role ~= "text" and role ~= "accent") and 3 or 4.4
        local c = contrast(W.THEME[role], W.THEME[ground])
        if c < min then low[#low + 1] = string.format("%s %s on %s %.1f", key, role, ground, c) end
      end
    end
    for state, c in pairs(W.STATE) do
      -- the greys of quests you cannot do are faint on purpose
      local min = (state == "excluded" or state == "unavailable" or state == "ineligible") and 1.9 or 3.5
      if contrast(c, W.THEME.panel) < min then low[#low + 1] = string.format("%s state %s %.1f", key, state, contrast(c, W.THEME.panel)) end
    end
  end
  H.eq(table.concat(low, "; "), "", "too faint")
  W.SetTheme("journal")

  local function same(got, want, what)
    H.ok(got, what .. " painted")
    for i = 1, 3 do H.ok(math.abs(got[i] - want[i]) < 1e-6, what .. " in the theme's color") end
  end
  NS.UI.Open()
  BBQ.QuestPanel.SetView("settings")
  local na = BBQ.NextAction.Create()
  local offer = BBQ.DungeonOffer.Create()
  local text = W.THEME.text
  slash("theme parchment")
  H.eq(BBQuestDB.completionist.settings.theme, "parchment", "saved for the account")
  H.ok(W.THEME.text == text, "the color tables stay the same tables")
  local P = W.THEMES.parchment
  same(na._back, P.bg, "next-step frame")
  same(na._border, P.border, "its border")
  same(na.text._color, P.text, "the step")
  same(na.why._color, P.muted, "its notes")
  same(na.use.label._color, P.plain, "Use item")
  same(na.map._back, P.raised, "a button")
  same(NS.UI.frame._back, P.bg, "main window")
  same(offer.go._border, P.accent, "a popup's main button keeps its accent border")
  same(offer.text._color, P.plain, "text without a color of its own")
  same(NS.UI.panel.discord._back, W.BLURPLE, "the Discord button stays blurple")
  same(NS.UI.panel.discord.label._color, { 1, 1, 1 }, "with white text")
  -- drawn over the game's own dark tooltips and windows: not the theme's dark ink
  same(W.GAME.muted, W.THEMES.journal.muted, "tooltip text")
  slash("theme nonsense")
  H.eq(BBQ.Store.Settings().theme, "parchment", "an unknown theme changes nothing")
  slash("theme journal")
  same(na._back, W.THEMES.journal.bg, "back to the journal")
  H.eq(#NS.errors, errs, "no captured errors: " .. (NS.errors[#NS.errors] and NS.errors[#NS.errors].err or ""))
end)

T("background opacity: only backgrounds fade, and the slider applies while it is dragged", function()
  local W, errs = NS.UI.W, #NS.errors
  local na = BBQ.NextAction.Create()
  local st = BBQ.Store.account.settings
  local full = W.THEMES.journal.bg[4]
  H.ok(math.abs(na._back[4] - full) < 1e-6, "unchanged by default")
  slash("opacity 40")
  H.eq(st.opacity, 40, "saved for the account")
  H.ok(math.abs(na._back[4] - full * 0.4) < 1e-6, "background faded: " .. tostring(na._back[4]))
  H.eq(na.map._back[4], 1, "buttons stay solid")
  slash("theme dark")
  H.ok(math.abs(na._back[4] - W.THEMES.dark.bg[4] * 0.4) < 1e-6, "kept when the theme changes")
  slash("theme journal")
  slash("opacity 500")
  H.eq(st.opacity, 100, "at most 100")
  slash("opacity 0")
  H.eq(na._back[4], 0, "0: clear")
  NS.UI.Open()
  BBQ.QuestPanel.SetView("looks")
  local row
  for _, f in ipairs(frames) do
    local l = rawget(f, "left")
    if f._shown and l and l._text == "Background opacity" then row = f end
  end
  H.ok(row and rawget(row, "slider") and row.slider._shown, "a slider on the Looks page")
  H.eq(row.slider.label._text, "0%", "shows the value")
  row.slider._scripts.OnValueChanged(row.slider, 70, false)
  H.eq(st.opacity, 0, "a value set by the guide itself is not a change")
  row.slider._scripts.OnValueChanged(row.slider, 69.6, true)
  H.eq(st.opacity, 70, "dragged: in steps of 5")
  H.eq(row.slider.label._text, "70%")
  H.ok(math.abs(na._back[4] - full * 0.7) < 1e-6, "applied at once")
  slash("opacity reset")
  H.eq(st.opacity, 100, "reset")
  BBQ.QuestPanel.SetView("route")
  H.ok(not (rawget(row, "slider") and row.slider._shown), "the slider goes with its row")
  -- the choice is applied at login, before any frame is drawn
  st.theme, st.opacity = "contrast", 50
  R.ApplyLook()
  H.ok(math.abs(na._back[4] - W.THEMES.contrast.bg[4] * 0.5) < 1e-6 and W.THEME.accent[1] == W.THEMES.contrast.accent[1], "saved look applied")
  st.theme, st.opacity = "journal", 100
  R.ApplyLook()
  H.eq(#NS.errors, errs, "no captured errors: " .. (NS.errors[#NS.errors] and NS.errors[#NS.errors].err or ""))
end)
