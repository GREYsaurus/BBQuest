-- Smoke test of the in-game files (every file of BBQuest.toc: Init, Runtime, the window, quest panel, next-step frame,
-- map pins, minimap button) against a MOCK client: every frame method exists and does nothing. It proves the files load
-- in TOC order, wire up and run their code paths without Lua errors; it proves NOTHING about layout, real API
-- behaviour or the game. Real checks need the client (docs/BBQUEST_TESTING.md).
local BBQ = NS.BBQ

-- mock client ------------------------------------------------------------------------------------------------------
local NUM = { GetWidth = 400, GetHeight = 300, GetStringHeight = 12, GetStringWidth = 50, GetVerticalScrollRange = 0,
              GetEffectiveScale = 1, GetCanvasScale = 1, GetFrameLevel = 5 }
local frames = {}
local function mock(kind)
  local obj = { _kind = kind, _scripts = {}, _shown = true, _events = {} }
  return setmetatable(obj, { __index = function(t, k)
    if k == "SetScript" then return function(self, ev, fn) self._scripts[ev] = fn end end
    if k == "HookScript" then return function(self, ev, fn) self._scripts[ev] = fn end end
    if k == "GetScript" then return function(self, ev) return self._scripts[ev] end end
    if k == "RegisterEvent" then return function(self, ev) self._events[ev] = true end end
    if k == "UnregisterEvent" then return function(self, ev) self._events[ev] = nil end end
    if k == "Show" then return function(self) self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end end
    if k == "Hide" then return function(self) self._shown = false end end
    if k == "IsShown" or k == "IsVisible" or k == "IsEnabled" then return function(self) return self._shown end end
    if k == "SetText" then return function(self, s) self._text = s end end
    if k == "GetText" then return function(self) return self._text end end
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
WorldMapFrame = mock("Frame"); WorldMapFrame.ScrollContainer = mock("Frame"); WorldMapFrame.ScrollContainer.Child = mock("Frame")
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
function debugprofilestop() return os.clock() * 1000 end
MAX_QUESTLOG_QUESTS = 20
local LOG = {}
function GetNumQuestLogEntries() return #LOG end
function GetQuestLogTitle(i) local e = LOG[i]; return e.title, 1, nil, false, false, e.complete and 1 or nil, nil, e.id end
function GetNumQuestLeaderBoards(i) return #LOG[i].obj end
function GetQuestLogLeaderBoard(j, i) local o = LOG[i].obj[j]; return o[1], "monster", o[2] end
local flagged = {}
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return flagged[id] == true end }
-- no QuestieDB in this test: "auto" falls back to the optional packaged addon, loaded on demand
local loadRequests = 0
C_AddOns = {
  GetAddOnMetadata = function(name, key) if name == "BBQuest" and key == "Version" then return "test" end end,
  LoadAddOn = function(name)
    if name == "BBQuest_QuestData" then
      loadRequests = loadRequests + 1
      for _, f in ipairs({ "Meta.lua", "Quests.lua", "Npcs.lua", "Objects.lua", "Items.lua" }) do LoadDataFile(f) end
    end
    return true
  end,
}
C_Map = { GetBestMapForUnit = function() return 1411 end,
          GetPlayerMapPosition = function() return { GetXY = function() return 0.433, 0.685 end } end }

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
  H.eq(BBQuestQuestData.quests, nil, "no quest records before they are needed")
  H.eq(#NS.DUNGEON_QUESTS > 30, true, "dungeon table")
end)

T("login creates saved variables, loads the fallback data on demand and plans a route", function()
  -- keys 0.1.0 (the OneForAll-hosted build) left in the account table must not be misread
  BBQuestDB = { window = { height = 500, alpha = 0.9 }, minimap = 7 }
  fire("ADDON_LOADED", "BBQuest")
  H.ok(type(BBQuestDB) == "table" and type(BBQuestCharDB) == "table", "saved variables created")
  H.eq(BBQuestDB.window.height, 500, "0.1.0 keys left alone")
  fire("PLAYER_LOGIN")
  H.ok(R.model, "model built"); H.eq(R.source, "packaged", "no QuestieDB: packaged copy")
  H.ok(R.sourceNote, "the reason is kept: " .. tostring(R.sourceNote))
  H.eq(loadRequests, 1, "BBQuest_QuestData loaded once")
  H.ok(R.route and #R.route.steps > 0, "route planned")
  H.eq(R.route.steps[1].key, "pickup:4641", "first step: Your Place In The World")
  H.ok(BBQ.NextAction.frame and BBQ.NextAction.frame.text._text:find("Your Place"), "next-step frame shows it")
  H.ok(NS.UI.minimapButton, "minimap button created")
end)

T("quest events update the route", function()
  LOG = { { id = 4641, title = "Your Place In The World", complete = true, obj = {} } }
  fire("QUEST_ACCEPTED", 4641)
  H.eq(R.route.steps[1].key, "turnin:4641", "after accepting: turn in")
  fire("QUEST_TURNED_IN", 4641); flagged[4641] = true; LOG = {}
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
  WorldMapFrame:Show(); shownMap = 1411
  BBQ.MapPins.Refresh()
  local shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do if p._shown then shown = shown + 1 end end
  H.ok(shown > 0, "markers on Durotar")
  shownMap = 1429
  BBQ.MapPins.Refresh()
  shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do if p._shown then shown = shown + 1 end end
  H.eq(shown, 0, "none on Elwynn Forest")
end)

T("show on map opens the map there with one target marker", function()
  WorldMapFrame:Hide()
  NS.ShowOnMap({ mapID = 1411, x = 42.1, y = 67.3, name = "Kaltunk" })
  H.ok(WorldMapFrame._shown, "world map opened"); H.eq(shownMap, 1411, "on the target's map")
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
  QuestieLoader = { ImportModule = function() error("not initialised") end }
  set, src = R.HiddenQuests()
  H.ok(set[60860], "a failing Questie falls back to the snapshot")
  QuestieLoader = nil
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
      if #src.droppers > 0 and #src.points > 0 and src.allDroppers <= BBQ.Objectives.WORLD_DROP then q = rec break end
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
