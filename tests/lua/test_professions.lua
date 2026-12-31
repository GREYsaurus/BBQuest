-- Profession quests: a quest in your log is routed even when its kind is switched off, and profession quests are
-- offered only for professions the character has, at the rank they ask for. SYNTHETIC fixtures.
local BBQ = NS.BBQ

local function world()
  local d = H.Data()
  H.Npc(d, 10, "Miner", { [1] = { { 20, 20 } } })
  H.Npc(d, 20, "Rock Elemental", { [1] = { { 30, 30 } } })
  H.KillQuest(d, 1, 10, 20, { name = "Ore Trouble", level = 10, reqLevel = 5, reqSkill = { 186, 1 } })
  H.KillQuest(d, 2, 10, 20, { name = "Deep Veins", level = 10, reqLevel = 5, reqSkill = { 186, 200 } })
  H.KillQuest(d, 3, 10, 20, { name = "Fish Story", level = 10, reqLevel = 5, sort = -101 })
  H.KillQuest(d, 4, 10, 20, { name = "Plain Rocks", level = 10, reqLevel = 5 })
  return d
end

local function evaluate(skills, include)
  local m = H.Model(world())
  local ctx = H.Ctx(m, H.Progress({}), { level = 10, include = include or { profession = true } })
  ctx.skills = skills
  return m, BBQ.Eligibility.New(ctx):Evaluate()
end

T("PR1 a quest in your log is routed even when its kind is switched off", function()
  local m = H.Model(world())
  local p = H.Progress({})
  p:SetLog({ H.Log(1, false) })
  local route = H.Plan(m, p, { level = 10, include = { profession = false }, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } })
  H.ok(H.StepIndex(route, "work", 1), "its objective is routed (" .. H.Describe(m, route) .. ")")
  H.ok(H.StepIndex(route, "turnin", 1), "and its turn-in")
  H.no(H.StepIndex(route, "pickup", 2), "profession quests not in the log stay off")
end)

T("PR2 profession quests only for your professions, at their rank", function()
  local m, e = evaluate({ [186] = 75 })
  H.eq(e.state[1], "available", "Mining 1: you mine")
  H.eq(e.state[2], "excluded", "Mining 200: rank too low")
  H.ok(BBQ.Eligibility.Explain(m, "excluded", e.info[2]):find("Needs Mining 200 %(you have 75%)"), "says the rank")
  H.eq(e.state[3], "excluded", "fishing (by quest category): you do not fish")
  H.ok(BBQ.Eligibility.Explain(m, "excluded", e.info[3]):find("Fishing, which this character does not have"), "says which")
  H.eq(e.state[4], "available", "not a profession quest")
  _, e = evaluate({ [186] = 225, [356] = 1 })
  H.eq(e.state[2], "available", "Mining 225")
  H.eq(e.state[3], "available", "you fish")
  _, e = evaluate(nil)
  H.eq(e.state[2], "available", "professions unknown: not filtered")
  _, e = evaluate({ [186] = 225 }, { profession = false })
  H.eq(e.state[1], "excluded", "profession quests switched off: none")
  H.eq(e.info[1].reason, "kind", "because of the setting")
end)

T("PR-follow a follow-up the plan opens is filtered like the rest: profession rank and world events", function()
  local d = world()
  H.KillQuest(d, 5, 10, 20, { name = "Deeper Rocks", level = 10, reqLevel = 5, reqSkill = { 186, 200 }, preAll = { 4 } })
  H.KillQuest(d, 6, 10, 20, { name = "Festival Rocks", level = 10, reqLevel = 5, preAll = { 4 } })
  local m = H.Model(d)
  local function plan(skills, events)
    local ctx = H.Ctx(m, H.Progress({}), { level = 10, include = { profession = true }, pos = { map = 1, x = 21, y = 21 }, scope = { [1] = true } })
    ctx.skills, ctx.eventState = skills, events
    return BBQ.Planner.Plan(m, ctx)
  end
  local route = plan({ [186] = 75 }, function(id) return id == 6 and "inactive" or nil end)
  H.ok(H.StepIndex(route, "turnin", 4), "Plain Rocks is turned in in the plan (" .. H.Describe(m, route) .. ")")
  H.no(H.StepIndex(route, "pickup", 5), "Mining 75: the Mining-200 follow-up is not picked up")
  H.no(H.StepIndex(route, "pickup", 6), "its event is not running: not picked up")
  route = plan({ [186] = 225 }, function() return "active" end)
  H.ok(H.StepIndex(route, "pickup", 5) and H.StepIndex(route, "pickup", 6), "Mining 225 and the event running: both (" .. H.Describe(m, route) .. ")")
end)
