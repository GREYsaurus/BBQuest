-- Quests that start from an item: the route sends the player where the item drops (naming the creatures to kill) or
-- lies (naming the object to pick it from), then says to use the item from the bags to start the quest.
local BBQ = NS.BBQ

-- Quest 10 starts from item 500, has a kill objective (npc 901) and is turned in at npc 101.
local function world(item)
  local d = H.Data()
  H.Npc(d, 101, "Turn-in Keeper", { [1] = { { 20, 20 } } })
  H.Npc(d, 901, "Kobold", { [1] = { { 40, 40 } } })
  H.Quest(d, 10, { name = "Strange Letter", level = 5, startItems = { 500 }, endNpcs = { 101 }, objectives = { c = { 901 } } })
  item(d)
  return d
end

local function plan(d, o)
  o = o or {}
  local m = H.Model(d)
  local p = H.Progress({})
  p:SetLog({})
  local route = H.Plan(m, p, { level = 5, pos = o.pos or { map = 1, x = 50, y = 50 }, hasItem = o.hasItem, scope = o.scope })
  return route, m
end

T("I1 an item dropped by creatures: go there, kill them, then use the item", function()
  local route, m = plan(world(function(d)
    H.Npc(d, 900, "Gnoll Scout", { [1] = { { 70, 70 }, { 72, 70 } } })
    H.Item(d, 500, "Torn Letter", { 900 })
  end))
  local i = H.StepIndex(route, "getitem", 10)
  H.eq(i, 1, "first step: " .. H.Describe(m, route))
  local s = route.steps[i]
  H.eq(s.loc.map, 1, "map")
  H.ok(math.abs(s.loc.x - 71) < 0.01 and math.abs(s.loc.y - 70) < 0.01, "at the drop spot")
  H.eq(BBQ.Planner.StepText(m, s), "Get Torn Letter to start Strange Letter: kill Gnoll Scout")
  local why = table.concat(s.why, " | ")
  H.ok(why:find("Torn Letter drops from Gnoll Scout; the drop chance is not in the data", 1, true), why)
  H.ok(why:find("then right-click Torn Letter in your bags to start Strange Letter", 1, true), why)
  H.ok(s.now, "doable now")
  H.no(H.StepIndex(route, "pickup", 10), "no separate pick-up step: getting the item starts the quest")
  H.ok(H.StepIndex(route, "work", 10), "its objectives follow")
  H.ok(H.StepIndex(route, "turnin", 10), "and its turn-in")
end)

T("I2 with the item in the bags: use it now (no trip)", function()
  local route, m = plan(world(function(d)
    H.Npc(d, 900, "Gnoll Scout", { [1] = { { 70, 70 } } })
    H.Item(d, 500, "Torn Letter", { 900 })
  end), { hasItem = function(id) return id == 500 end })
  H.eq(H.StepIndex(route, "getitem", 10), nil, "no trip to the droppers")
  local i = H.StepIndex(route, "pickup", 10)
  H.eq(i, 1, H.Describe(m, route))
  H.eq(BBQ.Planner.StepText(m, route.steps[i]), "Start Strange Letter: use Torn Letter from your bags")
end)

T("I3 an item lying in the world: pick it up from the object", function()
  local route, m = plan(world(function(d)
    H.Object(d, 700, "Waterlogged Satchel", { [1] = { { 60, 30 } } })
    H.Item(d, 500, "Torn Letter", {}, { 700 })
  end))
  local i = H.StepIndex(route, "getitem", 10)
  H.ok(i, H.Describe(m, route))
  local s = route.steps[i]
  H.eq(BBQ.Planner.StepText(m, s), "Get Torn Letter to start Strange Letter: pick it up from Waterlogged Satchel")
  H.ok(table.concat(s.why, " | "):find("Torn Letter is found in Waterlogged Satchel; click it to pick the item up", 1, true))
end)

