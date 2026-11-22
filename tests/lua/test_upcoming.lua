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
  return d
end

local function list(o)
  local m = H.Model(world())
  local ctx = H.Ctx(m, H.Progress({}), { level = 5, pos = o.pos })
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
  H.eq(#out, 1, "one shown"); H.eq(total, 3, "three found")
end)

T("U4 without a position every continent counts and no distance is invented", function()
  local out = list({})
  H.eq(#out, 4, "the other continent's giver counts too")
  for _, e in ipairs(out) do H.eq(e.yards, nil, "no distance") end
end)
