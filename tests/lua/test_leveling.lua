-- needs: QuestieDB
-- the Leveling (beta) preset (Core/Leveling.lua) on real data, an Orc in Durotar and the Barrens: xp with the reduction for
-- low quests, pickups far below me skipped, more xp for the walk first. doesn't prove it's the fastest way to level
local BBQ = NS.BBQ
local LV = BBQ.Leveling
local data = LiveData()
LoadAddonFile("Data/Hidden.lua")
local hidden = {}
for _, id in ipairs(NS.HIDDEN_QUESTS.ids) do hidden[id] = true end
local model = BBQ.Model.New(data, { { "forever", BBQ.FOREVER_OVERRIDES } }, { hidden = hidden })
model.xp = LibQuestieDB.Support.Get("QuestXP").db

local ORC, WARRIOR = 2, 1

local function plan(o)
  local p = H.Progress(o.done or {})
  p:SetLog(o.log or {})
  local ctx = H.Ctx(model, p, { level = o.level, raceId = o.raceId or ORC, classId = o.classId or WARRIOR,
    faction = o.faction or "Horde", pos = o.pos,
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = o.scope, maxSteps = o.maxSteps or 30,
    preset = o.preset, logMax = 40 })
  return BBQ.Planner.Plan(model, ctx), ctx
end