T("I4 rare and elite droppers are marked; only those near the spot are named", function()
  local route, m = plan(world(function(d)
    H.Npc(d, 900, "Gnoll Scout", { [1] = { { 70, 70 } } })
    H.Npc(d, 902, "Gnoll Brute", { [1] = { { 71, 71 } } }, { rank = 1 })
    H.Npc(d, 903, "Old Fang", { [1] = { { 69, 70 } } }, { rank = 4 })
    H.Npc(d, 904, "Distant Gnoll", { [2] = { { 50, 50 } } })
    H.Item(d, 500, "Torn Letter", { 900, 902, 903, 904 })
  end))
  local s = route.steps[H.StepIndex(route, "getitem", 10)]
  -- O.Droppers keeps the ordinary mobs near the quest's level when there are any
  local text = BBQ.Planner.StepText(m, s)
  H.ok(text:find("Gnoll Scout", 1, true), text)
  H.no(text:find("Distant Gnoll", 1, true), "a dropper on another map is not named: " .. text)
  local src = BBQ.Objectives.ItemSource(m, 500, 5)
  src.droppers = { 900, 902, 903 }
  local names = BBQ.Objectives.SourceNames(m, src, { map = 1, x = 70, y = 70 })
  local d = { (function()
    local x = {}
    for _, n in ipairs(names.npcs) do x[#x + 1] = n.name end
    return table.concat(x, ",")
  end)() }
  H.eq(d[1], "Gnoll Scout,Gnoll Brute,Old Fang")
  local notes = BBQ.Planner.ItemNotes(m, { starter = 500, quests = { 10 }, source = names })
  H.ok(notes[1]:find("Gnoll Scout, Gnoll Brute (elite) or Old Fang (rare)", 1, true), notes[1])
end)

T("I5 a random world drop, an unknown source, or a source outside the zones: a note, no step", function()
  local route = plan(world(function(d)
    local ids = {}
    for k = 1, 25 do
      H.Npc(d, 1000 + k, "Mob " .. k, { [1] = { { 10 + k, 60 } } })
      ids[k] = 1000 + k
    end
    H.Item(d, 500, "Torn Letter", ids)
  end))
  H.eq(H.StepIndex(route, "getitem", 10), nil, "not routed")
  H.ok(route.notes[10]:find("random", 1, true), route.notes[10])

  route = plan(world(function(d) H.Item(d, 500, "Torn Letter", {}) end))
  H.eq(H.StepIndex(route, "getitem", 10), nil)
  H.ok(route.notes[10]:find("not in the data", 1, true), route.notes[10])

  route = plan(world(function(d)
    H.Npc(d, 900, "Gnoll Scout", { [2] = { { 70, 70 } } })
    H.Item(d, 500, "Torn Letter", { 900 })
  end), { scope = { [1] = true } })
  H.eq(H.StepIndex(route, "getitem", 10), nil)
  H.ok(route.notes[10]:find("outside the selected zones", 1, true), route.notes[10])
end)

T("I6 the shortened name list", function()
  H.eq(BBQ.Planner.ShortList({ "A", "B" }), "A or B")
  H.eq(BBQ.Planner.ShortList({ "A", "B", "C", "D" }), "A, B, C or D")
  H.eq(BBQ.Planner.ShortList({ "A", "B", "C", "D", "E" }), "A, B, C or 2 more")
end)

T("I7 equal costs: a get-item step sorts after pick-ups and before work", function()
  local mk = function(kind, key) return { kind = kind, key = key, cost = 1 } end
  local l = { mk("work", "a"), mk("getitem", "b"), mk("pickup", "c"), mk("turnin", "d") }
  table.sort(l, BBQ.Score.Before)
  H.eq(l[1].kind .. "," .. l[2].kind .. "," .. l[3].kind .. "," .. l[4].kind, "turnin,pickup,getitem,work")
end)

T("I8 an item sold by a vendor: buy it there", function()
  local route, m = plan(world(function(d)
    H.Npc(d, 950, "Trader Vel", { [1] = { { 30, 60 } } })
    H.Item(d, 500, "Torn Letter", {})
    d.items[500][5] = { 950 } -- vendors
  end))
  local i = H.StepIndex(route, "getitem", 10)
  H.ok(i, H.Describe(m, route))
  local s = route.steps[i]
  H.ok(math.abs(s.loc.x - 30) < 0.01 and math.abs(s.loc.y - 60) < 0.01, "at the vendor")
  H.eq(BBQ.Planner.StepText(m, s), "Get Torn Letter to start Strange Letter: buy it from Trader Vel")
  H.ok(table.concat(s.why, " | "):find("Torn Letter is sold by Trader Vel", 1, true), table.concat(s.why, " | "))
end)

T("I9 an item that comes out of another item: go where that one drops", function()
  local route, m = plan(world(function(d)
    H.Npc(d, 900, "Gnoll Scout", { [1] = { { 70, 70 } } })
    H.Item(d, 501, "Sealed Strongbox", { 900 })
    H.Item(d, 500, "Torn Letter", {})
    d.items[500][7] = { 501 } -- itemDrops: comes out of the strongbox
  end))
  local s = route.steps[H.StepIndex(route, "getitem", 10)]
  H.eq(BBQ.Planner.StepText(m, s), "Get Torn Letter to start Strange Letter: kill Gnoll Scout (it comes out of Sealed Strongbox)")
  H.ok(table.concat(s.why, " | "):find("comes out of Sealed Strongbox; open or use that from your bags first", 1, true))
end)

T("I10 an item that is a quest reward: a note naming the quest, no step", function()
  local route, m = plan(world(function(d)
    H.Quest(d, 20, { name = "The Earlier Errand", level = 5, startNpcs = { 101 }, endNpcs = { 101 } })
    H.Item(d, 500, "Torn Letter", {})
    d.items[500][6] = { 20 } -- questRewards
  end))
  H.no(H.StepIndex(route, "getitem", 10), "nowhere to go")
  H.ok((route.notes[10] or ""):find("reward of The Earlier Errand", 1, true), tostring(route.notes[10]))
end)

T("I11 a container that drops at random gives no place to go", function()
  local d = world(function(d)
    local many = {}
    for i = 1, BBQ.Objectives.WORLD_DROP + 1 do
      H.Npc(d, 2000 + i, "Mob " .. i, { [1] = { { 40, 40 } } })
      many[i] = 2000 + i
    end
    H.Item(d, 501, "Common Crate", many)
    H.Item(d, 500, "Torn Letter", {})
    d.items[500][7] = { 501 }
  end)
  local m = H.Model(d)
  local src = BBQ.Objectives.ItemSource(m, 500, 5, true)
  H.eq(#src.points, 0, "no spots from a random-drop container")
  H.eq(src.containers[1], 501, "the container is still named")
end)

T("I-buy a quest item only sold by vendors: the route goes to the nearest vendor and says buy it from whom", function()
  local d = H.Data()
  H.Npc(d, 101, "Apothecary", { [1] = { { 20, 20 } } })
  H.Npc(d, 102, "Near Herbalist", { [1] = { { 40, 40 } } })
  H.Npc(d, 103, "Far Herbalist", { [2] = { { 50, 50 } } })
  H.Item(d, 600, "Toxic Cap")
  d.items[600][BBQ.Schema.ITEM.vendors] = { 103, 102 }
  H.Quest(d, 20, { name = "Torment", level = 5, startNpcs = { 101 }, endNpcs = { 101 }, objectives = { i = { 600 } } })
  -- an item that drops somewhere keeps its droppers only (vendors are not added)
  H.Npc(d, 904, "Rat", { [1] = { { 60, 60 } } })
  H.Item(d, 601, "Rat Tail", { 904 })
  d.items[601][BBQ.Schema.ITEM.vendors] = { 102 }
  local m = H.Model(d)
  local src = BBQ.Objectives.ItemSource(m, 600, 5)
  H.ok(src.bought, "bought")
  H.eq(#src.vendors, 2)
  local tail = BBQ.Objectives.ItemSource(m, 601, 5)
  H.no(tail.bought, "a drop is not bought")
  H.eq(#tail.vendors, 0)
  local p = H.Progress({})
  p:SetLog({ H.Log(20, false, { { text = "Toxic Cap: 0/1", finished = false } }) })
  local route = H.Plan(m, p, { level = 5, pos = { map = 1, x = 22, y = 22 } })
  local i = H.StepIndex(route, "work", 20)
  H.ok(i, "a work step for it: " .. H.Describe(m, route))
  local s = route.steps[i]
  H.eq(s.loc.map, 1, "at the near vendor")
  H.eq(s.loc.x, 40)
  local t = BBQ.Planner.WorkTargets(s, m)
  H.eq(t[1].label, "buy Toxic Cap from Near Herbalist")
  H.deepEq(t[1].counts, { { 0, 1 } })
end)

T("I9 items a quest needs first (bought): the buy comes before the object they are used at, even when it is nearer", function()
  local d = H.Data()
  H.Npc(d, 101, "Turn-in Keeper", { [1] = { { 20, 20 } } })
  H.Npc(d, 950, "Herb Seller", { [1] = { { 90, 90 } } })
  H.Object(d, 760, "Incense Burner", { [1] = { { 52, 50 } } })
  H.Item(d, 510, "Bundle of Herbs")
  d.items[510][5] = { 950 }
  H.Item(d, 511, "Prepared Incense")
  H.Quest(d, 20, { name = "Traditions", level = 5, startNpcs = { 101 }, endNpcs = { 101 },
    objectives = { o = { 760 }, i = { 511 } }, reqSource = { 510 } })
  local function run(bags)
    local m = H.Model(d)
    local p = H.Progress({})
    p:SetLog({ H.Log(20, false, { { text = "Incense Burner used: 0/1", finished = false } }) })
    local route = H.Plan(m, p, { level = 5, pos = { map = 1, x = 50, y = 50 }, hasItem = function(id) return bags[id] == true end })
    local work = {}
    for _, s in ipairs(route.steps) do
      if s.kind == "work" then work[#work + 1] = BBQ.Planner.StepText(m, s) end
    end
    return work, m
  end
  local work = run({})
  H.eq(work[1], "Objectives for Traditions: buy Bundle of Herbs from Herb Seller")
  H.ok((work[2] or ""):find("use Prepared Incense at Incense Burner", 1, true), tostring(work[2]))
  work = run({ [510] = true })
  H.ok((work[1] or ""):find("use Prepared Incense at Incense Burner", 1, true), "bought: straight to the burner: " .. tostring(work[1]))
  work = run({ [511] = true })
  H.ok((work[1] or ""):find("use Prepared Incense at Incense Burner", 1, true), "made: straight to the burner: " .. tostring(work[1]))
  H.eq(#work, 1, "nothing else to do")
end)

T("I12 a rare quest-starting drop (Model.RARE_STARTERS, the Pendant of Myzrael) only when nothing else is left", function()
  BBQ.Model.RARE_STARTERS[500] = true
  local function rareWorld(other)
    return world(function(d)
      H.Npc(d, 900, "Gnoll Scout", { [1] = { { 52, 52 } } })
      H.Item(d, 500, "Rare Pendant", { 900 })
      if other then
        H.Npc(d, 102, "Farmer", { [1] = { { 80, 80 } } })
        H.Npc(d, 902, "Boar", { [1] = { { 85, 85 } } })
        H.KillQuest(d, 11, 102, 902, { name = "Boars", level = 5, reqLevel = 1 })
      end
    end)
  end
  local route, m = plan(rareWorld(true))
  local g, b = H.StepIndex(route, "getitem", 10), H.StepIndex(route, "turnin", 11)
  H.ok(b and (not g or g > b), "the boars first, though the drop is next to you: " .. H.Describe(m, route))
  route, m = plan(rareWorld(false))
  H.eq(H.StepIndex(route, "getitem", 10), 1, "nothing else: the drop (" .. H.Describe(m, route) .. ")")
  route, m = plan(rareWorld(true), { hasItem = function(id) return id == 500 end })
  H.ok(H.StepIndex(route, "pickup", 10), "in your bags: started as usual: " .. H.Describe(m, route))
  BBQ.Model.RARE_STARTERS[500] = nil
end)
