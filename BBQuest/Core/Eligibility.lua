-- BB Quest: quest state for one character (completed, available, blocked ... and why)
-- Copyright (C) 2026 BB Quest contributors. Adapted from Questwarden's Completionist:Classify (C) 2026 GREYsaurus.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Classify(id) -> state, info. States (BBQ.STATE_TEXT): completed, inprogress, ready, available, blocked_prereq,
-- blocked_level, ineligible, excluded, unavailable, unknown, missing. `info` explains: reason, kind, flags, opensAt
-- (level), needs (prerequisite ids still missing, with AND/OR kept apart), evidence.
-- Prerequisite semantics are preserved: preAll = every one, preAny = at least one; exclusive branches close the
-- other side once one is taken; a breadcrumb closes once its target quest is taken or done and is never required.
-- A quest whose prerequisites can never be met by this character (ineligible / other branch) is "unavailable", so
-- impossible branches are not shown as ordinary missing work.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local E = {}
E.__index = E
BBQ.Eligibility = E

E.DEFAULT_AHEAD = 3 -- quests more than this many levels above the character wait (setting "difficulty")

-- ctx: { model, progress, level, raceId, classId, faction, include = {kind = bool}, ignored = {[id] = true},
--        ignoredZones = {[uiMap] = true} (this character's zone ignore list),
--        carried = {[item id] = true} (the NEEDS_CARRIED items in your bags),
--        ahead = n, projected = {[id] = true} (route simulation: treated as completed),
--        skills = {[skill line id] = rank} (professions the character has; nil: not known, profession quests are not
--        filtered) }
function E.New(ctx)
  local self = setmetatable({ ctx = ctx, memo = {}, busy = {} }, E)
  self.include = ctx.include or EMPTY
  self.ignored = ctx.ignored or EMPTY
  self.ignoredZones = ctx.ignoredZones or EMPTY
  self.ahead = ctx.ahead or E.DEFAULT_AHEAD
  return self
end

-- Completed, including what the route simulation has already turned in.
function E:Done(id)
  if self.ctx.projected and self.ctx.projected[id] then return true, "planned" end
  return self.ctx.progress:Completed(id)
end
function E:InLog(id)
  if self.ctx.projectedLog then
    local v = self.ctx.projectedLog[id]
    if v ~= nil then return v end
  end
  return self.ctx.progress:InLog(id)
end

local PERMANENT = { ineligible = true, unavailable = true }

-- Is every place the quest is given in one of `zones` ({ [uiMap] = true })? false for a quest given nowhere (one that
-- starts from an item, a library book).
function E.OnlyInZones(model, q, zones)
  local points = model:StartPoints(q)
  if #points == 0 then return false end
  for _, p in ipairs(points) do
    if not (p.map and zones[p.map]) then return false end
  end
  return true
end

-- A race id (UnitRace's third value) as its bit in the data's race masks: race id N is bit N (mask 2^(N-1)), except the
-- Forever Skyborne, whose ids 95 (High Order) and 96 (Windshaper) have bits 33 and 34 (masks 2^32, 2^33), as in
-- QuestieDB's raceMaskById.
local RACE_BIT = { [95] = 33, [96] = 34 }
function E.RaceBit(raceId)
  if type(raceId) ~= "number" then return nil end
  return RACE_BIT[raceId] or raceId
end

local function restricted(mask, bitIndex)
  if (mask or 0) == 0 then return false end
  if not bitIndex then return nil end -- restricted, and this character's bit is not known: unknown, not eligible
  return not U.HasBit(mask, bitIndex)
end

-- Faction of a quest: from QuestieDB's race mask when it is exactly one side (the classic and Forever race bits).
-- Used only as a fallback when the character's race id is unknown.
local ALLIANCE_BITS = { 1, 3, 4, 7, 33 } -- Human, Dwarf, Night Elf, Gnome, (Forever) Skyborne bit 33
local HORDE_BITS = { 2, 5, 6, 8, 10, 34 }
local function sideOf(mask)
  local a, h = false, false
  for _, b in ipairs(ALLIANCE_BITS) do if U.HasBit(mask, b) then a = true end end
  for _, b in ipairs(HORDE_BITS) do if U.HasBit(mask, b) then h = true end end
  if a and not h then return "Alliance" elseif h and not a then return "Horde" end
end

-- Whether only NPCs friendly to the other faction start the quest (QuestieDB's friendlyToFaction "A", "H" or "AH").
-- Not when an object or item can start it, or when any giver's faction is unknown.
local function otherFactionOnly(model, q, faction)
  local letter = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
  local npcs = model:StartNpcs(q) -- with the other faction's twin (the librarians)
  if not letter or #npcs == 0 or #(q.startObjects or EMPTY) > 0 or #(q.startItems or EMPTY) > 0 then return false end
  for _, id in ipairs(npcs) do
    local n = model:Npc(id)
    local f = n and n.friendly
    if type(f) ~= "string" or f == "" or f:find(letter, 1, true) then return false end
  end
  return true
end

-- The other faction's town every giver of the quest stands in (Model:EnemyTown), or nil. Important Heirlooms (96403):
-- QuestieDB 1.1.8 gives it to both factions and Thom Filch is friendly to both, but he stands in Ironforge (a level
-- 36 undead paladin was sent there).
local function enemyTownOnly(model, q, faction)
  if not faction or #(q.startObjects or EMPTY) > 0 or #(q.startItems or EMPTY) > 0 then return nil end
  local npcs = model:StartNpcs(q)
  if #npcs == 0 then return nil end
  local town
  for _, id in ipairs(npcs) do
    local pts = model:NpcPoints(id)
    if #pts == 0 then return nil end
    for _, pt in ipairs(pts) do
      local t = model:EnemyTown(pt, faction)
      if not t then return nil end
      town = town or t
    end
  end
  return town
end

function E:Classify(id)
  local m = self.memo[id]
  if m then return m[1], m[2] end
  if self.busy[id] then return "blocked_prereq", { reason = "cycle" } end -- prerequisite cycle in the data
  self.busy[id] = true
  local state, info = self:classify(id)
  self.busy[id] = nil
  self.memo[id] = { state, info }
  return state, info
end

-- A giver offered the quest to this character although the data's race mask leaves its race out: the game decides
-- (As Above, So Below and The One That Got Away offered to an Orc in Tirisfal). Not when another
-- quest of that name is for this race: an offer noted by title alone (the greeting window) is that one, not every
-- race's version (Camping 101: Cooking).
function E:OfferedAnyway(id, q)
  local ctx, model = self.ctx, self.ctx.model
  if not (ctx.progress.Offered and ctx.progress:Offered(id)) then return false end
  local bit = E.RaceBit(ctx.raceId)
  for _, other in ipairs(model.QuestsNamed and model:QuestsNamed(q.name) or EMPTY) do
    local o = other ~= id and model:Quest(other)
    if o and restricted(o.races, bit) == false then return false end
  end
  return true
end

-- Are this quest's prerequisites done (every one of preAll, one of preAny)?
function E:PrereqsDone(q)
  for _, p in ipairs(q.preAll or EMPTY) do if self:Done(p) ~= true then return false end end
  local any = q.preAny or EMPTY
  if #any == 0 then return true end
  for _, p in ipairs(any) do if self:Done(p) == true then return true end end
  return false
end

function E:classify(id)
  local ctx, model = self.ctx, self.ctx.model
  local q = model:Quest(id)
  if not q or type(q.name) ~= "string" then return "missing", { reason = "no quest record" } end
  -- character restrictions
  local r = restricted(q.races, E.RaceBit(ctx.raceId))
  if r == nil then
    local side = sideOf(q.races)
    if side and ctx.faction and side ~= ctx.faction then return "ineligible", { reason = "faction" } end
    if not side or not ctx.faction then return "unknown", { reason = "race restriction, your race is not known" } end
  elseif r and not self:OfferedAnyway(id, q) then
    return "ineligible", { reason = "race" }
  end
  r = restricted(q.classes, ctx.classId)
  if r == nil then return "unknown", { reason = "class restriction, your class is not known" }
  elseif r then return "ineligible", { reason = "class" } end
  -- a class quest: its QuestSort names the class. It decides when the record has no class mask, or a mask with
  -- that class and others too: The Way of the Hunter (92482, Hunter) has Paladin, Priest and Warlock in its mask
  -- (an undead paladin was sent for it). A mask without the sort's class stands.
  local sortClass = BBQ.Schema.SORT_CLASS[q.sort or 0]
  if sortClass and ctx.classId and sortClass ~= ctx.classId
    and ((q.classes or 0) == 0 or U.HasBit(q.classes, sortClass)) then
    return "ineligible", { reason = "class" }
  end
  -- faction: many records have no race mask, but only the other faction's NPCs give the quest
  if otherFactionOnly(model, q, ctx.faction) then return "ineligible", { reason = "faction" } end
  local town = enemyTownOnly(model, q, ctx.faction)
  if town then return "ineligible", { reason = "its giver is in " .. town .. ", a town of the other faction" } end
  -- what the character has done
  local done, evidence = self:Done(id)
  if done == true then return "completed", { evidence = evidence } end
  if self:InLog(id) then
    local complete = ctx.projectedComplete and ctx.projectedComplete[id] or ctx.progress:IsComplete(id)
    return complete and "ready" or "inprogress", { evidence = evidence }
  end
  -- not offered in this game (Questie's list). World-event quests: only while their event runs, whatever the
  -- seasonal / event settings. ctx.eventState(id) is Questie's live answer ("active" / "inactive", nil when Questie
  -- does not know the quest or is not loaded); without it, Questie's hidden list stands (it hides an event's quests
  -- while the event is not running).
  local never = model.notOffered and model.notOffered[id]
  if never then return "unavailable", { reason = never.reason, source = never.source } end
  local hidden = model:IsHidden(id)
  local ev = ctx.eventState and ctx.eventState(id)
  if ev == "inactive" then return "unavailable", { reason = "event not running", source = "Questie's event dates" } end
  if hidden and ev ~= "active" then
    local kind = model:Special(q, ctx.faction)
    if kind == "seasonal" or kind == "event" then
      return "unavailable", { reason = "event not running", source = model.hiddenSource }
    end
    return "unavailable", { reason = "not in the game", source = model.hiddenSource }
  end
  for other in pairs(model:ExclusiveOf(id)) do
    if self:Done(other) == true or self:InLog(other) then
      return "unavailable", { reason = "other branch", other = other }
    end
  end
  local no = ctx.progress.NotOffered and ctx.progress:NotOffered(id)
  -- a giver can't offer a quest before its prerequisites are done: a note made then (by 0.9.9 and earlier) says
  -- nothing, and is dropped (A Recipe For Death 451, noted before 450 was done)
  if no and not self:PrereqsDone(q) then
    if ctx.progress.ForgetNotOffered then ctx.progress:ForgetNotOffered(no.via or id) end
    no = nil
  end
  if no then return "unavailable", { reason = "not offered", npc = no.npc, other = no.via ~= id and no.via or nil } end
  if q.breadcrumbFor and (self:Done(q.breadcrumbFor) == true or self:InLog(q.breadcrumbFor)) then
    return "unavailable", { reason = "breadcrumb", other = q.breadcrumbFor }
  end
  if q.maxLevel and q.maxLevel > 0 and ctx.level and ctx.level > q.maxLevel then
    return "ineligible", { reason = "above the quest's maximum level" }
  end
  local kind, flags = model:Special(q, ctx.faction)
  -- a dungeon quest done outside the dungeon (Wailing Caverns' Serpentbloom) is routed like any quest: dungeon quests
  -- switched off or not, and whatever the dungeon's level
  if kind == "dungeon" and BBQ.Objectives and BBQ.Objectives.OutsideDungeon(model, q) then flags.outside = true end
  local info = { kind = kind, flags = flags, evidence = evidence }
  -- prerequisites (before exclusions, so an excluded quest still says what it needs)
  local needs, permanent = {}, nil
  for _, p in ipairs(q.preAll or EMPTY) do
    if self:Done(p) ~= true then
      needs[#needs + 1] = { id = p, all = true }
      local ps = self:Classify(p)
      if PERMANENT[ps] then permanent = p end
    end
  end
  local any = q.preAny or EMPTY
  if #any > 0 then
    local ok, possible = false, false
    for _, p in ipairs(any) do
      if self:Done(p) == true then ok = true break end
      if not PERMANENT[(self:Classify(p))] then possible = true end
    end
    if not ok then
      local alts = {}
      for _, p in ipairs(any) do alts[#alts + 1] = p end
      needs[#needs + 1] = { any = alts }
      if not possible then permanent = any[1] end
    end
  end
  info.needs = needs
  -- a giver offered it when you talked to it: the game says its prerequisites are done, whatever the flags say
  local offered = #needs > 0 and ctx.progress.Offered and ctx.progress:Offered(id)
  -- not while something it needs is in your quest log: that is not done (a note from a title shared by a chain)
  for _, n in ipairs(offered and needs or EMPTY) do
    for _, p in ipairs(n.any or { n.id }) do if self:InLog(p) then offered = nil end end
  end
  if offered then info.offeredBy, needs, permanent = offered, EMPTY, nil end
  if permanent then
    info.reason, info.other = "needs a quest this character can no longer do", permanent
    return "unavailable", info
  end
  if self.ignored[id] then info.reason = "ignored by you"; return "excluded", info end
  -- a zone you ignore: quests given only there (not one you have taken: that stays yours to finish)
  if next(self.ignoredZones) and not self:InLog(id) and E.OnlyInZones(model, q, self.ignoredZones) then
    info.reason = "zone ignored by you"; return "excluded", info
  end
  -- Camping 101 for a profession this character has: part of the camping start every race gets (talk to its
  -- trainer), routed with profession quests off too (Camping 101: Skinning, for a skinner)
  local camp = kind == "profession" and ctx.skills and model:CampingSkill(q)
  if kind and not self.include[kind] and not flags.outside and not (camp and ctx.skills[camp]) then
    info.reason = "kind"; return "excluded", info
  end
  -- profession quests: only for professions this character has, at the rank the quest asks for
  if kind == "profession" and ctx.skills then
    local sid, need = model:ProfessionSkill(q)
    local have = sid and ctx.skills[sid]
    if sid and not have then
      info.reason, info.skill = "profession", sid
      return "excluded", info
    elseif sid and need and have < need then
      info.reason, info.skill, info.need, info.have = "profession rank", sid, need, have
      return "excluded", info
    end
  end
  if done == nil then info.reason = "the client cannot report completion"; return "unknown", info end
  if #needs > 0 then info.reason = "prerequisite"; return "blocked_prereq", info end
  -- a quest that only shows while you carry an item (Data/ForeverOverrides.lua NEEDS_CARRIED): waits for the item
  local carried = (BBQ.NEEDS_CARRIED or EMPTY)[id]
  if carried and not (ctx.carried and ctx.carried[carried.item]) then
    info.reason, info.item = "needs an item you carry", carried.item
    return "blocked_prereq", info
  end
  local level = ctx.level or 1
  if q.reqLevel and q.reqLevel > level then info.opensAt = q.reqLevel; info.reason = "required level"; return "blocked_level", info end
  -- a found quest (a library book) is no fight: only its required level counts, not the difficulty setting. Likewise
  -- the Cozy Sleeping Bag chain (ClassRun.CHAINS): objects to click, rated level 22 to 32, needing level 14; and a
  -- holiday's errands, rated 60
  local chain = BBQ.ClassRun and BBQ.ClassRun.chainOf[id]
  if q.level and q.level > 0 and q.level > level + self.ahead and not model:FoundAt(q) and not chain
    and not (model:IsHolidayErrand(q) and model:WithinReach(q, level, self.yield)) then
    info.opensAt = q.level - self.ahead; info.reason = "difficulty"; return "blocked_level", info
  end
  local d = flags.dungeon
  if d and d.min and d.min > level and not flags.outside then info.opensAt = d.min; info.reason = "dungeon level"; return "blocked_level", info end
  if #model:StartPoints(q) == 0 then
    local item = model:StarterItem(q)
    if item then info.starter = item
    else info.reason = "no known quest giver position"; return "missing", info end
  end
  if #model:EndPoints(q) == 0 then info.noTurnIn = true end
  return "available", info
end

-- Every quest's state: { state = {[id] = s}, info = {[id] = info}, byState = {s = {ids}}, counts = {s = n} }
-- yield: called every 5 quests (Runtime spreads an evaluation over frames with it; the first one after logging in
-- builds the quest records: 556 ms in one frame).
function E:Evaluate(yield)
  local out = { state = {}, info = {}, byState = {}, counts = {} }
  self.yield = yield -- for Classify's own one-off work (Model:ZoneLevel)
  -- the model's one-off work first, pausing too (the quest list and its indexes: most of the first evaluation)
  if yield then self.ctx.model:BuildIndexes(yield) end
  for i, id in ipairs(self.ctx.model:QuestIds()) do
    if yield and i % 5 == 0 then yield() end
    local s, info = self:Classify(id)
    out.state[id], out.info[id] = s, info
    out.counts[s] = (out.counts[s] or 0) + 1
    local l = out.byState[s]
    if not l then l = {}; out.byState[s] = l end
    l[#l + 1] = id
  end
  self.yield = nil
  return out
end

-- Human-readable reason for a state (short; the UI adds names).
function E.Explain(model, state, info)
  info = info or EMPTY
  if state == "blocked_prereq" then
    local parts = {}
    for _, n in ipairs(info.needs or EMPTY) do
      if n.all then
        local q = model:Quest(n.id)
        parts[#parts + 1] = "turn in " .. (q and q.name or ("quest " .. n.id))
      elseif n.any then
        local names = {}
        for _, p in ipairs(n.any) do local q = model:Quest(p); names[#names + 1] = q and q.name or ("quest " .. p) end
        parts[#parts + 1] = "turn in one of: " .. table.concat(names, " / ")
      end
    end
    if info.item then
      local it = model:Item(info.item)
      parts[#parts + 1] = "carry " .. (it and it.name or ("item " .. info.item)) .. " (it only shows then)"
    end
    return "Needs: " .. table.concat(parts, "; ")
  elseif state == "blocked_level" then
    if info.reason == "difficulty" then return string.format("Above your difficulty setting; opens at level %d", info.opensAt or 0) end
    return string.format("Opens at level %d", info.opensAt or 0)
  elseif state == "unavailable" then
    local o = info.other and model:Quest(info.other)
    if info.reason == "other branch" then return "You chose the other branch: " .. (o and o.name or "?") end
    if info.reason == "event not running" then
      return "Its world event is not running now (" .. tostring(info.source or "Questie's list") .. ")"
    end
    if info.reason == "not in the game" then return "Not offered in this game (" .. tostring(info.source or "Questie's list") .. ")" end
    if info.reason == "not offered" then
      local n = info.npc and model:Npc(info.npc)
      local who = n and n.name or "Its giver"
      if o then return who .. " did not offer " .. (o.name or "it") .. " (" .. info.other .. "), another version of it: done elsewhere" end
      return who .. " did not offer it when you talked to them: done elsewhere, or closed"
    end
    if info.reason == "breadcrumb" then return "Optional lead-in; " .. (o and o.name or "its target") .. " is already taken or done" end
    return "Needs " .. (o and o.name or "a quest") .. ", which this character can no longer do"
  elseif state == "excluded" then
    if info.reason == "ignored by you" then return "Ignored by you" end
    if info.reason == "zone ignored by you" then return "Given in a zone you ignore" end
    local prof = info.skill and (BBQ.PROFESSIONS[info.skill] or ("skill " .. info.skill))
    if info.reason == "profession" then return "For " .. prof .. ", which this character does not have" end
    if info.reason == "profession rank" then
      return string.format("Needs %s %d (you have %d)", prof, info.need or 0, info.have or 0)
    end
    return "Excluded: " .. (BBQ.KIND_TEXT[info.kind] or tostring(info.kind)) .. " quests are switched off"
  elseif state == "ineligible" then
    return "Not for this character (" .. tostring(info.reason) .. ")"
  elseif state == "unknown" then
    return "Unknown: " .. tostring(info.reason)
  elseif state == "missing" then
    return "Missing data: " .. tostring(info.reason)
  elseif state == "completed" then
    local ev = { manual = "marked by you", observed = "turn-in seen by the guide", server = "server completion flag", planned = "planned" }
    return "Completed (" .. (ev[info.evidence] or "?") .. ")"
  elseif state == "available" and info.offeredBy then
    local n = type(info.offeredBy) == "number" and model:Npc(info.offeredBy)
    return (BBQ.STATE_TEXT[state] or state) .. " (" .. (n and n.name or "its giver")
      .. " offered it, so what it needs counts as done)"
  end
  return BBQ.STATE_TEXT[state] or state
end
