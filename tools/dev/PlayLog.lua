-- BB Quest: play recorder (development only, never in a release)
-- SPDX-License-Identifier: GPL-3.0-only
-- lives outside the BBQuest folder that gets zipped. tools/dev/sync_dev.py puts it into the test copy and that copy's TOC
-- on at every login there, "/bbq record off" pauses it. only writes to BBQuestCharDB.playLog on this PC, nothing is sent
-- anywhere. read it with tools/dev/playlog.py
-- Lines: { time, code, ... }   (npc: the NPC's id, "o<id>" for an object; places are map, x, y in percent)
--   S  session start  version, level, xp, xpMax, preset, scope, race, class, faction, rested xp
--   G  settings       "key=value;..." (every setting this character uses, sorted; include=the quest kinds turned
--                     on), at the session start and whenever one changes
--   E  logout         level, xp
--   R  route step 1   kind, "id,id", yards, map, x, y, steps, preset, scope   (when step 1 changes)
--   N  next steps     quests in the log, log size, "kind:id,id;..." of steps 2 to 6   (after each R line with a step)
--   A  accepted       id, onRoute (1 step 1, 2 later in the route, 3 a follow-up offered at a turn-in, 0 not),
--                     level, npc, map, x, y
--   T  turned in      id, xpReward, money, onRoute, npc, map, x, y
--   Q  offered        id, npc, onRoute, map, x, y   (the quest details window: offered, accepted or not)
--   X  abandoned      id
--   O  objective      id, line, count now, finished (1/0), map, x, y   (a count went up)
--   k  kill           name, xp, npc (when the dead creature is my target), map, x, y   (from the xp message, the
--                     combat log event is protected for addons in this client)
--   C  combat         1 in, 0 out
--   H  hearthstone    map, x, y (where it was used)
--   K  other xp       amount since the last K (kills, exploring, rested bonus included), xp updates
--   L  level up       level, rested xp
--   P  place          map, x, y, taxi (1 on a flight), mounted (1/0), speed (yards a second)
--                     (every TICK seconds when moved, or a new map)
--   M  map            map, name, type, parent, world instance, world x and y of the map's top left and bottom right
--                     (once per map: its real size, against Data/Maps.lua)
--   D  died           map, x, y
--   J  quest state    completed ids ("id,id,..."), the quest log ("id:have/need/finished,...;" per quest, "!" after
--                     the id when ready to turn in), level, map, x, y; once a session, at its first route: with the
--                     A, T and X lines after it, enough to plan the same route offline
--   Z  resting        1 in a town (an inn or a city: resting), 0 not; at the session start and when it changes
--   W  slow update    why, longest stretch ms, route ms, frames, steps
--   !  error          tag, message
local _, ns = ...
local BBQ = ns.BBQ
local R = BBQ.Runtime

local PL = { CAP = 20000, TICK = 10, MOVE = 15, SLOW_MS = 20 }
BBQ.PlayLog = PL

local function now() return time and time() or 0 end
-- Some values come back "secret" in this client (no arithmetic, no comparing, while add-on code runs): those are
-- left out (nil) rather than stopping the tick.
local function secret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) or false end
local function r1(v)
  if v == nil or secret(v) or type(v) ~= "number" then return nil end
  local ok, out = pcall(function() return math.floor(v * 10 + 0.5) / 10 end)
  return ok and out or nil
end
PL.Round = r1

local function log()
  local db = BBQuestCharDB
  if type(db) ~= "table" then return nil end
  if type(db.playLog) ~= "table" then return nil end
  return db.playLog
end
local function on()
  local l = log()
  return l and l.on and l or nil
end

