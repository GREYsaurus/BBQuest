-- BB Quest: dungeon runs, "you will soon outlevel this dungeon"
-- SPDX-License-Identifier: GPL-3.0-only
-- which dungeons to suggest, the quests a run routes, and what to do inside. no WoW API here
-- "open" = I can still do it, also when it's given inside or waits for a prerequisite I can do now
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local DR = {}
BBQ.DungeonRun = DR

DR.WINDOW = 2 -- suggest a dungeon from this many levels below the top of its range

local DOING = { available = true, inprogress = true, ready = true }

local questLevel = U.QuestLevel

-- Can this quest be done from where the character stands (itself, or after prerequisites that can)? Adds each such
-- quest that is not completed to `out`. memo: [id] = true/false.
local function reach(model, eval, id, out, memo, depth)
  if memo[id] ~= nil then return memo[id] end
  memo[id] = false -- cycles count as not reachable
  local st = eval.state[id]
  local ok = false
  if st == "completed" then
    ok = true
  elseif DOING[st] then
    ok = true
    out[id] = true
  elseif st == "missing" and (eval.info[id] or EMPTY).reason == "no known quest giver position" then
    ok = true
    out[id] = true -- given inside the dungeon (An Ancient Grudge, from a Ghostly Attendant)
  elseif st == "blocked_prereq" and depth < 30 then
    local q = model:Quest(id)
    ok = q ~= nil
    for _, p in ipairs(q and q.preAll or EMPTY) do
      if not reach(model, eval, p, out, memo, depth + 1) then ok = false end
    end
    local any = q and q.preAny or EMPTY
    if ok and #any > 0 then
      -- one of them is enough: a done one, else one in progress, else the lowest-level doable one
      local pick
      for _, p in ipairs(any) do
        if eval.state[p] == "completed" then
          pick = p
          break
        end
      end
      if not pick then
        for _, p in ipairs(any) do
          local s = eval.state[p]
          if s == "inprogress" or s == "ready" then
            pick = p
            break
          end
        end
      end
      if pick then
        reach(model, eval, pick, out, memo, depth + 1)
      else
        local best, bestLv
        for _, p in ipairs(any) do
          local probe = {}
          if reach(model, eval, p, probe, {}, depth + 1) then
            local pq = model:Quest(p)
            local lv = pq and questLevel(pq) or 999
            if not best or lv < bestLv then best, bestLv = p, lv end
          end
        end
        if best then
          reach(model, eval, best, out, memo, depth + 1)
        else
          ok = false
        end
      end
    end
    if ok then out[id] = true end
  end
  memo[id] = ok
  return ok
end

-- some quests have items from different places (DUNGEON_PARTS): is this objective done in `dungeon`?
-- others also gets the names of the other places
function DR.ObjectiveHere(model, id, dungeon, text)
  local parts = dungeon and (ns.DUNGEON_PARTS or EMPTY)[id]
  if not parts then return true end
  for _, p in ipairs(parts) do
    local it = model:Item(p[1])
    if it and it.name and text and text:find(it.name, 1, true) then return p[2] == dungeon end
  end
  return false
end