local function pickups(route)
  local out = {}
  for _, s in ipairs(route.steps) do
    if s.kind == "pickup" then
      for _, id in ipairs(s.quests) do out[#out + 1] = id end
    end
  end
  return out
end

T("leveling: the game's experience reduction, and real rewards from the Forever XP table", function()
  H.eq(LV.Mult(0), 1, "your level")
  H.eq(LV.Mult(5), 1, "5 below: all of it")
  H.eq(LV.Mult(6), 0.8, "6 below")
  H.eq(LV.Mult(7), 0.6, "7 below")
  H.eq(LV.Mult(8), 0.4, "8 below")
  H.eq(LV.Mult(9), 0.2, "9 below")
  H.eq(LV.Mult(10), 0.1, "10 below")
  H.eq(LV.Mult(-3), 1, "above you: all of it")
  local base, ql = LV.Base(model, 790) -- Sarkoth: {level 3, 450} in the table
  H.ok(base and base > 0 and ql, "Sarkoth has a reward: " .. tostring(base))
  H.eq(LV.Reward(model, 790, ql), base, "at its level: all of it")
  H.eq(LV.Reward(model, 790, ql + 8), math.floor(base * 0.4), "8 levels above it: 40%")
  H.eq(LV.Reward(model, 999999, 10), nil, "not in the table: unknown")
  local r10, r30 = LV.Ref(model, 10), LV.Ref(model, 30)
  H.ok(r10 and r30 and r30 > r10, "a typical reward grows with the level: " .. tostring(r10) .. " / " .. tostring(r30))
  local v = LV.Value(model, 790, ql)
  H.ok(v and v > 0, "value at its level: " .. tostring(v))
end)

T("leveling: a level 12 Orc in Durotar skips its low quests; the balanced route takes them", function()
  local pos = { map = 1411, x = 52.0, y = 43.0 } -- Razor Hill
  local scope = { [1411] = true }
  local lv = plan({ level = 12, pos = pos, scope = scope, preset = "leveling" })
  local bal = plan({ level = 12, pos = pos, scope = scope, preset = "balanced" })
  local low = 0
  for _, id in ipairs(pickups(lv)) do
    local _, ql = LV.Base(model, id)
    ql = ql or model:Quest(id).level
    if ql and 12 - ql >= LV.LOW_DIFF and not LV.LeadsOn(model, id, 12) then
      low = low + 1
      H.ok(false, "low quest picked up: " .. model:Quest(id).name .. " (" .. ql .. ")")
    end
  end
  H.eq(low, 0, "no pickup 7+ levels below")
  local balLow = 0
  for _, id in ipairs(pickups(bal)) do
    local q = model:Quest(id)
    if q.level and q.level > 0 and 12 - q.level >= LV.LOW_DIFF then balLow = balLow + 1 end
  end
  H.ok(balLow > 0, "the balanced route does pick them up: " .. balLow)
  H.ok(#lv.steps > 0, "still a route: " .. H.Describe(model, lv))
  local skipped
  for id, note in pairs(lv.notes) do
    if note:find("leveling route", 1, true) then
      skipped = id
      break
    end
  end
  H.ok(skipped, "a skipped quest says why")
end)

T("leveling: Orcs in Durotar and the Barrens; more experience, and more per yard walked, than the balanced route", function()
  local function xpOf(route, level)
    local total, yards = 0, 0
    for _, s in ipairs(route.steps) do
      yards = yards + (s.yards or 0)
      if s.kind == "turnin" then
        for _, id in ipairs(s.quests) do total = total + (LV.Reward(model, id, level) or 0) end
      end
    end
    return total, yards
  end
  local CROSSROADS, RAZOR = { map = 1413, x = 51.5, y = 30.3 }, { map = 1411, x = 52.0, y = 43.0 }
  for _, sc in ipairs({ { 6, RAZOR, 1411 }, { 12, RAZOR, 1411 }, { 14, CROSSROADS, 1413 }, { 18, CROSSROADS, 1413 } }) do
    local level, pos, scope = sc[1], sc[2], { [sc[3]] = true }
    local a, ay = xpOf(plan({ level = level, pos = pos, scope = scope, preset = "leveling", maxSteps = 60 }), level)
    local b, by = xpOf(plan({ level = level, pos = pos, scope = scope, preset = "balanced", maxSteps = 60 }), level)
    H.note(string.format("level %d, %s, 60 steps: leveling %d xp over %d yards, balanced %d xp over %d yards", level,
      model:MapName(sc[3]), a, ay, b, by))
    H.ok(a > b, "more experience in turn-ins at level " .. level)
    H.ok(a / math.max(ay, 1) > b / math.max(by, 1), "more experience per yard at level " .. level)
  end
end)

T("leveling: low quests in the log with nothing done are suggested for abandoning; worked, kept or near ones are not", function()
  -- the leveling preset suggests abandoning low quests in the log that have not been worked on at all
  local near
  for id, x in pairs(model.xp) do
    if type(x) == "table" and x[1] == 17 and model:Quest(id) then
      near = id
      break
    end
  end
  H.ok(near, "a level 17 quest in the data")
  local p = H.Progress({})
  p:SetLog({
    { id = 790, title = "Sarkoth", objectives = { { text = "Sarkoth's Mangled Claw: 0/1", finished = false } } },
    { id = 5441, title = "Lazy Peons", objectives = { { text = "Peons Awoken: 2/5", finished = false } } },
    { id = 4402, title = "Galgar's Cactus Apple Surprise", objectives = { { text = "Cactus Apple: 0/10", finished = false, have = 0, need = 10 } } },
    { id = near, title = "near", objectives = { { text = "Thing: 0/8", finished = false } } },
  })
  local list = LV.AbandonList(model, p, 18)
  local ids = {}
  for _, e in ipairs(list) do ids[e.id] = e end
  H.ok(ids[790], "Sarkoth, level 3, nothing done: suggested")
  H.ok(ids[790] and ids[790].share == 0.1 and ids[790].name == model:Quest(790).name, "10% of its experience, by name")
  H.ok(ids[4402], "Cactus Apple Surprise, 0/10: suggested")
  H.no(ids[5441], "Lazy Peons, 2/5 done: worked on, not suggested")
  H.no(ids[near], "a level 17 quest: not suggested")
  local at9 = LV.AbandonList(model, p, 9)
  H.ok(#at9 == 1 and at9[1].id == 4402 and at9[1].share == 0.8, "grey: 6 levels below (80%) is suggested at level 9")
  H.eq(#LV.AbandonList(model, p, 8), 0, "at level 8 nothing is far enough below")
  H.no(LV.AbandonList(model, p, 18, { keep = { [790] = true } })[1].id == 790, "kept: not suggested")
  local runs = LV.AbandonList(model, p, 18, { skip = { [790] = true, [4402] = true } })
  H.eq(#runs, 0, "part of a run: not suggested")
  -- complete, or nothing to do but turn in: not suggested
  p:SetLog({ { id = 790, title = "Sarkoth", complete = true, objectives = { { text = "Sarkoth's Mangled Claw: 1/1", finished = true } } },
    { id = 4402, title = "x", noObjectives = true, complete = true, objectives = {} } })
  H.eq(#LV.AbandonList(model, p, 18), 0, "ready to turn in: not suggested")
end)

T("leveling: the quests auto accept took and the route then asked to abandon at 31 fall under the abandon rule (868, 6543)", function()
  -- a level 31 Orc Hunter on Leveling (beta) with auto accept: 868 was taken at a giver off the route and abandoned 8
  -- seconds later; 6543 was offered at a turn-in, taken, and abandoned 3 seconds later. Auto accept now checks the
  -- same rule (R.WouldAbandon, ui_smoke "auto accept, Leveling (beta)...")
  local dungeon = LV.DungeonSet()
  for _, id in ipairs({ 868, 6543 }) do
    local q = model:Quest(id)
    H.ok(LV.Drop(model, id, 31, dungeon), (q and q.name or "?") .. " (" .. id .. ", level " .. tostring(q and q.level) .. ") at 31: would be asked to abandon")
  end
end)

T("leveling: the route never picks up a quest it would then ask you to abandon (Boulderslide Ravine at 26)", function()
  -- a level 26 character in Stonetalon looped accepting and abandoning Boulderslide Ravine (6421, level 18).
  -- Its follow-up Earthen Arise (6481, level 20) is 6 below: the pickup rule (7 below) took it, the
  -- abandon rule (grey, 6 below) asked to drop it.
  local function untouched(id) return { id = id, title = "#" .. id, objectives = { { text = "x: 0/1", finished = false } } } end
  local p = H.Progress({})
  p:SetLog({ untouched(6421) })
  local dungeon = LV.DungeonSet()
  H.eq(#LV.AbandonList(model, p, 26, { dungeon = dungeon }), 1, "6421 at 26: suggested for abandoning")
  H.ok(LV.Skip(model, 6421, 26), "so the route does not pick it up")
  -- every quest of levels 8 to 22 in the log at 26 (and 3 to 14 at 18): each one suggested is one the route skips
  for _, at in ipairs({ { 26, 8, 22 }, { 18, 3, 14 } }) do
    local log = {}
    for _, id in ipairs(model:QuestIds()) do
      local q = model:Quest(id)
      if q and q.level and q.level >= at[2] and q.level <= at[3] then log[#log + 1] = untouched(id) end
    end
    p:SetLog(log)
    local bad = {}
    for _, e in ipairs(LV.AbandonList(model, p, at[1], { dungeon = dungeon })) do
      if not LV.Skip(model, e.id, at[1]) then bad[#bad + 1] = e.id end
    end
    H.eq(#bad, 0, string.format("at %d, suggested for abandoning but picked up: %s", at[1], table.concat(bad, ", ")))
  end
end)

T("leveling: a low quest that leads to a dungeon or class quest, or into a new zone, is never suggested for abandoning", function()
  -- a quest in a chain for a dungeon or class quest is left alone: it will be done eventually. Example from a level 19
  -- log: The Forgotten Pools (13) leads on to Leaders of the Fang (Wailing Caverns).
  LoadAddonFile("Data/Dungeons.lua")
  local dungeon = {}
  for _, d in ipairs(NS.DUNGEON_QUESTS) do
    for _, id in ipairs(d[4]) do dungeon[id] = true end
  end
  local function log(ids)
    local p = H.Progress({})
    local t = {}
    for _, id in ipairs(ids) do t[#t + 1] = { id = id, title = "x", objectives = { { text = "Thing: 0/5", finished = false } } } end
    p:SetLog(t)
    return p
  end
  local function has(list, id)
    for _, e in ipairs(list) do
      if e.id == id then return true end
    end
    return false
  end
  H.ok(LV.InSpecialChain(model, 870, dungeon), "The Forgotten Pools leads to Leaders of the Fang")
  H.no(has(LV.AbandonList(model, log({ 870 }), 30, { dungeon = dungeon }), 870), "The Forgotten Pools: kept even at 30")
  H.no(has(LV.AbandonList(model, log({ 1100 }), 45, { dungeon = dungeon }), 1100), "Lonebrow's Journal (to Razorfen Kraul): kept")
  H.no(has(LV.AbandonList(model, log({ 1665 }), 30, { dungeon = dungeon }), 1665), "Bartleby's Mug (warrior quests): kept")
  H.ok(has(LV.AbandonList(model, log({ 1492 }), 17, { dungeon = dungeon }), 1492), "Wharfmaster Dizzywig (11, no such chain) at 17: suggested")
  -- a chain that goes on to quests worth doing, however far down (higher level quests for when you come back to a
  -- zone): at 25, The Forgotten Pools (13) and the next four steps (16) are grey; the sixth step, Leaders of the
  -- Fang (22), is not
  H.ok(LV.LeadsOn(model, 870, 25, 0, LV.ABANDON_DIFF, LV.CHAIN_DEPTH), "The Forgotten Pools leads on to a level 22 quest, 5 steps down")
  H.no(has(LV.AbandonList(model, log({ 870 }), 25, {}), 870), "kept for its chain, even with no dungeon list")
  H.ok(has(LV.AbandonList(model, log({ 870 }), 30, {}), 870), "at 30 the whole chain is grey: suggested (no dungeon list given)")
  -- leads into a new zone: breadcrumb quests for moving to the next zone are kept too
  H.ok(LV.ZoneLead(model, 840), "Conscript of the Horde: Durotar to the Barrens")
  H.no(has(LV.AbandonList(model, log({ 840 }), 20, { dungeon = dungeon }), 840), "Conscript of the Horde: kept")
  H.ok(model:Quest(676).breadcrumbFor, "The Hammer May Fall: a breadcrumb in the data")
  H.no(has(LV.AbandonList(model, log({ 676 }), 45, { dungeon = dungeon }), 676), "The Hammer May Fall: kept")
  H.no(LV.ZoneLead(model, 1492), "Wharfmaster Dizzywig: given and turned in in the Barrens, no lead")
end)

T("leveling: a run (class quest, dungeon) still takes every quest of its chain", function()
  local p = H.Progress({})
  local ctx = H.Ctx(model, p, { level = 20, raceId = ORC, classId = WARRIOR, faction = "Horde", pos = { map = 1411, x = 52, y = 43 },
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, scope = { [1411] = true }, preset = "leveling", logMax = 40 })
  ctx.focus = { [790] = true } -- Sarkoth, level 3
  local r = BBQ.Planner.Plan(model, ctx)
  H.ok(H.StepIndex(r, "pickup", 790), "picked up in a run: " .. H.Describe(model, r))
end)

T("leveling: a pickup counts the walk its quest takes (Plainstrider Menace next door, Apothecary Zamah to Thunder Bluff)", function()
  local near, far = LV.Footprint(model, 844), LV.Footprint(model, 853)
  H.ok(near and near < 400, "Plainstrider Menace: a short walk from the Crossroads: " .. tostring(near))
  H.ok(far and far > 2000, "Apothecary Zamah: Crossroads to Thunder Bluff: " .. tostring(far))
  H.eq(LV.Efficiency(model, 844), LV.EFF_MAX, "a short quest counts for more")
  H.eq(LV.Efficiency(model, 853), LV.EFF_MIN, "a long walk counts for less")
  H.eq(LV.Efficiency(model, 999999), 1, "unknown: as it is")
  local S = BBQ.Score
  local w = S.Preset("leveling")
  H.ok(w.half and w.half > S.TRAVEL_HALF, "the leveling travel cost keeps growing with distance: half " .. tostring(w.half))
  H.ok(S.Travel(5000, w.half) - S.Travel(2000, w.half) > S.Travel(5000) - S.Travel(2000),
    "5,000 yards cost more over 2,000 than with the other presets")
end)

T("leveling: the same quest experience for fewer yards than the 0.9.12 weights (Durotar and the Barrens)", function()
  local S = BBQ.Score
  local new = S.PRESETS.leveling
  local old = {}
  for k, v in pairs(new) do old[k] = v end
  old.half, old.wT = nil, 3.5
  local CROSSROADS, RAZOR = { map = 1413, x = 51.5, y = 30.3 }, { map = 1411, x = 52.0, y = 43.0 }
  local function curve(level, pos, scope)
    local r = plan({ level = level, pos = pos, scope = scope, preset = "leveling", maxSteps = 60 })
    local c, x, y = {}, 0, 0
    for _, s in ipairs(r.steps) do
      y = y + (s.yards or 0)
      if s.kind == "turnin" then
        for _, id in ipairs(s.quests) do x = x + (LV.Reward(model, id, level) or 0) end
      end
      c[#c + 1] = { x, y }
    end
    return c
  end
  local function yardsTo(c, target)
    for _, v in ipairs(c) do
      if v[1] >= target then return v[2] end
    end
  end
  local sumNew, sumOld = 0, 0
  for _, sc in ipairs({ { 6, RAZOR, 1411 }, { 12, RAZOR, 1411 }, { 14, CROSSROADS, 1413 }, { 18, CROSSROADS, 1413 } }) do
    local a = curve(sc[1], sc[2], { [sc[3]] = true })
    local ref = LV.FOOT_REF
    S.PRESETS.leveling, LV.FOOT_REF = old, nil
    local b = curve(sc[1], sc[2], { [sc[3]] = true })
    S.PRESETS.leveling, LV.FOOT_REF = new, ref
    local target = 0.6 * math.min(a[#a][1], b[#b][1])
    local ya, yb = yardsTo(a, target), yardsTo(b, target)
    H.note(string.format("level %d, %s: %d xp in %d yards (0.9.12: %d)", sc[1], model:MapName(sc[3]), target, ya, yb))
    sumNew, sumOld = sumNew + ya, sumOld + yb
  end
  H.ok(sumNew < sumOld, string.format("fewer yards in all: %d against %d", sumNew, sumOld))
end)

T("leveling: a level 4 Human in the Northshire vineyard finishes the quests in the log before Goldshire's", function()
  -- the saved state of a new Human Hunter (0.9.15): Milly's Harvest worked where you stand, Garrick Padfoot's head
  -- taken, Echo Ridge not started; the route went to A Net Disaster by Goldshire first (over the ridge), then back
  local done = {}
  for _, id in ipairs({ 7, 18, 33, 783, 3903, 92479 }) do done[id] = true end
  local log = { H.Log(6, true, { { text = "Garrick Padfoot's Head: 1/1", finished = true, have = 1, need = 1 } }),
                H.Log(15, false, { { text = "Kobold Worker slain: 0/10", have = 0, need = 10 } }),
                H.Log(3904, false, { { text = "Milly's Harvest: 0/8", have = 0, need = 8 } }) }
  local r = plan({ level = 4, raceId = 1, classId = 3, faction = "Alliance", pos = { map = 1429, x = 56.6, y = 51.0 },
    scope = { [1429] = true }, preset = "leveling", done = done, log = log })
  H.eq(r.steps[1].key, "work:3904@1429", "Milly's Harvest first, right where you stand")
  local leave
  for i, s in ipairs(r.steps) do
    -- south of Northshire Valley
    if s.loc and s.loc.map == 1429 and s.loc.y > 52 then
      leave = i
      break
    end
  end
  H.ok(leave, "the route goes on to Goldshire")
  for _, key in ipairs({ "turnin:3904", "turnin:6", "turnin:15" }) do
    local at = H.StepIndex(r, key:match("^(%a+)"), tonumber(key:match("%d+$")))
    H.ok(at and at < leave, key .. " before leaving Northshire (step " .. tostring(at) .. ", leaving at " .. tostring(leave) .. ")")
  end
end)

T("Cyclonian (warrior): 8 of each charm for the Essence of the Exile, made at the cauldron in Alterac", function()
  -- the class quest run said nothing was placed, and the charm steps asked for one of each (Wowhead's quest 1714:
  -- 8 Burning, 8 Thundering and 8 Cresting Charms into the cauldron give the Essence)
  local done = { [1718] = true, [1719] = true, [1791] = true }
  local p = H.Progress(done)
  p:SetLog({ H.Log(1712, false, { { text = "Liferoot: 0/8", have = 0, need = 8 },
    { text = "Bloodscalp Tusk: 0/30", have = 0, need = 30 }, { text = "Essence of the Exile: 0/1", have = 0, need = 1 } }) })
  local held = { [4480] = 2 } -- two Thundering Charms in your bags
  local ctx = H.Ctx(model, p, { level = 34, raceId = 5, classId = 1, faction = "Horde", pos = { map = 1434, x = 32, y = 29 },
    transitions = NS.ZONE_TRANSITIONS, transports = data.travel.transports, logMax = 25,
    itemCount = function(item) return held[item] or 0 end, hasItem = function(item) return (held[item] or 0) > 0 end })
  ctx.actual = BBQ.Eligibility.New(ctx):Evaluate()
  ctx.focus = BBQ.ClassRun.Focus(model, ctx.actual, 1712)
  local r = BBQ.Planner.Plan(model, ctx)
  local counts, cauldron = {}, nil
  for _, s in ipairs(r.steps) do
    for _, t in ipairs(s.cluster and s.cluster.tasks or {}) do
      if t.obj and t.obj.source then counts[t.obj.name] = { t.have, t.need } end
      if t.obj and t.obj.combine then cauldron = t.spot end
    end
  end
  for _, name in ipairs({ "Thundering Charm", "Cresting Charm", "Burning Charm" }) do
    H.ok(counts[name], name .. " is a step: " .. H.Describe(model, r))
    H.eq(counts[name] and counts[name][2], 8, name .. ": 8 for the Essence")
  end
  H.eq(counts["Thundering Charm"][1], 2, "the two you hold count")
  -- all three held: the Essence is made at the cauldron (Alterac Mountains), not where you stand
  held = { [4479] = 8, [4480] = 8, [4481] = 8 }
  r = BBQ.Planner.Plan(model, ctx)
  for _, s in ipairs(r.steps) do
    for _, t in ipairs(s.cluster and s.cluster.tasks or {}) do
      if t.obj and t.obj.combine then cauldron = t.spot end
    end
  end
  H.ok(cauldron and cauldron.map == 1416, "made at the cauldron in Alterac Mountains: " .. H.Describe(model, r))
  H.ok(H.Describe(model, r):find("to the", 1, true), "says to bring them there")
end)