function PL.Add(code, ...)
  local l = on()
  if not l then return end
  local e = { now(), code, ... }
  local list = l.entries
  list[#list + 1] = e
  if #list > PL.CAP then
    -- drop the oldest tenth at once (table.remove from the front is slow)
    local keep, cut = {}, #list - math.floor(PL.CAP * 0.9)
    for i = cut + 1, #list do keep[#keep + 1] = list[i] end
    l.entries = keep
  end
end

local function here()
  local p = R.Position and R.Position() or {}
  return p.map, r1(p.x), r1(p.y)
end

-- The id of the NPC (or "o<id>" for an object) behind a unit's GUID: Creature-0-server-instance-zone-<id>-spawn.
local function npcOf(unit)
  local g = UnitGUID and UnitGUID(unit or "npc")
  if type(g) ~= "string" then return nil end
  local kind, id = g:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  if kind == "GameObject" then return "o" .. id end
  return nil
end

local function settings()
  local s = BBQ.Store and BBQ.Store.Settings and BBQ.Store.Settings() or {}
  return s.preset or "?", s.scope or "?"
end

-- Where a quest is in the current route: 1 its first step, 2 a later step, 0 not in it.
local function onRoute(id, kind)
  local route = R.route
  if not (route and id) then return 0 end
  for i, s in ipairs(route.steps or {}) do
    if (not kind or s.kind == kind) then
      for _, q in ipairs(s.quests or {}) do
        if q == id then return i == 1 and 1 or 2 end
      end
    end
  end
  return 0
end

-- Every setting this character runs with, as one sorted "key=value;..." string (the account's settings with this
-- character's own on top, as Store.Settings gives them).
function PL.SettingsText()
  local Store = BBQ.Store
  if not (Store and Store.Settings and Store.DEFAULTS) then return nil end
  local s = Store.Settings()
  local parts = {}
  for k in pairs(Store.DEFAULTS) do
    local v = s[k]
    if type(v) == "boolean" then v = v and 1 or 0 end
    if v ~= nil and type(v) ~= "table" then parts[#parts + 1] = k .. "=" .. tostring(v) end
  end
  local kinds = {}
  for k in pairs(Store.DEFAULT_INCLUDE or {}) do
    if s.include and s.include[k] then kinds[#kinds + 1] = k end
  end
  table.sort(kinds)
  parts[#parts + 1] = "include=" .. table.concat(kinds, ",")
  table.sort(parts)
  return table.concat(parts, ";")
end

local lastSettings
local function settingsCheck()
  local ok, text = pcall(PL.SettingsText)
  if ok and text and text ~= lastSettings then
    lastSettings = text
    PL.Add("G", text)
  end
end

local xpLast, xpMaxLast, questXp, otherXp, otherN = nil, nil, 0, 0, 0
local function readXp() return UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 0 end

local function session()
  local xp, mx = readXp()
  local preset, scope = settings()
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local _, _, race = UnitRace("player")
  local _, _, class = UnitClass("player")
  PL.Add("S", meta and meta("BBQuest", "Version") or "?", UnitLevel("player"), xp, mx, preset, scope, race, class,
    UnitFactionGroup and UnitFactionGroup("player") or "?", GetXPExhaustion and GetXPExhaustion() or 0)
  xpLast, xpMaxLast = xp, mx
  lastSettings = nil
  snapped = nil
  settingsCheck()
  if IsResting then PL.Add("Z", IsResting() and 1 or 0) end
end

local lastStep, lastPos, lastErr, lastPerf
local snapped -- the quest state (J) is written once a session

-- The quest state the route was planned from (J): completed quests (the evaluation's), and the quest log.
function PL.Snapshot()
  local ev, progress = R and R.eval, R and R.progress
  if not (ev and ev.state and progress) then return false end
  local done = {}
  for id, st in pairs(ev.state) do
    if st == "completed" then done[#done + 1] = id end
  end
  table.sort(done)
  local log = {}
  for id, e in pairs(progress.log or {}) do
    local objs = {}
    for _, o in ipairs(e.objectives or {}) do
      objs[#objs + 1] = string.format("%s/%s/%d", tostring(o.have or "-"), tostring(o.need or "-"), o.finished and 1 or 0)
    end
    log[#log + 1] = tostring(id) .. (e.complete and "!" or "") .. ":" .. table.concat(objs, ",")
  end
  table.sort(log)
  PL.Add("J", table.concat(done, ","), table.concat(log, ";"), UnitLevel and UnitLevel("player") or 0, here())
  return true
end
function PL.Route(route)
  if not on() or not route then return end
  if not snapped then snapped = PL.Snapshot() end
  local s = route.steps and route.steps[1]
  local key = s and s.key or "none"
  if key == lastStep then return end
  lastStep = key
  local preset, scope = settings()
  if not s then
    PL.Add("R", "none", "", 0, nil, nil, nil, 0, preset, scope)
    return
  end
  local ids = {}
  for _, q in ipairs(s.quests or {}) do ids[#ids + 1] = tostring(q) end
  local loc = s.loc or {}
  PL.Add("R", s.kind, table.concat(ids, ","), s.yards and math.floor(s.yards) or -1, loc.map, r1(loc.x), r1(loc.y),
    #route.steps, preset, scope)
  -- the steps after it, to see what step 1 was chosen over (read from the finished route; nothing is planned again)
  local nxt = {}
  for i = 2, math.min(#route.steps, 6) do
    local q = {}
    for _, id in ipairs(route.steps[i].quests or {}) do q[#q + 1] = tostring(id) end
    nxt[#nxt + 1] = tostring(route.steps[i].kind) .. ":" .. table.concat(q, ",")
  end
  local held = 0
  for _ in pairs(R.progress and R.progress.log or {}) do held = held + 1 end
  PL.Add("N", held, R.LogMax and R.LogMax() or 0, table.concat(nxt, ";"))
end

local function flushXp()
  if otherXp > 0 then PL.Add("K", otherXp, otherN) end
  otherXp, otherN = 0, 0
end

-- A map's real size, once per map (C_Map.GetWorldPosFromMapPos of its corners).
function PL.Map(map)
  local l = on()
  if not (l and map) then return end
  l.maps = l.maps or {}
  if l.maps[map] then return end
  l.maps[map] = true
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map) or {}
  local inst, x0, y0, x1, y1
  if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
    local i0, p0 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0))
    local _, p1 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(1, 1))
    if p0 and p1 then
      inst = i0
      x0, y0 = p0:GetXY()
      x1, y1 = p1:GetXY()
    end
  end
  if secret(inst) then inst = nil end
  PL.Add("M", map, info.name, info.mapType, info.parentMapID, inst, r1(x0), r1(y0), r1(x1), r1(y1))
end

-- Objective counts that went up since the last look, with where you were (after each read of the quest log).
local seenObj = {}
function PL.Objectives()
  local p = R.progress
  if not (on() and p and p.log) then return end
  for id, e in pairs(p.log) do
    local prev = seenObj[id] or {}
    seenObj[id] = prev
    for i = 1, #(e.objectives or {}) do
      local fin, have = p:LineAt(id, i)
      have = have or (fin and 1 or 0)
      if prev[i] ~= nil and have > prev[i] then PL.Add("O", id, i, have, fin and 1 or 0, here()) end
      prev[i] = have
    end
  end
  for id in pairs(seenObj) do
    if not p.log[id] then seenObj[id] = nil end
  end
end

function PL.Tick()
  if not on() then return end
  flushXp()
  settingsCheck()
  local p = R.Position and R.Position()
  if p and p.map then
    PL.Map(p.map)
    local moved = not lastPos or lastPos.map ~= p.map
    if not moved and p.x and lastPos.x then
      local d = BBQ.Geo.Straight(R.model or {}, lastPos, p)
      moved = (d == nil) or d >= PL.MOVE
    end
    if moved then
      lastPos = p
      local speed = GetUnitSpeed and GetUnitSpeed("player") or nil
      local mounted = IsMounted and IsMounted()
      if secret(mounted) then mounted = nil end
      PL.Add("P", p.map, r1(p.x), r1(p.y), UnitOnTaxi and UnitOnTaxi("player") and 1 or 0,
        mounted and 1 or 0, r1(speed))
    end
  end
  -- errors captured since the last tick
  local errs = ns.errors or {}
  local last = errs[#errs]
  if last and last ~= lastErr then
    local from = 1
    for i = #errs, 1, -1 do
      if errs[i] == lastErr then
        from = i + 1
        break
      end
    end
    for i = from, #errs do PL.Add("!", errs[i].tag, tostring(errs[i].err):sub(1, 300)) end
    lastErr = last
  end
  -- slow route updates
  local perf = R.perf or {}
  for i = 1, #perf do
    local e = perf[i]
    if e ~= lastPerf and (e.gap or 0) >= PL.SLOW_MS then
      local seen = false
      for j = i + 1, #perf do
        if perf[j] == lastPerf then seen = true end
      end
      if not seen or lastPerf == nil then
        PL.Add("W", e.why, math.floor(e.gap), e.plan and math.floor(e.plan) or -1, e.frames or -1, e.size and e.size.steps or -1)
      end
    end
  end
  lastPerf = perf[#perf]
end

local function onXp()
  local xp, mx = readXp()
  if xpLast then
    local gain = xp - xpLast
    if gain < 0 and xpMaxLast then gain = (xpMaxLast - xpLast) + xp end -- a level up in between
    if gain > 0 then
      local q = math.min(gain, questXp)
      questXp = questXp - q
      if gain - q > 0 then otherXp, otherN = otherXp + gain - q, otherN + 1 end
    end
  end
  xpLast, xpMaxLast = xp, mx
end

-- "Kobold Vermin dies, you gain 45 experience." (also with a rested bonus after it): the creature and the experience.
-- The pattern comes from the client's own format string, so other languages work too.
local killPattern
function PL.KillFrom(text)
  if type(text) ~= "string" then return nil end
  if not killPattern then
    local f = type(COMBATLOG_XPGAIN_FIRSTPERSON) == "string" and COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."
    f = f:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    killPattern = "^" .. f
  end
  local name, xp = text:match(killPattern)
  if not name then return nil end
  return name, tonumber(xp)
end

local ev = CreateFrame("Frame")
PL.frame = ev
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "PLAYER_XP_UPDATE",
                     "PLAYER_LEVEL_UP", "PLAYER_DEAD", "QUEST_DETAIL", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_PROGRESS", "QUEST_COMPLETE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
                     "UNIT_SPELLCAST_SUCCEEDED", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_UPDATE_RESTING" }) do
  pcall(ev.RegisterEvent, ev, e)
end
local turnedIn = {}
-- The NPC of the last quest window (gossip, greeting, details, progress, reward): by the time the game reports an
-- accept or a turn-in, the window is closed and "npc" is gone.
local lastNpc, lastNpcAt
local function giver()
  local n = npcOf("npc")
  if n then return n end
  if lastNpc and now() - (lastNpcAt or 0) <= 30 then return lastNpc end
  return nil
end
-- The last turn-in: a quest accepted right after it, from the same NPC or a follow-up of it, was offered at the
-- turn-in (the route can only plan it once the turn-in is done).
local lastTurnIn, lastTurnInAt, lastTurnInNpc
local function followUp(id)
  if not lastTurnIn or now() - (lastTurnInAt or 0) > 60 then return false end
  local q = R.model and R.model:Quest(id)
  for _, list in ipairs({ q and q.preAll or {}, q and q.preAny or {} }) do
    for _, p in ipairs(list) do
      if p == lastTurnIn then return true end
    end
  end
  return now() - lastTurnInAt <= 10 and lastTurnInNpc ~= nil and giver() == lastTurnInNpc
end
ev:SetScript("OnEvent", function(_, event, a1, a2, a3)
  if event == "PLAYER_LOGIN" then
    -- always on in the development copy: every login turns it on; /bbq record off pauses it until the next login
    if type(BBQuestCharDB) == "table" then
      if type(BBQuestCharDB.playLog) ~= "table" then BBQuestCharDB.playLog = { v = 1, entries = {} } end
      BBQuestCharDB.playLog.on = true
    end
    if on() then session() end
    if C_Timer and C_Timer.NewTicker then PL.ticker = C_Timer.NewTicker(PL.TICK, function() ns.SafeCall("bbq-dev-record", PL.Tick) end) end
    if R.OnUpdate then
      R.OnUpdate(function(route)
        if on() then
          PL.Route(route)
          PL.Objectives()
        end
      end)
    end
    return
  end
  if not on() then return end
  if event == "PLAYER_LOGOUT" then
    flushXp()
    local xp = readXp()
    PL.Add("E", UnitLevel("player"), xp)
  elseif event == "QUEST_ACCEPTED" then
    local id = (type(a2) == "number" and a2) or a1
    local where = onRoute(id, "pickup")
    if where == 0 and followUp(id) then where = 3 end
    PL.Add("A", id, where, UnitLevel("player"), giver(), here())
  elseif event == "QUEST_TURNED_IN" then
    turnedIn[a1 or 0] = true
    questXp = questXp + (a2 or 0)
    local npc = giver()
    lastTurnIn, lastTurnInAt, lastTurnInNpc = a1, now(), npc
    PL.Add("T", a1, a2 or 0, a3 or 0, onRoute(a1, "turnin"), npc, here())
  elseif event == "QUEST_REMOVED" then
    if a1 and not turnedIn[a1] then PL.Add("X", a1) end
    turnedIn[a1 or 0] = nil
  elseif event == "PLAYER_XP_UPDATE" then
    onXp()
  elseif event == "PLAYER_LEVEL_UP" then
    PL.Add("L", a1, GetXPExhaustion and GetXPExhaustion() or 0)
  elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
    local n = npcOf("npc")
    if n then lastNpc, lastNpcAt = n, now() end
  elseif event == "QUEST_DETAIL" then
    local n = npcOf("npc")
    if n then lastNpc, lastNpcAt = n, now() end
    local id = GetQuestID and GetQuestID()
    if id and id > 0 then PL.Add("Q", id, npcOf("npc"), onRoute(id, "pickup"), here()) end
  elseif event == "PLAYER_REGEN_DISABLED" then
    PL.Add("C", 1)
  elseif event == "PLAYER_REGEN_ENABLED" then
    PL.Add("C", 0)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a1 == "player" and a3 == 8690 then PL.Add("H", here()) end
  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
    local name, xp = PL.KillFrom(a1)
    if name then
      local npc
      if UnitName and UnitName("target") == name and UnitIsDead and UnitIsDead("target") then npc = npcOf("target") end
      PL.Add("k", name, xp, npc, here())
    end
  elseif event == "PLAYER_UPDATE_RESTING" then
    if IsResting then PL.Add("Z", IsResting() and 1 or 0) end
  elseif event == "PLAYER_DEAD" then
    local p = R.Position and R.Position() or {}
    PL.Add("D", p.map, r1(p.x), r1(p.y))
  end
end)

-- /bbq record on|off|clear|status (wraps the add-on's command; only in this development copy)
local base = BBQ.Command
BBQ.Command = function(cmd)
  local w1, w2 = (cmd or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if w1 ~= "record" then return base(cmd) end
  local db = BBQuestCharDB
  if type(db) ~= "table" then return end
  if w2 == "on" then
    db.playLog = type(db.playLog) == "table" and db.playLog or { v = 1, entries = {} }
    db.playLog.on = true
    lastStep, lastPos = nil, nil
    session()
    if R.route then PL.Route(R.route) end
    ns.Msg("Recording play (development copy): /bbq record off to stop.")
  elseif w2 == "off" then
    if db.playLog then
      flushXp()
      PL.Add("E", UnitLevel("player"), (readXp()))
      db.playLog.on = false
    end
    ns.Msg("Recording paused until your next login.")
  elseif w2 == "clear" then
    if db.playLog then
      db.playLog.entries = {}
      db.playLog.maps = nil
    end
    ns.Msg("Recording cleared.")
  else
    local l = db.playLog
    ns.Msg(string.format("Recording %s, %d lines. /bbq record on|off|clear", l and l.on and "on" or "off", l and #l.entries or 0))
  end
end