-- The parts of a quest done elsewhere, not finished in the log entry: { "Enchanted Silver Ingot in Shadowfang Keep",
-- "Purified Kor Gem from Seeking the Kor Gem" }; nil for a quest without parts.
function DR.PartsElsewhere(model, id, dungeon, entry)
  local parts = dungeon and (ns.DUNGEON_PARTS or EMPTY)[id]
  if not parts then return nil end
  local out = {}
  for _, p in ipairs(parts) do
    local it = model:Item(p[1])
    local name = it and it.name
    if name and p[2] ~= dungeon then
      local finished = false
      for _, o in ipairs(entry and entry.objectives or EMPTY) do
        if o.text and o.text:find(name, 1, true) and o.finished then finished = true end
      end
      if not finished then
        local q = p[3] and model:Quest(p[3])
        out[#out + 1] = p[2] and (name .. " in " .. p[2]) or q and (name .. " from " .. (q.name or ("quest " .. p[3])))
          or name
      end
    end
  end
  return out
end

-- Is this quest turned in inside a dungeon? true when it has an ender but the data places none of them (dungeon NPCs
-- have no positions: Deathstalker Vincent for Deathstalkers in Shadowfang).
function DR.TurnedInInside(model, id)
  local q = model:Quest(id)
  if not q or #model:EndPoints(q) > 0 then return false end
  return #(q.endNpcs or EMPTY) > 0 or #(q.endObjects or EMPTY) > 0
end

-- Is anything of this log entry left to do in `dungeon`? false when the quest has parts (DUNGEON_PARTS) and every
-- objective done in there is finished (A Moon-Kissed Blade with its lumber: nothing left in the Deadmines).
function DR.LeftHere(model, id, dungeon, entry)
  if not (dungeon and (ns.DUNGEON_PARTS or EMPTY)[id]) then return true end
  for _, o in ipairs(entry and entry.objectives or EMPTY) do
    if not o.finished and DR.ObjectiveHere(model, id, dungeon, o.text) then return true end
  end
  return false
end

-- Takes out of a dungeon's quests (DR.Chain's set and own) those of several places whose part in it is done (the log
-- says so: A Moon-Kissed Blade with its lumber, for the Deadmines). Returns set, own.
function DR.DropDoneParts(model, progress, dungeon, set, own)
  if not progress then return set, own end
  local keep = {}
  for _, id in ipairs(own) do
    local e = progress:Entry(id)
    if e and not e.complete and not DR.LeftHere(model, id, dungeon, e) then
      set[id] = nil
    else
      keep[#keep + 1] = id
    end
  end
  return set, keep
end

-- what to do inside, all from the quest log since the data places nothing in there. one entry per quest in `ids`
-- quests I should have picked up outside aren't listed, nothing to do about them in here
function DR.Inside(model, eval, progress, ids, hasItem, dungeon)
  local out = {}
  for _, id in ipairs(ids or EMPTY) do
    local q = model:Quest(id)
    local e = progress:Entry(id)
    if q and e and not e.complete and not DR.LeftHere(model, id, dungeon, e) then
      -- its part in this dungeon is done (the rest is elsewhere): nothing to list here
    elseif q and e then
      local it = { id = id, name = q.name or ("quest " .. id) }
      if e.complete then
        it.done = true
        local p = model:EndPoints(q)[1]
        if p then it.who, it.map = p.who, p.map end
        -- a quest without objectives that ends with someone in here (Deathstalkers in Shadowfang): find them
        if not p and e.noObjectives then
          local n = model:Npc((q.endNpcs or EMPTY)[1] or 0)
          it.find = n and n.name or nil
        end
      else
        it.objectives = {}
        for _, o in ipairs(e.objectives or EMPTY) do
          if o.text and o.text ~= "" and DR.ObjectiveHere(model, id, dungeon, o.text) then
            it.objectives[#it.objectives + 1] = { text = o.text, finished = o.finished == true }
          end
        end
        it.elsewhere = DR.PartsElsewhere(model, id, dungeon, e)
        it.inside = #model:EndPoints(q) == 0
      end
      out[#out + 1] = it
    elseif q and eval and eval.state[id] == "missing" and (eval.info[id] or EMPTY).reason == "no known quest giver position" then
      -- open in every other way, but no giver in the data: given in the dungeon (e.g. by what ends an earlier quest)
      out[#out + 1] = { id = id, name = q.name or ("quest " .. id), pickup = true }
    elseif q and eval and eval.state[id] == "available" and model:StarterItem(q) then
      local sid = model:StarterItem(q)
      local it = model:Item(sid)
      local st = { id = sid, name = it and it.name or ("item " .. sid), from = {} }
      local seen = {}
      local function add(name)
        if name and not seen[name] then
          seen[name] = true
          st.from[#st.from + 1] = name
        end
      end
      for _, n in ipairs(it and it.npcDrops or EMPTY) do
        local r = model:Npc(n)
        add(r and r.name)
        st.kind = st.kind or "npc"
      end
      for _, o in ipairs(it and it.objectDrops or EMPTY) do
        local r = model:Object(o)
        add(r and r.name)
        st.kind = st.kind or "object"
      end
      st.have = hasItem and hasItem(sid) or false
      out[#out + 1] = { id = id, name = q.name or ("quest " .. id), starter = st }
    end
  end
  return out
end

-- The quests a run of the dungeon routes: { [id] = true } and the dungeon's own open quest ids (sorted).
function DR.Chain(model, eval, ids)
  local set, own = {}, {}
  for _, id in ipairs(ids or EMPTY) do
    local probe = {}
    if model:Quest(id) and eval.state[id] ~= "completed" and reach(model, eval, id, probe, {}, 0) then
      for k in pairs(probe) do set[k] = true end
      if probe[id] then own[#own + 1] = id end
    end
  end
  table.sort(own)
  return set, own
end

-- gives the dungeons to offer first (lowest top, then most quests), then outleveled ones. no level range = never suggested
-- o.progress = the quest log, so a quest whose part in here is done doesn't count
function DR.Suggestions(model, eval, o)
  local level = o.level or 1
  local window = o.window or DR.WINDOW
  local out = {}
  for _, d in ipairs(o.dungeons or EMPTY) do
    local name, raid, ids = d[1], d[2], d[4]
    local lv = (o.levels or EMPTY)[name]
    local min, max = lv and lv[1], lv and lv[2]
    if not raid and lv and not (o.declined or EMPTY)[name]
      and level >= min and level >= max - window then
      local set, own = DR.DropDoneParts(model, o.progress, name, DR.Chain(model, eval, ids))
      if #own > 0 then
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        local e = { name = name, min = min, max = max, quests = own, chain = n,
                    offer = level <= max }
        local why = {}
        why[#why + 1] = string.format("%d %s left; dungeon level %d-%d", #own, #own == 1 and "quest" or "quests",
          min, max)
        if level > max then
          why[#why + 1] = string.format("you are past its range (level %d)", level)
        elseif level == max then
          why[#why + 1] = string.format("you are at its top level (%d)", max)
        else
          why[#why + 1] = string.format("%d %s until its top level (you are %d)", max - level,
            max - level == 1 and "level" or "levels", level)
        end
        if n > #own then why[#why + 1] = string.format("with the quests that lead to them: %d to do", n) end
        e.why = why
        out[#out + 1] = e
      end
    end
  end
  table.sort(out, function(a, b)
    if a.offer ~= b.offer then return a.offer end
    if a.max ~= b.max then return a.max < b.max end
    if #a.quests ~= #b.quests then return #a.quests > #b.quests end -- the same top level: more of your quests first
    return a.name < b.name
  end)
  return out
end

-- States of a quest this character can do, now or later (a level, a prerequisite still to do).
local FOR_YOU = { available = true, inprogress = true, ready = true, blocked_level = true, blocked_prereq = true }

-- the dungeon coming up next, more than `window` levels to go. several when they open at the same level
function DR.Next(model, eval, o)
  local level = o.level or 1
  local window = o.window or DR.WINDOW
  local all = {}
  for _, d in ipairs(o.dungeons or EMPTY) do
    local name, raid, ids = d[1], d[2], d[4]
    local lv = (o.levels or EMPTY)[name]
    if not raid and lv and not (o.declined or EMPTY)[name] and level < lv[2] - window then
      local n, open = 0, 0
      for _, id in ipairs(ids or EMPTY) do
        local st = eval.state[id]
        local noGiver = st == "missing" and (eval.info[id] or EMPTY).reason == "no known quest giver position"
        if model:Quest(id) and (FOR_YOU[st] or noGiver) then
          n = n + 1
          if st ~= "blocked_level" then open = open + 1 end
        end
      end
      if n > 0 then
        all[#all + 1] = { name = name, min = lv[1], max = lv[2], quests = n, open = open,
                          opensIn = math.max(0, lv[1] - level) }
      end
    end
  end
  table.sort(all, function(a, b)
    if a.min ~= b.min then return a.min < b.min end
    if a.max ~= b.max then return a.max < b.max end
    return a.name < b.name
  end)
  local out = {}
  for _, e in ipairs(all) do
    if e.min ~= all[1].min then break end
    out[#out + 1] = e
  end
  return out
end

-- The dungeon of that name in the list, or nil.
function DR.Find(dungeons, name)
  if not name then return nil end
  local lname = name:lower()
  for _, d in ipairs(dungeons or EMPTY) do
    if d[1]:lower() == lname then return d end
  end
  return nil
end
