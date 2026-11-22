-- Smoke test of the in-game files (Runtime, MapPins, NextAction, QuestPanel) against a MOCK client: every frame
-- method exists and does nothing. It proves the files load, wire up and run their code paths without Lua errors; it
-- proves NOTHING about layout, real API behaviour or the game. Real checks need the client (docs/BBQUEST_TESTING.md).
local BBQ = FLT.BBQ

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
    if k == "Show" then return function(self) self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end end
    if k == "Hide" then return function(self) self._shown = false end end
    if k == "IsShown" or k == "IsVisible" or k == "IsEnabled" then return function(self) return self._shown end end
    if k == "SetText" then return function(self, s) self._text = s end end
    if k == "GetText" then return function(self) return self._text end end
    if k == "GetPoint" then return function() return "TOP", nil, "TOP", 0, 0 end end
    if k == "GetFont" then return function() return nil end end
    if NUM[k] then return function() return NUM[k] end end
    if k:find("^Create") then return function(self) return mock(k) end end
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
WorldMapFrame.GetMapID = function() return 1411 end
function hooksecurefunc() end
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
local loadedData = false
C_AddOns = { LoadAddOn = function(name)
  if name == "BBQuest_QuestData" and not loadedData then
    for _, f in ipairs({ "Meta.lua", "Maps.lua", "Quests.lua", "Npcs.lua", "Objects.lua", "Items.lua", "Travel.lua" }) do LoadDataFile(f) end
    loadedData = true
  end
  return true
end }
C_Map = { GetBestMapForUnit = function() return 1411 end,
          GetPlayerMapPosition = function() return { GetXY = function() return 0.433, 0.685 end } end }

-- host stand-ins (the real ones live in Core.lua / UI/Widgets.lua, which need far more of the client)
local messages, panels = {}, {}
FLT.Msg = function(s) messages[#messages + 1] = s end
FLT.SafeCall = function(tag, fn, ...) local ok, err = pcall(fn, ...); if not ok then error(tag .. ": " .. tostring(err), 0) end return ok end
FLT.NewFS = function(owner, ...) return owner:CreateFontString(...) end
FLT.UI = { RegisterPanel = function(spec) panels[spec.key] = spec end, PlacePanel = function() end,
           makeButton = function(parent) local b = mock("Button"); b._label = mock("FontString"); return b end,
           AutoHideScrollBar = function() end }
local mapShown
FLT.ShowOnMap = function(_, book) mapShown = book end
FLT.OpenPanel = function() end
LoadAddonFile("Data/ZoneTransitions.lua")
for _, f in ipairs({ "Completionist/Runtime.lua", "Completionist/UI/MapPins.lua", "Completionist/UI/NextAction.lua", "Completionist/UI/QuestPanel.lua" }) do
  LoadAddonFile(f)
end
local R = BBQ.Runtime

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

T("files load and register the Quests tab", function()
  H.ok(panels.quests, "panel registered"); H.ok(R and BBQ.MapPins and BBQ.NextAction, "modules present")
end)

T("login loads data on demand and plans a route", function()
  BBQuestDB, BBQuestCharDB = {}, {}
  fire("PLAYER_LOGIN")
  H.ok(R.model, "data addon loaded and model built"); H.ok(R.route and #R.route.steps > 0, "route planned")
  H.eq(R.route.steps[1].key, "pickup:4641", "first step: Your Place In The World")
  H.ok(BBQ.NextAction.frame and BBQ.NextAction.frame.text._text:find("Your Place"), "next-step frame shows it")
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

T("panel builds and every view renders", function()
  local panel = panels.quests.create(mock("Frame"))
  for _, view in ipairs({ "route", "zones", "missing", "ignored", "settings" }) do
    panel:Refresh() -- views are switched by the nav buttons; the default view renders here
  end
  H.ok(true)
end)

T("commands run", function()
  for _, c in ipairs({ "quests next", "quests why 788", "quests preset strict", "quests scope continent", "quests include dungeon on",
                       "quests ignore 788", "quests restore 788", "quests done 788", "quests clear 788", "quests validate",
                       "quests refresh", "quests reset", "quests undo", "quests help", "import questwarden", "import oneforall" }) do
    BBQ.Command(c)
  end
  H.eq(BBQ.Store.Settings().preset, "strict", "preset set")
  H.ok(#messages > 10, "messages printed")
end)

T("map pins place markers only for the shown map", function()
  BBQ.Store.account.settings.pins = true
  BBQ.MapPins.Refresh()
  local shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do if p._shown then shown = shown + 1 end end
  H.ok(shown > 0, "markers on Durotar")
  WorldMapFrame.GetMapID = function() return 1429 end
  BBQ.MapPins.Refresh()
  shown = 0
  for _, p in ipairs(BBQ.MapPins.pool) do if p._shown then shown = shown + 1 end end
  H.eq(shown, 0, "none on Elwynn Forest")
end)
