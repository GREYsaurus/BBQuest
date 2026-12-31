-- BB Quest: small pure helpers (Lua 5.1, no WoW API)
-- SPDX-License-Identifier: GPL-3.0-only
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local U = {}
ns.BBQ.Util = U

U.EMPTY = setmetatable({}, { __newindex = function() error("BBQ.Util.EMPTY is read-only", 2) end })

-- Bit n (1-based) of a mask. Arithmetic, not the 32-bit `bit` library: Forever's race masks reach 2^33 (Skyborne).
function U.HasBit(mask, n)
  if type(mask) ~= "number" or type(n) ~= "number" or n < 1 then return false end
  return math.floor(mask / 2 ^ (n - 1)) % 2 == 1
end

-- A quest's level: its own level, else its required level (nil when neither is known).
function U.QuestLevel(q) return (q.level and q.level > 0) and q.level or q.reqLevel end

function U.Clamp(v, lo, hi)
  if v < lo then
    return lo
  elseif v > hi then
    return hi
  end
  return v
end

-- Rounded to `places` decimals: deterministic comparisons of scores (no float noise in tie-breaks).
function U.Round(v, places)
  local m = 10 ^ (places or 6)
  return math.floor(v * m + 0.5) / m
end

function U.SortedKeys(t, cmp)
  local out = {}
  for k in pairs(t or U.EMPTY) do out[#out + 1] = k end
  table.sort(out, cmp)
  return out
end

function U.Copy(t, seen)
  if type(t) ~= "table" then return t end
  seen = seen or {}
  if seen[t] then return seen[t] end
  local out = {}
  seen[t] = out
  for k, v in pairs(t) do out[U.Copy(k, seen)] = U.Copy(v, seen) end
  return out
end

-- Fills missing keys of `dst` from `src` (recursively for tables); never overwrites a value that exists.
function U.FillMissing(dst, src)
  for k, v in pairs(src or U.EMPTY) do
    if dst[k] == nil then
      dst[k] = U.Copy(v)
    elseif type(dst[k]) == "table" and type(v) == "table" then
      U.FillMissing(dst[k], v)
    end
  end
  return dst
end

function U.Set(list)
  local s = {}
  for _, v in ipairs(list or U.EMPTY) do s[v] = true end
  return s
end

-- obj:method(...) for a game object that may lack the method or fail (another addon's frame, an older client): the
-- first result, or nil.
function U.Call(obj, method, ...)
  if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
  local fn = obj[method]
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, obj, ...)
  if ok then return a end
end

-- "a, b and c"
function U.Join(list, last)
  local n = #list
  if n == 0 then
    return ""
  elseif n == 1 then
    return tostring(list[1])
  end
  return table.concat(list, ", ", 1, n - 1) .. " " .. (last or "and") .. " " .. tostring(list[n])
end
