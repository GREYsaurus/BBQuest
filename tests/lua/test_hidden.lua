-- Quests the game does not offer (Questie's list): never routed, never counted, and what needs them closes too.
-- Regression: a level-10 undead in Undercity was sent to pick up "Your Reward has Arrived!" (60860), a promotion
-- quest QuestieDB lists at six capital innkeepers but the game does not offer on WoW Forever.
local BBQ = NS.BBQ
local S = BBQ.Schema

local function world()
  local d = H.Data()
  H.Npc(d, 101, "Innkeeper", { [1] = { { 50, 50 } } })
  H.Npc(d, 900, "Mob", { [1] = { { 55, 55 } } })
  H.Quest(d, 1, { name = "Promotion", level = 0, reqLevel = 0, startNpcs = { 101 }, endNpcs = { 101 } })
  H.KillQuest(d, 2, 101, 900, { level = 5, preAll = { 1 } })                        -- needs the hidden quest
  H.KillQuest(d, 3, 101, 900, { level = 5 })                                        -- ordinary
  local seasonalSort = next(S.SORT_SEASONAL)
  H.KillQuest(d, 4, 101, 900, { level = 5, sort = seasonalSort })                   -- a hidden world-event quest
  return d
end

local function run(model, o)
  o = o or {}
  local p = H.Progress(o.done or {})
  p:SetLog(o.log or {})
  local route, ctx = H.Plan(model, p, { level = 5, pos = { map = 1, x = 50, y = 50 }, include = o.include })
  return route, BBQ.Eligibility.New(ctx):Evaluate()
end

T("H1 a hidden quest is unavailable, says why, and is never a step", function()
  local m = H.Model(world(), {}, { hidden = { [1] = true, [4] = true }, hiddenSource = "test list" })
  local route, ev = run(m)
  H.eq(ev.state[1], "unavailable", "hidden quest")
  H.eq(BBQ.Eligibility.Explain(m, ev.state[1], ev.info[1]), "Not offered in this game (test list)")
  H.eq(ev.state[2], "unavailable", "its follow-up closes too")
  H.eq(ev.state[3], "available", "ordinary quest untouched")
  H.eq(H.StepIndex(route, "pickup", 1), nil, "never routed")
  H.ok(H.StepIndex(route, "pickup", 3), "the ordinary quest is")
  local t = BBQ.Summary.Count(m, ev, { 1, 2, 3 })
  H.eq(t.countable, 1, "hidden quests are not counted in zone totals")
end)

T("H2 world-event quests: only while their event runs, whatever the seasonal / event setting", function()
  local m = H.Model(world(), {}, { hidden = { [4] = true }, hiddenSource = "test list" })
  local on = { seasonal = true, event = true }
  local _, ev = run(m, { include = on })
  H.eq(ev.state[4], "unavailable", "on Questie's list and Questie not asked: its event is not running")
  H.eq(BBQ.Eligibility.Explain(m, ev.state[4], ev.info[4]), "Its world event is not running now (test list)")
  -- Questie's live answer wins over the list
  local function eval(state, include)
    local p = H.Progress({}); p:SetLog({})
    local _, ctx = H.Plan(m, p, { level = 5, pos = { map = 1, x = 50, y = 50 }, include = include })
    ctx.eventState = function(id) return state[id] end
    return BBQ.Eligibility.New(ctx):Evaluate()
  end
  H.eq(eval({ [4] = "active" }, on).state[4], "available", "event running: routable with events on")
  H.eq(eval({ [4] = "active" }).state[4], "excluded", "event running, events off: still off")
  H.eq(eval({ [3] = "inactive" }, on).state[3], "unavailable", "an event quest not on the list: closed while not running")
  H.eq(eval({}, on).state[3], "available", "an ordinary quest untouched")
  local p = H.Progress({}); p:SetLog({ H.Log(4, false) })
  local _, ctx = H.Plan(m, p, { level = 5, pos = { map = 1, x = 50, y = 50 }, include = on })
  ctx.eventState = function() return "inactive" end
  H.eq(BBQ.Eligibility.New(ctx):Evaluate().state[4], "inprogress", "a quest in the log is always routed")
end)

T("H3 completed or in the log beats the list", function()
  local m = H.Model(world(), {}, { hidden = { [1] = true } })
  local _, ev = run(m, { done = { [1] = true } })
  H.eq(ev.state[1], "completed", "done is done")
  H.eq(ev.state[2], "available", "and its follow-up opens")
  local _, ev2 = run(m, { log = { H.Log(1, true) } })
  H.eq(ev2.state[1], "ready", "a quest in the log is shown as such")
end)

T("H4 the shipped snapshot hides the promotion quests and keeps hide-on-map quests", function()
  LoadAddonFile("Data/Hidden.lua")
  local set = {}
  for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do set[id] = true end
  H.ok(set[60860] and set[60870], "Your Reward has Arrived! (60860 / 60870)")
  H.no(set[3861], "CLUCK! is HIDE_ON_MAP in Questie: a real quest, kept")
  H.ok(#NS.HIDDEN_QUESTS.ids > 1000, "snapshot size " .. #NS.HIDDEN_QUESTS.ids)
end)

T("H5 a running world event's quest goes first (events on), even when an ordinary quest is nearer", function()
  local d = H.Data()
  H.Npc(d, 101, "Farmer", { [1] = { { 51, 51 } } })
  H.Npc(d, 102, "Event Herald", { [1] = { { 80, 80 } } })
  H.Npc(d, 900, "Mob", { [1] = { { 52, 52 } } })
  H.Npc(d, 901, "Event Mob", { [1] = { { 82, 82 } } })
  H.KillQuest(d, 3, 101, 900, { name = "Ordinary", level = 5 })
  H.KillQuest(d, 4, 102, 901, { name = "Festival", level = 5, sort = next(S.SORT_SEASONAL) })
  local m = H.Model(d)
  local p = H.Progress({}); p:SetLog({})
  local route = H.Plan(m, p, { level = 5, pos = { map = 1, x = 50, y = 50 }, include = { seasonal = true, event = true } })
  H.eq(H.StepIndex(route, "pickup", 4), 1, "the festival first: " .. H.Describe(m, route))
  local why = table.concat(route.steps[1].why, " / ")
  H.ok(why:find("world event's quest", 1, true), why)
  local e, t = H.StepIndex(route, "turnin", 4), H.StepIndex(route, "pickup", 3)
  H.ok(e and t and e < t, "and finished before the ordinary one: " .. H.Describe(m, route))
  route = H.Plan(m, p, { level = 5, pos = { map = 1, x = 50, y = 50 } })
  H.no(H.StepIndex(route, "pickup", 4), "events off: not routed")
end)
