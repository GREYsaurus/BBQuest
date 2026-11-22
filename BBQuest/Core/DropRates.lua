-- BB Quest: item drop chances from the installed QuestieDB's drop tables
-- SPDX-License-Identifier: GPL-3.0-only
--
-- QuestieDB ships Questie's drop tables as support modules (not bundled with BB Quest, read at runtime like the quest
-- data): "QuestieClassicItemDrops" with `cmangosData` (cMaNGOS: items that drop only while on the quest) and
-- `wowheadData` (Wowhead's crowd-sourced rates), both as Lua source text `return { [item] = { [npc] = percent } }`,
-- and "QuestieItemDropCorrections" (Questie's manual corrections; -1 / -2 point to the Wowhead / cMaNGOS value).
-- The order is Questie's own: correction, then cMaNGOS, then Wowhead.
--
-- The tables are ~570 KB of text, so they are never loaded whole (that would stall a frame): each item's block is
-- found with a plain text search when a step first needs it and kept. Rates are classic data, as Questie shows them;
-- WoW Forever may differ.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

local DR = {}
DR.__index = DR
BBQ.DropRates = DR

DR.WOWHEAD, DR.PSERVER = -1, -2 -- Questie's correction references

-- support: LibQuestieDB.Support (or nil). Returns a lookup, or nil when QuestieDB has no drop tables.
function DR.FromSupport(support)
  local get = support and support.Get
  local drops = get and get("QuestieClassicItemDrops")
  if type(drops) ~= "table" then return nil end
  local corr = get("QuestieItemDropCorrections")
  return DR.New(drops.wowheadData, drops.cmangosData, type(corr) == "table" and corr.Era or nil)
end

-- wowhead, pserver: table source text (or nil); corrections: { [item] = { [npc] = percent or -1 / -2 } } (or nil).
function DR.New(wowhead, pserver, corrections)
  return setmetatable({ wowhead = type(wowhead) == "string" and wowhead or nil,
                        pserver = type(pserver) == "string" and pserver or nil,
                        corrections = corrections, cache = {} }, DR)
end

-- The block of one item in a table's text: { [npc] = percent } (empty when the item is not there).
local function block(text, itemId)
  local out = {}
  if not text then return out end
  local head = "[" .. itemId .. "] = {"
  local at = 1
  while true do
    local s, e = text:find(head, at, true)
    if not s then return out end
    -- an item key sits at the start of its line (an NPC key inside another item's block is followed by a number)
    local before = text:sub(math.max(1, s - 8), s - 1)
    if before:find("\n%s*$") or s == 1 then
      local close = text:find("}", e + 1, true)
      local body = text:sub(e + 1, (close or #text + 1) - 1)
      for npc, v in body:gmatch("%[(%d+)%]%s*=%s*(%-?[%d%.]+)") do out[tonumber(npc)] = tonumber(v) end
      return out
    end
    at = e + 1
  end
end

function DR:Item(itemId)
  local c = self.cache[itemId]
  if not c then
    c = { wowhead = block(self.wowhead, itemId), pserver = block(self.pserver, itemId),
          corr = self.corrections and self.corrections[itemId] or {} }
    self.cache[itemId] = c
  end
  return c
end

-- Drop chance in percent for an item from an NPC, and its source ("questie", "cmangos", "wowhead"); nil when unknown.
function DR:Rate(itemId, npcId)
  if not (itemId and npcId) then return nil end
  local c = self:Item(itemId)
  local v = c.corr[npcId]
  if v then
    if v >= 0 then return v, "questie" end
    if v == DR.WOWHEAD and c.wowhead[npcId] then return c.wowhead[npcId], "wowhead" end
    if v == DR.PSERVER and c.pserver[npcId] then return c.pserver[npcId], "cmangos" end
  end
  if c.pserver[npcId] then return c.pserver[npcId], "cmangos" end
  if c.wowhead[npcId] then return c.wowhead[npcId], "wowhead" end
  return nil
end

-- The chance range over several droppers: low, high (nil when none is known).
function DR:Range(itemId, npcIds)
  local lo, hi
  for _, n in ipairs(npcIds or {}) do
    local r = self:Rate(itemId, n)
    if r then lo = math.min(lo or r, r); hi = math.max(hi or r, r) end
  end
  return lo, hi
end

-- "35%", "0.5%", "20-45%" (nil without a value). Whole percents from 10 up, one decimal below.
function DR.Text(lo, hi)
  if not lo then return nil end
  local function f(v)
    if v >= 10 then return string.format("%d", math.floor(v + 0.5)) end
    local s = string.format("%.1f", v)
    return (s:gsub("%.0$", ""))
  end
  local a, b = f(lo), f(hi or lo)
  return (a == b and a or (a .. "-" .. b)) .. "%"
end
