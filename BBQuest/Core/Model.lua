-- BB Quest: the normalized quest model over layered data
-- Copyright (C) 2026 BB Quest contributors. Adapted in part from Questwarden (C) 2026 GREYsaurus
-- (addon/Database/QuestDB.lua, addon/Core/Completionist.lua).
-- SPDX-License-Identifier: GPL-3.0-only
-- layers, later ones win field by field and none of them changes another:
--   1. base: QuestieDB's records (QuestieSource.lua) with my own maps and travel data
--   2. "forever": my corrections (Data/ForeverOverrides.lua)
--   3. "user": the player's own corrections, if any
-- Quest(id).src[field] says where a value came from. unknown stays nil, nothing gets made up
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local S, U = BBQ.Schema, BBQ.Util
local EMPTY = U.EMPTY

local Model = {}
Model.__index = Model
BBQ.Model = Model

local KINDS = { quest = "quests", npc = "npcs", object = "objects", item = "items" }
local LAYOUT = { quest = S.QUEST, npc = S.NPC, object = S.OBJECT, item = S.ITEM }

-- Compiles a list of override entries { kind, id, field = name | record = {...}, value, source, reason, verified }
-- into { [kind] = { [id] = { fields = {name = value}, src = {name = source}, record = rec } } } plus problems.
local function compile(layerName, entries, out, problems)
  for i, e in ipairs(entries or EMPTY) do
    local layout = LAYOUT[e.kind]
    if not layout or type(e.id) ~= "number" then
      problems[#problems + 1] = string.format("%s #%d: unknown kind or id", layerName, i)
    elseif not e.source or e.source == "" then
      problems[#problems + 1] = string.format("%s #%d (%s %d): no source given, ignored", layerName, i, e.kind, e.id)
    else
      out[e.kind] = out[e.kind] or {}
      local slot = out[e.kind][e.id] or { fields = {}, src = {} }
      out[e.kind][e.id] = slot
      if e.record then
        slot.record, slot.recordSrc = e.record, layerName .. ": " .. e.source
      elseif e.field and layout[e.field] then
        if slot.src[e.field] and slot.src[e.field]:find("^" .. layerName .. ":") then
          problems[#problems + 1] = string.format("%s: %s %d field %s is overridden twice", layerName, e.kind, e.id, e.field)
        end
        slot.fields[e.field] = e.value
        slot.src[e.field] = layerName .. ": " .. e.source
      else
        problems[#problems + 1] = string.format("%s #%d: unknown field %s", layerName, i, tostring(e.field))
      end
    end
  end
end

-- data: from QuestieSource.Build, or a test fixture. layers: list of { name, entries }
-- opts.dungeonQuests: [questID] = { name, raid = bool, min = level } (Data/Dungeons.lua)
-- opts.hidden: [questID] = true for quests the game doesn't offer. opts.hiddenSource: where that list came from
function Model.New(data, layers, opts)
  local m = setmetatable({}, Model)
  m.data = data or {}
  for _, k in pairs(KINDS) do m.data[k] = m.data[k] or {} end
  m.data.maps, m.data.areas = m.data.maps or {}, m.data.areas or {}
  m.ov, m.problems = {}, {}
  for _, layer in ipairs(layers or EMPTY) do compile(layer[1], layer[2], m.ov, m.problems) end
  m.dungeonQuests = (opts and opts.dungeonQuests) or {}
  m.hidden = (opts and opts.hidden) or {}
  -- quests the data has but Forever never offers, kept by hand (Data/ForeverOverrides.lua): { [id] = { reason, source } }
  m.notOffered = (opts and opts.notOffered) or BBQ.FOREVER_NOT_OFFERED or {}
  m.hiddenSource = opts and opts.hiddenSource or nil
  m.cache = { quest = {}, npc = {}, object = {}, item = {} }
  m.index = {}
  return m
end

function Model:Meta() return self.data.meta end

-- True when the quest is on the "not offered in this game" list (promotions, removed or duplicate quests).
function Model:IsHidden(id) return self.hidden[id] == true or self.notOffered[id] ~= nil end

-- Raw record of a kind after record-level overrides (a layer may add a whole record), or nil.
local function rawRecord(self, kind, id)
  local slot = self.ov[kind] and self.ov[kind][id]
  if slot and slot.record then return slot.record, slot end
  return self.data[KINDS[kind]][id], slot
end

-- Named view of a record: { id, <field> = value ..., src = { <field> = source } }. Cached.
local function view(self, kind, id)
  if type(id) ~= "number" then return nil end
  local c = self.cache[kind][id]
  if c ~= nil then return c or nil end
  local rec, slot = rawRecord(self, kind, id)
  if not rec then
    self.cache[kind][id] = false
    return nil
  end
  local v = { id = id, src = {} }
  local base = slot and slot.record and slot.recordSrc or "upstream"
  for name, pos in pairs(LAYOUT[kind]) do
    v[name] = rec[pos]
    if rec[pos] ~= nil then v.src[name] = base end
  end
  if slot then
    for name, value in pairs(slot.fields) do
      if value == S.NONE then
        v[name] = nil
      else
        v[name] = value
      end
      v.src[name] = slot.src[name]
    end
  end
  self.cache[kind][id] = v
  return v
end

function Model:Quest(id) return view(self, "quest", id) end
function Model:Npc(id) return view(self, "npc", id) end
function Model:Object(id) return view(self, "object", id) end
function Model:Item(id) return view(self, "item", id) end

-- yield (optional): called every 20 quests, so the first call (it converts every record of a live source: 427 ms
-- offline, in one frame after logging in) can be spread over frames. The list is published only
-- once it is whole.
function Model:QuestIds(yield)
  local ids = self.index.questIds
  if ids then return ids end
  local seen = {}
  ids = {}
  -- a live source (QuestieSource.lua) converts records lazily and lists its ids, since pairs() cannot see them
  if self.data.questIds then
    -- only ids that resolve to a usable record (a source may list ids without a name); the rest are counted
    local skipped = 0
    for i, id in ipairs(self.data.questIds) do
      if yield and i % 20 == 0 then yield() end
      if self.data.quests[id] then
        seen[id] = true
        ids[#ids + 1] = id
      else
        skipped = skipped + 1
      end
    end
    if self.index.questIds then return self.index.questIds end -- built meanwhile by a call that did not pause
    self.skippedIds = skipped
  else
    for id in pairs(self.data.quests) do
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  for id, slot in pairs(self.ov.quest or EMPTY) do
    if slot.record and not seen[id] then ids[#ids + 1] = id end
  end
  table.sort(ids)
  self.index.questIds = ids
  return ids
end

-- Maps

-- { name, continent, rect = {minX, minY, maxX, maxY} (world yards), area, instance = "dungeon"|"raid"|nil } or nil
function Model:Map(mapId) return mapId and self.data.maps[mapId] or nil end
function Model:MapName(mapId)
  local m = self:Map(mapId)
  return m and m.name or (mapId and ("map " .. mapId)) or "?"
end
function Model:AreaMap(area)
  local a = area and self.data.areas[area]
  return a and a[1] or nil
end

-- Positions

-- Every known spawn of an NPC / object: list of { map, x, y } (empty when none is known).
local function spawnList(spawns, out, src)
  out = out or {}
  for _, map in ipairs(U.SortedKeys(spawns)) do
    for _, p in ipairs(spawns[map]) do out[#out + 1] = { map = map, x = p[1], y = p[2], src = src } end
  end
  return out
end
function Model:NpcPoints(id, out)
  local n = self:Npc(id)
  return spawnList(n and n.spawns, out, "npc:" .. tostring(id))
end
function Model:ObjectPoints(id, out)
  local o = self:Object(id)
  return spawnList(o and o.spawns, out, "object:" .. tostring(id))
end

-- a found quest: its only objective is an item lying in the world, and the data lists that same object as a start. on
-- Forever the object only gives the item, no quest. you bring it to the giver, who offers the quest and takes it at once
-- (seen in game: the library books for Owen Thadd and Oran Snakewrithe in Undercity)
-- gives the set of those objects and the item, or nil for other quests
function Model:FoundAt(q)
  local items = q.objectives and q.objectives.i or EMPTY
  if #items ~= 1 or #(q.startObjects or EMPTY) == 0 or #(q.startNpcs or EMPTY) == 0 then return nil end
  local item = self:Item(items[1])
  -- an item with no source at all lies at the start object: A Ludite's Guide to Caring for Your Demonic Pet's book
  -- (QuestieDB lists no drop for it; the Book object in the Swamp of Sorrows is its start)
  local sourceless = item and #(item.npcDrops or EMPTY) == 0 and #(item.objectDrops or EMPTY) == 0
    and #(item.vendors or EMPTY) == 0 and #(item.itemDrops or EMPTY) == 0 and #(item.questRewards or EMPTY) == 0
  local out
  for _, oid in ipairs(q.startObjects) do
    if sourceless then
      out = out or {}
      out[oid] = true
    end
    for _, d in ipairs(item and item.objectDrops or EMPTY) do
      if d == oid then
        out = out or {}
        out[oid] = true
      end
    end
  end
  return out, out and items[1] or nil
end

-- quests a librarian only offers while I carry one of his library books, any of them: Friend of the Library and Greater
-- Friend of the Library. seen in game: Owen Thadd (Undercity) didn't offer it at 19 or 20 without a book. OneForAll's
-- map pins have the same rule from an earlier report
Model.NEEDS_A_BOOK = { [78150] = true, [79536] = true, [82208] = true }

-- The items of the found quests (library books) the quest's givers take, for a NEEDS_A_BOOK quest; for a quest of
-- FOREVER_NEEDS_ITEM (Data/ForeverOverrides.lua), the items it waits for; nil for others.
function Model:BooksFor(q)
  local need = q and BBQ.FOREVER_NEEDS_ITEM and BBQ.FOREVER_NEEDS_ITEM[q.id]
  if need then
    local set = {}
    for _, item in ipairs(need.items or EMPTY) do set[item] = true end
    return set
  end
  if not (q and Model.NEEDS_A_BOOK[q.id]) then return nil end
  local ix = self.index
  if not ix.booksByGiver then
    local by = {}
    for _, id in ipairs(self:QuestIds()) do
      local fq = self:Quest(id)
      local found, item = self:FoundAt(fq)
      if found then
        for _, n in ipairs(fq.startNpcs or EMPTY) do
          by[n] = by[n] or {}
          by[n][item] = true
        end
      end
    end
    ix.booksByGiver = by
  end
  local out = {}
  for _, n in ipairs(q.startNpcs or EMPTY) do
    for item in pairs(ix.booksByGiver[n] or EMPTY) do out[item] = true end
  end
  return out
end

-- capital cities (uiMap) and whose they are. their quests span every level, so quest levels say nothing about danger
-- there. library books in the other faction's capital wait until nothing else is left (Planner)
-- items to get first that take more than one, since QuestieDB's requiredSourceItems has no amounts. Samophlange Manual
-- (3924) is the cover and five pages, with one a single page took the pages off the step. the rest is from an offline
-- scan, amounts from the quest text or Wowhead Classic. where neither says (Dragonmaw Shinbones, Kitchen Assistance,
-- Fetch 'n' Fletch) it stays at one
Model.SOURCE_COUNTS = {
  [11148] = 5,   -- Samophlange Manual Page (Samophlange Manual)
  [4702] = 5,    -- Prospector's Pick (Dwarven Digging: each smashed into one of the 5 Broken Tools)
  [5165] = 3,    -- Sunscale Feather (The Angry Scytheclaws: one on each of the 3 nests)
  [12220] = 5,   -- Intact Elemental Bracer (Elemental Bracers: the Divining Scroll on all 5)
  [15447] = 7,   -- Living Rot (To Kill With Purpose: 7 ground into Coagulated Rot)
  [206170] = 8,  -- Windfury Cone (Stalk With The Earthmother: 8 into the Pine Salve)
  [9320] = 20,   -- Witherbark Skull (Grim Message: 20 on Nimboya's Pike)
  [11018] = 2,   -- Un'Goro Soil (Morrowgrain Research: two with each packet of seeds)
  [4479] = 8,    -- Burning Charm, Thundering Charm, Cresting Charm (Cyclonian: 8 of each into the cauldron for the
  [4480] = 8,    -- Essence of the Exile, quest 1714)
  [4481] = 8,
}
-- Of those, items used one at a time, each for one count of the quest's other objectives (a pick for one Broken Tools,
-- a feather for one nest): what is left to get is what those objectives still lack, once the quest is in your log.
Model.SOURCE_EACH = { [4702] = true, [5165] = true }

Model.CAPITALS = { [1453] = "Alliance", [1455] = "Alliance", [1457] = "Alliance",
                   [1454] = "Horde", [1456] = "Horde", [1458] = "Horde" }
-- the other faction's town a point lies in, or nil: its capital, or within TOWN_YARDS of a flight point only they can use
-- (Sentinel Hill's, for a book in the Westfall inn). not when I have a flight point that close too: Light's Hope Chapel
-- and Everlook are shared. faction is mine, "Alliance" / "Horde"
Model.TOWN_YARDS = 250
function Model:EnemyTown(p, faction)
  if not (p and p.map and faction) then return nil end
  local city = Model.CAPITALS[p.map]
  if city then return city ~= faction and self:MapName(p.map) or nil end
  local flights = self.data and self.data.travel and self.data.travel.flights
  if not flights then return nil end
  local mine = faction == "Alliance" and "A" or "H"
  local enemy
  for _, f in ipairs(flights) do
    if f[3] == p.map then
      local d = BBQ.Geo.Straight(self, p, { map = f[3], x = f[4], y = f[5] })
      if d and d <= Model.TOWN_YARDS then
        if (f[6] or ""):find(mine, 1, true) then return nil end
        enemy = enemy or f[2]
      end
    end
  end
  return enemy
end

-- about which level a zone is for: the lower quartile of its quest levels, without found quests, so a few low quests
-- don't make a high zone look safe. nil for a capital or fewer than 10 quests
-- Western Plaguelands: 55, Swamp of Sorrows: 38, Tirisfal Glades: 6
-- yield (optional) lets a coroutine pause while this is first worked out. only published once it's complete
function Model:ZoneLevel(map, yield)
  local ix = self.index
  if not ix.zoneLevel then
    local by = {}
    for i, id in ipairs(self:QuestIds()) do
      if yield and i % 20 == 0 then yield() end
      local q = self:Quest(id)
      local lv = q and q.level
      if lv and lv > 0 and not self:FoundAt(q) then
        local p = self:StartPoints(q)[1]
        if p and p.map then
          by[p.map] = by[p.map] or {}
          local t = by[p.map]
          t[#t + 1] = lv
        end
      end
    end
    local out = {}
    for m, t in pairs(by) do
      if #t >= 10 then
        table.sort(t)
        out[m] = t[math.floor(#t * 0.25) + 1]
      end
    end
    ix.zoneLevel = out
  end
  if not map or Model.CAPITALS[map] then return nil end
  return ix.zoneLevel[map]
end

-- Where a found quest's item lies: { map, x, y, who, kind = "object", id }.
function Model:FoundPoints(q)
  local out = {}
  for oid in pairs(self:FoundAt(q) or EMPTY) do
    local o = self:Object(oid)
    for _, p in ipairs(self:ObjectPoints(oid)) do
      p.who, p.kind, p.id = o.name, "object", oid
      out[#out + 1] = p
    end
  end
  table.sort(out, function(x, y)
    if x.id ~= y.id then return x.id < y.id end
    return (x.map * 1e6 + x.x * 1e3 + x.y) < (y.map * 1e6 + y.x * 1e3 + y.y)
  end)
  return out
end

-- where a quest is picked up / turned in: list of { map, x, y, who, kind = "npc"|"object"|"item" }
-- found quests only from their giver (FoundAt), the object just gives the item
-- QuestieDB lists one NPC where both factions have their own: the library books are Owen Thadd's (Undercity) and for the
-- Alliance Garion Wendell's in the Mage Tower of Stormwind
Model.TWIN_NPCS = { [211022] = 211033 }

-- A quest's NPCs (givers or takers) with their twins, without those only the other faction can talk to when another
-- remains (self.faction, set by the planner: "Alliance" / "Horde").
local function withTwins(self, ids)
  local all, seen = {}, {}
  for _, id in ipairs(ids or EMPTY) do
    for _, x in ipairs({ id, Model.TWIN_NPCS[id] }) do
      if not seen[x] and self:Npc(x) then
        seen[x] = true
        all[#all + 1] = x
      end
    end
  end
  return all
end

-- A quest's givers (NPC ids), with their other-faction twins (Model.TWIN_NPCS), for either faction.
function Model:StartNpcs(q) return withTwins(self, q and q.startNpcs) end

local function npcsFor(self, ids)
  local all = withTwins(self, ids)
  local letter
  if self.faction == "Alliance" then
    letter = "A"
  elseif self.faction == "Horde" then
    letter = "H"
  end
  if not letter or #all < 2 then return all end
  local mine = {}
  for _, x in ipairs(all) do
    local f = self:Npc(x).friendly
    if not (f == "A" or f == "H") or f == letter then mine[#mine + 1] = x end
  end
  return #mine > 0 and mine or all
end

function Model:StartPoints(q)
  local out = {}
  local found = self:FoundAt(q)
  for _, id in ipairs(npcsFor(self, q.startNpcs)) do
    local n = self:Npc(id)
    for _, p in ipairs(self:NpcPoints(id)) do
      p.who, p.kind, p.id = n.name, "npc", id
      out[#out + 1] = p
    end
  end
  if found and #out > 0 then return out end
  for _, id in ipairs(q.startObjects or EMPTY) do
    local o = self:Object(id)
    for _, p in ipairs(self:ObjectPoints(id)) do
      p.who, p.kind, p.id = o.name, "object", id
      out[#out + 1] = p
    end
  end
  return out
end
function Model:EndPoints(q)
  local out = {}
  for _, id in ipairs(npcsFor(self, q.endNpcs)) do
    local n = self:Npc(id)
    for _, p in ipairs(self:NpcPoints(id)) do
      p.who, p.kind, p.id = n.name, "npc", id
      out[#out + 1] = p
    end
  end
  for _, id in ipairs(q.endObjects or EMPTY) do
    local o = self:Object(id)
    for _, p in ipairs(self:ObjectPoints(id)) do
      p.who, p.kind, p.id = o.name, "object", id
      out[#out + 1] = p
    end
  end
  return out
end

-- The item that starts a quest no NPC or object gives (nil for other quests).
function Model:StarterItem(q)
  if #(q.startNpcs or EMPTY) > 0 or #(q.startObjects or EMPTY) > 0 then return nil end
  return (q.startItems or EMPTY)[1]
end

-- The quest's "home" map: where it is picked up, else where it is turned in, else its sort area's map (nil if unknown).
function Model:HomeMap(q)
  local p = self:StartPoints(q)[1] or self:EndPoints(q)[1]
  if p then return p.map end
  if q.sort and q.sort > 0 then return self:AreaMap(q.sort) end
  return nil
end

-- Indexes (built on first use)

local function addTo(t, k, v)
  local l = t[k]
  if not l then
    l = {}
    t[k] = l
  end
  l[#l + 1] = v
end

-- yield (optional): as in QuestIds (187 ms offline on the first call). Built aside and published whole, so a build
-- that pauses never leaves half an index for another caller.
function Model:BuildIndexes(yield)
  if self.index.built then return self.index end
  local ix = {}
  ix.requiredBy, ix.byHomeMap, ix.exclusiveOf, ix.byName = {}, {}, {}, {}
  for i, id in ipairs(self:QuestIds(yield)) do
    if yield and i % 20 == 0 then yield() end
    local q = self:Quest(id)
    if q.name then addTo(ix.byName, q.name, id) end
    for _, p in ipairs(q.preAll or EMPTY) do addTo(ix.requiredBy, p, id) end
    for _, p in ipairs(q.preAny or EMPTY) do addTo(ix.requiredBy, p, id) end
    local home = self:HomeMap(q)
    if home then addTo(ix.byHomeMap, home, id) end
    -- exclusivity counts both ways: the data may list it on one side only
    for _, e in ipairs(q.exclusive or EMPTY) do
      ix.exclusiveOf[id] = ix.exclusiveOf[id] or {}
      ix.exclusiveOf[id][e] = true
      ix.exclusiveOf[e] = ix.exclusiveOf[e] or {}
      ix.exclusiveOf[e][id] = true
    end
  end
  if self.index.built then return self.index end -- built meanwhile by a call that did not pause
  local into = self.index
  into.requiredBy, into.byHomeMap, into.exclusiveOf, into.byName = ix.requiredBy, ix.byHomeMap, ix.exclusiveOf, ix.byName
  into.built = true
  return into
end

function Model:RequiredBy(id) return self:BuildIndexes().requiredBy[id] or EMPTY end
function Model:ExclusiveOf(id) return self:BuildIndexes().exclusiveOf[id] or EMPTY end
function Model:QuestsOnMap(map) return self:BuildIndexes().byHomeMap[map] or EMPTY end
function Model:QuestsNamed(name) return name and self:BuildIndexes().byName[name] or EMPTY end

-- the quest a giver offers when the game only gives its title (the greeting window): quests of that name this giver
-- starts, by creature id, or by NPC name for a copy of it under another id. can be several versions
-- not one that needs another of them first: Orgnil Soulscar gives Threat from Below 99051 and then 99052, same title
local function firstOfChain(self, ids)
  if #ids < 2 then return ids end
  local set = {}
  for _, id in ipairs(ids) do set[id] = true end
  local out = {}
  for _, id in ipairs(ids) do
    local q, after = self:Quest(id), false
    for _, p in ipairs(q.preAll or EMPTY) do
      if set[p] then after = true end
    end
    for _, p in ipairs(q.preAny or EMPTY) do
      if set[p] then after = true end
    end
    if not after then out[#out + 1] = id end
  end
  return #out > 0 and out or ids
end
function Model:OfferedNamed(name, npcId, npcName)
  local byId, byName = {}, {}
  for _, id in ipairs(self:QuestsNamed(name)) do
    for _, n in ipairs(self:StartNpcs(self:Quest(id))) do
      if n == npcId then
        byId[#byId + 1] = id
        break
      end
      local npc = npcName and self:Npc(n)
      if npc and npc.name == npcName then
        byName[#byName + 1] = id
        break
      end
    end
  end
  return firstOfChain(self, #byId > 0 and byId or byName)
end

-- Special kinds

local function hostileElite(self, npcId, faction)
  local n = self:Npc(npcId)
  if not n or not (n.rank == 1 or n.rank == 2 or n.rank == 3) then return false end
  local f = n.friendly
  if f == nil then return true end
  local letter
  if faction == "Alliance" then
    letter = "A"
  elseif faction == "Horde" then
    letter = "H"
  end
  return letter ~= nil and not f:find(letter, 1, true)
end

-- Whether a quest's kill targets include an elite hostile to you.
local function hasHostileElite(self, q, faction)
  local obj = q.objectives or EMPTY
  for _, n in ipairs(obj.c or EMPTY) do
    if hostileElite(self, n, faction) then return true end
  end
  for _, n in ipairs(obj.k or EMPTY) do
    if hostileElite(self, n, faction) then return true end
  end
  return false
end

-- A quest item that drops only from elites hostile to you (Assault on Fenris Isle: Thule's Head, from Thule
-- Ravenclaw; no object or vendor has it). Only for the warning: it does not make the quest a group quest, so it stays
-- in the route.
local function itemFromElites(self, q, faction)
  local obj = q.objectives or EMPTY
  for _, i in ipairs(obj.i or EMPTY) do
    local it = self:Item(i)
    local drops = it and it.npcDrops or EMPTY
    if #drops > 0 and #(it.objectDrops or EMPTY) == 0 and #(it.vendors or EMPTY) == 0 then
      local all = true
      for _, n in ipairs(drops) do
        if not hostileElite(self, n, faction) then
          all = false
          break
        end
      end
      if all then return true end
    end
  end
  return false
end

-- Battleground quests the data files under a city: For Great Honor (Orgrimmar) and Concerted Efforts (Ironforge),
-- marks of honor from every battleground, the first time and the repeatable one.
Model.BATTLEGROUND_IDS = { [8367] = true, [8371] = true, [8385] = true, [8388] = true }

-- The routing kind of a quest (nil for an ordinary quest) and flags { escort, timed, elite, dungeon = info }.
-- Adapted from Questwarden's Completionist:Special(); dungeon and raid membership comes from Data/Dungeons.lua
-- (OneForAll's lists of QuestieDB Forever quest ids), since the trimmed spawn data has no instance interiors.
function Model:Special(q, faction)
  local flags = {}
  if U.HasBit(q.questFlags or 0, S.QUEST_FLAG_PARTY_ACCEPT) then flags.escort = true end
  if q.timeLimit then flags.timed = q.timeLimit end
  local d = self.dungeonQuests[q.id]
  if d then flags.dungeon = d end
  if hasHostileElite(self, q, faction) then flags.elite = true end
  local sort = q.sort or 0
  local kind
  if S.SORT_PVP[sort] or S.PVP_AREAS[sort] or Model.BATTLEGROUND_IDS[q.id] then
    kind = "pvp"
  elseif S.SORT_SEASONAL[sort] then
    kind = "seasonal"
  elseif q.reqSkill or S.SORT_PROFESSION[sort] then
    kind = "profession"
  elseif U.HasBit(q.specialFlags or 0, S.SPECIAL_FLAG_REPEATABLE) then
    kind = "repeatable"
  elseif sort < 0 and (q.classes or 0) == 0 and not S.SORT_CLASS[sort] and not S.SORT_ORDINARY[sort] then
    kind = "event"
  elseif q.level and q.level < 0 then
    kind = "event"
  elseif q.reqRep then
    kind = "reputation"
  elseif d then
    kind = d.raid and "raid" or "dungeon"
  elseif flags.elite then
    kind = "group"
  end
  return kind, flags
end

-- a holiday errand: talk, bring or buy something, nothing to fight (Treats for Great-father Winter, the elders,
-- Children's Week). the data rates them all 60 while most need level 10, so that 60 means nothing
-- not the Darkmoon Faire's (its items come in tiers by level), and not quests that flag you for PvP
Model.HOLIDAY_OTHER = { [-284] = true } -- Children's Week: not among the seasonal sorts
Model.DARKMOON_SORT = -364
function Model:IsHolidayErrand(q)
  local sort = q and q.sort or 0
  if sort >= 0 or sort == Model.DARKMOON_SORT or not (S.SORT_SEASONAL[sort] or Model.HOLIDAY_OTHER[sort]) then return false end
  local cache = self.index.holidayErrand
  if not cache then
    cache = {}
    self.index.holidayErrand = cache
  end
  local v = cache[q.id]
  if v == nil then
    v = not Model.PVP_FLAG_IDS[q.id]
    for _, o in ipairs(v and BBQ.Objectives.For(self, q) or EMPTY) do
      if o.kind == "kill" or #(o.droppers or EMPTY) > 0 then
        v = false
        break
      end
    end
    cache[q.id] = v
  end
  return v
end

-- Can a character of `level` go where the quest starts and ends? Not inside a dungeon, nor in a zone more than
-- Model.ZONE_GAP levels above you (an elder in Winterspring).
Model.ZONE_GAP = 5
function Model:WithinReach(q, level, yield)
  for _, pts in ipairs({ self:StartPoints(q), self:EndPoints(q) }) do
    local ok = #pts == 0
    for _, p in ipairs(pts) do
      local m = self:Map(p.map)
      local zl = self:ZoneLevel(p.map, yield)
      if not (m and m.instance) and not (zl and zl > level + Model.ZONE_GAP) then
        ok = true
        break
      end
    end
    if not ok then return false end
  end
  return true
end

-- An NPC that is elite, rare elite or a boss and hostile to you (or of unknown faction).
function Model:IsHostileElite(npcId, faction) return hostileElite(self, npcId, faction) end

-- A quest that may be too hard alone, outside dungeons and raids (they are group content anyway): its kill targets
-- include an elite hostile to you, or a quest item drops only from such elites (rank elite, rare elite or boss in QuestieDB). The game's own "Group" tag is only
-- known for quests in your log (Runtime reads the suggested group size there).
function Model:IsEliteQuest(q, faction)
  return q ~= nil and not self.dungeonQuests[q.id] and (hasHostileElite(self, q, faction) or itemFromElites(self, q, faction))
end

-- escort quests, by the objective's wording ("Escort Miran to the excavation site", "Protect Kinelory", "Lead Mist
-- safely to ...", "Erland must reach Rane Yorick"). hacky, but QuestieDB has no escort flag, and "party accept" also marks
-- scripted events and duels while Forever's own escorts lack it
Model.ESCORT_WORDS = { "escort", "protect", "defend", "^help ", "^lead ", "^take .+ to ", "must reach", "rescue",
                       "escape" }
-- escorts whose objective says otherwise: Jail Break! (Marshal Windsor), The Great Masquerade (Reginald Windsor),
-- Corrupted Sabers (the corrupted cat); and the giver to keep alive where you stand: Gerenzo's Orders (Piznik mines
-- while waves come), What Is Going On? (Gor'shak)
Model.ESCORT_IDS = { [4322] = true, [6403] = true, [4506] = true, [1090] = true, [3982] = true }
-- quests that flag you for PvP, the data can't tell. ids from Wowhead's Forever PvP quests (2026-11-28), minus the
-- battlegrounds Model:Special already knows: The Final Message to the Wildhammer and its two before, The Last Barov, Arena
-- Master, Brawl at the Maul, Silithus and Eastern Plaguelands world PvP, Darkspear Islands, For Great Honor, Concerted
-- Efforts, the Midsummer and Hallow's End raids on the other faction
-- found in game: Digging for Answers (94727, Riverglades, a Twilight's Hammer miner in Sunnyglade)
-- the PvP setting is only for battleground quests (Darkspear Islands, For Great Honor and Concerted Efforts are)
Model.PVP_FLAG_IDS = {
  [1657] = true, [1658] = true, [5342] = true, [5344] = true, [7810] = true, [7841] = true, [7842] = true,
  [7843] = true, [8322] = true, [8367] = true, [8371] = true, [8373] = true, [8385] = true, [8388] = true,
  [8409] = true, [9419] = true, [9422] = true, [9664] = true, [9665] = true, [94727] = true, [97270] = true,
  [98887] = true, [98888] = true, [98889] = true, [98890] = true, [98891] = true, [98892] = true, [98893] = true,
  [98894] = true, [98895] = true, [98896] = true, [98897] = true, [98898] = true, [98899] = true, [98900] = true,
  [98901] = true, [98902] = true, [98903] = true, [98904] = true, [98905] = true, [98906] = true, [98907] = true,
  [98908] = true, [98919] = true, [99233] = true, [99234] = true
}
-- What to do that the data does not say, by quest id, shown on its work steps (found in game): Dwarven Digging
-- (746, Mulgore): the Broken Tools are the Prospector's Picks smashed at a forge.
Model.QUEST_TIPS = {
  [746] = "Use the Prospector's Picks at the forge to smash them into Broken Tools.",
  -- Strahnbrad Mystery (Alterac Mountains)
  [95534] = "Use dynamite or an AoE fire spell for the Ancient Fire Elemental.",
}
function Model:QuestTip(id) return Model.QUEST_TIPS[id] end

-- WoW Forever's Camping 101 quests (QuestSort -666 "Camping"): "Camping 101: Cooking" is finished by learning that
-- profession from the trainer it sends you to (without this, the step said only "talk to Gremlock Pilsnor").
-- Returns the profession's skill line id and name, or nil.
function Model:CampingSkill(q)
  local prof = q and q.sort == -666 and q.name and q.name:match("^Camping 101: (.+)$")
  if not prof then return nil end
  for id, name in pairs(BBQ.PROFESSIONS) do
    if name == prof then return id, name end
  end
  return nil
end

function Model:FlagsPvp(q) return q ~= nil and Model.PVP_FLAG_IDS[q.id] == true end

-- creatures that are no fight, by id: the words shown before the name. all found in game
-- Among the Faithful (92528): hide behind the Wardrobe. The Western Watch (93926): find Vaaniel, talk or inspect the body
-- Blood Tithe (92679): listen to Alvarion Windfield, find and talk to Aamelia. The Wounds of Betrayal (94489): heal the
-- seven Injured Druids
Model.CREATURE_VERBS = { [254128] = "hide behind", [252155] = "talk to or inspect", [252800] = "talk to",
  [252448] = "listen to",
  [258134] = "heal", [258137] = "heal", [258138] = "heal", [258275] = "heal", [258277] = "heal", [258288] = "heal",
  [258289] = "heal",
  -- older quests whose credit creature is not a kill: escorts, deliveries, items used on them
  [6015] = "bring Tooga to", [6626] = "talk to", [6669] = "lead back", [9459] = "show the Molt to",
  [16254] = "give the Writ to", [4700] = "use the Kombobulator on", [4701] = "use the Kombobulator on",
  [4702] = "use the Kombobulator on" }

-- The words of the log line an NPC objective goes with, where the line does not name the NPC (Desperate Times: Ayessa
-- Dawnsinger is "Recruit the Windshapers", Elaadrin Evengale "Recruit the High Order").
Model.OBJECTIVE_LINES = { [251968] = "Windshapers", [252475] = "High Order" }

-- The words for a place to reach, where neither the data nor the log says what to do there [quest id] = words.
-- Confront Lorthuna: the marked spot is the portal, the credit comes at the top, joining Elaadrin and Ayessa (after
-- the portal the objective is still 0/1, both waiting further on).
Model.EXPLORE_WORDS = {
  [92646] = "take the portal up to the Rohashi Spires, then join Elaadrin and Ayessa",
  [93835] = "take the portal up to the Rohashi Spires, then join Elaadrin and Ayessa",
}

-- Quest-starting items too rare to hunt for: the Pendant of Myzrael (Crystal in the
-- Mountains, Arathi Highlands). The route gets one only when nothing else is left (Planner), and no zone is suggested
-- for it (Suggest); with the item in your bags its quest is started as usual.
Model.RARE_STARTERS = { [4614] = true }
function Model:RareStarter(itemId) return itemId ~= nil and Model.RARE_STARTERS[itemId] == true end

function Model:IsEscort(q)
  if q and Model.ESCORT_IDS[q.id] then return true end
  local t = q and q.trigger
  if type(t) ~= "string" then return false end
  t = t:lower()
  for _, w in ipairs(Model.ESCORT_WORDS) do
    if t:find(w) then return true end
  end
  return false
end

-- The profession a quest needs: skill line id and minimum rank (nil rank: any), from QuestieDB's requiredSkill or the
-- quest's profession QuestSort. nil when it names none.
function Model:ProfessionSkill(q)
  local sk = q and q.reqSkill
  if type(sk) == "table" and sk[1] and sk[1] > 0 then return sk[1], (sk[2] and sk[2] > 1) and sk[2] or nil end
  if type(sk) == "number" and sk > 0 then return sk, nil end
  local sid = q and BBQ.SORT_SKILL[q.sort or 0]
  if sid then return sid, nil end
  return nil
end

-- Validation

-- Problems in the layered data that matter at runtime (dangling references, prerequisite cycles, conflicting
-- overrides). Cheap enough for a /bbq command and for the offline tests.
function Model:Validate()
  local out = {}
  for _, p in ipairs(self.problems) do out[#out + 1] = "override: " .. p end
  local ids = self:QuestIds()
  if (self.skippedIds or 0) > 0 then
    out[#out + 1] = string.format("%d quest ids of the source have no usable record (no name) and are left out", self.skippedIds)
  end
  local known = U.Set(ids)
  for _, id in ipairs(ids) do
    local q = self:Quest(id)
    for _, p in ipairs(q.preAll or EMPTY) do
      if not known[p] then out[#out + 1] = string.format("quest %d needs unknown quest %d", id, p) end
    end
    for _, p in ipairs(q.preAny or EMPTY) do
      if not known[p] then out[#out + 1] = string.format("quest %d needs unknown quest %d", id, p) end
    end
  end
  -- cycles over prerequisite edges (AND and OR): colour DFS without recursion
  local colour = {}
  for _, start in ipairs(ids) do
    if not colour[start] then
      local stack = { { start, 0 } }
      colour[start] = 1
      while #stack > 0 do
        local top = stack[#stack]
        local q = self:Quest(top[1])
        local edges = {}
        for _, p in ipairs(q and q.preAll or EMPTY) do edges[#edges + 1] = p end
        for _, p in ipairs(q and q.preAny or EMPTY) do edges[#edges + 1] = p end
        top[2] = top[2] + 1
        local nxt = edges[top[2]]
        if nxt == nil then
          colour[top[1]] = 2
          stack[#stack] = nil
        elseif known[nxt] then
          if colour[nxt] == 1 then
            out[#out + 1] = string.format("prerequisite cycle through quests %d and %d", top[1], nxt)
          elseif not colour[nxt] then
            colour[nxt] = 1
            stack[#stack + 1] = { nxt, 0 }
          end
        end
      end
    end
  end
  return out
end
