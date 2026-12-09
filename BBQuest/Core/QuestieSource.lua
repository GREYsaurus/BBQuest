-- BB Quest: live data from an installed QuestieDB addon
-- SPDX-License-Identifier: GPL-3.0-only
--
-- When the QuestieDB addon (github.com/Questie/QuestieDB) is installed, its public in-game API (`LibQuestieDB`,
-- contract version 4) gives quests, NPCs, objects and items with QuestieDB's own correction layers, Forever fixes
-- included, already applied. Reading it at runtime means BB Quest's data updates whenever QuestieDB updates (CurseForge
-- / Wago app), without a BB Quest release.
--
-- This file converts QuestieDB records into BB Quest's positional layout (Schema.lua). Records are converted LAZILY (on
-- first use) and cached. QuestieDB is BB Quest's only quest source (a required dependency).
-- What comes from BB Quest itself (Data/Maps.lua, Travel.lua, Timers.lua): map geometry, area names, boats /
-- zeppelins, flight nodes and quest time limits - QuestieDB has no map rectangles or transports.
-- Pure Lua: `lib` is passed in, so tests can use the real QuestieDB loaded offline or a fake.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local EMPTY = BBQ.Util.EMPTY

local QS = {}
BBQ.QuestieSource = QS

-- The contract asked for through GetLibQuestieDB. The adapter was written against contract 4; 5 (pet food data) and
-- 6 (GetLibQuestieDB itself) only added things, so nothing it reads changed.
QS.CONTRACT = 6
-- A QuestieDB from before GetLibQuestieDB (contract 5 or older) is read through its LibQuestieDB global, checked
-- against the contract the adapter was written for.
QS.OLD_CONTRACT = 4

-- The library: lib, why (when refused), checked (true when GetLibQuestieDB already checked the contract).
-- getLib: QuestieDB's GetLibQuestieDB, or nil before it existed; global: returns the LibQuestieDB global, read only
-- for a QuestieDB without GetLibQuestieDB (the global is going away; a refused contract does not fall back to it).
function QS.Lib(getLib, global, addonName)
  if type(getLib) == "function" then
    local lib, why = getLib(QS.CONTRACT, addonName)
    return lib, why, true
  end
  return global and global() or nil, nil, false
end

-- Is a usable QuestieDB there? true, or false and why. checked: the contract was already checked (QS.Lib).
function QS.Check(lib, checked)
  if type(lib) ~= "table" then return false, "QuestieDB is not installed or not loaded" end
  if not checked then
    if type(lib.RequireContract) ~= "function" then return false, "QuestieDB too old (no contract API)" end
    local ok, why = lib.RequireContract(QS.OLD_CONTRACT)
    if not ok then return false, why or "QuestieDB contract mismatch" end
  end
  for _, e in ipairs({ "Quest", "Npc", "Object", "Item" }) do
    if type(lib[e]) ~= "table" or type(lib[e].Get) ~= "function" then return false, "QuestieDB has no " .. e .. " data" end
  end
  return true
end

-- Area id -> uiMap: BB Quest's area table first (client data), then QuestieDB's ZoneDB, walking subzone parents.
local function areaResolver(lib, base)
  local zone = lib.Support and lib.Support.Get and lib.Support.Get("ZoneDB")
  local private = zone and zone.private or EMPTY
  local toUi, parent = private.areaIdToUiMapId or EMPTY, private.subZoneToParentZone or EMPTY
  local areas = base.areas or EMPTY
  local cache = {}
  return function(area)
    local c = cache[area]
    if c ~= nil then return c or nil end
    local a, guard, m = area, 0, nil
    while a and guard < 10 do
      m = (areas[a] and areas[a][1]) or toUi[a]
      if m and m > 0 then break end
      m = nil
      a = parent[a]
      guard = guard + 1
    end
    cache[area] = m or false
    return m
  end
end

