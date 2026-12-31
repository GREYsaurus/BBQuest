-- A quest's own objectives: in one place they are one work step; far apart, each still gets a step. SYNTHETIC fixtures.
-- Regression for Rear Guard Patrol (356): Bleeding Horror was missing from the step with Wandering Spirit.
local BBQ = NS.BBQ

local function plan(horror, spirit, other)
  local d = H.Data()
  H.Npc(d, 10, "Executor", { [1] = { { 20, 20 } } })
  H.Npc(d, 100, "Bleeding Horror", { [1] = horror })
  H.Npc(d, 101, "Wandering Spirit", { [1] = spirit })
  H.Npc(d, 102, "Scarlet Friar", { [1] = other })
  H.Quest(d, 1, { name = "Rear Guard Patrol", level = 7, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { c = { 100, 101 } } })
  H.Quest(d, 2, { name = "At War", level = 7, startNpcs = { 10 }, endNpcs = { 10 }, objectives = { c = { 102 } } })
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false, { { text = "Bleeding Horror slain: 2/8" }, { text = "Wandering Spirit slain: 3/8" } }),
             H.Log(2, false, { { text = "Scarlet Friar slain: 0/5" } }) })
  return H.Plan(m, p, { pos = { map = 1, x = 60, y = 60 }, maxSteps = 20 }), m
end

local function targetsOf(m, r)
  local out = {}
  for i, s in ipairs(r.steps) do
    if s.kind == "work" then
      for _, e in ipairs(BBQ.Planner.WorkTargets(s)) do out[e.label] = i end
    end
  end
  return out
end

T("S1 a quest's objectives in one place, next to another quest's: one step with all of them", function()
  local r, m = plan({ { 76, 61 }, { 77, 62 } }, { { 76, 60 }, { 77, 60 } }, { { 78, 57 }, { 79, 57 } })
  local t = targetsOf(m, r)
  H.ok(t["kill Bleeding Horror"] and t["kill Bleeding Horror"] == t["kill Wandering Spirit"], H.Describe(m, r))
  H.eq(t["kill Scarlet Friar"], t["kill Wandering Spirit"], "the nearby quest joins")
end)

T("S2 a quest's objectives far apart: each still gets a step", function()
  local r, m = plan({ { 10, 90 }, { 11, 90 } }, { { 76, 60 }, { 77, 60 } }, { { 78, 57 }, { 79, 57 } })
  local t = targetsOf(m, r)
  H.ok(t["kill Bleeding Horror"], "Bleeding Horror has a step: " .. H.Describe(m, r))
  H.ok(t["kill Wandering Spirit"], "Wandering Spirit has a step")
end)
