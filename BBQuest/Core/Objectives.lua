-- BB Quest: a quest's objectives as located work, and where to do them
-- Copyright (C) 2026 BB Quest contributors. Dropper filtering and spawn picking adapted from Questwarden's
-- Database/QuestDB.lua (QuestItemDroppers, GetObjectiveLocation) (C) 2026 GREYsaurus.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A quest is modelled per objective, not as one point: each objective has its targets (NPC / object ids) and every
-- known place they are. A quest whose objectives are in two zones gives two pieces of work.
-- Objective kinds: kill (NPC or kill credit), object (use / loot an object), item (dropped by NPCs or found in
-- objects), explore (an area trigger). Shared work between quests is detected from these ids (Cluster.lua).
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local O = {}
BBQ.Objectives = O

O.DROPPER_LEVEL_GAP = 3   -- Questwarden: elite/rare droppers or mobs far above the quest only count when nothing else drops it
O.SPOT_RADIUS = 120       -- yards: spawn points this close to the chosen one form the "spot" (its centre is the target)

-- The NPCs worth hunting for a quest item (Questwarden's rule): ordinary mobs near the quest's level when there are
-- any and the data places at least one of them, else every dropper. (Deviate Hides: the ordinary droppers are inside
-- Wailing Caverns, where the data has no spawns; the elite Deviates of the cave in front of it are where to go.)
local function placed(model, id)
  local n = model:Npc(id)
  return n ~= nil and n.spawns ~= nil and next(n.spawns) ~= nil
end
function O.Droppers(model, itemId, questLevel)
  local it = model:Item(itemId)
  local drops = it and it.npcDrops or EMPTY
  local fit = {}
  for _, id in ipairs(drops) do
    local n = model:Npc(id)
    if n and (n.rank or 0) == 0 and (not questLevel or questLevel <= 0 or (n.minLevel or 0) <= questLevel + O.DROPPER_LEVEL_GAP) then
      fit[#fit + 1] = id
    end
  end
  for _, id in ipairs(fit) do if placed(model, id) then return fit end end
  local all = {}
  for _, id in ipairs(drops) do all[#all + 1] = id end
  return all
end

-- Where an item comes from, as an objective: { kind = "item", id, name, targets, points, droppers = {npc ids},
-- objects = {object ids}, allDroppers = number of NPCs the data says drop it }. Used for quest items and for the
-- items that start a quest.
-- more = true (items that start a quest) also counts vendors (vendors = {npc ids}, their spots join `points`), items
-- it comes out of (containers = {item ids}; where those drop or lie joins droppers / objects / points, unless the
-- container is itself a random drop) and quests that give it (rewards = {quest ids}; no place to send you).
-- A quest item that nothing drops and no object gives is bought: its vendors are its places then (bought = true;
-- Unending Torment's Toxic Skullcap from Tawny Grisette and Essence of Agony from a poison vendor).
function O.ItemSource(model, itemId, questLevel, more)
  local it = model:Item(itemId)
  local e = { kind = "item", id = itemId, name = it and it.name, targets = {}, points = {},
              droppers = O.Droppers(model, itemId, questLevel), objects = {}, allDroppers = #(it and it.npcDrops or EMPTY),
              vendors = {}, containers = {}, rewards = {} }
  -- an NPC the data lists as both selling and dropping it sells it (Rhapsody Malt: Innkeeper Belm is in both lists;
  -- otherwise the step said "collect", not where to buy it)
  if it and it.vendors and #it.vendors > 0 and #e.droppers > 0 then
    local sells, keep = {}, {}
    for _, v in ipairs(it.vendors) do sells[v] = true end
    for _, n in ipairs(e.droppers) do if not sells[n] then keep[#keep + 1] = n end end
    if #keep < #e.droppers then
      e.droppers = keep
      local n = 0
      for _, d in ipairs(it.npcDrops or EMPTY) do if not sells[d] then n = n + 1 end end
      e.allDroppers = n
    end
  end
  for _, n in ipairs(e.droppers) do e.targets["npc:" .. n] = true; model:NpcPoints(n, e.points) end
  for _, o in ipairs(it and it.objectDrops or EMPTY) do
    e.objects[#e.objects + 1] = o
    e.targets["object:" .. o] = true
    model:ObjectPoints(o, e.points)
  end
  if not more and it and #e.droppers == 0 and #e.objects == 0 then
    for _, v in ipairs(it.vendors or EMPTY) do
      if model:Npc(v) then e.vendors[#e.vendors + 1] = v; e.targets["npc:" .. v] = true; model:NpcPoints(v, e.points) end
    end
    if #e.vendors > 0 then e.bought = true end
  end
  -- the reward of a small quest at an NPC the data lists as selling or dropping it (The Warsong Reports: Warsong
  -- Scout Update is the reward of the scout's own quest, for a Warsong Report; Warsong Supplies: Pixel "drops" the
  -- Warsong Saw Blades, the reward of her quest for a Deadly Blunderbuss): rewardQuest = that quest's id, the NPC is
  -- in vendors (named as "from"), and it is neither bought nor a drop
  if not more and it then
    local giver
    for _, rq in ipairs(it.questRewards or EMPTY) do
      local q = model:Quest(rq)
      for _, n in ipairs(q and q.endNpcs or EMPTY) do
        for _, list in ipairs({ e.vendors, e.droppers }) do
          for _, v in ipairs(list) do if v == n then e.rewardQuest, giver = rq, n end end
        end
      end
    end
    if e.rewardQuest then e.bought, e.vendors, e.droppers, e.allDroppers = nil, { giver }, {}, 0 end
  end
  if more and it then
    for _, v in ipairs(it.vendors or EMPTY) do
      if model:Npc(v) then e.vendors[#e.vendors + 1] = v; model:NpcPoints(v, e.points) end
    end
    for _, q in ipairs(it.questRewards or EMPTY) do e.rewards[#e.rewards + 1] = q end
    for _, c in ipairs(it.itemDrops or EMPTY) do
      local ci = model:Item(c)
      if ci then
        e.containers[#e.containers + 1] = c
        if #(ci.npcDrops or EMPTY) <= O.WORLD_DROP then
          for _, n in ipairs(O.Droppers(model, c, questLevel)) do
            e.droppers[#e.droppers + 1] = n; e.targets["npc:" .. n] = true; model:NpcPoints(n, e.points)
          end
        end
        for _, o in ipairs(ci.objectDrops or EMPTY) do
          e.objects[#e.objects + 1] = o; e.targets["object:" .. o] = true; model:ObjectPoints(o, e.points)
        end
      end
    end
  end
  return e
end

-- The items the quest that objective `o` is the reward of asks you to hand in (ids), or EMPTY.
function O.HandIns(model, o)
  local rq = o and o.rewardQuest and model:Quest(o.rewardQuest)
  return rq and rq.objectives and rq.objectives.i or EMPTY
end

-- Can the data send you somewhere for an item? Creatures that drop it (not a random drop), objects, vendors, or an
-- item it comes out of.
function O.Placeable(model, itemId)
  local it = model:Item(itemId)
  if not it then return false end
  local n = #(it.npcDrops or EMPTY)
  return (n > 0 and n <= O.WORLD_DROP) or #(it.objectDrops or EMPTY) > 0 or #(it.vendors or EMPTY) > 0
    or #(it.itemDrops or EMPTY) > 0
end

-- Does what objective `o` needs come out of item `bagId` (opened from your bags)? Its own item, or what the quest it
-- is the reward of asks for (The Warsong Reports: the Warsong Report out of the Bundle of Reports).
function O.ComesOutOf(model, o, bagId)
  if not (o and bagId) then return false end
  local ids = { o.kind == "item" and o.id or nil }
  local rq = o.rewardQuest and model:Quest(o.rewardQuest)
  for _, id in ipairs(rq and rq.objectives and rq.objectives.i or EMPTY) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do
    for _, c in ipairs((model:Item(id) or EMPTY).itemDrops or EMPTY) do if c == bagId then return true end end
  end
  return false
end

-- An item that hardly ever drops: its creatures drop it from O.RARE_DROP percent of kills or fewer (the middle one of
-- their chances: a single creature with a few odd kills in the data does not count). Chapter I's pages, about 1% from
-- 72 creatures all over Stranglethorn Vale. Returns that chance, or nil (also when the chance is not known, or the
-- item can be had another way).
O.RARE_DROP = 3
function O.RareDrop(model, o)
  local rates = model.dropRates
  if not rates or not o or o.kind ~= "item" or #(o.droppers or EMPTY) == 0 or #(o.objects or EMPTY) > 0
    or #(o.vendors or EMPTY) > 0 or #(o.containers or EMPTY) > 0 then return nil end
  local cache = model.index.rareDrop
  if not cache then cache = {}; model.index.rareDrop = cache end
  local key = tostring(o.quest) .. ":" .. tostring(o.idx) .. ":" .. tostring(o.id)
  local v = cache[key]
  if v == nil then
    local l = {}
    for _, n in ipairs(o.droppers) do l[#l + 1] = rates:Rate(o.id, n) end
    table.sort(l)
    v = l[math.ceil(#l / 2)] or false
    if v and v > O.RARE_DROP then v = false end
    cache[key] = v
  end
  return v or nil
end

-- The drop chance of an item objective as text ("35%", "44-63%"), over the creatures that drop it near `spot` (all of
-- them when none is near or there is no spot); nil when QuestieDB's drop tables do not know it.
O.DROP_NEAR = 300 -- yards
function O.DropText(model, o, spot)
  local rates = model.dropRates
  if not rates or not o or o.kind ~= "item" or not o.droppers or #o.droppers == 0 then return nil end
  local near = {}
  if spot then
    for _, n in ipairs(o.droppers) do
      for _, p in ipairs(model:NpcPoints(n)) do
        if p.map == spot.map then
          local d = BBQ.Geo.Straight(model, spot, p)
          if d and d <= O.DROP_NEAR then near[#near + 1] = n break end
        end
      end
    end
  end
  return BBQ.DropRates.Text(rates:Range(o.id, #near > 0 and near or o.droppers))
end

-- True when the only thing known about where an item comes from is that many creatures drop it.
function O.RandomDrop(src)
  return src.allDroppers > O.WORLD_DROP and #(src.vendors or EMPTY) == 0 and #(src.containers or EMPTY) == 0
end

O.WORLD_DROP = 20   -- an item that more NPCs than this drop is a random drop: no place to send the player
O.NAMES_NEAR = 400  -- yards: the creatures / objects named for a spot are those with a spawn this close to it

-- The names of an item source's creatures and objects at a spot (those with a spawn within NAMES_NEAR of it; all of
-- them when the spot is unknown or none is that close): { npcs = { {name, rank} }, objects = { name } }, unique names.
function O.SourceNames(model, src, spot)
  local function near(points)
    if not spot then return true end
    for _, p in ipairs(points) do
      if p.map == spot.map then
        local d = BBQ.Geo.Straight(model, spot, p)
        if d and d <= O.NAMES_NEAR then return true end
      end
    end
    return false
  end
  local function collect(ids, rec, pts, all)
    local out, seen = {}, {}
    for _, id in ipairs(ids) do
      local r = rec(id)
      if r and r.name and not seen[r.name] and (all or near(pts(id))) then
        seen[r.name] = true
        out[#out + 1] = { name = r.name, rank = r.rank, id = id }
      end
    end
    return out
  end
  local npc = function(id) return model:Npc(id) end
  local obj = function(id) return model:Object(id) end
  local npcPts = function(id) return model:NpcPoints(id) end
  local objPts = function(id) return model:ObjectPoints(id) end
  local npcs, objects = collect(src.droppers, npc, npcPts), collect(src.objects, obj, objPts)
  local vendors = collect(src.vendors or EMPTY, npc, npcPts)
  if #npcs == 0 and #objects == 0 and #vendors == 0 then
    npcs, objects = collect(src.droppers, npc, npcPts, true), collect(src.objects, obj, objPts, true)
    vendors = collect(src.vendors or EMPTY, npc, npcPts, true)
  end
  local function plain(list) local out = {} for _, o in ipairs(list) do out[#out + 1] = o.name end return out end
  local containers = collect(src.containers or EMPTY, function(id) return model:Item(id) end, nil, true)
  return { npcs = npcs, objects = plain(objects), vendors = plain(vendors), containers = plain(containers) }
end

-- The verb the quest's own text uses for a creature objective that is no kill: "Speak with Valennia Stormfist",
-- "Inspect the riding raptors", "Heal 5 Injured Deathguard", "Free Gol'dir" (from a check of every quest's verbs).
-- Only when the text puts one of these verbs right before the creature's name (one of its words of 4 letters or more,
-- plural or not, within the next few words, before any kill word or the end of the clause). The words shown, or nil.
O.TEXT_VERBS = {
  { "speak with", "talk to" }, { "speak to", "talk to" }, { "talk to", "talk to" }, { "talk with", "talk to" },
  { "report to", "talk to" }, { "listen to", "listen to" }, { "inspect", "inspect" }, { "heal", "heal" },
  { "free", "free" }, { "rescue", "rescue" }, { "resurrect", "resurrect" }, { "revive", "revive" },
  { "find", "find" }, { "locate", "find" }, { "search for", "find" }, { "capture", "capture" }, { "subdue", "subdue" },
  { "comfort", "comfort" }, { "calm", "calm" }, { "feed", "feed" }, { "bless", "bless" },
  { "wake", "wake" }, { "awaken", "awaken" }, { "check on", "check on" }, { "visit", "visit" }, { "meet", "meet" },
  { "help", "help" }, { "protect", "protect" }, { "question", "question" }, { "interrogate", "question" },
  { "apply", "use it on" },
}
local KILL_WORDS = { kill = true, slay = true, destroy = true, defeat = true, slaughter = true, eliminate = true,
  dispatch = true, execute = true, hunt = true, murder = true, assassinate = true, vanquish = true, cull = true }
local STOP_WORDS = { ["and"] = true, ["then"] = true, ["or"] = true }
-- "kill", "killing", "killed", "defeating", "slain" ...
local function killWord(w)
  return KILL_WORDS[w] or KILL_WORDS[(w:gsub("ing$", ""))] or KILL_WORDS[(w:gsub("ed$", ""))]
    or KILL_WORDS[(w:gsub("d$", ""))] or w == "slain"
end
-- friendly: the creature's "A", "H" or "AH" (nil: hostile to both). Verbs only for a creature friendly to someone: "find" / "help" before a hostile one is a fight ("Find Lord Incendius
-- ... and destroy him!")
local FRIENDLY_ONLY = { find = true, help = true, meet = true, visit = true, protect = true, question = true }
O.TEXT_VERB_WINDOW = 4 -- words after the verb the name may start in
-- a word without its plural ending: "rams" "ram", "horses" "horse", "skyhoppers" "skyhopper", "flies" "fly"
local function stem(w)
  if w:find("ies$") then return (w:gsub("ies$", "y")) end
  return (w:gsub("s$", ""))
end
local NAME_SKIP = { the = true, ["and"] = true, ["of"] = true, von = true }
function O.TextVerb(q, name, friendly)
  local text = type(q.text) == "string" and q.text:lower() or nil
  if not (text and type(name) == "string") then return nil end
  -- helper markers are no creatures ("Silithus Dust Turnin Quest Doodad", "PvP Tower Credit Marker")
  if name:find("Doodad", 1, true) or name:find("Credit", 1, true) or name:find("Trigger", 1, true)
    or name:find("DNT", 1, true) then return nil end
  -- a quest that speaks of killing: a fight, whatever else its text says, unless the creature is friendly to both
  -- factions ("Find the Frostwolf Explosives Expert and kill him" is the other faction's; the Noxxious Scions are
  -- "defeated")
  if friendly ~= "AH" then
    for w in text:gmatch("%a+") do if killWord(w) then return nil end end
  end
  local want = {}
  for w in name:lower():gmatch("[%a']+") do if #w >= 3 and not NAME_SKIP[w] then want[stem(w)] = true end end
  if not next(want) then return nil end
  local words = {}
  for w, sep in text:gmatch("([%a'%-]+)([^%a'%-]*)") do words[#words + 1] = { w = w, stop = sep:find("[%.,;:!?]") ~= nil } end
  local best, bestAt
  for _, v in ipairs(O.TEXT_VERBS) do
    if friendly or not FRIENDLY_ONLY[v[2]] then
      local vw = {}
      for w in v[1]:gmatch("%a+") do vw[#vw + 1] = w end
      for i = 1, #words - #vw do
        local ok = true
        for j = 1, #vw do if words[i + j - 1].w ~= vw[j] then ok = false break end end
        if ok and not words[i + #vw - 1].stop then
          for k = i + #vw, math.min(#words, i + #vw + O.TEXT_VERB_WINDOW) do
            local w = words[k].w
            if killWord(w) then break end
            -- the word itself, or the end of a longer name word ("striders": Galestrider)
            local sw, hit = stem(w), false
            if want[sw] then hit = true elseif #sw >= 5 then
              for nw in pairs(want) do if #nw > #sw and nw:sub(-#sw) == sw then hit = true break end end
            end
            if hit then
              if not bestAt or i < bestAt then best, bestAt = v[2], i end
              break
            end
            if words[k].stop or (STOP_WORDS[w] and k > i + #vw) then break end
          end
        end
      end
    end
  end
  return best
end

-- List of objectives: { idx, kind, id, name, targets = { "npc:3098", ... } (set), points = { {map,x,y,src} },
-- droppers = {npc ids} (item), objects = {object ids} (item from objects) }.
function O.For(model, q)
  local out = {}
  local obj = q.objectives or EMPTY
  local function add(o) o.idx = #out + 1; o.quest = q.id; out[#out + 1] = o end
  -- Items the quest needs you to get first that are not objectives (QuestieDB's requiredSourceItems; Traditions of
  -- the Bluff: four bought in Thunder Bluff and combined into Prepared Incense). Each with a known place is an
  -- objective of its own (source = true); the log has no line for it. Not one the giver hands you (no place in the
  -- data), the quest's own item, or an item objective.
  local own, sources = {}, {}
  if q.sourceItem then own[q.sourceItem] = true end
  for _, id in ipairs(obj.i or EMPTY) do own[id] = true end
  for _, id in ipairs(q.reqSource or EMPTY) do
    if not own[id] then
      own[id] = true
      local e = O.ItemSource(model, id, q.level)
      if #e.points > 0 then
        e.source, e.need = true, BBQ.Model.SOURCE_COUNTS[id] -- need: how many (Model.SOURCE_COUNTS), else one
        sources[#sources + 1] = e
      end
    end
  end
  -- The item used on a friendly creature of the quest (Kyle's Gone Missing!: feed Kyle the Tender Strider Meat; the
  -- paladins' Tome of Divinity: the Symbol of Life on Narm Faulk): the item the giver hands you, else the one item
  -- to get first. "Friendly" is the data's: not hostile to either faction, so neutral beasts count (Taming the Beast:
  -- the rod on an Adult Plainstrider). Still killed: a hostile creature (Proving Allegiance: the candle summons
  -- Lillith Nefara), an elite (Dawn's Gambit: Vectus) and a summoned one (The Binding: the runes summon the
  -- Voidwalker you then fight).
  local given = q.sourceItem and model:Item(q.sourceItem)
  local onId, on = given and q.sourceItem, given
  if not on and #sources == 1 then onId, on = sources[1].id, model:Item(sources[1].id) end
  for _, id in ipairs(obj.c or EMPTY) do
    local n = model:Npc(id)
    -- verb: "talk" for creatures the data marks as ones to talk to (the kind stays "kill": same NPC, same place);
    -- "use" for a friendly creature with an item to use on it (useItem, useName)
    local verb = (obj.cv or EMPTY)[id]
    local e = { kind = "kill", verb = verb, id = id, name = n and n.name, targets = { ["npc:" .. id] = true },
                points = model:NpcPoints(id) }
    -- a hidden kill-credit marker ("Credit", "[DNT] Kill Credit: Place Explosives") where the quest's item is used:
    -- not a creature to kill (Valuable Vantages: place the Apothecary Vials on three peaks)
    if not verb and given and given.name and n and n.name and (n.name == "Credit" or n.name:find("Kill Credit", 1, true)) then
      e.verb, e.useItem, e.useName, e.marker = "use", q.sourceItem, given.name, true
    elseif not verb and on and on.name and n and type(n.friendly) == "string" and n.friendly ~= "" and (n.rank or 0) == 0
        and not (n.name or ""):find("^Summoned ") then
      e.verb, e.useItem, e.useName = "use", onId, on.name
    end
    -- a creature objective that is no fight, worded by hand (Model.CREATURE_VERBS: Among the Faithful's Wardrobe)
    local word = not e.verb and BBQ.Model.CREATURE_VERBS[id]
    if word then e.verb, e.verbText = "custom", word end
    -- the quest's own giver as its creature objective: not killed but kept safe, waited for, duelled or watched
    -- (Gerenzo's Orders: "Keep Piznik safe while he mines the mysterious ore"); the step reads the log's own line
    if not e.verb then
      for _, s in ipairs(q.startNpcs or EMPTY) do if s == id then e.verb = "giver" break end end
    end
    -- what the quest's text says to do with it, when that is no kill (O.TextVerb)
    if not e.verb then
      local tv = O.TextVerb(q, e.name, n and n.friendly ~= "" and n.friendly or nil)
      if tv then e.verb, e.verbText = "custom", tv end
    end
    e.lineName = BBQ.Model.OBJECTIVE_LINES[id]
    add(e)
  end
  -- kill credit from friendly creatures for the item the giver hands you: one objective, the item used on any of them,
  -- counted by the log's own line (Discipline: the Executor's Motivator on five of 23 Deathguards, "Deathguards
  -- motivated: 0/5"; the step said "Kill" for each Deathguard otherwise). A hostile or elite one: killed.
  local useOn = given and given.name and #(obj.k or EMPTY) > 1
  for _, id in ipairs(useOn and obj.k or EMPTY) do
    local n = model:Npc(id)
    if not (n and type(n.friendly) == "string" and n.friendly ~= "" and (n.rank or 0) == 0) then useOn = false break end
  end
  if useOn then
    local targets, points = {}, {}
    for _, id in ipairs(obj.k) do
      targets["npc:" .. id] = true
      for _, pt in ipairs(model:NpcPoints(id) or EMPTY) do points[#points + 1] = pt end
    end
    add({ kind = "kill", id = obj.k[1], credit = true, targets = targets, points = points, verb = "use",
          useItem = q.sourceItem, useName = given.name, marker = true })
  end
  for _, id in ipairs(not useOn and obj.k or EMPTY) do
    local n = model:Npc(id)
    local word = BBQ.Model.CREATURE_VERBS[id]
      or O.TextVerb(q, n and n.name, n and n.friendly ~= "" and n.friendly or nil) -- The Wounds of Betrayal's druids
    add({ kind = "kill", id = id, credit = true, name = n and n.name, targets = { ["npc:" .. id] = true }, points = model:NpcPoints(id),
          verb = word and "custom" or nil, verbText = word or nil })
  end
  -- an object objective of a quest that gives you an item: the item is used at the object (useItem, useName; Unending
  -- Torment: "Hissing Serum administered" at Othmar's Head). The log line names the item, so it is matched too.
  local made
  local bought = #sources > 0
  for _, e in ipairs(sources) do add(e) end
  -- An item objective nothing gives (Prepared Incense) of a quest with such items: made from them (made = true; no
  -- place of its own); the objects of the quest are where it is used.
  if bought then
    for _, id in ipairs(obj.i or EMPTY) do
      local it = model:Item(id)
      if it and #(it.npcDrops or EMPTY) == 0 and #(it.objectDrops or EMPTY) == 0 and #(it.vendors or EMPTY) == 0 then
        made = made or it
      end
    end
  end
  local src = q.sourceItem and model:Item(q.sourceItem)
  local useId, use = src and q.sourceItem, src
  if not use and made then useId, use = made.id, made end
  -- the one item to get first, brought to the quest's object (Marla's Last Wish: Samuel's Remains to Marla's Grave)
  if not use and #sources == 1 and not made then useId, use = sources[1].id, model:Item(sources[1].id) end
  for _, id in ipairs(obj.o or EMPTY) do
    local o = model:Object(id)
    add({ kind = "object", id = id, name = o and o.name, targets = { ["object:" .. id] = true }, points = model:ObjectPoints(id),
          useItem = use and useId or nil, useName = use and use.name or nil })
  end
  for _, id in ipairs(obj.i or EMPTY) do
    local e = O.ItemSource(model, id, q.level)
    if made and made.id == id then
      e.made = true
      -- no object of the quest to use it at: the made item is the objective itself, made where you stand once you
      -- hold the items (Samophlange Manual: the cover and five pages; the route moved on
      -- with no step to combine them otherwise)
      if #(obj.o or EMPTY) == 0 then
        local names = {}
        for _, x in ipairs(sources) do names[#names + 1] = x.name or "?" end
        e.combine, e.verb, e.verbText = true, "custom", "combine " .. U.Join(names) .. " into"
        -- made at an object, as the reward of a quest started there (Cyclonian's Essence of the Exile: the charms into
        -- the cauldron in Alterac, quest 1714): that object's place, not where you stand
        for _, rid in ipairs(made.questRewards or EMPTY) do
          local r = model:Quest(rid)
          local oid = r and (r.startObjects or EMPTY)[1]
          local ob = oid and model:Object(oid)
          if ob and #model:ObjectPoints(oid) > 0 then
            e.points, e.targets, e.atObject = model:ObjectPoints(oid), { ["object:" .. oid] = true }, oid
            e.verbText = "bring " .. U.Join(names) .. " to the " .. (ob.name or "object") .. " for"
            break
          end
        end
      end
    end
    add(e)
  end
  if obj.t then
    local e = { kind = "explore", name = obj.t[1], targets = {}, points = {} }
    for _, map in ipairs(U.SortedKeys(obj.t[2])) do
      for _, p in ipairs(obj.t[2][map]) do e.points[#e.points + 1] = { map = map, x = p[1], y = p[2], src = "area" } end
    end
    add(e)
  end
  -- the names of all the quest's objectives, on each NPC to talk to (O.Done: the log line none of them names)
  local names, talks = {}, {}
  for _, o in ipairs(out) do
    if o.name then names[#names + 1] = o.name end
    if o.lineName then names[#names + 1] = o.lineName end
    if o.kind == "kill" and (o.verb == "talk" or (o.verbText and o.verbText:find("talk", 1, true))) then talks[#talks + 1] = o end
  end
  for _, o in ipairs(talks) do o.siblings = names end
  return out
end

-- Objectives the data has but the game's quest does not: { [idx] = true }, or nil when that cannot be told. Only when
-- the quest is in the log and EVERY objective line of the log matches one of the data's objectives by name are the
-- data's objectives without a line left out (e.g. Touring the Grounds: the data names four residents, the game
-- three). One unmatched log line (a translated client, a differently worded line) and nothing is left out.
function O.Unlisted(progress, questId, objs)
  local e = progress:Entry(questId)
  local lines = e and e.objectives or EMPTY
  if #lines == 0 then return nil end
  local function has(text, name) return type(text) == "string" and type(name) == "string" and name ~= ""
    and text:lower():find(name:lower(), 1, true) ~= nil end
  for _, l in ipairs(lines) do
    local matched = false
    -- an item to get first has no line of its own: a line naming it is another objective's (Marla's Last Wish:
    -- "Samuel's Remains Buried" is the grave's; the grave was left out once the remains were held)
    for _, o in ipairs(objs) do
      if not o.source and (has(l.text, o.name) or has(l.text, o.useName)) then matched = true break end
    end
    if not matched then return nil end
  end
  local out, any = {}, false
  for _, o in ipairs(objs) do
    local found = false
    for _, l in ipairs(lines) do if has(l.text, o.name) or has(l.text, o.useName) then found = true break end end
    if not found and o.name and not o.source then out[o.idx] = true; any = true end
  end
  return any and out or nil
end

-- Is this objective done according to the quest log? true / false / nil (unknown: no matching log line).
function O.Done(progress, questId, o)
  -- a kill-credit marker has no name in the log ("Credit"): its line is the one at its position (the log lists a
  -- quest's objectives in the order the data does; Valuable Vantages)
  if o.marker and progress.LineAt then
    local done = progress:LineAt(questId, o.idx)
    if done ~= nil then return done end
  end
  local done = progress:ObjectiveFinished(questId, o.name)
  if done == nil and o.useName then done = progress:ObjectiveFinished(questId, o.useName) end
  if done == nil and o.lineName then done = progress:ObjectiveFinished(questId, o.lineName) end
  -- an NPC to talk to whose log line names no one (Desperate Times: "Recruit the Windshapers" is Ayessa Dawnsinger
  -- and Elaadrin Evengale, both whatever your faction): the one log line no objective of
  -- the quest names, and before it is finished, whether you picked this NPC's dialogue option for the quest
  if done == nil and o.siblings and progress.UnnamedLine then
    done = progress:UnnamedLine(questId, o.siblings)
    if done == false and progress:Talked(questId, o.id) then done = true end
  end
  return done
end

-- The place to do an objective, given where the route is (`from` = {map,x,y}) and a travel graph: the reachable
-- spawn point with the lowest travel cost, then the centre of the spawn points within SPOT_RADIUS of it on that
-- map. One place, not a tour of every spawn. Returns { map, x, y, n = points used, yards, label } or nil (read-only:
-- cached on the travel graph per spawn list and CACHE_GRID cell of `from`, like the travel costs it is made of).
local spotFor
-- yield (optional): called at each spawn point, so a planner in a coroutine can pause there (the first route after
-- logging in works out the distance to hundreds of spawns with nothing cached: 26 ms in one frame).
function O.Spot(model, travel, o, from, yield)
  if not (travel and o.points) then return spotFor(model, travel, o, from, yield) end
  local byPoints = travel.spotCache
  if not byPoints then byPoints = setmetatable({}, { __mode = "k" }); travel.spotCache = byPoints end
  local row = byPoints[o.points]
  if not row then row = {}; byPoints[o.points] = row end
  local key = from and from.map and BBQ.Geo.Cell(from) or 0
  local c = row[key]
  if c == nil then c = spotFor(model, travel, o, from, yield) or false; row[key] = c end
  return c or nil
end

-- A drop from creatures only: the camps worth farming it at. On each map, the spawn points with at least O.CAMP_SHARE
-- of the spawns around that map's busiest point (within SPOT_RADIUS) - not a handful when a camp of thirty stands on
-- the same map (Hidden Enemies' Lieutenant's Insignia, a 20% drop: six Burning Blade on Thunder Ridge, thirty at Skull
-- Rock). Any point does for a likely drop (O.SURE_DROP or more where the chance is known), and
-- for anything else. Cached on the objective.
O.CAMP_SHARE = 1 / 3
O.SURE_DROP = 50 -- percent
function O.CampPoints(model, o, yield)
  if o.campPoints then return o.campPoints end
  local pts = o.points or EMPTY
  local farm = o.kind == "item" and #(o.droppers or EMPTY) > 0 and #(o.objects or EMPTY) == 0
    and #(o.vendors or EMPTY) == 0 and #(o.containers or EMPTY) == 0 and #pts >= 2
  if farm and model.dropRates then
    local lo = model.dropRates:Range(o.id, o.droppers)
    if lo and lo >= O.SURE_DROP then farm = false end
  end
  if not farm then o.campPoints = pts; return pts end
  -- kept for the session: each route update builds its objectives anew, and comparing hundreds of spawns pairwise
  -- took up to 76 ms in one frame (Identifying the Brood, 384 spawns: stutters)
  local cache = model.index.campPoints
  if not cache then cache = {}; model.index.campPoints = cache end
  local key = tostring(o.quest) .. ":" .. tostring(o.idx) .. ":" .. tostring(o.id) .. ":" .. #pts
  if cache[key] then o.campPoints = cache[key]; return cache[key] end
  -- spawns in yards on their map, in a grid of SPOT_RADIUS cells: only the 3x3 cells around a spawn can be near it
  local R2, cell = O.SPOT_RADIUS * O.SPOT_RADIUS, O.SPOT_RADIUS
  local wx, wy, grid = {}, {}, {}
  for i, p in ipairs(pts) do
    if yield then yield() end
    local c, x, y = BBQ.Geo.World(model, p.map, p.x, p.y)
    if c then
      wx[i], wy[i] = x, y
      local k = p.map .. ":" .. math.floor(x / cell) .. ":" .. math.floor(y / cell)
      local b = grid[k]
      if not b then b = {}; grid[k] = b end
      b[#b + 1] = i
    end
  end
  local counts, most = {}, {}
  for i, p in ipairs(pts) do
    if yield then yield() end
    local n = 1
    local x, y = wx[i], wy[i]
    if x then
      local cx, cy = math.floor(x / cell), math.floor(y / cell)
      for gx = cx - 1, cx + 1 do
        for gy = cy - 1, cy + 1 do
          for _, j in ipairs(grid[p.map .. ":" .. gx .. ":" .. gy] or EMPTY) do
            if j ~= i then
              local dx, dy = wx[j] - x, wy[j] - y
              if dx * dx + dy * dy <= R2 then n = n + 1 end
            end
          end
        end
      end
    end
    counts[i] = n
    if n > (most[p.map] or 0) then most[p.map] = n end
  end
  local out = {}
  for i, p in ipairs(pts) do if counts[i] >= most[p.map] * O.CAMP_SHARE then out[#out + 1] = p end end
  cache[key], o.campPoints = out, out
  return out
end

function spotFor(model, travel, o, from, yield)
  local best, bestCost, bestLabel
  for _, p in ipairs(O.CampPoints(model, o, yield)) do
    if yield then yield() end
    local c, label
    if from then c, label = travel:Cost(from, p) end
    -- without a position, prefer the first map in id order and its first point (deterministic)
    local cmp = c or (from and math.huge or 0)
    if not best or cmp < bestCost then best, bestCost, bestLabel = p, cmp, label end
  end
  if not best then return nil end
  local sx, sy, n = 0, 0, 0
  for _, p in ipairs(o.points) do
    if p.map == best.map then
      local d = BBQ.Geo.Straight(model, best, p)
      if (d and d <= O.SPOT_RADIUS) or p == best then sx, sy, n = sx + p.x, sy + p.y, n + 1 end
    end
  end
  return { map = best.map, x = sx / n, y = sy / n, n = n, yards = bestCost ~= math.huge and bestCost or nil, label = bestLabel }
end

-- The spawn points worth farming a drop at: when some point has O.FARM_CAMP or more spawns within SPOT_RADIUS (itself
-- included), only the points that do; a lone spawn is a poor place to farm and may not be there at all (Strahnbrad
-- Mystery's Singed Note: one Syndicate Wizard listed near Sofera's Naze, none seen there in game;
-- twenty in Strahnbrad). Otherwise the points as they are.
O.FARM_CAMP = 3
function O.FarmPoints(model, points, yield)
  if #points < O.FARM_CAMP or #points > 400 then return points end
  local counts, most = {}, 0
  for i, p in ipairs(points) do
    if yield then yield() end -- up to 400 x 400 distances (a planner in a coroutine pauses here)
    local n = 0
    for _, q in ipairs(points) do
      if q.map == p.map then
        local d = q == p and 0 or BBQ.Geo.Straight(model, p, q)
        if d and d <= O.SPOT_RADIUS then n = n + 1 end
      end
    end
    counts[i] = n
    if n > most then most = n end
  end
  if most < O.FARM_CAMP then return points end
  local out = {}
  for i, p in ipairs(points) do if counts[i] >= O.FARM_CAMP then out[#out + 1] = p end end
  return out
end

-- Nearest point of a list to `from` by travel cost: point, yards, label (yards nil when unknown).
-- Dungeon quests you can do outside the dungeon -------------------------------------------------------------------

local function outsidePoints(model, points)
  local out = {}
  for _, p in ipairs(points or EMPTY) do
    local m = model:Map(p.map)
    if m and not m.instance then out[#out + 1] = p end
  end
  return out
end

-- A dungeon quest (not a raid's) that is done entirely outside the instance: given and taken outside, and every
-- objective has a place outside in the data (Wailing Caverns: Serpentbloom and Deviate Hides in the cave in front of
-- the entrance, which is still called Wailing Caverns). The original game's spawn data has no instance interiors,
-- so a place in it is outside. Only the original game's quests (ids under O.ORIGINAL_IDS) count: WoW Forever's own
-- quests and dungeons place their interiors on the outdoor maps (Othmar's Head, inside Ruins of Lordaeron, is on
-- Undercity's map). An "explore" objective never counts: a dungeon's area trigger is placed at its entrance (The
-- Spider God's tablet is inside Zul'Farrak). Cached on the model.
O.ORIGINAL_IDS = 10000
function O.OutsideDungeon(model, q)
  local d = q and model.dungeonQuests[q.id]
  if not d or d.raid or q.id >= O.ORIGINAL_IDS then return false end
  local cache = model.index.outsideDungeon
  if not cache then cache = {}; model.index.outsideDungeon = cache end
  local v = cache[q.id]
  if v == nil then
    v = #outsidePoints(model, model:StartPoints(q)) > 0 and #outsidePoints(model, model:EndPoints(q)) > 0
    local objs = v and O.For(model, q) or EMPTY
    if #objs == 0 then v = false end
    for _, o in ipairs(objs) do
      if o.kind == "explore" or #outsidePoints(model, o.points) == 0 then v = false break end
    end
    cache[q.id] = v
  end
  return v
end

-- For such a quest: are the creatures outside you must kill (or loot) all elites hostile to you, for some objective?
function O.OutsideElite(model, q, faction)
  for _, o in ipairs(O.For(model, q)) do
    local npcs, other = {}, false
    for _, p in ipairs(outsidePoints(model, o.points)) do
      local id = p.src and tonumber(p.src:match("^npc:(%d+)$"))
      if id then npcs[id] = true else other = true end
    end
    if not other and next(npcs) and (o.kind == "kill" or o.kind == "item") and not o.bought and not o.rewardQuest then
      local all = true
      for id in pairs(npcs) do if not model:IsHostileElite(id, faction) then all = false break end end
      if all then return true end
    end
  end
  return false
end

function O.Nearest(travel, points, from, yield)
  local best, bc, bl
  for _, p in ipairs(points or EMPTY) do
    if yield then yield() end -- optional, as in O.Spot
    local c, l
    if from then c, l = travel:Cost(from, p) end
    local cmp = c or math.huge
    if not best or cmp < bc then best, bc, bl = p, cmp, l end
  end
  if not best then return nil end
  return best, bc ~= math.huge and bc or nil, bl
end
