-- BB Quest offline tests: assertions and synthetic fixture builders.
-- The fixtures are SYNTHETIC (invented ids, names and positions); they test logic and are not quest coverage.
local BBQ = NS.BBQ
local S = BBQ.Schema

H = { results = {}, notes = {} }

function T(name, fn)
  local ok, err = pcall(fn)
  H.results[#H.results + 1] = { name = name, ok = ok, err = ok and nil or tostring(err) }
end
function H.note(s) H.notes[#H.notes + 1] = s end

local function fmt(v)
  if type(v) == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(x) end
    return "{" .. table.concat(parts, ", ") .. "}"
  end
  return tostring(v)
end
function H.eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. fmt(b) .. ", got " .. fmt(a), 2) end end
function H.ok(v, what) if not v then error((what or "assertion") .. " failed", 2) end end
function H.no(v, what) if v then error((what or "assertion") .. ": expected false/nil, got " .. fmt(v), 2) end end
function H.deepEq(a, b, path)
  path = path or "value"
  if type(a) ~= type(b) then error(path .. ": type " .. type(a) .. " ~= " .. type(b), 2) end
  if type(a) ~= "table" then if a ~= b then error(path .. ": " .. fmt(a) .. " ~= " .. fmt(b), 2) end return end
  for k, v in pairs(a) do H.deepEq(v, b[k], path .. "." .. tostring(k)) end
  for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. " missing", 2) end end
end
function H.contains(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end

-- Fixture world -----------------------------------------------------------------------------------------------------
-- Map 1 and 2: outdoor, continent 1, side by side (1000 x 1000 yards each: 1% = 10 yards).
-- Map 3: outdoor, continent 2 (no transport to it). Map 4: an instance interior. Map 5: outdoor without geometry.
function H.Data()
  return {
    meta = { schema = 1, counts = {} },
    maps = {
      [1] = { name = "Fixture Vale", continent = 1, rect = { 0, 0, 1000, 1000 } },
      [2] = { name = "Fixture Ridge", continent = 1, rect = { 0, 1000, 1000, 2000 } },
      [3] = { name = "Far Isle", continent = 2, rect = { 0, 0, 1000, 1000 } },
      [4] = { name = "Fixture Deeps", instance = "dungeon", continent = 1, rect = { 0, 0, 1000, 1000 } },
      [5] = { name = "Unmapped Glen", continent = 1 },
    },
    areas = {}, quests = {}, npcs = {}, objects = {}, items = {},
  }
end

-- spawns: { [map] = { {x, y}, ... } }
function H.Npc(d, id, name, spawns, opts)
  opts = opts or {}
  d.npcs[id] = { name, opts.min or 5, opts.max or 6, opts.rank or 0, nil, spawns, opts.friendly or "AH" }
end
function H.Object(d, id, name, spawns) d.objects[id] = { name, nil, spawns } end
function H.Item(d, id, name, npcDrops, objectDrops) d.items[id] = { name, npcDrops or {}, objectDrops or {} } end

-- fields by name (Schema.QUEST): name, level, reqLevel, races, classes, startNpcs, endNpcs, objectives, preAll ...
function H.Quest(d, id, f)
  local rec = {}
  for name, pos in pairs(S.QUEST) do rec[pos] = f[name] end
  rec[S.QUEST.name] = f.name or ("Quest " .. id)
  rec[S.QUEST.level] = f.level or 5
  rec[S.QUEST.reqLevel] = f.reqLevel or 1
  rec[S.QUEST.races] = f.races or 0
  rec[S.QUEST.classes] = f.classes or 0
  d.quests[id] = rec
  return rec
end

-- A plain kill quest: giver NPC at `giver` = {map, x, y}, kill `count` of npc `target`, turn in at the giver.
function H.KillQuest(d, id, giverId, target, f)
  f = f or {}
  f.startNpcs, f.endNpcs = { giverId }, { giverId }
  f.objectives = f.objectives or { c = { target } }
  return H.Quest(d, id, f)
end

function H.Model(d, layers, opts) return BBQ.Model.New(d, layers or {}, opts or {}) end

-- Progress with a fake server flag: done = { [id] = true } ; api = false -> no completion API (unknown)
function H.Progress(done, store, api)
  local a
  if api ~= false then a = { isFlagged = function(id) return (done or {})[id] == true end } end
  return BBQ.Progress.New(store or {}, a)
end

-- log entry helper: { id, complete, objectives = { {text, finished} } }
function H.Log(id, complete, objectives)
  return { id = id, title = "q" .. id, complete = complete or false, objectives = objectives or {} }
end

-- Planner context. o = { level, raceId, classId, faction, pos, preset, logMax, scope (set of maps), prev, include }
function H.Ctx(model, progress, o)
  o = o or {}
  local ctx = {
    model = model, progress = progress, level = o.level or 5, raceId = o.raceId or 2, classId = o.classId or 1,
    faction = o.faction or "Horde", include = o.include or {}, ignored = o.ignored or {}, ignoredZones = o.ignoredZones, ahead = o.ahead or 3,
  }
  ctx.pos = o.pos
  ctx.travel = BBQ.Geo.Travel.New(model, o.transitions or {}, o.transports or {}, ctx.faction, o.flights, o.known)
  ctx.preset = o.preset or "balanced"
  ctx.logMax = o.logMax or 20
  ctx.logReserve = o.logReserve or 0
  ctx.scopeMaps = o.scope
  ctx.prev = o.prev
  ctx.hearth = o.hearth
  ctx.hasItem = o.hasItem
  ctx.itemCount = o.itemCount
  ctx.maxSteps = o.maxSteps
  ctx.booksOnly = o.booksOnly
  ctx.bookRunAt = o.bookRunAt
  return ctx
end

function H.Plan(model, progress, o)
  local ctx = H.Ctx(model, progress, o)
  return BBQ.Planner.Plan(model, ctx), ctx
end

-- Index of the first step matching kind and quest (nil if none).
function H.StepIndex(route, kind, quest)
  for i, s in ipairs(route.steps) do
    if s.kind == kind and H.contains(s.quests, quest) then return i end
  end
  return nil
end

function H.Describe(model, route)
  local out = {}
  for i, s in ipairs(route.steps) do out[#out + 1] = i .. ". " .. BBQ.Planner.StepText(model, s) end
  return table.concat(out, " / ")
end