-- {[area] = {{x, y}, ...}} -> {[uiMap] = {{x, y}, ...}}; points outside 0..100 dropped (as the converter does).
local function spawns(sp, mapOf, stats)
  if type(sp) ~= "table" then return {} end
  local out, seen = {}, {}
  for area, pts in pairs(sp) do
    local m = type(area) == "number" and mapOf(area)
    if m and type(pts) == "table" then
      for _, p in ipairs(pts) do
        local x, y = p[1], p[2]
        if type(x) == "number" and type(y) == "number" and x > 0 and x <= 100 and y > 0 and y <= 100 then
          local key = m .. ":" .. x .. ":" .. y
          if not seen[key] then
            seen[key] = true
            out[m] = out[m] or {}
            table.insert(out[m], { x, y })
          end
        end
      end
    end
  end
  return out
end

local function ids(t)
  local out = {}
  for _, v in ipairs(type(t) == "table" and t or EMPTY) do if type(v) == "number" then out[#out + 1] = v end end
  return out
end
local function nz(v) if v == 0 then return nil end return v end

local QUEST_KEYS = { "name", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses", "startedBy", "finishedBy",
  "objectives", "preQuestGroup", "preQuestSingle", "exclusiveTo", "nextQuestInChain", "breadcrumbForQuestId",
  "specialFlags", "requiredMaxLevel", "zoneOrSort", "requiredSkill", "requiredMinRep", "sourceItemId",
  "requiredSourceItems", "questFlags", "objectivesText", "triggerEnd" }

-- QuestieDB objectives: { creatures {{id, text}}, objects {{id, text}}, items {{id, text}}, reputation {faction, value},
-- killCredit {{{npcIds}, rootId, text}}, spell } -> BB Quest's { c, o, i, r, k, t }. Kill credit is flattened to every
-- credited NPC plus the root NPC, exactly like Questwarden's import (tools/src/QuestieImport.cs).
local function objectives(obj, trigger, mapOf, stats)
  local out, any = {}, false
  obj = type(obj) == "table" and obj or EMPTY
  for group, key in pairs({ [1] = "c", [2] = "o", [3] = "i" }) do
    local lst = {}
    for _, e in ipairs(type(obj[group]) == "table" and obj[group] or EMPTY) do
      if type(e) == "table" and type(e[1]) == "number" and e[1] > 0 then lst[#lst + 1] = e[1] end
    end
    if #lst > 0 then out[key] = lst; any = true end
  end
  -- creatures to talk to, not kill: Questie's icon type 5 (ICON_TYPE_TALK) as the entry's third value -> cv[id] = "talk"
  for _, e in ipairs(type(obj[1]) == "table" and obj[1] or EMPTY) do
    if type(e) == "table" and type(e[1]) == "number" and e[3] == 5 then
      out.cv = out.cv or {}
      out.cv[e[1]] = "talk"
    end
  end
  -- each NPC once: the root NPC is often also in the credited list (e.g. The Tarnished, 91317)
  local kc, inKc = {}, {}
  local function credit(n) if type(n) == "number" and n > 0 and not inKc[n] then inKc[n] = true; kc[#kc + 1] = n end end
  for _, e in ipairs(type(obj[5]) == "table" and obj[5] or EMPTY) do
    if type(e) == "table" then
      for _, n in ipairs(type(e[1]) == "table" and e[1] or EMPTY) do credit(n) end
      credit(e[2])
    end
  end
  if #kc > 0 then out.k = kc; any = true end
  if type(obj[4]) == "table" and type(obj[4][1]) == "number" then out.r = obj[4]; any = true end
  if type(trigger) == "table" and type(trigger[2]) == "table" then
    local pts = spawns(trigger[2], mapOf, stats)
    if next(pts) then out.t = { trigger[1], pts }; any = true end
  end
  return any and out or {}
end

-- Builds the data table the Model reads: { meta, maps, areas, travel (from `base`), quests, npcs, objects, items (live,
-- lazy), questIds (sorted list) }. `base` is BBQuestQuestData: maps/areas/travel/timers (Data/).
function QS.Build(lib, base, info)
  base = base or {}
  local stats = { converted = 0 }
  local mapOf = areaResolver(lib, base)
  local Q, N, O, I = lib.Quest, lib.Npc, lib.Object, lib.Item
  local QPOS = BBQ.Schema.QUEST

  local function convertQuest(id)
    local v = Q.GetAll(id, QUEST_KEYS)
    if not v or type(v[1]) ~= "string" then return nil end
    stats.converted = stats.converted + 1
    local startedBy, finishedBy = v[6] or EMPTY, v[7] or EMPTY
    local text = v[22]
    if type(text) == "table" then text = table.concat(text, "\n") end
    local rec = {}
    rec[QPOS.name], rec[QPOS.reqLevel], rec[QPOS.level] = v[1], v[2], v[3]
    rec[QPOS.races], rec[QPOS.classes] = v[4] or 0, v[5] or 0
    rec[QPOS.startNpcs], rec[QPOS.startObjects], rec[QPOS.startItems] = ids(startedBy[1]), ids(startedBy[2]), ids(startedBy[3])
    rec[QPOS.endNpcs], rec[QPOS.endObjects] = ids(finishedBy[1]), ids(finishedBy[2])
    rec[QPOS.objectives] = objectives(v[8], v[23], mapOf, stats)
    rec[QPOS.preAll], rec[QPOS.preAny], rec[QPOS.exclusive] = ids(v[9]), ids(v[10]), ids(v[11])
    rec[QPOS.next], rec[QPOS.breadcrumbFor] = nz(v[12]), nz(v[13])
    rec[QPOS.specialFlags], rec[QPOS.maxLevel], rec[QPOS.sort] = v[14] or 0, nz(v[15]), v[16]
    rec[QPOS.reqSkill], rec[QPOS.reqRep], rec[QPOS.sourceItem] = v[17], v[18], nz(v[19])
    rec[QPOS.reqSource], rec[QPOS.questFlags] = ids(v[20]), v[21] or 0
    -- time limits are not in QuestieDB: BB Quest's own table (Data/Timers.lua, CMaNGOS via Questwarden)
    rec[QPOS.timeLimit] = base.timers and base.timers[id] or nil
    rec[QPOS.text] = text
    rec[QPOS.trigger] = type(v[23]) == "table" and type(v[23][1]) == "string" and v[23][1] or nil
    return rec
  end

  local function convertNpc(id)
    local v = N.GetAll(id, { "name", "minLevel", "maxLevel", "rank", "zoneID", "spawns", "friendlyToFaction" })
    if not v or type(v[1]) ~= "string" then return nil end
    return { v[1], v[2], v[3], v[4] or 0, v[5], spawns(v[6], mapOf, stats), v[7] }
  end
  local function convertObject(id)
    local v = O.GetAll(id, { "name", "zoneID", "spawns" })
    if not v or type(v[1]) ~= "string" then return nil end
    return { v[1], v[2], spawns(v[3], mapOf, stats) }
  end
  local function convertItem(id)
    local v = I.GetAll(id, { "name", "npcDrops", "objectDrops", "startQuest", "vendors", "questRewards", "itemDrops" })
    if not v or type(v[1]) ~= "string" then return nil end
    return { v[1], ids(v[2]), ids(v[3]), nz(v[4]), ids(v[5]), ids(v[6]), ids(v[7]) }
  end

  -- lazy tables: a record is converted on first read and kept; a miss is remembered too
  local function lazy(convert)
    local miss = {}
    return setmetatable({}, { __index = function(t, id)
      if type(id) ~= "number" or miss[id] then return nil end
      local ok, rec = pcall(convert, id)
      if ok and rec then rawset(t, id, rec) return rec end
      miss[id] = true
      if not ok then stats.errors = (stats.errors or 0) + 1; stats.lastError = rec end
      return nil
    end })
  end

  local questIds = {}
  for _, id in ipairs(Q.GetAllIds() or EMPTY) do questIds[#questIds + 1] = id end
  table.sort(questIds)

  local data = {
    maps = base.maps or {}, areas = base.areas or {}, travel = base.travel,
    quests = lazy(convertQuest), npcs = lazy(convertNpc), objects = lazy(convertObject), items = lazy(convertItem),
    questIds = questIds, stats = stats,
  }
  info = info or {}
  data.meta = {
    schema = 1, source = "QuestieDB (live)", game = "World of Warcraft: Forever",
    questiedb = { version = info.version, commit = info.commit, contract = QS.CONTRACT, mode = lib.readMode },
    counts = { quests = #questIds },
    generated = info.version and ("QuestieDB " .. info.version) or "QuestieDB (installed)",
  }
  return data
end
