-- BB Quest: when to play a sound or flash the next-step frame
-- SPDX-License-Identifier: GPL-3.0-only
-- compares two reads of the quest log: what changed, did the route move on because its old step got done, is the zone
-- finished. UI/Cues.lua does the actual sound and flash
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

local Cues = {}
BBQ.Cues = Cues

-- Objectives finished and quests that became ready to turn in, from the previous log read to this one (lists of
-- ReadLog entries). Quests new to the log count for nothing (accepting one is not progress).
-- Returns { objectives = n, ready = { ids } }.
function Cues.Diff(prev, log)
  local out = { objectives = 0, ready = {} }
  if not prev then return out end
  local before = {}
  for _, e in ipairs(prev) do before[e.id] = e end
  for _, e in ipairs(log or {}) do
    local p = before[e.id]
    if p and not e.failed then
      if e.complete and not p.complete and not e.noObjectives then
        out.ready[#out.ready + 1] = e.id
      else
        for j, o in ipairs(e.objectives or {}) do
          local po = p.objectives and p.objectives[j]
          if o.finished and po and not po.finished then out.objectives = out.objectives + 1 end
        end
      end
    end
  end
  table.sort(out.ready)
  return out
end

-- The route moved on: its first step is new, and the old first step is not in the route any more (done, not just
-- put later). prevKeys: the previous route's step keys.
function Cues.StepDone(prevKeys, route)
  local old = prevKeys and prevKeys[1]
  local new = route and route.steps[1]
  if not old or not new or new.key == old then return false end
  for _, k in ipairs(route.keys or {}) do
    if k == old then return false end
  end
  return true
end

-- A zone is finished when nothing countable is open there (Summary.Count totals): quests switched off or ignored
-- don't keep it open; completion must be known; at least one quest done.
function Cues.ZoneComplete(t)
  return t ~= nil and t.done > 0 and t.open == 0 and t.unknown == 0
end
