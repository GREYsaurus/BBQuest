-- BB Quest: the quest state as one line of text, for problem reports
-- SPDX-License-Identifier: GPL-3.0-only
-- /bbq report ends with this line, so I can plan someone's route again offline (tools/dev/replay.py). only quest, map and
-- class numbers, never a name or realm
--   BBQ1|l34|r5|c1|fH|m1434,32.0,29.4|pleveling|slevel|a3|o011|kdungeon.raid|d<ids>|q<log>|i<ids>|z<ids>
--   l level, r race, c class, f faction, m where I stand, p preset, s scope, a the difficulty setting
--   o: flights, flight point reminders, hearthstone (1 on, 0 off). k: the quest kinds switched on
--   d completed, i ignored quests, z ignored zones: sorted ids in runs. a run is the gap from the end of the one before in
--     base 36, plus "-" and its length less one when it's longer than one quest ("1-8b" is 1 to 300)
--   q: "id[!]:have/need/f,...;" per quest. "!" ready to turn in, f 1 for a finished line, "-" for a count I didn't get
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local EMPTY = BBQ.Util.EMPTY

local S = {}
BBQ.Snapshot = S

S.VERSION = "BBQ1"

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  if n == 0 then return "0" end
  local out = ""
  while n > 0 do
    local d = n % 36
    out = DIGITS:sub(d + 1, d + 1) .. out
    n = (n - d) / 36
  end
  return out
end

-- Quest (or map) ids as text: a list or a set ({ [id] = true }).
function S.Ids(ids)
  local list, seen = {}, {}
  local function put(id)
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      list[#list + 1] = id
    end
  end
  if type(ids[1]) == "number" then
    for _, id in ipairs(ids) do put(id) end
  else
    for id, on in pairs(ids) do
      if on then put(id) end
    end
  end
  table.sort(list)
  local out, prev, i = {}, 0, 1
  while i <= #list do
    local j = i
    while list[j + 1] == list[j] + 1 do j = j + 1 end
    out[#out + 1] = b36(list[i] - prev) .. (j > i and ("-" .. b36(j - i)) or "")
    prev, i = list[j], j + 1
  end
  return table.concat(out, ".")
end

function S.ParseIds(s)
  local out, prev = {}, 0
  for tok in (s or ""):gmatch("[^%.]+") do
    local gap, len = tok:match("^(%w+)%-?(%w*)$")
    local start = gap and tonumber(gap, 36)
    if start then
      start = prev + start
      local last = start + (len ~= "" and tonumber(len, 36) or 0)
      for id = start, last do out[#out + 1] = id end
      prev = last
    end
  end
  return out
end

local function set(list)
  local out = {}
  for _, id in ipairs(list) do out[id] = true end
  return out
end

local function count(v) return v == nil and "-" or tostring(v) end

-- o = { level, race, class, faction, pos = { map, x, y }, preset, scope, ahead, flights, flightPoints, hearth,
--       include = { [kind] = bool }, done = { ids }, log = { { id, complete, objectives = { { have, need, finished } } } },
--       ignored = { [id] = true }, ignoredZones = { [map] = true } }
function S.Encode(o)
  local f = { S.VERSION }
  local function add(s) f[#f + 1] = s end
  add("l" .. tostring(o.level or 0))
  add("r" .. tostring(o.race or 0))
  add("c" .. tostring(o.class or 0))
  local letter = "-"
  if o.faction == "Alliance" then
    letter = "A"
  elseif o.faction == "Horde" then
    letter = "H"
  end
  add("f" .. letter)
  local p = o.pos
  add("m" .. (p and p.map and (tostring(p.map) .. (p.x and string.format(",%.1f,%.1f", p.x, p.y) or "")) or "-"))
  add("p" .. tostring(o.preset or "-"))
  add("s" .. tostring(o.scope or "-"))
  add("a" .. tostring(o.ahead or "-"))
  add("o" .. (o.flights == false and "0" or "1") .. (o.flightPoints == false and "0" or "1") .. (o.hearth == false and "0" or "1"))
  local kinds = {}
  for k, on in pairs(o.include or EMPTY) do
    if on then kinds[#kinds + 1] = k end
  end
  table.sort(kinds)
  add("k" .. table.concat(kinds, "."))
  add("d" .. S.Ids(o.done or EMPTY))
  local log = {}
  for _, e in ipairs(o.log or EMPTY) do
    local objs = {}
    for _, x in ipairs(e.objectives or EMPTY) do
      objs[#objs + 1] = count(x.have) .. "/" .. count(x.need) .. "/" .. (x.finished and "1" or "0")
    end
    log[#log + 1] = tostring(e.id) .. (e.complete and "!" or "") .. ":" .. table.concat(objs, ",")
  end
  table.sort(log)
  add("q" .. table.concat(log, ";"))
  add("i" .. S.Ids(o.ignored or EMPTY))
  add("z" .. S.Ids(o.ignoredZones or EMPTY))
  return table.concat(f, "|")
end

-- The state from a snapshot line, or from a pasted report that holds one; nil when there is none.
function S.Decode(text)
  local line = type(text) == "string" and text:match(S.VERSION .. "|[^%s]*")
  if not line then return nil end
  local o = { include = {}, done = {}, log = {}, ignored = {}, ignoredZones = {} }
  local first = true
  for field in (line .. "|"):gmatch("([^|]*)|") do
    if first then
      first = false
    else
      local k, v = field:sub(1, 1), field:sub(2)
      if k == "l" then
        o.level = tonumber(v)
      elseif k == "r" then
        o.race = tonumber(v)
      elseif k == "c" then
        o.class = tonumber(v)
      elseif k == "f" then
        if v == "A" then
          o.faction = "Alliance"
        elseif v == "H" then
          o.faction = "Horde"
        else
          o.faction = nil
        end
      elseif k == "m" then
        local map, x, y = v:match("^(%d+),?([%d%.]*),?([%d%.]*)$")
        if map then o.pos = { map = tonumber(map), x = tonumber(x), y = tonumber(y) } end
      elseif k == "p" then
        o.preset = v ~= "-" and v or nil
      elseif k == "s" then
        o.scope = v ~= "-" and v or nil
      elseif k == "a" then
        o.ahead = tonumber(v)
      elseif k == "o" then
        o.flights, o.flightPoints, o.hearth = v:sub(1, 1) ~= "0", v:sub(2, 2) ~= "0", v:sub(3, 3) ~= "0"
      elseif k == "k" then
        for kind in v:gmatch("[^%.]+") do o.include[kind] = true end
      elseif k == "d" then
        o.done = S.ParseIds(v)
      elseif k == "q" then
        for entry in v:gmatch("[^;]+") do
          local id, bang, objs = entry:match("^(%d+)(!?):(.*)$")
          if id then
            local e = { id = tonumber(id), complete = bang == "!", objectives = {} }
            for x in objs:gmatch("[^,]+") do
              local have, need, fin = x:match("^([^/]*)/([^/]*)/(%d)$")
              if have then e.objectives[#e.objectives + 1] = { have = tonumber(have), need = tonumber(need), finished = fin == "1" } end
            end
            o.log[#o.log + 1] = e
          end
        end
      elseif k == "i" then
        o.ignored = set(S.ParseIds(v))
      elseif k == "z" then
        o.ignoredZones = set(S.ParseIds(v))
      end
    end
  end
  return o
end
