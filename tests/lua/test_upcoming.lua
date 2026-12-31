-- "Coming up": quests that open in the next levels (Core/Upcoming.lua). SYNTHETIC fixtures.
local BBQ = NS.BBQ

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Near Elder", { [1] = { { 20, 20 } } })
  H.Npc(d, 11, "Far Elder", { [2] = { { 80, 80 } } })
  H.Npc(d, 12, "Island Elder", { [3] = { { 50, 50 } } })
  H.Quest(d, 1, { name = "Now", level = 5, reqLevel = 4, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 2, { name = "Next Near", level = 7, reqLevel = 6, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 3, { name = "Next Far", level = 7, reqLevel = 6, startNpcs = { 11 }, endNpcs = { 11 } })
  H.Quest(d, 4, { name = "In Two", level = 8, reqLevel = 7, startNpcs = { 11 }, endNpcs = { 11 } })
  H.Quest(d, 5, { name = "Too Far Ahead", level = 10, reqLevel = 9, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 6, { name = "Other Continent", level = 7, reqLevel = 6, startNpcs = { 12 }, endNpcs = { 12 } })
  H.Quest(d, 7, { name = "Wrong Race", level = 7, reqLevel = 6, races = 1, startNpcs = { 10 }, endNpcs = { 10 } })
  -- open after a turn-in of quest 1 ("Now"), once it is in your log
  H.Quest(d, 8, { name = "Follow Up", level = 5, reqLevel = 4, preAll = { 1 }, startNpcs = { 11 }, endNpcs = { 11 } })
  H.Quest(d, 9, { name = "Follow Up Later", level = 7, reqLevel = 6, preAll = { 1 }, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 13, { name = "Needs Two", level = 5, reqLevel = 4, preAll = { 1, 2 }, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 14, { name = "Follow Up Far Ahead", level = 12, reqLevel = 10, preAll = { 1 }, startNpcs = { 10 }, endNpcs = { 10 } })
  H.Quest(d, 15, { name = "Either One", level = 5, reqLevel = 4, preAny = { 1, 3 }, startNpcs = { 10 }, endNpcs = { 10 } })
  return d
end

local function list(o)
  local m = H.Model(world())
  local p = H.Progress({})
  if o.log then p:SetLog(o.log) end
  local ctx = H.Ctx(m, p, { level = 5, pos = o.pos })
  local eval = BBQ.Eligibility.New(ctx):Evaluate()
  local out, total = BBQ.Upcoming.List(m, eval, { level = 5, pos = o.pos, travel = ctx.travel, max = o.max })
  return out, m, total
end

T("U1 the next two levels, sooner first, then nearer", function()
  local out, m = list({ pos = { map = 1, x = 25, y = 25 } })
  local names = {}
  for i, e in ipairs(out) do names[i] = e.name end
  H.eq(table.concat(names, ","), "Next Near,Next Far,In Two", "order")
  H.ok(out[1].yards and out[1].yards < out[2].yards, "travel estimates for the shown ones")
  H.ok(BBQ.Upcoming.Text(m, out[1]):find("Level 6: Next Near - Near Elder, Fixture Vale", 1, true), BBQ.Upcoming.Text(m, out[1]))
end)

T("U2 not listed: available now, too far ahead, other continent, not for this character", function()
  local out = list({ pos = { map = 1, x = 25, y = 25 } })
  for _, e in ipairs(out) do
    H.ok(e.name ~= "Now" and e.name ~= "Too Far Ahead" and e.name ~= "Other Continent" and e.name ~= "Wrong Race", e.name)
  end
end)

T("U3 a cap on the shown entries keeps the total", function()
  local out, _, total = list({ pos = { map = 1, x = 25, y = 25 }, max = 1 })
  H.eq(#out, 1, "one shown")
  H.eq(total, 3, "three found")
end)

T("U4 without a position every continent counts and no distance is invented", function()
  local out = list({})
  H.eq(#out, 4, "the other continent's giver counts too")
  for _, e in ipairs(out) do H.eq(e.yards, nil, "no distance") end
end)

T("U5 quests that open once you turn in one in your log come first, with what they wait for", function()
  local out, m = list({ pos = { map = 1, x = 25, y = 25 }, log = { H.Log(1, false, {}) } })
  local names, by = {}, {}
  for i, e in ipairs(out) do
    names[i] = e.name
    by[e.name] = e
  end
  -- after a turn-in first (nearer first: Either One and Follow Up Later at the Near Elder, Follow Up far), then by level
  H.eq(table.concat(names, ","), "Either One,Follow Up,Follow Up Later,Next Near,Next Far,In Two", "order")
  H.ok(BBQ.Upcoming.Text(m, by["Follow Up"]):find("After Now: Follow Up - Far Elder", 1, true), BBQ.Upcoming.Text(m, by["Follow Up"]))
  H.ok(BBQ.Upcoming.Text(m, by["Follow Up Later"]):find("After Now, level 6: Follow Up Later", 1, true), BBQ.Upcoming.Text(m, by["Follow Up Later"]))
  H.eq(by["Either One"].after[1], 1, "one of two alternatives in the log is enough")
  -- not: one that also needs a quest not in your log; one whose level is beyond the next levels
  H.eq(by["Needs Two"], nil, "needs a quest you are not on")
  H.eq(by["Follow Up Far Ahead"], nil, "too far ahead")
end)

T("U6 ready to turn in counts as in your log; without it, nothing waits", function()
  local out = list({ pos = { map = 1, x = 25, y = 25 }, log = { H.Log(1, true, {}) } })
  local found = false
  for _, e in ipairs(out) do
    if e.name == "Follow Up" then found = true end
  end
  H.ok(found, "ready quest's follow-up listed")
  out = list({ pos = { map = 1, x = 25, y = 25 } })
  for _, e in ipairs(out) do H.ok(not e.after, "nothing after a turn-in without the quest: " .. e.name) end
end)
