-- Hearthstone in routing (Core/Planner.lua): used once per plan, only when the inn is nearer the step than walking.
-- SYNTHETIC fixtures.
local BBQ = NS.BBQ
local INN = { map = 1, x = 10, y = 10, name = "Fixture Inn" }

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Home Elder", { [1] = { { 12, 12 } } })
  H.Npc(d, 11, "Home Smith", { [1] = { { 14, 12 } } })
  H.Npc(d, 12, "Ridge Scout", { [2] = { { 90, 90 } } })
  H.Quest(d, 1, { name = "Back Home", level = 5, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 2, { name = "Smith's Errand", level = 5, startNpcs = { 11 }, endNpcs = { 11 } })
  return d
end

local function plan(o)
  local m = H.Model(o.data or world())
  local p = H.Progress({}); p:SetLog({})
  return H.Plan(m, p, { pos = o.pos, hearth = o.hearth }), m
end

local function label(step)
  for _, line in ipairs(step.why) do if line:find("yards,", 1, true) then return line end end
  return ""
end

T("H1 far from home with the stone ready: hearth to the inn", function()
  local r, m = plan({ pos = { map = 2, x = 95, y = 95 }, hearth = INN })
  local s = r.steps[1]
  H.ok(label(s):find("hearth to Fixture Inn", 1, true), H.Describe(m, r) .. " | " .. label(s))
  H.ok(s.yards < 1000, "cheaper than the walk: " .. s.yards)
  H.eq(s.travel[1], "Use your hearthstone (Fixture Inn).", "the step box says so, in its travel line")
  local NA = NS.BBQ.NextAction
  if NA and NS.UI then
    H.ok(NA.WhyText(s):find(NS.UI.W.Hex(NS.UI.W.THEME.gold) .. "Use your hearthstone", 1, true), "in yellow")
  end
end)

T("H1b travel tips read from the travel label", function()
  local P = NS.BBQ.Planner
  H.deepEq(P.TravelTips("hearth to Razor Hill, then fly Crossroads to Orgrimmar (flight counted as a quarter of walking, approx.)"),
    { "Use your hearthstone (Razor Hill).", "Fly from Crossroads to Orgrimmar." })
  H.deepEq(P.TravelTips("fly Crossroads to Orgrimmar (flight counted as a quarter of walking, approx.)"),
    { "Fly from Crossroads to Orgrimmar." })
  H.deepEq(P.TravelTips("walk, approx."), {}, "a walk: nothing")
  H.deepEq(P.TravelTips(nil), {})
end)

T("H2 one hearth per plan", function()
  local r = plan({ pos = { map = 2, x = 95, y = 95 }, hearth = INN })
  local n = 0
  for _, s in ipairs(r.steps) do if label(s):find("hearth to", 1, true) then n = n + 1 end end
  H.eq(n, 1, "hearthed once")
end)

T("H3 near the step, or no stone: walk", function()
  local r = plan({ pos = { map = 1, x = 15, y = 15 }, hearth = INN })
  for _, s in ipairs(r.steps) do H.no(label(s):find("hearth", 1, true), "near home: " .. label(s)) end
  local r2 = plan({ pos = { map = 2, x = 95, y = 95 } })
  for _, s in ipairs(r2.steps) do H.no(label(s):find("hearth", 1, true), "no stone ready: " .. label(s)) end
end)

T("H3b a step in another zone, walked to: the step box names the zone", function()
  local r, m = plan({ pos = { map = 2, x = 95, y = 95 } })
  local s = r.steps[1]
  H.eq(s.loc.map, 1, "the first step is on map 1: " .. H.Describe(m, r))
  H.deepEq(s.travel, { "Walk to " .. m:MapName(1) .. "." })
  local r2, m2 = plan({ pos = { map = 2, x = 95, y = 95 }, hearth = INN })
  H.deepEq(r2.steps[1].travel, { "Use your hearthstone (Fixture Inn)." }, "the inn is on map 1 too: no walk line")
  local same = plan({ pos = { map = 1, x = 15, y = 15 } })
  H.deepEq(same.steps[1].travel, {}, "same zone: nothing")
end)
